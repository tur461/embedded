# 11 ESP32, Pico and Raspberry Pi ↔ Raspberry Pi

<!-- nav --> 🏠 [Project home](../../../README.md) · 📑 [Docs hub](../README.md) · 📘 [Projects index](README.md)

## 0. Why add a second board at all
The Pi 4 is a full Linux computer: great for networking, storage, and heavy compute, but it has no hard real-time guarantees, no analogue inputs, and (on Linux) no SPI/I²C *slave* mode. A microcontroller like an **ESP32** or **Raspberry Pi Pico** fixes exactly those gaps cheaply: hard-real-time timing, built-in ADCs, ultra-low power sleep modes, and (on the Pico) the PIO peripheral for bit-banging arbitrary protocols at tens of MHz. Pairing a Pi with an MCU — or with a second Pi — is one of the most common patterns in real embedded projects: the Pi handles networking/storage/UI, the MCU handles the time-critical or analogue edge.

**What you need**
| Project | Hardware |
|---|---|
| Pi ↔ ESP32 over UART/USB | any ESP32 dev board (e.g. ESP32-DevKitC), USB-A-to-micro/C cable, or 2 jumper wires for GPIO UART |
| Pi ↔ Pico | a Raspberry Pi Pico or Pico W, USB cable (or jumper wires for UART/I²C/SPI) |
| Pi ↔ Pi | a second physical Raspberry Pi (see [rpi4-setup/docs/11-second-pi.md](../../rpi4-setup/docs/11-second-pi.md) for adding one to this netboot setup), Ethernet cable or jumper wires depending on the link |
| Breadboard + jumper wires | useful for all of the above |

**⚠️ Safety:** ESP32 and Pico I/O pins are **3.3 V logic, same as the Pi** — you can wire them directly together (TX↔RX, shared GND) with no level shifter. The danger is the *other* direction: many Arduino-family boards (classic Uno/Mega/Nano) are **5 V logic** — never connect those directly to Pi GPIO without a level shifter (BSS138/TXS0108-based board); this guide only covers 3.3 V-native boards (ESP32, Pico) for that reason.

Everything with a second board is 🔌. The Pi side facts (buses, overlays, tools) are from [02](02-i2c-spi-uart-1wire.md), [03](03-can-rs485-industrial.md), [08](08-networking-usb-gadget-ptp.md).

## 1. Pi ↔ ESP32
| Link | Pi side | ESP32 side | Speed | Use |
|---|---|---|---|---|
| USB serial | any USB port (`/dev/ttyUSB0`/`ttyACM0`; `USB_SERIAL_CP210X/CH341=m` ✅) | devkit USB | 115200-2M | flashing, logs, simple commands |
| UART (GPIO) | `uart2`..`uart5` (e.g. GPIO4/5 = `/dev/ttyAMA*`) | UART1/2 pins | up to 3 Mbit/s | AT firmware, custom protocol ([05 §6](05-logic-analyser-and-protocols.md)) |
| I²C | i2c1 (Pi master) | ESP32 slave (`i2c_slave` API) | 400 k | register-style sensors hub |
| SPI | spi0 master | ESP32 SPI slave (DMA) | up to 40 MHz | **ESP-Hosted**, bulk transfers; handshake GPIO needed |
| Wi-Fi / MQTT | Ethernet/Wi-Fi | station | | simplest, scalable: **MQTT** ([12](12-sensors-actuators-automation.md)) |
| ESP-NOW / BLE | Pi BLE (bleak) or ESP32 acts as gateway | ESP-NOW | | low-power sensor nodes |
| CAN | MCP2515 ([03](03-can-rs485-industrial.md)) | TWAI + SN65HVD230 | 1 M | robust multi-drop |
**All ESP32 I/O is 3.3 V, same as the Pi: connect directly, share GND, never 5 V.**

