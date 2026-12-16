# Network and hosts

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


LAN: `192.168.0.0/24`, router/gateway/DNS `192.168.0.1`. All devices are on the same router LAN.

| Machine | Address | Role | Notes |
|---|---|---|---|
| Laptop (Arch Linux, Sway) | `192.168.0.5` (wifi `wlp0s20f3`, DHCP-reserved on router) | TFTP + NFS server, Pi dev console | Ethernet `enp0s31f6` unused (using it would make TFTP/NFS faster, see [18](18-optimisation.md)) |
| Raspberry Pi 4B Rev 1.5 | `192.168.0.10` static (was `.51` via DHCP) | Target | Hostname `rpi`, eth0 MAC `d8:3a:dd:0f:17:6b`, serial `1000000077f6b9a2`, Raspberry Pi OS (Debian 13 trixie) on SD originally; now netbooted (kernel `6.18.66-rpi-custom+`, NFS root) |
| Build machine (Ubuntu 24.04, 16 cores, 61 GB) | `192.168.0.8` static on the LAN adapter (`ssh build`) | Compiles kernel/DTB/drivers | Details in [05](05-build-and-deploy.md) |

## Access
- Pi user is `tur461` (not `tu461`). Password-less SSH from the laptop is set up with `~/.ssh/id_ed25519`.
- Alias: `ssh rpi4` (defined in `~/.ssh/config`, HostName `192.168.0.10`).
- `sudo` on the Pi requires the user password.

Keep `192.168.0.10` outside the router's DHCP pool (or reserve it for the Pi's MAC) to avoid collisions.
