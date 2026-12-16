# 16 Setting up from zero, and adding more Pis

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


## A. Everything from scratch (new laptop/server + one Pi)
Assumes the project directory `~/works/embedded` (copy the whole `rpi4-setup/` folder there) and the Pi on the same switch/router as the server.
Time: about 1 h plus the first kernel build (~30–60 min on a fast machine).

### 1. Server network: fixed IP
```bash
nmcli con show                                           # find the connection name
sudo nmcli con mod "<name>" ipv4.method manual ipv4.addresses 192.168.0.5/24 ipv4.gateway 192.168.0.1 ipv4.dns 1.1.1.1
sudo nmcli con up "<name>"
```
(Other subnet? Pass `PI_IP`, `SUBNET`, `SERVER_IP` to the scripts, change `u-boot/netboot.env`, `bootconf.txt`.) Details: [01](01-network-and-hosts.md).

### 2. TFTP + NFS server
```bash
cd ~/works/embedded/rpi4-setup
sudo ./setup-host.sh              # installs nfs-utils + tftp-hpa, creates /srv/rpi4, exports, enables services
rpi status                        # or: systemctl status nfs-server tftpd.socket
```
✅ on Arch. Debian/Ubuntu and Fedora branches exist but are untested. Manual steps: [02](02-host-tftp-nfs.md); other servers: [17](17-other-server.md).

### 3. Prepare the stock image once (the `prebuilt` profile)
```bash
mkdir -p /srv/rpi4/downloads && cd /srv/rpi4/downloads
curl -LO https://downloads.raspberrypi.com/raspios_lite_arm64/images/<dir>/<file>.img.xz     # pick the newest at raspberrypi.com/software/operating-systems
xz -dk <file>.img.xz
sudo losetup -Pf --show <file>.img       # prints /dev/loopN
sudo mkdir -p /srv/rpi4/linux/prebuilt/{tftp,rootfs} /mnt/p1 /mnt/p2
sudo mount /dev/loopNp2 /mnt/p2 && sudo mount /dev/loopNp1 /mnt/p1
sudo rsync -aHAX /mnt/p2/ /srv/rpi4/linux/prebuilt/rootfs/
sudo rsync -a   /mnt/p1/ /srv/rpi4/linux/prebuilt/tftp/
sudo umount /mnt/p1 /mnt/p2 && sudo losetup -d /dev/loopN
```
Then make it network-bootable (sets NFS root, SSH key, user, hostname, fstab, masks first-boot wizard):
```bash
sudo PI_USER=tur461 PI_PASS='<password>' PI_PUBKEY=~/.ssh/id_ed25519.pub ./finalize-profile.sh linux/prebuilt
sudo cp -a /srv/rpi4/linux/prebuilt /srv/rpi4/linux/custom        # your editable copy (keep prebuilt as the pristine reference)
sudo PI_USER=tur461 PI_PASS='<password>' PI_PUBKEY=~/.ssh/id_ed25519.pub ./finalize-profile.sh linux/custom
```
If you do not have an SSH key: `ssh-keygen -t ed25519`.

### 4. U-Boot
```bash
git clone --depth 1 --branch v2026.10 https://source.denx.de/u-boot/u-boot.git ~/works/embedded/u-boot
./build-uboot.sh                  # → u-boot.bin into both profiles    (needs aarch64-linux-gnu-gcc, see 13)
sudo ./use-profile.sh linux/custom      # copy the profile into the live TFTP root
```

### 5. Pi EEPROM (one time, needs the Pi to boot something once)
The Pi must first boot a normal SD card (Raspberry Pi OS Lite, written with Imager) to apply the EEPROM config:
```bash
rpi eeprom                         # (on the Pi side: sudo rpi-eeprom-config --apply bootconf.txt; reboot)
```
or put the bootloader config on an SD with Imager (**Misc utility images → Bootloader → Network Boot**, which sets `BOOT_ORDER=0xf21`), then remove the card. Details: [14](14-eeprom-ipl-firmware.md).
Result: no SD card → the Pi asks TFTP `192.168.0.5`.

### 6. Serial adapter (optional but recommended)
Wire RX→pin 8, TX→pin 10, GND→pin 6 ([12](12-uboot-serial.md)). `sudo usermod -aG uucp $USER`, log in again. Test: `rpi term`.

