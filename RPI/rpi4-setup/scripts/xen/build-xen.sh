#!/usr/bin/env bash
# Builds the Xen hypervisor binary (ARM64, for dom0 boot on the RPi4) from source.
# Run it ON the build machine, after scripts/build-machine/bootstrap.sh has cloned $XEN_SRC.
#   scripts/xen/build-xen.sh
# Output: $XEN_SRC/xen/xen (ELF, Linux "Image" boot-protocol compatible - booti works on it
# directly). Combine it with the dom0 kernel via build-dom0-blob.sh before deploying.
#
# HOSTCC/HOSTCXX MUST be forced to the native gcc/g++ (not left to cross-compile), or Xen's
# build system cross-compiles its own host-side build tools (e.g. fixdep) which then fail to
# execute on the build machine - discovered the hard way during the original dom0 bring-up.
#
# env: XEN_SRC (~/xen)
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
source "$HERE/../build-machine/env.sh"

[ -d "$XEN_SRC/.git" ] || { echo "Xen source not found at $XEN_SRC - run scripts/build-machine/bootstrap.sh first"; exit 1; }

cd "$XEN_SRC"
export CROSS_COMPILE=aarch64-linux-gnu- HOSTCC=gcc HOSTCXX=g++
make -j"$(nproc)" dist-xen
ls -l xen/xen
echo "deploy: combine with the dom0 kernel via scripts/xen/build-dom0-blob.sh, then scp the"
echo "  resulting blob to <host>:/srv/rpi4/xen/dom0/tftp/xen-dom0-blob.bin"
