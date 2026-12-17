# Custom apps + log capture

<!-- nav --> 🏠 [Project home](../../../README.md) · 📁 [rpi4-setup](../README.md) · 📑 [Docs index](00-index.md)

## What is this, and why does it exist?

Every profile in this project proves the Pi can *boot* a given OS, but
booting alone doesn't prove the OS is actually healthy, networked, and
capable of running real user-space work — only that it reached a login
prompt. To get a continuous, independently-verifiable "yes, this profile
is alive and doing something" signal (without needing to stay SSHed/serial
-attached to the Pi all day), this project ships a tiny custom app for
each OS family: a **sysinfo-poller** that samples CPU/memory/uptime every
few seconds and streams each sample as a JSON line over a WebSocket to a
small Python server running on this host laptop. Tailing that server's log
files is the fastest way to answer "is `qnx/native` actually still doing
anything right now?" without touching the Pi at all.

There are two halves to this system:
- **The apps** (`rpi4-custom-apps/`) — one C++ and one Rust implementation
  per OS *family* (not per profile — see "Why only two pairs, not five"
  below), cross-compiled on the build machine and baked into each
  profile's image/rootfs.
- **The receiver** (`rpi4-setup/log-capture/server.py`) — a WebSocket
  server on this host laptop that accepts connections, requires each
  client to self-identify, and appends every line to a per-source rotating
  log file under `/var/log/rpi-apps/`.

## Why only two pairs of apps, not five

QNX native and QNX Hypervisor (host) are both QNX Neutrino underneath, so
they share the **`cpp/qnx` / `rust/sysinfo_poller_qnx`** pair. Xen dom0 and
any Xen domU guest (`guest1`) are both plain aarch64 Linux, so they share
the **`cpp/linux` / `rust/sysinfo_poller_linux`** pair — the same compiled
binary runs unmodified on dom0 and on `guest1`, distinguished only by an
environment variable at launch time (see "Per-guest source labeling"
below), not a separate build. Only **4 binaries total** (2 languages × 2
OS families) cover every profile with apps wired in today:

| Pair | Used by | Built with |
|---|---|---|
| `cpp/qnx` | QNX native, QNX Hypervisor host | `q++` against the QNX 8.0 SDP |
| `rust/sysinfo_poller_qnx` | QNX native, QNX Hypervisor host | `cargo +nightly ... -Z build-std`, tier-3 target |
| `cpp/linux` | Xen dom0, Xen domU (`guest1`) | `aarch64-linux-gnu-g++` |
| `rust/sysinfo_poller_linux` | Xen dom0, Xen domU (`guest1`) | `cargo build --target aarch64-unknown-linux-gnu` |

## Shared C code (`common/`)

Both languages, on both OS families, link against a small shared C library
rather than reimplementing networking/sampling twice per language:

- **`common/ws_client.{c,h}`** — a minimal, dependency-free WebSocket
  (RFC 6455) client. It is deliberately **write-only** (it never parses
  server→client frames, since this protocol is one-way telemetry) and
  built from plain POSIX sockets so the exact same source compiles
  unchanged under QNX (`qcc`/`q++`) and Linux (`gcc`/`g++`). Its real
  public API, directly from the header:
  ```c
  int ws_client_connect(const char *host, int port, const char *path);
  int ws_client_send_hello(int fd, const char *source);
  int ws_client_send_text(int fd, const char *msg, int msg_len);
  void ws_client_close(int fd);
  ```
  The Rust apps don't reimplement this either — each crate's `build.rs`
  compiles `common/ws_client.c` with the `cc` crate and calls it over FFI,
  so there is genuinely **one** WebSocket client implementation shared by
  all four binaries.
- **`common/sysinfo_qnx.{c,h}`** — QNX-specific system-info sampling,
  shared by the QNX C++ and Rust apps (the Linux pair uses
  ordinary `/proc` instead, needing no shared helper). It aggregates CPU
  busy time and private memory **per process** via QNX's documented procfs
  interface (`/proc/<pid>/as` + `devctl()`), plus total RAM from the
  syspage's `asinfo` table (`DCMD_PROC_SYSINFO`). This is explicitly an
  **approximation**, not a Linux-`/proc/meminfo` equivalent — QNX has no
  single "free/available" counter the way Linux does, so "used" here is
  the sum of each process's private (non-shared) pages. This is the
  documented root cause of the known `cpu_pct` ~400% cosmetic bug noted in
  `04-qnx-native.md` ("Known remaining issues"): a units/scaling artifact
  of summing per-core busy time across all 4 cores without normalizing by
  core count.

## Wire protocol

