# 04 PWM, clocks, timers and DMA

<!-- nav --> 🏠 [Project home](../../../README.md) · 📑 [Docs hub](../README.md) · 📘 [Projects index](README.md)


✅ = checked on your Pi. Pin facts from the kernel overlay README; wiring is 🔌.

## 1. Hardware PWM
Two controllers' worth of channels: PWM0 on GPIO12/18, PWM1 on GPIO13/19 (`pinctrl funcs 18` ✅ shows `PWM0_0` as ALT5). `/sys/class/pwm` exists ✅ and is empty until an overlay binds a chip.
```ini
dtoverlay=pwm,pin=12,func=4                 # one channel on GPIO12 (ALT0)
dtoverlay=pwm-2chan,pin=12,func=4,pin2=13,func2=4
```
```bash
ls /sys/class/pwm                           # pwmchip0
echo 0 | sudo tee /sys/class/pwm/pwmchip0/export
cd /sys/class/pwm/pwmchip0/pwm0
echo 1000000 | sudo tee period              # ns -> 1 kHz
echo  250000 | sudo tee duty_cycle           # 25 %
echo 1       | sudo tee enable
```
Notes: the analogue 3.5 mm jack uses both PWM channels (conflicts, [09](09-gpu-video-camera-display-audio.md)). Resolution is excellent for servos (50 Hz, 1-2 ms): `period=20000000 duty_cycle=1500000`. For many servos use a PCA9685 over I²C (`PWM_PCA9685=m`), no jitter. 🔌

Projects: LED dimming, fan speed (`gpio-fan` is on/off only; use PWM + a script reading `/sys/class/thermal/thermal_zone0/temp` ✅), servo pan/tilt, buzzer tones, motor driver (L298/TB6612), DC-DC brightness, audio via PWM with `audremap`.

## 2. General-purpose clocks (GPCLK) — signal generator
BCM2711 can output clocks on GPIO4 (GPCLK0), GPIO5 (GPCLK1), GPIO6 (GPCLK2); also GPIO20/21 and 32/34. `pinctrl funcs 4` ✅: `GPCLK0` is ALT0.
```bash
dtoverlay=gpclk,gpclk0_4,freq=10000000      # GPCLK0 on GPIO4 at 10 MHz (✅ overlay + params verified in your tree; default freq 500 kHz)
dtoverlay=gpclk,gpclk1_21,freq=1000000      # GPCLK1 on GPIO21 (Alt5)
vcgencmd measure_clock arm                  # ✅ frequency(48)=800191424 (idle governor value)
vcgencmd measure_clock core | v3d | uart | emmc | pixel | hdmi | h264 | isp
```
The overlay uses a `clk-hog` so the clock stays on while loaded. Legal pins: GPCLK0: 4, 20, 32, 34; GPCLK1: 5, 21, 42, 44; GPCLK2: 6, 43. Verify the result with a logic analyser/scope 🔌. `pinctrl set 4 a0` only selects the pin function.
Frequencies on your Pi ✅: arm 1.8 GHz (boost), core 500 MHz, v3d 500 MHz, uart 48 MHz, emmc 250 MHz. The clock tree is CPRMAN at `0xfe101000` ([README](README.md)); `CONFIG_DEVMEM=y` and `STRICT_DEVMEM` is off in your kernel ✅, so `/dev/mem` register pokes work as root, but the overlay is the clean way.
Use cases: clock for an ADC/FPGA/radio chip (e.g. 10-25 MHz), measuring jitter with the logic analyser ([05](05-logic-analyser-and-protocols.md)), "frequency standard" disciplined by GPS PPS ([06](06-radio-rf.md)).
⚠️ Radiating clocks can interfere with radio services; never use GPCLK + wire as a transmitter (e.g. FM "PiFM") without a licence/shield: illegal in most countries.

## 3. Timers on the SoC ✅
| Timer | Where | Rate | Use |
|---|---|---|---|
| ARM generic timer | CNTFRQ/CNTVCT (per core) | 54 MHz ✅ (bare-metal read gave `0x337f980`) | kernel clocksource, `clock_gettime(CLOCK_MONOTONIC)`; `arch_timer` IRQ 30 on all 4 cores ✅ |
| System timer | `0xfe003000`; CLO `0xfe003004` | 1 MHz | simple µs timestamps ✅ (used in bare-metal example) |
| ARM-side timer | `0xff80b400`-ish (legacy) | | unused by Linux here |
| Watchdog | `0xfe100000` PM | | ✅ used to reboot in [10](10-bare-metal.md) |
| High-res timers | `HIGH_RES_TIMERS=y` | ns | `nanosleep`, `timerfd` |
```c
struct timespec t; clock_gettime(CLOCK_MONOTONIC_RAW, &t);   // ns, backed by the 54 MHz counter
```
Read the 54 MHz counter in user space on aarch64: `asm volatile("mrs %0, cntvct_el0":"=r"(v));` (Linux enables EL0 access) — 18.5 ns resolution, no syscall.

