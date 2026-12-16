-- Hyprland config (ported from the sway setup). Docs: https://wiki.hypr.land/
local scripts = os.getenv("HOME") .. "/.config/hypr/scripts"
local terminal = "kitty"
local mod = "SUPER"

hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "1" })

hl.env("XCURSOR_SIZE", "24")
hl.env("ELECTRON_OZONE_PLATFORM_HINT", "wayland")
hl.env("XDG_CURRENT_DESKTOP", "Hyprland")

hl.config({
    general = {
        gaps_in = 5,
        gaps_out = 10,
        border_size = 2,
        col = {
            active_border = { colors = { "rgba(7aa2f7ee)", "rgba(bb9af7ee)" }, angle = 45 },
            inactive_border = "rgba(414868aa)",
        },
        layout = "dwindle",
        resize_on_border = true,
    },
    decoration = {
        rounding = 12,
        rounding_power = 3,
        active_opacity = 1.0,
        inactive_opacity = 0.97,
        shadow = { enabled = true, range = 18, render_power = 3, color = 0xaa000000 },
        blur = { enabled = true, size = 6, passes = 2, vibrancy = 0.2, noise = 0.02 },
    },
    animations = { enabled = true },
    dwindle = { preserve_split = true },
    misc = {
        force_default_wallpaper = 0,
        disable_hyprland_logo = true,
        disable_splash_rendering = true,
    },
    input = {
        kb_layout = "us",
        kb_options = "caps:escape",
        repeat_delay = 250,
        repeat_rate = 35,
        follow_mouse = 1,
        touchpad = {
            natural_scroll = true,
            tap_to_click = true,
            disable_while_typing = true,
            middle_button_emulation = true,
            scroll_factor = 0.6,
        },
        sensitivity = 0.3,
    },
    cursor = { inactive_timeout = 5 },
})

hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })

-- Animations, macOS-like: critically damped (no wobble), short ease-out opens, quicker fades on close,
-- gentle slide between workspaces. Speed unit is 100 ms (lower = faster).
hl.curve("mac", { type = "bezier", points = { { 0.25, 0.1 }, { 0.25, 1 } } })        -- ease-out, settles softly
hl.curve("macIn", { type = "bezier", points = { { 0.42, 0 }, { 1, 1 } } })           -- ease-in for exits
hl.curve("glide", { type = "bezier", points = { { 0.32, 0.72 }, { 0, 1 } } })        -- workspace swipe
hl.curve("settle", { type = "spring", mass = 1, stiffness = 320, damping = 34 })     -- damping ~ 2*sqrt(k): no overshoot
hl.animation({ leaf = "global", enabled = true, speed = 4, bezier = "mac" })
hl.animation({ leaf = "windows", enabled = true, speed = 3.5, spring = "settle" })
hl.animation({ leaf = "windowsIn", enabled = true, speed = 3.2, bezier = "mac", style = "popin 92%" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 2, bezier = "macIn", style = "popin 94%" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 3.5, spring = "settle" })
hl.animation({ leaf = "fadeIn", enabled = true, speed = 3, bezier = "mac" })
hl.animation({ leaf = "fadeOut", enabled = true, speed = 2, bezier = "macIn" })
hl.animation({ leaf = "fade", enabled = true, speed = 3, bezier = "mac" })
hl.animation({ leaf = "border", enabled = true, speed = 4, bezier = "mac" })
hl.animation({ leaf = "layers", enabled = true, speed = 3, bezier = "mac" })
hl.animation({ leaf = "layersIn", enabled = true, speed = 3.2, bezier = "mac", style = "fade" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 2, bezier = "macIn", style = "fade" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 4.5, bezier = "glide", style = "slide" })
hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 3.5, bezier = "mac", style = "slidefadevert 15%" })

-- Dock slides up from the bottom edge; menus and notifications fade/pop; blur behind them
hl.layer_rule({ name = "dock-anim", match = { namespace = "nwg-dock" }, animation = "slide bottom", blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ name = "dock-anim-hypr", match = { namespace = "nwg-dock-hyprland" }, animation = "slide bottom", blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ name = "menu-anim", match = { namespace = "launcher" }, animation = "popin 94%", blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ name = "notif-anim", match = { namespace = "swaync-notification-window" }, animation = "slide right", blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ name = "waybar-blur", match = { namespace = "waybar" }, blur = true, ignore_alpha = 0.3 })

