#!/usr/bin/env bash
# Settings menu: dock + menu font
conf=~/.config/sway/scripts/dock-settings.conf
fz=~/.config/fuzzel/fuzzel.ini
. "$conf"
ask() { printf '%s\n' "${@:2}" | fuzzel --dmenu -p "$1 " --width 30 --lines $(($#-1)); }
set_kv() { sed -i "s/^$1=.*/$1=$2/" "$conf"; }
fsz=$(sed -n 's/^font=.*size=\([0-9]*\).*/\1/p' "$fz")
c=$(ask Settings "Dock icon size ($ICON_SIZE)" "Dock position ($POSITION)" "Dock auto-hide ($AUTOHIDE)" "Menu font size ($fsz)" "Restart dock")
case "$c" in
  Dock\ icon*) v=$(ask "Icon size" 28 32 36 40 44 48 56 64) && set_kv ICON_SIZE "$v" ;;
  Dock\ pos*) v=$(ask Position bottom top left) && set_kv POSITION "$v" ;;
  Dock\ auto*) v=$(ask "Auto-hide" 0 1) && set_kv AUTOHIDE "$v" ;;
  Menu\ font*) v=$(ask "Font size" 8 9 10 11 12 13 14) && sed -i "s/^\(font=.*size=\)[0-9]*/\1$v/" "$fz" ;;
esac
[ -n "$c" ] && ~/.config/sway/scripts/dock.sh >/dev/null 2>&1 &
