#!/usr/bin/env bash
# Mirrors this host's RPi-related work (rpi4-setup, rpi4-custom-apps, rpi_docs)
# to the build machine under ~/works/embedded/RPI, so build-machine-side work
# (QNX/Xen builds) stays alongside a copy of the host-side scripts/docs.
set -euo pipefail
BUILD_HOST="${BUILD_HOST:-build}"
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"

ssh "$BUILD_HOST" "mkdir -p ~/works/embedded/RPI"
for d in rpi4-setup rpi4-custom-apps rpi_docs; do
  rsync -a --info=stats1 "$SRC_DIR/$d" "$BUILD_HOST:~/works/embedded/RPI/"
done
echo "Synced to $BUILD_HOST:~/works/embedded/RPI/"
