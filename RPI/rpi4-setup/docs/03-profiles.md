# Profiles

<!-- nav --> 🏠 [Project home](../../../README.md) · 📁 [rpi4-setup](../README.md) · 📑 [Docs index](00-index.md)


## What/Why

A "profile" here is one complete, self-contained OS environment the Pi can
boot into: a TFTP payload (firmware files + bootloader + OS image) plus,
where relevant, an NFS-exported root filesystem or storage area. Profiles
live side by side on disk under `/srv/rpi4/`, and exactly one of them is
"live" (actually served to the Pi) at any moment. Switching which one is
live is a **file copy**, not a rebuild — that's the whole point: you can
have five different operating systems fully built and staged simultaneously,
and move between them in the time it takes `rsync` to copy a few dozen
megabytes, followed by a power cycle.

This file documents that layout precisely, because almost every confusing
bug in this project (see `04-qnx-native.md` bug #9, and the troubleshooting
section below) traces back to misunderstanding **which of two directories
is which**.

## The two-tier layout: staging vs. live

```
/srv/rpi4/
├── linux/
│   ├── prebuilt/
│   │   ├── tftp/        <- STAGING copy #1 (prebuilt Raspberry Pi OS kernel)
│   │   └── rootfs/      <- NFS-exported root (Raspberry Pi OS userspace)
│   └── custom/
│       ├── tftp/        <- STAGING copy #2 (hand-built mainline kernel + U-Boot)
│       └── rootfs/      <- NFS-exported root (custom userspace)
├── qnx/
│   ├── native/
│   │   ├── tftp/        <- STAGING copy #3 (QNX IFS image + firmware + U-Boot)
│   │   └── rootfs/      <- NFS export for POST-BOOT storage only (fs-nfs3), NOT boot root
│   └── hypervisor/
│       ├── tftp/        <- staged but UNUSED for boot (this profile boots from SD card)
│       └── rootfs/      <- NFS export for guest .ifs/.qvmconf + guest disk image
├── xen/
│   ├── dom0/
│   │   ├── tftp/        <- STAGING copy #4 (combined Xen+dom0-kernel blob + firmware)
│   │   └── rootfs/      <- NFS-exported true root (dom0 Linux userspace)
│   └── domu/
│       └── guest1/
│           └── rootfs/  <- NFS-exported root for the Xen guest VM
│
└── tftp/                <- *** THE LIVE TFTP ROOT *** (what in.tftpd actually serves)
    └── .profile          <- plain-text marker: which profile is currently live
```

Every `<profile>/tftp/` directory above is a **full, independent copy** of
everything the firmware needs (bootcode, `start4.elf`, `fixup4.dat`,
`config.txt`, `cmdline.txt`, the DTB + `ostype-*` overlay, `u-boot.bin`,
and the OS payload itself) — not just the files unique to that OS. This is
deliberate: `use-profile.sh` makes the live root an exact mirror
(`rsync -a --delete`) of one profile's staging directory, so if profiles
only stored their *differences*, a switch could leave stale files from the
previous profile mixed in, silently. Full copies cost disk space; they buy
certainty that "what's live" and "what's staged" are byte-identical after
every switch, nothing more, nothing less.

**The single most important fact in this entire doc tree:** rebuilding or
editing files inside `/srv/rpi4/<profile>/tftp/` has **zero effect on the
board** until something re-syncs them into `/srv/rpi4/tftp/`. There is no
symlink, no bind mount, no live link of any kind between the two — it's a
one-shot copy, run on demand.

## `use-profile.sh` — the actual sync mechanism

This is the low-level script everything else wraps. Its entire logic,
verbatim:

