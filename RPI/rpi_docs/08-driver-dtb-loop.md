# Driver and DTB dev loop

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


## What this is, and why it exists

Writing a Linux driver for real hardware is never a one-shot "write it, done" exercise. You write a little code,
build it for **this exact kernel**, put the result on the board, poke it, read `dmesg`, and go back to the editor.
On a netbooted Raspberry Pi 4 that loop runs across **three machines**: the build machine compiles (it has the
cross-compiler and the full kernel source), the laptop serves TFTP/NFS and switches "profiles", and the Pi itself
just boots whatever the laptop is currently serving and runs your code. This doc is the concrete, copy-paste
version of that loop, built around one real worked example: `rpi4-setup/examples/hello/` — a platform driver
(`hello.c`) that is *instantiated* by a device-tree overlay (`hello-overlay.dts`) carrying a `compatible =
"tur461,hello"` node with two tunable properties (`message`, `count`).

If you have never touched kernel drivers or device trees before, read this sentence twice: **the overlay creates
a device node in the tree, the driver's `of_match_table` says "I handle nodes whose `compatible` is this
string", and the kernel's driver core matches the two and calls your `probe()` function.** No overlay → no node →
`probe()` never runs, no matter how correct your driver is. That single fact explains 90% of "my driver doesn't
do anything" confusion, and is why this file covers *both* halves of the loop, not just the C code.

Full driver-writing reference (more skeletons: GPIO, I²C, SPI, interrupts, sysfs) is
[09-writing-drivers](09-writing-drivers.md); device-tree/overlay mechanics in depth are in
[10-device-tree](10-device-tree.md); the underlying kernel build system is in
[05-build-and-deploy](05-build-and-deploy.md) and [11-kernel-customization](11-kernel-customization.md). This
doc is the glue: the *loop*, start to finish, with both halves (driver + overlay) moving together.

## The three machines, one picture

```
 build machine (ssh build)              laptop (this host, 192.168.0.5)         Pi 4 (ssh rpi4, netbooted)
 ~/works/embedded/rpi-linux             /srv/rpi4/linux/custom/{tftp,rootfs}    runs whatever the laptop serves
 cross-compiler, full kernel tree   ──► rsync'd here by pull-build.sh       ──► TFTP (kernel8.img, dtbs,
 compiles hello.ko against it           or scp'd by hand for one module         overlays) + NFS root (modules)
 compiles hello.dtbo with dtc           use-profile.sh makes it "live"          reboot picks it up
```

Two speeds exist and it matters which one you are on:

| You changed | Where it compiles | How it reaches the Pi | Reboot needed? |
|---|---|---|---|
| Driver C code only (`hello.c`) | build machine, `make -C $KDIR M=$PWD modules` | `scp` the `.ko` | **No** — `rmmod`/`insmod` |
| Overlay only (`hello-overlay.dts`) | anywhere with `dtc` (laptop is fine) | `install` into `tftp/overlays/`, `use-profile.sh` | **Yes** — firmware applies overlays only at power-on |
| Kernel config / in-tree code | build machine, `build-kernel.sh` | `pull-build.sh --activate` | **Yes** |

Everything below is these three rows worked out in full, plus the `rpi` wrapper script that shortens them.

## Stage 0: one-time setup

```bash
# on the build machine: a kernel tree must already be built (its Module.symvers/vermagic is what modules link against)
ssh build 'ls ~/works/embedded/rpi-linux/Module.symvers'       # must exist; if not, see 05-build-and-deploy.md
# the example files already live in the repo — copy them somewhere you can edit:
cp -r rpi4-setup/examples/hello ~/works/embedded/mydrv && cd ~/works/embedded/mydrv
ls                                                              # hello.c  Makefile  hello-overlay.dts
```

## Stage 1: the driver half (out-of-tree module, build → push → load, no reboot)

The Makefile is deliberately minimal kbuild glue (`rpi4-setup/examples/hello/Makefile`):
```make
obj-m += hello.o
KDIR ?= $(HOME)/works/embedded/rpi-linux      # the SAME tree/config that built the running kernel
all:
	$(MAKE) -C $(KDIR) ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- M=$(CURDIR) modules
```

