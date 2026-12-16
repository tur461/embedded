#!/usr/bin/env bash
# Build an out-of-tree kernel module on the BUILD machine against the same tree as the running kernel,
# fetch the .ko files back, and optionally push/load/install them.
#
#   usage: build-module.sh <module-dir> [--push] [--load] [--install]
#     --push     scp the .ko files to the Pi (/tmp)
#     --load     push, then (re)load them with insmod on the Pi (asks for the Pi's sudo password)
#     --install  copy into the custom NFS root under /lib/modules/<release>/extra and run depmod,
#                so "sudo modprobe <name>" works on the Pi and survives reboots
#
# <module-dir> must contain a Makefile using the kbuild style (see examples/hello/Makefile).
# env: BUILD_HOST (build), PI_HOST (rpi4), REMOTE_SRC (~/works/embedded/rpi-linux), PROFILE (linux/custom)
set -euo pipefail

DIR=${1:?module directory}; shift || true
BUILD_HOST=${BUILD_HOST:-build}
PI_HOST=${PI_HOST:-rpi4}
REMOTE_SRC=${REMOTE_SRC:-'~/works/embedded/rpi-linux'}
PROFILE=${PROFILE:-linux/custom}
PUSH=0 LOAD=0 INSTALL=0
for a in "$@"; do
  case $a in
    --push) PUSH=1 ;;
    --load) PUSH=1 LOAD=1 ;;
    --install) INSTALL=1 ;;
    *) echo "unknown option $a"; exit 1 ;;
  esac
done

DIR=$(readlink -f "$DIR")
NAME=$(basename "$DIR")
RDIR="~/works/embedded/modules/$NAME"

ssh "$BUILD_HOST" "mkdir -p $RDIR"
rsync -a --delete --exclude='*.ko' --exclude='*.o' --exclude='*.mod*' --exclude='.*.cmd' \
      --exclude='Module.symvers' --exclude='modules.order' "$DIR/" "$BUILD_HOST:$RDIR/"
# the Makefile's KDIR defaults to ~/works/embedded/rpi-linux; override it if the source lives elsewhere
ssh "$BUILD_HOST" "make -C $RDIR KDIR=$REMOTE_SRC"
rsync -a --include='*.ko' --exclude='*' "$BUILD_HOST:$RDIR/" "$DIR/"
KOS=$(cd "$DIR" && ls ./*.ko)
echo "built: $KOS"
for k in $KOS; do modinfo "$DIR/$k" 2>/dev/null | grep -E '^(name|vermagic)' || true; done

if [ "$INSTALL" = 1 ]; then
  REL=$(cat "/srv/rpi4/$PROFILE/.last-build" 2>/dev/null) || { echo "no /srv/rpi4/$PROFILE/.last-build (run pull-build.sh first)"; exit 1; }
  sudo mkdir -p "/srv/rpi4/$PROFILE/rootfs/lib/modules/$REL/extra"
  for k in $KOS; do sudo install -m644 "$DIR/$k" "/srv/rpi4/$PROFILE/rootfs/lib/modules/$REL/extra/"; done
  sudo depmod -b "/srv/rpi4/$PROFILE/rootfs" "$REL"
  echo "installed into $PROFILE rootfs ($REL/extra); on the Pi: sudo modprobe <name>"
fi

if [ "$PUSH" = 1 ]; then
  for k in $KOS; do scp -q "$DIR/$k" "$PI_HOST:/tmp/"; done
  echo "pushed to $PI_HOST:/tmp/"
fi

if [ "$LOAD" = 1 ]; then
  for k in $KOS; do
    mod=$(basename "$k" .ko)
    ssh -t "$PI_HOST" "sudo rmmod $mod 2>/dev/null; sudo insmod /tmp/$mod.ko && dmesg | tail -n 15"
  done
fi
