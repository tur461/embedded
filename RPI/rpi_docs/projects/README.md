# Hardware projects: using everything on the Raspberry Pi 4B

<!-- nav --> 🏠 [Project home](../../../README.md) · 📑 [Docs hub](../README.md)


Practical, hands-on guides for the low-level hardware of **your** board (BCM2711, Pi 4 Model B Rev 1.5, 8 GB, 6.18.66-rpi-custom+ over netboot).
They build on the base docs ([../README.md](../README.md)): the netboot loop, `rpi` CLI, overlays ([../10-device-tree.md](../10-device-tree.md)), modules ([../09-writing-drivers.md](../09-writing-drivers.md)), U-Boot/UART ([../12-uboot-serial.md](../12-uboot-serial.md)).

> **Honesty legend.** ✅ = run on this Pi and verified. 🔌 = needs hardware you have to wire up (nothing but the UART adapter is attached right now), so commands come from the kernel/overlay sources and the official docs but were **not** run here. 🧪 = plausible but unverified. Where a guide says "check", check before trusting it.

## 1. Guides
| # | Guide | Level | Extra HW? | Hardware / topics |
|---|---|---|---|---|
| 01 | [GPIO and pins](01-gpio-and-pins.md) | Beginner | optional (LED/button) | 40-pin map, alt functions, libgpiod, interrupts, debouncing, bit-banging, `/dev/gpiomem`, kernel GPIO drivers |
| 02 | [I²C, SPI, UART, 1-Wire](02-i2c-spi-uart-1wire.md) | Beginner | 🔌 a sensor/ADC/display | all 6 I²C, 7 SPI, 6 UART buses; sensors, ADCs, displays, GPS; spidev; 1-Wire DS18B20 |
| 03 | [CAN, RS-485, industrial](03-can-rs485-industrial.md) | Advanced | 🔌 MCP2515/CAN HAT | MCP2515 / CAN-FD HAT, SocketCAN, ISO-TP, J1939, Modbus, RS-485 |
| 04 | [PWM, clocks, timers, DMA](04-pwm-clocks-timers-dma.md) | Intermediate | 🔌 LED/servo for demos | PWM, GPCLK, system/generic timers, DMA engine, WS2812, servo, RT latency |
| 05 | [Logic analyser and protocol engineering](05-logic-analyser-and-protocols.md) | Intermediate | 🔌 analyser or Pico | sigrok, Pico as analyser, sniffing, custom protocols, SMI parallel bus |
| 06 | [Radio and RF](06-radio-rf.md) | Advanced | 🔌 SDR/LoRa/RF modules | SDR, ADS-B, LoRa, 433 MHz, nRF24, CC1101, BLE, Wi-Fi, Zigbee/Thread, GPS+PPS, RFID/NFC, IR |
| 07 | [Storage and PCIe](07-storage-and-pcie.md) | Advanced | 🔌 USB/NVMe SSD, EEPROM | SD, USB/UAS SSD, NVMe, SPI-NOR, I²C EEPROM, RAID/NAS, LUKS, read-only root, fio |
| 08 | [Networking, USB gadget, time](08-networking-usb-gadget-ptp.md) | Advanced | mostly none | GENET, VLAN/bridge/router/AP, WireGuard, USB-C gadget, PTP, chrony, eBPF |
| 09 | [GPU, video, camera, display, audio](09-gpu-video-camera-display-audio.md) | Intermediate | none for GPU/audio; 🔌 for camera/display | V3D/Vulkan/GLES compute, codecs, ISP, CSI/DSI/DPI, HDMI/CEC, composite, I²S, PWM audio |
| 10 | [Bare metal](10-bare-metal.md) | Advanced | optional (LED for §3) | own AArch64 kernel booted over TFTP ✅, peripheral register map, interrupts, MMU, SMP, mailbox |
| 11 | [ESP32, Pico, other Pis](11-esp-pico-and-pi-to-pi.md) | Intermediate | 🔌 ESP32/Pico/2nd Pi | UART/SPI/I²C/USB/MQTT links, esptool, OpenOCD flashing, clusters |
| 12 | [Sensors, actuators, automation](12-sensors-actuators-automation.md) | Beginner | 🔌 one sensor to start | ~40 ready projects, MQTT, Home Assistant, udev, systemd, watchdog |
| 13 | [Debugging: JTAG, QEMU, tracing](13-debugging-jtag-qemu-tracing.md) | Advanced | 🔌 JTAG/SWD probe for §5 | OpenOCD+GDB over GPIO JTAG, kgdb, QEMU raspi4b, ftrace/perf/eBPF |
| 14 | [Firmware, thermal, power, OTP, secure boot](14-firmware-thermal-power-otp.md) | Intermediate | none | mailbox/vcgencmd, DVFS, watchdog, PoE, RTC, OTP, secure boot, RNG |
| 15 | [Unconventional hardware uses](15-unconventional-hardware.md) | Expert (⚠️ legal limits) | mostly none | Wi-Fi monitor mode/Nexmon, raw Bluetooth HCI/InternalBlue, USB gadget HID/BadUSB, USB sniffing/fuzzing, Ethernet tap, GPCLK RF transmission, EDID/DPI tricks, acoustic data links |

