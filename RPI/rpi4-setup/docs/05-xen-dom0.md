# Xen dom0

<!-- nav --> 🏠 [Project home](../../../README.md) · 📁 [rpi4-setup](../README.md) · 📑 [Docs index](00-index.md)

## What is this, and why does it exist?

**Xen** is a type-1 ("bare metal") hypervisor: unlike QNX Hypervisor's own
host/guest model, Xen itself has almost no device drivers — it boots
first, then hands most hardware ownership to a special, privileged Linux
guest called **dom0** ("domain zero"). dom0 is a normal-looking Linux
system (same kernel source tree as the `linux/custom` profile, just a
different config) that happens to run *under* Xen instead of directly on
the silicon. Once dom0 is up, it can create further, unprivileged guest
VMs (**domU**s) — see `09-xen-domu-guest1.md` for the one actually running
here. This doc covers getting dom0 itself booted and stable; domU comes
after, as a separate manual step every time dom0 reboots.

If you're new to Xen: there is no single "Xen kernel image" the way there
is for Linux or QNX. Two independent binaries have to land in RAM together
before anything boots — the Xen hypervisor itself, and the dom0 Linux
kernel — and the RPi4's firmware can only preload *one* blob via
`config.txt`. Working around that single-blob limitation is the single
most important thing to understand about this profile's boot mechanism
(see "Boot mechanism" below).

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

The full pipeline is **four scripts run in sequence**, each one feeding the
next — this is the actual command chain used for a from-scratch rebuild:

```sh
ssh build
cd ~/works/embedded/rpi4-setup

# 1. Hypervisor binary itself (~1MB ELF, Linux "Image"-protocol compatible)
scripts/xen/build-xen.sh
# -> ~/xen/xen/xen

# 2. dom0-capable Linux kernel, out-of-tree so it never clobbers linux/custom's build
scripts/xen/build-dom0-kernel.sh
# -> ~/works/embedded/out-xen-dom0/tftp/kernel8.img (+ dtb, overlays, rootfs/)

# 3. Bake Xen's device-tree boot-ABI properties into the base dtb AT BUILD TIME
#    (see "Critical bug" below for why this can't be done at boot time)
scripts/xen/build-dom0-dtb.sh \
  ~/works/embedded/out-xen-dom0/tftp/bcm2711-rpi-4-b.dtb \
  ~/works/embedded/out-xen-dom0/tftp/kernel8.img \
  ~/works/embedded/out-xen-dom0/tftp/bcm2711-rpi-4-b-xen.dtb

# 4. Concatenate the Xen binary + dom0 kernel into one firmware-preloadable blob
scripts/xen/build-dom0-blob.sh \
  ~/xen/xen/xen \
  ~/works/embedded/out-xen-dom0/tftp/kernel8.img \
  ~/works/embedded/out-xen-dom0/tftp/xen-dom0-blob.bin

exit
# deploy to this profile's STAGING dir, then push live (same universal model as every profile)
scp build:~/works/embedded/out-xen-dom0/tftp/{xen-dom0-blob.bin,bcm2711-rpi-4-b-xen.dtb} \
    /srv/rpi4/xen/dom0/tftp/
cd ~/works/embedded/rpi4-setup
./switch-os.sh to xen/dom0
```

Each step's real flags/behavior, straight from the scripts:

- **Xen binary** (`build-xen.sh`) — the critical env vars, quoted directly
  from the script:
  ```sh
  export CROSS_COMPILE=aarch64-linux-gnu- HOSTCC=gcc HOSTCXX=g++ XEN_TARGET_ARCH=arm64
  rm -f xen/.config   # stale config from a previous tag/arch silently overrides XEN_TARGET_ARCH
  make -j"$(nproc)" dist-xen
  ```
  Xen source: `~/xen` (tag `RELEASE-4.20.4`, shallow clone — originally
  built at `RELEASE-4.19.0`, upgraded later; see the "Update" note below).
  Output: `~/xen/xen/xen` (ELF, ARM64 Image-header compatible — Xen boots
  via the standard Linux "Image" boot protocol, so `booti` works directly
  on it with no special boot command).
