#!/bin/sh
# Runs ON dom0 (the Pi, booted into the xen/dom0 profile), via SSH or console.
# One-time-per-boot setup: bring up the xenbr0 bridge (eth0 + each guest's
# virtual NIC), start Xen's own daemons (xenstored/xenconsoled - the
# xen-utils-4.20 Debian package installs systemd units for these, enabled by
# default; this script only covers the manual bridge step those units don't
# do for you), then launch guest1.
#
# Unlike the QNX Hypervisor guest/vdev hangs (docs/06-qnx-hypervisor.md),
# dom0 is a normal, SSH-reachable Linux box - if something goes wrong here
# it is recoverable from the console/SSH without a physical power cycle,
# *except* for the brief window where eth0 is reassigned to the bridge
# (its own IP address moves from eth0 to xenbr0) - an SSH session active
# during that exact moment may drop and need reconnecting once xenbr0 is up.
#
# Usage (as root on dom0): ./setup-guest-net-and-launch.sh [guest1]
set -e

GUEST=${1:-guest1}
BR=xenbr0
ETH=eth0
GUEST_DIR="/root/xen-guests/$GUEST"

if ! command -v xl >/dev/null 2>&1; then
    echo "xl not found - is xen-utils installed? see docs/09-xen-domu-guest1.md" >&2
    exit 1
fi

if ! ip link show "$BR" >/dev/null 2>&1; then
    echo "Creating bridge $BR and enslaving $ETH..."
    ETH_IP=$(ip -4 -o addr show "$ETH" | awk '{print $4}')
    ETH_GW=$(ip route show default | awk '/default/ {print $3; exit}')
    brctl addbr "$BR"
    brctl addif "$BR" "$ETH"
    ip link set "$ETH" up
    ip link set "$BR" up
    if [ -n "$ETH_IP" ]; then
        ip addr flush dev "$ETH"
        ip addr add "$ETH_IP" dev "$BR"
        [ -n "$ETH_GW" ] && ip route add default via "$ETH_GW" dev "$BR" 2>/dev/null || true
        echo "Moved $ETH_IP from $ETH to $BR (default route via $ETH_GW)"
    fi
else
    echo "$BR already exists, skipping bridge setup"
fi

mkdir -p "$GUEST_DIR"
if [ ! -f "$GUEST_DIR/Image" ]; then
    echo "Missing $GUEST_DIR/Image - copy the guest kernel there first" \
         "(see docs/09-xen-domu-guest1.md 'Deploying to dom0')" >&2
    exit 1
fi
if [ ! -f "$GUEST_DIR/$GUEST.cfg" ]; then
    echo "Missing $GUEST_DIR/$GUEST.cfg - copy scripts/xen/guest1.cfg there first" >&2
    exit 1
fi

echo "Starting guest '$GUEST'..."
xl create "$GUEST_DIR/$GUEST.cfg"
xl list
echo "Attach console with: xl console $GUEST   (Ctrl-] to detach)"
