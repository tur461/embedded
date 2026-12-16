#!/bin/sh
# NOTE: this runs on the minimal QNX Hypervisor HOST IFS, which has no
# /bin/bash - keep this script strict POSIX sh (no 'set -o pipefail', no
# bash arrays/[[ ]], etc).
#
# Enables guest-to-host networking for the QNX Hypervisor "qnx-guest-1" VM (the
# vtnet-mmio device added to rootfs/qnx800-guest-1.qvmconf as vdev virtio-net,
# name "p2p", peer /dev/vdevpeers/vp0). Run this ON THE RPI4 HOST (as root), on the
# QNX hypervisor-host shell, AFTER qvm has been started with that qvmconf (qvm
# creates /dev/qvm/qnx-guest-1/p2p only once the guest VM process is running).
#
# See docs/06-qnx-hypervisor.md "Guest-to-host networking" and the upstream QNX
# docs: https://www.qnx.com/developers/docs/8.0/com.qnx.doc.hypervisor.user/topic/network/guest2host.html
#
# Usage (defaults shown):
#   scripts/qnx/hypervisor-enable-guest-net.sh [host-ip] [guest-system-name] [vdev-name]
#   scripts/qnx/hypervisor-enable-guest-net.sh 10.77.0.1 qnx-guest-1 p2p
#
# After this script, inside the guest (over its virtio-console login), bring up
# the other end of the link:
#   ifconfig vtnet1 10.77.0.2 netmask 255.255.255.0
#   ping 10.77.0.1
#
# IMPORTANT: this previously hung the board solid as soon as "ifconfig
# <vtnet-if> <addr>" ran on the GUEST side, with both "peerfeats checksum"
# (word) and "peerfeats 0x0003" (numeric) in the guest's qvmconf. Root
# cause understood now: a peer link to a QNX io-sock/io-pkt-style bridge
# (which is what this host side is) MUST use "peerfeats 0x0" on both
# sides per QNX's own vdev virtio-net docs - 0x0003 enables feature bits
# the bridge doesn't support, causing the "unsupported features (27,
# expecting 21)" message and the hang. The guest's qvmconf now uses
# peerfeats 0x0, and this script disables host-side checksum offload
# below (also required by the same docs when the host is one of the
# peers). See docs/06-qnx-hypervisor.md "Guest-to-host networking" for
# the full history.
set -eu

HOST_IP=${1:-10.77.0.1}
GUEST_SYSTEM=${2:-qnx-guest-1}
VDEV_NAME=${3:-p2p}

PEER_PATH="/dev/qvm/${GUEST_SYSTEM}/${VDEV_NAME}"
BIND_PATH="/dev/vdevpeers/vp0"

if [ ! -e "$PEER_PATH" ]; then
    echo "error: $PEER_PATH does not exist yet." >&2
    echo "Start qvm with the matching qvmconf first (qvm @qnx800-guest-1.qvmconf &)," >&2
    echo "then re-run this script once the guest VM process is up." >&2
    exit 1
fi

# Load the vdevpeer-net module into the already-running host io-sock instance.
# `io-sock -m ...` re-execs a fresh io-sock and fails ("/dev/socket" already
# exists) because io-sock is already running from the host's boot script;
# the correct way to add a driver/module to an ALREADY-RUNNING io-sock is
# `mount -T io-sock <driver>` (see QNX io-sock User's Guide, "Driver
# Management"). Safe to re-run if the module is already mounted.
mount -T io-sock vdevpeer-net 2>/dev/null || true

# Create the host-side peer network interface (vp0) if it doesn't already exist.
if ! ifconfig vp0 >/dev/null 2>&1; then
    ifconfig vp0 create
fi

# Bind the host's vp0 node to the guest's virtio-net vdev node.
vpctl vp0 peer="$PEER_PATH" bind="$BIND_PATH"

# Assign the host side of the link an address.
ifconfig vp0 "$HOST_IP" netmask 255.255.255.0

# Disable checksum offload on the host side - required by QNX's vdev
# virtio-net docs whenever the hypervisor host itself is one of the two
# peers, so the bridge doesn't incorrectly discard/delay packets due to
# a checksum-offload mismatch with the guest.
ifconfig vp0 -rxcsum -txcsum

echo "host vp0 is up at $HOST_IP, bound to $PEER_PATH"
ifconfig vp0
echo
echo "Now, inside the guest console, bring up the matching interface, e.g.:"
echo "  ifconfig vtnet1 10.77.0.2 netmask 255.255.255.0"
echo "  ping $HOST_IP"
