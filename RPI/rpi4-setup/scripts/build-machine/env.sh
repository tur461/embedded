# Shared config for build-machine-side scripts. Source it, don't execute it:
#   source "$(dirname "$0")/env.sh"   (or an absolute path to this file)
# env overrides: WORK, QNX_SDP, XEN_SRC, RPI_LINUX, XEN_DOM0_LINUX
WORK=${WORK:-$HOME/works/embedded}
QNX_SDP=${QNX_SDP:-$HOME/qnx/sdp/qnx800}
XEN_SRC=${XEN_SRC:-$HOME/xen}
RPI_LINUX=${RPI_LINUX:-$WORK/rpi-linux}
XEN_DOM0_LINUX=${XEN_DOM0_LINUX:-$WORK/rpi-linux-xen-dom0-build}
RPI_SETUP=${RPI_SETUP:-$WORK/RPI/rpi4-setup}
CUSTOM_APPS=${CUSTOM_APPS:-$WORK/RPI/rpi4-custom-apps}

have() { command -v "$1" >/dev/null 2>&1; }
