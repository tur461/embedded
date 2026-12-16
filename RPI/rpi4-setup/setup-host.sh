#!/usr/bin/env bash
# Sets up TFTP + NFS for Raspberry Pi 4 network boot/development on Arch, Debian/Ubuntu or Fedora.
# Run: sudo [PI_IP=192.168.0.10 GUEST_IP=192.168.0.11 SUBNET=192.168.0.0/24 BASE=/srv/rpi4] ./setup-host.sh   (idempotent)
# GUEST_IP is the placeholder address for the first Xen domU guest (xen/domu/guest1); update it once
# the guest's actual virtual-NIC IP is assigned.
# Use it unchanged on any other server that should host the boot files (see rpi_docs/17).
# Tested on Arch. The Debian/Ubuntu and Fedora branches follow each distro's packaging but are untested.
set -euo pipefail

BASE=${BASE:-/srv/rpi4}
TFTP_DIR=$BASE/tftp
PI_IP=${PI_IP:-192.168.0.10}
GUEST_IP=${GUEST_IP:-192.168.0.11}
SUBNET=${SUBNET:-192.168.0.0/24}
OWNER=${SUDO_USER:-tur461}

[ "$EUID" -eq 0 ] || { echo "run with sudo"; exit 1; }

if command -v pacman >/dev/null; then
  DISTRO=arch;   pacman -S --needed --noconfirm nfs-utils tftp-hpa rsync
elif command -v apt-get >/dev/null; then
  DISTRO=debian; apt-get update -qq && apt-get install -y nfs-kernel-server tftpd-hpa rsync
elif command -v dnf >/dev/null; then
  DISTRO=fedora; dnf install -y nfs-utils tftp-server rsync
else
  echo "unsupported distro: install an NFS server and tftp-hpa by hand (rpi_docs/17)"; exit 1
fi

mkdir -p "$TFTP_DIR" "$BASE"/downloads \
  "$BASE"/linux/{prebuilt,custom}/{tftp,rootfs} \
  "$BASE"/qnx/{native,hypervisor}/{tftp,rootfs} \
  "$BASE"/xen/dom0/{tftp,rootfs} "$BASE"/xen/domu/guest1/{boot,rootfs}
chown -R "$OWNER": "$TFTP_DIR" "$BASE"/downloads "$BASE"/linux/{prebuilt,custom}/tftp \
  "$BASE"/qnx/{native,hypervisor}/tftp "$BASE"/xen/dom0/tftp "$BASE"/xen/domu/guest1/boot
chmod -R a+rX "$TFTP_DIR"
# rootfs stays root-owned (extracted as root); qnx/*/rootfs is reserved for post-boot NFS mounts
# (QNX netboots a TFTP-fetched IFS image, not an NFS root -- see rpi_docs and qnx/*/README.md).
# xen/dom0 NFS-roots like a normal Linux profile; xen/domu/guest1 is planned to NFS-root
# independently over its own virtual NIC once the Xen bridge network is built -- see
# rpi_docs and xen/*/README.md. Note: setup-host.sh only creates plain directories here; if you
# want QNX's rootfs backed by dedicated storage (as done on this laptop via /mnt/data bind
# mounts), set that up separately and mount it over these paths before running this script.

# --- TFTP (in.tftpd; --secure chroots to the dir) ---
case $DISTRO in
  arch|fedora)
    UNIT=tftpd.service; [ "$DISTRO" = fedora ] && UNIT=tftp.service
    BIN=$(command -v in.tftpd || echo /usr/sbin/in.tftpd)
    mkdir -p "/etc/systemd/system/$UNIT.d"
    # the packaged unit is Type=forking; --foreground needs Type=simple or systemd times out
    cat > "/etc/systemd/system/$UNIT.d/override.conf" <<EOF
[Service]
Type=simple
ExecStart=
ExecStart=$BIN --foreground --listen --secure --umask 022 $TFTP_DIR
EOF
    ;;
  debian)
    UNIT=tftpd-hpa.service
    cat > /etc/default/tftpd-hpa <<EOF
TFTP_USERNAME="tftp"
TFTP_DIRECTORY="$TFTP_DIR"
TFTP_ADDRESS=":69"
TFTP_OPTIONS="--secure --umask 022"
EOF
    ;;
esac

# --- NFS ---
for p in linux/prebuilt linux/custom qnx/native qnx/hypervisor xen/dom0; do
  EXPORT="$BASE/$p/rootfs $PI_IP(rw,sync,no_subtree_check,no_root_squash)"
  grep -qxF "$EXPORT" /etc/exports 2>/dev/null || echo "$EXPORT" >> /etc/exports
done
EXPORT="$BASE/xen/domu/guest1/rootfs $GUEST_IP(rw,sync,no_subtree_check,no_root_squash)"
grep -qxF "$EXPORT" /etc/exports 2>/dev/null || echo "$EXPORT" >> /etc/exports
NFS_UNIT=nfs-server.service; [ "$DISTRO" = debian ] && NFS_UNIT=nfs-kernel-server.service

systemctl daemon-reload
systemctl disable --now "${UNIT%.service}.socket" 2>/dev/null || true
systemctl enable "$UNIT" "$NFS_UNIT"
systemctl restart "$UNIT"; systemctl restart "$NFS_UNIT"
exportfs -ra

echo; echo "== status =="
systemctl --no-pager is-active "$UNIT" "$NFS_UNIT" || true
exportfs -v
ss -ulnp | grep ':69 ' || true

if command -v ufw >/dev/null && ufw status | grep -q active; then
  echo "ufw active: allow $SUBNET to ports 69/udp, 111 and 2049 (tcp+udp)"
fi
echo "Done. TFTP root: $TFTP_DIR   NFS roots: $BASE/{linux/{prebuilt,custom},qnx/{native,hypervisor},xen/{dom0,domu/guest1}}/rootfs"
