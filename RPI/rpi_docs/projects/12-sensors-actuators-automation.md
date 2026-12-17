# 12 Sensors, actuators and automation

<!-- nav --> 🏠 [Project home](../../../README.md) · 📑 [Docs hub](../README.md) · 📘 [Projects index](README.md)

## 0. What this guide covers, and a sensible starting kit
This is a catalogue of ~40 home-automation-style projects: reading real-world sensors (temperature, motion, gas, distance...) and driving real-world actuators (relays, motors, displays) from the Pi, then tying it together with MQTT/Node-RED/Home Assistant. If you've never wired a sensor to a Pi before, start with a **BME280 temperature/humidity/pressure sensor** on I²C — it's cheap, 3.3 V-native, needs only 4 wires, and is used as the worked example in §1a below.

**Starter kit (buys you most of the catalogue below)**
| Part | Use |
|---|---|
| Breadboard + jumper wires (M-F and M-M) | all wiring |
| BME280 or BMP280 breakout (I²C) | first sensor project, §1a |
| A few LEDs + 330 Ω resistors | status indicators, GPIO sanity checks |
| A relay module (opto-isolated, 3.3/5 V logic side) | actuator projects — ⚠️ see mains warning below |
| MCP3008 or ADS1115 ADC breakout | any analogue sensor (LDR, thermistor, potentiometer) |
| SG90 micro servo + external 5 V supply | PWM actuator projects |

**⚠️ Safety — read before wiring anything**
- The Pi's GPIO header is **3.3 V logic and not 5 V-tolerant**. Many cheap sensor breakouts (and *all* classic 5 V Arduino shields) use 5 V logic — check your module's datasheet/silkscreen; if it says 5 V, use a level shifter (BSS138-based board for I²C, a resistor divider or 74LVC245 for unidirectional signals) rather than wiring directly.
- **Never switch mains voltage (110/230 V) wiring yourself** on a breadboard. Use only fully enclosed, certified relay/SSR modules rated for mains, keep the low-voltage (Pi) side physically separated from the mains side, and if in doubt get mains work done by someone qualified. Everything in this guide below mains-rated relay modules assumes low-voltage (≤24 V) loads unless stated otherwise.
- Motors, solenoids and relays are **inductive loads** — always include a flyback diode (or use a driver IC that already has one) to protect the Pi's GPIO/the driver transistor from voltage spikes when the load switches off.
- Power actuators from their **own supply**, sharing only GND with the Pi — never try to run a motor or multiple servos off the Pi's own 5 V/3.3 V rails, which are only good for small loads (≈500 mA budget on the 3V3 pins total).

A catalogue of practical projects with the exact bus/overlay/driver route. All 🔌 unless stated. Basics of each bus: [01](01-gpio-and-pins.md), [02](02-i2c-spi-uart-1wire.md); radios: [06](06-radio-rf.md).

## 1. Sensor projects
| # | Sensor | Bus / wiring | Linux route | Notes |
|---|---|---|---|---|
| 1 | **BME280 / BMP280 / BMP390** (T/RH/P) | I²C 0x76/0x77 | `dtoverlay=i2c-sensor,bme280` → IIO `in_temp_input`; driver `BMP280=m` ✅; python `smbus2`/`adafruit-circuitpython-bme280` | weather station |
| 2 | **BME680** (gas/IAQ) | I²C | `BME680=m` ✅ IIO; BSEC for IAQ index (closed lib) | air quality |
| 3 | **DS18B20** | 1-Wire GPIO4 + 4.7 kΩ | `w1-gpio` ✅ (02 §5) | waterproof probes, many on one wire |
| 4 | **DHT11/DHT22** | 1 GPIO | overlay `dht11,gpiopin=4` (kernel IIO; DHT22 via userspace lib `adafruit-circuitpython-dht`) | timing-sensitive, retry on error |
| 5 | **MPU6050/ICM-20948** IMU | I²C 0x68 | IIO `inv_mpu6050` (`dtoverlay=i2c-sensor,...` or `new_device`) | tilt, vibration, `scipy` filtering |
| 6 | **VL53L0X/VL53L1X** ToF | I²C 0x29 | python `adafruit_vl53l0x` | distance 2-4 m |
| 7 | **HC-SR04** ultrasonic | trig/echo GPIO; echo is 5 V → divider | libgpiod edge timestamps (µs) | ±1 cm; use kernel timestamps ([01](01-gpio-and-pins.md)) |
| 8 | **ADS1115** 16-bit ADC | I²C 0x48 | `dtoverlay=ads1115` (IIO `in_voltage0_raw`) | thermistors, load cells, 4-20 mA |
| 9 | **MCP3008** 10-bit ADC | SPI0 CE0 | `dtoverlay=mcp3008` (IIO) or `spidev` ✅ module | joysticks, LDRs |
| 10 | **HX711** load cell | 2 GPIO bit-bang | python `hx711` / small C | kitchen scale |
| 11 | **INA219/INA260** power | I²C 0x40 | python `pi-ina219` / `adafruit-circuitpython-ina219`; kernel `ina2xx` hwmon driver via a DT node | log current of other projects |
| 12 | **MAX31855/31856** thermocouple | SPI | `spidev` + python | kilns, 3D printers |
| 13 | **BH1750/TSL2591** light | I²C | IIO `bh1750` | lux logging |
| 14 | **SCD40/SCD41, MH-Z19** CO₂ | I²C / UART | python libs; `sensirion` | indoor air |
| 15 | **PMS5003/SDS011** particulates | UART | `pyserial` framing | air-quality map |
| 16 | **MLX90640** thermal cam 32×24 | I²C 400-1000 kHz | `adafruit_mlx90640`, raise baud: `i2c_arm_baudrate=1000000` | thermal imaging |
| 17 | **GPS NEO-6/7/M8** | UART + PPS | `gpsd` ([06](06-radio-rf.md)) | track logger, time |
| 18 | **RTC DS3231/PCF8523** | I²C | `dtoverlay=i2c-rtc,ds3231` (`RTC_DRV_DS1307/PCF8523=m` ✅ — verify DS3231 driver name in menuconfig) | keep time offline |
| 19 | **Sense HAT** | I²C | `dtoverlay=rpi-sense` | IMU, humidity, LED matrix, joystick |
| 20 | **Soil moisture / rain / PIR / door reed** | GPIO/ADC | libgpiod events | garden automation |
| 21 | **Geiger counter / flow meter / S0 meter** | pulse GPIO | edge timestamps, `pps-gpio` | count pulses ([04](04-pwm-clocks-timers-dma.md)) |
| 22 | **NFC PN532/RC522** | I²C/SPI/UART | `libnfc`, `mfrc522` | door access |
| 23 | **Camera** | CSI | [09](09-gpu-video-camera-display-audio.md) | vision |
| 24 | **Microphone I²S** | I²S | [09 §6](09-gpu-video-camera-display-audio.md) | noise, voice |
All the IIO ones expose a standard interface: `/sys/bus/iio/devices/iio:deviceN/` and `iio_info`, `iio_readdev` (`apt install libiio-utils`); ✅ `IIO` core is `=m` in your kernel.

