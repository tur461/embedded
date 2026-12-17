# 13 Modifying and rebuilding U-Boot

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


## What/Why

U-Boot is open source and lives entirely as text files (`netboot.env`, `netboot.config`, `cmd/*.c`) — unlike the
closed firmware in [14-eeprom-ipl-firmware](14-eeprom-ipl-firmware.md), you *can* rebuild it, and because it's
never flashed anywhere (the firmware just loads `u-boot.bin` as a file every boot, see §6), **you genuinely
cannot brick the board by rebuilding it wrong** — worst case you restore a known-good binary. That safety net is
what makes this the lowest-risk place in the whole stack to practice "change something, rebuild, reboot, see what
happens" — perfect for a beginner's first real embedded customization. The three things you'll change here are:
default environment variables (what boots and how), build-time configuration (which commands/features exist),
and C code (new commands, new drivers) — §2 is the map of which file to edit for which goal.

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

## 4. Two more complete worked examples (before/after, copy-paste)

### 4.1 Changing `CONFIG_BOOTDELAY` (make the autoboot countdown longer, or disable it)
**Before** — current `rpi4-setup/u-boot/netboot.config` (the line that sets it):
```
CONFIG_BOOTDELAY=3
```
This is *the* 3 seconds you race against in [12-uboot-serial §3](12-uboot-serial.md). **After** — bump it to 10
seconds while you are actively developing (more comfortable than flooding spaces every reboot), or disable
autoboot entirely for a bring-up bench where you never want it to boot unattended:
```diff
- CONFIG_BOOTDELAY=3
+ CONFIG_BOOTDELAY=10        # or: CONFIG_BOOTDELAY=-1   (never autoboot; stays at the prompt until you type "boot")
```
```bash
$EDITOR rpi4-setup/u-boot/netboot.config      # change the line above
cd rpi4-setup && ./build-uboot.sh
rpi profile linux/custom && rpi reboot
rpi log 20                                    # watch: "Hit any key to stop autoboot:  10" (or no countdown with -1)
```
Verify it took effect without guessing from the boot log:
```bash
ssh build 'grep CONFIG_BOOTDELAY ~/works/embedded/u-boot/.config'
#   CONFIG_BOOTDELAY=10
```
**Do not leave `-1` on anything meant to boot unattended** — with no SD card and no key presses, a Pi with
`CONFIG_BOOTDELAY=-1` sits at `U-Boot>` forever (see [12-uboot-serial §7](12-uboot-serial.md)).

### 4.2 Adding a new persistent environment variable
Say you want a one-word shortcut, `myboot`, that always runs the real `netboot` command but logs a line first —
useful as a template for "I want U-Boot to always do X before booting". **Before**, there is no such variable
(`printenv myboot` fails with `## Error: "myboot" not defined`). **After** — add it to
`rpi4-setup/u-boot/netboot.env` (appended into `board/raspberrypi/rpi/rpi.env` by `build-uboot.sh`, see §1):
```diff
  /* manual fallback: slow/lossy, small blocks help */
  netboot_tftp=setenv tftpblocksize 512; tftpboot ${kernel_comp_addr_r} kernel8.img; if unzip ${kernel_comp_addr_r} ${kernel_addr_r}; then booti ${kernel_addr_r} - ${fdt_addr}; else booti ${kernel_comp_addr_r} - ${fdt_addr}; fi
+
+ /* one-word shortcut: log, then boot normally — handy template for "always do X before booting" */
+ myboot=echo "myboot: about to run netboot"; run netboot
```
```bash
$EDITOR rpi4-setup/u-boot/netboot.env         # add the "myboot=" line shown above
cd rpi4-setup && ./build-uboot.sh
rpi profile linux/custom && rpi reboot
rpi uboot --cmd 'printenv myboot; run myboot'
#   myboot=echo "myboot: about to run netboot"; run netboot
#   myboot: about to run netboot
#   ... (normal netboot output follows)
```
This is exactly the mechanism behind the real `bootos`/`netboot`/`qnxboot`/`xenboot` variables already in
`netboot.env` ([12-uboot-serial §4](12-uboot-serial.md) lists them from `printenv`) — a persistent variable is
just a named, rebuildable shell-like script U-Boot can `run`.

