# 05 Logic analyser and protocol engineering

<!-- nav --> 🏠 [Project home](../../../README.md) · 📑 [Docs hub](../README.md) · 📘 [Projects index](README.md)


## 0. What a logic analyser is, and why you want one

A logic analyser samples several digital pins at high speed and shows you the actual waveform over time — unlike a multimeter (one static value) or an oscilloscope (analogue, usually only 1-4 channels), it is built for *many* digital lines at once and comes with protocol decoders that turn raw 1s and 0s into readable I²C/SPI/UART/CAN transactions. It is the single most useful debugging tool once a bus "just doesn't work": instead of guessing, you can see exactly what bytes went where, whether ACKs happened, and where timing is wrong. This guide also covers designing your own serial protocols and inspecting network traffic — both are "debug what's really on the wire" skills that pair naturally with a logic analyser.

**⚠️ Voltage safety.** Logic analyser inputs (cheap USB clones, the Pico) are typically **3.3 V only and not 5 V-tolerant**, the same rule as Pi GPIO ([01 §0](01-gpio-and-pins.md)). Use a series resistor (1-10 kΩ) or a proper level shifter/divider before probing a 5 V bus, and always connect a common ground between the analyser and the target first.

**What you need:**
| Item | Used for |
|---|---|
| A cheap USB logic analyser (CY7C68013A-based "Saleae clone", ~€10) | the main tool for this guide — works with sigrok/PulseView |
| Jumper wires / probe clips | connecting analyser channels to the signal under test |
| (optional) A Raspberry Pi Pico | can run `sigrok-pico` firmware as a much faster alternative analyser |
| A second microcontroller board (ESP32/Pico/another Pi) | §6 protocol-engineering exercises |

## 1. Options
| Tool | Speed | Cost | Verdict |
|---|---|---|---|
| Cheap USB 8-ch "Saleae clone" (CY7C68013A, fx2lafw) | 24 MS/s | ~€10 | best start; works with sigrok/PulseView 🔌 |
| Raspberry Pi **Pico** running `sigrok-pico` | up to 100+ MS/s, 8-24 ch | ~€4 | great; also see guide 11 |
| Sipeed SLogic / DSLogic / Saleae | 100+ MS/s | €€ | USB3, drivers via sigrok/DSView |
| Pi GPIO sampling (software) | ~ 1-5 MS/s at best | free | only for slow protocols (I²C 100 k, UART, 1-Wire); **jittery** |
| Pi PIO-less "DMA sampler" (read GPLEV0 via DMA) | ~ 10-30 MS/s | free | 🧪 advanced; no 5 V inputs! |
**All Pi GPIO are 3.3 V and not 5 V tolerant.** Use a level shifter/series resistor when probing 5 V.

## 2. sigrok + PulseView (on the Pi or on your laptop)
```bash
sudo apt install sigrok-cli pulseview sigrok-firmware-fx2lafw     # Pi (apt)
sudo pacman -S sigrok-cli pulseview                                # laptop (Arch) — easier for the GUI
sigrok-cli --scan
sigrok-cli -d fx2lafw --config samplerate=4m --samples 1m --channels D0=SCL,D1=SDA -o cap.sr
sigrok-cli -i cap.sr -P i2c:scl=SCL:sda=SDA -A i2c=address-read:address-write:data-read:data-write   # decode
sigrok-cli -i cap.sr -P spi:clk=D0:mosi=D1:miso=D2:cs=D3 -A spi=mosi-data
sigrok-cli -i cap.sr -P uart:rx=D0:baudrate=115200
sigrok-cli -L | grep -i -E "can|1-wire|ws28|pwm|i2s|usb"           # ~100+ protocol decoders (list)
```
GUI over SSH from the Pi: `ssh -X rpi4 pulseview` (slow) or capture on the Pi, copy `.sr` to the laptop and open it there. Laptop is the better place for analysis.

## 3. Using the Pi as an analyser (software) 🧪
Fine for UART/I²C at ≤ 100 kHz and learning:
```bash
gpiomon -c gpiochip0 -e both 2 3 | head -200          # edge timestamps (ns) for SDA/SCL
# turn into sigrok CSV
sigrok-cli -I csv:samplerate=100000 -i edges.csv -P i2c:scl=0:sda=1
```
Why it is limited: edge timestamps have µs-level scheduling noise; at higher rates edges are lost. For reliable capture, use a Pico (sigrok-pico) or a USB analyser.

## 4. Pico as a 100 MS/s analyser 🔌
1. Hold BOOTSEL, plug in the Pico, drop `sigrok-pico` UF2 from <https://github.com/pico-coder/sigrok-pico> onto the drive.
2. `sigrok-cli --scan` → `raspberrypi-pico`; capture as above with `-d raspberrypi-pico`.
3. Connect Pico GND to the target GND, probes to GP0-GP7. Pico inputs are 3.3 V only.
(Alternative: `picoprobe`/`debugprobe`, see [11](11-esp-pico-and-pi-to-pi.md) and [13](13-debugging-jtag-qemu-tracing.md).)

