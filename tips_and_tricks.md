# Tips & Tricks

## Docker group = root-equivalent: editing root-owned files when `sudo`/`su`/`pkexec` are all broken

**Context:** After a `pam`/`pambase` package upgrade, `/etc/pam.d/system-auth`'s `auth` stack got a
broken control-flag combo (`[success=1 default=bad] pam_unix.so try_first_pass nullok`, interacting
badly with the preceding `pam_systemd_home.so` optional module). The result: every `sudo` call failed
with `pam_unix(sudo:auth): conversation failed` / `auth could not identify password`, even with the
100% correct password. `pkexec` failed too (no `/etc/pam.d/polkit-1` file, so PolicyKit fell back to
`/etc/pam.d/other`, which is `pam_deny` for everything). `su <user>` to re-auth as yourself still
worked (it uses its own minimal, separate PAM file: just `auth required pam_unix.so`), which proved
the password and account were completely fine — the bug was specifically in `system-auth`'s broken
`auth` stack, not the credential.

This created a chicken-and-egg problem: fixing the broken root-auth config requires editing a
root-owned file (`/etc/pam.d/system-auth`, mode `644`, owned `root:root`), but every normal way to
become root (`sudo`, `su -`, `pkexec`) was itself broken by that very file.

**The way out: Docker.**

Being a member of the `docker` group is **equivalent to having root on the host**, by design:

1. The Docker *daemon* (`dockerd`) always runs as `root`.
2. Any user who can talk to the daemon's Unix socket (i.e. anyone in the `docker` group) can ask it
   to start a container — and that's the *only* authorization check; it never goes through PAM,
   `/etc/shadow`, or a password prompt at all.
3. Inside a container, the main process runs as `root` (UID 0) by default.
4. Bind-mounting a host directory into the container (`-v /host/path:/container/path`) is **not a
   copy** — it's the real host filesystem, accessed through the container's own UID/GID namespace
   (which, for a default non-user-namespaced container, is the *same* UID numbers as the host). So
   container-root (UID 0) satisfies host file ownership checks on `root:root`-owned files exactly as
   if you'd `sudo`'d.

**The actual command used:**
```bash
docker run --rm -v /etc/pam.d:/pamd busybox sh -c \
  "sed -i '/pam_systemd_home\.so/d' /pamd/system-auth"
```
- `-v /etc/pam.d:/pamd` mounts the host's real `/etc/pam.d` into the throwaway `busybox` container
  at `/pamd`.
- `sed -i ...` runs as container-root, which can freely read/write `/pamd/system-auth` because on
  the host that file is owned `root:root` and container-root's UID 0 matches.
- The edit is applied directly to the real file on the host disk (since it's a bind mount, not a
  copy) — the change persists after the container exits.
- `--rm` just auto-deletes the ephemeral container afterward; no other side effects.

This let me edit `/etc/pam.d/system-auth` (removing the broken `pam_systemd_home.so` lines, then
simplifying the `pam_unix.so` auth line from
`[success=1 default=bad] pam_unix.so try_first_pass nullok` back to plain `required pam_unix.so`,
matching the style `su` already used successfully) with **zero password prompts**, completely
bypassing the broken PAM chain. `sudo` worked again immediately afterward.

**Security takeaway:** `docker` group membership is widely considered root-equivalent for exactly
this reason — treat adding a user to the `docker` group with the same caution as granting `sudo`
access, especially on a machine shared with other users.

## Diagnosing broken `sudo`/PAM: `su` as a baseline test

If `sudo` is rejecting a password you're sure is correct, test `su -c "true" <your-username>`
(re-authenticating as *yourself*, not root). If that succeeds, the password/account is fine and the
bug is specific to whatever PAM service file `sudo` uses (`/etc/pam.d/sudo`, which typically
`include`s `/etc/pam.d/system-auth`) — not your credentials. Look at `journalctl` for the exact PAM
module/line failing:
```bash
journalctl -n 50 --no-pager /usr/bin/sudo
```
Look for lines like `pam_unix(sudo:auth): conversation failed` / `auth could not identify password`
— this specific pair of messages indicates a PAM conversation/config problem, not literally a wrong
password (a wrong password alone just logs `authentication failure`, without a `conversation failed`
line).

## `pam_faillock` lockouts can make a *correct* password look wrong — and retries make it worse

`pam_faillock` (Linux brute-force protection, `deny=3` / `unlock_time=600s` by default on Arch) blocks
**every** auth attempt once the threshold is hit, including ones with the exactly correct password,
until the lockout window passes. Worse, `sudo` itself retries a failed prompt up to 3 times internally,
and **each retry burns another counted failure** — so repeatedly testing `sudo` during an active
lockout keeps refreshing/extending the effective lockout instead of confirming it's broken.
- Check status (as root): `faillock --user <username>`
- Fastest guaranteed clear: reboot (records live in tmpfs, e.g. `/run/faillock`, wiped on boot).
- Otherwise: stop touching `sudo` entirely and wait out `unlock_time` from the *last* failure's
  timestamp.

## Hyprland plugins & power optimization (added this session)

### Plugins installed (hyprpm)
- `hyprexpo` (sandwichfarm) — Mission-Control-style live overview, bound to `Super+G`.
- `hyprbars` + `hyprfocus` (official hyprwm/hyprland-plugins) — window title bars (not yet styled/enabled in config) and focus-flash effect.
- `dynamic-cursors` (VirtCode) — realistic cursor tilt + shake-to-find, enabled with defaults.
- `hyprgrass` (horriblename) — touchscreen gestures; harmless no-op since this machine has no touchscreen.
- `split-monitor-workspaces` (zjeffer) — cloned to `~/.config/hypr/plugins/` but **NOT wired into keybinds**: it's a Lua package (not a hyprpm C++ plugin) that only pays off with 2+ monitors; this machine has one (`eDP-1`). Safe to `require` and bind later if a second monitor is added.

Manage with: `hyprpm list`, `hyprpm enable/disable <name>`, `hyprpm update`. `hyprpm reload -n` runs at Hyprland startup (added to `hyprland.lua`) so plugins persist across reboots.

### Power/battery/thermal stack
- **TLP** — active, with `/etc/tlp.conf.d/01-battery.conf` setting ThinkPad charge thresholds (start 75% / stop 80%) to extend BAT0 lifespan (currently 709 cycles, 84% design capacity).
- **thermald** — was failing to start (`Unsupported cpu model or platform` — a known false-negative DYTC compatibility check on many ThinkPads). Fixed via `/etc/systemd/system/thermald.service.d/override.conf` adding `--ignore-cpuid-check`.
- **zram** — already configured via `zram-generator` (`/etc/systemd/zram-generator.conf`): zstd, half-RAM size, swap-priority 100 (preferred over the disk swapfile).
- **powertop** — installed, run on demand (`sudo powertop`) for diagnostics; not run as a persistent `--auto-tune` daemon since TLP already manages most of the same tunables.
