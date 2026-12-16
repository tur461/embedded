# TP-Link Archer C5 (AC1200) — Password/Firmware Recovery Research

**Device**: TP-Link Archer C5 (AC1200) — personal router
**Goal**: Recover admin access / inspect firmware for credential storage after a custom
firmware flash locked you out and the flashed image file was lost.
**Context**: Security-research / firmware-hardening project on own hardware.

> Note: Archer C5 has multiple hardware revisions (v1–v4), each with a different
> board layout, SoC (Atheros/Qualcomm or Mediatek depending on region/revision), and
> flash chip. Open the case and identify the FCC ID / version sticker (usually on the
> bottom, e.g. "Ver: 4.0") before following board-specific steps — pin locations differ
> between revisions. Photograph the board and note silkscreen text near any header pins.

## Methods documented here, in increasing order of effort/invasiveness

| # | File | Method | Risk to hardware | Needs soldering |
|---|------|--------|-------------------|------------------|
| 1 | 01-tftp-recovery.md | Bootloader TFTP recovery mode | Low | No |
| 2 | 02-uart-console.md | UART serial console access | Low | Maybe (header often present, sometimes unpopulated) |
| 3 | 03-spi-flash-dump.md | Direct SPI flash chip read (clip or desolder) | Medium | Only if clip doesn't seat well |
| 4 | 04-jtag.md | JTAG debug access | Medium-High | Usually yes (test points) |
| 5 | 05-analysis.md | Analyzing a dumped/extracted image for credentials | None (software only) | N/A |

## Suggested order of attempts

1. Try **TFTP recovery** first — zero disassembly, lowest risk, and if it works you
   are back to a known-good firmware state (though it does overwrite current firmware).
2. If you want to *read* current flash contents (for research/analysis) rather than
   overwrite them, do **UART** first since you already have the TTL adapter — it's
   non-destructive and often gives you a live shell or bootloader prompt.
3. Use **SPI flash dump** if UART doesn't yield a shell (e.g., console is passworded)
   or you want a raw, bit-for-bit backup before any further experimentation.
4. **JTAG** only if the above fail and you suspect a bricked/unresponsive SoC.
5. Once you have any image (UART shell dump, SPI dump, or TFTP-obtained stock image),
   follow **05-analysis.md** to extract and inspect it for credentials.

## Safety reminders

- Power off and discharge (unplug power, wait) before opening the case or probing pins.
- UART/SPI signals are 3.3V logic — never connect 5V TTL adapters; confirm your
  adapter's jumper/switch is set to 3.3V before connecting.
- Back up (dump) flash **before** writing anything new to it.
- Work on your own hardware only; do not apply these techniques to devices you do not own.
