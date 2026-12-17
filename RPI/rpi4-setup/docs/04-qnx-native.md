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
5. **`genet0` NIC link-renegotiation glitch**: the driver doesn't always
   complete a clean PHY renegotiation across the U-Boot → QNX handoff from
   netboot. The interface is reachable enough for U-Boot's own TFTP fetch of
   the IFS, but intermittently fails to pass any real traffic afterwards (no
   DHCP lease, no ping) until explicitly bounced
   (`ifconfig genet0 down; ... up`) and `dhcpcd` restarted. Confirmed by
   hardware testing that an explicit bounce + fresh `dhcpcd` run reliably
   recovers it - **but only once the rest of the network stack has had time
   to settle**: doing the bounce immediately at the very start of boot (right
   as `customize_startup.sh`/`board_startup.sh` fires) can fail to obtain a
   lease at all even after a long wait, while repeating the identical bounce
   a little later always succeeds within a couple of seconds. Fixed by
   wrapping the whole bounce+DHCP sequence in an outer retry loop (up to 4
   attempts, increasing settle delay before each) instead of bouncing once
   and passively waiting longer.
6. **NFS mount race against DHCP**: the stock boot sequence starts `dhcpcd`
   in the background and immediately proceeds, so an NFS mount attempted too
   early reliably races ahead of DHCP completing. Fixed with a bounded
   (~30s) wait loop for a real (non link-local) IPv4 address before any
   network-dependent step runs.
7. **Hard NFS mount can hang the whole console forever** if the server/NFS
   service is unreachable (QNX's default `mount -t nfs` is a hard mount with
   no timeout). Fixed with (a) a ping-based reachability pre-check before
   ever attempting the mount (note: QNX's `ping` uses `-W <ms>`, not Linux's
   `-w <s>`), skipping the mount entirely if the host doesn't answer, and
   (b) `-o soft,timeo=50,retrans=2` mount options as a second safety net.
8. **`fs-nfs3` (the NFS client resource manager) can die/exit silently
   without registering if launched too early in boot**, making any
   subsequent `mount -t nfs` fail with "Invalid argument" even though the
   command and server are both fine - restarting it once things have
   settled always works. Fixed by checking (`pidin | grep fs-nfs3`) and
   relaunching it on every iteration of the mount retry loop, not just
   retrying the mount call itself.
9. **Deploy-path mixup (lost an entire debugging session to this)**: a
   rebuilt `ifs-rpi4-dev.bin` was copied straight into the per-profile
   staging dir, `/srv/rpi4/qnx/native/tftp/`, assuming that was already the
   live TFTP root since `qnx/native` was the active profile. It isn't — the
   TFTP daemon (`in.tftpd`, see
   `/etc/systemd/system/multi-user.target.wants/tftpd.service`) only ever
   reads from **`/srv/rpi4/tftp/`**, a *separate* directory populated by
   `rsync --delete` from the per-profile staging dir, done once by
   `use-profile.sh`/`switch-os.sh to <profile>`. That sync is a one-time
   copy, not a live link — re-running the switch command is required every
   time the *already-active* profile's own files change, otherwise the
   board keeps netbooting the old bytes with no error anywhere. Every "fix"
   this session appeared to have zero effect until this was found. **Always
   rebuild into the per-profile staging dir, then re-run
   `./use-profile.sh qnx/native` (or `switch-os.sh to qnx/native`)** to
   push it live — never hand-copy into `/srv/rpi4/tftp/` directly, or the
   staging dir and the live root silently drift apart.

## Known remaining issues (non-blocking, follow-up)
- The sysinfo-poller apps report `cpu_pct` values around ~400% - likely a
  units/scaling bug reading QNX's per-CPU stats (4 cores), not a hardware
  problem. Cosmetic, to be fixed in the app itself later.

## Verified boot sequence (for reference)
`U-Boot 2026.10-dirty` → `bootos` reads `/chosen/ostype=qnx` (from the
`ostype-qnx` overlay) → `qnxboot` copies the firmware-preloaded IFS from
`kernel_comp_addr_r` to `0x80000` → `go 0x80000 ${fdt_addr}` → QNX 8.0.0
boots → custom `board_startup.sh` reliably brings up `genet0`/DHCP (retrying
the bounce as needed, see bug #5 above), mounts the dedicated NFS storage at
`/mnt/qnx-storage`, and launches both `sysinfo-poller-qnx-cpp` and
`sysinfo-poller-qnx-rust` - all fully automatic, no manual intervention
needed across repeated power cycles. Both pollers successfully connect to
`192.168.0.5:8765` and stream JSON system-info every 5s, captured at
`/var/log/rpi-apps/qnx-native-{cpp,rust}.log` on this host.

- Authoritative image: `~/bsp-qsc-prebuilt/images/ifs-rpi4-dev.bin` (build
  machine), built from the official QSC-delivered BSP
  (`com.qnx.qnx800.bsp.hw.raspberrypi_bcm2711_rpi4`), with custom apps at
  `/usr/bin/sysinfo-poller-qnx-{cpp,rust}` and autostart wired via
  `/scripts/board_startup.sh` (hooked from the BSP's own `customize_startup.sh`).
- Full prerequisite/background doc: `/srv/rpi4/qnx/native/README.md` (kept in
  place).
- Boot command added: `qnxboot` in `u-boot/board/raspberrypi/rpi/rpi.env` —
  see `02-boot-mechanism.md`.
