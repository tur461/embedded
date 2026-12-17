# 20 Command reference (everything used in this project)

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


## What/why

This is the exhaustive, grep-friendly command list for the whole project: every shell command
actually run (or clearly documented as the intended command) during setup, development, and
day-to-day use, grouped by task area. Use `Ctrl-F`/your editor's search on a tool name (`dtc`,
`mkifs`, `xl`, `rsync`) or an error-message fragment to jump straight to the relevant line. For
**which script** to reach for by scenario instead of by raw command, see
[21-scripts.md](21-scripts.md)'s quick picker — that page documents the *scripts* this page's `rpi`/
`rpi-ctl.sh` shortcuts call into.

Legend: ✅ run here · 🧪 not run here. `L$` = on the laptop (server 192.168.0.5), `B$` = on the build machine (`ssh build`), `P$` = on the Pi (`ssh rpi4`, 192.168.0.10).
Short forms through `rpi` are listed in [21](21-scripts.md).

## 1. Network
```bash
L$ nmcli -t -f NAME,TYPE,DEVICE con show --active           # connections ✅
L$ sudo nmcli con mod "<name>" ipv4.method manual ipv4.addresses 192.168.0.5/24 ipv4.gateway 192.168.0.1 ipv4.dns "1.1.1.1 8.8.8.8" ✅
L$ sudo nmcli con up "<name>"                                # apply
L$ ip -4 -br a ; ip route ; ping -c3 192.168.0.10 ; ssh rpi4 true
L$ nmcli dev status ; nmcli dev wifi list ; nmcli dev wifi connect "<ssid>" password "<pw>"
# same on the Pi (Pi OS Trixie uses NetworkManager) and on the build machine (netplan: /etc/netplan/*.yaml; `sudo netplan apply`):
B$ sudo nmcli con mod "<wired>" ipv4.method manual ipv4.addresses 192.168.0.8/24 ipv4.gateway 192.168.0.1 && sudo nmcli con up "<wired>"
```
`~/.ssh/config`:
```
Host rpi4
  HostName 192.168.0.10
  User tur461
Host build
  HostName 192.168.0.8
  User tur461
```
Keys: `ssh-keygen -t ed25519`; `ssh-copy-id rpi4`; `ssh-copy-id build`; remove stale key: `ssh-keygen -R 192.168.0.10`.

## 2. TFTP / NFS server (laptop)
```bash
L$ sudo ./setup-host.sh ✅                                   # install and configure everything
L$ systemctl status tftpd nfs-server --no-pager ; journalctl -u tftpd -f
L$ sudo systemctl restart tftpd nfs-server ; sudo exportfs -ra ; sudo exportfs -v ✅
L$ ss -ulnp | grep ':69 ' ; showmount -e localhost ; rpcinfo -p
L$ sudo tcpdump -ni any 'udp port 69 or port 2049'            # watch the Pi talking
L$ tftp 192.168.0.5 -c get config.txt && cat config.txt       # test TFTP like the Pi does
L$ sudo mount -t nfs -o vers=3 192.168.0.5:/srv/rpi4/linux/custom/rootfs /mnt ; sudo umount /mnt     # test NFS
L$ nfsstat -s
```

## 3. Profiles
```bash
L$ sudo PI_USER=tur461 PI_PASS=… PI_PUBKEY=~/.ssh/id_ed25519.pub ./finalize-profile.sh linux/prebuilt|custom ✅
L$ sudo ./use-profile.sh linux/custom ✅ ; cat /srv/rpi4/tftp/.profile          # = rpi profile linux/custom
L$ sudo PI_USER=… PI_PASS=… ./new-profile.sh lab2 192.168.0.11 --from custom 🧪
L$ cat /srv/rpi4/tftp/{config.txt,cmdline.txt}
L$ sudo ln -sf /dev/null /srv/rpi4/linux/custom/rootfs/etc/systemd/system/userconfig.service ✅       # mask the first-boot wizard
```
Prepare the stock image (one time): see [16](16-new-setup-and-new-pis.md) §A3 (`xz -dk`, `losetup -Pf --show`, `mount`, `rsync -aHAX`).

