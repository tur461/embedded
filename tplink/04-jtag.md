# Method 4: JTAG Access (last resort)

More involved than UART/SPI, mainly useful if the SoC itself seems unresponsive
(no UART boot log at all) or you want low-level CPU debug control. For a simple
password-recovery goal, prefer Methods 1–3 first; only use this if those fail.

## What you need

- A JTAG adapter compatible with your SoC architecture (Archer C5 boards use either
  Atheros (MIPS) or MediaTek (MIPS) SoCs depending on revision/region) — a common
  cheap option is a **Bus Pirate** or a dedicated **MIPS JTAG adapter** (e.g.
  based on FT2232H, like a "Tigard" or similar open-source debug probe).
- OpenOCD (`sudo apt install openocd`) for interfacing with the JTAG adapter.
- Patience — pin identification without documentation is the hardest part.

## 1. Locate JTAG test points

- Unlike UART, JTAG often has **no populated header** — just bare test points (TP)
  or vias on the PCB, sometimes unlabeled.
- Typical MIPS JTAG (EJTAG) signals to look for: `TCK, TDI, TDO, TMS, TRST#, GND, VCC`
  — that's up to 7-8 points, more than UART's 4, making identification slower.
- A multimeter continuity test from each candidate point back to SoC pins (per the
  SoC's datasheet pinout, if you can identify the exact chip markings and find its
  datasheet) is the systematic way to map them; without a schematic this is genuinely
  tedious trial-and-error.

## 2. Connect via OpenOCD

Once points are identified and wired to your JTAG adapter:
```bash
# Example only — exact config depends on your adapter and SoC
openocd -f interface/ftdi/your-adapter.cfg -f target/your-soc-mips.cfg
```
You'll need a target config matching your specific SoC (Atheros AR9xxx or MediaTek
MT76xx family, depending on revision) — these may require community-contributed
configs since TP-Link doesn't publish official JTAG documentation.

## 3. What this gets you

With a working JTAG connection you can:
- Halt the CPU and read/write memory directly, including mapped flash.
- Dump memory regions to a file via OpenOCD's `dump_image` command.
- Debug boot failures at the instruction level if the board doesn't boot at all.

## Realistic expectation

JTAG on consumer routers without a known pinout is a significant undertaking
(hours to days) compared to UART (minutes, if populated) or SPI dump (an hour
including chip ID lookup). Only pursue this if methods 1-3 genuinely fail, e.g.
the board is otherwise bricked and doesn't boot/respond at all.
