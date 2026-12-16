# 20 Command reference (everything used in this project)

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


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
