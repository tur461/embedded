# 01 GPIO and pins

<!-- nav --> 🏠 [Project home](../../../README.md) · 📑 [Docs hub](../README.md) · 📘 [Projects index](README.md)


## 0. What this is, and why

GPIO ("General Purpose Input/Output") is the row of 40 header pins on the Pi that software can drive high/low (output) or read (input), plus a handful of alternate functions (I²C, SPI, UART, PWM, clocks — see guides [02](02-i2c-spi-uart-1wire.md) and [04](04-pwm-clocks-timers-dma.md)) that the same physical pins can be switched into. This is the entry point into *every* hands-on hardware project in this series: blink an LED, read a button, drive a relay, debounce an encoder, or build your own sensor interface. If you have never wired anything to a single-board computer before, start here before any other project file.

**⚠️ Voltage safety — read this first.** The RPi4 GPIO header is **3.3 V logic and is NOT 5 V-tolerant.** Feeding 5 V (or an unpowered/floating 5 V-logic sensor output) into a GPIO pin can permanently damage the SoC. Rules of thumb:
- Always check a new module's **logic** voltage (not just its supply voltage) before wiring it to a GPIO pin — many "5 V" breakout boards have 3.3 V-compatible logic, but not all.
- When in doubt, use a bidirectional logic-level shifter (e.g. a TXS0108E/74LVC245 breakout) between the Pi and anything that might drive 5 V onto a pin.
- A simple resistor divider (e.g. 10 kΩ/20 kΩ) is fine for slow digital *inputs* into the Pi, but will not protect *outputs* driving a 5 V part — use a level shifter or an open-drain/transistor stage there instead.
- Never connect GPIO pins directly to mains voltage or to anything beyond a few mA — GPIO pins are not designed to drive heavy loads; use a relay module or MOSFET driver stage for anything beyond an LED.

**What you need (a basic bench kit):**
| Item | Why |
|---|---|
| Breadboard + jumper wires (M-M, M-F) | wiring without soldering |
| Assorted resistors (220-330 Ω for LEDs, 1-10 kΩ for pull-ups) | current limiting / pull-up-down |
| A few LEDs | the classic first output test |
| Momentary push-buttons | the classic first input test |
| A basic multimeter | verify voltage/continuity before powering anything up — cheap and essential |
| (optional) A 3.3 V-logic relay module, or a small DC motor + NPN transistor/MOSFET + flyback diode | "driving a real load" project |

Controller: BCM2711 GPIO block at `0xfe200000`, 58 lines on `gpiochip0` (also reachable as `gpiochip4` ✅). `gpiochip1` = 8 lines on the VideoCore firmware ("raspberrypi-exp-gpio": power LED, Bluetooth/Wi-Fi power, camera LED…). Pin map: [README §3](README.md).
Your user is in groups `gpio i2c spi` ✅, so no sudo is needed for the tools below.
If your Pi is currently booted into a non-Linux profile (QNX/Xen), these tools will not exist — use `rpi`/`switch-os.sh` to switch to a Linux netboot profile first (see the main infra docs); everything below assumes a Linux userland with libgpiod installed.

## 1. Look at pins (all ✅ on this Pi)
```bash
pinctrl                         # every GPIO: function, pull, level   (0: ip pu | hi // ID_SDA/GPIO0 = input)
pinctrl get 17                  # one pin
pinctrl funcs 18                # the 6 alternate functions of a pin (ALT0..ALT5):
                                #   18, GPIO18, PCM_CLK, SD10, DPI_D14, SPI6_CE0_N, SPI1_CE0_N, PWM0_0
gpiodetect                      # gpiochip0 [pinctrl-bcm2711] (58 lines) · gpiochip1 [raspberrypi-exp-gpio] (8)
gpioinfo -c gpiochip0           # line names, direction, who has claimed it
```
`pinctrl` talks to the hardware directly (needs `/dev/gpiomem`, no root for your group) and can **change** pins: it is the quickest bench tool and it ignores the kernel's ownership, so do not fight a driver with it.
```bash
pinctrl set 26 op dh            # output, drive high     (dl = low)   ✅ read back: 26: op -- pd | hi
pinctrl set 26 ip pu            # input with pull-up (pn none, pd down)
pinctrl set 4 a0                # select ALT0 = GPCLK0 (see guide 04)
pinctrl set 12 a0 pn            # PWM0_0 on GPIO12, no pull
pinctrl -e set 17 ...           # -e: echo the new state
```

