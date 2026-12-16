#!/usr/bin/env bash
# Builds a QNX IFS image (native or hypervisor host) from the RPi4 BSP's build files, via mkifs.
# Run it ON the build machine, after the QNX SDP + RPi4 BSP are installed:
#   scripts/qnx/build-ifs.sh native            -> ifs-rpi4.raw       (plain QNX native boot)
#   scripts/qnx/build-ifs.sh hypervisor         -> ifs-rpi4-hypervisor.raw  (host hypervisor mode:
#                                                   rpi4.build + "-Q enable,el1-host" on startup)
# Output lands in $QNX_SDP/bsp/images/ (same dir as the build files) and is also copied to
# --out <dir> if given, ready for scp to the host's /srv/rpi4/qnx/<profile>/tftp/.
#
# env: QNX_SDP (~/qnx/sdp/qnx800)
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
source "$HERE/../build-machine/env.sh"

PROFILE=${1:?"usage: build-ifs.sh native|hypervisor [--out <dir>]"}
shift || true
OUT_DIR=""
[ "${1:-}" = "--out" ] && { OUT_DIR=${2:?}; shift 2; }

case "$PROFILE" in
  native)     BUILD_FILE=rpi4.build;             IFS_NAME=ifs-rpi4.raw ;;
  hypervisor) BUILD_FILE=rpi4-hypervisor.build;  IFS_NAME=ifs-rpi4-hypervisor.raw ;;
  *) echo "unknown profile '$PROFILE' (expected: native|hypervisor)"; exit 1 ;;
esac

IMAGES_DIR="$QNX_SDP/bsp/images"
[ -f "$IMAGES_DIR/$BUILD_FILE" ] || { echo "missing build file: $IMAGES_DIR/$BUILD_FILE (is the RPi4 BSP installed under \$QNX_SDP?)"; exit 1; }
[ -f "$QNX_SDP/qnxsdp-env.sh" ] || { echo "missing $QNX_SDP/qnxsdp-env.sh (QNX SDP not installed/wrong path - set QNX_SDP)"; exit 1; }

# shellcheck disable=SC1090
source "$QNX_SDP/qnxsdp-env.sh"
command -v mkifs >/dev/null || { echo "mkifs not on PATH even after sourcing qnxsdp-env.sh"; exit 1; }

cd "$IMAGES_DIR"
# Mirrors this dir's own Makefile ("ifs-rpi4.raw" target): INSTALL must point at bsp/prebuilt
# (bsp/install does NOT contain startup-bcm2711-rpi4 - a known gotcha), and the U-Boot "go"
# boot path needs "-u reg" rewritten to "-u arg" in a throwaway copy of the build file (the
# .raw/U-Boot-go variant expects the image load address passed as a startup arg, not read back
# from a fixed register convention).
GO_BUILD_FILE="${BUILD_FILE%.build}-go.build"
trap 'rm -f "$GO_BUILD_FILE"' EXIT
cp "$BUILD_FILE" "$GO_BUILD_FILE"
sed -i 's/u reg/u arg/' "$GO_BUILD_FILE"
echo "== mkifs -r../prebuilt $GO_BUILD_FILE -> $IFS_NAME =="
mkifs -v -r../prebuilt "$GO_BUILD_FILE" "$IFS_NAME"
ls -l "$IMAGES_DIR/$IFS_NAME"

if [ -n "$OUT_DIR" ]; then
  mkdir -p "$OUT_DIR"
  cp "$IMAGES_DIR/$IFS_NAME" "$OUT_DIR/"
  echo "copied to $OUT_DIR/$IFS_NAME"
fi
echo "deploy with: scp $IMAGES_DIR/$IFS_NAME <host>:/srv/rpi4/qnx/$PROFILE/tftp/<name-in-that-profile's-config.txt>"
echo "  (check the existing 'initramfs <name> 0x2000000' line in that profile's config.txt first -"
echo "   e.g. native currently uses ifs-rpi4-dev.bin, hypervisor uses ifs-rpi4-hypervisor.bin)"
