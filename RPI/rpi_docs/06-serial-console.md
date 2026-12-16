# Serial console (UART debug)

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


## Wiring (3.3V FT232 adapter, `/dev/ttyUSB0` on the laptop)
| Adapter | Pi 4 header |
|---|---|
| RX | pin 8 (GPIO14, TXD) |
| TX | pin 10 (GPIO15, RXD) |
| GND | any GND pin (e.g. pin 6) |

Do **not** connect the adapter's VCC/5V. The Pi is powered separately. Lines are crossed (adapter RX to Pi TX).

## Pi side
UART is off by default, so nothing is on the pins until `enable_uart=1` is in `config.txt` (also gives a working `console=ttyS0` and a getty). It is set in every profile (`finalize-profile.sh` adds it; also added to the existing `prebuilt/` and `custom/` `tftp/config.txt`). The `serial0` console in `cmdline.txt` is translated by the firmware to `ttyS0,115200`.

## Use
```
picocom -b 115200 /dev/ttyUSB0      # exit: Ctrl-A Ctrl-X
```
The laptop user is in the `uucp` group, so no sudo is needed. Only one program can use the port at a time.
Capturing a boot log without a terminal:
```
stty -F /dev/ttyUSB0 115200 raw -echo -crtscts; timeout 120 cat /dev/ttyUSB0 > boot.log
```
Early messages from the EEPROM stage need `BOOT_UART=1` in the EEPROM config (currently `0`; U-Boot and kernel output work regardless).
Helpers: `rpi term`, `rpi log 120 boot.log`, `rpi uboot` (interrupt U-Boot). All methods, U-Boot commands and fixes: [12](12-uboot-serial.md).

## Verified
After enabling the UART and rebooting (netboot, prebuilt profile) the serial console showed the whole kernel log (`Linux version 6.18.65+rpt-rpi-v8 …`) through to `rpi login:`.
