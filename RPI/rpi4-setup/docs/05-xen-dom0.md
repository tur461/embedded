# Xen dom0

<!-- nav --> 🏠 [Project home](../../../README.md) · 📁 [rpi4-setup](../README.md) · 📑 [Docs index](00-index.md)


Status: **hardware-verified, fully working.** Xen 4.20.4 boots on the RPi4,
brings up dom0 Linux 6.18.66-xen-dom0+ over NFS-root, and both custom apps
(C++ and Rust) autostart and stream data to the host log-capture server.

**Update**: upgraded from the original Xen 4.19.0 to 4.20.4 while bringing
up the first domU guest (`09-xen-domu-guest1.md`) — Debian trixie only
ships an `xen-utils-4.20` toolstack package, and `xl` 4.20 turned out to
call a hypercall (ARM LLC/cache coloring) that doesn't exist at all in the
4.19 hypervisor source, failing domain creation outright. Rebuilding Xen
at the matching `RELEASE-4.20.4` tag fixed it with no other changes needed
(dom0 kernel/DTB/rootfs are all unaffected by the hypervisor version). The
old 4.19.0 blob was kept as `xen-dom0-blob-4.19.0.bin.bak` on the host during
the switchover, then removed afterwards as a stale temp file - if ever
needed again it's a quick rebuild away (`git checkout RELEASE-4.19.0`,
`build-xen.sh`, `build-dom0-blob.sh`, tag still present on the build
machine).
A leftover `/usr/lib/xen-4.19 -> xen-4.20` symlink (created on dom0's live
rootfs as a first, insufficient workaround before the hypervisor rebuild)
is now redundant since the version-detection in `/etc/init.d/xen` finds
`/usr/lib/xen-4.20` directly - left in place as harmless legacy rather than
risk an unnecessary extra change to the live rootfs.

## Build (on the build machine)

- Xen source: `~/xen` (tag `RELEASE-4.20.4`, shallow clone — originally
  built at `RELEASE-4.19.0`, upgraded later; see the "Update" note above).
  Built with
  `CROSS_COMPILE=aarch64-linux-gnu- HOSTCC=gcc HOSTCXX=g++ XEN_TARGET_ARCH=arm64 make -j$(nproc) dist-xen`
  (HOSTCC/HOSTCXX must be forced to native gcc/g++ or Xen's build system
  cross-compiles its own host tools like `fixdep`, which then fail to
  execute; `XEN_TARGET_ARCH=arm64` must be explicit too — switching git
  tags left a stale x86 `xen/xen/.config` from an unrelated earlier
  invocation, which had to be deleted before rebuilding for arm64). Output: `~/xen/xen/xen` (ELF, ARM64 Image-header compatible —
  Xen boots via the standard Linux "Image" boot protocol, so `booti` works
  directly on it with no special boot command).
