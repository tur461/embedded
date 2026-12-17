# 22 The laptop desktop (Sway, Hyprland, Waybar, menu, dock)

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


## What/why

Not part of the Pi work, but it was built in the same project and is backed up in `~/works/embedded/desktop/`. Why it's here: this laptop **is** the TFTP/NFS server and the daily driver for every command in this doc set, so its desktop environment (window manager, bar, launcher, dock) matters for how pleasant the whole workflow is — and like everything else in this repo, it's treated as something worth documenting and restoring, not throwaway dotfiles. If you just reimaged this laptop (or are setting up a similar one), `./install.sh` gets you back to the exact configured environment in one command.
Stack: **Sway** (default session) or **Hyprland** (optional), **Waybar** (top bar), **fuzzel** (launcher), **nwg-dock** (auto-hiding dock), kitty, fish.

## 1. Restore / reinstall
```bash
cd ~/works/embedded/desktop
./install.sh                # copies config/ → ~/.config (existing differing files get a .bak-YYYYmmdd backup)
./install.sh --hyprland     # also enables Hyprland on the next tty1 login
swaymsg reload              # apply in a running Sway
```
Packages (Arch): `sway waybar fuzzel nwg-dock-hyprland swaync swaylock grim slurp swappy cliphist wl-clipboard brightnessctl playerctl wireplumber kitty thunar python-gobject`.

## 2. Layout of the backup
| Backup path | Installed to | Purpose |
|---|---|---|
| `config/sway/config` | `~/.config/sway/config` | Sway: bindings, windows open as floating overlays (70 % × 75 %, centred), waybar as bar |
| `config/sway/scripts/appmenu.py` | same | grouped application menu (Apps, Dev, Utils, …, "New window") |
| `config/sway/scripts/dock.sh` | same | supervises the dock (restarts it when Sway reloads) |
| `config/sway/scripts/dock-settings.conf` | same | dock settings (below) |
| `config/sway/scripts/settings.sh` | same | settings menu (dock + menu font) |
| `config/sway/scripts/maximize.sh`, `powermenu.sh` | same | maximise toggle, power menu |
| `config/hypr/hyprland.lua`, `hypr/scripts/minimize.sh` | `~/.config/hypr/` | Hyprland config (Lua format) with macOS-style animations |
| `config/waybar/{config.jsonc,hypr-config.jsonc,style.css}` | `~/.config/waybar/` | Sway / Hyprland bar and style |
| `config/nwg-dock*/style.css`, `nwg-dock-pinned` | `~/.config/nwg-dock*/`, cache | dock style, pinned icons |
| `config/fuzzel/fuzzel.ini` | `~/.config/fuzzel/` | launcher look, **font size** |
| `config/config.fish` | `~/.config/fish/` | autostart of the compositor on tty1 (not overwritten by `install.sh`; merge by hand) |

## 3. Keys (Super = ⌘/Windows key)
| Keys | Action |
|---|---|
| `Super+Return` | terminal (kitty) |
| `Super+d` | launcher (fuzzel) |
| `Super+m` | grouped app menu |
| `Super+Shift+d` | dmenu mode |
| `Super+c` | clipboard history |
| `Super+o` / `Super+.` | browser / file manager |
| `Super+Escape` / `Super+Shift+Escape` | lock / power menu |
| `Super+Shift+n` | notification centre |
| `Super+n` | minimise (to scratchpad) · `Super+\`` show it again |
| `Super+Ctrl+Up` | maximise toggle (keeps the bar) |
| `Super+Tab`, `Super+Shift+Tab`, `Alt+Tab` | next / previous workspace / back-and-forth |
| `Super+Ctrl+←/→` | previous / next workspace |
| `Print`, `Shift+Print`, `Ctrl+Print` | screenshot region → swappy / clipboard / file in `~/Pictures` |
| Fn keys | volume, mic, brightness, media |
| Hyprland extra | `Super+Shift+q` close, `Super+f` fullscreen, `Super+Shift+Space` float toggle, `Super+Shift+e` exit |
Everything else is the stock Sway map (`Super+Shift+c` reload, `Super+Shift+e` exit; see `bindsym` in `~/.config/sway/config`).

## 4. Dock and menu settings
Open the settings menu from the app menu (`Super+m`) or run `~/.config/sway/scripts/settings.sh`. Or edit directly:
```ini
# ~/.config/sway/scripts/dock-settings.conf
ICON_SIZE=40     POSITION=bottom (top|left)     AUTOHIDE=1     MARGIN=8     WORKSPACES=0     LAYER=top
```
```bash
~/.config/sway/scripts/dock.sh &                 # apply (it restarts the dock)
sed -i 's/^\(font=.*size=\)[0-9]*/\110/' ~/.config/fuzzel/fuzzel.ini      # menu font size 10
```
Auto-hide: push the mouse against the screen edge (bottom) and the dock appears; hide delay 500 ms. With auto-hide the margin is forced to 0 so the hot-zone touches the edge.
Pinned apps: `~/.cache/nwg-dock-pinned` (backed up as `config/nwg-dock-pinned`), one desktop-file id per line, or right-click an icon in the dock.

## 5. Hyprland
`./install.sh --hyprland` creates `~/.config/fish/use-hyprland`; the fish autostart starts Hyprland instead of Sway when you log in on tty1.
**Log out and in on tty1 to try it** (it was configured but I could not open it from inside your running Sway session). Revert: `rm ~/.config/fish/use-hyprland`, log in again.
Animations (`hyprland.lua`): `hl.animation({...})` lines with a custom bezier `mac` and a spring `settle` for windows; tune `speed` (lower = faster) and `style = "popin 92%"`.
Check config errors: `hyprctl configerrors`. The config uses the new **Lua** syntax of recent Hyprland; older versions need `hyprland.conf`.

## 6. Problems
| Symptom | Fix |
|---|---|
| Red bar "errors in your config" | `sway -C` (validate) and `swaymsg reload`; `config.bak` is a previous good copy |
| Dock does not appear on mouse-down | Auto-hide needs the pointer at the very edge; margin must be 0 ✅ handled in `dock.sh`; restart with `dock.sh` |
| Dock gone after reload | Sway kills it; `dock.sh` supervises it and relaunches; check `pgrep -a dock.sh` |
| Menu font too large | `font=…size=` in `fuzzel.ini` or the settings menu |
| Windows tile instead of floating | `for_window` rules in the sway config (lines "New windows open as centred floating overlays") |
| No notifications / bar missing | `pgrep -a 'swaync|waybar'`, start from the config's `exec` lines |
| `install.sh` replaced a file | Look for `<file>.bak-YYYYmmdd` next to it |
