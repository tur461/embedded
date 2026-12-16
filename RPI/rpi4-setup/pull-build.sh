#!/usr/bin/env bash
# Run on the laptop: fetch the build machine's output into the "custom" profile.
#   usage: pull-build.sh [--activate]    (--activate also points the live TFTP root at "custom")
set -euo pipefail
HOST=${HOST:-build}
REMOTE=${REMOTE:-'~/works/embedded/out'}
C=/srv/rpi4/linux/custom
HERE=$(dirname "$(readlink -f "$0")")
rel=$(ssh "$HOST" "cat $REMOTE/release")
echo "Pulling $rel from $HOST"
# kernel, DTBs, overlays only; config.txt/cmdline.txt/u-boot.bin/firmware in the profile stay untouched
rsync -rltv --chown="$(id -un):$(id -gn)" "$HOST:$REMOTE/tftp/" "$C/tftp/"
# modules go into the NFS root (root-owned); stage as the user first so ssh uses our key
STAGE=$(mktemp -d); trap 'rm -rf "$STAGE"' EXIT
rsync -rlt "$HOST:$REMOTE/rootfs/lib/modules/$rel/" "$STAGE/"
sudo mkdir -p "$C/rootfs/lib/modules/$rel"
sudo rsync -rlt --delete --chown=root:root "$STAGE/" "$C/rootfs/lib/modules/$rel/"
echo "$rel" | sudo tee "$C/.last-build" >/dev/null
[ "${1:-}" = --activate ] && sudo "$HERE/use-profile.sh" linux/custom
echo "Done. Switch with: sudo $HERE/use-profile.sh linux/custom   (then reboot the Pi)"
