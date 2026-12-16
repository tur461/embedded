#!/usr/bin/env bash
# Builds the C++ and Rust sysinfo-poller custom apps for every supported target. Run it ON the
# build machine:
#   scripts/build-machine/build-custom-apps.sh              (all targets)
#   scripts/build-machine/build-custom-apps.sh qnx|linux     (just one OS family)
#
# Targets:
#   qnx    (QNX native/Hypervisor guest, aarch64le) - needs $QNX_SDP sourced via qnxsdp-env.sh
#          cpp:  cpp/qnx/Makefile   (q++/qcc -Vgcc_ntoaarch64le)
#          rust: rust/sysinfo_poller_qnx - tier-3 target, built from source via -Z build-std on
#                nightly (QNX 8.0 has no prebuilt rust-std for it yet; the closest built-in rustc
#                target spec compatible with QNX 8.0's io-sock networking stack is
#                aarch64-unknown-nto-qnx710_iosock - there is no "...qnx800" target. See that
#                crate's build.rs for why the C code is reused via FFI instead of a pure-Rust
#                reimplementation)
#   linux  (Xen dom0/domU, plain aarch64 Linux) - needs aarch64-linux-gnu-{gcc,g++} (from
#          scripts/build-machine/bootstrap.sh)
#          cpp:  cpp/linux/Makefile  (aarch64-linux-gnu-g++)
#          rust: rust/sysinfo_poller_linux --target aarch64-unknown-linux-gnu
#
# env: CUSTOM_APPS (~/works/embedded/RPI/rpi4-custom-apps), QNX_SDP, QNX_CC (qcc),
#      QNX_TARGET_FLAGS (-Vgcc_ntoaarch64le)
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
source "$HERE/env.sh"
WHAT=${1:-all}

build_qnx() {
  [ -f "$QNX_SDP/qnxsdp-env.sh" ] || { echo "QNX SDP not found at $QNX_SDP - skipping qnx targets"; return 1; }
  # shellcheck disable=SC1090
  source "$QNX_SDP/qnxsdp-env.sh"
  echo "== cpp/qnx =="
  make -C "$CUSTOM_APPS/cpp/qnx" clean all

  echo "== rust/sysinfo_poller_qnx (nightly, -Z build-std) =="
  ( cd "$CUSTOM_APPS/rust/sysinfo_poller_qnx" && \
    QNX_CC=${QNX_CC:-qcc} QNX_TARGET_FLAGS=${QNX_TARGET_FLAGS:--Vgcc_ntoaarch64le} \
    cargo +nightly build --release --target "${QNX_RUST_TARGET:-aarch64-unknown-nto-qnx710_iosock}" \
      -Z build-std=std,panic_abort )
}

build_linux() {
  have aarch64-linux-gnu-gcc || { echo "aarch64-linux-gnu-gcc not found - skipping linux targets"; return 1; }
  echo "== cpp/linux =="
  make -C "$CUSTOM_APPS/cpp/linux" clean all

  echo "== rust/sysinfo_poller_linux =="
  ( cd "$CUSTOM_APPS/rust/sysinfo_poller_linux" && \
    cargo build --release --target aarch64-unknown-linux-gnu )
}

case "$WHAT" in
  qnx)   build_qnx ;;
  linux) build_linux ;;
  all)   build_qnx || true; build_linux || true ;;
  *) echo "usage: build-custom-apps.sh [qnx|linux|all]"; exit 1 ;;
esac

echo
echo "Binaries:"
find "$CUSTOM_APPS/cpp" -maxdepth 2 -type f -executable \! -name "*.sh" 2>/dev/null
find "$CUSTOM_APPS/rust" -path "*/release/sysinfo-poller-*" -maxdepth 5 -type f -executable 2>/dev/null