## 5. Practical exercises (all 🔌 unless noted)
1. **Meet your own I²C**: capture the Pi's own bus while running `i2cdetect -y 1`; decode with the I²C decoder; read the ACK/NACK bits.
2. **UART baud-rate hunt**: probe the UART adapter TX (pin 8 ✅ active at 115200). A U-Boot banner from `rpi reboot` is a good test; decoder `uart:baudrate=115200`.
3. **SPI flash sniff**: watch `flashrom` / `jedec-spi-nor` transactions (opcode 0x9F = JEDEC ID).
4. **PWM measurement**: probe GPIO18 PWM duty/period ([04](04-pwm-clocks-timers-dma.md)), check jitter.
5. **WS2812 decode**: decoder `ws281x` shows LED RGB values sent over SPI/PWM.
6. **Reverse unknown protocol**: capture, find idle level, shortest pulse (bit time), repeat patterns, CRC bytes (guess with `crcmod`/reveng), write a decoder in Python (`libsigrokdecode` template under `/usr/share/libsigrokdecode/decoders/`).
7. **Timing of Linux itself**: toggle a GPIO in a loop (user space vs kernel vs `SCHED_FIFO`); measure jitter histogram ([04 §7](04-pwm-clocks-timers-dma.md)).

## 6. Protocol engineering
Design a small robust link between your Pi and an ESP32/Pico/another Pi.
**Frame format (recommended)**
```
| SOF 0x7E | LEN (1-2 B) | TYPE | SEQ | PAYLOAD (0..N) | CRC16-CCITT | (EOF) |
```
- Delimit with a start byte + length; byte-stuff (COBS or SLIP) so that SOF never appears in the payload.
- CRC-16/CCITT or CRC-32 for integrity; sequence numbers for loss detection; ACK/NAK + timeout/retry; version byte for evolution.
- Keep a state machine: `IDLE → LEN → BODY → CRC → DISPATCH`, with resync on timeout.
```python
# python reference: COBS-framed packets over serial
import serial, crcmod
from cobs import cobs                     # pip install cobs crcmod pyserial
crc16 = crcmod.predefined.mkCrcFun('crc-ccitt-false')
def send(ser, typ, seq, payload=b''):
    body = bytes([typ, seq]) + payload
    body += crc16(body).to_bytes(2, 'big')
    ser.write(cobs.encode(body) + b'\x00')           # 0x00 delimiter
def recv(ser):
    raw = ser.read_until(b'\x00')[:-1]
    body = cobs.decode(raw)
    assert crc16(body[:-2]) == int.from_bytes(body[-2:], 'big'), "bad crc"
    return body[0], body[1], body[2:-2]
```
Test it without hardware ✅: `socat -d -d pty,raw,echo=0 pty,raw,echo=0` makes two linked virtual serial ports; run sender/receiver on each. Fuzz it (`hypothesis`, `radamsa`), inject errors, measure throughput/latency.
Other building blocks: Protocol Buffers/nanopb (embedded), CBOR, MessagePack, MQTT for pub/sub ([12](12-sensors-actuators-automation.md)), COBS/SLIP/HDLC, Reed-Solomon FEC (`reedsolo`), Modbus/CAN ([03](03-can-rs485-industrial.md)), Manchester/NRZ line codes for radio ([06](06-radio-rf.md)).
**Network protocols**: scapy (craft/dissect packets), Wireshark/tshark (`sudo apt install tshark`), `tcpdump -i eth0 -w x.pcap`, write a Wireshark Lua dissector for your own protocol, `socat`, `nc`, `ncat`. See [08](08-networking-usb-gadget-ptp.md).
```python
from scapy.all import *
send(IP(dst="192.168.0.5")/UDP(dport=9999)/Raw(b"hello"))      # custom UDP datagram
sniff(iface="eth0", filter="udp port 9999", prn=lambda p: p.summary(), count=5)
```

## 7. Parallel buses: SMI (Secondary Memory Interface)
BCM2711 has an 8/16/18-bit parallel bus (SMI, `0xfe600000` ✅ in the DTB) used to drive LCDs/ADCs/DACs at tens of MS/s with DMA; there is **no mainline kernel driver**. Options: use `/dev/mem` + DMA from a small custom driver (an excellent advanced project: see Jeremy P Bentham's "Pi Zero 20 MSPS logic analyser/ADC" demos), `fbtft`/DPI for displays instead, or use a Pico PIO. Treat as 🧪 expert.

## 8. Problems
| Symptom | Fix |
|---|---|
| Analyser shows noise | missing common ground, probe leads long; add 100 Ω series |
| I²C decode fails | wrong threshold, sample rate < 4× bus clock (use ≥ 8×) |
| No device in `--scan` | missing `sigrok-firmware-fx2lafw`, udev rules (`sudo udevadm control --reload`), bad cable |
| Missing edges on Pi sampling | too fast for user space; use hardware analyser |
| CRC mismatches | endianness, init value, reflect flags: try the `crcmod` predefined list |
