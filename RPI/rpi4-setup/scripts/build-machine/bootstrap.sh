#!/usr/bin/env bash
# Bootstraps a fresh Ubuntu/Debian machine into a full RPi4 BUILD machine: kernel, U-Boot,
# QNX native/Hypervisor IFS, Xen hypervisor+dom0, and the C++/Rust custom apps - everything
# this project cross-compiles. Run it ON the build machine:
#   scp -r rpi4-setup build:/tmp/ && ssh -t build bash /tmp/rpi4-setup/scripts/build-machine/bootstrap.sh
# Idempotent: safe to re-run after interruption or to pick up new steps.
#
# What this CANNOT automate (manual, license-gated steps):
#   - QNX SDP 8.0 + RPi4 BSP install (needs your myQNX account via the QNX Software Center GUI
#     or qnxsoftwarecenter_clt). Expected at $QNX_SDP (default ~/qnx/sdp/qnx800).
#   - QNX Hypervisor guest packages (currently blocked upstream - see
#     rpi4-setup/docs/06-qnx-hypervisor.md).
# Everything else (kernel/u-boot/xen build deps, Rust cross toolchain, source clones) is
# fully automated below.
#
# env: BRANCH (rpi-6.18.y), XEN_TAG (RELEASE-4.19.0), WORK (~/works/embedded)
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
source "$HERE/env.sh"
BRANCH=${BRANCH:-rpi-6.18.y}
XEN_TAG=${XEN_TAG:-RELEASE-4.19.0}

echo "== [1/6] apt packages (kernel/u-boot/xen build deps + tools) =="
sudo apt-get update -qq
sudo apt-get install -y \
  git build-essential bc bison flex libssl-dev libelf-dev libncurses-dev \
  gcc-aarch64-linux-gnu g++-aarch64-linux-gnu device-tree-compiler rsync kmod cpio xz-utils \
  python3 python3-dev python3-setuptools u-boot-tools swig \
  libgnutls28-dev uuid-dev libyajl-dev libpixman-1-dev libaio-dev liblzma-dev libzstd-dev \
  autoconf automake libtool pkg-config wget curl picocom

echo "== [2/6] directories =="
mkdir -p "$WORK" "$WORK/RPI"

echo "== [3/6] rpi-linux (kernel source, branch $BRANCH) =="
if [ ! -d "$RPI_LINUX/.git" ]; then
  git clone --depth=1 --branch "$BRANCH" https://github.com/raspberrypi/linux.git "$RPI_LINUX"
else
  echo "already present ($(git -C "$RPI_LINUX" rev-parse --abbrev-ref HEAD))"
fi

echo "== [4/6] xen (hypervisor source, tag $XEN_TAG) =="
if [ ! -d "$XEN_SRC/.git" ]; then
  git clone --depth=1 --branch "$XEN_TAG" https://xenbits.xen.org/git-http/xen.git "$XEN_SRC" \
    || git clone --depth=1 --branch "$XEN_TAG" https://github.com/xen-project/xen.git "$XEN_SRC"
else
  echo "already present ($(git -C "$XEN_SRC" describe --tags 2>/dev/null || echo '?'))"
fi

echo "== [5/6] Rust cross toolchain (aarch64 Linux target + nightly for QNX tier-3 target) =="
if ! have rustup; then
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --default-toolchain stable
  source "$HOME/.cargo/env"
fi
rustup target add aarch64-unknown-linux-gnu
rustup toolchain install nightly -c rust-src >/dev/null 2>&1 || rustup toolchain install nightly
rustup component add rust-src --toolchain nightly

echo "== [6/6] QNX SDP / Xen artifact checks =="
if [ -f "$QNX_SDP/qnxsdp-env.sh" ]; then
  echo "QNX SDP found: $QNX_SDP"
else
  echo "QNX SDP NOT found at $QNX_SDP - install it manually (QNX Software Center, needs your"
  echo "  myQNX account) before using scripts/qnx/build-ifs.sh."
fi
if [ -d "$XEN_SRC/.git" ]; then
  echo "Xen source ready: $XEN_SRC (build with scripts/xen/build-xen.sh)"
fi

cat <<EOF

Bootstrap complete. Next steps:
  - Kernel (linux/custom profile):       $RPI_SETUP/build-kernel.sh   (or: rpi build, from the host)
  - QNX native/Hypervisor IFS:            $RPI_SETUP/scripts/qnx/build-ifs.sh native|hypervisor
  - Xen hypervisor binary:                $RPI_SETUP/scripts/xen/build-xen.sh
  - Xen dom0 kernel/dtb/blob:              $RPI_SETUP/scripts/xen/build-dom0-{kernel,dtb,blob}.sh
  - Custom apps (C++/Rust, all targets):   $RPI_SETUP/scripts/build-machine/build-custom-apps.sh
  - Or drive all of the above interactively from the host machine's:  ./rpi-ctl.sh
EOF
