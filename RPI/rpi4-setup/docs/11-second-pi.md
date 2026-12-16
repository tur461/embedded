# 11 Adding a second physical Pi

<!-- nav --> 🏠 [Project home](../../../README.md) · 📁 [rpi4-setup](../README.md) · 📑 [Docs index](00-index.md)


This project has only ever run against **one** RPi4. The mechanics for a
second Pi already exist (`new-profile.sh`, `use-profile.sh`'s per-serial
TFTP directories, `rpi_docs/16-new-setup-and-new-pis.md` section B) but have
**never been exercised against real second hardware** — this doc is the
concrete checklist for when a second Pi is available, scoped to *this*
project's full multi-OS matrix (not just plain Linux, which
`rpi_docs/16` already covers).

## What already exists and is believed to work

- `use-profile.sh <profile> <serial8>` — copies a profile's `tftp/` into
  `/srv/rpi4/tftp/<serial8>/` instead of the single-Pi root. This only
  requires the target Pi's EEPROM to have `TFTP_PREFIX=1` set (see
  [14](../../rpi_docs/14-eeprom-ipl-firmware.md) in `rpi_docs`).
- `new-profile.sh <name> <ip> --from <profile> --host <hostname>` —
  clones a **Linux** profile's rootfs for a second Pi with its own
  IP/hostname/NFS export. Explicitly marked "written, not run" in
  `rpi_docs/16-new-setup-and-new-pis.md` §B.

## What's untested / not yet designed for a second Pi

1. **`new-profile.sh` only clones Linux profiles.** It assumes
   `/srv/rpi4/<FROM>/rootfs/etc` exists, which is true for `linux/*` but
   not for `qnx/native`, `qnx/hypervisor`, or `xen/dom0` (QNX IFS images
   and the Xen dom0 blob don't have a traditional writable `rootfs/etc` in
   the same sense — QNX's `rootfs` here is an NFS *storage* mount, and
   Xen's dom0 rootfs is a single shared Linux rootfs). Cloning a
   QNX/Xen profile for a second Pi needs either:
   - a straight `rsync` of `tftp/` + `rootfs/` (no `finalize-profile.sh`
     equivalent exists for QNX/Xen — they don't carry per-Pi
     hostname/fstab state the way Linux profiles do), or
   - a small QNX/Xen-aware variant of `new-profile.sh` if genuinely
     independent per-Pi state (hostname, storage mount point) is needed.
2. **Log-capture source names collide across Pis.** `ws_client.c`
   currently sends a fixed `source` string (e.g. `qnx-native-cpp`) with no
   per-Pi distinguishing tag, and `rpi-log-capture.service` writes one log
   file per `source`. Two Pis running the same profile would interleave
   into the same log file. Needs a `source` suffix (e.g. hostname/serial)
   before a second Pi runs the same OS profile concurrently with the
   first.
3. **`rpi-ctl.sh switch`/`switch-os.sh`** have no concept of "which Pi" —
   they always act on `/srv/rpi4/tftp/` (single-Pi layout). Multi-Pi
   support would need a `--serial <serial8>` passthrough into
   `use-profile.sh`'s existing per-serial directory support.
4. **DHCP/IP assignment** for a second Pi is manual (static IP passed to
   `new-profile.sh`, or a router/DHCP reservation keyed on the Pi's MAC) —
   not automated anywhere in these scripts.

## Checklist for when a second Pi is physically available

- [ ] Find its serial: boot it once (any SD card/OS) and
      `grep Serial /proc/cpuinfo`, take the last 8 hex digits.
- [ ] Set `TFTP_PREFIX=1` (and `TFTP_IP=<server>`) in its EEPROM config,
      apply via `rpi eeprom` or an Imager-written bootloader-config SD
      ([14](../../rpi_docs/14-eeprom-ipl-firmware.md)).
- [ ] Decide which profile to boot it into first (recommend `linux/custom`
      — the only profile with a tested clone path).
- [ ] `sudo ./new-profile.sh <name> <ip> --from linux/custom --host <hostname>`
- [ ] `sudo ./use-profile.sh <name> <serial8>`
- [ ] Add `Host <hostname>` to `~/.ssh/config`, verify boot + SSH.
- [ ] If/when extending to QNX or Xen profiles on this second Pi: first
      address items 1–3 above (source-name tagging at minimum, since both
      Pis would otherwise clobber each other's capture logs).
- [ ] Update this checklist with what was actually verified, and move the
      relevant parts of "untested" above into "believed to work" or file
      follow-up todos for what's still missing.

## See also

- [`rpi_docs/16-new-setup-and-new-pis.md`](../../rpi_docs/16-new-setup-and-new-pis.md)
  §B — the original multi-Pi design notes (Linux-only, "written not run").
- [`03-profiles.md`](03-profiles.md) — the profile layout these scripts
  operate on.
- [`07-custom-apps.md`](07-custom-apps.md) — the `ws_client`/log-capture
  pipeline referenced in item 2 above.
