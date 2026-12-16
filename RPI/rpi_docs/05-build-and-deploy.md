# Build on the build machine, deploy via the laptop

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


Builds run on a faster machine; the laptop only fetches artifacts.

## Kernel version
The stock kernel was `6.18.50+rpt-rpi-v8`; the custom one is now `6.18.66-rpi-custom+`. Use the matching branch `rpi-6.18.y` (not `rpi-6.12.y`, which is what is currently cloned in `../rpi-linux`; a partial local build there was stopped and cleaned up). Re-clone or `git fetch --depth=1 origin rpi-6.18.y` on the build machine.

## Build (Pi 4 = 64-bit, bcm2711)
```
git clone --depth=1 --branch rpi-6.18.y https://github.com/raspberrypi/linux.git rpi-linux
cd rpi-linux
export ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-
make bcm2711_defconfig
# optional: LOCALVERSION so modules don't collide with the stock kernel
make -j$(nproc) Image modules dtbs
mkdir -p ../stage/{boot/overlays,rootfs}
cp arch/arm64/boot/Image ../stage/boot/kernel8.img
cp arch/arm64/boot/dts/broadcom/bcm2711-rpi-4-b.dtb ../stage/boot/
cp arch/arm64/boot/dts/overlays/*.dtb* ../stage/boot/overlays/
make INSTALL_MOD_PATH=../stage/rootfs modules_install
```
Tools needed there: `aarch64-linux-gnu-gcc`, `make`, `bc`, `dtc`, `flex`, `bison`, `openssl`, `libelf`.

## Deploy (custom profile)
Artifacts go only into the `custom` profile; `prebuilt` stays untouched as a known-good fallback.
```
rsync -a <build-host>:stage/boot/   /srv/rpi4/linux/custom/tftp/
sudo rsync -a <build-host>:stage/rootfs/ /srv/rpi4/linux/custom/rootfs/
rpi4-setup/use-profile.sh linux/custom
```
Make sure `custom/tftp/cmdline.txt` still points at `/srv/rpi4/linux/custom/rootfs`. Then reboot the Pi. To go back: `use-profile.sh linux/prebuilt` and reboot. `pull-build.sh` (below) automates this.

## Driver and DTB overlay work
- Out-of-tree modules: build against the same tree with `make -C ../rpi-linux M=$PWD modules`, install into `stage/rootfs`.
- Overlays: add `.dts` under `arch/arm64/boot/dts/overlays/`, list it in the `Makefile`, enable in `config.txt` with `dtoverlay=<name>`.
- Quick overlay-only iteration: edit and compile with `dtc`, copy to `/srv/rpi4/linux/custom/tftp/overlays/`, run `use-profile.sh linux/custom`, reboot.

## Build machine (set up)
- Ubuntu 24.04, 16 cores, 61 GB RAM. `ssh build` (key login) = `tur461@192.168.0.8` (static IP on its LAN adapter; it was .53 via DHCP, Wi-Fi .54).
- Source: `~/works/embedded/rpi-linux` (raspberrypi/linux, shallow, branch `rpi-6.18.y`, matches the Pi's 6.18).
- Build: `~/works/embedded/build-kernel.sh` (copy of `rpi4-setup/build-kernel.sh`): `bcm2711_defconfig`, `LOCALVERSION=-rpi-custom`
  (modules land in `/lib/modules/<ver>-rpi-custom`, so the stock kernel stays bootable), cross-compiled with `aarch64-linux-gnu-`.
  Output in `~/works/embedded/out/{tftp,rootfs,release}`: `kernel8.img` (Image.gz), DTBs, overlays, modules.
  Extra args are passed to make, e.g. `./build-kernel.sh menuconfig`, `./build-kernel.sh dtbs`.
- Deploy (on the laptop): `rpi4-setup/pull-build.sh` copies kernel/DTBs/overlays into `/srv/rpi4/linux/custom/tftp` and modules
  into `/srv/rpi4/linux/custom/rootfs/lib/modules/<release>`, leaving `config.txt`, `cmdline.txt`, `u-boot.bin` and firmware alone.
  Then `sudo rpi4-setup/use-profile.sh linux/custom` and reboot the Pi (the custom profile's `cmdline.txt` already points at the custom NFS root).
- Fallback: `sudo rpi4-setup/use-profile.sh linux/prebuilt` and reboot.

### First custom kernel (verified)
`build-kernel.sh` on the build machine (about 17 min on 16 cores), then `rpi4-setup/pull-build.sh --activate`
(needs sudo; non-interactive use: `SUDO_ASKPASS` plus a `sudo -A` wrapper on PATH), then reboot the Pi.
Result: `uname -r` = `6.18.66-rpi-custom+`, root = `192.168.0.5:/srv/rpi4/linux/custom/rootfs`.
