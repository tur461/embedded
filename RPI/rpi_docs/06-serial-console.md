# Serial console (UART debug)

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


## What/why

When netboot breaks, it usually breaks *before* SSH exists to diagnose it — the Pi
might be stuck at EEPROM boot, failing TFTP, or panicking trying to mount its NFS root.
The UART serial console is the one channel that works at every single stage of boot,
from the very first EEPROM message onward, because it needs nothing from the network
or storage stack to function. This page covers the physical wiring and the plain
`picocom`/`serial.sh` basics; the deeper U-Boot-specific usage (every way to interrupt
it, available commands, scripted automation) is in
[12-uboot-serial](12-uboot-serial.md).

## Wiring (3.3V FT232 adapter, `/dev/ttyUSB0` on the laptop)
| Adapter | Pi 4 header |
|---|---|
| RX | pin 8 (GPIO14, TXD) |
| TX | pin 10 (GPIO15, RXD) |
| GND | any GND pin (e.g. pin 6) |

Do **not** connect the adapter's VCC/5V. The Pi is powered separately. Lines are crossed (adapter RX to Pi TX).

⚠️ Use a genuinely **3.3V** adapter. The Pi's GPIO is not 5V-tolerant — a 5V TTL
adapter on these pins can damage the SoC.

## Pi side
UART is off by default, so nothing is on the pins until `enable_uart=1` is in `config.txt` (also gives a working `console=ttyS0` and a getty). It is set in every profile (`finalize-profile.sh` adds it; also added to the existing `prebuilt/` and `custom/` `tftp/config.txt`). The `serial0` console in `cmdline.txt` is translated by the firmware to `ttyS0,115200`.

## Use

Directly with `picocom`:
```bash
picocom -b 115200 /dev/ttyUSB0      # exit: Ctrl-A Ctrl-X
```
The laptop user is in the `uucp` group, so no sudo is needed. Only one program can use the port at a time.

Or via `rpi4-setup/serial.sh`, which wraps the same ideas into a few subcommands
(`PORT=/dev/ttyUSB0`, `BAUD=115200` by default, both overridable via env):
```bash
serial.sh term                 # interactive terminal (exec picocom -b "$BAUD" "$PORT")
serial.sh log [seconds] [file] # capture the console to a file (default 120 s, ./boot.log)
serial.sh send "text"          # write one line to the console (a U-Boot or shell command)
serial.sh uboot [args]         # interrupt U-Boot, then open the terminal (see 12)
serial.sh who                  # show which process currently holds the port
```
`log` and `send` both work by putting the port into raw mode first, so no line
discipline/echo interferes with exact byte capture or injection:
```bash
stty -F "$PORT" "$BAUD" raw -echo -crtscts
```
Capturing a boot log without a terminal (the exact command `serial.sh log` runs):
```bash
stty -F /dev/ttyUSB0 115200 raw -echo -crtscts; timeout 120 cat /dev/ttyUSB0 > boot.log
```
Early messages from the EEPROM stage need `BOOT_UART=1` in the EEPROM config (currently `0`; U-Boot and kernel output work regardless).

Via the `rpi` wrapper (preferred — these are the exact commands behind the daily loop
in [00-quickstart](00-quickstart.md)):
```bash
rpi term                # == serial.sh term
rpi log 120 boot.log     # == serial.sh log 120 boot.log
rpi uboot                # == serial.sh uboot, interrupt U-Boot (see 12-uboot-serial)
```

## Verified
After enabling the UART and rebooting (netboot, prebuilt profile) the serial console showed the whole kernel log (`Linux version 6.18.65+rpt-rpi-v8 …`) through to `rpi login:`.

## Troubleshooting / common pitfalls

| Symptom | Likely cause | Fix |
|---|---|---|
| Nothing at all on the port, not even EEPROM messages | `BOOT_UART=0` (default here) — EEPROM-stage output is suppressed; U-Boot/kernel output still appears once that stage runs | Only set `BOOT_UART=1` (see [03-pi-configuration](03-pi-configuration.md)) if you specifically need to debug the EEPROM stage itself |
| `picocom: /dev/ttyUSB0: Permission denied` | Laptop user not in the serial group the device node belongs to (`uucp` on this distro; `dialout` on Debian/Ubuntu) | Add your user to the relevant group, re-login; or `sudo picocom ...` as a one-off |
| `serial.sh who` / port busy errors | Another `picocom`/`cat`/program is already holding `/dev/ttyUSB0` — only one consumer at a time | `serial.sh who` to see the PID, kill it or exit the other terminal before retrying |
| Garbled characters on screen | Wrong baud rate, or RX/TX wired straight instead of crossed | Confirm `115200` and that adapter RX → Pi TX (pin 8), adapter TX → Pi RX (pin 10) |
| `serial.sh log` produces an empty/truncated file | `timeout` expired before anything interesting happened (e.g. Pi was mid-POST, not actually rebooting) | Start the capture *before* power-cycling the Pi, and give it enough seconds to cover full boot (first netboot can take tens of seconds) |
| Port disappears (`/dev/ttyUSB0` gone) after unplugging/replugging the adapter | USB enumeration assigned a new device node | `ls /dev/ttyUSB*` to find the new name, or set `PORT=` explicitly |
