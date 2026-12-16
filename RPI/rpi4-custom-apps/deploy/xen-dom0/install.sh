#!/bin/bash
# Installs the sysinfo-poller apps + systemd units into a Xen dom0 rootfs.
# Usage: ./install.sh <path-to-dom0-rootfs>
set -euo pipefail
ROOTFS="${1:?usage: install.sh <dom0-rootfs-path>}"
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

install -Dm755 "$SRC_DIR/cpp/linux/sysinfo-poller-linux" "$ROOTFS/usr/local/bin/sysinfo-poller-linux-cpp"
install -Dm755 "$SRC_DIR/rust/sysinfo_poller_linux/target/aarch64-unknown-linux-gnu/release/sysinfo-poller-linux" \
    "$ROOTFS/usr/local/bin/sysinfo-poller-linux-rust"
install -Dm644 "$SRC_DIR/deploy/xen-dom0/sysinfo-poller-cpp.service" \
    "$ROOTFS/etc/systemd/system/sysinfo-poller-cpp.service"
install -Dm644 "$SRC_DIR/deploy/xen-dom0/sysinfo-poller-rust.service" \
    "$ROOTFS/etc/systemd/system/sysinfo-poller-rust.service"

mkdir -p "$ROOTFS/etc/systemd/system/multi-user.target.wants"
ln -sf ../sysinfo-poller-cpp.service "$ROOTFS/etc/systemd/system/multi-user.target.wants/sysinfo-poller-cpp.service"
ln -sf ../sysinfo-poller-rust.service "$ROOTFS/etc/systemd/system/multi-user.target.wants/sysinfo-poller-rust.service"

echo "Installed sysinfo-poller apps + enabled systemd units into $ROOTFS"
