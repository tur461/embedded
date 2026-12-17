# 09 Writing your own drivers

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


## What/Why

A Linux driver is just code that the kernel calls at the right moments — when a device shows up
(`probe()`), when a user reads/writes a file under `/dev` or `/sys`, when an interrupt fires, when the device
goes away (`remove()`). What makes embedded Linux different from, say, a PC: on a PC the kernel usually
*discovers* hardware (PCI/USB enumeration tells it what's there). On a board like the Pi 4, most on-SoC
peripherals (GPIO, I²C, SPI, PWM registers...) are **not self-describing** — the kernel has to be told they
exist, at what register address, on what IRQ. That's exactly what the **device tree** is for
([10-device-tree](10-device-tree.md)): a data file describing hardware, so the same generic driver code can run
on different boards just by changing the `.dtb`/overlay. If you've never written a driver before: start with the
mental model in §1, then the single worked example in §3 before trying any of the recipes in §4 — every one of
them follows the same "DT node ↔ `compatible` string ↔ `probe()`" shape.

Examples live in `rpi4-setup/examples/` and were all built and run on this Pi (kernel `6.18.66-rpi-custom+`):

| Example | Shows | Status |
|---|---|---|
| `hello/` | platform driver bound to a DT node (`compatible = "tur461,hello"`), DT properties, overlay with parameters | ✅ |
| `misc-echo/` | character device `/dev/echo0`, `read`/`write`, locking, a runtime module parameter | ✅ |
| `my-led-overlay/` | LED on a GPIO with **no C code** (generic `gpio-leds` driver) via an overlay | ✅ (node + sysfs entry verified; no LED wired) |

## 1. The mental model

```
config.txt dtoverlay=hello  ──►  firmware merges overlay into the DTB  ──►  kernel creates a platform device
                                                                            for node "hello"
module hello.ko  (platform_driver, of_match_table: "tur461,hello")  ──►  match  ──►  probe(pdev)
```
- A **module** is code loaded at runtime (`insmod`/`modprobe`). Built-in (`=y`) code is part of `kernel8.img`.
- A **platform driver** binds to a device described in the device tree by its `compatible` string. `probe()` runs on
  match; `remove()` on unbind/unload. All hardware setup belongs in `probe()` (use `devm_*` helpers so cleanup is automatic).
- A module with **no matching device** (like `misc-echo`) just loads; nothing binds. It must be loaded by hand or listed
  in `/etc/modules-load.d/`. A module that matches a DT node is **auto-loaded** at boot once it is installed
  with `depmod` (`rpi module --install`).

## 2. The workflow

```bash
cp -r ~/works/embedded/rpi4-setup/examples/misc-echo ~/works/embedded/mydrv && cd ~/works/embedded/mydrv
# rename the files and obj-m line in Makefile (obj-m += mydrv.o; mydrv-objs := a.o b.o for several files)
rpi module . --load          # build on the build machine, scp the .ko to the Pi, rmmod + insmod, print dmesg
```
`build-module.sh` flags: `--push` (copy to `/tmp` on the Pi), `--load` (push + reload), `--install` (install into the
custom NFS root under `/lib/modules/<release>/extra` and run `depmod`, so `modprobe` and autoload work).

By hand, on the Pi:
```bash
sudo insmod /tmp/mydrv.ko            # load a file          sudo rmmod mydrv          # unload
sudo modprobe mydrv                  # load by name (after --install)        modinfo mydrv   # parameters, vermagic
lsmod | grep mydrv                   # loaded?               dmesg | tail -20          # kernel log
ls /sys/module/mydrv/parameters      # runtime-tunable module parameters
```
Remember `/tmp` on the Pi is cleared at every reboot, and `--install` is how a module survives.

### The Makefile (out-of-tree)
```make
obj-m += mydrv.o
KDIR ?= $(HOME)/works/embedded/rpi-linux      # the SAME tree/config that built the running kernel
all:   ; $(MAKE) -C $(KDIR) ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- M=$(CURDIR) modules
clean: ; $(MAKE) -C $(KDIR) ARCH=arm64 M=$(CURDIR) clean
```
The module only loads if its `vermagic` equals the running kernel's `uname -r` string and config
(`modinfo x.ko | grep vermagic`). Rebuild the kernel → rebuild the modules.

## 3. Anatomy of the platform driver (`hello`)

```c
static int hello_probe(struct platform_device *pdev) {
    const char *msg = "(none)"; u32 count = 1;
    of_property_read_string(pdev->dev.of_node, "message", &msg);
    of_property_read_u32(pdev->dev.of_node, "count", &count);
    ...
}
static void hello_remove(struct platform_device *pdev) { ... }   /* returns void since kernel 6.11 */
static const struct of_device_id hello_of_match[] = { { .compatible = "tur461,hello" }, { } };
MODULE_DEVICE_TABLE(of, hello_of_match);          /* creates the alias that makes modprobe autoload it */
static struct platform_driver hello_driver = { .probe = hello_probe, .remove = hello_remove,
    .driver = { .name = "tur461-hello", .of_match_table = hello_of_match } };
module_platform_driver(hello_driver);              /* generates module_init/exit */
```
The DT side (`hello-overlay.dts`) creates the node; the overlay's `__overrides__` lets `config.txt` change properties:
```
dtoverlay=hello,message=from-config.txt,count=3
```
✅ Verified: three `hello from DT: from-config.txt` lines in `dmesg` at boot.

## 4. Recipes (skeletons; build them on the build machine to compile-check)

All use the 6.18 API (`remove` returns `void` for platform and I²C drivers; I²C `probe` takes only the client).

### 4.1 Character device with `miscdevice` (the `misc-echo` example)
`miscdevice` gives you `/dev/<name>` with one registration call. Use `copy_to_user`/`copy_from_user` (or
`simple_read_from_buffer`) for user memory, protect shared state with a `mutex`, and return `-EFAULT` on a failed copy.
```bash
sudo modprobe misc_echo; echo "hi" > /dev/echo0; cat /dev/echo0         # ✅ works
echo 1 | sudo tee /sys/module/misc_echo/parameters/upper                # ✅ runtime parameter
```

### 4.2 GPIO from a driver (descriptor API, never the legacy numbers)
DT node: `my-dev { compatible = "tur461,blink"; led-gpios = <&gpio 17 0>; };`
```c
#include <linux/gpio/consumer.h>
struct gpio_desc *led;
static int blink_probe(struct platform_device *pdev) {
    led = devm_gpiod_get(&pdev->dev, "led", GPIOD_OUT_LOW);   /* property "led-gpios" */
    if (IS_ERR(led)) return dev_err_probe(&pdev->dev, PTR_ERR(led), "no led gpio\n");
    gpiod_set_value_cansleep(led, 1);
    return 0;
}
```
Inspect from userspace: `gpiodetect; gpioinfo | grep -n GPIO17; pinctrl get 17` (all present on the Pi ✅).

### 4.3 Interrupts and `platform_get_irq`
```c
int irq = platform_get_irq(pdev, 0);                       /* DT: interrupts = <...>; or from a gpio: gpiod_to_irq(led) */
devm_request_threaded_irq(&pdev->dev, irq, NULL, my_thread_fn, IRQF_ONESHOT | IRQF_TRIGGER_FALLING,
                          dev_name(&pdev->dev), priv);
```
Use the threaded handler when you need to sleep (I²C/SPI access). Watch with `cat /proc/interrupts`.

### 4.4 I²C client driver (sensor on the I²C bus)
Enable the bus (`dtparam=i2c_arm=on` in `config.txt`), add the device as a child of the bus in an overlay:
```
fragment@0 { target = <&i2c1>; __overlay__ { #address-cells = <1>; #size-cells = <0>; status = "okay";
    mysensor@48 { compatible = "tur461,mysensor"; reg = <0x48>; }; }; };
```
```c
#include <linux/i2c.h>
static int my_probe(struct i2c_client *c) { int v = i2c_smbus_read_byte_data(c, 0x00); ... return 0; }
static void my_remove(struct i2c_client *c) { }
static const struct of_device_id my_of[] = { { .compatible = "tur461,mysensor" }, { } };
static struct i2c_driver my_drv = { .driver = { .name = "mysensor", .of_match_table = my_of },
                                    .probe = my_probe, .remove = my_remove };
module_i2c_driver(my_drv);
```
Probe the bus first from userspace: `i2cdetect -y 1` (install `i2c-tools`). Wiring: SDA = pin 3, SCL = pin 5, 3.3 V logic.

### 4.5 SPI device driver
Same shape with `struct spi_driver`, `module_spi_driver`, `spi_sync_transfer()`; overlay child of `&spi0` with `reg = <0>` and
`spi-max-frequency = <1000000>;`. Enable the bus with `dtparam=spi=on`.

### 4.6 A sysfs attribute (simple control/readout files)
```c
static ssize_t speed_show(struct device *d, struct device_attribute *a, char *buf) { return sysfs_emit(buf, "%u\n", speed); }
static ssize_t speed_store(struct device *d, struct device_attribute *a, const char *buf, size_t n)
{ return kstrtouint(buf, 0, &speed) ?: n; }
static DEVICE_ATTR_RW(speed);                 /* then: device_create_file / ATTRIBUTE_GROUPS in .driver.dev_groups */
```

### 4.7 Memory-mapped registers
```c
void __iomem *base = devm_platform_ioremap_resource(pdev, 0);     /* DT: reg = <0x0 0xfe200000 0x0 0x100>; */
u32 v = readl(base + 0x04); writel(v | BIT(3), base + 0x04);
```
Peripheral base on the Pi 4 is `0xfe000000` (ARM view). Do not poke registers owned by an existing driver.

## 5. Putting a driver *into* the kernel (in-tree, built-in or module)
1. Put `mydrv.c` in e.g. `drivers/misc/` of `~/works/embedded/rpi-linux` (on the build machine).
2. `drivers/misc/Kconfig`: add
   ```
   config MYDRV
   	tristate "My Pi 4 driver"
   	depends on OF
   	help
   	  Example driver.
   ```
3. `drivers/misc/Makefile`: `obj-$(CONFIG_MYDRV) += mydrv.o`
4. Enable it: `rpi build menuconfig` (Device Drivers → Misc devices), or a fragment `CONFIG_MYDRV=y` (see
   [11-kernel-customization](11-kernel-customization.md)). `=m` ships as a module, `=y` is built into `kernel8.img`.
5. `rpi deploy` (build, pull, activate, reboot).
Built-in drivers print their `probe` messages in the very first boot log (visible with `rpi log`), which is the way
to debug early boot code.

## 6. Debugging
| Need | How |
|---|---|
| Messages | `dev_info/dev_err/dev_dbg(&pdev->dev, ...)`; read with `dmesg -w` (follow) or the serial console |
| Turn on `dev_dbg` at runtime | needs `CONFIG_DYNAMIC_DEBUG`: `echo 'module mydrv +p' \| sudo tee /sys/kernel/debug/dynamic_debug/control`. Add the fragment `kernel/10-debug.config` first if the control file is missing |
| Why did `probe` not run? | `ls /sys/bus/platform/devices \| grep hello`; `cat /sys/bus/platform/devices/hello/uevent`; `ls /sys/bus/platform/drivers/tur461-hello`; compatible strings must match the DT exactly |
| Deferred probe | `cat /sys/kernel/debug/devices_deferred` (waiting for a clock/regulator/GPIO provider) |
| Function tracing | `/sys/kernel/tracing/` (`echo function_graph > current_tracer`) with `10-debug.config` |
| Oops / panic | Read it on the serial console. Decode on the build machine: `scripts/decode_stacktrace.sh vmlinux < oops.txt` (needs `CONFIG_DEBUG_INFO`) |
| Memory/behaviour bugs | `CONFIG_KASAN`, `CONFIG_DEBUG_ATOMIC_SLEEP`, `CONFIG_PROVE_LOCKING` in a fragment (slow, only when hunting) |

## 7. Common errors
| Message | Cause / fix |
|---|---|
| `insmod: Invalid module format` / `Exec format error` | `vermagic` differs from the running kernel. Rebuild against the tree that produced the running kernel; check `uname -r` vs `modinfo` |
| `Unknown symbol in module` | Needs another module/export (`modprobe` it first) or `EXPORT_SYMBOL_GPL`/license mismatch: your module must be `MODULE_LICENSE("GPL")` to use GPL-only symbols |
| `Operation not permitted` / `Required key not available` | Run as root; module signature enforcement if enabled |
| `insmod: File exists` | Already loaded: `rmmod` first |
| `rmmod: Module is in use` | An open file descriptor or a bound device; `lsmod` shows the user count; unbind via `/sys/bus/platform/drivers/<drv>/unbind` |
| `make: Clock skew detected` | Build-machine clock differs from file times. Harmless but fix with `sudo timedatectl set-ntp true` |
| Nothing in `dmesg` after load | `compatible` mismatch or the overlay is not applied: `ls /proc/device-tree \| grep <node>` |
| `taints kernel` | Normal for out-of-tree modules |
