#!/usr/bin/env bash
# Builds a QNX Hypervisor GUEST image (qnx800-guest-1.ifs) for the RPi4,
# from the separate "Hypervisor Guest ARM" BSP zip — NOT the same thing as
# the host IFS built by build-ifs.sh. Run it ON the build machine, after:
#   1. the base RPi4 BSP + QNX Hypervisor packages are installed (see
#      docs/06-qnx-hypervisor.md "Entitlement / package install" section)
#   2. BSP_hyp-guest-arm_be-800*.zip has been downloaded into
#      $QNX_SDP/bsp/ (it's pulled down by the hypervisor_guest_arm package
#      install, alongside the base SDP)
#
# Usage: scripts/qnx/build-hypervisor-guest-ifs.sh [guest-1|guest-2] [--out <dir>]
# Output: $QNX_SDP/bsp/hyp-guest-arm/images/<guest>/<guest>.ifs
#         (also copied to --out <dir> if given, ready for scp/NFS-copy to the
#         host's qnx/hypervisor/rootfs/ share)
#
# env: QNX_SDP (~/qnx/sdp/qnx800)
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
source "$HERE/../build-machine/env.sh"

GUEST=${1:-guest-1}
shift || true
OUT_DIR=""
[ "${1:-}" = "--out" ] && { OUT_DIR=${2:?}; shift 2; }

case "$GUEST" in
  guest-1) BOARD=qnx800-guest-1 ;;
  guest-2) BOARD=qnx800-guest-2 ;;
  *) echo "unknown guest '$GUEST' (expected: guest-1|guest-2)"; exit 1 ;;
esac

BSP_ZIP=$(find "$QNX_SDP/bsp" -maxdepth 1 -iname 'BSP_hyp-guest-arm_*.zip' | head -1)
EXTRACT_DIR="$QNX_SDP/bsp/hyp-guest-arm"
if [ ! -d "$EXTRACT_DIR/images/$GUEST" ]; then
  [ -n "$BSP_ZIP" ] || { echo "no BSP_hyp-guest-arm_*.zip found under $QNX_SDP/bsp/ - install com.qnx.qnx800.bsp.hypervisor_guest_arm first"; exit 1; }
  echo "== extracting $BSP_ZIP -> $EXTRACT_DIR =="
  mkdir -p "$EXTRACT_DIR"
  (cd "$EXTRACT_DIR" && unzip -oq "$BSP_ZIP")
fi

IMAGES_DIR="$EXTRACT_DIR/images/$GUEST"
BUILD_FILE="$BOARD.build"
[ -f "$IMAGES_DIR/$BUILD_FILE" ] || { echo "missing $IMAGES_DIR/$BUILD_FILE"; exit 1; }

[ -f "$QNX_SDP/qnxsdp-env.sh" ] || { echo "missing $QNX_SDP/qnxsdp-env.sh"; exit 1; }
# shellcheck disable=SC1090
source "$QNX_SDP/qnxsdp-env.sh"
command -v mkifs >/dev/null || { echo "mkifs not on PATH even after sourcing qnxsdp-env.sh"; exit 1; }

# IMPORTANT: this guest BSP's binaries (startup-armv8_fm, wdtkick, shmem-guest) live
# under bsp/hyp-guest-arm/prebuilt/, SEPARATE from the main $QNX_TARGET tree used for
# everything else (procnto, ksh, io-sock, dhcpcd, sshd, ...). mkifs needs both search
# roots, guest-specific prebuilt first so it wins over any same-named file in the main
# target tree.
cd "$IMAGES_DIR"
IFS_NAME="$BOARD.ifs"
echo "== mkifs -a$BOARD -r$EXTRACT_DIR/prebuilt -r\$QNX_TARGET/aarch64le $BUILD_FILE -> $IFS_NAME =="
mkifs -v "-a$BOARD" -r"$EXTRACT_DIR/prebuilt" -r"$QNX_TARGET/aarch64le" "$BUILD_FILE" "$IFS_NAME"
ls -l "$IMAGES_DIR/$IFS_NAME"

if [ -n "$OUT_DIR" ]; then
  mkdir -p "$OUT_DIR"
  cp "$IMAGES_DIR/$IFS_NAME" "$OUT_DIR/"
  echo "copied to $OUT_DIR/$IFS_NAME"
fi
echo "deploy by copying $IMAGES_DIR/$IFS_NAME (+ a .qvmconf, see docs/06-qnx-hypervisor.md) into the"
echo "host's qnx/hypervisor/rootfs/ NFS share, then on the Pi: fs-nfs3 &, mount -t nfs <host>:<path> /var/qnx-storage,"
echo "cd /var/qnx-storage && qvm @$BOARD.qvmconf   <-- note the leading '@', qvm will NOT accept a bare filename"
