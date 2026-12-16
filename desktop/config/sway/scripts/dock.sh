#!/usr/bin/env bash
# Supervise nwg-dock (it exits when sway reloads); settings from dock-settings.conf
for p in $(pgrep -f 'scripts/dock\.sh'); do [ "$p" != "$$" ] && kill "$p" 2>/dev/null; done
pkill -x nwg-dock 2>/dev/null; pkill -x nwg-dock-hyprland 2>/dev/null
BIN=nwg-dock; [ -n "$HYPRLAND_INSTANCE_SIGNATURE" ] && BIN=nwg-dock-hyprland; sleep 0.3
while true; do
    . ~/.config/sway/scripts/dock-settings.conf
    M=$MARGIN; [ "$AUTOHIDE" = 1 ] && M=0  # a margin would offset the hotspot from the screen edge
    args=(-p "$POSITION" -i "$ICON_SIZE" -l "$LAYER" -mb "$M" -ml "$M" -mr "$M" -mt "$M"
          -c "$HOME/.config/sway/scripts/appmenu.py" -lp start -s style.css)
    if [ "$AUTOHIDE" = 1 ]; then args+=(-d -hd 500); else args+=(-r); fi
    if [ "$WORKSPACES" = 0 ]; then args+=(-nows); else args+=(-w "$WORKSPACES"); fi
    "$BIN" "${args[@]}" >/dev/null 2>&1
    sleep 1
done