Every app, immediately after connecting, sends a one-time **hello frame**
identifying itself — this is mandatory, and the server rejects anything
else:
```json
{"source": "<source>"}
```
followed by one JSON sample line roughly every 5 seconds, e.g. (a real
shape, values illustrative):
```json
{"source":"qnx-native-cpp","uptime_s":58.9,"cpu_pct":399.90,"mem_used_kb":50084,"mem_total_kb":16433572}
```
`source` is a **fixed string per binary**, one of:
```
qnx-native-cpp        qnx-native-rust
qnx-hypervisor-cpp    qnx-hypervisor-rust
xen-dom0-cpp          xen-dom0-rust
xen-domu-guest1-cpp   xen-domu-guest1-rust
```
Apps reconnect automatically (5s backoff) if the host capture server is
unreachable or the connection drops — a host-side restart or a transient
network blip doesn't kill the poller, it just pauses its log until the
server comes back.

### Per-guest source labeling (one binary, many labels)

The two Linux-family binaries (`sysinfo-poller-linux-{cpp,rust}`, shared by
dom0 and every domU guest) read an optional `SYSINFO_POLLER_SOURCE`
environment variable at startup that overrides their compiled-in default
source label. This is what lets `guest1`'s systemd units report
`xen-domu-guest1-cpp`/`-rust` instead of colliding with dom0's own
`xen-dom0-cpp`/`-rust` labels, using the exact same compiled binary — no
per-guest rebuild needed. The real rendered unit (from
`deploy/xen-domu/sysinfo-poller-cpp.service.tmpl`, with `__GUEST__`
substituted by `install.sh`):
```ini
[Service]
Type=simple
Environment=SYSINFO_POLLER_SOURCE=xen-domu-guest1-cpp
ExecStart=/usr/local/bin/sysinfo-poller-linux-cpp
Restart=on-failure
RestartSec=5
```

## Building (on the build machine)

```sh
cd ~/works/embedded/RPI/rpi4-setup
scripts/build-machine/build-custom-apps.sh          # builds both families
scripts/build-machine/build-custom-apps.sh qnx      # QNX pair only
scripts/build-machine/build-custom-apps.sh linux    # Linux pair only
```

Real logic, per family, from the script itself:

