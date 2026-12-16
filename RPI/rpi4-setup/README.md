# rpi4-setup: scripts for the Raspberry Pi 4B development loop

Documentation: `../rpi_docs/README.md` (start there). Full script reference: `../rpi_docs/21-scripts.md`. Daily entry point: `rpi help`
(`ln -s ~/works/embedded/rpi4-setup/rpi ~/.local/bin/rpi`).

| Script | Purpose |
|---|---|
| `rpi` | master CLI (Linux/host loop): status, build, pull, deploy, profile, module, overlay, reboot, ssh, term, log, uboot, eeprom, image, services |
| `rpi-ctl.sh` | **one-place control center** for the whole multi-OS project (host + build machine): bootstrap, build (kernel/U-Boot/QNX/Xen/custom apps), profile switch — interactive menu or subcommands; see `docs/10-control-center.md` |
| `switch-os.sh` | switch/inspect the Pi's active boot profile + service health + per-profile capture logs |
| `setup-host.sh` | install/configure TFTP + NFS (Arch, Debian/Ubuntu, Fedora) |
| `finalize-profile.sh` | make a profile (`prebuilt`/`custom`) NFS-root bootable |
| `use-profile.sh` | choose which profile the live TFTP root serves (optional per-serial dir) |
| `new-profile.sh` | clone a profile for another Pi |
| `setup-build-machine.sh`, `build-kernel.sh`, `pull-build.sh` | kernel build machine setup, build, fetch into `custom` |
| `build-module.sh`, `build-overlay.sh` | out-of-tree modules, device-tree overlays |
| `build-uboot.sh` | build U-Boot (`u-boot/netboot.{config,env}`) |
| `serial.sh`, `uboot-interrupt.py` | serial console, capture, scripted U-Boot interrupt |
| `eeprom-apply.sh`, `bootconf.txt` | EEPROM bootloader configuration |
| `make-image.sh` | flashable SD/SSD image from a profile |
| `kernel/*.config` | kernel config fragments (merged by `build-kernel.sh` from `FRAGDIR`) |
| `examples/` | `hello` (driver + overlay), `misc-echo` (char device), `my-led-overlay` |
