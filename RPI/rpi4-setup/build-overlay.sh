#!/usr/bin/env bash
# Compile a device-tree overlay (.dts) on this machine and install it into a profile's TFTP tree.
#
#   usage: build-overlay.sh <file.dts> [--enable[=params]] [--apply]
#     --enable          add "dtoverlay=<name>" to the profile's config.txt (if not already there)
#     --enable=a=1,b=2  same, with overlay parameters: dtoverlay=<name>,a=1,b=2
#     --apply           run use-profile.sh so the live TFTP root serves the result (then reboot the Pi)
# The overlay name is the .dts basename without "-overlay" (hello-overlay.dts -> hello.dtbo).
# env: PROFILE (linux/custom)
set -euo pipefail

SRC=${1:?overlay .dts file}; shift || true
PROFILE=${PROFILE:-linux/custom}
HERE=$(dirname "$(readlink -f "$0")")
T=/srv/rpi4/$PROFILE/tftp
ENABLE="" APPLY=0
for a in "$@"; do
  case $a in
    --enable) ENABLE=1 ;;
    --enable=*) ENABLE=${a#--enable=} ;;
    --apply) APPLY=1 ;;
    *) echo "unknown option $a"; exit 1 ;;
  esac
done

NAME=$(basename "$SRC" .dts); NAME=${NAME%-overlay}
OUT=$(mktemp --suffix=.dtbo); trap 'rm -f "$OUT"' EXIT
# -@ keeps symbols so the firmware can resolve phandles; warnings about unit names are usually harmless
dtc -@ -I dts -O dtb -o "$OUT" "$SRC"
sudo install -m644 -o "$(id -un)" -g "$(id -gn)" "$OUT" "$T/overlays/$NAME.dtbo"
echo "installed $T/overlays/$NAME.dtbo"

if [ -n "$ENABLE" ]; then
  LINE="dtoverlay=$NAME"; [ "$ENABLE" != 1 ] && LINE="$LINE,$ENABLE"
  # replace an existing line for this overlay, otherwise append under [all]
  if grep -qE "^dtoverlay=$NAME(,|$)" "$T/config.txt"; then
    sudo sed -i -E "s|^dtoverlay=$NAME(,.*)?$|$LINE|" "$T/config.txt"
  else
    printf '\n[all]\n%s\n' "$LINE" | sudo tee -a "$T/config.txt" >/dev/null
  fi
  echo "config.txt: $LINE"
fi

[ "$APPLY" = 1 ] && sudo "$HERE/use-profile.sh" "$PROFILE"
exit 0
