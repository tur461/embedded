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
# XEN_TARGET_ARCH=arm64 is set explicitly too - normally auto-detected from CROSS_COMPILE,
# but a stale xen/xen/.config from switching git tags can override it (see below).
#
# env: XEN_SRC (~/xen)
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
source "$HERE/../build-machine/env.sh"

[ -d "$XEN_SRC/.git" ] || { echo "Xen source not found at $XEN_SRC - run scripts/build-machine/bootstrap.sh first"; exit 1; }

cd "$XEN_SRC"
export CROSS_COMPILE=aarch64-linux-gnu- HOSTCC=gcc HOSTCXX=g++ XEN_TARGET_ARCH=arm64

# A stale xen/xen/.config left over from a previous build (e.g. before switching git tags,
# or from an arch other than arm64) is NOT regenerated automatically and silently carries
# over wrong settings (seen once as a leftover CONFIG_X86_64=y causing -m64/-msoft-float
# x86 compiler flags to leak into the aarch64-gcc invocation and fail the build). Remove it
# so dist-xen regenerates a fresh arm64 config every time.
rm -f xen/.config

make -j"$(nproc)" dist-xen
ls -l xen/xen
echo "deploy: combine with the dom0 kernel via scripts/xen/build-dom0-blob.sh, then scp the"
echo "  resulting blob to <host>:/srv/rpi4/xen/dom0/tftp/xen-dom0-blob.bin"
