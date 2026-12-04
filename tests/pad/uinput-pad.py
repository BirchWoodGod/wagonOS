#!/usr/bin/python3 -I
"""uinput-pad.py FIFO - a virtual Xbox 360 pad (045e:028e, "Microsoft X-Box 360 pad", the
AYANEO Flip's built-in controller) for testing wagon-pad. TEST VMs ONLY: run as root there.
Commands, one per line, read from FIFO (created if missing):
    press NAME | release NAME | tap NAME      NAME: A B X Y LB RB SELECT START HOME L3 R3
    abs AXIS VALUE                           AXIS: X Y RX RY (-32768..32767) Z RZ (0..255) HAT0X HAT0Y (-1..1)
    wait MS
    quit
"""
import fcntl
import os
import struct
import sys
import time

EV_SYN, EV_KEY, EV_ABS = 0, 1, 3
KEYS = {"A": 0x130, "B": 0x131, "X": 0x133, "Y": 0x134, "LB": 0x136, "RB": 0x137, "SELECT": 0x13a,
        "START": 0x13b, "HOME": 0x13c, "L3": 0x13d, "R3": 0x13e}
ABS = {"X": (0, -32768, 32767), "Y": (1, -32768, 32767), "Z": (2, 0, 255), "RX": (3, -32768, 32767),
       "RY": (4, -32768, 32767), "RZ": (5, 0, 255), "HAT0X": (0x10, -1, 1), "HAT0Y": (0x11, -1, 1)}
UI_SET_EVBIT, UI_SET_KEYBIT, UI_SET_ABSBIT = 0x40045564, 0x40045565, 0x40045567
UI_DEV_SETUP, UI_ABS_SETUP, UI_DEV_CREATE, UI_DEV_DESTROY = 0x405c5503, 0x401c5504, 0x5501, 0x5502

fifo = sys.argv[1]
fd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
for t in (EV_KEY, EV_ABS):
    fcntl.ioctl(fd, UI_SET_EVBIT, t)
for k in KEYS.values():
    fcntl.ioctl(fd, UI_SET_KEYBIT, k)
for code, lo, hi in ABS.values():
    fcntl.ioctl(fd, UI_SET_ABSBIT, code)
    fuzz, flat = (16, 128) if hi > 255 else (0, 0)
    fcntl.ioctl(fd, UI_ABS_SETUP, struct.pack("HHiiiiii", code, 0, 0, lo, hi, fuzz, flat, 0))
fcntl.ioctl(fd, UI_DEV_SETUP, struct.pack("HHHH80sI", 0x03, 0x045E, 0x028E, 0x0114, b"Microsoft X-Box 360 pad", 0))
fcntl.ioctl(fd, UI_DEV_CREATE)


def ev(t, c, v):
    os.write(fd, struct.pack("llHHi", 0, 0, t, c, v))


def syn():
    ev(EV_SYN, 0, 0)


print("pad created", flush=True)
if not os.path.exists(fifo):
    os.mkfifo(fifo, 0o666)
    os.chmod(fifo, 0o666)
running = True
while running:
    with open(fifo) as f:
        for line in f:
            w = line.split()
            if not w:
                continue
            if w[0] == "quit":
                running = False
                break
            if w[0] == "wait":
                time.sleep(int(w[1]) / 1000)
            elif w[0] in ("press", "release", "tap"):
                k = KEYS[w[1].upper()]
                if w[0] in ("press", "tap"):
                    ev(EV_KEY, k, 1); syn()
                if w[0] == "tap":
                    time.sleep(0.08)
                if w[0] in ("release", "tap"):
                    ev(EV_KEY, k, 0); syn()
            elif w[0] == "abs":
                ev(EV_ABS, ABS[w[1].upper()][0], int(w[2])); syn()
            print("did", line.strip(), flush=True)
fcntl.ioctl(fd, UI_DEV_DESTROY)
