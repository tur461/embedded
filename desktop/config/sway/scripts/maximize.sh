#!/usr/bin/env bash
# Toggle maximize for the focused window (floating: fill the work area, tiled: fullscreen-less no-op)
st=/tmp/maximize-$(id -u)
node=$(swaymsg -t get_tree | jq -c '.. | select(.focused? == true)')
id=$(jq -r .id <<<"$node")
if [ "$(jq -r .type <<<"$node")" != floating_con ]; then swaymsg floating enable >/dev/null; fi
if grep -q "^$id " "$st" 2>/dev/null; then
    read -r _ x y w h < <(grep "^$id " "$st")
    swaymsg "resize set $w $h, move position $x $y" >/dev/null
    sed -i "/^$id /d" "$st"
else
    out=$(swaymsg -t get_outputs | jq -c '.[] | select(.focused)')
    ox=$(jq .rect.x <<<"$out"); oy=$(jq .rect.y <<<"$out"); ow=$(jq .rect.width <<<"$out"); oh=$(jq .rect.height <<<"$out")
    read -r x y w h < <(jq -r '.rect | "\(.x) \(.y) \(.width) \(.height)"' <<<"$node")
    echo "$id $((x-ox)) $((y-oy)) $w $h" >> "$st"
    top=34; bot=64
    swaymsg "resize set $((ow-8)) $((oh-top-bot)), move position 4 $top" >/dev/null
fi