**By hand**, three machines, three hops:
```bash
# 1. ship source to the build machine and compile there (needs the cross toolchain + kernel tree)
scp hello.c Makefile build:works/embedded/hello/
ssh build 'cd ~/works/embedded/hello && make'                  # produces hello.ko next to hello.c
# 2. fetch the .ko and push it straight to the Pi (skip the laptop disk if you like: scp build:... rpi4:/tmp/)
scp build:works/embedded/hello/hello.ko .
scp hello.ko rpi4:/tmp/
# 3. load it and read the result
ssh rpi4 'sudo insmod /tmp/hello.ko; dmesg | tail -n 5; sudo rmmod hello'
```

**The same thing, one command**, using `rpi4-setup/build-module.sh` (wrapped by `rpi module`):
```bash
rpi module ~/works/embedded/mydrv --load       # = build-module.sh <dir> --load: rsync source to build,
                                                # make there, rsync .ko back, scp to the Pi, rmmod+insmod, dmesg
```
`--load` implies `--push`; add `--install` instead/also when you want the module to **survive a reboot and be
`modprobe`-able by name** (it copies into the custom NFS rootfs's `/lib/modules/<release>/extra/` and runs
`depmod -b`). Without `--install`, anything in `/tmp` on the Pi — including your pushed `.ko` — is gone at the
next reboot, since `/tmp` is on tmpfs, not the NFS root.

The one rule that bites everyone the first time:
```bash
# the module's vermagic must equal exactly `uname -r` on the Pi, or insmod refuses it
ssh rpi4 'modinfo /tmp/hello.ko | grep vermagic; uname -r'
#   vermagic: 6.18.66-rpi-custom+ SMP preempt mod_unload modversions aarch64
#   6.18.66-rpi-custom+
```
If those two strings differ even by `LOCALVERSION`, rebuild the module against the exact tree that produced the
*running* kernel — see the "Invalid module format" row in the troubleshooting table below.

## Stage 2: the device-tree half (overlay, compile → install → reboot)

The overlay (`rpi4-setup/examples/hello/hello-overlay.dts`) is what makes `hello_probe()` run at all:
```dts
/dts-v1/;
/plugin/;
/ {
	compatible = "brcm,bcm2711";
	fragment@0 {
		target-path = "/";
		__overlay__ {
			hello_node: hello {
				compatible = "tur461,hello";
				message = "overlay works";
				count = <2>;
			};
		};
	};
	/* parameters usable from config.txt: dtoverlay=hello,message=hi,count=3 */
	__overrides__ {
		message = <&hello_node>, "message";
		count   = <&hello_node>, "count:0";
	};
};
```

**By hand**:
```bash
# -@ keeps the phandle/label symbol table so the firmware can resolve `<&hello_node>` style overrides
dtc -@ -I dts -O dtb -o hello.dtbo hello-overlay.dts
sudo install -m644 hello.dtbo /srv/rpi4/linux/custom/tftp/overlays/
# add under an [all] section in the profile's config.txt:
echo 'dtoverlay=hello,message=hi,count=3' | sudo tee -a /srv/rpi4/linux/custom/tftp/config.txt
sudo rpi4-setup/use-profile.sh linux/custom     # copies the whole profile into the LIVE tftp root (it's a copy!)
```
Then **reboot the Pi** (`ssh rpi4 sudo reboot` or `rpi reboot`) and check:
```bash
ssh rpi4 'ls /proc/device-tree | grep hello; cat /proc/device-tree/hello/message; echo'
#   hello
#   hi
ssh rpi4 'dmesg | grep -i hello'
#   hello 0: hello from DT: hi
#   hello 0: hello from DT: hi
#   hello 0: hello from DT: hi         <- three lines because count=3
```
**The same thing, one command**, using `rpi4-setup/build-overlay.sh` (wrapped by `rpi overlay`):
```bash
rpi overlay hello-overlay.dts --enable=message=hi,count=3 --apply
rpi reboot
```
The firmware (`start4.elf`) applies every `dtoverlay=` line in `config.txt` to the base DTB **before** U-Boot or
Linux ever runs, so by the time the kernel starts, the `hello` node is simply part of the tree it is handed — the
kernel's platform-device scan creates a `struct platform_device` for it automatically, which is what your
`of_match_table` then matches against. This is also why overlay changes need a reboot (there is no running
firmware instance to re-apply them to) while a `configfs` overlay — see [10-device-tree §3](10-device-tree.md) —
is one of the few ways to add a node without power-cycling.

