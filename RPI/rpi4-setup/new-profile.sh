#!/usr/bin/env bash
# Create a new profile for another Raspberry Pi (or a variant for experiments) by cloning an existing one,
# giving it its own IP/hostname, NFS root and NFS export.
#
#   usage: sudo PI_USER=tur461 PI_PASS=... [PI_PUBKEY=~/.ssh/id_ed25519.pub] \
#          ./new-profile.sh <new-name> <pi-ip> [--from linux/custom] [--host rpi2]
# Afterwards: sudo ./use-profile.sh <new-name> [<8-hex-serial>]   (see use-profile.sh for multi-Pi TFTP)
# The clone is a full copy of the rootfs (several GB); use rsync --link-dest by hand if you need to save space.
set -euo pipefail

NAME=${1:?new profile name}; IP=${2:?pi ip address}; shift 2
FROM=linux/custom HOSTNAME_NEW=""
while [ $# -gt 0 ]; do
  case $1 in
    --from) FROM=$2; shift 2 ;;
    --host) HOSTNAME_NEW=$2; shift 2 ;;
    *) echo "unknown option $1"; exit 1 ;;
  esac
done
HERE=$(dirname "$(readlink -f "$0")")
[ "$EUID" -eq 0 ] || { echo "run with sudo"; exit 1; }
[ -d "/srv/rpi4/$FROM/rootfs/etc" ] || { echo "no such source profile: $FROM"; exit 1; }
[ ! -e "/srv/rpi4/$NAME" ] || { echo "/srv/rpi4/$NAME already exists"; exit 1; }
: "${PI_USER:?}" "${PI_PASS:?}"

mkdir -p "/srv/rpi4/$NAME"
rsync -aAXH --numeric-ids "/srv/rpi4/$FROM/" "/srv/rpi4/$NAME/"
chown -R "${SUDO_USER:-root}": "/srv/rpi4/$NAME/tftp"

PI_IP=$IP PI_HOST=${HOSTNAME_NEW:-rpi-$NAME} "$HERE/finalize-profile.sh" "$NAME"

EXPORT="/srv/rpi4/$NAME/rootfs $IP(rw,sync,no_subtree_check,no_root_squash)"
grep -qxF "$EXPORT" /etc/exports || echo "$EXPORT" >> /etc/exports
exportfs -ra
echo "profile $NAME ready for $IP. Activate with: sudo $HERE/use-profile.sh $NAME"
