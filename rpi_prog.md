# RPi 4B dev progress

Docs: `rpi_docs/`. Scripts: `rpi4-setup/`.

## Done
- [x] Laptop (Arch, 192.168.0.5, DHCP-reserved) runs TFTP (`/srv/rpi4/tftp`) and NFS (per-profile rootfs), TFTP tested.
- [x] Pi reachable: `ssh rpi4` (user `tur461`, key login), static IP `192.168.0.10` set.
- [x] EEPROM update + boot config applied.
- [x] Toolchain on laptop (`aarch64-linux-gnu-gcc` 16.2, `dtc`, `bc`); decided to build on a faster machine instead.
- [x] kitty keymaps in `kitty.md`; `glow` installed.
- [x] Reorganized `/srv/rpi4` into `prebuilt/` and `custom/` (each with `tftp/` + `rootfs/`), live TFTP root `tftp/`, NFS exports limited to `192.168.0.10`.
- [x] Downloaded + verified Raspberry Pi OS Lite arm64 (2026-12-05, kernel 6.18.65) into `prebuilt/`; finalized for NFS root (user `tur461`, SSH key, static IP via cmdline). `custom/` seeded from it.
- [x] Fixed `tftpd.service` (needs `Type=simple` override); TFTP and NFSv3 (from the Pi) verified.
- [x] Pi rebooted: bootloader 2026/09/23, `BOOT_ORDER=0xf21`, `TFTP_IP=192.168.0.5` active, IP `192.168.0.10` persisted.

## Next
- [x] First network boot succeeded (SD removed): `findmnt /` = `192.168.0.5:/srv/rpi4/prebuilt/rootfs`, kernel 6.18.65, `ssh rpi4` works (host key changed vs SD install; `ssh-keygen -R 192.168.0.10` when switching).
- [x] Serial console works (FT232 on `/dev/ttyUSB0`, pins 8/10, `enable_uart=1`; docs 06).
- [x] Build machine up: `ssh build` = 192.168.0.8 (static), Ubuntu 24.04, 16 cores; `rpi-6.18.y` cloned, `build-kernel.sh` + `pull-build.sh` written (docs 05).
- [x] First custom kernel: built on build machine (6.18.66-rpi-custom+, ~17 min), pulled, booted `custom` NFS root; `uname -r` verified.

## Notes / decisions
- The Pi runs kernel 6.18; the local clone is `rpi-6.12.y`. Use `rpi-6.18.y` for builds.
- Pi username is `tur461` (the first-given `tu461` was a typo).
- Local kernel build was stopped (too slow at ~1 object/s); `make mrproper` was run in `rpi-linux`.
- Credentials were shared in chat; they are not stored in any of these files.

## U-Boot (done)
- U-Boot v2026.10 chainloaded via `kernel=u-boot.bin`; messages on serial, autoboot interruptible. Kernel loaded by firmware (U-Boot TFTP is lossy). See rpi_docs/07-uboot.md.
- Done: build machine, custom kernel, hello driver + DT overlay (see rpi_docs/08). Next: your own driver (GPIO/I2C/SPI), optional BOOT_UART=1 in EEPROM.

## Documentation and tooling (done)
- Full doc set in `rpi_docs/` (start at README.md; guides 00–22) and all scripts in `rpi4-setup/` (`rpi` CLI; reference in rpi_docs/21).
- Boot time 5m42s -> 22.6s: `userconfig.service` masked + NFS `rsize/wsize=65536` (in finalize-profile.sh).
- Verified: build/pull/deploy, module + overlay loops, scripted U-Boot interrupt, file image build. Untested: writing a real SD/SSD and booting it, EEPROM apply/recovery, new-profile.sh, setup-build-machine.sh, non-Arch setup-host.sh, serial loady transfers.
- Desktop (sway/hyprland/waybar/dock) backed up in `desktop/`; Hyprland needs a tty1 re-login to try.
- Open ideas: use wired Ethernet on the laptop (Wi-Fi hurts TFTP); BOOT_UART=1.

## Hardware projects guides (done)
- `rpi_docs/projects/` README + 15 guides (GPIO, buses, CAN/RS-485, PWM/clocks/DMA, logic analyser, radio, storage/PCIe, networking/gadget, GPU/video/audio, bare metal, ESP/Pico/Pi-Pi, sensors/automation, debugging, firmware/thermal/OTP, unconventional hardware uses).
- Verified on real hardware: bare-metal AArch64 program booted via U-Boot `booti` (EL2, Cortex-A72, 54 MHz timer, watchdog reset back to Linux), also runs under QEMU raspi4b; pinctrl/libgpiod/lgpio, vcan, ftrace, vcgencmd, JTAG pin alt functions. Installed on the Pi: i2c-tools, can-utils, ethtool, iperf3, spi-tools, rt-tests.
- Not verified (no hardware attached): every external-sensor/radio/CAN/camera/JTAG project (marked in the guides).
- New: `run-baremetal.sh`, `rpi baremetal`, `examples/baremetal-hello`.
