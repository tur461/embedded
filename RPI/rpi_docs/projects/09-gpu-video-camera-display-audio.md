# 09 GPU, video, camera, display and audio

<!-- nav --> 🏠 [Project home](../../../README.md) · 📑 [Docs hub](../README.md) · 📘 [Projects index](README.md)


## 1. State of your Pi ✅
| Item | Value |
|---|---|
| DRM nodes | `/dev/dri/card0` (V3D render), `card1` (VC4 display: HDMI-A-1/2 connectors, no monitor attached), `renderD128` |
| GPU | VideoCore VI "V3D 4.2" at 500 MHz (`vcgencmd measure_clock v3d`), `gpu=76M` firmware memory |
| Overlay | `dtoverlay=vc4-kms-v3d` (in `config.txt`); **CMA is only 8 MB** (`/proc/meminfo`: CmaTotal 8192 kB) — raise: `dtoverlay=vc4-kms-v3d,cma-512` before GPU/camera/video work |
| V4L2 | video10 decode, video11 encode, video12 isp-codec, video13-16/20-23 ISP, video18 image_fx, video19 HEVC decode, video31 encode_image ✅ |
| Audio | `card 0: Headphones [bcm2835 Headphones]` ✅ (3.5 mm via PWM); HDMI audio appears when a display is attached |
| Cameras | `rpicam-hello` installed but "no cameras" ✅ |
| Packages missing | Mesa Vulkan, `mesa-utils`, `ffmpeg`, `vulkan-tools` — install below |
| CEC | `/dev/cec0`, `/dev/cec1` ✅ |

```bash
sudo apt install mesa-utils mesa-vulkan-drivers vulkan-tools libgles2-mesa-dev ffmpeg gstreamer1.0-tools gstreamer1.0-plugins-good v4l-utils
```
Headless (your case): render with the `/dev/dri/renderD128` node; no X needed.

## 2. GPU compute and 3D (V3D 4.2)
```bash
vulkaninfo --summary                       # expect "V3D 4.2" (Mesa v3dv, Vulkan 1.2 conformant)
EGL_PLATFORM=surfaceless eglinfo -B        # EGL/GLES info without a display (mesa-utils-bin)
vkcube --wsi display                       # needs a monitor 🔌
```
- OpenGL ES 3.1 compute shaders via EGL surfaceless context (`EGL_PLATFORM=surfaceless`), Vulkan compute via `vkcompute`/`kompute`/`ncnn` (Vulkan backend for neural nets), `glmark2-es2-drm`.
- Peak ≈ 32 GFLOPS (FP32): small vs the 4 Cortex-A72 NEON cores (~ 40-50 GFLOPS) but frees the CPU; good for image filters, particle systems, simple CNN inference.
- Explore the hardware: kernel driver `DRM_V3D=m` (compute/3D, `drivers/gpu/drm/v3d`), display `DRM_VC4=m` (`drivers/gpu/drm/vc4`) in your tree; study `v3d_drv.c`, tracing via `perf`/`/sys/kernel/debug/dri/*/v3d_*`.
- Projects: GPU Mandelbrot in GLSL compute, matrix multiply benchmark, edge detection on camera frames (dma-buf zero-copy: [04 §4](04-pwm-clocks-timers-dma.md)), a Vulkan renderer on the DRM/KMS console (kmscube, `eglfs`), Qt `eglfs` kiosk UI.
- Not supported: OpenCL (no mainline stack, rusticl on v3d is experimental 🧪), CUDA.

## 3. Display
Connectors: 2× micro-HDMI (4Kp60 on HDMI0; 2×4Kp30 simultaneous), DSI0/DSI1 (15-pin FPC, Pi touchscreen), DPI (24-bit RGB on GPIO0-27), composite (`rpi-tv` overlay on the 3.5 mm TRRS), plus SPI/fbtft small LCDs.
```ini
dtoverlay=vc4-kms-v3d,cma-512
dtoverlay=vc4-kms-dsi-7inch                # official touchscreen 🔌
dtoverlay=vc4-kms-dpi-generic,hactive=800,... # DPI panels (parameters in overlay README)
hdmi_force_hotplug=1 / hdmi_group=2 hdmi_mode=82   # headless virtual monitor; or video=HDMI-A-1:1920x1080@60e in cmdline
```
```bash
modetest -M vc4                            # list connectors/modes (apt libdrm-tests)
kmsprint; kmstest                          # (kms++-utils)
cat /sys/class/drm/card1-HDMI-A-1/status   # ✅ 'disconnected'
cec-ctl --playback -s; cec-ctl -S          # /dev/cec0 HDMI-CEC ✅ node exists ('cec-utils'/v4l-utils)
```
Projects: digital signage, kiosk (`cage`/`weston` + Chromium), dual-monitor dashboard, e-paper dashboards (SPI, tiny Python), retro handheld with DPI panel, HDMI-CEC TV control from automation ([12](12-sensors-actuators-automation.md)), EDID reading/emulation (`cat /sys/class/drm/*/edid | edid-decode`).