- **dom0 kernel** (`build-dom0-kernel.sh`) — same
  `~/works/embedded/rpi-linux` source tree used for the Linux profile,
  built **out-of-tree** (`O=$OBJ`, default
  `~/works/embedded/rpi-linux-xen-dom0-build`) so it never clobbers the
  Linux profile's in-tree build, with the Xen config fragment merged in:
  ```sh
  "$SRC"/scripts/kconfig/merge_config.sh -m -O "$OBJ" "$OBJ/.config" \
    "$FRAGDIR"/xen-dom0.config "$FRAGDIR"/common-*.config
  ```
  Key options from `scripts/xen/xen-dom0.config` itself:
  ```
  CONFIG_XEN=y
  CONFIG_XEN_DOM0=y
  CONFIG_XEN_PRIVILEGED_GUEST=y
  CONFIG_HVC_XEN=y              # console over Xen's virtual console, not a real UART
  CONFIG_SWIOTLB_XEN=y          # bounce-buffer DMA for dom0's restricted memory view
  CONFIG_XEN_NETDEV_BACKEND=m   # needed later for domU networking - see 09-xen-domu-guest1.md
  CONFIG_XEN_BLKDEV_BACKEND=m
  ```
  Output kernel: `6.18.66-xen-dom0+`, at `~/works/embedded/out-xen-dom0/`.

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

The blob-builder's own real output (from `build-dom0-blob.sh`, which does
the concatenation in plain Python for byte-exact control over padding;
exact byte counts below are illustrative — they depend on the dom0 kernel
config/size of a given build):
```
blob written: xen=1048576B at offset 0, dom0=11534336B at offset 16777216 (0x1000000), total=28311552B -> xen-dom0-blob.bin
```
and the dtb step's own verification (`build-dom0-dtb.sh` runs `dtc` on its
own output at the end specifically so the baked-in `/chosen` properties are
visible immediately, without a separate manual check; again, the exact
`reg`/size numbers below are illustrative):
```
$ scripts/xen/build-dom0-dtb.sh out-xen-dom0/tftp/bcm2711-rpi-4-b.dtb \
    out-xen-dom0/tftp/kernel8.img out-xen-dom0/tftp/bcm2711-rpi-4-b-xen.dtb
dom0 kernel uncompressed size: 0xb000000
wrote out-xen-dom0/tftp/bcm2711-rpi-4-b-xen.dtb
	chosen {
		xen,xen-bootargs = "console=dtuart dtuart=serial0 sync_console dom0_mem=1024M dom0_max_vcpus=4";
		xen,dom0-bootargs = "console=hvc0 earlycon=xen earlyprintk=xen root=/dev/nfs nfsroot=192.168.0.5:/srv/rpi4/xen/dom0/rootfs,vers=3,tcp,rsize=65536,wsize=65536 rw ip=192.168.0.10::192.168.0.1:255.255.255.0:rpi:eth0:off rootwait";
		module@1 {
			compatible = "multiboot,module";
			reg = <0x00 0x5700000 0xb000000>;
		};
	};
```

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

## Troubleshooting / common pitfalls

| Symptom | Likely cause | What to check |
|---|---|---|
| `make dist-xen` fails cross-compiling a host tool like `fixdep` | `HOSTCC`/`HOSTCXX` weren't forced to native gcc/g++ | Always export `HOSTCC=gcc HOSTCXX=g++` alongside `CROSS_COMPILE` before `make dist-xen` |
| Xen build picks the wrong architecture / stray x86 flags (`-m64`, `-msoft-float`) leak into the aarch64-gcc invocation | Stale `xen/.config` left over from switching git tags or a previous non-arm64 build | `rm -f xen/.config` before every rebuild (already in `build-xen.sh`) |
| Board reboots in a loop partway through fetching the dom0 kernel | U-Boot's native `tftpboot` is unreliable at the dom0 kernel's ~10MB size on this board | Use the combined-blob approach (`build-dom0-blob.sh` + `initramfs` preload) instead of a separate `tftpboot` of the kernel |
| Board hangs/reboots during `xenboot`, specifically right after a `fdt set`/`fdt mknode` command | This U-Boot build's `fdt set` crashes on the 2nd call to a newly-created node, regardless of property name/value | Never add runtime `fdt mknode`/`fdt set` calls to `xenboot`; bake all Xen device-tree ABI properties into the dtb at build time via `build-dom0-dtb.sh` |
| `xl create`/domain creation fails with an unrecognized-hypercall-style error | `xl` version mismatch against the running hypervisor (e.g. Debian's `xen-utils-4.20` against a `4.19` hypervisor) | Rebuild Xen at the matching release tag (`git checkout RELEASE-4.20.4`, `build-xen.sh`, re-blob, redeploy) |
| Rebuilt blob/dtb, dom0 boots with the old kernel/bootargs anyway | Staging-vs-live TFTP mixup (same universal-model trap as every other profile) | Re-run `./switch-os.sh to xen/dom0` after every rebuild, even if already active |
| dom0 kernel panics early with no NFS root found | `xen,dom0-bootargs`' `nfsroot=`/`ip=` baked into the dtb doesn't match the host's actual export path/IP | Re-check `/etc/exports` and the `ip=` string against the values `build-dom0-dtb.sh` was given — these are build-time constants, not boot-time autodetected |
