#!/usr/bin/env bash
# Build U-Boot (64-bit, Pi 4) with TFTP netboot, and install u-boot.bin into the profile tftp dirs.
# Usage: ./build-uboot.sh   (source tree: ../u-boot, tag v2026.10)
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=${SRC:-$HERE/../u-boot}
cd "$SRC"
export CROSS_COMPILE=aarch64-linux-gnu- ARCH=arm

ENV=board/raspberrypi/rpi/rpi.env
git checkout -q -- "$ENV"
cat "$HERE/u-boot/netboot.env" >> "$ENV"

make rpi_4_defconfig
scripts/kconfig/merge_config.sh -m .config "$HERE/u-boot/netboot.config" >/dev/null
make olddefconfig
make -j"$(nproc)"

for p in linux/prebuilt linux/custom qnx/native xen/dom0; do
  mkdir -p "/srv/rpi4/$p/tftp"
  install -m 644 u-boot.bin "/srv/rpi4/$p/tftp/u-boot.bin"
done
# Same u-boot.bin binary everywhere - bootos (compiled in) picks netboot/qnxboot/xenboot
# per-profile based on /chosen/ostype (set by each profile's ostype-{linux,qnx,xen} overlay,
# see rpi4-setup/scripts/common/overlays/).
ls -l u-boot.bin
