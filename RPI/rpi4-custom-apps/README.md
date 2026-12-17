# rpi4-custom-apps

<!-- nav --> 🏠 [Project home](../../README.md) · 📁 [rpi4-setup docs](../rpi4-setup/docs/00-index.md)


Four small sysinfo-polling apps — one C++ and one Rust implementation per
target (QNX, Linux/Xen-dom0) — that periodically sample CPU/mem/uptime and
ship each sample as a JSON line to a WebSocket log-capture server running on
the host laptop. They exist to give each OS profile a live, independently
verifiable "it's alive and doing something" signal visible from the host,
without needing to be SSHed into the Pi.

## What/Why

If a Pi is booted into one of five different OSes and you're sitting at
your laptop (not plugged into serial), how do you know, at a glance,
whether it actually came up and is doing something? These apps exist to
answer exactly that: each one is a tiny, dependency-light background
process that samples CPU/mem/uptime every ~5s and pushes the result as a
single JSON line over a WebSocket to a receiver running on the host
laptop. No SSH session, no serial cable needed to see "yes, this profile is
alive right now" — just `tail -f` a log file on the laptop.

There are 4 binaries (2 languages × 2 target families), all speaking the
exact same wire protocol, so the host-side receiver and dashboard don't
care which one is reporting.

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

## Building

All four binaries are plain `Makefile`/`cargo` builds — **no CMake is
used anywhere in this repo**; the C++ apps are built with hand-written
Makefiles and the Rust apps with stock `cargo`. Everything must be built
**on the build machine** (`ssh build`), never on the Pi itself (there's no
toolchain there) or on this laptop (wrong host architecture/no QNX SDP).

The easiest path is the wrapper script, which builds every target and
reports where the binaries landed:
```sh
ssh build
cd ~/works/embedded/RPI/rpi4-setup
./scripts/build-machine/build-custom-apps.sh         # builds qnx + linux
./scripts/build-machine/build-custom-apps.sh qnx     # just the QNX pair
./scripts/build-machine/build-custom-apps.sh linux   # just the Xen-dom0/domU pair
```

### C++ / QNX (native + Hypervisor host or guest)

```sh
# must be sourced first - sets up qcc/q++ and the QNX aarch64le sysroot
source ~/qnx/sdp/qnx800/qnxsdp-env.sh
make -C rpi4-custom-apps/cpp/qnx clean all
# -> rpi4-custom-apps/cpp/qnx/sysinfo-poller-qnx  (aarch64le, dynamically linked, needs -lsocket)
```
The Makefile's actual compiler invocation (note the QNX-specific
`-Vgcc_ntoaarch64le` variant flag, required on every `qcc`/`q++` call):
```make
CXX := q++
CC  := qcc
TARGET_FLAGS := -Vgcc_ntoaarch64le
$(BIN): main.o ws_client.o sysinfo_qnx.o
	$(CXX) $(TARGET_FLAGS) -o $@ $^ -lsocket
```

### C++ / Linux (Xen dom0, domU)

```sh
# plain aarch64 cross-compiler, already set up by setup-build-machine.sh
make -C rpi4-custom-apps/cpp/linux clean all
# -> rpi4-custom-apps/cpp/linux/sysinfo-poller-linux  (aarch64 glibc executable)
```

### Rust / QNX

QNX 8.0 has no prebuilt `rust-std` for any QNX target, so this one needs
**nightly** + `-Z build-std` against the closest compatible built-in target
triple (there is no `...-qnx800` triple — `qnx710_iosock` is correct
because QNX 8.0 kept the `io-sock` networking stack from 7.1):
```sh
cd rpi4-custom-apps/rust/sysinfo_poller_qnx
QNX_CC=qcc QNX_TARGET_FLAGS=-Vgcc_ntoaarch64le \
  cargo +nightly build --release \
  --target aarch64-unknown-nto-qnx710_iosock \
  -Z build-std=std,panic_abort
# -> target/aarch64-unknown-nto-qnx710_iosock/release/sysinfo-poller-qnx
```
`build.rs` compiles `common/ws_client.c` + `common/sysinfo_qnx.c` with the
`cc` crate and links them in via FFI (`src/ffi.rs`) rather than
reimplementing WebSocket framing in pure Rust.

### Rust / Linux (Xen dom0, domU)

