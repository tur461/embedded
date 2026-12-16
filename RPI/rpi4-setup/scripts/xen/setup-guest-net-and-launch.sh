#!/bin/sh
# Runs ON dom0 (the Pi, booted into the xen/dom0 profile), via SSH or console.
# One-time-per-boot setup: enable IP forwarding + proxy ARP on eth0 (so
# routed, not bridged, domU networking works - see below), start Xen's own
# daemons (xenstored/xenconsoled - the xen-utils-4.20 Debian package installs
# systemd units for these, enabled by default; this script only covers the
# sysctl step those units don't do for you), then launch the guest.
#
# NETWORKING: ROUTED (vif-route), NOT BRIDGED.
# A first version of this script created a new xenbr0 bridge, enslaved eth0
# into it, and moved dom0's own IP from eth0 to xenbr0. That crashed dom0
# outright: dom0's own rootfs is itself NFS-root over eth0, and the brief
# connectivity gap while the IP moved was enough to hang the board hard
# enough to trigger a watchdog reboot. NEVER do that again on an NFS-root
# dom0 - don't flush/move eth0's address for any reason while it's mounted.
#
# Routed mode (what this script does instead) never touches eth0's address
# at all: Xen's vif-route hotplug script (referenced via
# vif=['script=vif-route,ip=...'] in the guest's .cfg) gives the new
# per-guest vifX.Y interface dom0's own IP with a /32 mask and turns on
# proxy_arp on that vif. For the other half - answering the LAN's ARP
# requests for the guest's IP on eth0's side - dom0 needs
# net.ipv4.ip_forward=1 and net.ipv4.conf.eth0.proxy_arp=1 set too, which is
# all this script does network-wise; both are additive sysctls, nothing
# about eth0's existing address/link state is ever changed.
#
# Usage (as root on dom0): ./setup-guest-net-and-launch.sh [guest1]
set -e

GUEST=${1:-guest1}
ETH=eth0
GUEST_DIR="/root/xen-guests/$GUEST"

if ! command -v xl >/dev/null 2>&1; then
    echo "xl not found - is xen-utils installed? see docs/09-xen-domu-guest1.md" >&2
    exit 1
fi

echo "Enabling IP forwarding + proxy ARP on $ETH (routed domU networking)..."
sysctl -qw net.ipv4.ip_forward=1
sysctl -qw "net.ipv4.conf.${ETH}.proxy_arp=1"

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
