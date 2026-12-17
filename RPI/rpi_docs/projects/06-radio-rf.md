# 06 Radio and RF projects

<!-- nav --> 🏠 [Project home](../../../README.md) · 📑 [Docs hub](../README.md) · 📘 [Projects index](README.md)


## 0. What this is, and why

"Radio" here covers two very different activities: **receiving** (software-defined radio with a cheap RTL-SDR USB dongle — listen to FM, decode weather-station sensors, track aircraft/ships, receive GPS) and **short-range digital links** (nRF24L01/LoRa/CC1101 modules over SPI, for your own sensor networks). Both are great hands-on projects because results are immediate and visual (waterfall plots, decoded JSON from a weather sensor, a live aircraft map). Transmitting is a separate, much more regulated activity — read the legal section immediately below before doing anything beyond receiving.

**What you need:**
| Item | Used for |
|---|---|
| RTL-SDR USB dongle (RTL2832U + R820T2, ~€15-25) + antenna | §1 all SDR receive projects |
| nRF24L01+ module (get genuine ones; clones are common and flaky) | §2 cheap 2.4 GHz point-to-point links |
| LoRa module (RFM95/SX1276, SPI) | §2 long-range low-bitrate links |
| GPS module with PPS output (e.g. u-blox NEO-6M/NEO-M8N) | §4 precise time |
| Powered USB hub | keeps the SDR dongle from browning out the Pi under USB load |

Everything here is 🔌 (needs a radio module). Software package availability in the Pi's Debian 13 repo was checked ✅: `rtl-sdr`, `rtl-433`, `gqrx-sdr`, `sigrok-cli`, `can-utils`.

## ⚠️ Legal and safety first
- **Receiving** is generally legal; **transmitting** is regulated. Use ISM bands (433/868/915 MHz, 2.4 GHz) with approved modules and duty-cycle/power limits of your country.
- Do **not** radiate from GPCLK/PWM pins ("PiFM", "rpitx") on licensed bands (FM broadcast, aviation, cellular, GPS). Harmonics from a bare wire are illegal in most places. Use a shielded dummy load or a Faraday box when experimenting.
- Never jam, spoof GNSS/ADS-B, or replay car keys. Decoding your own devices and public broadcasts is fine.
- Antennas: RX-only is safe; for TX always use the correct antenna and never transmit without one (can damage radio chips).

## 1. RTL-SDR (receive 24-1766 MHz) 🔌
Your kernel has `DVB_USB_RTL28XXU=m`, which grabs the dongle as a TV tuner; blacklist it so SDR tools can open it:
```bash
sudo apt install rtl-sdr rtl-433 gqrx-sdr gnuradio soapysdr-module-rtlsdr
echo 'blacklist dvb_usb_rtl28xxu' | sudo tee /etc/modprobe.d/rtl-sdr.conf
sudo rmmod dvb_usb_rtl28xxu 2>/dev/null; sudo reboot     # or replug
rtl_test -t                                              # ensure the dongle works
rtl_test -s 2400000                                      # watch for lost samples (USB speed/CPU limit)
rtl_fm -f 100.1M -M wbfm -s 200k -r 48k - | aplay -r 48000 -f S16_LE     # FM radio listen
rtl_power -f 88M:108M:100k -i 10 -e 1h scan.csv          # spectrum scan
```
Projects:
| Project | Recipe |
|---|---|
| 433/868 MHz sensor decoder | `rtl_433 -f 433.92M -F json -F mqtt://192.168.0.5:1883` ([12](12-sensors-actuators-automation.md)); decodes 200+ weather/TPMS/doorbell protocols |
| ADS-B plane tracker | `sudo apt install readsb` (or build `dump1090-fa`), antenna 1090 MHz; map at `http://pi:8080`; feed flightaware/adsbexchange if you wish |
| Weather satellite images (NOAA APT) | `satdump` or `noaa-apt` with a 137 MHz V-dipole; use `predict` for pass times |
| AIS ship tracking | `rtl_ais` 162 MHz, `gpsd`-like NMEA output |
| Pager / POCSAG, utility meters | `multimon-ng`, `rtlamr` (power/water meters) |
| Remote spectrum server | `rtl_tcp -a 0.0.0.0` on the Pi, GQRX/SDR++ on the laptop connects to `rtl_tcp://192.168.0.x:1234` |
| GNU Radio flowgraphs | `gnuradio-companion` for demodulation experiments; a Pi 4 handles ≤ 2 MS/s comfortably |
| Radio telescope (hydrogen line) | RTL-SDR + LNA + dish, `rtl_power` integrator |
Keep USB power adequate (dongle draws ~300 mA); use a powered hub if the Pi browns out; USB 3 ports can inject noise: use a USB 2 port with extension cable.

