# U-Boot (serial messages + interruptible autoboot)

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


## What/why

Without U-Boot, the Raspberry Pi's own firmware (`start4.elf`) jumps straight into the
Linux kernel — fast, but a black box: no way to interrupt the boot process, inspect
memory, change a kernel command line on the fly, or try a different image without
re-touching the TFTP server. This project inserts **U-Boot** as an extra link in the
chain specifically so there's an interactive, interruptible prompt between "firmware
loaded something" and "Linux is running" — invaluable for debugging netboot and for
the QNX/Xen profiles that need to pick different boot paths from the same binary (see
`bootos`, below). This page is deliberately short; it exists to explain *where U-Boot
sits* and *why it's there at all*. For hands-on usage (every way to reach the prompt,
every available command) see [12-uboot-serial](12-uboot-serial.md); for rebuilding or
modifying U-Boot itself (adding commands, changing defconfig/env) see
[13-uboot-modify](13-uboot-modify.md).

## The full boot chain
```
power-on
  -> SPI EEPROM bootloader   (BOOT_ORDER, TFTP_IP, TFTP_PREFIX -- see 03-pi-configuration)
  -> TFTP fetch: start4.elf, config.txt, DTB, overlays          (firmware stage, see 02)
  -> firmware reads config.txt's "kernel=" line
       kernel=u-boot.bin            <-- THIS project's config.txt
  -> U-Boot runs (own init, env, optional autoboot countdown)
       "Hit any key to stop autoboot" (3s window)
  -> U-Boot's `bootos`/netboot command chain decides what's next:
       Linux profiles  -> unzip/relocate the already-fetched kernel8.img, `booti`
       QNX / Xen       -> different boot path, picked via /chosen/ostype (see below)
  -> target OS runs
```
In other words: `EEPROM -> TFTP start4.elf/config.txt -> kernel=u-boot.bin -> U-Boot -> kernel`.

## Build
`rpi4-setup/build-uboot.sh` (U-Boot v2026.10 in `~/works/embedded/u-boot`, `rpi_4_defconfig`
+ `rpi4-setup/u-boot/netboot.config`, env additions from `u-boot/netboot.env`).
It installs `u-boot.bin` into `/srv/rpi4/linux/{prebuilt,custom}/tftp/`.
Arch's OpenSSL 4 lacks ENGINE, so host-tool libcrypto options are disabled in the fragment.

```bash
# the relevant lines from the script
ENV=board/raspberrypi/rpi/rpi.env
cat "$HERE/u-boot/netboot.env" >> "$ENV"
make rpi_4_defconfig
scripts/kconfig/merge_config.sh -m .config "$HERE/u-boot/netboot.config" >/dev/null
make olddefconfig
make -j"$(nproc)"
for p in linux/prebuilt linux/custom qnx/native xen/dom0; do
  install -m 644 u-boot.bin "/srv/rpi4/$p/tftp/u-boot.bin"
done
```
The same `u-boot.bin` binary is installed into **every** profile — Linux, QNX, and Xen
alike. What changes per-profile is which boot path it takes once running, selected by
`/chosen/ostype` (set by each profile's `ostype-{linux,qnx,xen}` device-tree overlay —
see `rpi4-setup/scripts/common/overlays/`), not by rebuilding U-Boot per OS.

## config.txt lines
```
enable_uart=1
kernel=u-boot.bin
initramfs kernel8.img 0x2000000
```
To disable U-Boot entirely and go straight from firmware to kernel: remove
`kernel=u-boot.bin` **and** the `initramfs` line from `config.txt` (and revert
`kernel=` to the real kernel image name, if changed).

## Why the firmware loads the kernel
U-Boot's own TFTP loses packets here (about 1 in 12 blocks at 1468 bytes, 1 in 669 at 512),
each costing a 5 s stall. So the firmware loads `kernel8.img` to 0x2000000 (as a fake initrd);
`netboot` removes the initrd props from /chosen, unzips to 0x80000 and runs `booti`.
Cmdline and DTB come from the firmware (`cmdline.txt`). Boot takes ~7 s to the NFS root.
Fallback (slow): `run netboot_tftp`.

This "load it as an initrd" trick matters precisely because the firmware's own TFTP
client is fast and reliable, while U-Boot's in-tree TFTP stack is not — on this
network, retrying ~8% of 1468-byte blocks adds up to real, user-visible delay on every
single boot. Treating the kernel as a fake initrd sidesteps U-Boot's TFTP path
entirely for the common case, while `run netboot_tftp` is kept around as an explicit,
slower fallback that *does* use U-Boot's own TFTP (useful if you ever need to fetch
something the firmware didn't already stage, such as loading a different kernel
interactively from the `U-Boot>` prompt).

## Usage
Serial: `picocom -b 115200 /dev/ttyUSB0`. Press any key within 3 s at
"Hit any key to stop autoboot" to reach `U-Boot>`. `run netboot` boots manually, `reset` reboots.
To disable U-Boot: remove `kernel=u-boot.bin` and the `initramfs` line from config.txt.

## Where to go next
| Need | Page |
|---|---|
| Every way to reach the `U-Boot>` prompt, terminal programs, full `help` output | [12-uboot-serial](12-uboot-serial.md) |
| Rebuilding U-Boot, changing defconfig/env, adding a custom command | [13-uboot-modify](13-uboot-modify.md) |
| UART wiring and the plain serial console basics | [06-serial-console](06-serial-console.md) |

## Troubleshooting / common pitfalls

| Symptom | Likely cause | Fix |
|---|---|---|
| No "Hit any key to stop autoboot" message at all | `kernel=u-boot.bin` missing from `config.txt`, or `enable_uart=1` missing (so you simply can't see it) | Confirm both lines are present in the active profile's `config.txt`; confirm UART wiring per [06](06-serial-console.md) |
| Missed the 3-second window every time | Countdown is genuinely short, and typing from a cold terminal start is slow | Use `rpi uboot` / `serial.sh uboot`, which interrupts it automatically via `uboot-interrupt.py` instead of relying on manual timing — see [12](12-uboot-serial.md) |
| Boot is slow (many seconds of retried TFTP traffic) even after this setup | `kernel=`/`initramfs` lines missing, so U-Boot fell back to fetching the kernel itself over its own lossy TFTP client | Re-check `config.txt` has both `kernel=u-boot.bin` and `initramfs kernel8.img 0x2000000` |
| `run netboot` at the prompt does nothing / "Unknown command" | Custom env additions (`netboot.env`) weren't merged into this U-Boot build (e.g. rebuilt from a bare `rpi_4_defconfig` without `build-uboot.sh`) | Rebuild with `build-uboot.sh`, which appends `netboot.env` into `board/raspberrypi/rpi/rpi.env` before `make` |
| Wrong OS boots for the active profile (e.g. QNX path taken on a Linux profile) | `/chosen/ostype` overlay doesn't match the profile actually live in `/srv/rpi4/tftp/` | Confirm `use-profile.sh` copied the matching profile's DTB/overlay set, not a stale mix |
