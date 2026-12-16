#!/usr/bin/env bash
# Minimize the active window to the hidden "min" special workspace (restore from the dock/menu or Super+`)
hyprctl dispatch 'hl.dsp.window.move({ workspace = "special:min", follow = false })'