## 2. Sub-GHz and 2.4 GHz modules (SPI/UART) 🔌
| Module | Interface | Linux support | Typical use |
|---|---|---|---|
| LoRa SX1276/78 (RFM95) | SPI0 + DIO0 + RESET | userspace (`pyLoRa`, `RadioLib` C++), or LoRa HATs with `lora-gateway`/ChirpStack | long-range sensors, TTN/LoRaWAN gateway (use a concentrator SX1302 HAT) |
| nRF24L01+ | SPI | `RF24` lib / `pyrf24` | cheap 2.4 GHz links, multi-node meshes (RF24Mesh) |
| CC1101 | SPI | `RadioLib`, `cc1101` userland | 315/433/868/915 MHz custom protocols, FSK/OOK |
| 433 MHz OOK pair (FS1000A/MX-RM-5V) | GPIO | `rpi-rf` (python), `433Utils` | garage/doorbell/relay remotes (receiver 5 V → use divider on DATA) |
| RFM69 | SPI | `RadioLib` / `RFM69` python | home mesh |
| Zigbee/Thread (nRF52840 dongle, ConBee, Sonoff ZBDongle) | USB serial | `zigbee2mqtt`, `OpenThread Border Router` (kernel has `IEEE802154`, `MAC802154` ✅ =m) | smart home, Matter |
| NFC/RFID PN532 / RC522 | I²C/SPI/UART | `libnfc`, `mfrc522` python | access control, tag cloning of **your own** tags |
| IR receiver/transmitter | GPIO | overlay `gpio-ir,gpio_pin=18` + `gpio-ir-tx,gpio_pin=17` (`IR_GPIO_CIR/TX=m` ✅); `ir-keytable`, `ir-ctl` (`sudo apt install ir-keytable v4l-utils`) | TV remote, IR blaster |
```bash
# generic SPI radio bring-up
dtparam=spi=on                 # config.txt; see 02
sudo apt install python3-spidev libgpiod-dev
# LoRa quick test with RadioLib examples: build SX1278_Transmit, set pins (CS=GPIO8 [CE0], DIO0=GPIO25, RST=GPIO22)
```
Link design checklist: antenna (λ/4 wire: 433 MHz = 17.3 cm, 868 = 8.2 cm), supply decoupling (100 µF + 100 nF), SPI ≤ 8 MHz, ESD protection, duty-cycle limits (1 % on 868), encrypt payload (AES-GCM), add CRC and sequence numbers ([05 §6](05-logic-analyser-and-protocols.md)).

## 3. Bluetooth and Wi-Fi (on-board radios)
The CYW43455 chip provides both (`BRCMFMAC=m`, `BT=m`, `MAC80211=m` ✅). In a netboot setup Ethernet remains the main link.
```bash
bluetoothctl                         # scan on / pair / connect
sudo apt install python3-bleak       # BLE from Python
python3 -c "import asyncio,bleak;print(asyncio.run(bleak.BleakScanner.discover(5)))"
sudo hcitool lescan | head                          # classic tool
nmcli device wifi list                               # Wi-Fi scan
sudo iw dev wlan0 scan | grep -E "SSID|signal"
```
Projects: BLE beacon/GATT server (`bluez` + `bluezero`), Wi-Fi access point (`nmcli device wifi hotspot`), **monitor mode** capture (`sudo iw dev wlan0 set type monitor` is not supported on the stock brcmfmac firmware ✅ confirmed — fails with `Operation not permitted`; the pragmatic fix is a USB adapter with `rtl8812au`/`mt76`, or patch the on-board chip with Nexmon — see the full writeup, raw HCI/InternalBlue Bluetooth tricks, and USB/Ethernet/HDMI/audio/storage "unconventional hardware" uses in [15-unconventional-hardware.md](15-unconventional-hardware.md)), packet capture with `tshark -i wlan1mon`, Wi-Fi RSSI heat-map, Bluetooth audio sink/source (BlueALSA/PipeWire).
Disable if unused: `dtoverlay=disable-bt`, `dtoverlay=disable-wifi` ✅ overlays exist.

## 4. GPS, PPS and precise time 🔌
```ini
dtoverlay=pps-gpio,gpiopin=18               # PPS from GPS to GPIO18 ✅ overlay exists (PPS_CLIENT_GPIO=m)
enable_uart=1                               # GPS NMEA on a UART (use uart2/3/4/5, 02)
```
```bash
sudo apt install gpsd gpsd-clients chrony pps-tools
sudo ppstest /dev/pps0                       # shows 1 pulse/s
gpsd -n /dev/ttyAMA1 /dev/pps0 -F /var/run/gpsd.sock
cgps -s; gpsmon
# /etc/chrony/chrony.conf
#   refclock SHM 0 refid NMEA offset 0.1 precision 1e-3
#   refclock PPS /dev/pps0 refid PPS lock NMEA precision 1e-7
chronyc sources -v
```
Result: Stratum-1 NTP server with µs accuracy; serve to your lab (`allow 192.168.0.0/24`). Combine with [08](08-networking-usb-gadget-ptp.md) for PTP (note: your Pi's GENET exposes **no hardware PTP clock** ✅ checked: `ethtool -T eth0` → "PTP Hardware Clock: none", software timestamping only). Use the system-clock approach above.

## 5. SDR transmit (advanced; only in legal setups)
HackRF/LimeSDR/PlutoSDR on USB, `SoapySDR`, GNU Radio. Dummy-load/shielded tests only; consider a ham licence (amateur radio) which legalises most experimentation (APRS, packet radio with `direwolf`, digital modes `fldigi/js8call/wsjtx`). Satellite ground station (receive-only) and ADS-B/AIS are excellent beginner transmit-free projects.

## 6. Problems
| Symptom | Fix |
|---|---|
| `usb_claim_interface error -6` | `dvb_usb_rtl28xxu` loaded: blacklist and reboot |
| Dongle drops/`lost samples` | lower sample rate, powered USB 2 hub, add ferrite, avoid USB 3 port noise |
| LoRa/nRF24 no data | wrong CS/CE pin, missing decoupling cap on nRF24 (add 10-100 µF), clones with fake chips |
| IR decode wrong | use `ir-ctl -r` raw capture; ensure the receiver is 3.3 V compatible |
| `rfkill` blocks Wi-Fi | `rfkill unblock all`; set country `sudo raspi-config nonint do_wifi_country IN` |
| GPS no fix | antenna with sky view, wait 5-15 min cold start, check baud (9600 vs 38400) |