## 2. libgpiod (the supported kernel API, v2.2.1 here ✅)
```bash
gpioget -c gpiochip0 4 17                 # read GPIO4, GPIO17           (v2 syntax: -c chip, offsets)
gpioset -c gpiochip0 26=1                 # drive GPIO26 high; releases the pin when the program exits (!)
gpioset -c gpiochip0 -t 500ms,500ms 26=1  # blink at 1 Hz (toggle every 500 ms), runs until Ctrl-C; -t0 = hold
gpiomon -c gpiochip0 -e both -b 5ms 17    # print edges (debounce 5 ms)  ✅ runs; no edge without wiring
gpiomon -c gpiochip0 -e rising --idle-timeout 10s 17
gpiofind GPIO17                           # name → chip/line
```
Important behaviour: with the character-device API an output only lives while the process holds the line. For persistent output use `gpioset --toggle` / a daemon, or `pinctrl set` (hardware state persists), or a kernel `gpio-leds`/`gpio-fan` overlay ([../10](../10-device-tree.md), `my-led-overlay` ✅ in `examples/`).
`/sys/class/gpio` (sysfs) is deprecated; on this kernel it is built (`GPIO_SYSFS=y`) but its numbers are offset (chip base ≠ 0); do not use it for new work.

### Python (libgpiod 2.x ✅ and lgpio ✅ installed)
```python
import gpiod, time
from gpiod.line import Direction, Value, Edge, Bias
CH = "/dev/gpiochip0"

# output (LED on GPIO26 via resistor)
with gpiod.request_lines(CH, consumer="blink",
        config={26: gpiod.LineSettings(direction=Direction.OUTPUT, output_value=Value.INACTIVE)}) as r:
    for _ in range(5):
        r.set_value(26, Value.ACTIVE); time.sleep(0.5)
        r.set_value(26, Value.INACTIVE); time.sleep(0.5)

# button on GPIO17 (to GND), edge events with 10 ms hardware-assisted debounce
from datetime import timedelta
cfg = gpiod.LineSettings(direction=Direction.INPUT, bias=Bias.PULL_UP, edge_detection=Edge.FALLING,
                         debounce_period=timedelta(milliseconds=10))
with gpiod.request_lines(CH, consumer="btn", config={17: cfg}) as r:
    while r.wait_edge_events(timedelta(seconds=30)):
        for e in r.read_edge_events():
            print("pressed at", e.timestamp_ns)            # kernel timestamp: accurate to µs
```
```python
# lgpio (also does PWM, I2C, SPI, serial; used by gpiozero on the Pi 4)
import lgpio, time
h = lgpio.gpiochip_open(0)
lgpio.gpio_claim_output(h, 26, 0)
lgpio.gpio_write(h, 26, 1)
lgpio.tx_pwm(h, 26, 1000, 25)      # software PWM 1 kHz, 25 % (jittery: use hardware PWM, guide 04)
lgpio.gpiochip_close(h)
```
`gpiozero` is the beginner layer on top: `from gpiozero import LED, Button; LED(26).blink(); Button(17).wait_for_press()`.

### C with libgpiod 2
```c
// gcc -O2 blink.c -lgpiod -o blink     (sudo apt install libgpiod-dev)
#include <gpiod.h>
#include <unistd.h>
int main(void) {
    struct gpiod_chip *chip = gpiod_chip_open("/dev/gpiochip0");
    struct gpiod_line_settings *s = gpiod_line_settings_new();
    gpiod_line_settings_set_direction(s, GPIOD_LINE_DIRECTION_OUTPUT);
    struct gpiod_line_config *lc = gpiod_line_config_new();
    unsigned int off = 26;
    gpiod_line_config_add_line_settings(lc, &off, 1, s);
    struct gpiod_request_config *rc = gpiod_request_config_new();
    gpiod_request_config_set_consumer(rc, "blink");
    struct gpiod_line_request *req = gpiod_chip_request_lines(chip, rc, lc);
    for (int i = 0; i < 10; i++) {
        gpiod_line_request_set_value(req, off, i & 1 ? GPIOD_LINE_VALUE_ACTIVE : GPIOD_LINE_VALUE_INACTIVE);
        usleep(500000);
    }
    gpiod_line_request_release(req); gpiod_chip_close(chip);
}
```

## 3. Practical projects
| Project | Parts | Recipe |
|---|---|---|
| LED + button | LED, 330 Ω, button | the Python above; or kernel route: overlay `gpio-key,gpio=17,keycode=28` (button becomes an input event: `evtest`) and `gpio-led` / `my-led,gpio=26` ✅ |
| Safe shutdown button | button GPIO3 to GND | `dtoverlay=gpio-shutdown` (GPIO3 wakes from halt as well) ✅ overlay exists |
| Relay board | 3.3 V-input relay module or ULN2003 + relay | drive the input from a GPIO; **active-low boards**: `Value.INACTIVE` = relay on. Never run mains unless you know how; use low voltage first |
| Pin-state logger | any inputs | `gpiomon -c gpiochip0 -e both 17 18 22 \| ts '%.s' > edges.log` |
| Frequency counter (≤ 100 kHz) | signal source | `gpiomon -c gpiochip0 -e rising -n 100000 17` + timestamps. For more use PPS/timers ([04](04-pwm-clocks-timers-dma.md)) |
| Rotary encoder | KY-040 | overlay `rotary-encoder,pin_a=5,pin_b=6,relative_axis=1` (input events) 🔌 |
| Matrix keypad | 4×4 | `gpio-matrix-keypad` DT binding or `python-evdev`/scan loop with libgpiod |
| Bit-banged protocols | whatever | libgpiod is **too slow** (≈ 10-50 kHz) → `/dev/gpiomem` (next section), DMA (guide 04) or a Pico/PIO (guide 05) |
| Fake GPIO chip for tests | none | `sudo modprobe gpio-mockup gpio_mockup_ranges=-1,8` → `gpiochip2` (module is built ✅ `GPIO_MOCKUP=m`) |

