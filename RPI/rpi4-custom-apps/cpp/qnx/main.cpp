// QNX native sysinfo-poller: periodically samples CPU/mem/uptime via the
// shared sysinfo_qnx shim and ships each sample as a JSON line to the host
// log-capture server over a minimal WebSocket client (see
// ../../common/ws_client.h, sysinfo_qnx.h).
//
// Reconnects automatically if the host capture server is unreachable or the
// connection drops, so transient network issues don't kill the app.
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <unistd.h>

extern "C" {
#include "ws_client.h"
#include "sysinfo_qnx.h"
}

static const char *HOST = "192.168.0.5";       // this dev laptop
static const int PORT = 8765;
static const char *SOURCE = "qnx-native-cpp";
static const int POLL_INTERVAL_S = 5;

int main(int argc, char **argv) {
    const char *host = (argc > 1) ? argv[1] : HOST;

    qnx_sysinfo_state_t *state = qnx_sysinfo_state_create();
    if (state == nullptr) {
        fprintf(stderr, "qnx-native-poller: failed to allocate state\n");
        return 1;
    }

    for (;;) {
        int fd = ws_client_connect(host, PORT, "/");
        if (fd < 0) {
            fprintf(stderr, "qnx-native-poller: connect to %s:%d failed, retrying in 5s\n", host, PORT);
            sleep(5);
            continue;
        }
        if (ws_client_send_hello(fd, SOURCE) != 0) {
            fprintf(stderr, "qnx-native-poller: hello failed, reconnecting\n");
            ws_client_close(fd);
            sleep(5);
            continue;
        }
        fprintf(stdout, "qnx-native-poller: connected to %s:%d as %s\n", host, PORT, SOURCE);

        for (;;) {
            qnx_sysinfo_sample_t sample;
            if (qnx_sysinfo_sample(state, &sample) != 0) {
                fprintf(stderr, "qnx-native-poller: sysinfo sample failed\n");
                sleep(POLL_INTERVAL_S);
                continue;
            }

            char line[256];
            int n = snprintf(
                line, sizeof(line),
                "{\"source\":\"%s\",\"uptime_s\":%.1f,\"cpu_pct\":%.2f,"
                "\"mem_used_kb\":%llu,\"mem_total_kb\":%llu}",
                SOURCE, sample.uptime_s, sample.cpu_pct,
                sample.mem_used_kb, sample.mem_total_kb);

            if (ws_client_send_text(fd, line, n) != 0) {
                fprintf(stderr, "qnx-native-poller: send failed, reconnecting\n");
                break;
            }
            sleep(POLL_INTERVAL_S);
        }
        ws_client_close(fd);
    }

    qnx_sysinfo_state_destroy(state);
    return 0;
}