```sh
#!/usr/bin/env bash
# Choose which profile the Pi boots: copies /srv/rpi4/<profile>/tftp into the live TFTP root.
# Usage: ./use-profile.sh linux/prebuilt|linux/custom|qnx/native|qnx/hypervisor|xen/dom0|<any profile> [<8-hex-serial>]
#   no serial : single-Pi layout, files go to /srv/rpi4/tftp/   (EEPROM TFTP_PREFIX=0)
#   serial    : multi-Pi layout, files go to /srv/rpi4/tftp/<serial>/  (EEPROM TFTP_PREFIX=1);
#               the serial is the last 8 hex digits of the Pi's serial (`grep Serial /proc/cpuinfo`)
set -euo pipefail
P=${1:?profile name (linux/prebuilt|linux/custom|qnx/native|qnx/hypervisor|xen/dom0|...)}
SER=${2:-}
SRC=/srv/rpi4/$P/tftp/
DST=/srv/rpi4/tftp${SER:+/$SER}
[ -d "$SRC" ] || { echo "no such profile: $P"; exit 1; }
mkdir -p "$DST"
rsync -a --delete "$SRC" "$DST/"
echo "$P" > "$DST/.profile"
echo "TFTP root ${SER:+($SER) }now serves profile: $P"
```

Three things to notice, because they explain a lot of this project's
behavior:

1. **`rsync -a --delete`** — anything in the live root that isn't in the
   source profile's staging dir gets *removed*. This is what guarantees no
   cross-profile file leakage, but also means the live root is never a
   place to manually drop one-off files — they'll vanish on the next
   switch.
2. **The `.profile` marker** — a single-line text file recording which
   profile name was last synced in. This is how every status command
   (`switch-os.sh status`, `rpi-ctl.sh info`, `rpi status`) knows what's
   currently live without re-deriving it from file contents.
3. **The optional serial argument** — this project is architected to
   support a *second physical Pi* from day one (see `11-second-pi.md`):
   passing an 8-hex-digit serial suffix switches to the **multi-Pi TFTP
   layout** (`TFTP_PREFIX=1` in EEPROM config, each Pi's firmware requests
   files under its own `/<serial>/` subdirectory instead of the shared
   root), so two physical boards can run two completely different
   profiles off the same TFTP server without colliding.

## `switch-os.sh` — the everyday wrapper

`switch-os.sh` adds profile *discovery*, status reporting, and app-log
tailing on top of `use-profile.sh`, so you never have to remember the
directory layout or systemd unit names by hand:

```sh
./switch-os.sh list                  # every known profile + which is active (marked with *)
./switch-os.sh current [serial]      # just the active profile name
./switch-os.sh to <profile> [serial] # calls use-profile.sh, then reminds you to power-cycle
./switch-os.sh status                # tftpd/nfs-server/rpi-log-capture health + active profile
                                      #   + last line of each registered app log for that profile
./switch-os.sh logs <profile> [-f]   # tail (optionally follow) that profile's capture-server logs
```

Profile discovery is itself dynamic, not a hardcoded list — it finds any
`tftp/` directory exactly three levels under `/srv/rpi4`:

```sh
discover_profiles() {
  # any "tftp" directory three levels under $RPI_ROOT (e.g. qnx/native/tftp)
  find "$RPI_ROOT" -mindepth 3 -maxdepth 3 -type d -name tftp 2>/dev/null \
    | sed -e "s#^$RPI_ROOT/##" -e 's#/tftp$##' | sort
}
```

This is why `xen/domu/guest1` (four path segments, `rootfs` only, no
`tftp/`) does **not** show up in `switch-os.sh list` — it isn't a
bootable/switchable TFTP profile at all, it's a Xen *guest* whose rootfs is
NFS-exported to the `xen/dom0` host, started by `xl create` from inside
dom0, not by the board's own firmware/U-Boot chain. Don't expect
`switch-os.sh to xen/domu/guest1` to work; see `09-xen-domu-guest1.md`.

Per-profile app-log registrations (used by `status`/`logs`) are a small
static table inside the script:

```sh
declare -A PROFILE_LOGS=(
  [linux/prebuilt]=""
  [linux/custom]=""
  [qnx/native]="qnx-native-cpp qnx-native-rust"
  [qnx/hypervisor]=""
  [xen/dom0]="xen-dom0-cpp xen-dom0-rust xen-dom0"
  [xen/domu]=""
)
```

A profile with an empty string here (e.g. `qnx/hypervisor`) simply has no
custom app wired to report over the log-capture WebSocket yet — `status`
correctly says so instead of silently showing nothing.

## Current profiles at a glance