### Flashing the ESP32 from the Pi GPIO (no USB)
Wire Pi TX→ESP RX0 (GPIO3), Pi RX←ESP TX0 (GPIO1), Pi GPIO23→ESP `EN`, Pi GPIO24→ESP `GPIO0` (boot select). Use a free UART (not the console):
```bash
pip install esptool
esptool.py --chip esp32 --port /dev/ttyAMA1 --before no_reset --after no_reset flash_id   # after manual reset sequence
# reset helper using libgpiod (hold GPIO0 low, pulse EN) -- then flash:
gpioset -c gpiochip0 -t0 24=0 & sleep .1; gpioset -c gpiochip0 -t0 23=0; sleep .1; kill %1
esptool.py --chip esp32 --port /dev/ttyUSB0 write_flash 0x1000 bootloader.bin 0x8000 partitions.bin 0x10000 app.bin
```
Toolchains on the Pi 4 (aarch64) work: ESP-IDF (`./install.sh`), PlatformIO, Arduino-CLI, MicroPython (`mpremote`, `rshell`) — compile on the Pi or on the laptop/build machine. **Remote Over-The-Air updates**: `ArduinoOTA` / ESP-IDF `esp_https_ota`, with the Pi serving the .bin over HTTP (`python3 -m http.server`).
Check that the OS sees the board: `dmesg | tail` (expect `cp210x`/`ch341-uart`/`ttyACM0`).

### Projects
1. **Wireless sensor farm**: ESP32 nodes publish MQTT → Pi (mosquitto + Node-RED + SQLite/InfluxDB + Grafana).
2. **ESP-Hosted**: use an ESP32 as the Pi's Wi-Fi/BT over SPI (`esp-hosted-ng`) — useful if you disable the on-board radio ([06](06-radio-rf.md)).
3. **Pi as ESP32 programmer/test jig**: CI-like flashing + automated UART tests (`pytest` + `pyserial`).
4. **Camera**: ESP32-CAM streams MJPEG; Pi runs `ffmpeg`/OpenCV inference ([09](09-gpu-video-camera-display-audio.md)).
5. **ESP-NOW gateway**, **BLE beacon scanner** (ESP32) feeding presence into home automation.
6. **Remote display/IO expander**: Pi sends commands via a framed UART protocol ([05](05-logic-analyser-and-protocols.md)).

## 2. Raspberry Pi Pico (RP2040/RP2350)
Perfect companion for hard real-time and exotic I/O (PIO state machines, 100+ MS/s analyser, WS2812, VGA, DVI, I²S, custom protocols).
```bash
sudo apt install cmake gcc-arm-none-eabi libnewlib-arm-none-eabi build-essential python3-pip  # on Pi / build machine
git clone https://github.com/raspberrypi/pico-sdk --recursive ; export PICO_SDK_PATH=$PWD/pico-sdk
```
- **Flash UF2**: hold BOOTSEL while plugging in; copy `.uf2` to the `RPI-RP2` drive (or `picotool load -f x.uf2`).
- **MicroPython/CircuitPython**: drop the UF2, then `mpremote connect /dev/ttyACM0 run script.py`.
- **Wiring to Pi**: UART (GP0/GP1 ↔ Pi uartN), I²C (Pico slave 0x42), SPI slave, USB CDC (plug straight into a Pi USB port: `/dev/ttyACM0` ✅ `USB_ACM=m`), or GPIO "mailbox" lines.
- **PIO ideas**: logic analyser ([05](05-logic-analyser-and-protocols.md)), 8-channel parallel capture for the Pi (SMI substitute), precise stepper control (Klipper MCU), DShot/ESC, quadrature decoders, NeoPixels, 1-Wire master, Manchester TX/RX.
- **Debug probe / SWD**: a second Pico flashed with `debugprobe` (picoprobe) + OpenOCD:
```bash
openocd -f interface/cmsis-dap.cfg -f target/rp2040.cfg -c "adapter speed 5000"
# then: gdb-multiarch / arm-none-eabi-gdb app.elf -ex "target extended-remote :3333" -ex "load"
```
- **SWD directly from Pi GPIO** (no probe): OpenOCD `raspberrypi-native.cfg`/`sysfsgpio` config (✅ both files present in your OpenOCD install); pins are set in the cfg (`swd` lines; the Pico docs use SWCLK=GPIO25, SWDIO=GPIO24) 🧪. Slower, but needs no extra hardware.
- Pi 4 as **Pico build/CI server**: compile with `cmake .. && make -j4`, flash, test over UART.

### 2.1 Step-by-step: first Pi ↔ Pico UART link (beginner walkthrough) 🔌
1. Flash the Pico with MicroPython: hold **BOOTSEL**, plug the USB cable into the Pi, release BOOTSEL once `RPI-RP2` mounts, then copy the official MicroPython UF2 onto it.
2. Wire **Pico GP0 (TX) → Pi RX**, **Pico GP1 (RX) → Pi TX**, and a common **GND** — use a spare Pi UART (e.g. `uart2` on GPIO4/5), not the console UART (GPIO14/15), so you don't clash with your serial login.
3. On the Pico (via `mpremote` over its USB-serial, or Thonny), run:
   ```python
   from machine import UART, Pin
   u = UART(0, baudrate=115200, tx=Pin(0), rx=Pin(1))
   while True:
       u.write(b"ping\n")
   ```
