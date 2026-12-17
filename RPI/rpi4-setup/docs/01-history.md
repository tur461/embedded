# History

<!-- nav --> 🏠 [Project home](../../../README.md) · 📁 [rpi4-setup](../README.md) · 📑 [Docs index](00-index.md)


This is a **narrative, not a how-to**: it exists so a newcomer (or a future
session) understands *why* the project's architecture looks the way it
does, in the order decisions were actually made — including the detours and
dead ends. For "just tell me the commands", see
`12-setup-and-bringup-guide.md` instead; for the system as it exists today,
see `03-profiles.md` and `10-control-center.md`.

## 1. Initial TFTP/NFS/Linux netboot bring-up
- Set up this laptop as TFTP (hpa tftpd) + NFS server for an RPi4 Model B.
  The motivation for netboot at all, instead of just flashing an SD card
  like most RPi projects: an SD card means every kernel/rootfs change is a
  flash-and-reflash cycle (slow, and SD cards wear out under frequent
  rewrites). Network boot turns "change the kernel, test it" into "copy a
  file over SSH, power-cycle" — which matters a lot once the project grew
  into juggling five different OS profiles.
- Built mainline kernel + overlays, U-Boot, wired NFS-root boot. Documented in
  `rpi_docs/00-quickstart.md` onward. Resulted in a working `linux/custom`
  profile — this has remained the stable baseline throughout everything
  below, and the profile every other OS's bring-up was cross-checked
  against ("does the board/network/host still work at all if I switch back
  to Linux?").
- Along the way: `rpi` CLI wrapper created (`rpi profile|reboot|uboot|term|log|status`)
  so that day-to-day commands didn't require remembering directory layouts
  or raw `ssh`/`scp` invocations; `serial.sh`/`uboot-interrupt.py` for
  serial automation (reliably catching the ~3s U-Boot autoboot window
  without a human watching a terminal); EEPROM bootconf (`TFTP_IP=192.168.0.5`)
  applied so the Pi's very first network fetch (before any OS, even before
  U-Boot) always targets this host.

## 2. Desktop/keymap/dock detour
(Unrelated to RPi work — desktop environment customization: keymaps, window
manager buttons, time sync, searchable keymap-help app, dock fixes. Not
re-indexed here; see prior session summaries if needed.)

## 3. Multi-OS folder restructuring
- User requested QNX native + QNX Hypervisor + Xen hypervisor netboot,
  alongside the existing Linux netboot, with NFS/TFTP exports segregated
  into `linux/` and `qnx/` (later also `xen/`) parent folders so profiles
  don't collide. The segregation mattered because the single flat
  `/srv/rpi4/tftp/` the Linux-only setup had used could not hold a QNX IFS
  image, a Xen+kernel blob, *and* a Linux kernel at once without
  overwriting each other — each OS family needed its own staging area that
  could be assembled completely offline, then switched in atomically.
- Result: `/srv/rpi4/{linux,qnx,xen}/<profile>/{tftp,rootfs}` staging layout,
  each profile a self-contained `tftp/` directory (full firmware copy, not
  just OS-specific files — `use-profile.sh` does `rsync -a --delete` so
  missing common files would otherwise get wiped on profile switch). This
  "full copy per profile" design was a deliberate trade of disk space (each
  profile duplicates `start4.elf`/`fixup4.dat`/`bootcode.bin`/etc.) for
  safety: a partial/differential sync risks leaving stale files from a
  previous profile mixed into the new one, silently.
- `/etc/exports` pre-staged with entries for `qnx/native/rootfs`,
  `qnx/hypervisor/rootfs` (dedicated bind-mounted storage from
  `/mnt/data/rpi4-qnx-nfs/{native,hypervisor}`, NOT boot-root — QNX's
  `fs-nfs3` mounts these post-boot for extra storage only), `xen/dom0/rootfs`
  (true NFS-root, same mechanism as Linux), `xen/domu/guest1/rootfs`
  (placeholder guest, IP TBD).

## 4. QNX SDP discovery and native IFS build
- User installed QNX SDP 8.0 on the **build machine** under `~/qnx/sdp/qnx800`
  (and a byte-identical `qnx800_2`, later confirmed not actually different).
- Found/used the local QNX Software Center repo cache
  (`~/.qnx/swupdate/server-cache/*/content.xml`) as a searchable package
  catalog to find exact missing package IDs
  (`com.qnx.qnx800.target.usb.hcd.xhci.bcm2711`,
  `com.qnx.qnx800.target.pci.hw.bcm2711`) and installed them non-interactively
  via `qnxsoftwarecenter_clt -installPackage`.
- Two BSP sources existed: a git clone (`~/bsp_raspberrypi-bcm2711-rpi4`,
  source-only/experimental) and the **official QSC-delivered prebuilt BSP**
  (extracted to `~/bsp-qsc-prebuilt/` from a zip under
  `~/qnx/sdp/qnx800/bsp/BSP_raspberrypi-bcm2711-rpi4_be-800_*.zip`) — the
  latter is authoritative (more complete buildfile: GPIO driver, `fsevmgr`,
  `kpipe`, `gicv2`, `sshd-auth`).
