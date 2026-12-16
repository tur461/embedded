#!/usr/bin/env bash
# Choose which profile the Pi boots: copies /srv/rpi4/<profile>/tftp into the live TFTP root.
# Usage: ./use-profile.sh linux/prebuilt|linux/custom|qnx/native|qnx/hypervisor|xen/dom0|<any profile> [<8-hex-serial>]
#   no serial : single-Pi layout, files go to /srv/rpi4/tftp/   (EEPROM TFTP_PREFIX=0)
#   serial    : multi-Pi layout, files go to /srv/rpi4/tftp/<serial>/  (EEPROM TFTP_PREFIX=1);
#               the serial is the last 8 hex digits of the Pi's serial (`grep Serial /proc/cpuinfo`)
set -euo pipefail
P=${1:?profile name (linux/prebuilt|linux/custom|qnx/native|qnx/hypervisor|xen/dom0|...)}
SER=${2:-}
SRC=/srv/rpi4/$P/tftp/
DST=/srv/rpi4/tftp${SER:+/$SER}
[ -d "$SRC" ] || { echo "no such profile: $P"; exit 1; }
mkdir -p "$DST"
rsync -a --delete "$SRC" "$DST/"
echo "$P" > "$DST/.profile"
echo "TFTP root ${SER:+($SER) }now serves profile: $P"
