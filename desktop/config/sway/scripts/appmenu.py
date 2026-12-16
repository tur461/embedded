#!/usr/bin/python3
"""Grouped app menu (fuzzel dmenu): categories -> apps, plus Windows and Power."""
import configparser, glob, json, os, subprocess, sys

GROUPS = [
    ("󰨞  Development", {"Development", "IDE", "TextEditor"}),
    ("󰖟  Internet", {"Network", "WebBrowser", "Email", "InstantMessaging", "FileTransfer"}),
    ("󰎆  Multimedia", {"AudioVideo", "Audio", "Video", "Player"}),
    ("󰋩  Graphics", {"Graphics"}),
    ("󰈙  Office", {"Office"}),
    ("󰆍  Terminals & Utilities", {"Utility", "TerminalEmulator", "Archiving", "FileManager"}),
    ("󰒓  System & Settings", {"System", "Settings", "Monitor", "HardwareSettings"}),
]
OTHER = "󰀻  Other"
WINDOWS = "󱂬  Windows"
POWER = "󰐥  Power"
SETTINGS = "󰒓  Settings (dock, font)"
NEW_WINDOW = [
    ("Terminal", "kitty"),
    ("Browser", "brave --new-window"),
    ("File manager", "thunar"),
    ("Editor", "codium --new-window"),
]


def fuzzel(items, prompt, lines=None):
    cmd = ["fuzzel", "--dmenu", "-p", prompt + " ", "--width", "36", "--lines", str(lines or min(len(items), 14))]
    r = subprocess.run(cmd, input="\n".join(items), capture_output=True, text=True)
    return r.stdout.rstrip("\n") if r.returncode == 0 else None


def sh(cmd):
    subprocess.Popen(cmd, shell=True, start_new_session=True,
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def load_apps():
    dirs = ["/usr/share/applications", "/var/lib/flatpak/exports/share/applications",
            os.path.expanduser("~/.local/share/applications")]
    apps = {}
    for d in dirs:
        for f in glob.glob(d + "/*.desktop"):
            cp = configparser.RawConfigParser(strict=False, interpolation=None)
            try:
                cp.read(f, encoding="utf-8")
                e = cp["Desktop Entry"]
            except Exception:
                continue
            if e.get("Type") != "Application" or e.get("NoDisplay") == "true" or e.get("Hidden") == "true":
                continue
            cats = set(filter(None, e.get("Categories", "").split(";")))
            apps[os.path.basename(f)] = (e.get("Name", f), cats)
    return apps


def categorise(apps):
    out = {g[0]: [] for g in GROUPS}
    out[OTHER] = []
    for fid, (name, cats) in apps.items():
        for label, keys in GROUPS:
            if cats & keys:
                out[label].append((name, fid))
                break
        else:
            out[OTHER].append((name, fid))
    return {k: sorted(v, key=lambda x: x[0].lower()) for k, v in out.items() if v}


def hypr_windows():
    cl = json.loads(subprocess.run(["hyprctl", "clients", "-j"], capture_output=True, text=True).stdout)
    res = []
    for c in cl:
        if c.get("mapped"):
            ws = c["workspace"]["name"]
            ws = "min" if ws.startswith("special") else ws
            res.append((f"[{ws}] {c.get('class', '?')}: {c.get('title', '')[:60]}", c["address"], ws == "min"))
    return res


def focus_hypr(addr, minimized):
    if minimized:
        ws = json.loads(subprocess.run(["hyprctl", "activeworkspace", "-j"], capture_output=True, text=True).stdout)["id"]
        subprocess.run(["hyprctl", "dispatch", f'hl.dsp.window.move({{ workspace = {ws}, window = "address:{addr}" }})'], capture_output=True)
    subprocess.run(["hyprctl", "dispatch", f'hl.dsp.focus({{ window = "address:{addr}" }})'], capture_output=True)


def windows():
    tree = json.loads(subprocess.run(["swaymsg", "-t", "get_tree"], capture_output=True, text=True).stdout)
    res = []

    def walk(n, ws=""):
        if n.get("type") == "workspace":
            ws = n.get("name", "")
        kids = n.get("nodes", []) + n.get("floating_nodes", [])
        if not kids and n.get("type") in ("con", "floating_con") and n.get("pid"):
            app = n.get("app_id") or n.get("window_properties", {}).get("class", "?")
            res.append((f"[{ws}] {app}: {n.get('name', '')[:60]}", n["id"]))
        for k in kids:
            walk(k, ws)

    walk(tree)
    return res


def windows_menu():
    hypr = bool(os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"))
    wins = hypr_windows() if hypr else windows()
    items = ["＋  New window"] + [w[0] for w in wins]
    c = fuzzel(items, "Windows")
    if c is None:
        return
    if c.startswith("＋"):
        c2 = fuzzel([n for n, _ in NEW_WINDOW], "New window")
        for n, cmd in NEW_WINDOW:
            if n == c2:
                sh(cmd)
        return
    for w in wins:
        if w[0] == c:
            if hypr:
                focus_hypr(w[1], w[2])
            else:
                subprocess.run(["swaymsg", f"[con_id={w[1]}] focus"], capture_output=True)


def power_menu():
    sh(os.path.expanduser("~/.config/sway/scripts/powermenu.sh"))


def main():
    cats = categorise(load_apps())
    top = [WINDOWS] + list(cats) + [SETTINGS, POWER]
    while True:
        c = fuzzel(top, "Menu")
        if c is None:
            return
        if c == WINDOWS:
            windows_menu()
            return
        if c == SETTINGS:
            sh(os.path.expanduser("~/.config/sway/scripts/settings.sh"))
            return
        if c == POWER:
            power_menu()
            return
        apps = cats[c]
        a = fuzzel(["‹ Back"] + [n for n, _ in apps], c.split("  ", 1)[1], 14)
        if a is None:
            return
        if a.startswith("‹"):
            continue
        for n, fid in apps:
            if n == a:
                sh(f"gtk-launch {fid}")
                return


if __name__ == "__main__":
    sys.exit(main())
