# 03 CAN, RS-485 and industrial buses

<!-- nav --> 🏠 [Project home](../../../README.md) · 📑 [Docs hub](../README.md) · 📘 [Projects index](README.md)


The Pi 4 has **no native CAN**. Add an SPI CAN controller (MCP2515 / MCP2518FD) or a USB adapter. Your kernel has `CAN`, `CAN_RAW/BCM`, `CAN_J1939`, `CAN_ISOTP`, `CAN_MCP251X`, `CAN_MCP251XFD` as modules ✅ (from the config inventory). All hardware steps are 🔌.

## 1. MCP2515 on SPI0
Wiring (3.3 V modules only; many cheap 5 V boards need VCC=5 V for the transceiver but logic at 3.3 V — check, or use a level shifter):

| MCP2515 | Pi header | GPIO |
|---|---|---|
| VCC | 1 or 17 (3V3) | |
| GND | 6 | |
| SI (MOSI) | 19 | 10 |
| SO (MISO) | 21 | 9 |
| SCK | 23 | 11 |
| CS | 24 | 8 (CE0) |
| INT | 22 | 25 |

```ini
dtparam=spi=on
dtoverlay=mcp2515-can0,oscillator=8000000,interrupt=25    # use the crystal value printed on the board (8/12/16 MHz)
```
```bash
sudo apt install can-utils iproute2               # can-utils ✅ installed on your Pi
dmesg | grep -i mcp251                             # "mcp251x spi0.0 can0: MCP2515 successfully initialized"
sudo ip link set can0 up type can bitrate 500000
ip -details link show can0
candump can0                                       # listen
cansend can0 123#DEADBEEF                          # send standard frame
cansend can0 1F334455#11.22.33                     # extended id
cangen can0 -g 10 -I 100 -L 8                      # generate traffic
canbusload can0@500000                             # load %
cansniffer -c can0                                 # highlight changes
sudo ip link set can0 down
```
Persistent (`/etc/systemd/network/80-can.network`): `[Match] Name=can0 [CAN] BitRate=500K` then `systemctl enable --now systemd-networkd`.
Test without hardware: virtual CAN works now: `sudo modprobe vcan && sudo ip link add vcan0 type vcan && sudo ip link set vcan0 up && candump vcan0 & cansend vcan0 123#11` (✅ `modprobe vcan`, link up works on your Pi; install `can-utils` for `candump`/`cansend`).

## 2. CAN FD: MCP2518FD / Waveshare HAT
```ini
dtoverlay=mcp251xfd,spi0-0,oscillator=40000000,interrupt=25
# or the Waveshare 2-ch CAN-FD HAT:
dtoverlay=waveshare-can-fd-hat-mode-a
```
```bash
sudo ip link set can0 up type can bitrate 500000 dbitrate 2000000 fd on
cansend can0 123##1.DEADBEEF                      # '##' = FD frame (flags 1 = BRS)
```

## 3. Protocol layers
```bash
# ISO-TP (UDS / OBD-II diagnostics) kernel module 'can-isotp' ✅ built =m
sudo modprobe can-isotp
isotpsend -s 7e0 -d 7e8 can0 <<< "02 01 0C"        # OBD-II RPM request
isotprecv -s 7e0 -d 7e8 can0
# J1939 (trucks, marine, agriculture) 'can-j1939'
sudo modprobe can-j1939
sudo ip addr add dev can0 j1939 addr 0x20
testj1939 -s can0:0x20 can0:0x22,0x12300
```
Python: `pip install python-can cantools` — `can.Bus(channel='can0', interface='socketcan')`; `cantools` decodes with `.dbc` files from your car/vendor. Car hacking: OBD-II port pins 6 (CAN-H) and 14 (CAN-L), bitrate 500 k; **sniff first, never transmit on a moving vehicle**.
C: `socket(PF_CAN, SOCK_RAW, CAN_RAW)` + `struct can_frame`; filters with `setsockopt(CAN_RAW_FILTER)`.

## 4. Termination and wiring
120 Ω at **each end** of the bus only (measure 60 Ω between CAN-H/CAN-L with power off). Twisted pair, common ground reference, stub < 30 cm. 1 Mbit/s ≤ 40 m; 125 kbit/s ≤ 500 m.

## 5. RS-485 (Modbus RTU, DMX, PLCs)
Use a MAX485/SP3485 (3.3 V) on `uart2`/`uart3` ([02](02-i2c-spi-uart-1wire.md)) with RTS driving DE/RE:
```ini
dtoverlay=uart3,ctsrts          # RTS = GPIO7 -> DE+RE of the transceiver
```
```python
import serial, serial.rs485
s = serial.Serial('/dev/ttyAMA3', 9600, timeout=1)
s.rs485_mode = serial.rs485.RS485Settings(rts_level_for_tx=True, rts_level_for_rx=False, delay_before_tx=0.0005)
```
(Kernel-controlled direction via `SER_RS485_ENABLED`; PL011 supports RTS toggling in software, so tight timings need a hardware auto-direction board such as Waveshare/Industrial HATs.)
Modbus: `pip install pymodbus` → `ModbusSerialClient(port='/dev/ttyAMA3', baudrate=9600).read_holding_registers(0, count=2, slave=1)`; or `modpoll`, `mbpoll -m rtu -a 1 -b 9600 -t 4 -r 1 -c 2 /dev/ttyAMA3`. Modbus TCP: `ModbusTcpClient('192.168.0.x')` over Ethernet.

## 6. Projects 🔌
| Project | Notes |
|---|---|
| Car data logger | OBD-II via ISO-TP, `cantools` decode, store in SQLite, upload when on Wi-Fi |
| CAN ↔ MQTT gateway | python-can + paho-mqtt ([12](12-sensors-actuators-automation.md)) |
| Pi ↔ ESP32 CAN link | ESP32 has TWAI (needs a transceiver SN65HVD230); same bitrate/termination; proves your bus ([11](11-esp-pico-and-pi-to-pi.md)) |
| Pi ↔ Pi CAN | two MCP2515 boards, A-H↔B-H, A-L↔B-L, 120 Ω each end |
| Modbus gateway | RS-485 sensors → Modbus TCP server (pymodbus) → SCADA/OpenPLC |
| DMX lighting controller | RS-485 250 kbaud 8N2 (needs `termios2`/custom baud; `pyserial` handles 250000) |
| CANopen / J1939 node | `canopen` python lib / `can-utils` J1939 stack |
| Bit-time/bus-error lab | `ip -s -d link show can0` error counters; `cangen` with flood; see error frames with `candump -e` |

## 7. Problems
| Symptom | Fix |
|---|---|
| `mcp251x: Cannot initialize` / `dmesg` timeout | wrong oscillator value, loose SPI wiring, SPI not enabled |
| `can0` bus-off, `RX error` count rising | wrong bitrate, termination missing, only one node on bus (needs another ACKing node) |
| `RTNETLINK: Operation not supported` | module missing: `modprobe mcp251x`; check `dmesg` for overlay errors |
| Frames received but garbled | CAN-H/L swapped, or 5 V module level problems |
| RS-485 bytes lost/echoed | RE not tied to DE; flush echo; add turn-around delay |