### 7. First network boot
Remove the SD card, power the Pi, watch `rpi log 120`. After ~30–60 s `ssh tur461@192.168.0.10` (or `rpi ssh`). Expected: U-Boot banner, `Starting kernel`, login prompt.
If nothing happens: [19](19-troubleshooting.md) (section "Boot").

### 8. Build machine and your own kernel
Any Ubuntu/Debian x86 host with SSH. Add to `~/.ssh/config`:
```
Host build
  HostName 192.168.0.8
  User tur461
```
```bash
ssh-copy-id build
scp setup-build-machine.sh build-kernel.sh build:/tmp/ && ssh -t build bash /tmp/setup-build-machine.sh     # packages, kernel clone (branch must match the running series: uname -r on the Pi)
./setup-build-machine.sh          # (alternative: run locally on the build machine if you checked the repo out there)
rpi build                         # build + (first time ~40 min)
rpi pull --activate               # fetch into /srv/rpi4/linux/custom, copy boot files, depmod, switch live TFTP root
rpi reboot
```
✅ done this way here (build machine: Ubuntu, `ssh build`). Without a build machine you can build on the laptop with the same script (`ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-`).

### 9. Verify
```bash
ssh rpi4 'uname -r; findmnt /; cat /proc/device-tree/model; vcgencmd measure_temp'
```
Expect `6.18.xx-rpi-custom+`, an `nfs` root from `192.168.0.5:/srv/rpi4/linux/custom/rootfs`, `Raspberry Pi 4 Model B`.

## B. Adding another Pi to the same server
Each Pi needs its own **rootfs** (writable state, hostname, IP) but can share the kernel/boot files.
### 1. Find the Pi's serial (for the per-Pi TFTP directory)
```bash
ssh rpi4 "grep Serial /proc/cpuinfo"            # e.g. 1000000077f6b9a2  → use the last 8 hex: 77f6b9a2
```
### 2. EEPROM: per-serial TFTP directory
In that Pi's `bootconf.txt`: `TFTP_PREFIX=1` (and `TFTP_IP=<server>`), apply ([14](14-eeprom-ipl-firmware.md)).
The firmware then asks the server for `<serial8>/start4.elf`, `<serial8>/config.txt`, …
### 3. Clone a profile
```bash
sudo PI_USER=tur461 PI_PASS='<pw>' PI_PUBKEY=~/.ssh/id_ed25519.pub ./new-profile.sh lab2 192.168.0.11 --from custom --host rpi-lab2
sudo ./use-profile.sh lab2 <serial8>           # → /srv/rpi4/tftp/<serial8>/
```
`new-profile.sh` copies the rootfs (several GB), rewrites `cmdline.txt` (nfsroot path, `ip=`), hostname, `/etc/fstab`, adds the NFS export and reloads (`exportfs -ra`). 🧪 (written, not run)
Needs a unique IP; U-Boot's `ipaddr` (in `netboot.env`) is only used by U-Boot itself and does not need to differ, since it uses the firmware's DT bootargs.
Set the Pi's ssh alias in `~/.ssh/config` (`Host rpi-lab2`, `HostName 192.168.0.11`).
### 4. Kernel updates for all profiles
`rpi pull` writes to `custom`. Copy to another profile: `sudo rsync -a /srv/rpi4/linux/custom/tftp/ /srv/rpi4/lab2/tftp/` and the matching `rootfs/lib/modules/<release>` directory, then `use-profile.sh lab2 <serial8>`.
Save disk space with a shared read-only base plus overlayfs, or a single NFS root for several identical Pis (not writable-safe) 🧪.

## C. A Pi without network boot (stand-alone)
`rpi image` and flash ([15](15-images-and-flashing.md)). The EEPROM may stay in default.

## D. Checklist
- [ ] Server IP fixed, `rpi status` all green
- [ ] `/srv/rpi4/linux/{prebuilt,custom}` finalized, `u-boot.bin` in both
- [ ] EEPROM `BOOT_ORDER` includes network, `TFTP_IP` right
- [ ] UART wired, `rpi term` shows U-Boot
- [ ] Build machine reachable (`ssh build true`)
- [ ] Hello module/overlay loop works ([08](08-driver-dtb-loop.md))
