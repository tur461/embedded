# Build on the build machine, deploy via the laptop

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


## What/why

Cross-compiling a Linux kernel for arm64 on the Pi itself is painfully slow (hours, not
minutes) and ties up the only machine you're trying to test on. This project instead
builds on a separate, much faster **build machine** (`192.168.0.8`, 16 cores) and only
ever copies *finished artifacts* — a kernel image, DTBs, overlays, kernel modules — down
to the laptop, which then publishes them into the `linux/custom` TFTP/NFS profile. The
`prebuilt` profile is never touched by any of this, so there is always a known-good
fallback one `rpi profile linux/prebuilt` away.

Three scripts do all the real work, chained together by the `rpi` wrapper:

```
build machine                    laptop                          Pi
build-kernel.sh  --(ssh)-->  pull-build.sh  --(rsync)-->  use-profile.sh  --(reboot)-->  new kernel live
     rpi build                   rpi pull                    rpi profile          rpi reboot
                         ( rpi deploy = build + pull --activate + reboot, all in one )
```

## Kernel version
The stock kernel was `6.18.50+rpt-rpi-v8`; the custom one is now `6.18.66-rpi-custom+`. Use the matching branch `rpi-6.18.y` (not `rpi-6.12.y`, which is what is currently cloned in `../rpi-linux`; a partial local build there was stopped and cleaned up). Re-clone or `git fetch --depth=1 origin rpi-6.18.y` on the build machine.
```bash
# on the build machine, ~/works/embedded/rpi-linux
git fetch --depth=1 origin rpi-6.18.y
git checkout rpi-6.18.y
```

