# Network and hosts

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


## What/why

Network boot only works if three machines can find each other by a *fixed* address,
every time, forever. There's no screen on the Pi and (once network boot is live) no SD
card to fall back on for config edits, so a DHCP lease that silently changes is the
single most common way to "lose" a Pi. This page is the one source of truth for every
IP, hostname and SSH alias used anywhere else in these docs — if a command in another
page uses an address, it came from here.

Three roles, three machines, one `192.168.0.0/24` LAN with the router at
`192.168.0.1` acting as gateway and DNS:

```
                 192.168.0.1  (router: gateway + DHCP + DNS)
                       |
        +--------------+--------------+
        |              |               |
192.168.0.5       192.168.0.8      192.168.0.10
   laptop        build machine         Pi 4B
(TFTP+NFS server)  (cross-compiles)   (netboot target)
```

| Machine | Address | Role | Notes |
|---|---|---|---|
| Laptop (Arch Linux, Sway) | `192.168.0.5` (wifi `wlp0s20f3`, DHCP-reserved on router) | TFTP + NFS server, Pi dev console | Ethernet `enp0s31f6` unused (using it would make TFTP/NFS faster, see [18](18-optimisation.md)) |
| Raspberry Pi 4B Rev 1.5 | `192.168.0.10` static (was `.51` via DHCP) | Target | Hostname `rpi`, eth0 MAC `d8:3a:dd:0f:17:6b`, serial `1000000077f6b9a2`, Raspberry Pi OS (Debian 13 trixie) on SD originally; now netbooted (kernel `6.18.66-rpi-custom+`, NFS root) |
| Build machine (Ubuntu 24.04, 16 cores, 61 GB) | `192.168.0.8` static on the LAN adapter (`ssh build`) | Compiles kernel/DTB/drivers | Details in [05](05-build-and-deploy.md) |

Every `rpi4-setup/*.sh` script that needs one of these addresses either hardcodes the
default (`PI_IP=192.168.0.10`, `SERVER_IP=192.168.0.5`, `GUEST_IP=192.168.0.11` for the
future Xen guest) or lets an environment variable override it — see
[21-scripts](21-scripts.md) for the full flag/env-var table.

## Why static addresses, and how each one is pinned

A netbooting Pi has no local storage to remember an address: U-Boot/the firmware ask
for one over DHCP *first*, and the kernel's `ip=` parameter (see
[04-netboot-bringup](04-netboot-bringup.md)) then fixes it to `192.168.0.10`
regardless of what the DHCP lease said. That means two different layers can disagree:

1. **Router DHCP pool** — should never hand out `.5`, `.8` or `.10` to anything else.
   This project reserves `.5` and `.8` as DHCP *reservations* keyed on MAC address in
   the router's admin page (not a static config on the host itself for the laptop's
   wifi), and keeps `.10` **outside** the pool entirely so nothing can collide with the
   Pi's hardcoded `ip=` address.
2. **Build machine** — `192.168.0.8` is configured as a genuinely static address on its
   wired LAN adapter (it was `.53` via DHCP, and `.54` on its Wi-Fi radio, before
   pinning); see `rpi4-setup/setup-build-machine.sh` and
   [05-build-and-deploy](05-build-and-deploy.md) for how it's provisioned.
3. **Pi** — `192.168.0.10` is set two different ways depending on which image is
   running:
   - SD-card Raspberry Pi OS: via `nmcli` on `Wired connection 1` (see
     [03-pi-configuration](03-pi-configuration.md)).
   - Netbooted kernel: via the `ip=192.168.0.10::192.168.0.1:255.255.255.0:rpi:eth0:off`
     parameter baked into `cmdline.txt` by `finalize-profile.sh` — this is the address
     that actually matters day to day, since netboot is the normal mode of operation.

```bash
# confirm the Pi really has the address you expect, from the laptop
ping -c1 192.168.0.10
ssh rpi4 'ip -4 addr show eth0'
```

## Access

- Pi user is `tur461` (not `tu461`). Password-less SSH from the laptop is set up with
  `~/.ssh/id_ed25519`.
- Alias: `ssh rpi4` (defined in `~/.ssh/config`, `HostName 192.168.0.10`, `User tur461`).
- Alias: `ssh build` (same file, `HostName 192.168.0.8`, `User tur461`) — used by every
  build/deploy script (`rpi build`, `pull-build.sh`, `build-uboot.sh`'s remote install step).
- `sudo` on the Pi requires the user password (not passwordless) — scripts that need
  it (`eeprom-apply.sh`, `rpi reboot/poweroff`) use `ssh -t` so the password prompt
  shows up interactively.

```bash
# ~/.ssh/config entries this whole project depends on
Host rpi4
  HostName 192.168.0.10
  User tur461

Host build
  HostName 192.168.0.8
  User tur461
```

With these two aliases in place, every other doc's `ssh rpi4 ...` / `ssh build ...` /
`rpi ssh ...` command works unmodified — the `rpi` wrapper itself defaults
`PI_HOST=rpi4` and `BUILD_HOST=build` (overridable via env, see `rpi4-setup/rpi`).

Keep `192.168.0.10` outside the router's DHCP pool (or reserve it for the Pi's MAC,
`d8:3a:dd:0f:17:6b`) to avoid collisions.

## Troubleshooting / common pitfalls

| Symptom | Likely cause | Fix |
|---|---|---|
| `ssh rpi4` hangs, then times out | Pi got a *different* DHCP address because the netboot `ip=` line wasn't applied (e.g. you're on the `linux/prebuilt` profile pre-`finalize-profile.sh`, or booted the unmodified SD card) | `arp -a \| grep d8:3a:dd` on the router/laptop to find its real address, or use the serial console ([06](06-serial-console.md)) |
| Two machines both claim `192.168.0.5` or `.8` | Router handed the laptop/build machine a *different* lease after a reboot, because the DHCP reservation was never configured (only hoped for) | Check the router's DHCP reservation table by MAC, not just "it usually gets .5" |
| `ssh rpi4` works but TFTP/NFS from `rpi4-setup/*.sh` fails | Scripts assume the laptop itself is reachable at `192.168.0.5` *from the Pi's point of view* — if you're running them from a different machine than the TFTP/NFS server, every `SERVER_IP`/default needs overriding | Pass `SERVER_IP=`, `PI_IP=` etc. explicitly, see [21-scripts](21-scripts.md) |
| Pi boots but can't resolve the laptop by name | There's no local DNS/mDNS setup in this project — everything is addressed by raw IP, not hostname, outside of `/etc/hosts`-style `127.0.1.1 rpi` entries written by `finalize-profile.sh` | Always use the IP (or the `rpi4`/`build` SSH aliases), not a bare hostname |
| Build machine suddenly unreachable at `.8` | Someone re-ran DHCP on its wired adapter, undoing the static config | Re-apply the static IP config from `setup-build-machine.sh` / your distro's netplan/NetworkManager profile |
