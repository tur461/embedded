#!/bin/bash
# Installs the sysinfo-poller apps + systemd units into a Xen domU guest rootfs, labeling its
# log-capture source as "xen-domu-<guest-name>-{cpp,rust}" (both binaries are the exact same
# plain-aarch64-Linux build used for dom0; see deploy/xen-dom0/install.sh - the only difference is
# the SYSINFO_POLLER_SOURCE env var baked into the systemd units here).
# Usage: ./install.sh <path-to-domu-rootfs> <guest-name>   (e.g. ./install.sh /srv/rpi4/xen/domu/guest1/rootfs guest1)
set -euo pipefail
ROOTFS="${1:?usage: install.sh <domu-rootfs-path> <guest-name>}"
GUEST="${2:?usage: install.sh <domu-rootfs-path> <guest-name>}"
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

install -Dm755 "$SRC_DIR/cpp/linux/sysinfo-poller-linux" "$ROOTFS/usr/local/bin/sysinfo-poller-linux-cpp"
install -Dm755 "$SRC_DIR/rust/sysinfo_poller_linux/target/aarch64-unknown-linux-gnu/release/sysinfo-poller-linux" \
    "$ROOTFS/usr/local/bin/sysinfo-poller-linux-rust"

sed "s/__GUEST__/$GUEST/" "$SRC_DIR/deploy/xen-domu/sysinfo-poller-cpp.service.tmpl" \
    > "$ROOTFS/etc/systemd/system/sysinfo-poller-cpp.service"
sed "s/__GUEST__/$GUEST/" "$SRC_DIR/deploy/xen-domu/sysinfo-poller-rust.service.tmpl" \
    > "$ROOTFS/etc/systemd/system/sysinfo-poller-rust.service"
chmod 644 "$ROOTFS/etc/systemd/system/sysinfo-poller-cpp.service" "$ROOTFS/etc/systemd/system/sysinfo-poller-rust.service"

mkdir -p "$ROOTFS/etc/systemd/system/multi-user.target.wants"
ln -sf ../sysinfo-poller-cpp.service "$ROOTFS/etc/systemd/system/multi-user.target.wants/sysinfo-poller-cpp.service"
ln -sf ../sysinfo-poller-rust.service "$ROOTFS/etc/systemd/system/multi-user.target.wants/sysinfo-poller-rust.service"

echo "Installed sysinfo-poller apps (source=xen-domu-$GUEST-{cpp,rust}) + enabled systemd units into $ROOTFS"