## Putting both halves together: the full loop, start to finish

This is the sequence you actually run while developing `hello` (or your own driver) iteratively:

```bash
# 0. one time: get the overlay live so there is something for the driver to bind to
rpi overlay hello-overlay.dts --enable=message=hi,count=3 --apply && rpi reboot

# 1. edit hello.c (add a feature, fix a bug)
$EDITOR rpi4-setup/examples/hello/hello.c

# 2. rebuild + push + reload — no reboot, seconds not minutes
rpi module rpi4-setup/examples/hello --load

# 3. read the result
ssh rpi4 'dmesg | tail -n 10'

# 4. back to step 1. Only touch the overlay (step 0) again if you change properties/compatible strings,
#    and only rebuild the kernel (11-kernel-customization.md) if the change needs new Kconfig/kernel APIs.
```
In practice almost all iteration happens at step 2–3: the overlay is usually stable once it compiles and the node
shows up, and the driver is what you are actually debugging. Keep a second terminal running
`ssh rpi4 'dmesg -w'` (follow mode) so new `dev_info`/`dev_err` lines from each reload appear immediately.

## Quick iteration summary

| Changed | Command | Reboot? |
|---|---|---|
| Driver code | `rpi module <dir> --load` | No — `rmmod`/`insmod` only |
| Overlay source/properties | `rpi overlay <file>.dts --enable=... --apply` | **Yes** |
| Kernel config or in-tree code | `rpi build && rpi pull --activate` ([11](11-kernel-customization.md)) | **Yes** |
| Want the module to survive reboot | add `--install` to `rpi module` | No extra reboot, but `depmod` runs |

## Troubleshooting / common pitfalls

| Symptom | Cause / fix |
|---|---|
| `insmod: Invalid module format` / `Exec format error` | `vermagic` mismatch: rebuild against the exact tree that produced the **running** kernel (`modinfo hello.ko \| grep vermagic` vs `uname -r`) |
| Module loads but `dmesg` shows nothing | The overlay is not applied, or `compatible` strings differ: `ls /proc/device-tree \| grep hello`; if that's empty the driver never had a chance to bind |
| Overlay node present (`/proc/device-tree/hello` exists) but still no `probe()` message | Check `ls /sys/bus/platform/devices \| grep hello` and `ls /sys/bus/platform/drivers/tur461-hello` — if the device exists but isn't under the driver, the module may not be loaded at all (`lsmod \| grep hello`) |
| Edited `hello-overlay.dts` but nothing changed after reboot | You compiled but forgot `use-profile.sh`/`--apply` — the live TFTP root is a **copy** of the profile, not a symlink |
| `finalize-profile.sh` wiped my `dtoverlay=hello` line | It regenerates `config.txt` from the profile template; re-run `rpi overlay ... --enable=... --apply` after any `finalize-profile.sh` |
| Module pushed to `/tmp` on the Pi is gone after reboot | `/tmp` is tmpfs; use `rpi module <dir> --install` so it lands in the NFS rootfs's `/lib/modules/<release>/extra/` |
| Changed `hello.c`'s struct/Kconfig in a way that needs a new kernel API | That's an in-tree change now, not an out-of-tree module — see [11-kernel-customization §3](11-kernel-customization.md) |
| Two different `.dtbo` files, same node name, keep overwriting each other | Overlay **name** (filename minus `-overlay`) collided with a stock overlay; rename yours with a prefix, see [10-device-tree §3](10-device-tree.md) |
