//! QNX native sysinfo-poller, Rust edition. Same behavior as
//! ../../cpp/qnx/main.cpp, but calling into the shared C modules
//! (ws_client.c, sysinfo_qnx.c) via FFI instead of linking them from C++ -
//! see build.rs and ffi.rs for why this app takes that approach instead of
//! a pure-Rust implementation like sysinfo_poller_linux.
mod ffi;

use std::ffi::CString;
use std::thread::sleep;
use std::time::Duration;

const HOST: &str = "192.168.0.5"; // this dev laptop
const PORT: i32 = 8765;
const SOURCE: &str = "qnx-native-rust";
const POLL_INTERVAL: Duration = Duration::from_secs(5);

fn main() {
    let host = std::env::args().nth(1).unwrap_or_else(|| HOST.to_string());
    let host_c = CString::new(host.clone()).expect("host has no NUL bytes");
    let path_c = CString::new("/").unwrap();
    let source_c = CString::new(SOURCE).unwrap();

    let state = unsafe { ffi::qnx_sysinfo_state_create() };
    assert!(!state.is_null(), "qnx-native-poller(rust): failed to allocate sysinfo state");

    loop {
        let fd = unsafe { ffi::ws_client_connect(host_c.as_ptr(), PORT, path_c.as_ptr()) };
        if fd < 0 {
            eprintln!("qnx-native-poller(rust): connect to {host}:{PORT} failed, retrying in 5s");
            sleep(Duration::from_secs(5));
            continue;
        }
        if unsafe { ffi::ws_client_send_hello(fd, source_c.as_ptr()) } != 0 {
            eprintln!("qnx-native-poller(rust): hello failed, reconnecting");
            unsafe { ffi::ws_client_close(fd) };
            sleep(Duration::from_secs(5));
            continue;
        }
        println!("qnx-native-poller(rust): connected to {host}:{PORT} as {SOURCE}");

        loop {
            let mut sample = ffi::QnxSysinfoSample {
                cpu_pct: 0.0,
                mem_used_kb: 0,
                mem_total_kb: 0,
                uptime_s: 0.0,
            };
            let rc = unsafe { ffi::qnx_sysinfo_sample(state, &mut sample) };
            if rc != 0 {
                eprintln!("qnx-native-poller(rust): sysinfo sample failed");
                sleep(POLL_INTERVAL);
                continue;
            }

            let line = format!(
                "{{\"source\":\"{SOURCE}\",\"uptime_s\":{:.1},\"cpu_pct\":{:.2},\
                 \"mem_used_kb\":{},\"mem_total_kb\":{}}}",
                sample.uptime_s, sample.cpu_pct, sample.mem_used_kb, sample.mem_total_kb
            );
            let line_c = CString::new(line).unwrap();

            let rc = unsafe { ffi::ws_client_send_text(fd, line_c.as_ptr(), line_c.as_bytes().len() as i32) };
            if rc != 0 {
                eprintln!("qnx-native-poller(rust): send failed, reconnecting");
                break;
            }
            sleep(POLL_INTERVAL);
        }
        unsafe { ffi::ws_client_close(fd) };
    }

    // unreachable, but documents ownership intent if the outer loop is ever
    // given an exit condition.
    #[allow(unreachable_code)]
    unsafe {
        ffi::qnx_sysinfo_state_destroy(state)
    };
}
