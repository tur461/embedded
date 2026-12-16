#!/usr/bin/env bash
# Runs on the BUILD machine. Builds a Xen dom0-capable Linux kernel for the Pi 4 (arm64)
# using the SAME rpi-linux source tree as the normal Linux profile, but an out-of-tree
# object dir (O=) + separate .config, so it never clobbers the linux/custom kernel build.
# Output goes to ~/works/embedded/out-xen-dom0/{tftp,rootfs}.
#   usage: build-dom0-kernel.sh [make-target...]   e.g. no args = Image.gz dtbs modules
set -euo pipefail
SRC=${SRC:-$HOME/works/embedded/rpi-linux}
OBJ=${OBJ:-$HOME/works/embedded/rpi-linux-xen-dom0-build}
OUT=${OUT:-$HOME/works/embedded/out-xen-dom0}
J=${J:-$(nproc)}
export ARCH=arm64 CROSS_COMPILE=${CROSS_COMPILE:-aarch64-linux-gnu-}
LOCALVER=${LOCALVER:--xen-dom0}

mkdir -p "$OBJ"
cd "$SRC"
MAKE="make O=$OBJ"
[ -f "$OBJ/.config" ] || $MAKE bcm2711_defconfig
"$SRC"/scripts/config --file "$OBJ/.config" --set-str LOCALVERSION "$LOCALVER"
FRAGDIR=${FRAGDIR:-$HOME/works/embedded/kernel-fragments}
for f in "$FRAGDIR"/xen-dom0.config "$FRAGDIR"/common-*.config; do
  [ -f "$f" ] && "$SRC"/scripts/kconfig/merge_config.sh -m -O "$OBJ" "$OBJ/.config" "$f" >/dev/null && echo "merged fragment $(basename "$f")"
done
$MAKE olddefconfig
if [ $# -gt 0 ]; then $MAKE -j"$J" "$@"; exit; fi
$MAKE -j"$J" Image.gz dtbs modules

rm -rf "$OUT"; mkdir -p "$OUT/tftp/overlays" "$OUT/rootfs"
cp "$OBJ/arch/arm64/boot/Image.gz" "$OUT/tftp/kernel8.img"
cp "$OBJ/arch/arm64/boot/dts/broadcom/bcm2711-rpi-4-b.dtb" "$OUT/tftp/" 2>/dev/null || true
cp "$OBJ"/arch/arm64/boot/dts/overlays/*.dtb* "$OUT/tftp/overlays/" 2>/dev/null || true
$MAKE modules_install INSTALL_MOD_PATH="$OUT/rootfs" INSTALL_MOD_STRIP=1
rm -f "$OUT"/rootfs/lib/modules/*/build
$MAKE -s kernelrelease > "$OUT/release"
echo "Built $(cat "$OUT/release") -> $OUT"