4. On the Pi, read it back: `picocom -b 115200 /dev/ttyAMA2` (or `cat /dev/ttyAMA2`) — you should see a stream of `ping`. Swap TX/RX roles once this works to confirm two-way communication.

## 3. Raspberry Pi ↔ Raspberry Pi
Pick by distance/bandwidth:
| Link | How | Notes |
|---|---|---|
| Ethernet | switch or direct cable (auto-MDIX) | static IPs, SSH, NFS, MQTT ✅ (this lab uses 192.168.0.x) |
| UART | cross TX↔RX + GND at 3.3 V (115200+) | `picocom`; login console with `getty@ttyAMA1`; fully independent of the network |
| USB gadget | Pi A in `dwc2` peripheral mode ↔ Pi B USB-A | `usb0` Ethernet + `ttyGS0` serial ([08 §4](08-networking-usb-gadget-ptp.md)); powers A from B if cable passes 5 V |
| SPI | one Pi master, other slave | **no SPI slave on Pi 4** → use a Pico or MCP/shift-register as bridge |
| I²C | master/slave | Pi slave isn't compiled (`I2C_SLAVE` unset); build it with menuconfig |
| CAN | MCP2515 on both ([03](03-can-rs485-industrial.md)) | robust, multi-node, 1 Mbit/s |
| GPIO handshakes | wire GPIO↔GPIO | trigger/sync signals (µs-level) |
| WireGuard/ZeroTier | encrypted overlay ([08](08-networking-usb-gadget-ptp.md)) | across sites |

### Cluster and fleet projects
1. **Shared NFS-root cluster** ✅ works today: add more Pis as extra profiles on the same TFTP/NFS server ([../16](../16-new-setup-and-new-pis.md), [../17](../17-other-server.md)); each Pi needs its own serial-numbered TFTP dir and own root export (`/srv/rpi4/nfs/<name>`), network-booted with the same kernel you built ([../05](../05-build-and-deploy.md)).
2. **k3s Kubernetes cluster**: `curl -sfL https://get.k3s.io | sh -` on the server; `K3S_URL=https://server:6443 K3S_TOKEN=... sh -` on agents; requires cgroup memory (`cgroup_memory=1 cgroup_enable=memory` in cmdline) and `OVERLAY_FS`, `VETH`, `BRIDGE`, `NF_TABLES` ✅ present.
3. **Ansible fleet**: inventory of Pis, playbooks for apt, overlays, `config.txt` fragments; run from the laptop.
4. **Distributed compute**: `mpi4py`/OpenMPI, `dask`, `distcc` / `icecc` for **compiling kernels across Pis**, HPL benchmark (the build machine is far faster, see [../05](../05-build-and-deploy.md)).
5. **Redundant sensor node + gateway**: node Pi (sensors, CAN/UART) → gateway Pi (MQTT, storage) with heartbeat via GPIO + watchdog ([12](12-sensors-actuators-automation.md), [14](14-firmware-thermal-power-otp.md)).
6. **Pi-as-test-bench** for another Pi: Pi A controls reset/power/boot-select of Pi B via GPIO (relay on the PoE/5 V rail, the Pi 4's two-pin `RUN` header shorted briefly for reset), reads Pi B UART, uploads images by TFTP, runs automated boot tests (this is exactly what `rpi baremetal`/`serial.sh` do on the laptop).
7. **Time-synced Pis**: chrony client/server, PPS wiring ([06 §4](06-radio-rf.md)); PTP is software-only on the 4B ([08](08-networking-usb-gadget-ptp.md)).

## 4. Problems
| Symptom | Fix |
|---|---|
| ESP32 won't enter bootloader | GPIO0 low at reset, EN pulse, add 10 µF EN→GND on boards that auto-reset badly, correct `--before` mode |
| Serial garbage between boards | baud mismatch, missing GND, 5 V on a 3.3 V pin, TX↔TX wiring |
| Two Pis fight over IP | static IPs outside the lab DHCP pool ([../01](../01-network-and-hosts.md)) |
| Pico not mounting | cable is charge-only; hold BOOTSEL before plugging |
| k3s agent crashloops | cgroups not enabled in the netboot `cmdline.txt` (edit the profile, [../03](../03-pi-configuration.md)) |
