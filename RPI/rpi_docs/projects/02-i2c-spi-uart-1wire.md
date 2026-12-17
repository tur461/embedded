# 02 I²C, SPI, UART and 1-Wire

<!-- nav --> 🏠 [Project home](../../../README.md) · 📑 [Docs hub](../README.md) · 📘 [Projects index](README.md)


## 0. What these buses are, and why you'd pick one

These are the four standard ways the Pi talks to external chips once plain GPIO bit-banging (guide [01](01-gpio-and-pins.md)) isn't enough:
- **I²C** — 2-wire (SDA/SCL), multi-drop (many devices share the same 2 wires, each with its own address), slow-ish (100-400 kHz) but very simple wiring. Best for sensors (temperature/pressure/IMU), small displays, port expanders.
- **SPI** — 4-wire (MOSI/MISO/SCLK/CS), one Chip-Select per device, much faster (MHz range), full-duplex. Best for ADCs/DACs, SD/flash chips, displays, radio modules.
- **UART** — 2-wire (TX/RX) point-to-point serial, no addressing, the oldest and simplest. Best for GPS modules, modems, simple MCU-to-MCU links, the serial console itself.
- **1-Wire** — a single data wire (plus ground, and usually a pull-up to 3.3 V) carrying both power and data for very simple addressable sensors (classically the DS18B20 temperature sensor). Slow, cheap, great for many sensors on one long cable run.

Pick I²C when you have several low-speed sensors and want minimal wiring, SPI when you need speed or full duplex, UART for a simple point-to-point link to another microcontroller, and 1-Wire for a handful of cheap temperature sensors spread over distance.

**⚠️ Voltage safety.** As with all GPIO ([01 §0](01-gpio-and-pins.md)), these pins are **3.3 V only, not 5 V-tolerant.** Many I²C/SPI breakout boards are available in "3.3 V and 5 V" variants or have an onboard regulator + level shifter (check the datasheet/silkscreen); when a module is genuinely 5 V-logic, use a bidirectional level shifter (common for I²C: `PCA9306`/generic 4-channel modules).

