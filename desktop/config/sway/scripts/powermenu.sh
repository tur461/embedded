#!/usr/bin/env bash
choice=$(printf 'Lock\nSuspend\nLogout\nReboot\nShutdown' | fuzzel --dmenu -p 'Power ' --lines 5 --width 20)
case "$choice" in
    Lock) swaylock -f ;;
    Suspend) systemctl suspend ;;
    Logout) swaymsg exit ;;
    Reboot) systemctl reboot ;;
    Shutdown) systemctl poweroff ;;
esac
