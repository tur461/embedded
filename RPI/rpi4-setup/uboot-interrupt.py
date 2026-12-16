#!/usr/bin/env python3
"""Interrupt U-Boot autoboot over the serial adapter, then hand the port to you.

usage: uboot-interrupt.py [--port /dev/ttyUSB0] [--baud 115200] [--timeout 90]
                          [--cmd 'printenv; help'] [--then-terminal]

It floods the port with a harmless key (space) until the "U-Boot>" prompt shows up, which also works
when the board is rebooted while this script is already running (start it, then power-cycle the Pi).
With --cmd it runs each ';'-separated command and prints the output (handy for scripting).
With --then-terminal it exec's picocom after interrupting.
Only the python standard library is used.
"""
import argparse, os, select, sys, termios, time

def open_port(path, baud):
    fd = os.open(path, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
    attrs = termios.tcgetattr(fd)
    speed = getattr(termios, "B%d" % baud)
    attrs[0] = 0                                   # iflag
    attrs[1] = 0                                   # oflag
    attrs[2] = termios.CS8 | termios.CREAD | termios.CLOCAL
    attrs[3] = 0                                   # lflag: raw
    attrs[4] = attrs[5] = speed
    attrs[6][termios.VMIN] = 0
    attrs[6][termios.VTIME] = 0
    termios.tcsetattr(fd, termios.TCSANOW, attrs)
    return fd

def read_for(fd, seconds, until=None):
    buf = b""
    end = time.time() + seconds
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.05)
        if r:
            try:
                buf += os.read(fd, 4096)
            except BlockingIOError:
                pass
            if until and until in buf:
                break
    return buf

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", default="/dev/ttyUSB0")
    ap.add_argument("--baud", type=int, default=115200)
    ap.add_argument("--timeout", type=int, default=90)
    ap.add_argument("--cmd", default="")
    ap.add_argument("--then-terminal", action="store_true")
    a = ap.parse_args()

    fd = open_port(a.port, a.baud)
    sys.stderr.write("waiting for U-Boot on %s (power-cycle the Pi now if needed)...\n" % a.port)
    seen = b""
    end = time.time() + a.timeout
    while time.time() < end:
        os.write(fd, b" ")
        seen += read_for(fd, 0.05)
        if b"U-Boot>" in seen[-200:]:
            break
    else:
        sys.stderr.write("timed out; last output:\n%s\n" % seen[-400:].decode("latin1"))
        return 1
    sys.stderr.write("got the U-Boot prompt\n")
    read_for(fd, 0.3)                              # drain

    for c in [c.strip() for c in a.cmd.split(";") if c.strip()]:
        os.write(fd, c.encode() + b"\n")
        out = read_for(fd, 20, until=b"U-Boot> ")
        sys.stdout.write(out.decode("latin1").replace("\r", ""))
        sys.stdout.flush()

    if a.then_terminal:
        os.close(fd)
        os.execvp("picocom", ["picocom", "-b", str(a.baud), a.port])
    os.close(fd)
    return 0

if __name__ == "__main__":
    sys.exit(main())