```sh
cd rpi4-custom-apps/rust/sysinfo_poller_linux
cargo build --release --target aarch64-unknown-linux-gnu
# -> target/aarch64-unknown-linux-gnu/release/sysinfo-poller-linux
```

## Autostart wiring per OS profile

How each binary actually gets launched on boot differs per profile — there
is no single mechanism:

| Profile | Mechanism |
|---|---|
| `qnx/native`, `qnx/hypervisor` (host/guest) | Binaries baked into the QNX IFS at `/usr/bin/sysinfo-poller-qnx-{cpp,rust}`, launched from the BSP's `board_startup.sh` (itself hooked from the BSP's own `customize_startup.sh`) — no systemd, no init scripts; QNX's IFS boot is "whatever the startup script runs" by design. See `04-qnx-native.md` for the exact buildfile wiring and the bugs hit getting this script right on real hardware. |
| `xen/dom0` | Plain systemd units, installed via [`deploy/xen-dom0/install.sh <dom0-rootfs>`](deploy/xen-dom0/install.sh), which copies both Linux binaries to `/usr/local/bin/sysinfo-poller-linux-{cpp,rust}` and symlinks `sysinfo-poller-{cpp,rust}.service` into `multi-user.target.wants/`. |
| `xen/domu` (guest1, and any future guest) | Same two Linux binaries, but [`deploy/xen-domu/install.sh <rootfs> <guest-name>`](deploy/xen-domu/install.sh) renders the `.service.tmpl` templates with `Environment=SYSINFO_POLLER_SOURCE=xen-domu-<guest-name>-{cpp,rust}` baked in, so one guest's logs are never confused with dom0's or another guest's — without a separate build. |
| `linux/prebuilt`, `linux/custom` | Not currently wired up — these profiles predate the custom-apps project and already have their own health checks (`rpi status`, `ssh ... uname -a`); see `11-second-pi.md` for why adding a log-capture source here would need a hostname/serial suffix first anyway. |

Example dom0 systemd unit (`deploy/xen-dom0/sysinfo-poller-cpp.service`):
```ini
[Unit]
Description=RPi4 Xen dom0 sysinfo-poller (C++)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=/usr/local/bin/sysinfo-poller-linux-cpp
Restart=on-failure
RestartSec=5
```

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

## Troubleshooting / common pitfalls

| Symptom | Likely cause | Fix |
|---|---|---|
| `qnxsdp-env.sh: command not found` or `q++`/`qcc` not found | forgot to `source ~/qnx/sdp/qnx800/qnxsdp-env.sh` before building, or sourced it from a non-bash shell | re-source it in a `bash` shell (the build machine's login shell is fish, which cannot `source` it) |
| Rust QNX build fails with "can't find crate for `std`" | built with stable instead of nightly, or omitted `-Z build-std` | must be `cargo +nightly build ... -Z build-std=std,panic_abort`; there is no prebuilt std for any QNX target |
| Rust QNX build fails looking for target `aarch64-unknown-nto-qnx800*` | a nonexistent target triple was guessed instead of the real one | use `aarch64-unknown-nto-qnx710_iosock` — QNX 8.0 kept the io-sock stack from 7.1, no `qnx800` triple exists |
| New binary deployed but the app on the Pi still behaves like the old one | binary copied into a profile's **staging** `tftp/`/`rootfs/` but `switch-os.sh to <profile>` never re-run | always re-run the profile switch after any rebuild, even for an already-active profile — see `12-setup-and-bringup-guide.md` "Universal model" |
| `cpu_pct` shows ~400% on QNX apps | known cosmetic bug reading QNX's per-CPU (4-core) stats, not a build or deploy problem | see `04-qnx-native.md` "Known remaining issues" — not build-related, safe to ignore for now |
| A domU guest's log file never gets fresh lines | `deploy/xen-domu/install.sh` wasn't re-run after the guest's rootfs was rebuilt/recreated, so the systemd units (and `SYSINFO_POLLER_SOURCE` env) aren't present | re-run `install.sh <rootfs> <guest-name>` against the current guest rootfs before next boot |
| Host never sees any log lines for a profile at all | `rpi-log-capture.service` not running, or the app can't reach `192.168.0.5:8765` from the Pi's network namespace (e.g. domU with proxy-ARP routing misconfigured) | `systemctl status rpi-log-capture` on the host; confirm the Pi can `ping`/reach the host IP first (see `09-xen-domu-guest1.md` for the domU routing gotchas) |
