# 10 Device tree: modify DTBs, write overlays, include your own hardware

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


## 1. What is what
| File | Meaning | Where |
|---|---|---|
| `.dts` | device-tree **source** (text) | kernel tree: `arch/arm/boot/dts/broadcom/bcm2711-rpi-4-b.dts` (`arch/arm64/boot/dts/...` is a link to it) |
| `.dtb` | compiled **base** tree for a board | `/srv/rpi4/<profile>/tftp/bcm2711-rpi-4-b.dtb` |
| `-overlay.dts` / `.dtbo` | **overlay**: a patch merged onto the base tree | kernel tree `arch/arm/boot/dts/overlays/` (source), `tftp/overlays/` (compiled) |
| `config.txt` lines `dtoverlay=`, `dtparam=` | which overlays/parameters the **firmware** applies | `/srv/rpi4/<profile>/tftp/config.txt` |

Flow at boot: the firmware (`start4.elf`) loads `bcm2711-rpi-4-b.dtb`, applies every `dtparam=`/`dtoverlay=` from `config.txt`,
patches in the memory size, MAC, `cmdline.txt` and hands the merged tree to the next stage. With U-Boot in between,
U-Boot passes **that firmware-merged tree** on to the kernel (`fdt_addr` in `printenv`), so overlays work the same either way. ✅

## 2. Look at the live device tree (on the Pi)
```bash
ls /proc/device-tree                                   # top-level nodes (overlay nodes appear here ✅)
cat /proc/device-tree/hello/message; echo              # a string property
dtc -I fs -O dts -@ /proc/device-tree > /tmp/live.dts  # decompile the whole running tree (apt install device-tree-compiler)
dmesg | grep -iE "OF:|overlay|dt"                      # kernel-side parse problems
cat /sys/firmware/devicetree/base/model                # board model
```
Decompile a file instead: `dtc -I dtb -O dts bcm2711-rpi-4-b.dtb | less`.
Note: `dtoverlay -l` (runtime overlay listing) reports *"Failed to find overlays directory"* on a netbooted Pi because
`/boot/firmware` is not mounted. That does not matter, overlays are applied by the firmware before Linux starts.

## 3. Write an overlay
Skeleton (this is `examples/hello/hello-overlay.dts`, ✅ verified):
```dts
/dts-v1/;
/plugin/;
/ {
	compatible = "brcm,bcm2711";               /* the base board this overlay is for */

	fragment@0 {
		target-path = "/";                      /* or: target = <&i2c1>;  (a label from the base tree) */
		__overlay__ {
			hello_node: hello {                 /* a label lets __overrides__ refer to the node */
				compatible = "tur461,hello";
				message = "overlay works";
				count = <2>;
			};
		};
	};

	__overrides__ {                             /* parameters: dtoverlay=hello,message=hi,count=3 */
		message = <&hello_node>, "message";     /* string property */
		count   = <&hello_node>, "count:0";     /* cell 0 of an integer property */
	};
};
```
Useful targets in the Pi 4 base tree: `&i2c1`, `&spi0`, `&uart0`…`&uart5`, `&gpio`, `&pwm`, `&sdhci`, `&usb`, `&gpu`,
`&soc`. List the labels: `dtc -I dtb -O dts -@ bcm2711-rpi-4-b.dtb | grep -A1 __symbols__ | head`.
Always read the reference of the stock overlays: `arch/arm/boot/dts/overlays/README` and the `*-overlay.dts` files next
to it (copy one that is close to what you want).

**Enable a status = "disabled" device**: target it and set the property:
```dts
fragment@0 { target = <&i2c1>; __overlay__ { status = "okay"; }; };
```
Common base-tree switches have ready-made parameters: `dtparam=i2c_arm=on`, `dtparam=spi=on`, `dtparam=audio=off`.

**Pins**: put the muxing in a `pinctrl` node of the overlay (see `i2c-gpio-overlay.dts`, `gpio-led-overlay.dts` in the kernel
tree for patterns). Check the current pin state: `pinctrl get 17` or `pinctrl` (all pins), `gpioinfo`.

### Compile, install, enable (the fast loop) ✅
```bash
rpi overlay my-overlay.dts --enable=param=1 --apply     # = dtc -@ ... + install + config.txt + use-profile.sh
rpi reboot
```
by hand:
```bash
dtc -@ -I dts -O dtb -o my.dtbo my-overlay.dts           # -@ keeps symbols so the firmware can resolve labels
install -m644 my.dtbo /srv/rpi4/linux/custom/tftp/overlays/my.dtbo
echo 'dtoverlay=my,param=1' | sudo tee -a /srv/rpi4/linux/custom/tftp/config.txt      # under an [all] section
sudo rpi4-setup/use-profile.sh linux/custom                    # copy the profile into the live TFTP root
```
The overlay **name** is the file name without `-overlay`/`.dtbo`. **Do not reuse the name of a stock overlay**
(e.g. `gpio-led`, `i2c-rtc`): the next `pull-build.sh` copies the stock `.dtbo` over yours. Use a prefix (`my-`).