- dom0 kernel: same `~/works/embedded/rpi-linux` source tree used for the
  Linux profile, built **out-of-tree** via
  `rpi4-setup/scripts/xen/build-dom0-kernel.sh` (uses `O=` so it never
  clobbers the Linux profile's in-tree build) with
  `rpi4-setup/scripts/xen/xen-dom0.config` fragment added
  (`CONFIG_XEN`, `CONFIG_XEN_DOM0`, `CONFIG_XEN_PRIVILEGED_GUEST`,
  `CONFIG_HVC_XEN`, `CONFIG_SWIOTLB_XEN`, etc.). Output kernel:
  `6.18.66-xen-dom0+`, at `~/works/embedded/out-xen-dom0/`.

## Boot mechanism

Firmware's `initramfs <file> <addr>` config.txt trick only preloads **one**
blob, but Xen needs both the hypervisor binary and the dom0 kernel in RAM
before booting. `rpi4-setup/scripts/xen/build-dom0-blob.sh` concatenates
them into one blob (`xen` binary at offset 0, dom0 `kernel8.img` — still
gzip-compressed — at a fixed 16MB offset), deployed as
`/srv/rpi4/xen/dom0/tftp/xen-dom0-blob.bin`, loaded via
`initramfs xen-dom0-blob.bin 0x2000000` in `config.txt`.

U-Boot's own native `tftpboot` was tried first for fetching the ~10MB dom0
kernel separately, but proved **unreliable at this size on this board** —
it triggered a firmware/bootloader watchdog reset (full reboot loop)
before the transfer completed. The combined-blob approach (same trick
already used for QNX's IFS) avoids this entirely.

`xenboot` (in `rpi4-setup/u-boot/netboot.env`) then:
1. `cp.b`s the dom0-kernel portion out of the blob and `unzip`s it into
   `ramdisk_addr_r` (0x05700000; reused as scratch since dom0 doesn't need
   a separate initrd — NFS-root is used, same as the Linux profiles).
2. `booti`s the `xen` binary (falling through to the raw image if `unzip`
   fails, since xen itself isn't gzip-compressed — same idiom as `netboot`).

## Critical bug found: U-Boot `fdt set` crashes on the 2nd call to a new node

Xen's device-tree boot ABI (`xen/docs/misc/arm/device-tree/booting.txt`)
requires a `/chosen/module@1` node (describing the dom0 kernel's RAM
location+size) and `xen,xen-bootargs`/`xen,dom0-bootargs` properties on
`/chosen`. The obvious approach — creating these at **boot time** via
U-Boot's `fdt mknode`/`fdt set` commands in the `xenboot` env var — reliably
**hung or rebooted the board**, discovered via direct interactive serial
debugging (`uboot-interrupt.py --cmd`, single-stepping through the script).

Root cause, isolated through a series of hardware tests: this U-Boot
build's `fdt set` command crashes/hangs the board on the **second** such
command run against a node created earlier in the same boot session —
reproduced even with two plain string property sets (e.g. `compatible`,
then any other property) on two different brand-new nodes. It is
independent of:
- the specific property name/value,
- which property is set first/second,
- the node's name (tested both `module@1` and a plain name),
- FDT buffer headroom (`fdt resize` tried up to 64KB — no effect).

**The fix**: bake all four properties into the per-profile
`bcm2711-rpi-4-b.dtb` at **build time** instead, via
`rpi4-setup/scripts/xen/build-dom0-dtb.sh` (uses `fdtput`). The dom0
kernel's RAM address is the fixed `ramdisk_addr_r`, and its uncompressed
size is read directly from `kernel8.img`'s gzip trailer (ISIZE field),
which exactly matches what U-Boot's own `unzip` reports at boot time — so
everything is knowable ahead of time and `xenboot` needs **zero** runtime
`fdt mknode`/`fdt set` calls.

## Verified hardware boot sequence

1. Firmware preloads the combined blob; U-Boot `cp.b`+`unzip`s the dom0
   kernel out of it.
2. `booti` boots `xen` with the pre-baked dtb — Xen's banner prints,
   brings up all 4 CPUs, loads dom0 kernel + dtb as boot modules.
3. dom0 Linux 6.18.66-xen-dom0+ boots, mounts NFS-root from
   `/srv/rpi4/xen/dom0/rootfs`, reaches `systemd` `getty.target`.
4. `sysinfo-poller-cpp.service` and `sysinfo-poller-rust.service` autostart
   and stream periodic JSON system-info data to the host's log-capture
   server — confirmed in `/var/log/rpi-apps/xen-dom0-{cpp,rust}.log`.

## Known remaining non-blocking items

- Extra-storage NFS mount for dom0 (parallel to the QNX native one) not
  yet set up/tested — see QNX native's doc for the same open item.
- `dom0_mem=1024M dom0_max_vcpus=4` are initial conservative values in
  `xen,xen-bootargs` (baked via `build-dom0-dtb.sh`); may want tuning once
  Xen guest VMs are added on top of dom0.
