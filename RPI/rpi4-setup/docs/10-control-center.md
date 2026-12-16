# Control center (`rpi-ctl.sh`)

<!-- nav --> 🏠 [Project home](../../../README.md) · 📁 [rpi4-setup](../README.md) · 📑 [Docs index](00-index.md)


Status: **working, hardware/build-verified.** `rpi-ctl.sh` is the single
entry point for the whole project: bootstrapping either machine from
scratch, building every component (kernel, U-Boot, QNX native/Hypervisor
IFS, Xen hypervisor/dom0, and the C++/Rust custom apps), and
switching/inspecting the Pi's boot profile - as an interactive menu or as
scriptable subcommands.

## Why

Before this, the project's logic was split across many single-purpose
scripts you had to already know existed and know which of the two machines
to run them on (`setup-host.sh`/`switch-os.sh` on this laptop; QNX `mkifs`
and Xen `make dist-xen` as commands that had only ever been run ad hoc on
the build machine, never saved as scripts). `rpi-ctl.sh` is one script that
works unmodified on **either** machine and ties all of it together,
including newly-written wrapper scripts for the QNX/Xen build steps that
previously only existed as one-off shell commands.

## Role detection

```
ROLE=$(detect_role)   # host | build | unknown, overridable via ROLE=host|build
```
- `host`: this laptop — has `/srv/rpi4` (TFTP/NFS root). Owns profile
  switching (`switch-os.sh`) and host bootstrap (`setup-host.sh`).
- `build`: the Ubuntu cross-build machine — has `~/qnx/sdp` or
  `~/works/embedded/rpi-linux`. Owns all compilation.

When `rpi-ctl.sh` runs with `ROLE=host` and you ask for a **build** action,
it transparently proxies the same command over
`ssh $BUILD_HOST "cd ~/works/embedded/RPI/rpi4-setup && ..."` — the exact
checkout kept in sync via `scripts/common/sync-to-build-machine.sh`. You
never need to remember which machine a given step belongs to; just run
`./rpi-ctl.sh` from wherever you are.

## Usage

```
./rpi-ctl.sh                        interactive menu (recommended)
./rpi-ctl.sh info                   show detected role + key paths
./rpi-ctl.sh bootstrap              bootstrap THIS machine from scratch
./rpi-ctl.sh switch <args>          = ./switch-os.sh <args> (host-only)
./rpi-ctl.sh build <target> [args]  kernel|uboot|qnx-native|qnx-hypervisor|
                                     xen|xen-dom0-kernel|xen-dom0-dtb|
                                     xen-dom0-blob|apps
./rpi-ctl.sh sync                   push rpi4-setup/custom-apps/docs to the
                                     build machine
./rpi-ctl.sh verify [serial]        host-only: smoke-test services +
                                     active profile's app-log freshness
./rpi-ctl.sh dashboard [-f]         host-only: live aggregate view of every
                                     connected app's latest sample
./rpi-ctl.sh backup <profile> [--tftp-only]   host-only: snapshot a profile
                                     to a timestamped tarball
./rpi-ctl.sh restore <archive> [profile]      host-only: restore a backup
                                     (optionally under a different profile
                                     name, for side-by-side comparison)
```

