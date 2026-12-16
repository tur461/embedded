// Xen dom0 (plain aarch64 Linux) sysinfo-poller: periodically samples
// CPU/mem/uptime from /proc and ships each sample as a JSON line to the host
// log-capture server over the shared minimal WebSocket client (see
// ../../common/ws_client.h). Mirrors cpp/qnx/main.cpp's structure/behavior,
// just with Linux's /proc text files instead of QNX's devctl/syspage APIs.
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <sstream>
#include <string>
#include <unistd.h>

extern "C" {
#include "ws_client.h"
}

static const char *HOST = "192.168.0.5";       // this dev laptop
static const int PORT = 8765;
static const char *DEFAULT_SOURCE = "xen-dom0-cpp";
static const int POLL_INTERVAL_S = 5;

// Same binary runs unmodified on dom0 and any domU guest (both are plain
// aarch64 Linux) - override the log-capture source label per deployment via
// env var instead of building a separate binary per domain.
static const char *source_label() {
    const char *env = getenv("SYSINFO_POLLER_SOURCE");
    return (env && *env) ? env : DEFAULT_SOURCE;
}

struct CpuTimes {
    unsigned long long total = 0;
    unsigned long long idle = 0;
};

// Parses the aggregate "cpu " line of /proc/stat: user nice system idle
// iowait irq softirq steal guest guest_nice (all in USER_HZ ticks).
static bool read_cpu_times(CpuTimes &out) {
    std::ifstream f("/proc/stat");
    if (!f) return false;
    std::string line;
    if (!std::getline(f, line)) return false;
    std::istringstream iss(line);
    std::string label;
    iss >> label;
    if (label != "cpu") return false;
    unsigned long long user, nice, system, idle, iowait, irq, softirq, steal;
    iss >> user >> nice >> system >> idle >> iowait >> irq >> softirq >> steal;
    out.idle = idle + iowait;
    out.total = user + nice + system + idle + iowait + irq + softirq + steal;
    return true;
}

static bool read_mem_kb(unsigned long long &total_kb, unsigned long long &avail_kb) {
    std::ifstream f("/proc/meminfo");
    if (!f) return false;
    std::string key;
    unsigned long long value;
    std::string unit;
    bool got_total = false, got_avail = false;
    std::string line;
    while (std::getline(f, line)) {
        std::istringstream iss(line);
        iss >> key >> value >> unit;
        if (key == "MemTotal:") { total_kb = value; got_total = true; }
        else if (key == "MemAvailable:") { avail_kb = value; got_avail = true; }
        if (got_total && got_avail) break;
    }
    return got_total && got_avail;
}

static bool read_uptime_s(double &uptime_s) {
    std::ifstream f("/proc/uptime");
    if (!f) return false;
    f >> uptime_s;
    return (bool)f;
}

int main(int argc, char **argv) {
    const char *host = (argc > 1) ? argv[1] : HOST;
    const char *SOURCE = source_label();

    CpuTimes prev;
    bool has_prev = false;

    for (;;) {
        int fd = ws_client_connect(host, PORT, "/");
        if (fd < 0) {
            fprintf(stderr, "xen-dom0-poller: connect to %s:%d failed, retrying in 5s\n", host, PORT);
            sleep(5);
            continue;
        }
        if (ws_client_send_hello(fd, SOURCE) != 0) {
            fprintf(stderr, "xen-dom0-poller: hello failed, reconnecting\n");
            ws_client_close(fd);
            sleep(5);
            continue;
        }
        fprintf(stdout, "xen-dom0-poller: connected to %s:%d as %s\n", host, PORT, SOURCE);

        for (;;) {
            CpuTimes cur;
            unsigned long long mem_total = 0, mem_avail = 0;
            double uptime_s = 0;

            double cpu_pct = 0.0;
            if (read_cpu_times(cur)) {
                if (has_prev) {
                    unsigned long long d_total = cur.total - prev.total;
                    unsigned long long d_idle = cur.idle - prev.idle;
                    if (d_total > 0) cpu_pct = 100.0 * (double)(d_total - d_idle) / (double)d_total;
                }
                prev = cur;
                has_prev = true;
            }
            read_mem_kb(mem_total, mem_avail);
            read_uptime_s(uptime_s);

            unsigned long long mem_used_kb = (mem_total >= mem_avail) ? (mem_total - mem_avail) : 0;

            char line[256];
            int n = snprintf(
                line, sizeof(line),
                "{\"source\":\"%s\",\"uptime_s\":%.1f,\"cpu_pct\":%.2f,"
                "\"mem_used_kb\":%llu,\"mem_total_kb\":%llu}",
                SOURCE, uptime_s, cpu_pct, mem_used_kb, mem_total);

            if (ws_client_send_text(fd, line, n) != 0) {
                fprintf(stderr, "xen-dom0-poller: send failed, reconnecting\n");
                break;
            }
            sleep(POLL_INTERVAL_S);
        }
        ws_client_close(fd);
    }
    return 0;
}
