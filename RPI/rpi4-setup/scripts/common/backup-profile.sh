#!/usr/bin/env bash
# backup-profile.sh - snapshot a /srv/rpi4/<profile> directory (tftp/ + rootfs/)
# to a timestamped tarball, so you can experiment on a profile and roll back
# instead of having to re-finalize/re-build from scratch.
#
# Usage:
#   sudo ./backup-profile.sh <profile>              full backup (tftp/ + rootfs/)
#   sudo ./backup-profile.sh <profile> --tftp-only   just tftp/ (fast, small - boot files/config only)
#   BACKUP_DIR=/path ./backup-profile.sh <profile>   change destination (default /srv/rpi4-backups)
#
# Profile names match the /srv/rpi4/<profile> layout, e.g. linux/custom,
# qnx/native, qnx/hypervisor, xen/dom0.
set -euo pipefail
RPI_ROOT=/srv/rpi4
BACKUP_DIR=${BACKUP_DIR:-/srv/rpi4-backups}
PROFILE=${1:?"usage: $0 <profile> [--tftp-only]"}
TFTP_ONLY=0
[ "${2:-}" = "--tftp-only" ] && TFTP_ONLY=1

SRC="$RPI_ROOT/$PROFILE"
[ -d "$SRC" ] || { echo "no such profile: $PROFILE (looked in $SRC)" >&2; exit 1; }
[ "$EUID" -eq 0 ] || { echo "run with sudo (reads rootfs files owned by various uids)" >&2; exit 1; }

mkdir -p "$BACKUP_DIR"
SAFE_NAME=$(echo "$PROFILE" | tr '/' '-')
STAMP=$(date +%Y%m%d-%H%M%S)
OUT="$BACKUP_DIR/${SAFE_NAME}-${STAMP}.tar.gz"

if [ "$TFTP_ONLY" = 1 ]; then
  echo "backing up $SRC/tftp only -> $OUT"
  tar -C "$RPI_ROOT" -czf "$OUT" "$PROFILE/tftp"
else
  echo "backing up $SRC (tftp/ + rootfs/) -> $OUT  (this can take a while for large rootfs)"
  tar -C "$RPI_ROOT" -czf "$OUT" "$PROFILE"
fi

chown "${SUDO_USER:-root}": "$OUT" 2>/dev/null || true
echo "done: $OUT ($(du -h "$OUT" | cut -f1))"
echo "restore with: sudo ./restore-profile.sh $OUT [<profile>]"
