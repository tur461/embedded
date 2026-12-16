#!/usr/bin/env bash
# Install (or restore) the desktop configuration from ./config into ~/.config.
#   usage: ./install.sh [--hyprland]     (--hyprland also enables Hyprland autostart on tty1 login)
# Existing files are backed up to <file>.bak-YYYYmmdd before being overwritten.
set -euo pipefail
HERE=$(dirname "$(readlink -f "$0")")
C=$HERE/config
ts=$(date +%Y%m%d)

put() {  # put <src-relative-to-config> <dest>
  mkdir -p "$(dirname "$2")"
  if [ -e "$2" ] && ! cmp -s "$C/$1" "$2"; then cp -a "$2" "$2.bak-$ts"; fi
  cp -P "$C/$1" "$2"
}

for f in sway/config sway/scripts/{appmenu.py,dock.sh,dock-settings.conf,settings.sh,maximize.sh,powermenu.sh} \
         hypr/hyprland.lua hypr/scripts/minimize.sh \
         waybar/{config.jsonc,hypr-config.jsonc,style.css} \
         nwg-dock/style.css nwg-dock-hyprland/style.css fuzzel/fuzzel.ini; do
  put "$f" "$HOME/.config/$f"
done
chmod +x ~/.config/sway/scripts/*.sh ~/.config/sway/scripts/*.py ~/.config/hypr/scripts/minimize.sh
# Hyprland reuses the sway scripts through symlinks
ln -sf ~/.config/sway/scripts/appmenu.py ~/.config/hypr/scripts/appmenu.py
ln -sf ~/.config/sway/scripts/dock.sh    ~/.config/hypr/scripts/dock.sh
mkdir -p ~/.cache
[ -f ~/.cache/nwg-dock-pinned ] || cp "$C/nwg-dock-pinned" ~/.cache/nwg-dock-pinned
echo "fish autostart (sway/Hyprland on tty1) is NOT overwritten; see $C/config.fish and merge the block by hand."
if [ "${1:-}" = --hyprland ]; then
  mkdir -p ~/.config/fish; touch ~/.config/fish/use-hyprland
  echo "Hyprland autostart enabled (rm ~/.config/fish/use-hyprland to undo)"
fi
echo "installed. Reload sway with Super+Shift+c. Packages: sway waybar fuzzel nwg-dock kitty (+ hyprland nwg-dock-hyprland)."
