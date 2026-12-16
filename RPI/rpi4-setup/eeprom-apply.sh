#!/usr/bin/env bash
# Apply an EEPROM bootloader config (bootconf.txt) to the Pi over SSH.
# The new config is written to the SPI EEPROM and takes effect at the next reboot.
#
#   usage: eeprom-apply.sh [bootconf.txt] [--no-reboot]
#   env:   PI_HOST (rpi4)
# Read the current config:  ssh -t rpi4 'sudo rpi-eeprom-config'
# Update the bootloader:    ssh -t rpi4 'sudo rpi-eeprom-update -a && sudo reboot'
# SAFETY: keep SD (1) in BOOT_ORDER while experimenting so you can always recover from a card.
set -euo pipefail
HERE=$(dirname "$(readlink -f "$0")")
CONF=${1:-$HERE/bootconf.txt}; [ "${CONF#--}" != "$CONF" ] && CONF=$HERE/bootconf.txt
PI_HOST=${PI_HOST:-rpi4}
REBOOT=1; for a in "$@"; do [ "$a" = --no-reboot ] && REBOOT=0; done

[ -f "$CONF" ] || { echo "no such file: $CONF"; exit 1; }
scp -q "$CONF" "$PI_HOST:/tmp/bootconf.txt"
ssh -t "$PI_HOST" "sudo rpi-eeprom-config --apply /tmp/bootconf.txt && echo 'EEPROM config staged'"
if [ "$REBOOT" = 1 ]; then
  ssh -t "$PI_HOST" 'sudo reboot' || true
  echo "rebooting; check afterwards: ssh -t $PI_HOST 'sudo rpi-eeprom-config; vcgencmd bootloader_version'"
else
  echo "staged; reboot the Pi to apply"
fi
