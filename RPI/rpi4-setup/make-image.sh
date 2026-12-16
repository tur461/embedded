#!/usr/bin/env bash
# Build a standalone, bootable image (FAT boot + ext4 root) from a profile, as a file or straight onto
# a device (SD card, USB SSD, NVMe-in-USB-enclosure). The image boots WITHOUT network: no U-Boot netboot,
# no NFS root; it carries your kernel, DTBs, overlays, modules and everything you put in the rootfs.
#
#   usage: sudo make-image.sh [-p profile] [-s extra_MiB] [-z] [-y] <out.img | /dev/sdX>
#     -p profile   source profile under /srv/rpi4 (default: linux/custom)
#     -s MiB       free space to leave in the root partition (default 1024)
#     -z           also compress a file image with xz (keeps the .img unless it is huge)
#     -y           do not ask for confirmation before writing to a device
#
# What it changes versus the netboot profile (on the copy only, the profile is untouched):
#   * cmdline.txt -> root=PARTUUID=<id>-02 rootfstype=ext4 rootwait (no nfsroot/ip=)
#   * config.txt  -> removes "kernel=u-boot.bin" and the "initramfs kernel8.img ..." line
#   * kernel8.img -> gunzipped if it is an Image.gz (plain Image boots everywhere)
#   * fstab       -> /boot/firmware (vfat) and / (ext4) entries by PARTUUID
#   * removes the NetworkManager "eth0 unmanaged" drop-in that netboot needs
# The Pi must have an EEPROM BOOT_ORDER that includes the medium (SD=1, USB=4): see rpi_docs/14.
set -euo pipefail

PROFILE=linux/custom EXTRA=1024 COMPRESS=0 YES=0
while getopts "p:s:zy" o; do
  case $o in p) PROFILE=$OPTARG ;; s) EXTRA=$OPTARG ;; z) COMPRESS=1 ;; y) YES=1 ;; *) exit 1 ;; esac
done
shift $((OPTIND-1))
OUT=${1:?output image file or block device}
[ "$EUID" -eq 0 ] || { echo "run with sudo"; exit 1; }

SRC=/srv/rpi4/$PROFILE
[ -d "$SRC/tftp" ] && [ -d "$SRC/rootfs/etc" ] || { echo "profile $PROFILE not found in /srv/rpi4"; exit 1; }
BOOT_MIB=256

LOOP="" MB="" MR=""
cleanup() {
  set +e
  mountpoint -q "$MB" 2>/dev/null && umount "$MB"
  mountpoint -q "$MR" 2>/dev/null && umount "$MR"
  [ -n "$MB" ] && rmdir "$MB" 2>/dev/null
  [ -n "$MR" ] && rmdir "$MR" 2>/dev/null
  [ -n "$LOOP" ] && losetup -d "$LOOP"
}
trap cleanup EXIT

part() {  # partition node name for device $1, number $2
  case $1 in *[0-9]) echo "${1}p$2" ;; *) echo "${1}$2" ;; esac
}

if [ -b "$OUT" ]; then
  DEV=$OUT
  lsblk -o NAME,SIZE,MODEL,TRAN,MOUNTPOINTS "$DEV"
  if lsblk -no MOUNTPOINTS "$DEV" | grep -q .; then echo "$DEV has mounted partitions; unmount them first"; exit 1; fi
  ROOTDEV=$(findmnt -no SOURCE / | sed 's/p\?[0-9]*$//')
  case $ROOTDEV in *"$(basename "$DEV")"*) echo "refusing: $DEV looks like the system disk"; exit 1 ;; esac
  if [ "$YES" != 1 ]; then
    read -r -p "ALL DATA on $DEV will be destroyed. Type YES to continue: " a
    [ "$a" = YES ] || exit 1
  fi
  wipefs -a "$DEV" >/dev/null
else
  USED=$(du -sm "$SRC/rootfs" | cut -f1)
  ROOT_MIB=$(( USED + USED / 8 + EXTRA ))
  truncate -s "$(( BOOT_MIB + ROOT_MIB + 8 ))M" "$OUT"
  LOOP=$(losetup --find --show -P "$OUT")
  DEV=$LOOP
fi

ID=$(printf '%08x' $(( (RANDOM << 16 | RANDOM) & 0xffffffff )))
sfdisk -q "$DEV" <<EOF
label: dos
label-id: 0x$ID
start=4MiB, size=${BOOT_MIB}MiB, type=c
start=$(( (4 + BOOT_MIB) * 2048 )), type=83
EOF
partprobe "$DEV" 2>/dev/null || true; udevadm settle
P1=$(part "$DEV" 1); P2=$(part "$DEV" 2)

mkfs.vfat -F32 -n bootfs "$P1" >/dev/null
mkfs.ext4 -q -F -L rootfs "$P2"
MB=$(mktemp -d); MR=$(mktemp -d)
mount "$P1" "$MB"; mount "$P2" "$MR"

echo "copying rootfs ($(du -sh "$SRC/rootfs" | cut -f1)) ..."
rsync -aAXH --numeric-ids "$SRC/rootfs/" "$MR/"
echo "copying boot files ..."
rsync -rt --no-perms --no-owner --no-group --exclude='.profile' "$SRC/tftp/" "$MB/"

# --- adapt to local boot ---
echo "console=serial0,115200 console=tty1 root=PARTUUID=$ID-02 rootfstype=ext4 fsck.repair=yes rootwait" > "$MB/cmdline.txt"
sed -i -E '/^kernel=u-boot\.bin/d; /^initramfs +kernel8\.img/d' "$MB/config.txt"
if [ -f "$MB/kernel8.img" ] && gzip -t "$MB/kernel8.img" 2>/dev/null; then
  gunzip -c "$MB/kernel8.img" > "$MB/kernel8.tmp" && mv "$MB/kernel8.tmp" "$MB/kernel8.img"
fi
rm -f "$MB/u-boot.bin"
sed -i -E '\#^PARTUUID=#d; \#[[:space:]]/(boot/firmware)?[[:space:]]+(vfat|ext4)#d' "$MR/etc/fstab"
printf 'PARTUUID=%s-01  /boot/firmware  vfat  defaults  0  2\nPARTUUID=%s-02  /  ext4  defaults,noatime  0  1\n' "$ID" "$ID" >> "$MR/etc/fstab"
mkdir -p "$MR/boot/firmware"
rm -f "$MR/etc/NetworkManager/conf.d/99-nfsroot.conf"

sync
umount "$MB" "$MR"
cleanup; trap - EXIT; LOOP=""
echo "done: $OUT  (PTUUID $ID, kernel $(cat "$SRC/.last-build" 2>/dev/null || echo '?'))"
if [ ! -b "$OUT" ] && [ "$COMPRESS" = 1 ]; then xz -T0 -k "$OUT" && ls -lh "$OUT.xz"; fi
exit 0
