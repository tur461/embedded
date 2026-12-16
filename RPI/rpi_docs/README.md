# Raspberry Pi 4B development environment: documentation hub

Develop **drivers, device trees, kernels, U-Boot and bootloader settings** for a Raspberry Pi 4B without ever
touching an SD card: the Pi boots over the network from this laptop, heavy builds run on a faster machine,
and a serial (TTL) adapter gives you the console and the U-Boot prompt.

```
 build machine  192.168.0.8            laptop  192.168.0.5                       Raspberry Pi 4B  192.168.0.10
 ┌────────────────────────┐  rsync   ┌───────────────────────────────┐  TFTP   ┌──────────────────────────────┐
 │ rpi-linux (kernel src) │ ───────► │ /srv/rpi4/linux/custom/{tftp,rootfs}│ ──────► │ ROM → EEPROM → start4.elf    │
 │ cross compiler (arm64) │ pull-    │ /srv/rpi4/linux/prebuilt/...        │  NFS    │   → U-Boot → Linux kernel    │
 │ out-of-tree modules    │ build.sh │ live TFTP root: /srv/rpi4/tftp│ ◄─────► │   → root fs mounted over NFS │
 └────────────────────────┘          └───────────────▲───────────────┘         └──────────────┬───────────────┘
                                                     │ USB-serial (FT232, /dev/ttyUSB0)       │ UART pins 8 / 10
                                                     └────────────────────────────────────────┘
```

Everything is driven by one command, `rpi` (see [21-scripts](21-scripts.md)); the commands behind it are
all listed in [20-command-reference](20-command-reference.md).

## Start here

| You want to… | Read |
|---|---|
| Do the daily loop (build, deploy, test) right now | [00-quickstart](00-quickstart.md) |
| Understand what is installed where, and why | [01](01-network-and-hosts.md) → [02](02-host-tftp-nfs.md) → [03](03-pi-configuration.md) → [04](04-netboot-bringup.md) |
| Fix something that broke | [19-troubleshooting](19-troubleshooting.md) |
| Look up a command | [20-command-reference](20-command-reference.md) |

## Guides by task

| Task | Guide |
|---|---|
| Write a **kernel driver** (module, char device, platform/DT, GPIO, I²C, in-tree) | [09-writing-drivers](09-writing-drivers.md), walkthrough [08](08-driver-dtb-loop.md) |
| Modify **device-tree files** (base DTB, overlays, parameters, your own nodes) | [10-device-tree](10-device-tree.md) |
| **Modify the kernel** (config, patches, your code in-tree, updating, rollbacks) | [11-kernel-customization](11-kernel-customization.md), build details [05](05-build-and-deploy.md) |
| Use **U-Boot over the TTL adapter** (every method), boot scripts, load files | [12-uboot-serial](12-uboot-serial.md), background [07](07-uboot.md), wiring [06](06-serial-console.md) |
| **Modify and rebuild U-Boot**, add commands, change the boot flow | [13-uboot-modify](13-uboot-modify.md) |
| **EEPROM bootloader (IPL), firmware (`start4.elf`), ROM**: modify and flash | [14-eeprom-ipl-firmware](14-eeprom-ipl-firmware.md) |
| **Flash custom images** (with all your changes) to SD card / SSD / USB | [15-images-and-flashing](15-images-and-flashing.md) |
| Set up **everything from zero** / on **new Pis** | [16-new-setup-and-new-pis](16-new-setup-and-new-pis.md) |
| Use **another server** for TFTP/NFS | [17-other-server](17-other-server.md) |
| **Optimise** boot time, NFS, builds, runtime | [18-optimisation](18-optimisation.md) |
| **Advanced hardware projects** (GPIO, I²C/SPI/CAN, radio, logic analyser, DMA, GPU, bare metal, ESP/Pico, JTAG, unconventional hardware…) | [projects/README](projects/README.md) (15 guides) |
| This laptop's **desktop** (sway/Hyprland, menu, dock, animations) | [22-laptop-desktop](22-laptop-desktop.md), keys for kitty in `../kitty.md` |

## Status legend used in the guides
- ✅ **Verified here**: run on this hardware during setup.
- 🧪 **Written from the documented behaviour, not run here** (flagged where it matters). Try it with a recovery path ready (an SD card with Raspberry Pi OS, and the serial console).

## Project layout
```
embedded/
├── rpi_docs/            this documentation
├── rpi_prog.md          progress tracker
├── rpi4-setup/          all scripts (+ examples/, kernel/ config fragments, u-boot/ config)
├── desktop/             backup of the laptop desktop config + install.sh
├── rpi-linux/           (kernel source: the real copy lives on the build machine)
├── u-boot/              U-Boot source tree (v2026.10), built on the laptop
└── kitty.md             terminal key cheat-sheet
/srv/rpi4/               (on the server) the boot trees: tftp/ prebuilt/ custom/ downloads/
```

## Conventions
- Laptop = the **server** (`192.168.0.5`). Build machine = `ssh build` (`192.168.0.8`). Pi = `ssh rpi4` (`192.168.0.10`).
- User on every machine: `tur461`. No passwords are written in these files; use your own.
- `prebuilt` profile = unmodified Raspberry Pi OS kernel (known-good fallback). `custom` = what you change.