Listed in file order (01-15); use the **Level** column, or the suggested path in §7, to pick where to start.

## 2. What is on the board (BCM2711) and who owns it
Addresses are the ARM-side physical addresses (bus `0x7e…` → `0xfe…`; verified from this Pi's DTB ✅).
| Block | Where | Linux interface | Guide |
|---|---|---|---|
| 4× Cortex-A72 @ 1.8 GHz (`arm_freq`), GIC-400 `0xff841000` | CPU | `/sys/devices/system/cpu`, `taskset`, `isolcpus` | 04, 10, 13 |
| 58 GPIO (`0xfe200000`), alt functions | 40-pin header + internal | gpiochip0, libgpiod, `pinctrl` | 01 |
| 6× I²C (BSC) `0xfe804000`(1) `0xfe205600/800/a00/c00`(3-6), BSC0 `0xfe205000` (HAT ID), 2 HDMI DDC | header | `/dev/i2c-N` | 02 |
| 7× SPI: SPI0 `0xfe204000`, SPI3-6 `0xfe204600…c00`, aux SPI1/2 `0xfe215080/c0` | header | `/dev/spidevN.M` | 02 |
| 6× UART: PL011 UART0 `0xfe201000`, UART2-5 `0xfe201400…a00`, mini-UART1 `0xfe215040` | header | `/dev/ttyAMAn`, `ttyS0` | 02 |
| 2 PWM controllers (4 channels) `0xfe20c000`, `0xfe20c800` | GPIO 12/13/18/19 | `/sys/class/pwm` | 04 |
| Clock manager CPRMAN `0xfe101000` (GPCLK0-2), I²S/PCM `0xfe203000` | GPIO 4/5/6, 18-21 | `pinctrl`, clk framework, ALSA | 04, 09 |
| System timer (1 MHz) `0xfe003000`, ARM generic timer (54 MHz) ✅ | internal | `clock_gettime`, hrtimers | 04, 10 |
| DMA: 16 channels `0xfe007000`, 4 DMA40 | internal | dmaengine, `udmabuf`, `dma_heap` | 04 |
| Mailbox `0xfe00b880`, VCHIQ, `/dev/vcio` | ARM ↔ VideoCore | `vcgencmd`, ioctl | 10, 14 |
| Thermal (AVS monitor `0xfd5d2000`), voltage monitoring ✅ `hwmon rpi_volt` | internal | `/sys/class/thermal` | 14 |
| PM / watchdog `0xfe100000`, RNG200 `0xfe104000` ✅ `/dev/hwrng`, `/dev/watchdog0` | internal | standard devices | 14 |
| EMMC2 (SD) `0xfe340000`, legacy SDHOST `0xfe202000`, Arasan `0xfe300000` (Wi-Fi SDIO) | SD slot, Wi-Fi | `/dev/mmcblk0` | 07 |
| PCIe Gen2 x1 `0xfd500000` → VL805 USB 3.0 hub ✅ | internal (only on Pi 4B; M.2 on CM4) | `lspci` | 07 |
| GENET Gigabit Ethernet `0xfd580000` + BCM54213PE PHY ✅ | RJ45 | `eth0`, hardware timestamp | 08 |
| CYW43455 Wi-Fi (SDIO) + Bluetooth (UART0 `ttyAMA0`) | on-board | `wlan0`, `hci0` | 06, 08 |
| DWC2 USB OTG (USB-C power port, gadget mode) | USB-C | configfs gadget | 08 |
| xHCI USB 2/3 ×4 (via VL805) | USB-A | `lsusb` | 07, 11 |
| VideoCore VI (V3D `0xfec04000`, HVS `0xfe400000`) | HDMI×2, DSI, DPI, composite | DRM/KMS, Vulkan, GLES | 09 |
| H.264 enc/dec, HEVC dec (`/dev/video19` ✅), ISP (`/dev/video13…`) ✅ | VideoCore | V4L2 | 09 |
| CSI ×2 `0xfe800000/801000`, DSI ×2 `0xfe209000/700000`, DPI `0xfe208000`, VEC (composite) `0xfe...13000`, HDMI0/1, CEC ✅ `/dev/cec0-1` | connectors/GPIO | media-ctl, KMS | 09 |
| SMI (secondary memory interface, 8/16/18-bit parallel bus) `0xfe600000` | GPIO 0-25 | none in mainline: userspace/bare metal | 05, 10 |
| JTAG (GPIO 22-27 ALT4) | header | OpenOCD | 13 |
| EEPROM bootloader (SPI), OTP (VideoCore) | internal | `rpi-eeprom-*`, `vcgencmd otp_dump` | 14 and [../14](../14-eeprom-ipl-firmware.md) |
There is **no** RP1, no PIO, no PCIe lanes to the header, no RTC, no on-board ADC, no real audio-in on a Pi 4B. For those use external parts: a Pico (PIO), a DS3231 RTC, an ADS1115/MCP3008 ADC, an I²S mic/USB sound card. (✅ live: `ls /dev` shows `cec0 cec1 dma_heap gpiochip0/1/4 hwrng media0-3 vcio vcsm-cma watchdog0 udmabuf video10-23,31`; **no** `i2c-1`, `spidev`, `pwm` yet: they appear when you enable the overlays below.)

## 3. 40-pin header
```
3V3   (1) (2)  5V          GPIO2  SDA1 · I2C3.. · UART2?      GPIO14 TXD0/TXD1/UART5 (console: used by serial!)
GPIO2 (3) (4)  5V          GPIO3  SCL1                         GPIO15 RXD0
GPIO3 (5) (6)  GND         GPIO4  GPCLK0 · 1-Wire default · I2C3 SDA (alt) · SPI4 CE0 (alt)
GPIO4 (7) (8)  GPIO14      GPIO17/22/23/24/27  plain GPIO, JTAG (22-27)
GND   (9) (10) GPIO15      GPIO18 PCM_CLK · PWM0 · SPI1 CE0 · SPI6 CE0
GPIO17(11)(12) GPIO18      GPIO19 PCM_FS · PWM1 · SPI1 MISO · SPI6 MISO
GPIO27(13)(14) GND         GPIO20 PCM_DIN · SPI1 MOSI · SPI6 MOSI
GPIO22(15)(16) GPIO23      GPIO21 PCM_DOUT · SPI1 SCLK · SPI6 SCLK
3V3  (17)(18) GPIO24       GPIO10 SPI0 MOSI   GPIO9 MISO   GPIO11 SCLK   GPIO8 CE0   GPIO7 CE1
GPIO10(19)(20) GND         GPIO0/1 ID_SD/ID_SC (I²C0 for HAT EEPROM only; leave free)
GPIO9 (21)(22) GPIO25      GPIO5  GPCLK1   GPIO6 GPCLK2   GPIO12 PWM0   GPIO13 PWM1
GPIO11(23)(24) GPIO8       GPIO16 SPI1 CE2   GPIO26 plain
GND  (25)(26) GPIO7
GPIO0 (27)(28) GPIO1       Power: 3V3 pins 1,17 (≈ 500 mA total budget)  5V pins 2,4  GND 6,9,14,20,25,30,34,39
GPIO5 (29)(30) GND
GPIO6 (31)(32) GPIO12      WIRING IN YOUR SETUP: UART adapter on pins 8 (TX) and 10 (RX) + a GND → GPIO14/15 are taken by the console.
GND  (33)(34) GND          Use UART2-5 or an USB-serial for other serial devices.
GPIO13(35)(36) GPIO16
GPIO26(37)(38) GPIO20
GND  (39)(40) GPIO21
```
Always check live with `pinctrl` (all 58 lines with function, pull, level ✅) and `pinout` (`sudo apt install python3-gpiozero`). Full alternate-function table: `pinctrl funcs <gpio>` ✅ (prints the 6 functions of a pin).

## 4. Rules that save hardware
1. **3.3 V logic only.** A 5 V signal on any GPIO can destroy the SoC. Use level shifters (BSS138 for I²C, 74LVC245/TXS0108 for push-pull). 5 V sensors on I²C: shifter, not pull-ups to 5 V.
2. GPIO current: ≈ 16 mA max per pin (configurable 2-16 mA drive), ≈ 50 mA total. **Never** drive LEDs/relays/motors directly (use transistor/MOSFET/driver, flyback diodes).
3. Power things from their own supply and share **GND**. 3V3 pin budget is small.
4. Power off the Pi before wiring (hot-plug only for USB).
5. Pull-ups: I²C needs them (1.8 kΩ on the board for I²C1, nothing on the others: add 2.2-4.7 kΩ to 3V3 yourself ✅ the kernel does not add them), SPI/UART do not.
6. Keep a GND next to fast signals, short wires; ground-reference the scope/analyser.
7. Radio: legal frequencies, power and licences differ by country; transmitting on licensed bands (FM broadcast, ham without licence, ISM above allowed ERP) is **illegal**. Guide 06 says where.
8. Before editing `config.txt`, keep a known-good profile: `rpi profile linux/prebuilt` reverts. New overlays only affect the live TFTP root: no SD to repair.

## 5. Tooling: install on demand with a script (any Pi)
Nothing is pre-installed for the guides; use `rpi4-setup/pi-install-tools.sh`, which installs by **group** and keeps going if one package is missing on that OS release:
```bash
cd ~/works/embedded/rpi4-setup
./pi-install-tools.sh --list                                   # groups and their packages
ssh -t rpi4 'bash -s -- core gpio' < pi-install-tools.sh       # run on a Pi from the laptop (any Pi: change the host)
ssh -t rpi4 'bash -s -- all' < pi-install-tools.sh             # everything
./pi-install-tools.sh debug                                    # or copy it to the Pi and run it there
```
| Group | Used by guides |
|---|---|
| `core` | 01-04, 08 (i2c-tools, spi-tools, can-utils, ethtool, iperf3, rt-tests…) |
| `gpio` | 01, 02, 12 (libgpiod-dev, smbus2, spidev, pyserial, python-can) |
| `debug` | 13 (perf, bpftrace, trace-cmd, stress-ng) |
| `storage` | 07 (fio, smartctl, flashrom, mdadm, cryptsetup) |
| `net` | 05, 08 (tcpdump, tshark, scapy, WireGuard, nftables, chrony, linuxptp) |
| `radio` | 06 (rtl-sdr, rtl-433, gpsd, pps-tools, ir-keytable, bleak) |
| `media` | 09 (v4l-utils, ffmpeg, mesa, vulkan, libiio) |
| `iot` | 12 (mosquitto, paho-mqtt, pymodbus) |
| `mcu` | 11 (esptool, openocd) |
| `hack` | 15 (bluez-tools, wireshark-common, aircrack-ng, hcxdumptool, batctl, ubertooth, minimodem, reaver, bully, build deps for Nexmon/rpitx/uhubctl/Facedancer — those four are NOT packaged, build from source per 15-unconventional-hardware.md) |
On a netboot Pi the packages land in that Pi's NFS root on the server, so they persist across reboots. Tools like `i2cdetect`/`ethtool` are in `/usr/sbin` (use `sudo` or add it to PATH). Already present on your current Pi ✅: `gpiod`, `python3-libgpiod`, `python3-lgpio`, `v4l-utils`, `alsa-utils`, `rpicam-apps`.

**Build machine** (✅ done): `~/.venvs/tools` holds `esptool`, `west`, `ansible`, `python-can`, `cantools`, `scapy`, `pymodbus`, `pyocd` etc. (symlinked into `~/.local/bin`); `gdb-multiarch`, OpenOCD, QEMU, `arm-none-eabi-gcc`, cmake, PlatformIO, `perf`, `bpftrace`, `sigrok-cli` are installed.
On the laptop: `sudo pacman -S sigrok-cli pulseview openocd gnuradio rtl-sdr gqrx wireshark-qt can-utils`.

## 6. Enabling interfaces (the workflow for every project)
You do not use `raspi-config` (no `/boot/firmware` on a netboot). Overlays go into the TFTP-served `config.txt`:
```bash
cd ~/works/embedded/rpi4-setup
sudoedit /srv/rpi4/linux/custom/tftp/config.txt          # add: dtparam=i2c_arm=on / dtparam=spi=on / dtoverlay=...
sudo ./use-profile.sh linux/custom && rpi reboot         # then verify on the Pi
```
Stock overlays are compiled with the kernel (388 sources ✅). List them: `ls /srv/rpi4/linux/custom/tftp/overlays/*.dtbo | xargs -n1 basename`; parameters: `ssh build "sed -n '/^Name:   i2c3\$/,/^Name:   i2c4\$/p' ~/works/embedded/rpi-linux/arch/arm/boot/dts/overlays/README"`.
Your own: [../10-device-tree.md](../10-device-tree.md) and `build-overlay.sh`.

Pin-conflict cheat sheet (the same GPIO can belong to only one function): GPIO0-1 = I²C0/ID EEPROM · UART2 · SPI3 · I²C6(alt) · GPIO2-3 = I²C1 · I²C3(alt) · GPIO4-5 = GPCLK0/1 · I²C3 · UART3 · SPI4 · GPIO6-7 = GPCLK2 · UART3 · SPI4 · I²C4(alt) · GPIO8-11 = SPI0 · UART4 · I²C4/5 · GPIO12-15 = PWM0/1 · UART5 · I²C5 · SPI5 · GPIO14-15 = console UART · GPIO18-21 = PCM/I²S · PWM · SPI1 · SPI6 · GPIO22-27 = JTAG/SD/GPIO.
Default pin choices on the extra buses (from the overlay README ✅): `i2c3` = GPIO4/5, `i2c4` = 8/9, `i2c5` = 12/13, `i2c6` = 22/23; `uart2` = 0/1, `uart3` = 4/5, `uart4` = 8/9, `uart5` = 12/13; `spi3` = CE0 0 (SCLK 3), `spi4` = CE0 4 (SCLK 7), `spi5` = CE0 12 (SCLK 15), `spi6` = CE0 18 (SCLK 21).

## 7. Suggested learning order
1. 01 GPIO (LED+button) → 02 I²C sensor → 12 automation: you have a working "sensor → MQTT" pipeline in a day.
2. 04 PWM/DMA, 05 logic analyser (debug everything else with it).
3. 10 bare metal (understand the hardware without Linux), 13 JTAG/QEMU.
4. 03 CAN, 06 radio, 09 GPU/camera, 07/08 storage/network, 11 multi-device.
5. 15 unconventional hardware (⚠️ legal/ethical limits apply) once you're comfortable with 06/08/09 — it builds directly on their Wi-Fi/BT, USB gadget, and GPCLK material.
