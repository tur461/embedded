# QNX native

<!-- nav --> 🏠 [Project home](../../../README.md) · 📁 [rpi4-setup](../README.md) · 📑 [Docs index](00-index.md)


**Status: VERIFIED WORKING on real hardware** (netboot, custom apps autostart,
live log streaming to this host) as of this session. All three todos
(`uboot-qnxboot`, `qnx-native-tftp-populate`, `qnx-native-hw-verify`) done.

## Bugs found and fixed during hardware bring-up

1. **`startup-bcm2711-rpi4 -u reg` vs `-u arg`**: the stock buildfile's
   startup invocation assumes firmware-direct boot (`-u reg`, reads its FDT
   pointer from a fixed register convention). Since we boot via U-Boot's
   `go 0x80000 ${fdt_addr}` command (passing the FDT address as an explicit
   argument), this must be `-u arg` instead (exactly what the BSP's own
   `Makefile` does for its `ifs-rpi4.raw` target via `sed -i 's/u reg/u arg/'`
   — we just hadn't carried that over into the custom dev buildfile). Without
   this fix, QNX received a garbage FDT pointer (`0x00000002`), and while the
   kernel/startup itself still booted, **no network interface was ever
   created at all** (`io-sock`'s `genet` driver needs the real FDT to find
   its MMIO/IRQ resources) - so DHCP/apps could never connect.
2. **`display_msg` isn't available in a plain `ksh` script context** - it's a
   startup-script-only builtin. Replaced with `echo` in `board_startup.sh`.
3. **Wrong NFS export path** - `board_startup.sh` mounted
   `/srv/rpi4/qnx/native/storage` but the real export (see `/etc/exports`) is
   `/srv/rpi4/qnx/native/rootfs`. Fixed.
4. **`mkdir -p /mnt/qnx-storage` failed at runtime** (IFS root is read-only) -
   fixed by baking the directory directly into the IFS via a
   `[type=dir perms=0777] /mnt/qnx-storage` buildfile entry instead of
   creating it at runtime.

## Known remaining issues (non-blocking, follow-up)
- The dedicated-storage NFS mount (`/mnt/qnx-storage`) still fails with
  "Invalid argument" even after the path fix - likely needs explicit
  `vers=3` (or similar) mount options for QNX's `fs-nfs3`/mount utility
  against our NFSv3-only export. Not boot-critical (README always described
  this as optional extra storage, not required for boot).
- The sysinfo-poller apps report `cpu_pct` values around ~400% - likely a
  units/scaling bug reading QNX's per-CPU stats (4 cores), not a hardware
  problem. Cosmetic, to be fixed in the app itself later.

## Verified boot sequence (for reference)
`U-Boot 2026.10-dirty` → `bootos` reads `/chosen/ostype=qnx` (from the
`ostype-qnx` overlay) → `qnxboot` copies the firmware-preloaded IFS from
`kernel_comp_addr_r` to `0x80000` → `go 0x80000 ${fdt_addr}` → QNX 8.0.0
boots → `io-sock`/`genet` driver + DHCP bring up networking → custom
`board_startup.sh` mounts extra storage (currently failing, see above) and
launches both `sysinfo-poller-qnx-cpp` and `sysinfo-poller-qnx-rust`, both of
which successfully connect to `192.168.0.5:8765` and stream JSON system-info
every 5s, captured at `/var/log/rpi-apps/qnx-native-{cpp,rust}.log` on this host.

- Authoritative image: `~/bsp-qsc-prebuilt/images/ifs-rpi4-dev.bin` (build
  machine), built from the official QSC-delivered BSP
  (`com.qnx.qnx800.bsp.hw.raspberrypi_bcm2711_rpi4`), with custom apps at
  `/usr/bin/sysinfo-poller-qnx-{cpp,rust}` and autostart wired via
  `/scripts/board_startup.sh` (hooked from the BSP's own `customize_startup.sh`).
- Full prerequisite/background doc: `/srv/rpi4/qnx/native/README.md` (kept in
  place).
- Boot command added: `qnxboot` in `u-boot/board/raspberrypi/rpi/rpi.env` —
  see `02-boot-mechanism.md`.