## Build machine setup
- Ubuntu 24.04, 16 cores, 61 GB RAM. `ssh build` (key login) = `tur461@192.168.0.8` (static IP on its LAN adapter; it was .53 via DHCP, Wi-Fi .54).
- Source: `~/works/embedded/rpi-linux` (raspberrypi/linux, shallow, branch `rpi-6.18.y`, matches the Pi's 6.18).
- Tools needed there: `aarch64-linux-gnu-gcc`, `make`, `bc`, `dtc`, `flex`, `bison`, `openssl`, `libelf`. `rpi4-setup/setup-build-machine.sh` installs these on a fresh build machine.

## `build-kernel.sh` — what it actually does

`~/works/embedded/build-kernel.sh` on the build machine is a copy of
`rpi4-setup/build-kernel.sh`. Reading it top to bottom:

```bash
# usage: build-kernel.sh [make-target...]     e.g. no args = Image.gz dtbs modules
SRC=${SRC:-$HOME/works/embedded/rpi-linux}
OUT=${OUT:-$HOME/works/embedded/out}
export ARCH=arm64 CROSS_COMPILE=${CROSS_COMPILE:-aarch64-linux-gnu-}
LOCALVER=${LOCALVER:--rpi-custom}   # keeps /lib/modules/<release> separate from the stock kernel

[ -f .config ] || make bcm2711_defconfig
scripts/config --set-str LOCALVERSION "$LOCALVER"
```
`LOCALVERSION=-rpi-custom` is the detail that keeps your kernel from colliding with the
stock one in `/lib/modules/` — the Pi can have both installed at once, and rolling back
to `linux/prebuilt` never risks module version mismatches.

Config **fragments** get merged in automatically, so durable Kconfig choices survive a
`menuconfig` session instead of being silently reverted:
```bash
FRAGDIR=${FRAGDIR:-$HOME/works/embedded/kernel-fragments}
for f in "$FRAGDIR"/*.config; do
  [ -f "$f" ] && scripts/kconfig/merge_config.sh -m -O . .config "$f" >/dev/null && echo "merged fragment $(basename "$f")"
done
make olddefconfig
```
Fragments win over menuconfig changes to the same symbols — see `rpi4-setup/kernel/`
for real examples. Extra args pass straight through to `make`:
```bash
# interactive config editor (then exit and re-run build-kernel.sh with no args to build)
./build-kernel.sh menuconfig
# build just the DTBs, skipping the full kernel
./build-kernel.sh dtbs
```
With no arguments it builds `Image.gz dtbs modules`, then stages everything:
```bash
cp arch/arm64/boot/Image.gz "$OUT/tftp/kernel8.img"
cp arch/arm64/boot/dts/broadcom/bcm2711-rpi-4-b.dtb ... "$OUT/tftp/"
cp arch/arm64/boot/dts/overlays/*.dtb* "$OUT/tftp/overlays/"
make modules_install INSTALL_MOD_PATH="$OUT/rootfs" INSTALL_MOD_STRIP=1
make -s kernelrelease > "$OUT/release"
```
It also builds a trimmed **devel tree** (`/usr/src/linux-headers-$REL`, symlinked from
`/lib/modules/$REL/build`) so out-of-tree modules can be compiled *for this exact
kernel* later, on the Pi or the build machine (`SKIP_HEADERS=1` to skip this if you
don't need it) — this is what makes `rpi module ... --load` (see
[09-writing-drivers](09-writing-drivers.md)) work without a full kernel rebuild every
time.

Output lands in `~/works/embedded/out/{tftp,rootfs,release}`: `kernel8.img`
(gzip-compressed `Image.gz`, which the firmware's `kernel=` loader can decompress
directly — see [07-uboot](07-uboot.md)), DTBs, overlays, and kernel modules.

```bash
# via the rpi wrapper (runs this over ssh on the build machine):
rpi build                 # == ssh -t build '~/works/embedded/build-kernel.sh'
rpi build menuconfig      # extra args pass straight through
```

## Deploy: `pull-build.sh`

Run on the laptop. It fetches `~/works/embedded/out/` from the build machine into the
`linux/custom` profile — and nothing else, so hand-maintained files like `config.txt`,
`cmdline.txt`, `u-boot.bin` and firmware blobs in that profile stay untouched:

```bash
HOST=${HOST:-build}
rel=$(ssh "$HOST" "cat $REMOTE/release")
# kernel, DTBs, overlays only
rsync -rltv --chown="$(id -un):$(id -gn)" "$HOST:$REMOTE/tftp/" "$C/tftp/"
# modules go into the NFS root (root-owned); staged as the user first so ssh uses our key
STAGE=$(mktemp -d); trap 'rm -rf "$STAGE"' EXIT
rsync -rlt "$HOST:$REMOTE/rootfs/lib/modules/$rel/" "$STAGE/"
sudo rsync -rlt --delete --chown=root:root "$STAGE/" "$C/rootfs/lib/modules/$rel/"
echo "$rel" | sudo tee "$C/.last-build" >/dev/null
[ "${1:-}" = --activate ] && sudo "$HERE/use-profile.sh" linux/custom
```
Modules are staged through a user-owned temp directory first (so the `rsync` over
`ssh` can use your normal SSH key) and only the final copy into the NFS root needs
`sudo`. `.last-build` records the kernel release string so `rpi status` can show it.

```bash
./rpi4-setup/pull-build.sh                # fetch only, doesn't touch the live TFTP profile
./rpi4-setup/pull-build.sh --activate     # fetch AND make linux/custom the live profile
# via the wrapper:
rpi pull --activate
```
Make sure `custom/tftp/cmdline.txt` still points at `/srv/rpi4/linux/custom/rootfs`
(it does, by default, from [04-netboot-bringup](04-netboot-bringup.md)'s
`finalize-profile.sh` step — this only breaks if you hand-edit it). Then reboot the Pi.
To go back: `use-profile.sh linux/prebuilt` and reboot.

## Everything in one shot: `rpi deploy`
```bash
rpi deploy
# == ssh -t build '.../build-kernel.sh' ; pull-build.sh --activate ; ssh -t rpi4 'sudo reboot'
```

## Driver and DTB overlay work
- Out-of-tree modules: build against the same tree with `make -C ../rpi-linux M=$PWD modules`, install into `stage/rootfs`. In practice, use `rpi module <dir> --load/--install` (see [09](09-writing-drivers.md)), which wraps this against the build machine's already-configured tree via the devel headers above.
- Overlays: add `.dts` under `arch/arm64/boot/dts/overlays/`, list it in the `Makefile`, enable in `config.txt` with `dtoverlay=<name>`. In practice, use `rpi overlay <file.dts> --apply` (see [10](10-device-tree.md)).
- Quick overlay-only iteration (no full kernel rebuild): edit and compile with `dtc`, copy to `/srv/rpi4/linux/custom/tftp/overlays/`, run `use-profile.sh linux/custom`, reboot.

### First custom kernel (verified)
`build-kernel.sh` on the build machine (about 17 min on 16 cores), then `rpi4-setup/pull-build.sh --activate`
(needs sudo; non-interactive use: `SUDO_ASKPASS` plus a `sudo -A` wrapper on PATH), then reboot the Pi.
Result: `uname -r` = `6.18.66-rpi-custom+`, root = `192.168.0.5:/srv/rpi4/linux/custom/rootfs`.

## Troubleshooting / common pitfalls

| Symptom | Likely cause | Fix |
|---|---|---|
| `rpi build` fails with missing `aarch64-linux-gnu-gcc` | Cross-compiler toolchain not installed on the build machine | `rpi4-setup/setup-build-machine.sh`, or install the distro's `gcc-aarch64-linux-gnu` package |
| Build succeeds but `rpi pull` copies an *old* kernel | `$REMOTE/out/release` wasn't regenerated — usually means `build-kernel.sh` was run with a target that doesn't reach the `make -s kernelrelease > "$OUT/release"` line (e.g. `./build-kernel.sh menuconfig` alone) | Run a plain `rpi build` (no args) afterwards to produce a full `out/` tree |
| `pull-build.sh` hangs asking for a sudo password | It needs root only for the final module `rsync`/`.last-build` write; non-interactive contexts have no TTY for the prompt | Set up `SUDO_ASKPASS` + a `sudo -A` wrapper on PATH, as noted in the script's own comments |
| New kernel boots but your out-of-tree module won't load (`invalid module format`) | Module built against a different `kernelrelease` than what's actually running — check `uname -r` on the Pi vs the module's recorded `vermagic` | Rebuild the module against the matching `/lib/modules/<rel>/build` devel tree, or `rpi deploy` again to resync |
| `make -C /lib/modules/$(uname -r)/build M=$PWD modules` fails on the Pi | `SKIP_HEADERS=1` was set during that build, so no devel tree exists for this kernel release | Re-run `build-kernel.sh` without `SKIP_HEADERS`, then `rpi pull --activate` |
| Rolled back to `linux/prebuilt` but `custom`'s modules are now "lost" | They aren't — `pull-build.sh --delete`s only the *current release's* module directory on each pull, past releases accumulate under `rootfs/lib/modules/` until manually cleaned | `ssh rpi4 'ls /lib/modules'` to confirm; clean up stale ones with `sudo rm -rf` if disk space matters |
| Deploy "worked" but the Pi still shows the old `uname -r` | Forgot the reboot — nothing short of a reboot re-fetches the TFTP kernel | `rpi reboot`, or just use `rpi deploy` which always reboots |
