/*
 * QNX Neutrino system-stats shim: aggregates CPU busy time and process
 * private memory across all running processes via /proc/<pid>/as + devctl()
 * (QNX's documented procfs interface - see <sys/procfs.h>), plus total RAM
 * from the syspage's asinfo table (DCMD_PROC_SYSINFO).
 *
 * This is an approximation, not an exact match for Linux's /proc/meminfo:
 * QNX does not expose a single "free/available" memory counter the way
 * Linux does, so "used" here is the sum of each process's private_mem
 * (MAP_PRIVATE pages), which excludes shared library pages mapped
 * read-only/shared across processes. Documented as a known limitation in
 * README.md.
 */
#ifndef SYSINFO_QNX_H
#define SYSINFO_QNX_H

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    double cpu_pct;        /* aggregate CPU busy % since the previous sample */
    unsigned long long mem_used_kb;
    unsigned long long mem_total_kb;
    double uptime_s;
} qnx_sysinfo_sample_t;

/* Opaque sampler state, must persist across calls so CPU % can be computed
 * as a delta between two samples. */
typedef struct qnx_sysinfo_state qnx_sysinfo_state_t;

qnx_sysinfo_state_t *qnx_sysinfo_state_create(void);
void qnx_sysinfo_state_destroy(qnx_sysinfo_state_t *state);

/* Returns 0 on success, -1 on failure. The first call after creation always
 * reports cpu_pct == 0 (no prior sample to diff against). */
int qnx_sysinfo_sample(qnx_sysinfo_state_t *state, qnx_sysinfo_sample_t *out);

#ifdef __cplusplus
}
#endif

#endif /* SYSINFO_QNX_H */
