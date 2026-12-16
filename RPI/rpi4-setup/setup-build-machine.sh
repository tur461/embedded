#!/usr/bin/env bash
# Prepare a fresh Ubuntu/Debian machine as the kernel BUILD machine for the Pi 4.
# Run it ON the build machine (it uses sudo for apt):
#     scp setup-build-machine.sh build:/tmp/ && ssh -t build bash /tmp/setup-build-machine.sh
# Afterwards copy build-kernel.sh over (this script does it if it sits next to it) and run it.
#
# env: BRANCH (rpi-6.18.y, must match the Pi's running kernel series), WORK (~/works/embedded)
set -euo pipefail
BRANCH=${BRANCH:-rpi-6.18.y}
WORK=${WORK:-$HOME/works/embedded}
HERE=$(dirname "$(readlink -f "$0")")

sudo apt-get update
sudo apt-get install -y git build-essential bc bison flex libssl-dev libelf-dev libncurses-dev \
  gcc-aarch64-linux-gnu device-tree-compiler rsync kmod cpio xz-utils python3 u-boot-tools swig \
  python3-dev python3-setuptools libgnutls28-dev uuid-dev

mkdir -p "$WORK"
if [ ! -d "$WORK/rpi-linux/.git" ]; then
  git clone --depth=1 --branch "$BRANCH" https://github.com/raspberrypi/linux.git "$WORK/rpi-linux"
else
  echo "rpi-linux already present ($(git -C "$WORK/rpi-linux" rev-parse --abbrev-ref HEAD))"
fi
[ -f "$HERE/build-kernel.sh" ] && install -m755 "$HERE/build-kernel.sh" "$WORK/build-kernel.sh"

echo "ready: $(aarch64-linux-gnu-gcc --version | head -1)"
echo "next:  $WORK/build-kernel.sh     (about 17 min on 16 cores)"
