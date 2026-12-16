//! Raw FFI bindings to ../../common/ws_client.h and
//! ../../common/sysinfo_qnx.h, compiled in by build.rs.
use std::os::raw::{c_char, c_int};

#[repr(C)]
pub struct QnxSysinfoSample {
    pub cpu_pct: f64,
    pub mem_used_kb: u64,
    pub mem_total_kb: u64,
    pub uptime_s: f64,
}

// Opaque pointer - QnxSysinfoState's fields are never accessed from Rust,
// only passed back into the C functions that own it.
#[repr(C)]
pub struct QnxSysinfoState {
    _private: [u8; 0],
}

extern "C" {
    pub fn ws_client_connect(host: *const c_char, port: c_int, path: *const c_char) -> c_int;
    pub fn ws_client_send_hello(fd: c_int, source: *const c_char) -> c_int;
    pub fn ws_client_send_text(fd: c_int, msg: *const c_char, msg_len: c_int) -> c_int;
    pub fn ws_client_close(fd: c_int);

    pub fn qnx_sysinfo_state_create() -> *mut QnxSysinfoState;
    pub fn qnx_sysinfo_state_destroy(state: *mut QnxSysinfoState);
    pub fn qnx_sysinfo_sample(state: *mut QnxSysinfoState, out: *mut QnxSysinfoSample) -> c_int;
}