### 1a. Step-by-step: your first sensor (BME280 over I²C) 🔌
1. **Power off** the Pi. Wire the breakout: `VCC→3V3` (pin 1), `GND→GND` (pin 9), `SCL→GPIO3/SCL1` (pin 5), `SDA→GPIO2/SDA1` (pin 3). ⚠️ If your breakout is a 5 V module (check the silkscreen), use a level shifter instead of wiring directly.
2. Power on, then confirm the bus sees it:
   ```bash
   sudo apt install i2c-tools
   i2cdetect -y 1          # expect address 0x76 or 0x77
   ```
3. Load the overlay so the kernel exposes it as a standard IIO device (no code needed):
   ```bash
   sudoedit /srv/rpi4/linux/custom/tftp/config.txt      # add: dtoverlay=i2c-sensor,bme280
   sudo ./use-profile.sh linux/custom && rpi reboot
   ```
4. Read values straight from sysfs, or with Python:
   ```bash
   cat /sys/bus/iio/devices/iio:device0/in_temp_input      # milli-°C
   ```
   ```python
   # pip install smbus2 bme280
   import smbus2, bme280
   bus = smbus2.SMBus(1)
   addr = 0x76
   cal = bme280.load_calibration_params(bus, addr)
   data = bme280.sample(bus, addr, cal)
   print(data.temperature, data.humidity, data.pressure)
   ```
5. Once this works, every other I²C sensor in the table above follows the same three steps: wire it (check 3.3 V vs 5 V), confirm with `i2cdetect`, then either load its overlay (if it has one, kernel/IIO route) or use its Python library (userspace route).

## 2. Actuators
| Project | Hardware | Route |
|---|---|---|
| Relay/SSR switching | relay module, optocoupler | GPIO output; ⚠️ mains: use certified enclosed relay boards, never touch live parts |
| Servo | SG90/MG996R, own 5 V supply | hardware PWM or PCA9685 ([04](04-pwm-clocks-timers-dma.md)) |
| DC motor | TB6612/L298N/DRV8871 | PWM + DIR; encoder on GPIO events |
| **Stepper** | A4988/DRV8825/TMC2209 | STEP/DIR; for smooth motion use Pico/Klipper ([11](11-esp-pico-and-pi-to-pi.md)); TMC2209 over UART |
| Addressable LEDs | WS2812/SK6812 | SPI trick ([04 §5](04-pwm-clocks-timers-dma.md)) |
| Displays | SSD1306 OLED (`dtoverlay=ssd1306`), HD44780 LCD+PCF8574 (`RPLCD`), ST7789/ILI9341 SPI TFT (`fbtft`/`luma.lcd`), e-paper (Waveshare lib), 7-seg TM1637, MAX7219 matrix | luma/Pillow draw loops |
| Buzzer/speaker | PWM / I²S | `pwm` overlay tones |
| Fan control | 4-pin PWM fan or `gpio-fan` overlay (`dtoverlay=gpio-fan,gpiopin=12,temp=60000`) | thermal-driven ([14](14-firmware-thermal-power-otp.md)) |
| Solenoid/valve (irrigation) | MOSFET + flyback diode | GPIO + timer |
| Smart plug / Zigbee lights | dongle | `zigbee2mqtt` |

