#!/usr/bin/env bash
# Runs on the BUILD machine (~/works/embedded). Builds kernel + DTBs + overlays + modules for the Pi 4 (arm64)
# into ~/works/embedded/out/{tftp,rootfs}. The laptop fetches them with pull-build.sh.
#   usage: build-kernel.sh [make-target...]     e.g. no args = Image.gz dtbs modules
# Config fragments: every *.config in $FRAGDIR (default ~/works/embedded/kernel-fragments) is merged into
# .config before building (see rpi4-setup/kernel/ for examples). Fragments win over menuconfig changes to
# the same symbols, so keep durable choices there.
set -euo pipefail
SRC=${SRC:-$HOME/works/embedded/rpi-linux}
OUT=${OUT:-$HOME/works/embedded/out}
J=${J:-$(nproc)}
export ARCH=arm64 CROSS_COMPILE=${CROSS_COMPILE:-aarch64-linux-gnu-}
LOCALVER=${LOCALVER:--rpi-custom}   # keeps /lib/modules/<release> separate from the stock kernel

cd "$SRC"
[ -f .config ] || make bcm2711_defconfig
scripts/config --set-str LOCALVERSION "$LOCALVER"
FRAGDIR=${FRAGDIR:-$HOME/works/embedded/kernel-fragments}
for f in "$FRAGDIR"/*.config; do
  [ -f "$f" ] && scripts/kconfig/merge_config.sh -m -O . .config "$f" >/dev/null && echo "merged fragment $(basename "$f")"
done
make olddefconfig
if [ $# -gt 0 ]; then make -j"$J" "$@"; exit; fi
make -j"$J" Image.gz dtbs modules

rm -rf "$OUT"; mkdir -p "$OUT/tftp/overlays" "$OUT/rootfs"
cp arch/arm64/boot/Image.gz "$OUT/tftp/kernel8.img"
cp arch/arm64/boot/dts/broadcom/bcm2711-rpi-4-b.dtb arch/arm64/boot/dts/broadcom/bcm2711-rpi-400.dtb \
   arch/arm64/boot/dts/broadcom/bcm2711-rpi-cm4.dtb "$OUT/tftp/" 2>/dev/null || true
cp arch/arm64/boot/dts/overlays/*.dtb* "$OUT/tftp/overlays/" 2>/dev/null || true
make modules_install INSTALL_MOD_PATH="$OUT/rootfs" INSTALL_MOD_STRIP=1
rm -f "$OUT"/rootfs/lib/modules/*/build
make -s kernelrelease > "$OUT/release"
echo "Built $(cat "$OUT/release") -> $OUT"
