//! Xen dom0 (plain aarch64 Linux) sysinfo-poller, Rust edition. Same
//! behavior as ../../cpp/linux/main.cpp: samples CPU/mem/uptime from /proc
//! every 5s and ships JSON lines to the host log-capture server, with
//! auto-reconnect.
mod ws_client;

use std::fs;
use std::thread::sleep;
use std::time::Duration;
use ws_client::WsClient;

const HOST: &str = "192.168.0.5"; // this dev laptop
const PORT: u16 = 8765;
const DEFAULT_SOURCE: &str = "xen-dom0-rust";
const POLL_INTERVAL: Duration = Duration::from_secs(5);

// Same binary runs unmodified on dom0 and any domU guest (both are plain
// aarch64 Linux) - override the log-capture source label per deployment via
// env var instead of building a separate binary per domain.
fn source_label() -> String {
    std::env::var("SYSINFO_POLLER_SOURCE").unwrap_or_else(|_| DEFAULT_SOURCE.to_string())
}

#[derive(Default, Clone, Copy)]
struct CpuTimes {
    total: u64,
    idle: u64,
}

fn read_cpu_times() -> Option<CpuTimes> {
    let content = fs::read_to_string("/proc/stat").ok()?;
    let line = content.lines().next()?;
    let mut fields = line.split_whitespace();
    if fields.next()? != "cpu" {
        return None;
    }
    let nums: Vec<u64> = fields.filter_map(|s| s.parse().ok()).collect();
    if nums.len() < 8 {
        return None;
    }
    let (user, nice, system, idle, iowait, irq, softirq, steal) =
        (nums[0], nums[1], nums[2], nums[3], nums[4], nums[5], nums[6], nums[7]);
    Some(CpuTimes {
        idle: idle + iowait,
        total: user + nice + system + idle + iowait + irq + softirq + steal,
    })
}

fn read_mem_kb() -> Option<(u64, u64)> {
    let content = fs::read_to_string("/proc/meminfo").ok()?;
    let mut total = None;
    let mut avail = None;
    for line in content.lines() {
        let mut parts = line.split_whitespace();
        let key = parts.next()?;
        let val: u64 = parts.next()?.parse().ok()?;
        match key {
            "MemTotal:" => total = Some(val),
            "MemAvailable:" => avail = Some(val),
            _ => {}
        }
        if total.is_some() && avail.is_some() {
            break;
        }
    }
    Some((total?, avail?))
}

fn read_uptime_s() -> Option<f64> {
    let content = fs::read_to_string("/proc/uptime").ok()?;
    content.split_whitespace().next()?.parse().ok()
}

fn main() {
    let host = std::env::args().nth(1).unwrap_or_else(|| HOST.to_string());
    let source = source_label();
    let mut prev: Option<CpuTimes> = None;

    loop {
        let mut client = match WsClient::connect(&host, PORT, "/") {
            Ok(c) => c,
            Err(e) => {
                eprintln!("xen-dom0-poller(rust): connect to {host}:{PORT} failed ({e}), retrying in 5s");
                sleep(Duration::from_secs(5));
                continue;
            }
        };
        if let Err(e) = client.send_hello(&source) {
            eprintln!("xen-dom0-poller(rust): hello failed ({e}), reconnecting");
            sleep(Duration::from_secs(5));
            continue;
        }
        println!("xen-dom0-poller(rust): connected to {host}:{PORT} as {source}");

        loop {
            let cur = read_cpu_times();
            let cpu_pct = match (cur, prev) {
                (Some(c), Some(p)) => {
                    let d_total = c.total.saturating_sub(p.total);
                    let d_idle = c.idle.saturating_sub(p.idle);
                    if d_total > 0 {
                        100.0 * (d_total - d_idle) as f64 / d_total as f64
                    } else {
                        0.0
                    }
                }
                _ => 0.0,
            };
            if let Some(c) = cur {
                prev = Some(c);
            }

            let (mem_total, mem_avail) = read_mem_kb().unwrap_or((0, 0));
            let mem_used = mem_total.saturating_sub(mem_avail);
            let uptime_s = read_uptime_s().unwrap_or(0.0);

            let line = format!(
                "{{\"source\":\"{source}\",\"uptime_s\":{uptime_s:.1},\"cpu_pct\":{cpu_pct:.2},\
                 \"mem_used_kb\":{mem_used},\"mem_total_kb\":{mem_total}}}"
            );

            if let Err(e) = client.send_text(&line) {
                eprintln!("xen-dom0-poller(rust): send failed ({e}), reconnecting");
                break;
            }
            sleep(POLL_INTERVAL);
        }
    }
}