### 4.3 Enabling a new command (`CONFIG_CMD_I2C`)
**Before**: `help` does not list `i2c`, and `i2c md 0 0` fails with `** Unknown command 'i2c' - abort`. **After**,
in `rpi4-setup/u-boot/netboot.config`:
```diff
  CONFIG_CMD_UNZIP=y
  CONFIG_GZIP=y
+ CONFIG_CMD_I2C=y
```
```bash
$EDITOR rpi4-setup/u-boot/netboot.config
cd rpi4-setup && ./build-uboot.sh
# verify the symbol actually landed (a symbol whose Kconfig deps aren't met is silently dropped)
ssh build 'grep CONFIG_CMD_I2C ~/works/embedded/u-boot/.config' || \
  grep CONFIG_CMD_I2C u-boot/.config          # on the laptop if u-boot builds locally
rpi profile linux/custom && rpi reboot
rpi uboot --cmd 'help i2c; i2c bus'
```
If the `grep` comes back empty after the build, the symbol has an unmet `depends on` in `cmd/Kconfig` — open
`make menuconfig` (§2), search for it with `/`, and read what it depends on (usually a bus driver config like
`CONFIG_DM_I2C` that also needs enabling).

## 5. Updating U-Boot to a newer release
```bash
cd ~/works/embedded/u-boot && git fetch --tags && git tag -l 'v202*' | tail
git stash; git checkout v2026.xx; git stash pop      # or re-apply your patch
cd ../rpi4-setup && ./build-uboot.sh
```
If it fails: `make mrproper` first. If a Kconfig symbol in `netboot.config` was renamed you will see "unknown symbol" warnings; fix the name.

## 6. Safety net: you cannot brick this
U-Boot is not flashed anywhere: the firmware loads `u-boot.bin` from the TFTP root (`kernel=u-boot.bin` in `config.txt`).
Broken build, no output on the UART?
```bash
sudoedit /srv/rpi4/tftp/config.txt        # remove or comment: kernel=u-boot.bin   and   initramfs kernel8.img 0x2000000
# add: kernel=kernel8.img   (the firmware boots Linux directly; the kernel is a gzip Image: use the uncompressed one: gunzip -k kernel8.img)
```
or simply `rpi profile linux/prebuilt` (the prebuilt tree has a known-good `u-boot.bin` only if you rebuilt from good source; keep a copy: `cp /srv/rpi4/linux/custom/tftp/u-boot.bin ~/works/embedded/u-boot-good.bin`).

## 7. Debugging U-Boot
* Console output is the UART (`rpi log`).
* Enable `CONFIG_LOG=y CONFIG_LOGLEVEL=7 CONFIG_LOG_MAX_LEVEL=7` for `log`-based driver messages; `CONFIG_DEBUG_UART` for very early output.
* `printf` in your own code, `md` / `bdinfo` / `dm tree` (driver model) / `dm uclass` at the prompt.

## 8. Problems
| Symptom | Fix |
|---|---|
| `aarch64-linux-gnu-gcc: not found` | Install the cross compiler; the script exports `CROSS_COMPILE=aarch64-linux-gnu-` |
| Host tool errors about `ENGINE_*` / OpenSSL | Already handled: `TOOLS_FIT_SIGNATURE`, `TOOLS_LIBCRYPTO`, `TOOLS_KWBIMAGE` are off in `netboot.config` ✅ |
| `swig`/`pyelftools` errors | `sudo pacman -S swig python-setuptools python-pyelftools` |
| Edit in `menuconfig` vanished | The script re-creates `.config`; put it in `netboot.config` |
| New env variable has no effect | Check `printenv`; `rpi.env` syntax: one `name=value` per line, comments `/* */` |
| Pi hangs right after firmware | New `u-boot.bin` broken: restore the good copy (section 5) |
