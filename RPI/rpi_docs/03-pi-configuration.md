# Pi configuration

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


## What/why

The Pi 4 has no BIOS/UEFI in the PC sense — its boot sequence is driven by a tiny
**SPI EEPROM bootloader** (separate from the SD card/network-fetched `config.txt`),
which decides *where* to look for the next stage (SD card, USB, network) before
anything resembling an OS is involved. Getting this EEPROM step wrong — the single
most common beginner stumbling block in this whole project — means the Pi never even
tries TFTP, no matter how correct the laptop's server config is. This page covers both
EEPROM-level config (`rpi-eeprom-config`) and the one-time Pi-OS-level static IP that
matters only for the *SD-card* install, not netboot.

## Static IP (done)
Raspberry Pi OS uses NetworkManager. Connection `Wired connection 1` set to:
```bash
# set a fixed address for the SD-card-booted install (not the netboot kernel, see below)
nmcli con mod "Wired connection 1" ipv4.method manual ipv4.addresses 192.168.0.10/24 ipv4.gateway 192.168.0.1 ipv4.dns 192.168.0.1
nmcli con up "Wired connection 1"
```
Run `nmcli con up` detached; it drops the SSH session. The Pi now answers on `192.168.0.10`.

This only affects the OS booted from the SD card. In network-boot mode the bootloader itself uses DHCP, and the kernel gets its address from the `ip=` parameter in `cmdline.txt` (see 04).

## EEPROM bootloader (staged, needs reboot)

The EEPROM holds its own tiny config (separate from anything on the SD card or TFTP
server) that controls the **boot order** and basic network parameters used before Linux
or even U-Boot runs. This is what actually has to say "try the network" before TFTP
gets a chance.

```bash
# read the EEPROM's currently active config (what's live, not what's staged)
ssh -t rpi4 'sudo rpi-eeprom-config'
# check the current bootloader firmware date/version
ssh -t rpi4 'sudo rpi-eeprom-update -a; vcgencmd bootloader_version'
```
Bootloader before: `2026/05/17 20:13:18`; a newer one was staged with `rpi-eeprom-update -a`.

Config applied from `rpi4-setup/bootconf.txt`:
```
[all]
BOOT_UART=0
WAKE_ON_GPIO=1
POWER_OFF_ON_HALT=0
BOOT_ORDER=0xf21
TFTP_IP=192.168.0.5
TFTP_PREFIX=0
```
- `BOOT_ORDER=0xf21` is read right to left: SD (1), then network (2), then restart loop (f). SD remains the fallback, so a broken netboot setup won't brick the Pi.
- Applied with `sudo rpi-eeprom-config --apply /tmp/bootconf.txt`. (`--edit` with a custom `EDITOR` command failed because `EDITOR` must be one executable.)
- The update takes effect on the next reboot. After reboot, check with `sudo rpi-eeprom-config` and `vcgencmd bootloader_version`.

`rpi4-setup/eeprom-apply.sh` wraps all of this into one command so you don't have to
`scp`+`ssh` by hand every time you tweak `bootconf.txt`:
```bash
# push bootconf.txt to the Pi, apply it, and reboot (SAFETY: keep SD in BOOT_ORDER while
# experimenting — see the script's own comment header)
./rpi4-setup/eeprom-apply.sh                    # uses rpi4-setup/bootconf.txt by default
./rpi4-setup/eeprom-apply.sh my-other-conf.txt --no-reboot   # stage without rebooting
```
The relevant lines, so you can see there's no magic beyond `scp` + `rpi-eeprom-config --apply`:
```bash
scp -q "$CONF" "$PI_HOST:/tmp/bootconf.txt"
ssh -t "$PI_HOST" "sudo rpi-eeprom-config --apply /tmp/bootconf.txt && echo 'EEPROM config staged'"
[ "$REBOOT" = 1 ] && ssh -t "$PI_HOST" 'sudo reboot'
```
Via the `rpi` wrapper: `rpi eeprom [conf] [--no-reboot]`.

`TFTP_PREFIX=0` means the Pi's TFTP requests go straight to `/srv/rpi4/tftp/` (the
single-Pi layout used throughout this project). Setting `TFTP_PREFIX=1` instead scopes
requests under `/srv/rpi4/tftp/<serial>/`, where `<serial>` is the last 8 hex digits of
the Pi's serial number (`grep Serial /proc/cpuinfo`) — useful only once you have more
than one netbooting Pi sharing the same TFTP server; see
[use-profile.sh](02-host-tftp-nfs.md#switching-the-boot-profile)'s optional serial
argument, which exists specifically for that case.

## Current SD-boot state (for reference)
- `/boot/firmware/cmdline.txt`: `console=serial0,115200 console=tty1 root=PARTUUID=fec6f2dc-02 rootfstype=ext4 fsck.repair=yes rootwait`
- `/etc/fstab`: `/boot/firmware` = PARTUUID `fec6f2dc-01` (vfat), `/` = PARTUUID `fec6f2dc-02` (ext4).
- Root filesystem uses about 9.7 GB.
- `config.txt` uses `arm_64bit=1`, `dtoverlay=vc4-kms-v3d`, `auto_initramfs=1`.

## Troubleshooting / common pitfalls

| Symptom | Likely cause | Fix |
|---|---|---|
| Pi always boots SD even with the card still inserted | `BOOT_ORDER=0xf21` tries SD (`1`) *first*, by design — that's the safety net | Remove the SD card entirely for a real netboot test (see [04](04-netboot-bringup.md)) |
| `rpi-eeprom-config --apply` says "staged" but nothing changes after reboot | EEPROM config only takes effect on the *next* reboot after a successful apply — a hard power cycle mid-write can also lose the staged change | Re-apply, reboot cleanly, confirm with `sudo rpi-eeprom-config` afterwards |
| `rpi-eeprom-config --edit` fails with an `EDITOR` error | `--edit` invokes `$EDITOR` as a single executable; shell wrappers/aliases with arguments don't work | Use `--apply /path/to/file.txt` instead (what `eeprom-apply.sh` does) |
| Pi never even requests a DHCP lease over Ethernet before falling to SD | `BOOT_ORDER` digit for network (`2`) is missing/out of order, or `TFTP_IP` is wrong | Confirm `BOOT_ORDER=0xf21` and `TFTP_IP=192.168.0.5` with `sudo rpi-eeprom-config` |
| Netboot works for one Pi, but a second Pi added later collides | Both Pis use `TFTP_PREFIX=0` and the same flat `/srv/rpi4/tftp/` root | Switch the new Pi to `TFTP_PREFIX=1` and use `use-profile.sh <profile> <serial>` for its per-serial directory |
| `vcgencmd bootloader_version` doesn't match what you expect | `rpi-eeprom-update -a` only *stages* a firmware update; like config, it needs a reboot to apply | Reboot, then re-check |