- **QNX pair** — needs `$QNX_SDP/qnxsdp-env.sh` sourced first (same
  environment gotcha as every QNX build in this project — must run under
  bash, not the build machine's fish login shell):
  ```sh
  make -C "$CUSTOM_APPS/cpp/qnx" clean all
  # rust: nightly + -Z build-std, because QNX 8.0 has no prebuilt rust-std
  # for its target at all yet
  ( cd "$CUSTOM_APPS/rust/sysinfo_poller_qnx" && \
    QNX_CC=qcc QNX_TARGET_FLAGS=-Vgcc_ntoaarch64le \
    cargo +nightly build --release --target aarch64-unknown-nto-qnx710_iosock \
      -Z build-std=std,panic_abort )
  ```
  Note the target triple: `aarch64-unknown-nto-qnx710_iosock` — **not** a
  `...qnx800` target, because no such rustc target spec exists; `710_iosock`
  is simply the closest built-in spec compatible with QNX 8.0's `io-sock`
  networking stack. This is also *why* the Rust QNX app reuses the C
  `ws_client`/`sysinfo_qnx` code via FFI rather than a pure-Rust
  reimplementation — there's no mature QNX-targeting Rust networking
  ecosystem to build on yet.
- **Linux pair** — plain cross-compilation, no special flags:
  ```sh
  make -C "$CUSTOM_APPS/cpp/linux" clean all
  ( cd "$CUSTOM_APPS/rust/sysinfo_poller_linux" && \
    cargo build --release --target aarch64-unknown-linux-gnu )
  ```

Each profile's own build/deploy step is what actually gets the resulting
binary onto the Pi:
- QNX native/Hypervisor: baked directly into the IFS buildfile (see
  `04-qnx-native.md`'s `/usr/bin/sysinfo-poller-qnx-{cpp,rust}` entries).
- Xen dom0: `rpi4-custom-apps/deploy/xen-dom0/install.sh <dom0-rootfs>` —
  installs both binaries to `/usr/local/bin/`, drops in the two
  `.service` units, and symlinks them into
  `multi-user.target.wants/` directly (no separate `systemctl enable`
  step needed, since the rootfs isn't live/booted at install time):
  ```sh
  install -Dm755 cpp/linux/sysinfo-poller-linux "$ROOTFS/usr/local/bin/sysinfo-poller-linux-cpp"
  install -Dm644 deploy/xen-dom0/sysinfo-poller-cpp.service \
      "$ROOTFS/etc/systemd/system/sysinfo-poller-cpp.service"
  ln -sf ../sysinfo-poller-cpp.service \
      "$ROOTFS/etc/systemd/system/multi-user.target.wants/sysinfo-poller-cpp.service"
  ```
- Xen domU (`guest1`): `rpi4-custom-apps/deploy/xen-domu/install.sh <rootfs> <guest-name>`
  — same binaries, but renders the `.service.tmpl` files with
  `SYSINFO_POLLER_SOURCE` baked in per guest (see above). Run as
  `install.sh /srv/rpi4/xen/domu/guest1/rootfs guest1` for this guest.

## Host-side receiver (`log-capture/server.py`)

A small `asyncio` WebSocket server (the `websockets` package, in a
dedicated venv at `log-capture/venv/`). Its core allow-list and dispatch
logic, quoted directly:
```python
ALLOWED_SOURCES = {
    "qnx-native-cpp", "qnx-native-rust",
    "qnx-hypervisor-cpp", "qnx-hypervisor-rust",
    "xen-dom0-cpp", "xen-dom0-rust",
    "xen-domu-guest1-cpp", "xen-domu-guest1-rust",
}
```
```python
first = await asyncio.wait_for(ws.recv(), timeout=10)
hello = json.loads(first)
source = hello.get("source")
if source not in ALLOWED_SOURCES:
    await ws.close(code=4000, reason="unknown or missing source")
    return
```
Unknown/unlabeled sources are rejected outright (not silently dropped) —
if a new profile or guest is added, its source string **must** be added to
`ALLOWED_SOURCES` here first, or its app will connect and immediately get
closed with code `4000`. Each accepted source gets its own rotating file
logger (10MB per file, 5 backups kept):
```python
handler = logging.handlers.RotatingFileHandler(
    os.path.join(log_dir, f"{source}.log"),
    maxBytes=10 * 1024 * 1024,
    backupCount=5,
)
```
so log files live at **`/var/log/rpi-apps/<profile>-{cpp,rust}.log`** —
e.g. `/var/log/rpi-apps/qnx-native-cpp.log`,
`/var/log/rpi-apps/xen-domu-guest1-rust.log`.

### Running it

```sh
# installed as a systemd unit on this host:
systemctl status rpi-log-capture.service
journalctl -u rpi-log-capture -f          # server's own stdout/stderr log
```
The real unit (`rpi4-setup/log-capture/rpi-log-capture.service`):
```ini
[Service]
Type=simple
User=tur461
Environment=LOG_CAPTURE_DIR=/var/log/rpi-apps
ExecStart=.../venv/bin/python .../server.py --host 0.0.0.0 --port 8765
Restart=on-failure
RestartSec=2
```
Port **8765**, listening on all interfaces — every poller app connects to
this host's `192.168.0.5:8765` regardless of which profile/guest it's
running under.

### Tailing logs

```sh
# per-profile, via the project's own switch-os.sh wrapper:
cd ~/works/embedded/rpi4-setup
./switch-os.sh logs qnx/native -f
# or directly:
tail -f /var/log/rpi-apps/qnx-native-{cpp,rust}.log
# live aggregate across every active source:
scripts/common/log-dashboard.sh
```

## Troubleshooting / common pitfalls

| Symptom | Likely cause | What to check |
|---|---|---|
| App connects then immediately gets closed, code `4000` | Its `source` string isn't in `server.py`'s `ALLOWED_SOURCES` set | Add the new source string to `ALLOWED_SOURCES` and restart `rpi-log-capture.service` |
| No log file appears at all for a profile | App never managed to connect (network down, host unreachable, or the server isn't running) | `systemctl status rpi-log-capture`; confirm the Pi can reach `192.168.0.5:8765` from that profile |
| Log file exists but goes stale (no new lines) | App crashed, or the OS-level service was never started/enabled | `pidin \| grep poller` (QNX) or `systemctl status sysinfo-poller-{cpp,rust}` (Linux); check the profile's own boot log for a launch failure |
| `cpu_pct` reads absurdly high (~400%) on QNX | Known cosmetic bug: `sysinfo_qnx.c` sums per-core busy time without normalizing by the RPi4's 4 cores | Non-blocking, tracked in `04-qnx-native.md`; don't mistake it for a real hardware problem |
| QNX Rust app fails to build with a missing-target error | Used a nonexistent `...qnx800` target instead of the real tier-3 spec | Always build with `--target aarch64-unknown-nto-qnx710_iosock -Z build-std=std,panic_abort` on `+nightly` |
| `guest1`'s logs show up labeled `xen-dom0-*` instead of `xen-domu-guest1-*` | `SYSINFO_POLLER_SOURCE` wasn't actually set in the installed unit (ran the plain `xen-dom0/install.sh` against the guest rootfs by mistake) | Re-run `deploy/xen-domu/install.sh <rootfs> guest1` specifically, not the dom0 variant |
| Two profiles' logs appear interleaved/mixed in one file | Shouldn't happen — each `source` gets its own file — but double check nobody manually edited `ALLOWED_SOURCES` to reuse a label across profiles | Keep `source` strings globally unique per binary-instance, not just per OS family |
