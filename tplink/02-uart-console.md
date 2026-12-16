# Method 2: UART Serial Console Access

Non-destructive, read-only (unless you intentionally write), and the best first step
since you already own a 3.3V USB-TTL adapter. Gives you boot logs and, often, a
U-Boot or Linux shell prompt.

## 1. Open the case

- Unplug power completely.
- Remove rubber feet/stickers hiding screws (usually on the bottom), then remove screws
  and unclip the case.
- Identify your board revision from the main PCB silkscreen (useful if you need to
  search for a pinout matching your exact revision online, since v1–v4 boards differ).

## 2. Locate the UART header

- Look for a row of **4 pin holes or pads** near the main SoC, often labeled or
  unlabeled, sometimes partially populated with pins already soldered in by the factory
  (common on many TP-Link boards for production testing).
- Typical pinout order (verify with a multimeter before connecting, order varies by board):
  `GND, TX, RX, VCC(3.3V)`
- **Identify GND**: continuity-test from a pin to a known ground point (e.g., a shielded
  metal connector shell, or the negative terminal of the power connector) using a
  multimeter in continuity mode.
- **Identify VCC**: measure voltage of each candidate pin with power on — should read
  ~3.3V steady. **Do not connect your adapter's VCC line to the board** — just verify
  it, then leave your adapter's VCC pin disconnected (router supplies its own power).
- **Identify TX (router's transmit, your adapter's RX)**: with the router powered on
  during boot, this pin shows rapid voltage fluctuation (toggling) as boot messages print.
- **RX (router's receive, your adapter's TX)**: idles high (~3.3V) and stays mostly
  steady when not receiving input.

## 3. Wiring (critical — do NOT cross VCC)

| Router board pin | USB-TTL adapter pin |
|---|---|
| GND | GND |
| TX (router) | RX (adapter) |
| RX (router) | TX (adapter) |
| VCC | **leave unconnected** |

Double- and triple-check your adapter is jumpered/switched to **3.3V**, not 5V.
Connecting 5V to the SoC's UART pins can permanently damage it.

## 4. Terminal setup

On Linux:
```bash
sudo apt install minicom screen
ls /dev/ttyUSB*        # identify the adapter, e.g. /dev/ttyUSB0
sudo screen /dev/ttyUSB0 115200
```
(Common baud rates: 115200 is most frequent on TP-Link Atheros/MediaTek boards;
try 57600 or 9600 if output is garbled.)

To exit `screen`: `Ctrl-A` then `K`, then `y`.

## 5. Power on and observe

- Plug in router power while the serial terminal is open and watching.
- You should see U-Boot messages, then kernel boot log, then either:
  - A **login prompt** (may need password — try blank, `root`/no password,
    or defaults for the firmware you flashed, e.g. OpenWrt's first-boot has no
    root password set until configured).
  - A prompt to **interrupt U-Boot** (often by pressing a key within 1-3 seconds,
    message like "Press any key to stop autoboot").

## 6a. If you reach U-Boot prompt

U-Boot commonly lets you dump flash contents directly to memory and print/transfer them,
without needing the running OS's password at all:
```
# Example U-Boot commands (syntax varies by bootloader build):
md.b 0xbf000000 0x100          # memory-dump a flash region (memory-mapped)
printenv                        # show U-Boot environment, sometimes reveals paths
```
To get a full flash dump out via U-Boot, you'd typically use `tftp`/`loadb` style
commands to push a sub-region out to your PC, or switch to Method 3 (SPI dump) for a
complete, reliable image — U-Boot flash dumping is fiddly and bootloader-specific.

## 6b. If you reach a Linux shell (root)

You now have live access without needing the web password at all:
```sh
cat /etc/passwd
cat /etc/shadow        # hashed credentials, if present
cat /etc/config/* 2>/dev/null   # OpenWrt-style config, may include UCI password hash

# Full flash backup for offline analysis (see 05-analysis.md):
cat /dev/mtd0 > /tmp/mtd0.bin   # repeat for each /dev/mtdX partition
# then transfer off-device, e.g. via your adapter isn't fast enough for big dumps —
# use scp/tftp/wget if the device has network access instead.
```
List partitions first:
```sh
cat /proc/mtd
```

## If UART shows no output at all

- Check TX/RX aren't swapped (most common issue) — try swapping them.
- Confirm GND is solid.
- Try other common baud rates (9600, 38400, 57600).
- The UART header may be genuinely unpopulated/disabled on some revisions — proceed
  to Method 3 (SPI flash dump).
