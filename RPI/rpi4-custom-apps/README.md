# rpi4-custom-apps

<!-- nav --> 🏠 [Project home](../../README.md) · 📁 [rpi4-setup docs](../rpi4-setup/docs/00-index.md)


Four small sysinfo-polling apps — one C++ and one Rust implementation per
target (QNX, Linux/Xen-dom0) — that periodically sample CPU/mem/uptime and
ship each sample as a JSON line to a WebSocket log-capture server running on
the host laptop. They exist to give each OS profile a live, independently
verifiable "it's alive and doing something" signal visible from the host,
without needing to be SSHed into the Pi.

Full narrative/design doc:
[`../rpi4-setup/docs/07-custom-apps.md`](../rpi4-setup/docs/07-custom-apps.md).
Build them all via the control center:
[`../rpi4-setup/rpi-ctl.sh`](../rpi4-setup/rpi-ctl.sh) `build apps`
(wraps [`../rpi4-setup/scripts/build-machine/build-custom-apps.sh`](../rpi4-setup/scripts/build-machine/build-custom-apps.sh)).

## Layout

| Path | What |
|---|---|
| [`common/ws_client.{c,h}`](common/ws_client.h) | Minimal, dependency-free WebSocket (RFC 6455) client — write-only (no need to parse server→client frames). Hand-rolled POSIX sockets, builds unchanged under QNX (`qcc`/`q++`) and Linux (`gcc`/`g++`); linked into the Rust apps too via each crate's `build.rs` + `cc`. |
| [`common/sysinfo_qnx.{c,h}`](common/sysinfo_qnx.h) | QNX-specific system-info sampling helpers (CPU/mem/uptime via QNX syspage/proc APIs) shared by the QNX C++ and Rust apps. |
| [`cpp/qnx/`](cpp/qnx/) | C++ sysinfo-poller for QNX native + QNX Hypervisor host, built with `q++` against the QNX 8.0 SDP. Binary: `sysinfo-poller-qnx` (wired into the QNX IFS at `/usr/bin/`, autostarted via `board_startup.sh`). |
| [`cpp/linux/`](cpp/linux/) | C++ sysinfo-poller for Xen dom0 (plain aarch64 Linux), cross-built with `aarch64-linux-gnu-g++`. Binary: `sysinfo-poller-linux`. |
| [`rust/sysinfo_poller_qnx/`](rust/sysinfo_poller_qnx/) | Rust sysinfo-poller for QNX. Reuses `common/*.c` via FFI (`build.rs` compiles them with `cc`). Built for the tier-3 target `aarch64-unknown-nto-qnx710_iosock` via `cargo -Z build-std` (QNX 8.0's io-sock networking stack; *not* a nonexistent `...qnx800` target — see `build-custom-apps.sh` for the exact invocation). |
| [`rust/sysinfo_poller_linux/`](rust/sysinfo_poller_linux/) | Pure-Rust sysinfo-poller for Xen dom0/Linux, `--target aarch64-unknown-linux-gnu`. |
| [`deploy/xen-dom0/`](deploy/xen-dom0/) | `install.sh` + systemd units (`sysinfo-poller-{cpp,rust}.service`) that drop the two Linux binaries and matching units into a dom0 rootfs and enable them under `multi-user.target`. |
| [`deploy/xen-domu/`](deploy/xen-domu/) | Same binaries, but `install.sh <rootfs> <guest-name>` renders the two `.service.tmpl` files with `Environment=SYSINFO_POLLER_SOURCE=xen-domu-<guest-name>-{cpp,rust}` baked in, so one domU guest's logs are distinguishable from another's (or from dom0's) without a separate build — see `../rpi4-setup/docs/09-xen-domu-guest1.md`. |

## Wire protocol

Each app, on connect, sends a one-time hello frame identifying itself:

```
{"source": "<source>"}
```

followed by a JSON sample line every ~5s, e.g.:

```json
{"source":"qnx-native-cpp","uptime_s":58.9,"cpu_pct":399.90,"mem_used_kb":50084,"mem_total_kb":16433572}
```

`source` is currently a **fixed string per binary** (`qnx-native-cpp`,
`qnx-native-rust`, `xen-dom0-cpp`, `xen-dom0-rust`, plus the dom0 kernel's
own `xen-dom0` entry) — see
[`../rpi4-setup/docs/11-second-pi.md`](../rpi4-setup/docs/11-second-pi.md)
for why this will need a per-Pi suffix before a second physical Pi runs the
same profile concurrently.

The two `cpp/linux`/`rust/sysinfo_poller_linux` binaries (shared by dom0 and
any domU guest, since both are plain aarch64 Linux) read an optional
`SYSINFO_POLLER_SOURCE` env var at startup to override their compiled-in
default source label — this is how `deploy/xen-domu/install.sh` gives each
domU guest its own `xen-domu-<guest-name>-{cpp,rust}` label from the exact
same binary used by dom0, without a separate per-guest build.

Apps reconnect automatically (5s backoff) if the host capture server is
unreachable or the connection drops, so a host-side restart or transient
network blip doesn't kill them.

## Host-side receiver

Logs land in `/var/log/rpi-apps/<source>.log` (one file per `source`,
newline-delimited JSON), written by `rpi-log-capture.service` — see
[`../rpi4-setup/log-capture/server.py`](../rpi4-setup/log-capture/server.py).
Tail/follow them via
[`../rpi4-setup/switch-os.sh`](../rpi4-setup/switch-os.sh) `logs <profile> [-f]`,
or get a live aggregate dashboard via
[`../rpi4-setup/scripts/common/log-dashboard.sh`](../rpi4-setup/scripts/common/log-dashboard.sh).