-- Keybindings
local function run(cmd) return hl.dsp.exec_cmd(cmd) end
hl.bind(mod .. " + Return", run(terminal))
hl.bind(mod .. " + D", run("fuzzel"))
hl.bind(mod .. " + M", run(scripts .. "/appmenu.py"))
hl.bind(mod .. " + SHIFT + D", run("fuzzel --dmenu < /dev/null"))
hl.bind(mod .. " + Escape", run("swaylock -f"))
hl.bind(mod .. " + SHIFT + Escape", run(os.getenv("HOME") .. "/.config/sway/scripts/powermenu.sh"))
hl.bind(mod .. " + SHIFT + N", run("swaync-client -t -sw"))
hl.bind(mod .. " + C", run("cliphist list | fuzzel --dmenu | cliphist decode | wl-copy"))
hl.bind(mod .. " + O", run("brave"))
hl.bind(mod .. " + period", run("thunar"))
hl.bind(mod .. " + SHIFT + Q", hl.dsp.window.close())
hl.bind(mod .. " + SHIFT + E", run("hyprctl dispatch 'hl.dsp.exit()'"))
hl.bind(mod .. " + F", hl.dsp.window.fullscreen({ mode = "fullscreen" }))
hl.bind(mod .. " + CTRL + Up", hl.dsp.window.fullscreen({ mode = "maximized" })) -- maximize (keeps bar)
hl.bind(mod .. " + SHIFT + space", hl.dsp.window.float({ action = "toggle" }))
hl.bind(mod .. " + N", run(scripts .. "/minimize.sh"))       -- minimize to the "min" special workspace
hl.bind(mod .. " + grave", hl.dsp.workspace.toggle_special("min"))
hl.bind(mod .. " + left", hl.dsp.focus({ direction = "left" }))
hl.bind(mod .. " + right", hl.dsp.focus({ direction = "right" }))
hl.bind(mod .. " + up", hl.dsp.focus({ direction = "up" }))
hl.bind(mod .. " + down", hl.dsp.focus({ direction = "down" }))
hl.bind("ALT + Tab", hl.dsp.window.cycle_next({}))
hl.bind(mod .. " + Tab", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mod .. " + SHIFT + Tab", hl.dsp.focus({ workspace = "e-1" }))
hl.bind(mod .. " + CTRL + right", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mod .. " + CTRL + left", hl.dsp.focus({ workspace = "e-1" }))
for i = 1, 10 do
    local key = i % 10
    hl.bind(mod .. " + " .. key, hl.dsp.focus({ workspace = i }))
    hl.bind(mod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }))
end
hl.bind(mod .. " + mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind(mod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

hl.bind("Print", run('grim -g "$(slurp)" - | swappy -f -'))
hl.bind("SHIFT + Print", run('grim -g "$(slurp)" - | wl-copy'))
hl.bind("CTRL + Print", run("grim ~/Pictures/$(date +%Y%m%d_%H%M%S)_screen.png"))

local lr = { locked = true, repeating = true }
hl.bind("XF86AudioRaiseVolume", run("wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+"), lr)
hl.bind("XF86AudioLowerVolume", run("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"), lr)
hl.bind("XF86AudioMute", run("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"), lr)
hl.bind("XF86AudioMicMute", run("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"), lr)
hl.bind("XF86MonBrightnessUp", run("brightnessctl set 5%+"), lr)
hl.bind("XF86MonBrightnessDown", run("brightnessctl set 5%-"), lr)
hl.bind("XF86AudioPlay", run("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioNext", run("playerctl next"), { locked = true })
hl.bind("XF86AudioPrev", run("playerctl previous"), { locked = true })

-- Window rules: every new window opens as a centred floating overlay
hl.window_rule({
    name = "overlay-all",
    match = { class = ".*" },
    float = true,
    size = { "monitor_w*0.7", "monitor_h*0.75" },
    center = true,
    suppress_event = "maximize",
})

-- Autostart
hl.on("hyprland.start", function()
    hl.exec_cmd("swaybg -i /usr/share/backgrounds/sway/Sway_Wallpaper_Blue_1920x1080.png -m fill")
    hl.exec_cmd("waybar -c " .. os.getenv("HOME") .. "/.config/waybar/hypr-config.jsonc")
    hl.exec_cmd("swaync")
    hl.exec_cmd(scripts .. "/dock.sh")
    hl.exec_cmd("/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1")
    hl.exec_cmd("nm-applet --indicator")
    hl.exec_cmd("blueman-applet")
    hl.exec_cmd("wl-paste --type text --watch cliphist store")
    hl.exec_cmd("wl-paste --type image --watch cliphist store")
    hl.exec_cmd("dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP=Hyprland")
    hl.exec_cmd("swayidle -w timeout 120 'brightnessctl -s set 10%' resume 'brightnessctl -r' timeout 300 'swaylock -f' before-sleep 'swaylock -f'")
end)