## 4. Camera (CSI) and ISP 🔌
Two CSI ports (CSI0 `0xfe800000` is unrouted on the 4B; the 15-pin FPC uses CSI1). Drivers built: `VIDEO_IMX219/IMX477/OV5647 =m`, `VIDEO_BCM2835_UNICAM=m`, ISP `bcm2835-isp` ✅.
```ini
camera_auto_detect=1                        # already set; or explicit:
dtoverlay=imx219                            # Pi Camera v2
dtoverlay=imx477                            # HQ camera
dtoverlay=ov5647                            # v1
```
```bash
rpicam-hello --list-cameras                 # ✅ installed; reports none until a sensor is attached
rpicam-still -o a.jpg ; rpicam-vid -t 10000 -o v.h264 --width 1920 --height 1080
rpicam-vid -t 0 --inline --listen -o tcp://0.0.0.0:8888       # stream; view: ffplay tcp://pi:8888
v4l2-ctl -d /dev/video0 --all ; media-ctl -p    # raw pipeline: sensor → unicam → ISP
```
Projects: time-lapse/security camera (`motion`, `frigate` with Coral USB), stereo/depth with two USB cams, AprilTag/OpenCV tracking, ML inference (`tflite-runtime`, `ncnn`), hardware JPEG/H.264 encoding from `/dev/video11`, astrophotography with HQ + C-mount, thermal cameras (MLX90640 over I²C).

## 5. Video codecs ✅ devices present
- `bcm2835-codec` (video10 decode, video11 encode, ✅ present) exposes H.264 encode/decode through V4L2 M2M; `rpi-hevc-dec` (video19 ✅) decodes HEVC up to 4Kp60. Feature support differs between kernels and ffmpeg builds: 🧪 test with the commands below and `v4l2-ctl -d /dev/video10 --list-formats-out`.
```bash
ffmpeg -f v4l2 -i /dev/video0 -c:v h264_v4l2m2m -b:v 4M out.mp4      # HW encode via V4L2 M2M
ffmpeg -c:v h264_v4l2m2m -i in.mp4 -f null -                          # HW decode benchmark
gst-launch-1.0 v4l2src ! v4l2h264enc ! h264parse ! rtph264pay ! udpsink host=192.168.0.5 port=5000
v4l2-ctl --list-devices                                                # ✅ as in the table above
```
Projects: low-power streaming server, transcoding NAS plugin (Jellyfin with V4L2 acceleration), RTSP camera (`mediamtx`), screen-capture to laptop, 4K HEVC playback with `mpv --hwdec=drm`.

## 6. Audio (ALSA)
```bash
aplay -l                                    # ✅ Headphones (bcm2835) + HDMI when connected
speaker-test -c2 -t sine -f 440 -l 1        # test tone to default sink
arecord -l ; arecord -D hw:1,0 -f cd -d 5 t.wav     # needs an input device (USB mic) 🔌
alsamixer ; amixer
```
Options and overlays:
| Hardware | Overlay | Notes |
|---|---|---|
| 3.5 mm jack | `dtparam=audio=on` ✅ | PWM-based, low quality; `audremap` moves it to other GPIO (`pins_12_13`) |
| HDMI | automatic | |
| I²S DAC (PCM5102/HiFiBerry/IQaudIO) | `dtoverlay=hifiberry-dac` / `i2s-dac` / `iqaudio-dacplus` | GPIO18 BCLK, 19 LRCLK, 21 DOUT, 20 DIN; excludes PWM (guide 04) |
| I²S MEMS mic (INMP441, SPH0645) | `dtoverlay=googlevoicehat-soundcard` or `i2s-mmap` + `adau7002-simple` | arecord at 48 kHz S32_LE |
| USB audio | none | works out of the box (`snd-usb-audio`) |
| Bluetooth A2DP | [06](06-radio-rf.md) | PipeWire/BlueALSA |
Projects: voice assistant (whisper.cpp + piper), multi-room audio (Snapcast, `shairport-sync` AirPlay, `squeezelite`), SDR audio sink ([06](06-radio-rf.md)), FFT spectrum analyser (arecord + numpy), sound-level logger, USB MIDI synth (fluidsynth), a custom ALSA ASoC codec driver ([../09](../09-writing-drivers.md) as a base; study `sound/soc/bcm/`).

## 7. Problems
| Symptom | Fix |
|---|---|
| `vulkaninfo` finds no GPU | install `mesa-vulkan-drivers`; user in `render`+`video` groups (✅ you are); `ls -l /dev/dri/renderD128` |
| CMA allocation failures (`cma: cma_alloc: ... failed`) | raise `cma-512` (small 8 MB today ✅ visible) |
| Black screen/no mode | `hdmi_force_hotplug=1`, other cable/port; use `video=` cmdline override |
| rpicam: "no cameras available" ✅ (current state) | ribbon contact side/orientation, overlay, `dmesg \| grep -i -E "unicam\|imx219"`; Pi 4 needs the correct cable; power |
| Sound noise on 3.5 mm | PWM audio is noisy; use HDMI/USB/I²S DAC |
| HEVC decode fails | `modprobe rpi-hevc-dec`/check `dmesg`; ffmpeg needs v4l2-request or `libav` patched build |
