# Method 3: Direct SPI Flash Chip Dump

Most reliable way to get a complete, bit-for-bit copy of everything stored on the
router, bypassing any software login entirely, since you read the storage chip
directly with external hardware.

## What you need

- A SOIC8 **test clip** (cheap, ~$5-10) to avoid desoldering, OR a steady hand and
  soldering iron if you prefer desoldering the chip.
- A flash programmer — the common cheap choice is a **CH341A USB programmer**
  (often bundled with a SOIC8 clip).
- Software: **flashrom** (Linux) or the CH341A's bundled Windows software.
  ```bash
  sudo apt install flashrom
  ```

## 1. Locate the flash chip

- On the Archer C5 board, find a small 8-pin SOIC chip, usually printed with a
  part number like `25Qxx` or `MX25Lxxx` (Winbond/Macronix/GigaDevice SPI flash,
  common sizes 4MB–16MB for this class of router).
- Note the exact markings — you'll need the datasheet to confirm pinout, though
  SOIC8 SPI flash pinout is fairly standardized:
  ```
  Pin1 CS#   Pin2 SO(MISO)  Pin3 WP#   Pin4 GND
  Pin8 VCC   Pin7 SCLK      Pin6 SI(MOSI)  Pin5 HOLD#
  ```

## 2. Power considerations

- **Important**: dump the chip with the router **powered off** and ideally with
  the chip isolated from the rest of the circuit (the clip method reads in-circuit,
  which usually works fine for SPI flash with flashrom, but can occasionally give
  bad reads due to other components interfering — if reads are inconsistent/fail
  checksum verification, desoldering the chip for an out-of-circuit read is more
  reliable).
- Do **not** connect the programmer's VCC if the router's own board power is also
  present — this can conflict. Standard approach: router fully unplugged, let the
  CH341A supply 3.3V to the chip via the clip.

## 3. Connect and dump

1. Clip the SOIC8 test clip onto the flash chip, matching pin 1 (usually marked with
   a dot/notch on the chip) to the clip's pin 1 wire (usually marked red or pin-labeled).
2. Plug the CH341A into your PC via USB.
3. Identify the chip model with flashrom first (don't skip this — wrong chip ID
   settings can cause bad writes if you ever write back):
   ```bash
   sudo flashrom -p ch341a_spi
   ```
4. Read (dump) the full chip contents:
   ```bash
   sudo flashrom -p ch341a_spi -r firmware_dump.bin
   ```
5. Flashrom will verify the chip ID and read speed; let it complete fully (don't
   disconnect mid-read).
6. **Read it twice** and compare (`diff dump1.bin dump2.bin`) — if they don't match
   byte-for-byte, your clip connection is unreliable; reseat and retry.

## 4. What you now have

`firmware_dump.bin` is the complete flash contents: bootloader, kernel, rootfs,
and any config/NVRAM partitions — everything needed to recover the admin password
or configuration. Proceed to **05-analysis.md** to extract and inspect it.

## Optional: writing back

If you want to restore a known-good backup or stock firmware this way too:
```bash
sudo flashrom -p ch341a_spi -w new_firmware.bin
```
Only do this after you're confident in chip identification and a good dump —
a bad write can brick the device, requiring the SOIC clip method again to recover
(which is why having a verified-good dump as backup *before* writing anything is
essential).
