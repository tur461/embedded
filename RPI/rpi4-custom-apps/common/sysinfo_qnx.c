#include "sysinfo_qnx.h"

#include <dirent.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <sys/procfs.h>
#include <sys/syspage.h>

struct qnx_sysinfo_state {
    unsigned long long prev_busy_ns;
    unsigned long long prev_wall_ns;
    int has_prev;
};

qnx_sysinfo_state_t *qnx_sysinfo_state_create(void) {
    qnx_sysinfo_state_t *s = (qnx_sysinfo_state_t *)calloc(1, sizeof(*s));
    return s;
}

void qnx_sysinfo_state_destroy(qnx_sysinfo_state_t *state) {
    free(state);
}

static unsigned long long monotonic_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (unsigned long long)ts.tv_sec * 1000000000ULL + (unsigned long long)ts.tv_nsec;
}

/* Sums (utime + stime) and private_mem across every /proc/<pid>, via the
 * documented devctl(DCMD_PROC_INFO) interface (see <sys/procfs.h>,
 * debug_process_t). This is QNX's equivalent of summing Linux's
 * /proc/<pid>/stat utime+stime fields. */
static int scan_processes(unsigned long long *busy_ns_out, unsigned long long *priv_mem_out) {
    DIR *d = opendir("/proc");
    if (d == NULL) return -1;

    unsigned long long busy_ns = 0;
    unsigned long long priv_mem = 0;
    struct dirent *ent;

    while ((ent = readdir(d)) != NULL) {
        /* Only numeric entries are PIDs; skip "self", ".", "..", etc. */
        int is_pid = ent->d_name[0] != '\0';
        for (const char *c = ent->d_name; *c; c++) {
            if (*c < '0' || *c > '9') { is_pid = 0; break; }
        }
        if (!is_pid) continue;

        char path[64];
        snprintf(path, sizeof(path), "/proc/%s/as", ent->d_name);
        int fd = open(path, O_RDONLY);
        if (fd < 0) continue;

        procfs_info info;
        memset(&info, 0, sizeof(info));
        if (devctl(fd, DCMD_PROC_INFO, &info, sizeof(info), 0) == 0) {
            busy_ns += info.utime + info.stime;
            priv_mem += info.private_mem;
        }
        close(fd);
    }
    closedir(d);

    *busy_ns_out = busy_ns;
    *priv_mem_out = priv_mem;
    return 0;
}

/* Sums RAM-type regions from the current process's own live syspage
 * (_syspage_ptr, populated by the C runtime at process start - no devctl
 * needed since every process already has this mapping). Regions are
 * identified by their name string ("ram") per QNX's syspage convention. */
static unsigned long long total_ram_bytes(void) {
    if (_syspage_ptr == NULL) return 0;

    struct asinfo_entry *as = SYSPAGE_ENTRY(asinfo);
    struct strings_entry *strs = SYSPAGE_ENTRY(strings);
    unsigned element_size = SYSPAGE_ELEMENT_SIZE(asinfo);
    unsigned entry_size = SYSPAGE_ENTRY_SIZE(asinfo);
    if (element_size == 0) return 0;
    unsigned count = entry_size / element_size;

    unsigned long long total = 0;
    for (unsigned i = 0; i < count; i++) {
        struct asinfo_entry *e = (struct asinfo_entry *)((char *)as + i * element_size);
        const char *name = (e->name == AS_NULL_OFF) ? "" : (strs->data + e->name);
        if (strcmp(name, "ram") == 0 || strcmp(name, "sysram") == 0) {
            total += (e->end - e->start + 1);
        }
    }
    return total;
}

int qnx_sysinfo_sample(qnx_sysinfo_state_t *state, qnx_sysinfo_sample_t *out) {
    unsigned long long busy_ns = 0, priv_mem = 0;
    if (scan_processes(&busy_ns, &priv_mem) != 0) return -1;

    unsigned long long now_ns = monotonic_ns();

    if (state->has_prev) {
        unsigned long long d_busy = busy_ns - state->prev_busy_ns;
        unsigned long long d_wall = now_ns - state->prev_wall_ns;
        out->cpu_pct = (d_wall > 0) ? (100.0 * (double)d_busy / (double)d_wall) : 0.0;
    } else {
        out->cpu_pct = 0.0;
    }

    state->prev_busy_ns = busy_ns;
    state->prev_wall_ns = now_ns;
    state->has_prev = 1;

    out->mem_used_kb = priv_mem / 1024ULL;
    out->mem_total_kb = total_ram_bytes() / 1024ULL;
    out->uptime_s = (double)now_ns / 1e9;

    return 0;
}