## 4. DMA engines
The 4B has legacy DMA (channels 0-6, `0xfe007000`) plus DMA40 (channels 7-14, `0xfe007b00`) ✅ both in the DTB. The kernel exposes them as dmaengine channels: `ls /sys/class/dma` ✅ shows `dma0chan0…`.
```bash
ls /sys/class/dma/; cat /sys/kernel/debug/dmaengine/summary 2>/dev/null   # (mount debugfs)
```
Ways to use DMA:
1. **Through peripherals' drivers** (SPI, I²S, PWM audio, UART, SD): automatic.
2. **dmaengine API in your driver**: `dma_request_chan(dev,"tx")`, `dmaengine_prep_slave_sg`, `dma_async_issue_pending`. Template + DT `dmas = <&dma 7>; dma-names="tx";` in [../09](../09-writing-drivers.md).
3. **Memory-to-memory test**: `CONFIG_DMATEST` is off in your kernel ✅ checked; enable it as a module ([../11](../11-kernel-customization.md)) then `echo dma0chan0 > /sys/module/dmatest/parameters/channel; echo 1 > /sys/module/dmatest/parameters/run`.
4. **User-space DMA buffers**: `/dev/udmabuf` ✅ present (u-dma-buf) and `/dev/dma_heap/{system,reserved,default_cma_region}` ✅ (CMA heap; `DMABUF_HEAPS_CMA=y`). Allocate contiguous buffers you can hand to V4L2/GPU/your DMA code.
```c
int h = open("/dev/dma_heap/system", O_RDWR);
struct dma_heap_allocation_data a = { .len = 1<<20, .fd_flags = O_RDWR|O_CLOEXEC };
ioctl(h, DMA_HEAP_IOCTL_ALLOC, &a);          // a.fd = dma-buf
void *p = mmap(0, a.len, PROT_READ|PROT_WRITE, MAP_SHARED, a.fd, 0);
```
5. **Raw register DMA** (control blocks writing to GPIO/PWM/SPI): what `pigpio`, `rpi_ws281x`, `PiFmRds` do. Needs `/dev/mem` + VideoCore bus addresses; the mailbox `/dev/vcio` ✅ allocates uncached memory. Modern kernel with dmaengine in use means you may collide with a driver: reserve channels in DT (`brcm,dma-channel-mask`) 🧪.

## 5. WS2812/NeoPixel LEDs (timing-critical, classic DMA project) 🔌
Best on the Pi 4: SPI at 6.4 MHz (each LED bit = 8 SPI bits): `dtparam=spi=on`, set `core_freq=500` and `core_freq_min=500` in config.txt (stable SPI clock), `pip install rpi5-ws2812`/`Adafruit-Blinka` `neopixel_spi`.
```python
import board, neopixel_spi as neopixel
px = neopixel.NeoPixel_SPI(board.SPI(), 30, pixel_order=neopixel.GRB, auto_write=False)
px.fill((10,0,0)); px.show()
```
Level-shift the data to 5 V (74AHCT125) and keep common ground; add 1000 µF capacitor on LED supply. Alternative: PWM + DMA via `rpi_ws281x` (conflicts with the audio jack).

## 6. Servo, stepper, motor
- Servo: hardware PWM (above) or PCA9685. Power servos from their own 5 V supply.
- Stepper (A4988/DRV8825): STEP/DIR from GPIO; for > 1 kHz step rates use hardware PWM, or Klipper's MCU (Pico) — the Pi times badly in user space.
- DC motor: PWM + H-bridge, current sensing with INA219 ([12](12-sensors-actuators-automation.md)).

## 7. Real-time and jitter
Your kernel is `PREEMPT=y`, **not** `PREEMPT_RT` ✅. Typical worst-case latency 100-300 µs under load; plenty for many tasks. Improve:
```bash
# /srv/rpi4/linux/custom/tftp/cmdline.txt additions
isolcpus=3 nohz_full=3 rcu_nocbs=3 irqaffinity=0-2
sudo apt install rt-tests
sudo taskset -c 3 chrt -f 90 cyclictest -m -p90 -i200 -h400 -D 60       # measure latency on the isolated core
```
Also: performance governor (`cpupower frequency-set -g performance`), pin your thread, `mlockall`, avoid page faults, disable Wi-Fi/Bluetooth power-save, and build `PREEMPT_RT` (`ARCH_SUPPORTS_RT=y` ✅ in your tree, `PREEMPT_RT` currently unset; menuconfig *General setup → Preemption Model → Fully Preemptible Kernel (Real-Time)*, then rebuild with `build-kernel.sh`, [../11](../11-kernel-customization.md)) 🧪.
Compare approaches by toggling a GPIO each cycle and measuring with a logic analyser ([05](05-logic-analyser-and-protocols.md)). For true determinism use a Pico/PIO or the bare-metal path ([10](10-bare-metal.md)).

## 8. Problems
| Symptom | Fix |
|---|---|
| `pwmchip` missing | overlay not loaded or pin/func combination illegal (use the table above) |
| PWM stops when audio plays | both use the same hardware; use `dtparam=audio=off` or a USB/I²S DAC |
| SPI-WS2812 flickers | CPU frequency scaling changes the SPI clock: pin `core_freq` |
| `/dev/mem` access refused | not root, or a stock kernel with `STRICT_DEVMEM`; use `sudo`, `/dev/gpiomem` or a driver |
| Big jitter in tight loops | isolate a core, `SCHED_FIFO`, disable ethernet IRQs on that core |
