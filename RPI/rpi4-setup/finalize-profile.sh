#!/usr/bin/env bash
# Prepare /srv/rpi4/<profile> (tftp + rootfs) for NFS-root network boot.
# Usage: sudo PI_USER=tur461 PI_PASS=... PI_PUBKEY=~/.ssh/id_ed25519.pub ./finalize-profile.sh linux/prebuilt|linux/custom
set -euo pipefail

PROFILE=${1:?profile name (linux/prebuilt|linux/custom)}
BASE=/srv/rpi4/$PROFILE
BOOT=$BASE/tftp
ROOT=$BASE/rootfs
SERVER_IP=${SERVER_IP:-192.168.0.5}
PI_IP=${PI_IP:-192.168.0.10}
GW=${GW:-192.168.0.1}
PI_HOST=${PI_HOST:-rpi}
PI_USER=${PI_USER:?}
PI_PASS=${PI_PASS:?}
PI_PUBKEY=${PI_PUBKEY:-}

[ "$EUID" -eq 0 ] || { echo "run with sudo"; exit 1; }
[ -d "$BOOT" ] && [ -d "$ROOT/etc" ] || { echo "missing $BOOT or $ROOT"; exit 1; }

# --- boot partition ---
echo "console=serial0,115200 console=tty1 root=/dev/nfs nfsroot=$SERVER_IP:$ROOT,vers=3,tcp,rsize=65536,wsize=65536 rw ip=$PI_IP::$GW:255.255.255.0:$PI_HOST:eth0:off rootwait" > "$BOOT/cmdline.txt"
# NFS root and IP config are built into the kernel; the initramfs is not needed
sed -i 's/^auto_initramfs=.*/#&/' "$BOOT/config.txt"
# serial console on GPIO14/15 (mini UART) needs the UART enabled explicitly
grep -q '^enable_uart=1' "$BOOT/config.txt" || printf '\n[all]\nenable_uart=1\n' >> "$BOOT/config.txt"
# boot through U-Boot (build-uboot.sh installs u-boot.bin); remove this line to boot the kernel directly
if [ -f "$BOOT/u-boot.bin" ] && ! grep -q '^kernel=u-boot.bin' "$BOOT/config.txt"; then
  # U-Boot's own TFTP is lossy on the Pi 4, so the firmware loads the kernel into RAM for it
  printf 'kernel=u-boot.bin\ninitramfs kernel8.img 0x2000000\n' >> "$BOOT/config.txt"
fi
touch "$BOOT/ssh"

# --- rootfs ---
sed -i -E '\#^PARTUUID=.*[[:space:]]+/(boot/firmware)?[[:space:]]#d' "$ROOT/etc/fstab"
echo "$PI_HOST" > "$ROOT/etc/hostname"
sed -i "s/^127.0.1.1.*/127.0.1.1\t$PI_HOST/" "$ROOT/etc/hosts"

# NetworkManager must not touch eth0 or it drops the NFS root
mkdir -p "$ROOT/etc/NetworkManager/conf.d"
printf '[keyfile]\nunmanaged-devices=interface-name:eth0\n' > "$ROOT/etc/NetworkManager/conf.d/99-nfsroot.conf"

# cloud-init expects the SD boot partition; skip it and provision directly
mkdir -p "$ROOT/etc/cloud" && touch "$ROOT/etc/cloud/cloud-init.disabled"

if ! grep -q "^$PI_USER:" "$ROOT/etc/passwd"; then
  useradd --root "$ROOT" -m -s /bin/bash "$PI_USER"
fi
GROUPS_OK=$(for g in sudo adm dialout cdrom audio video plugdev users input gpio i2c spi netdev render; do
  grep -q "^$g:" "$ROOT/etc/group" && echo "$g"; done | paste -sd,)
usermod --root "$ROOT" -aG "$GROUPS_OK" "$PI_USER"
# usermod does not use PAM from the (arm64) rootfs, unlike chpasswd
usermod --root "$ROOT" -p "$(openssl passwd -6 "$PI_PASS")" "$PI_USER"
if [ -n "$PI_PUBKEY" ] && [ -f "$PI_PUBKEY" ]; then
  H="$ROOT/home/$PI_USER"
  mkdir -p "$H/.ssh"
  install -m 600 "$PI_PUBKEY" "$H/.ssh/authorized_keys"
  chown -R --reference="$H" "$H/.ssh"
  chmod 700 "$H/.ssh"
fi

# the first-boot "create a user" wizard would otherwise wait on the console forever and keep boot "unfinished"
systemctl --root="$ROOT" mask userconfig.service >/dev/null 2>&1 || true

ssh-keygen -A -f "$ROOT" >/dev/null
systemctl --root="$ROOT" enable ssh >/dev/null 2>&1 || true
chmod -R a+rX "$BOOT"; chown -R "${SUDO_USER:-root}": "$BOOT"
echo "profile $PROFILE ready: nfsroot=$SERVER_IP:$ROOT"