- Built a "dev" buildfile (`images/rpi4-dev.build`) on top of the official
  BSP, embedding the custom C++/Rust sysinfo-poller apps and wiring autostart
  via the BSP's official `customize_startup.sh` → `/scripts/board_startup.sh`
  hook. `mkifs` succeeded →
  **`~/bsp-qsc-prebuilt/images/ifs-rpi4-dev.bin` (37.7MB)** is the current,
  ready-to-test QNX native image (not yet transferred to this host's TFTP
  root or tested on hardware).

## 5. Custom apps + log capture
- Two apps per target OS pairing (C++ and Rust), under `rpi4-custom-apps/`:
  `cpp/qnx`, `rust/sysinfo_poller_qnx` (for QNX native/hypervisor),
  `cpp/linux`, `rust/sysinfo_poller_linux` (for Xen dom0/domU, since dom0 is
  plain Linux). Each periodically polls system info and sends it over a
  WebSocket to this host.
- `rpi4-setup/log-capture/server.py` runs a WebSocket server on this host,
  `ALLOWED_SOURCES` includes `qnx-native-{cpp,rust}`, `qnx-hypervisor-{cpp,rust}`,
  `xen-dom0-{cpp,rust}`, `xen-domu-guest1-{cpp,rust}`.
- Xen dom0 autostart artifacts: `rpi4-custom-apps/deploy/xen-dom0/` (systemd
  units + `install.sh`).

## 6. Xen research
- Reference: `xenproject.org/blog/xen-on-raspberry-pi-4-adventures/` and
  `github.com/mera-company/rpi4-xen-uboot` (its `boot_scripts/boot.cmd` is the
  key reference for the U-Boot → Xen handoff: load Xen binary + dom0 Image,
  patch FDT `/chosen` with `xen,xen-bootargs`/`xen,dom0-bootargs`/dom0 module
  node, `booti` the Xen binary). Full plan written into
  `/srv/rpi4/xen/dom0/README.md`.

## 7. QNX Hypervisor research
- No out-of-the-box Hypervisor buildfile in the stock BSP. Community guide
  (`github.com/josithg/qnx_hypervisor`) is the only verified procedure:
  patch `-Q enable,el1-host` into the `startup-bcm2711-rpi4` line (RPi4 can't
  do VHE/EL2-host mode), define guests via `.qvmconf` files, produce a combined
  SD-card disk image (DOS boot partition + QNX6FS guest storage), `dd` to SD
  card. This is an **SD-card boot flow**, not TFTP/netboot, as the only
  proven path. Full plan in `/srv/rpi4/qnx/hypervisor/README.md`.
- "QNX Everywhere" non-commercial license now also covers QNX Hypervisor 8.0
  at no extra cost.

## 8. U-Boot boot-mechanism trace
- Confirmed via `u-boot/board/raspberrypi/rpi/rpi.env`: U-Boot's own TFTP
  client drops packets on this board (observed at roughly 1-in-12 blocks at
  the default 1468-byte block size, 1-in-669 at 512 bytes, each dropped
  block costing a ~5s stall), so the working trick is: RPi4 firmware
  loads `kernel8.img` into RAM reliably via its own `initramfs ... 0x2000000`
  config.txt directive; U-Boot's compiled-in `netboot` env var then just
  `booti`s what's already in RAM (no U-Boot-side network fetch at all for the
  big kernel blob). `CONFIG_BOOTCOMMAND="run bootos; bootflow scan -lb"`.
- This generalizes to QNX (`qnxboot`: copy preloaded IFS blob to 0x80000,
  `go 0x80000 ${fdt_addr}`) and Xen (`xenboot`: two preloaded blobs + FDT
  `/chosen` patching, `booti` the Xen binary) — same firmware-preload trick,
  new U-Boot env commands, selected via a `bootos` dispatcher that reads a
  sentinel (`/chosen/ostype`) from a small device-tree overlay baked into
  each profile's own `config.txt` (`ostype-{linux,qnx,xen}.dts`), so
  profile switching alone (no serial intervention) picks the right boot
  path. See `02-boot-mechanism.md` for the full annotated trace.

## 9. Phased real-hardware bring-up plan (then)
Approved order: **QNX native → Xen dom0 → QNX Hypervisor**, proceeding
autonomously, checking in only on blockers. See `00-index.md` for file list
and `todos` (SQL) for live phase tracking. A microSD card (currently RPi OS
Lite 64-bit/Trixie, reusable) is available for the QNX Hypervisor phase.
A switch-helper app is planned (`08-switch-helper.md`) to make day-to-day
OS switching on the Pi easier once all three profiles are live.

## 10. Where things stand now
All three phases from section 9 completed and are hardware-verified (see
`04-qnx-native.md`, `05-xen-dom0.md`, `06-qnx-hypervisor.md`,
`09-xen-domu-guest1.md`). The switch-helper from section 9 shipped as
`switch-os.sh` (`08-switch-helper.md`) and was later subsumed by the
broader `rpi-ctl.sh` control center (`10-control-center.md`), which also
absorbed what used to be ad-hoc, only-ever-typed-by-hand build commands on
the build machine into real, idempotent scripts. `12-setup-and-bringup-guide.md`
is the current consolidated "just tell me the commands" reference that ties
every profile's setup/bring-up/verify/troubleshoot steps together in one
place; treat it, not this history file, as authoritative for day-to-day
operation.