## 3. Integration software
```bash
sudo apt install mosquitto mosquitto-clients python3-paho-mqtt
# Node-RED: use the official installer script from nodered.org (Debian has no maintained package)
mosquitto_sub -h localhost -t 'home/#' -v ; mosquitto_pub -t home/test -m on
```
```python
# minimal sensor → MQTT publisher (works with any reader function)
import time, json, paho.mqtt.client as mqtt
c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2); c.connect("192.168.0.5", 1883); c.loop_start()
while True:
    c.publish("home/lab/bme280", json.dumps({"t": 21.5, "rh": 40, "p": 1008}), retain=True)
    time.sleep(10)
```
| Layer | Tools |
|---|---|
| Messaging | **MQTT** (mosquitto), HTTP/REST (FastAPI), WebSocket, CoAP |
| Flows/UI | **Node-RED**, **Home Assistant** (container: `docker run -d --net=host -v ha:/config ghcr.io/home-assistant/home-assistant:stable`), Grafana |
| Storage | SQLite, **InfluxDB**/**TimescaleDB**, `rrdtool`, CSV with logrotate; keep write volume low on SD ([07](07-storage-and-pcie.md)) |
| Scheduling | **systemd timers**, cron, `at` |
| Alerts | `ntfy.sh`, Telegram bot, email via `msmtp`, SMS via modem |
| Remote access | WireGuard ([08](08-networking-usb-gadget-ptp.md)), Tailscale, SSH `-L` |

### systemd service + timer template (systemd is already in use on your Pi ✅)
```ini
# /etc/systemd/system/sensor.service
[Unit]
Description=Read sensor

[Service]
Type=oneshot
User=tur461
ExecStart=/usr/bin/python3 /opt/lab/read.py
```
```ini
# /etc/systemd/system/sensor.timer
[Unit]
Description=Every minute

[Timer]
OnCalendar=*:0/1
Persistent=true
AccuracySec=1s

[Install]
WantedBy=timers.target
```
`sudo systemctl enable --now sensor.timer; systemctl list-timers; journalctl -u sensor -f`

## 4. Automation patterns
- **Hysteresis control** (thermostat): on at `T < set-0.5`, off at `T > set+0.5`; never switch relays faster than every 30-60 s.
- **Watchdog loop**: service with `WatchdogSec=30` + `sd_notify("WATCHDOG=1")` → systemd restarts it; plus the SoC hardware watchdog ([14](14-firmware-thermal-power-otp.md)).
- **Event-driven GPIO**: `gpiomon` → `systemd-run`/script; or `udev` rules: `ACTION=="add", SUBSYSTEM=="usb", ATTRS{idVendor}=="0403", RUN+="/opt/lab/on_plug.sh"`.
- **Safe shutdown/power button**: `dtoverlay=gpio-shutdown` ✅ overlay available.
- **Data pipeline**: sensor → MQTT → Node-RED → InfluxDB → Grafana → alert.
- **Offline-first**: buffer to local file, send when network returns; timestamps from RTC/GPS.
- **Security**: MQTT with passwords/TLS (`mosquitto_passwd`), no open GPIO services on the LAN, separate low-voltage domain from mains, fuse every supply.

## 5. Capstone project ideas (combine guides)
1. **Weather + air-quality station**: BME280, SCD40, PMS5003 → MQTT → Grafana; solar/UPS power, RTC.
2. **Greenhouse controller**: soil sensors (ADS1115), pump relay, fan PWM, camera time-lapse, LoRa uplink.
3. **CAN-bus car logger** ([03](03-can-rs485-industrial.md)) + GPS ([06](06-radio-rf.md)) + SSD ([07](07-storage-and-pcie.md)).
4. **Lab instrument**: logic analyser ([05](05-logic-analyser-and-protocols.md)) + programmable PSU + web dashboard.
5. **Robot platform**: motors + IMU + ToF + camera inference; Pico for real-time loops.
6. **Home gateway**: Zigbee, MQTT, Pi-hole, WireGuard, NAS in one Pi, running from SSD.
7. **Time server**: GPS+PPS chrony, e-paper status display.

## 6. Problems
| Symptom | Fix |
|---|---|
| Sensor reads constant/zero | check address (`i2cdetect -y 1`), pull-ups, 3.3 V vs 5 V module |
| Occasional I²C `Remote I/O error` | shorter wires, lower clock, add pull-ups, avoid clock-stretching sensors on hardware I²C |
| Relays click on boot | GPIOs float at boot: add pull resistors, use active-low boards on defined levels |
| SQLite on NFS corrupts | don't put databases on NFS root; use local disk/`tmpfs`; or send data off-box |
| Brown-outs with motors/servos | separate supply, common GND, 470-1000 µF capacitor, `vcgencmd get_throttled` ([14](14-firmware-thermal-power-otp.md)) |