## 4. Speed: how fast can you toggle?
| Method | Typical rate | Note |
|---|---|---|
| shell `pinctrl set` in a loop | < 1 kHz | fork per call |
| libgpiod from Python | ~ 20-40 kHz | syscall per change |
| libgpiod from C | ~ 150-300 kHz | ioctl per change |
| mmap `/dev/gpiomem` register writes (C) | ~ 20-40 MHz | no kernel in the way; jitter from scheduler |
| mmap + `isolcpus` + `SCHED_FIFO` + tight loop | ~ 40 MHz, jitter < 1 µs | dedicated core |
| DMA to GPIO set/clear registers | up to ~ 10-30 MHz continuous, CPU-free | pigpio/`rpi_ws281x`-style, guide 04 |
| PWM/PCM/SPI peripheral | 100s of MHz clock-synchronous | use for periodic patterns |
(Rates are typical community figures on the Pi 4, 🧪 not re-measured here. Measure yours with a logic analyser: [05](05-logic-analyser-and-protocols.md).)

### Direct register access from user space (`/dev/gpiomem`)
`/dev/gpiomem` maps only the GPIO block, root not required (group `gpio` ✅). Registers (BCM2711): `GPFSEL0-5` +0x00, `GPSET0/1` +0x1c/+0x20, `GPCLR0/1` +0x28/+0x2c, `GPLEV0/1` +0x34/+0x38, `GPEDS`, pulls in `GPIO_PUP_PDN_CNTRL_REG0-3` +0xe4..0xf0 (2 bits per pin; 0 none, 1 up, 2 down).
```c
// gcc -O2 fast.c -o fast
#include <fcntl.h>
#include <stdint.h>
#include <sys/mman.h>
int main(void) {
    int fd = open("/dev/gpiomem", O_RDWR | O_SYNC);
    volatile uint32_t *g = mmap(0, 4096, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    g[2] = (g[2] & ~(7u << 18)) | (1u << 18);          // GPFSEL2: GPIO26 (bits 18-20) = output (001)
    for (int i = 0; i < 100000000; i++) { g[0x1c/4] = 1u << 26; g[0x28/4] = 1u << 26; }   // set, clear
    return 0;
}
```
`sudo cset`/`taskset -c 3 chrt -f 90 ./fast` with `isolcpus=3` in `cmdline.txt` gives the stable timing ([04 §7](04-pwm-clocks-timers-dma.md)). The same registers work in bare metal ([10](10-bare-metal.md)) ✅ (reads `GPLEV0`).

## 5. In the kernel (your own driver)
The `examples/hello` + `my-led-overlay` ✅ pattern from [../08](../08-driver-dtb-loop.md) and the GPIO/IRQ recipes in [../09 §2](../09-writing-drivers.md) (`devm_gpiod_get`, `gpiod_to_irq`, threaded IRQ, `gpiod_set_value_cansleep`). `gpio-leds`, `gpio-keys`, `gpio-fan`, `gpio-ir`, `pps-gpio`, `w1-gpio`, `i2c-gpio`, `spi-gpio` are the generic drivers that make a plain GPIO into a standard Linux device; pick one before writing C.

## 6. Problems
| Symptom | Cause / fix |
|---|---|
| `Device or resource busy` | line claimed by a driver/overlay (`gpioinfo` shows the consumer) or another process; free it or choose another pin |
| Output returns to input after the program exits | libgpiod releases lines; use a daemon/`gpioset` held open, or `pinctrl` |
| `pinctrl` shows pin in `a0` but nothing happens | the peripheral also needs its clock/driver enabled (overlay) |
| Button "bounces" (multiple events) | use `debounce_period`, or RC filter + Schmitt trigger |
| Random input values | floating pin: enable a pull (`pinctrl set N ip pu`, `Bias.PULL_UP`) |
| GPIO14/15 do not work as UART/GPIO | the **serial console** uses them (UART adapter on pins 8/10); use UART2-5 ([02](02-i2c-spi-uart-1wire.md)) or free them: remove `console=serial0,115200` and `enable_uart` |
| Pi reboots/brownouts when a load switches | wrong supply sharing; separate power, flyback diode, bulk capacitor |
| `ModuleNotFoundError: gpiod` in a venv | create the venv with `--system-site-packages` |