Test the merge **offline** before rebooting (catches missing labels/targets):
```bash
fdtoverlay -i /srv/rpi4/linux/custom/tftp/bcm2711-rpi-4-b.dtb -o /tmp/merged.dtb my.dtbo && echo merge OK
dtc -I dtb -O dts /tmp/merged.dtb | grep -n -B2 -A6 'my-node'
```

### When the firmware rejects an overlay
Add `dtdebug=1` to `config.txt`, reboot, then on the Pi: `sudo vcdbg log msg` (or `sudo dtoverlay -l`). Typical
messages: `overlay 'x' not found` (file name/placement), `failed to apply overlay` (bad target label),
`Unable to find parameter` (typo in `__overrides__`). Remove `dtdebug=1` afterwards.

## 4. Modify the base DTB / add your own hardware permanently
Use this when the change belongs to the board itself (a fixed on-board device, a new default) rather than an optional overlay.
```bash
ssh build
cd ~/works/embedded/rpi-linux
$EDITOR arch/arm/boot/dts/broadcom/bcm2711-rpi-4-b.dts      # or the shared bcm2711-rpi.dtsi / bcm2711.dtsi
exit
rpi build dtbs              # compiles only the device trees (seconds) and ...
rpi build                   # ... the normal build also stages them: out/tftp/bcm2711-rpi-4-b.dtb
rpi pull --activate && rpi reboot
```
Check what changed in the built result: `dtc -I dtb -O dts /srv/rpi4/linux/custom/tftp/bcm2711-rpi-4-b.dtb | grep -n <yourstring>`.

Add **your overlay to the kernel tree** (so it is built with everything else):
1. Put `myhw-overlay.dts` in `arch/arm/boot/dts/overlays/`.
2. Add `myhw.dtbo \` to the `dtbo-$(CONFIG_ARCH_BCM2835) +=` list in `arch/arm/boot/dts/overlays/Makefile` (alphabetical).
3. Document its parameters in `overlays/README` (so `dtoverlay -h myhw` works on a normal Pi OS).
4. `rpi deploy`. Enable it with `dtoverlay=myhw` in the profile's `config.txt`.

Write a **binding** for new driver properties when you intend to upstream or just keep order: `Documentation/devicetree/bindings/…`
and validate with `make dt_binding_check dtbs_check` (needs `pip install dtschema`).

## 5. The DTB that U-Boot uses
On the Pi, U-Boot uses the DTB the firmware prepared (`fdt_addr`), including your overlays. You can inspect and edit it
*in U-Boot* before booting (handy for quick experiments without rebuilding anything):
```
U-Boot> fdt addr ${fdt_addr}
U-Boot> fdt print /chosen                        # bootargs, memory etc.
U-Boot> fdt set /chosen bootargs "console=ttyS0,115200 root=/dev/nfs ... debug"
U-Boot> fdt set /soc/i2c@7e804000 status okay    # enable a node (path from `fdt print /`)
U-Boot> run netboot
```
See [12-uboot-serial](12-uboot-serial.md).

## 6. Problems
| Symptom | Cause / fix |
|---|---|
| Node not in `/proc/device-tree` | Overlay not loaded: file in `tftp/overlays/`? `dtoverlay=` line spelled right and under the right `[section]`? Did you run `use-profile.sh` (the live root is a *copy*)? `dtdebug=1` |
| Node exists, driver does not bind | `compatible` string mismatch, parent bus disabled (`status`), missing `reg`; `ls /sys/bus/*/devices`, check `devices_deferred` |
| `Warning (unit_address_vs_reg)` from `dtc` | A node name has `@addr` but no `reg`: rename the node (`hello@0` → `hello`) or add `reg` |
| `Warning ... Missing property '#gpio-cells'` in `__overrides__` | Harmless; the Pi overlays all produce it |
| Parameter ignored | Not in `__overrides__`; or the property cell index (`"count:0"`) is wrong; strings take no `:n` |
| Two devices fight for a pin | `pinctrl get <n>`, remove the conflicting overlay, or pick another pin |
| Change not visible after reboot | You edited the profile but did not copy it live: `rpi profile linux/custom` |
| Stock overlay replaced your file | Name collision, see section 3 |