**What you need (bill of materials for this guide's examples):**
| Item | Used for |
|---|---|
| BME280/BMP280 breakout (I²C or SPI) | weather-station example below |
| MCP3008 (SPI 8-ch ADC) or similar SPI breakout | SPI loop-back/ADC example |
| DS18B20 (TO-92 or waterproof probe) + 4.7 kΩ resistor | 1-Wire example |
| USB-TTL/level-shifted UART adapter or a second UART-capable board (ESP32, Pico) | UART loop-back / bridging |
| Breadboard, jumper wires, pull-up resistors (2.2-4.7 kΩ) | general wiring for buses without onboard pull-ups |

None of these buses is enabled on your Pi yet (no `/dev/i2c-1`, `spidev`, extra `ttyAMA*`). Everything below is configuration + usage; hardware parts are 🔌 (needs wiring), the overlay/pin facts come from the kernel README of your tree ✅.
Enable by appending to `/srv/rpi4/linux/custom/tftp/config.txt` (or `rpi4-setup` profile) and rebooting — see [README §overlay workflow](README.md).

## 1. Bus inventory (BCM2711)
| Bus | Count | Default pins (overlay) | Notes |
|---|---|---|---|
| I²C | 1 (`dtparam=i2c_arm=on`) = i2c1 | GPIO2 SDA / GPIO3 SCL (header 3/5) | has 1.8 kΩ pull-ups on the board |
| | i2c3 `i2c3` | GPIO4/5 | no onboard pull-ups: add 2.2-4.7 kΩ to 3V3 |
| | i2c4 | 8/9 | " |
| | i2c5 | 12/13 | " |
| | i2c6 | 22/23 | " |
| | i2c0 | GPIO0/1 (ID EEPROM, HAT) | reserved for HAT ID; leave alone |
| SPI | spi0 (`dtparam=spi=on`) | MOSI10 MISO9 SCLK11 CE0=8 CE1=7 | main one |
| | spi1 `spi1-1cs/2cs/3cs` | 20/19/21, CE0=18 | auxiliary, slower (no DMA FIFO depth) |
| | spi3 `spi3-1cs` | CE0=0 | spi4: CE0=4; spi5: CE0=12; spi6: CE0=18 (SCLK21) |
| UART | uart0 (PL011) | 14/15 | serial console is here: your TTL adapter |
| | uart2 | 0/1 (cts/rts 2/3) | uart3: 4/5; uart4: 8/9; uart5: 12/13 |
| | uart1 (mini) | | clocked from core clock; avoid for fast/accurate baud |
| 1-Wire | any GPIO | `w1-gpio` default GPIO4 | software, 4.7 kΩ pull-up to 3V3 |

Avoid pin clashes by checking the table in [README](README.md) first. Check what is actually bound afterwards: `pinctrl`, `ls /dev/i2c-* /dev/spidev* /dev/ttyAMA*`.

## 2. I²C
```ini
# config.txt
dtparam=i2c_arm=on,i2c_arm_baudrate=400000
dtoverlay=i2c3,pins_4_5,baudrate=100000        # extra bus 🔌
dtoverlay=i2c6,pins_22_23
```
```bash
sudo apt install i2c-tools python3-smbus2          # i2c-tools ✅ now installed on your Pi (tools live in /usr/sbin: add it to PATH or use sudo)
i2cdetect -l                                       # list buses
i2cdetect -y 1                                     # scan: addresses with devices show up (0x76 = BME280)
i2cget -y 1 0x76 0xd0                              # read chip ID register (BME280 -> 0x60)
i2cset -y 1 0x40 0x00 0x399f w                     # write 16-bit (INA219 config)
i2cdump -y 1 0x50                                  # dump EEPROM
```
```python
from smbus2 import SMBus
with SMBus(1) as b:
    print(hex(b.read_byte_data(0x76, 0xD0)))         # chip id
    print(b.read_i2c_block_data(0x76, 0xF7, 8))      # raw pressure/temp/hum
```
Kernel drivers (no user code): bind through an overlay/`new_device`, data appears in IIO/hwmon:
```bash
echo bme280 0x76 | sudo tee /sys/bus/i2c/devices/i2c-1/new_device     # drivers built: BMP280 (covers BME280), BME680 =m
cat /sys/bus/iio/devices/iio:device0/in_temp_input                    # milli-°C
```
or permanent: `dtoverlay=i2c-sensor,bme280`, `dtoverlay=i2c-rtc,ds3231`, `dtoverlay=ads1115`, `dtoverlay=ssd1306`.
Slave mode (Pi as an I²C device) is **not** compiled (`I2C_SLAVE` unset); see guide 11 for Pi↔Pi alternatives or enable it in menuconfig ([../11](../11-kernel-customization.md)).

Typical projects 🔌: BME280/BMP390 weather station, ADS1115 16-bit ADC (4 ch), INA219/INA260 power monitor, PCA9685 16-ch PWM (servos), MCP23017 GPIO expander (`gpio-mcp23s08`), SSD1306 OLED, MPU6050 IMU, VL53L0X ToF, DS3231 RTC, 24Cxx EEPROM. Details in [12](12-sensors-actuators-automation.md).

## 3. SPI
```ini
dtparam=spi=on                                     # spi0 -> /dev/spidev0.0 and 0.1
dtoverlay=spi1-3cs                                 # spi1 -> /dev/spidev1.0-1.2
dtoverlay=spi3-1cs,cs0_spidev=on                   # 🔌 spi3 CE0=GPIO0
```
(`SPI_SPIDEV=m`; the overlay loads it. If you see `spidev listed directly in DT`, use the overlay's built-in spidev node and ignore the warning.)
```bash
sudo apt install python3-spidev spi-tools         # spi-tools ✅ installed
spi-config -d /dev/spidev0.0 -q                    # mode, speed, bits
echo -ne '\xde\xad\xbe\xef' | spi-pipe -d /dev/spidev0.0 -s 1000000 | xxd   # loop-back: short MOSI(10) to MISO(9)
```
```python
import spidev
s = spidev.SpiDev(); s.open(0, 0); s.max_speed_hz = 1_000_000; s.mode = 0
print(s.xfer2([0x01, 0x80, 0x00]))                 # MCP3008 channel 0: result = ((r[1]&3)<<8)|r[2]
```
Kernel-level: `mcp3008` (IIO ADC), `jedec-spi-nor` (flash chips, [07](07-storage-and-pcie.md)), `mcp2515-can0` ([03](03-can-rs485-industrial.md)), `sc16is75x-spi` (extra UARTs), `rpi-display`/`fbtft` TFTs, `waveshare` e-paper (userspace), `ws2812` via SPI at 6.4 MHz ([04](04-pwm-clocks-timers-dma.md)).
SPI slave: `SPI_SLAVE=y` exists but BCM2711 spi has no slave mode in hardware drivers; use the Pico or the spi/`spidev` master-only models.

## 4. UART
```ini
dtoverlay=uart2                                    # GPIO0/1 -> /dev/ttyAMA1 (numbering follows enable order)
dtoverlay=uart3,ctsrts                             # GPIO4/5 + CTS6 RTS7 🔌
dtoverlay=uart5
```
```bash
ls -l /dev/ttyAMA* /dev/serial*                    # serial0 -> console UART, serial1 -> other
stty -F /dev/ttyAMA1 115200 raw -echo
echo hello > /dev/ttyAMA1 ; timeout 2 cat /dev/ttyAMA1
picocom -b 115200 /dev/ttyAMA1                     # Ctrl-A Ctrl-X exit
```
Loop-back test 🔌: jumper TX to RX of the same UART and echo. Level shifting: Pi is **3.3 V only**; for 5 V devices use a level shifter; RS-232 needs a MAX3232; RS-485 see [03](03-can-rs485-industrial.md).
Use `dmesg | grep -i tty` for names. `uart0` is already the console (adapter on header 8/10, 115200 ✅) — disabling its console (`console=` in cmdline) frees it for GPS/modems.
Use cases 🔌: GPS NMEA (+PPS, [06](06-radio-rf.md)), ESP32 AT/bridge ([11](11-esp-pico-and-pi-to-pi.md)), LoRa modules, PMS5003 air-quality, barcode readers, Modbus. Extra UARTs over I²C/SPI: `SERIAL_SC16IS7XX=m` (`sc16is752-i2c`).

## 5. 1-Wire (DS18B20 and friends)
```ini
dtoverlay=w1-gpio,gpiopin=4,pullup=on             # 4.7 kΩ to 3V3 still recommended; needs w1_therm (=m ✅)
```
```bash
ls /sys/bus/w1/devices/                            # 28-xxxxxxxxxxxx for each DS18B20
cat /sys/bus/w1/devices/28-*/temperature           # milli-°C (e.g. 21562)
cat /sys/bus/w1/devices/28-*/w1_slave              # raw + CRC "YES"
```
Many sensors on one wire (up to ~20 on 20 m). Parasitic power possible; use 3-wire for reliability. If timing glitches appear (CRC NO), add `w1_timeout`, shorten cable, or use a DS2482 I²C→1-Wire bridge (`ds2482` driver).

## 6. Writing a kernel driver for these buses
The patterns (`i2c_driver`, `spi_driver`, `serdev`) with Device Tree binding are in [../09 §3-5](../09-writing-drivers.md); an I²C sensor with an IIO channel is the best first real driver. `SERIAL_DEV_BUS=y` lets you write drivers that sit on a UART (like Bluetooth HCI).

## 7. Problems
| Symptom | Fix |
|---|---|
| `i2cdetect` shows all addresses | missing/short pull-up or SDA/SCL swapped; no device powered |
| nothing shows | check 3V3/GND, address with `i2cdetect -y -a`, try 100 kHz, add pull-ups on i2c3-6 |
| `Permission denied` | user not in `i2c`/`spi`/`dialout` group (yours is ✅); re-login |
| Sensors using clock stretching (e.g. BNO055) fail | lower the baud to 100 kHz or use `i2c-gpio` (bit-banged bus) |
| `/dev/spidev0.0` missing | `dtparam=spi=on` absent or the overlay conflicts with `spi-gpio` |
| UART garbage | wrong baud, 5 V on RX, mini-UART clock changes with CPU freq (use PL011 `uart2-5`) |
| `w1` empty | wrong pin, no pull-up, `modprobe w1_therm` |