## 4. Kernel
```bash
L$ rpi build ✅ ; rpi build menuconfig ✅ ; rpi build dtbs ; rpi pull --activate ✅ ; rpi deploy ✅
B$ cd ~/works/embedded/rpi-linux && git log -1 --oneline
B$ make -s ARCH=arm64 savedefconfig && scripts/diffconfig arch/arm64/configs/bcm2711_defconfig defconfig ✅
B$ ls ~/works/embedded/out ; cat ~/works/embedded/out/release
P$ uname -a ; dmesg -T | tail ; journalctl -b -p warning
```
Details: [11](11-kernel-customization.md).

## 5. Modules, device tree, GPIO
```bash
L$ rpi module rpi4-setup/examples/hello --install ✅ ; rpi module rpi4-setup/examples/misc-echo --load ✅
L$ ./build-overlay.sh rpi4-setup/examples/hello/hello-overlay.dts --enable=message=hi,count=3 --apply ✅ ; rpi reboot
P$ lsmod ; modinfo hello ; sudo modprobe hello ; sudo rmmod hello ; sudo insmod /tmp/x.ko param=1 ; dmesg | tail
P$ ls /sys/bus/platform/devices ; ls /sys/class/leds ; echo 1 | sudo tee /sys/class/leds/user-led/brightness ✅
P$ ls /proc/device-tree ; cat /proc/device-tree/model                                              # live DT
P$ pinctrl ; pinctrl get 17 ; pinctrl set 17 op dh ; gpioinfo ; gpiodetect ; gpioset gpiochip0 17=1 ; gpioget gpiochip0 4     # tools installed ✅
L$ dtc -I dtb -O dts -o - /srv/rpi4/linux/custom/tftp/bcm2711-rpi-4-b.dtb | less                    # decompile ✅
L$ dtc -@ -I dts -O dtb -o x.dtbo x-overlay.dts ; fdtoverlay -i base.dtb -o out.dtb x.dtbo ✅
L$ fdtdump x.dtbo ; fdtget base.dtb /soc/gpio@7e200000 compatible ; fdtput -t s out.dtb /chosen bootargs "…"
```
More: [08](08-driver-dtb-loop.md), [09](09-writing-drivers.md), [10](10-device-tree.md).

## 6. Serial and U-Boot
```bash
L$ rpi term ; rpi log 120 boot.log ✅ ; rpi uboot ✅ ; rpi uboot --cmd 'printenv; bdinfo' ✅ ; ./serial.sh send "run netboot" ✅ ; ./serial.sh who
L$ picocom -b 115200 /dev/ttyUSB0 ✅ ; minicom -D /dev/ttyUSB0 -b 115200 ; screen /dev/ttyUSB0 115200
L$ ls -l /dev/ttyUSB* ; groups | grep uucp ; sudo usermod -aG uucp $USER ; dmesg | grep ttyUSB
L$ ./build-uboot.sh ✅ ; ./use-profile.sh linux/custom
U-Boot> printenv ; setenv x y ; run netboot ; boot ; reset ; tftpboot ${loadaddr} file ; fdt addr ${fdt_addr} ; fdt print / ; md.b <addr> 40 ; help
```
L$ rpi baremetal kernel8.bin 20 ✅ ; qemu-system-aarch64 -M raspi4b -kernel kernel8.bin -serial null -serial stdio -display none ✅
Full U-Boot list: [12](12-uboot-serial.md). Hardware-project commands (GPIO, I²C, CAN, SDR…): [projects/README](projects/README.md).

## 7. EEPROM and firmware (on the Pi)
```bash
P$ sudo rpi-eeprom-update ; sudo rpi-eeprom-config ; sudo rpi-eeprom-config --edit 🧪 ; sudo rpi-eeprom-update -a 🧪
P$ vcgencmd bootloader_version ; vcgencmd bootloader_config ; vcgencmd version ; vcgencmd measure_temp ; vcgencmd get_throttled ; vcgencmd get_config int
L$ rpi eeprom 🧪 ; cat rpi4-setup/bootconf.txt
P$ grep -E 'Serial|Revision|Model' /proc/cpuinfo ; cat /proc/device-tree/model
```
[14](14-eeprom-ipl-firmware.md).

