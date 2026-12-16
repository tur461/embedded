# 13 Modifying and rebuilding U-Boot

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


Source: `~/works/embedded/u-boot` (tag v2026.10), built **on the laptop** (small, ~1 min) with `rpi4-setup/build-uboot.sh`.
Using the prompt: [12-uboot-serial](12-uboot-serial.md). Where it sits in the boot: [07-uboot](07-uboot.md).

## 1. Rebuild (the normal loop)
```bash
cd ~/works/embedded/rpi4-setup
./build-uboot.sh            # defconfig + netboot.config fragment + netboot.env appended to rpi.env, then make
rpi profile linux/custom          # re-sync the live TFTP root (u-boot.bin is installed into both profiles)
rpi reboot                  # watch with: rpi log 60
```
Prerequisite: `aarch64-linux-gnu-gcc` (Arch: `sudo pacman -S aarch64-linux-gnu-gcc`), `dtc`, `bison`, `flex`, `swig`, `python-setuptools`, `openssl`.

What the script does:
1. `git checkout` of `board/raspberrypi/rpi/rpi.env` then appends `u-boot/netboot.env` (so edits are never accumulated twice).
2. `make rpi_4_defconfig`, merges `u-boot/netboot.config`, `olddefconfig`.
3. Builds, installs `u-boot.bin` to `/srv/rpi4/linux/{prebuilt,custom}/tftp/`.

## 2. Where to make which change
| Goal | Edit | Notes |
|---|---|---|
| Default env var (IPs, bootcmd, scripts) | `u-boot/netboot.env` | C-comment syntax; later lines override earlier ones |
| Enable/disable a command or feature | `u-boot/netboot.config` | e.g. `CONFIG_CMD_I2C=y`, `CONFIG_BOOTDELAY=-1` |
| Interactive config | `cd ../u-boot && make menuconfig` | Then `./scripts/diffconfig` against defconfig to copy into the fragment (menuconfig edits are lost by the next `build-uboot.sh` otherwise) |
| New command / driver | `cmd/*.c`, `drivers/...` | section 3 |
| Board device tree | `arch/arm/dts/bcm2711-rpi-4-b.dts` (U-Boot uses the firmware's DTB at runtime, so rarely needed) |

Examples for `netboot.config`: `CONFIG_BOOTDELAY=5`, `CONFIG_CMD_I2C=y`, `CONFIG_CMD_SF=y`, `CONFIG_CMD_NFS=y`, `CONFIG_CMD_MEMTEST=y`, `CONFIG_CMD_BOOTMENU=y`.
Check the symbol's name/dependencies with `make menuconfig` then `/` search; a symbol whose dependencies are not met is silently dropped, so verify with `grep CONFIG_CMD_I2C .config` after the build.

## 3. Adding your own command (`hello` for U-Boot)
`cmd/myhello.c`:
```c
// SPDX-License-Identifier: GPL-2.0+
#include <command.h>
#include <vsprintf.h>

static int do_myhello(struct cmd_tbl *cmdtp, int flag, int argc, char *const argv[])
{
	printf("hello from my command, %d arg(s)\n", argc - 1);
	return CMD_RET_SUCCESS;
}

U_BOOT_CMD(myhello, 4, 0, do_myhello, "print a greeting", "[args]\n  - demo command");
```
`cmd/Kconfig` (copy the layout of a neighbour, e.g. under `menu "Misc commands"`):
```
config CMD_MYHELLO
	bool "myhello"
	help
	  Demo command.
```
`cmd/Makefile`: `obj-$(CONFIG_CMD_MYHELLO) += myhello.o`
`u-boot/netboot.config`: `CONFIG_CMD_MYHELLO=y`. Rebuild, reboot, at the prompt `myhello a b`.
Keep your changes as a git patch: `cd ../u-boot && git add -A && git diff --cached > ../rpi4-setup/u-boot/my-changes.patch` (and `git apply` after a version update).

## 4. Updating U-Boot to a newer release
```bash
cd ~/works/embedded/u-boot && git fetch --tags && git tag -l 'v202*' | tail
git stash; git checkout v2026.xx; git stash pop      # or re-apply your patch
cd ../rpi4-setup && ./build-uboot.sh
```
If it fails: `make mrproper` first. If a Kconfig symbol in `netboot.config` was renamed you will see "unknown symbol" warnings; fix the name.

## 5. Safety net: you cannot brick this
U-Boot is not flashed anywhere: the firmware loads `u-boot.bin` from the TFTP root (`kernel=u-boot.bin` in `config.txt`).
Broken build, no output on the UART?
```bash
sudoedit /srv/rpi4/tftp/config.txt        # remove or comment: kernel=u-boot.bin   and   initramfs kernel8.img 0x2000000
# add: kernel=kernel8.img   (the firmware boots Linux directly; the kernel is a gzip Image: use the uncompressed one: gunzip -k kernel8.img)
```
or simply `rpi profile linux/prebuilt` (the prebuilt tree has a known-good `u-boot.bin` only if you rebuilt from good source; keep a copy: `cp /srv/rpi4/linux/custom/tftp/u-boot.bin ~/works/embedded/u-boot-good.bin`).

## 6. Debugging U-Boot
* Console output is the UART (`rpi log`).
* Enable `CONFIG_LOG=y CONFIG_LOGLEVEL=7 CONFIG_LOG_MAX_LEVEL=7` for `log`-based driver messages; `CONFIG_DEBUG_UART` for very early output.
* `printf` in your own code, `md` / `bdinfo` / `dm tree` (driver model) / `dm uclass` at the prompt.

## 7. Problems
| Symptom | Fix |
|---|---|
| `aarch64-linux-gnu-gcc: not found` | Install the cross compiler; the script exports `CROSS_COMPILE=aarch64-linux-gnu-` |
| Host tool errors about `ENGINE_*` / OpenSSL | Already handled: `TOOLS_FIT_SIGNATURE`, `TOOLS_LIBCRYPTO`, `TOOLS_KWBIMAGE` are off in `netboot.config` ✅ |
| `swig`/`pyelftools` errors | `sudo pacman -S swig python-setuptools python-pyelftools` |
| Edit in `menuconfig` vanished | The script re-creates `.config`; put it in `netboot.config` |
| New env variable has no effect | Check `printenv`; `rpi.env` syntax: one `name=value` per line, comments `/* */` |
| Pi hangs right after firmware | New `u-boot.bin` broken: restore the good copy (section 5) |
