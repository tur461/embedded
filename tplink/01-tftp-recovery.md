# Method 1: Bootloader TFTP Recovery Mode

This is the TP-Link "emergency recovery" mode built into most Archer routers' U-Boot
bootloader. It lets you push a firmware image over TFTP without using the web UI,
even if the current firmware/login is inaccessible.

**Note**: This overwrites the current firmware with whatever image you push. It is
not a way to *read* the existing password, but it is the fastest way to get back
into a *working, known* router if you just want access restored and don't need to
forensically examine the currently-flashed image.

## What you need

- A PC with a wired Ethernet port (Wi-Fi won't work for this).
- A static-IP capable network setting.
- A **stock** TP-Link firmware `.bin` file for your exact hardware version
  (check version sticker on the bottom of the router, e.g. "Archer C5 v4").
  Download from: https://www.tp-link.com/support/download/archer-c5/
- TFTP client software:
  - Linux: `tftp` (`sudo apt install tftp-hpa`)
  - Windows: enable "TFTP Client" under Windows Features, or use a GUI client like Tftpd64.

## Steps

1. Download the correct firmware for your exact hardware revision. Flashing the
   wrong version's firmware can brick the device permanently.

2. Set your PC's Ethernet adapter to a static IP in the router's recovery subnet.
   TP-Link recovery mode typically expects the PC at `192.168.0.66` and the
   router at `192.168.0.1`:
   ```
   IP address: 192.168.0.66
   Subnet mask: 255.255.255.0
   Gateway:     192.168.0.1 (optional)
   ```

3. Connect PC to the router's **LAN port 1** (not WAN) via Ethernet cable.

4. Power off the router completely.

5. Press and **hold** the physical **Reset** button, then power the router on
   while still holding Reset. Keep holding for ~5–8 seconds after power-up until
   you see the power LED flash/blink rapidly — this indicates recovery mode is active.
   (Exact LED behavior varies by hardware revision; check your model's version-specific
   TP-Link support page if unsure.)

6. From your PC, push the firmware via TFTP:
   ```bash
   tftp 192.168.0.1
   tftp> binary
   tftp> put ArcherC5_firmware.bin
   ```
   (Rename the downloaded firmware file to something simple without spaces first.)

7. Wait several minutes without interrupting power. The router will flash and reboot
   automatically. Do not power cycle during this process.

8. After reboot, access `http://192.168.0.1` and log in with default credentials
   (check the label on the router, commonly `admin/admin` on older firmware, or you'll
   be prompted to set a new password on first login with newer firmware).

## Troubleshooting

- If the TFTP transfer times out immediately, recovery mode likely wasn't triggered —
  retry the reset-button timing in step 5.
- If recovery mode isn't supported on your exact revision/firmware, this method won't
  work and you should move to UART (Method 2).