| Profile | Boot mechanism | NFS role | Status |
|---|---|---|---|
| `linux/prebuilt` | TFTP kernel, NFS-root | true boot root | working, baseline |
| `linux/custom` | TFTP kernel, NFS-root | true boot root | working, default/active baseline |
| `qnx/native` | TFTP IFS image (`qnxboot`) | post-boot extra storage only (`fs-nfs3`) | working, hardware-verified |
| `qnx/hypervisor` | **SD card**, not TFTP | post-boot guest storage + guest image | host+guest working, hardware-verified |
| `xen/dom0` | TFTP combined Xen+kernel blob (`xenboot`) | true boot root (dom0 Linux) | working, hardware-verified |
| `xen/domu/guest1` | started by `xl` from inside dom0, not board firmware | true boot root (guest Linux), routed networking | working, hardware-verified |

`/etc/exports` already has entries for every `rootfs` dir above. The two
QNX rootfs dirs are bind-mounted from a dedicated spare partition
(`/mnt/data/rpi4-qnx-nfs/{native,hypervisor}`, see `/etc/fstab`) rather than
living directly under `/srv/rpi4`, specifically because they are **not**
boot roots and shouldn't share the same mount/export semantics as the
Linux/Xen true-NFS-root profiles.

## Worked example: switching to QNX native

```sh
cd ~/works/embedded/rpi4-setup
./switch-os.sh list
#   linux/prebuilt
#   * linux/custom          <- currently live
#   qnx/native
#   qnx/hypervisor
#   xen/dom0

./switch-os.sh to qnx/native
# TFTP root now serves profile: qnx/native
#
# >>> Power-cycle the Pi now to boot into 'qnx/native'.
# >>> Capture live logs with: ./switch-os.sh logs qnx/native -f

# (physically power-cycle, or `rpi reboot` if the current OS is SSH-reachable)

./switch-os.sh status
# == TFTP/NFS services ==
#   tftpd: active
#   nfs-server: active
#   rpi-log-capture: active
#
# == Active profile ==
# Active profile: qnx/native
#
# == Recent app log activity (profile: qnx/native) ==
# --- qnx-native-cpp.log (last line) ---
# {"source":"qnx-native-cpp", ...}
```

## Troubleshooting / common pitfalls

- **"I rebuilt it but nothing changed"** — by far the most common mistake
  in this project (cost an entire debugging session on `qnx/native`, see
  `04-qnx-native.md` bug #9). You rebuilt into
  `/srv/rpi4/<profile>/tftp/` (staging) but never re-ran
  `switch-os.sh to <profile>` to resync the live root — **even if that
  profile was already active**, since the sync is one-shot, not a live
  link. Always re-run the switch command after every rebuild.
- **Never hand-copy into `/srv/rpi4/tftp/` directly.** It bypasses the
  `.profile` marker update and the `rsync --delete` safety net, and
  silently drifts the staging and live copies apart — the exact mistake in
  bug #9 above.
- **`./switch-os.sh to <profile>` errors "Unknown profile"** — it only
  recognizes directories matching `discover_profiles()`'s `tftp/`-three-
  levels-deep pattern. Check for a typo, and remember `xen/domu/guest1` is
  intentionally not discoverable this way (see above).
- **Permission errors running `use-profile.sh`/`switch-os.sh to`** —
  `/srv/rpi4/tftp/` is typically root-owned; run via `rpi-ctl.sh switch to
  <profile>` → `sudo ./switch-os.sh ...`, or `sudo` directly, consistent
  with how `rpi profile` already invokes `sudo "$HERE/use-profile.sh"`.
- **Board boots the previous profile, no errors anywhere** — before
  debugging anything else, `cat /srv/rpi4/tftp/.profile` to confirm the
  live root really did get updated, then `md5sum` the staging vs. live
  copy of the key boot artifact (IFS image / kernel8.img / Xen blob) to
  rule out a stale sync.
- **Disk space pressure** — because every profile is a full, independent
  `tftp/` copy (not a diff), adding more profiles or keeping backups
  (`rpi-ctl.sh backup <profile>`) consumes real disk linearly; check
  `df -h /srv` before assuming a sync failure is a bug.