## 8. Images
```bash
L$ lsblk -o NAME,SIZE,MODEL,TRAN,MOUNTPOINT ✅
L$ sudo ./make-image.sh -s 2048 ~/rpi.img ✅ ; sudo ./make-image.sh -z out.img ; sudo ./make-image.sh /dev/sdX 🧪
L$ sudo dd if=rpi.img of=/dev/sdX bs=4M status=progress conv=fsync ; sync
L$ xzcat x.img.xz | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync
L$ sudo losetup -Pf --show rpi.img ; sudo fsck.ext4 -fn /dev/loop0p2 ; sudo mount /dev/loop0p2 /mnt ; sudo umount /mnt ; sudo losetup -d /dev/loop0 ✅
L$ sudo parted -s /dev/sdX print ; sudo sfdisk -d /dev/sdX ; blkid /dev/sdX*
```
[15](15-images-and-flashing.md).

## 9. Diagnostics on the Pi
```bash
P$ systemd-analyze ✅ ; systemd-analyze blame ✅ ; systemctl --failed ; journalctl -b ; dmesg -w
P$ findmnt / ; mount | grep nfs ; nfsstat -c ; ip -br a ; ethtool eth0 | grep -i speed ; ss -tlnp
P$ free -m ; df -h ; top ; lscpu ; lsusb ; cat /proc/interrupts ; cat /proc/cmdline
P$ sudo reboot ; sudo poweroff
```

## 10. Laptop desktop
```bash
L$ ~/works/embedded/desktop/install.sh [--hyprland] ; swaymsg reload ; sway -C ; ~/.config/sway/scripts/settings.sh ; hyprctl configerrors
L$ ~/.config/sway/scripts/dock.sh & ; swaync-client -t -sw
```
[22](22-laptop-desktop.md).

## 11. QNX (native + Hypervisor), on the build machine and the Pi
`Q$` = on the QNX shell (native or Hypervisor host IFS, over serial or `telnet`/`ssh` if `io-sock` is up).
```bash
B$ source ~/qnx/sdp/qnx800/qnxsdp-env.sh ✅                   # puts mkifs/qcc/q++ on PATH, sets $QNX_TARGET
B$ cd ~/works/embedded/RPI/rpi4-setup && ./scripts/qnx/build-ifs.sh native ✅                  # -> ifs-rpi4.raw
B$ ./scripts/qnx/build-ifs.sh hypervisor --out /tmp/out ✅                                      # -> ifs-rpi4-hypervisor.raw
B$ ./scripts/qnx/build-hypervisor-guest-ifs.sh guest-1 🧪                                       # -> qnx800-guest-1.ifs
L$ ./rpi-ctl.sh build qnx-native ✅ ; ./rpi-ctl.sh build qnx-hypervisor ✅                        # same two builds, proxied from the host
L$ scp build:~/works/embedded/RPI/rpi4-setup/.../ifs-rpi4.raw /srv/rpi4/qnx/native/tftp/ifs-rpi4-dev.bin ✅   # check existing initramfs= name in config.txt first
L$ sudo ./rpi4-setup/scripts/qnx/deploy-hypervisor-sdboot.sh ~/ifs-rpi4-hypervisor.raw ✅        # stage files for SD-card flash (15)
Q$ mkifs -V ; sloginfo ; pidin ; ifconfig ; slay -f <pid> ; use <cmd>                           # QNX shell basics
Q$ qvm @qnx800-guest-1.qvmconf & ; xl... (n/a on QNX) ; vpctl vp0 peer=... bind=...             # Hypervisor guest launch + peer networking
L$ ./rpi4-setup/scripts/qnx/hypervisor-enable-guest-net.sh 10.77.0.1 qnx-guest-1 p2p ✅ (run ON the QNX host shell, not the laptop)
```
Full narrative, entitlement gotchas, the `-u reg` vs `-u arg` fix, and the guest-networking bug
history: [`../rpi4-setup/docs/04-qnx-native.md`](../rpi4-setup/docs/04-qnx-native.md),
[`../rpi4-setup/docs/06-qnx-hypervisor.md`](../rpi4-setup/docs/06-qnx-hypervisor.md).

