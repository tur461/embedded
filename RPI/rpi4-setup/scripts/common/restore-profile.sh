#!/usr/bin/env bash
# restore-profile.sh - restore a tarball produced by backup-profile.sh back
# into /srv/rpi4/<profile>, overwriting whatever is currently there.
#
# Usage:
#   sudo ./restore-profile.sh <backup.tar.gz> [<profile-override>]
#
# <profile-override> lets you restore a backup under a different profile
# name (e.g. restoring qnx/native's backup into a new qnx/native-rollback
# for comparison) instead of overwriting the original profile it came from.
# Without it, the profile name is taken from the tarball's top-level path.
set -euo pipefail
RPI_ROOT=/srv/rpi4
ARCHIVE=${1:?"usage: $0 <backup.tar.gz> [<profile-override>]"}
OVERRIDE=${2:-}

[ -f "$ARCHIVE" ] || { echo "no such file: $ARCHIVE" >&2; exit 1; }
[ "$EUID" -eq 0 ] || { echo "run with sudo" >&2; exit 1; }

ORIG_PROFILE=$(set +o pipefail; tar -tzf "$ARCHIVE" | head -1 | cut -d/ -f1-2)
[ -n "$ORIG_PROFILE" ] || { echo "could not determine profile name from archive contents" >&2; exit 1; }
PROFILE=${OVERRIDE:-$ORIG_PROFILE}

if [ -d "$RPI_ROOT/$PROFILE" ]; then
  echo ">>> /srv/rpi4/$PROFILE already exists and will be overwritten by this restore."
  read -rp "continue? [y/N] " ans
  [ "$ans" = y ] || [ "$ans" = Y ] || { echo "aborted."; exit 1; }
fi

echo "restoring $ARCHIVE -> $RPI_ROOT/$PROFILE"
if [ -n "$OVERRIDE" ] && [ "$OVERRIDE" != "$ORIG_PROFILE" ]; then
  TMP=$(mktemp -d)
  tar -xzf "$ARCHIVE" -C "$TMP"
  mkdir -p "$RPI_ROOT/$(dirname "$PROFILE")"
  rm -rf "${RPI_ROOT:?}/${PROFILE:?}"
  mv "$TMP/$ORIG_PROFILE" "$RPI_ROOT/$PROFILE"
  rmdir "$TMP" 2>/dev/null || rm -rf "$TMP"
else
  tar -xzf "$ARCHIVE" -C "$RPI_ROOT"
fi

echo "done. If this profile is currently live, re-apply it with:"
echo "  sudo $(dirname "$(readlink -f "$0")")/../../use-profile.sh $PROFILE"