The interactive menu mirrors these 1:1 (profile switching nests
`switch-os.sh`'s own submenu: list/current/to/status/logs).

## New scripts this introduced (previously only ad-hoc commands)

- `scripts/build-machine/bootstrap.sh` — full "from scratch" Ubuntu
  build-machine setup: apt packages for kernel+U-Boot+Xen builds, Rust
  cross toolchain (`aarch64-unknown-linux-gnu` target + nightly +
  `rust-src` for the QNX tier-3 target), clones `rpi-linux` and `xen`
  source. **Cannot** automate the QNX SDP/BSP install itself (license-gated,
  needs your myQNX account via QNX Software Center) — checks for it and
  tells you if it's missing.
- `scripts/build-machine/env.sh` — shared path config (`WORK`, `QNX_SDP`,
  `XEN_SRC`, etc.), sourced by the other build-machine scripts.
- `scripts/build-machine/build-custom-apps.sh` — builds all 4 custom-app
  binaries (C++ + Rust, for both the QNX family and the Linux/Xen family).
  Mirrors each Makefile/`Cargo.toml` exactly; notably the QNX Rust target
  is `aarch64-unknown-nto-qnx710_iosock` (no `...qnx800` target exists in
  rustc yet — this is the closest tier-3 spec compatible with QNX 8.0's
  io-sock networking stack), built via `-Z build-std` on nightly since QNX
  8.0 has no prebuilt `rust-std` for it.
- `scripts/qnx/build-ifs.sh native|hypervisor` — builds a QNX IFS via
  `mkifs`, reverse-engineered from `$QNX_SDP/bsp/images/Makefile`'s own
  `ifs-rpi4.raw` target: requires `-r../prebuilt` (NOT the default
  `../install` — a known gotcha, `../install` is missing
  `startup-bcm2711-rpi4`), and a throwaway copy of the build file with
  `u reg` rewritten to `u arg` (the U-Boot `go`-bootable `.raw` variant's
  startup convention). Verified this session: rebuilt both
  `ifs-rpi4.raw` and `ifs-rpi4-hypervisor.raw` cleanly, byte-identical in
  size to the previously hardware-verified images.
- `scripts/xen/build-xen.sh` — builds the Xen hypervisor binary
  (`CROSS_COMPILE=aarch64-linux-gnu- HOSTCC=gcc HOSTCXX=g++ make dist-xen`
  — `HOSTCC`/`HOSTCXX` must be forced native or Xen cross-compiles its own
  host build tools, which then fail to execute; this was the original
  dom0-bring-up gotcha, now captured in a script instead of tribal
  knowledge).
- `scripts/common/verify.sh` — host-only smoke test: checks
  `tftpd`/`nfs-server`/`rpi-log-capture` service health, confirms a
  `.profile` marker exists for the (optionally per-serial) live TFTP root,
  and — for profiles with known app log sources — confirms each one's
  capture-server log file was updated within `MAX_AGE_S` (default 90s).
  Meant to be run right after `switch-os.sh to <profile>` + a power-cycle,
  so you get a clear pass/fail instead of eyeballing `tail`.
- `scripts/common/log-dashboard.sh` — host-only live/one-shot aggregate
  view: prints the most recent sample (uptime/cpu%/mem) from every
  `*.log` currently under `/var/log/rpi-apps/`, regardless of which
  profile is active, with `-f` for a `watch`-style auto-refresh.
- `scripts/common/backup-profile.sh` / `restore-profile.sh` — snapshot a
  `/srv/rpi4/<profile>` directory (optionally `tftp/` only, for a fast
  config-only backup) to a timestamped tarball under
  `/srv/rpi4-backups/`, and restore it later — optionally under a
  different profile name, so you can keep an experiment's result
  side-by-side with the original instead of overwriting it.

## Verified this session

- `./rpi-ctl.sh build qnx-native` and `build qnx-hypervisor`, run from the
  HOST, correctly proxied over ssh and rebuilt both IFS images on the build
  machine (37,366,164 bytes each, matching the known-good hardware-verified
  images).
- `./rpi-ctl.sh build apps` built all four custom-app binaries cleanly in
  one pass (`sysinfo-poller-qnx` ×2 languages, `sysinfo-poller-linux` ×2
  languages).
- `./rpi-ctl.sh switch list/current/status/logs` (delegating to
  `switch-os.sh`) all behave identically to calling `switch-os.sh` directly.
- `./rpi-ctl.sh info` correctly reports `role: host` on this laptop.
- `./rpi-ctl.sh verify` on the live `qnx/hypervisor` profile: all service
  checks pass; correctly reports "no known app logs" for that profile
  (it has none registered, by design — host-mode only, no guest apps yet).
  Also verified against `qnx/native` with its (intentionally stale, from
  an earlier session) logs: correctly flags them as stale past the
  default 90s threshold and exits 1.
- `./rpi-ctl.sh dashboard` correctly aggregates the latest sample from
  every `*.log` under `/var/log/rpi-apps/` in one table.
- `./rpi-ctl.sh backup qnx/native --tftp-only` and the matching
  `restore ... qnx/native-test-restore` round-tripped correctly (tarball
  created, contents verified, restored under a different profile name
  without touching the original, then cleaned up).

## Not yet exercised this session

- `./rpi-ctl.sh bootstrap` on a genuinely fresh build machine (the real
  build machine already had everything from prior sessions — the script's
  individual `apt-get install`/clone steps are each idempotent and were
  spot-checked, but a true from-scratch run hasn't been done).
- `build xen` / `build xen-dom0-*` (not re-run this session since dom0 is
  already hardware-verified and rebuilding isn't necessary right now) —
  the commands match exactly what the original dom0 bring-up used, per
  `docs/05-xen-dom0.md`.