## 12. Xen (hypervisor + dom0 + domU guest)
`X$` = on dom0 (the Pi, booted into the `xen/dom0` profile).
```bash
B$ cd ~/works/embedded/RPI/rpi4-setup && ./scripts/xen/build-xen.sh ✅                           # -> $XEN_SRC/xen/xen
B$ ./scripts/xen/build-dom0-kernel.sh ✅ ; ./scripts/xen/build-dom0-kernel.sh menuconfig          # -> ~/works/embedded/out-xen-dom0
B$ ./scripts/xen/build-dom0-dtb.sh base.dtb out-xen-dom0/tftp/kernel8.img dom0.dtb ✅
B$ ./scripts/xen/build-dom0-blob.sh xen out-xen-dom0/tftp/kernel8.img xen-dom0-blob.bin ✅
L$ ./rpi-ctl.sh build xen ✅ ; ./rpi-ctl.sh build xen-dom0-kernel ✅ ; ./rpi-ctl.sh build xen-dom0-dtb ✅ ; ./rpi-ctl.sh build xen-dom0-blob ✅
X$ xl list ✅ ; xl info ; xl dmesg ; xl console guest1 ✅ (Ctrl-] detach) ; xl destroy guest1
X$ sudo ~/works/embedded/RPI/rpi4-setup/scripts/xen/setup-guest-net-and-launch.sh guest1 ✅      # sysctl ip_forward+proxy_arp, then xl create
X$ sysctl net.ipv4.ip_forward net.ipv4.conf.eth0.proxy_arp ✅                                    # verify routed-mode networking is on
```
Full narrative: [`../rpi4-setup/docs/05-xen-dom0.md`](../rpi4-setup/docs/05-xen-dom0.md),
[`../rpi4-setup/docs/09-xen-domu-guest1.md`](../rpi4-setup/docs/09-xen-domu-guest1.md).

## 13. Host-ops across every profile (Linux/QNX/Xen alike)
```bash
L$ ./switch-os.sh list ✅ ; ./switch-os.sh current ✅ ; ./switch-os.sh to qnx/native ✅ ; ./switch-os.sh status ✅ ; ./switch-os.sh logs xen/dom0 -f ✅
L$ ./rpi-ctl.sh info ✅ ; ./rpi-ctl.sh ✅ (interactive menu) ; ROLE=build ./rpi-ctl.sh info ✅ (role override)
L$ ./scripts/common/verify.sh ✅ ; MAX_AGE_S=120 ./scripts/common/verify.sh <serial> ✅
L$ ./scripts/common/log-dashboard.sh ✅ ; ./scripts/common/log-dashboard.sh -f -n 2 ✅
L$ sudo ./scripts/common/backup-profile.sh qnx/native ✅ ; sudo ./scripts/common/backup-profile.sh xen/dom0 --tftp-only ✅
L$ sudo ./scripts/common/restore-profile.sh /srv/rpi4-backups/qnx-native-20261201-120000.tar.gz ✅
L$ ./scripts/common/sync-to-build-machine.sh ✅ (= ./rpi-ctl.sh sync)
```
[`../rpi4-setup/docs/08-switch-helper.md`](../rpi4-setup/docs/08-switch-helper.md),
[`../rpi4-setup/docs/10-control-center.md`](../rpi4-setup/docs/10-control-center.md).

## 14. Custom apps (C++/Rust sysinfo-poller, QNX + Xen dom0)
```bash
B$ cd ~/works/embedded/RPI/rpi4-setup && ./scripts/build-machine/build-custom-apps.sh ✅         # both qnx + linux targets
B$ ./scripts/build-machine/build-custom-apps.sh qnx ✅ ; ./scripts/build-machine/build-custom-apps.sh linux ✅
L$ ./rpi-ctl.sh build apps ✅                                                                    # same, proxied from the host
```
[`../rpi4-setup/docs/07-custom-apps.md`](../rpi4-setup/docs/07-custom-apps.md).
