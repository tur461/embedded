# 12 U-Boot over the TTL adapter: every way in, and what to do there

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


## What/Why — "I just want to interrupt U-Boot and check a variable"

U-Boot is the stage between the Pi firmware and Linux. It briefly offers an interactive prompt (`U-Boot>`) during
every single boot, for exactly `bootdelay` seconds (3, in this build), before it runs `bootcmd` and hands off to
Linux. That prompt is the **only** place you can inspect or change boot-time environment variables
(`printenv`/`setenv`), poke memory/GPIO, or load a file manually — and the **only** way in is the serial (UART)
console, never the network (the Pi isn't running Linux yet, so there is no SSH). The shortest possible answer to
"how do I interrupt U-Boot and check a variable" is:
```bash
rpi uboot --cmd 'printenv'      # reboot the Pi in another terminal/session if it isn't already cycling,
                                 # this floods the serial line until the prompt appears, runs the command, prints it
```
Section 3 below covers all the ways to get there (scripted and manual) and what to do once you're in; section 5
is the full recipe book (`printenv`, `setenv`, booting, device-tree edits, and more). Reach for this doc any time
you need to see or change what U-Boot does *before* Linux starts — building/modifying U-Boot itself is
[13-uboot-modify](13-uboot-modify.md); how it fits the overall boot chain is [07-uboot](07-uboot.md).

You reach U-Boot **only over the UART** (or HDMI + USB keyboard),
not over the network. Build/modify it in [13-uboot-modify](13-uboot-modify.md); how it is wired into the boot chain is in [07-uboot](07-uboot.md).

## 1. Hardware
| Adapter (3.3 V FT232) | Pi 4 header | Note |
|---|---|---|
| RX | pin 8 (GPIO14, TXD) | crossed on purpose |
| TX | pin 10 (GPIO15, RXD) | |
| GND | pin 6 (or any GND) | required |
| VCC/5V | **not connected** | the Pi has its own power |

Needs `enable_uart=1` in `config.txt` (already in every profile). Device on the laptop: `/dev/ttyUSB0`; the user is in `uucp`, so no sudo.
Only **one program** may hold the port: `rpi4-setup/serial.sh who` shows who does.

## 2. Terminal programs (pick one) 
| Program | Command | Exit | Installed |
|---|---|---|---|
| picocom ✅ | `picocom -b 115200 /dev/ttyUSB0` (or `rpi term`) | `Ctrl-A Ctrl-X` | yes |
| minicom | `minicom -D /dev/ttyUSB0 -b 115200` (first `minicom -s` → Serial port setup → disable HW flow control) | `Ctrl-A X` | yes |
| screen | `screen /dev/ttyUSB0 115200` | `Ctrl-A K` | yes |
| tio | `tio -b 115200 /dev/ttyUSB0` | `Ctrl-T Q` | `pacman -S tio` |
| raw shell | `stty -F /dev/ttyUSB0 115200 raw -echo -crtscts; cat /dev/ttyUSB0` (read) / `printf 'printenv\r' > /dev/ttyUSB0` (write) | `Ctrl-C` | always |
| scripted ✅ | `rpi uboot --cmd 'printenv; bdinfo'` | n/a | `uboot-interrupt.py` |

Settings are always **115200 8N1, no flow control**. Hardware flow control ON gives a dead terminal.

## 3. Getting to the `U-Boot>` prompt (all methods)
U-Boot prints `Hit any key to stop autoboot:  3` and waits `bootdelay` seconds (3 here).
1. **Manually**: `rpi term`, power-cycle/reset the Pi (`ssh rpi4 sudo reboot`), tap **space** or **Enter** repeatedly until the prompt appears.
2. **Scripted** ✅ (reliable, no timing): `rpi uboot` starts flooding spaces until `U-Boot>` appears and then opens picocom.
   Start it *first*, then reboot the Pi from another terminal (`rpi reboot`) or pull the power.
3. **Non-interactive** ✅: `rpi uboot --cmd 'version; printenv; help'` prints the command output and exits **leaving the Pi at the prompt**.
   Finish with `rpi term` + `run netboot`, or `./serial.sh send "run netboot"` ✅ to continue booting.
4. **HDMI + USB keyboard**: U-Boot's `stdin` includes `usbkbd` and `stdout` includes `vidconsole` (see `printenv`; `preboot` runs `usb start`), so a keyboard
   on the Pi's USB works too. 🧪
5. **Make it stop every time** (dev setting): set `CONFIG_BOOTDELAY` higher, or `-1` (never autoboot) in `u-boot/netboot.config`, rebuild.
   With `-1` the Pi waits at the prompt until you type `boot`/`run netboot`. Do not do that for a headless target.
6. If the countdown already passed you will see Linux booting: just reset and try again. There is no way to enter U-Boot from a running Linux except `reboot`.

A Pi left at the prompt stays there forever (no timeout). `run netboot` or `reset` gets it moving.

### How `rpi uboot` actually catches the prompt (`rpi4-setup/uboot-interrupt.py`)
No timing guesswork is involved — it opens the port raw, then writes a harmless space character in a tight loop
and watches the incoming bytes for the literal string `U-Boot>`, which is why it's safe to start the script
*before* you reboot the board:
```python
fd = open_port(a.port, a.baud)
seen = b""
end = time.time() + a.timeout
while time.time() < end:
    os.write(fd, b" ")                       # a space is harmless at any U-Boot prompt or during the countdown
    seen += read_for(fd, 0.05)
    if b"U-Boot>" in seen[-200:]:
        break
```
With `--cmd 'a; b; c'` it then writes each `;`-separated command followed by `\n` and reads until it sees the
`U-Boot> ` prompt reappear, so output is captured per-command instead of as one undifferentiated blob:
```python
for c in [c.strip() for c in a.cmd.split(";") if c.strip()]:
    os.write(fd, c.encode() + b"\n")
    out = read_for(fd, 20, until=b"U-Boot> ")
    sys.stdout.write(out.decode("latin1").replace("\r", ""))
```
`--then-terminal` (the default when `serial.sh uboot` is called with no args) `exec`s `picocom` afterwards so you
drop straight into an interactive session at the prompt. Only the Python standard library is used — no extra
install needed on the laptop.

## 4. What is in this build (output of `help`, verified ✅)
`bdinfo bind blkcache boot bootd bootefi bootelf bootflow booti bootm bootp bootvx cls cmp coninfo cp crc32 cyclic dfu dhcp dm echo editenv eficonfig efidebug env exit ext2load ext2ls ext4load ext4ls ext4size false fatinfo fatload fatls fatmkdir fatrm fatsize fatwrite fdt fstype fstypes fsuuid go gpio gzwrite help iminfo imxtract itest lcdputs ln load loadb loads loadx loady loop ls lzmadec md mdio mii mkdir mm mmc mmcinfo mv mw net nm panic part pci ping pinmux printenv pxe random reset rm run save saveenv setcurs setenv setexpr showvar size sleep source test tftpboot true unbind unlz4 unzip usb usbboot version`
Anything missing (e.g. `i2c`, `sf`, `nfs`, `ping6`) was not compiled in; enable it with `CONFIG_CMD_*` ([13](13-uboot-modify.md)).
`help <cmd>` explains one command.

Key facts of this build (`printenv`):
```
bootdelay=3          bootcmd=run netboot; bootflow scan -lb      baudrate=115200
ipaddr=192.168.0.10  serverip=192.168.0.5  netmask=255.255.255.0  gatewayip=192.168.0.1
kernel_addr_r=0x00080000   kernel_comp_addr_r=0x02000000   fdt_addr=<set by firmware>   fdt_addr_r=0x05600000
ramdisk_addr_r=0x05700000  scriptaddr=0x05400000            loadaddr=0x1000000
fdtfile=broadcom/bcm2711-rpi-4-b.dtb       stdin=serial,usbkbd     stdout=serial,vidconsole
```

## 5. Recipes

### Look around
```
printenv                    # everything       printenv netboot     # one variable
version                     # U-Boot version + toolchain     bdinfo   # RAM banks, MAC (ethaddr), IP
help; help tftpboot         # commands          coninfo             # console devices
md.b ${fdt_addr} 32         # hex dump 32 bytes at an address
```
### Boot
```
run netboot                 # normal path: firmware already loaded kernel8.img to ${kernel_comp_addr_r}   ✅
boot                        # = run bootcmd (netboot, then `bootflow scan -lb`)
run netboot_tftp            # slow fallback: U-Boot loads kernel8.img itself over TFTP (lossy here)
reset                       # reboot the board
```
### Change what boots, now (not persistent)
```
setenv bootargs "console=ttyS0,115200 root=/dev/nfs nfsroot=192.168.0.5:/srv/rpi4/linux/custom/rootfs,vers=3,tcp rw ip=192.168.0.10::192.168.0.1:255.255.255.0:rpi:eth0:off rootwait debug"
fdt addr ${fdt_addr}; fdt set /chosen bootargs "${bootargs}"      # the kernel reads the cmdline from the DTB's /chosen
run netboot
```
(`cmdline.txt` from the firmware already put a `bootargs` in `/chosen`; `fdt print /chosen` shows it. Editing it here is the fastest way to try kernel parameters.)
`editenv bootcmd` edits a variable interactively. `setenv x` (no value) deletes it.

### Persistence
`saveenv` writes the environment to the boot medium's FAT partition (file `uboot.env`); with **no SD card** (netboot) there is nowhere to write, so it fails.
Persistent changes belong in `rpi4-setup/u-boot/netboot.env` + rebuild, or in a boot script (below).

### Network
```
ping 192.168.0.5                                 # is the server reachable?
dhcp                                             # lease from the router (also sets ipaddr/serverip)
tftpboot ${loadaddr} cmdline.txt; md.b ${loadaddr} 40      # fetch any file from the TFTP root
setenv tftpblocksize 512                         # smaller blocks help on a lossy path
net list                                         # network devices
```
Observed ✅: TFTP *from U-Boot* loses ~1 packet in 12 at the default block size; each loss costs a 5 s stall, hence "firmware loads the kernel" ([07](07-uboot.md), [18](18-optimisation.md)).

### Boot scripts (change behaviour without rebuilding U-Boot)
Write a script, wrap it with `mkimage` (`pacman -S uboot-tools`), put it in the TFTP root, run it:
```bash
cat > /tmp/boot.cmd <<'EOF'
echo "== my script =="
fdt addr ${fdt_addr}
fdt set /chosen bootargs "console=ttyS0,115200 root=/dev/nfs ... rw ip=... rootwait loglevel=7"
run netboot
EOF
mkimage -A arm64 -T script -C none -n 'my boot' -d /tmp/boot.cmd /srv/rpi4/linux/custom/tftp/boot.scr    # then: rpi profile linux/custom
```
```
U-Boot> tftpboot ${scriptaddr} boot.scr; source ${scriptaddr}
```
To run it automatically, make `bootcmd` do that (set in `netboot.env`, rebuild) 🧪.

### Load files over the serial line (no network at all)
Slow (115200 baud ≈ 11 KB/s: a 10 MB kernel takes ~15 min) but works with nothing but the adapter. Install: `sudo pacman -S lrzsz`.
| U-Boot command | Protocol | Laptop side (in picocom: `Ctrl-A Ctrl-S`, then the file name; picocom must be started with the matching `--send-cmd`) |
|---|---|---|
| `loady ${loadaddr}` | YMODEM | `picocom -b 115200 --send-cmd "sz -vv" /dev/ttyUSB0` |
| `loadx ${loadaddr}` | XMODEM | `--send-cmd "sx -vv"` |
| `loadb ${loadaddr}` | Kermit | `--send-cmd "kermit -i -l /dev/ttyUSB0 -b 115200 -s"` (needs `ckermit`) |
| `loads` | S-record text | `cat file.srec > /dev/ttyUSB0` |
Then run it: `booti ${loadaddr} - ${fdt_addr}` (a raw `Image`), or `unzip` first for `Image.gz`. 🧪 (commands exist ✅; transfer not run here).
Raise the speed first for big files: `setenv baudrate 921600` then reconnect the terminal at 921600 (the FT232 supports it; the Pi's mini-UART clock
depends on the core frequency, so test with small data first; if the console turns to garbage reset the Pi).

### Inspect and edit the device tree
```
fdt addr ${fdt_addr}; fdt print /soc/gpio@7e200000 ; fdt list /chosen
fdt set /soc/i2c@7e804000 status okay
fdt mknode / mynode; fdt set /mynode compatible "tur461,test"          # add a node on the fly
```
### Memory, GPIO, hardware pokes
```
mw.l 0xfe200000 0x0 1          # write 32-bit      md.l 0xfe200000 4    # read      mm.l <addr>   # interactive modify
cmp.b a b n                    # compare           cp.b src dst n       # copy      crc32 ${loadaddr} 0x100000
gpio status -a | head          # all GPIO states   gpio set 17 / gpio clear 17 / gpio toggle 17 / gpio input 4
pinmux status -a               # pin multiplexing  pci enum; pci                 # PCIe bus (VL805 USB controller)
```
### USB, SD, filesystems
```
usb start; usb tree            # enumerate USB (also done by `preboot`)         mmc list; mmcinfo   # SD/eMMC
part list mmc 0                # partitions        fatls mmc 0:1       ext4ls usb 0:2   ls usb 0:1
load usb 0:1 ${loadaddr} kernel8.img                   # any filesystem
bootflow scan -lb              # looks for bootable media (SD, USB, PXE, DHCP) and boots  (used after netboot fails)
usbboot ${loadaddr} 0          # boot an image from a USB mass-storage device
pxe get; pxe boot              # network boot via an extlinux config on the server 🧪
```
### Chain-load another image
```
tftpboot ${kernel_addr_r} Image; booti ${kernel_addr_r} - ${fdt_addr}      # uncompressed kernel (slow lossy TFTP)
bootm <addr>                   # legacy uImage/FIT      bootefi <addr>  # EFI application      go <addr>   # bare-metal binary
```

## 6. Capture a boot log and automate
```bash
rpi log 120 boot.log                    # raw capture 120 s (also needs the port to be free)
rpi uboot --cmd 'printenv'              # run commands and print
./serial.sh send "run netboot"          # type a line into the console
```
Use `rpi log` right after `rpi reboot`; it starts within a second and captures U-Boot, kernel and login prompt.

## 7. Problems
| Symptom | Cause / fix |
|---|---|
| Nothing on the serial port | Wrong wires (TX↔RX swapped), no ground, `enable_uart=1` missing, wrong device (`dmesg \| tail` after plugging in), another program holds the port (`serial.sh who`) |
| Garbage characters | Baud mismatch (use 115200), flow control on, or the core clock changed (`core_freq`) |
| `picocom: Permission denied` | Not in `uucp`: `sudo usermod -aG uucp $USER`, log in again |
| Never reach the prompt | You missed the 3 s window: use the scripted method; or `bootdelay` was set to 0 in the build |
| Prompt appears but typing is ignored/doubled | HW flow control enabled in the terminal; local echo on |
| Pi stays at `U-Boot>` after your session | By design. `run netboot` or `reset` |
| `** Unknown command` | Not compiled in. `help` lists what exists; enable `CONFIG_CMD_X` and rebuild |
| `Wrong Image Format for bootm` | Use `booti` for a Linux `Image`, `bootm` for uImage/FIT |
| `TFTP error: 'File not found'` | Path is relative to `/srv/rpi4/tftp`; the live root is a copy: `rpi profile linux/custom` |
| `Retry count exceeded; starting again` / long stalls | Lossy TFTP path; `setenv tftpblocksize 512`, or use the firmware-load trick; try the server on wired Ethernet |
| `saveenv` fails | No writable FAT medium (no SD). See Persistence |
