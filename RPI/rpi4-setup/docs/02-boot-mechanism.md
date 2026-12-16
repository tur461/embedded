# Boot mechanism

<!-- nav --> 🏠 [Project home](../../../README.md) · 📁 [rpi4-setup](../README.md) · 📑 [Docs index](00-index.md)


See `01-history.md` section 8 for the narrative. Key facts:

- RPi4 firmware itself is the reliable TFTP fetcher on this board; U-Boot's
  own TFTP client drops packets. `config.txt`'s `initramfs <file> <addr>`
  directive makes firmware preload a blob into RAM before handing off to
  U-Boot — this is used for every OS, not just Linux.
- `u-boot/board/raspberrypi/rpi/rpi.env` holds the compiled-in env vars:
  `netboot` (Linux: unzip-or-raw `booti` from the preloaded blob),
  `netboot_tftp` (manual fallback via U-Boot's own lossy TFTP, small
  blocksize), and — once added — `qnxboot` / `xenboot` for the other OSes.
- `CONFIG_BOOTCOMMAND` in `u-boot/.config` decides what actually runs at
  boot; this has been extended to select between `netboot`/`qnxboot`/
  `xenboot` based on a sentinel read from the firmware-supplied FDT
  `/chosen/bootargs` (itself sourced from the active profile's
  `cmdline.txt`), so switching `/srv/rpi4/tftp/` profile content alone
  (via `use-profile.sh`) is enough — no manual serial intervention needed
  per boot.
- `u-boot.bin` is a single shared binary across every profile's `tftp/`
  folder; it only needs rebuilding/reflashing when the selector logic itself
  changes, not per profile switch.
