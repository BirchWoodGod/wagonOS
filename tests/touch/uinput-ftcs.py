#!/usr/bin/python3 -I
"""uinput-ftcs.py FIFO - a touchscreen named like the AYANEO Flip 1S KB's panel
("FTCS1000:00 2808:1015", portrait 1080x1920 panel coordinates), driven by commands from FIFO.
TEST VMs ONLY (the host's X server would use it too): run as root there.
    tap U V                     U, V: 0..1 across the panel (its own, unrotated axes)
    drag U1 V1 U2 V2 MS         one finger, 10 ms steps, waits 150 ms, lifts
    wait MS | quit
"""
import fcntl
import os
import struct
import sys
import time

EV_SYN, EV_KEY, EV_ABS = 0, 1, 3
BTN_TOUCH, BTN_TOOL_FINGER = 0x14a, 0x145
ABS_X, ABS_Y, ABS_MT_SLOT, ABS_MT_X, ABS_MT_Y, ABS_MT_TID = 0, 1, 0x2f, 0x35, 0x36, 0x39
UI_SET_EVBIT, UI_SET_KEYBIT, UI_SET_ABSBIT, UI_SET_PROPBIT = 0x40045564, 0x40045565, 0x40045567, 0x4004556e
UI_DEV_SETUP, UI_ABS_SETUP, UI_DEV_CREATE = 0x405c5503, 0x401c5504, 0x5501
MAXX, MAXY = 1079, 1919

fd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
for t in (EV_KEY, EV_ABS):
    fcntl.ioctl(fd, UI_SET_EVBIT, t)
for k in (BTN_TOUCH, BTN_TOOL_FINGER):
    fcntl.ioctl(fd, UI_SET_KEYBIT, k)
fcntl.ioctl(fd, UI_SET_PROPBIT, 1)                     # INPUT_PROP_DIRECT
for a, mx in ((ABS_X, MAXX), (ABS_Y, MAXY), (ABS_MT_SLOT, 9), (ABS_MT_X, MAXX), (ABS_MT_Y, MAXY), (ABS_MT_TID, 65535)):
    fcntl.ioctl(fd, UI_SET_ABSBIT, a)
    res = 0 if a in (ABS_MT_SLOT, ABS_MT_TID) else 12
    fcntl.ioctl(fd, UI_ABS_SETUP, struct.pack("HHiiiiii", a, 0, 0, 0, mx, 0, 0, res))
fcntl.ioctl(fd, UI_DEV_SETUP, struct.pack("HHHH80sI", 0x18, 0x2808, 0x1015, 1, b"FTCS1000:00 2808:1015", 0))
fcntl.ioctl(fd, UI_DEV_CREATE)
tid = 1


def ev(t, c, v):
    os.write(fd, struct.pack("llHHi", 0, 0, t, c, v))


def at(x, y):
    for c, v in ((ABS_MT_SLOT, 0), (ABS_MT_X, x), (ABS_MT_Y, y), (ABS_X, x), (ABS_Y, y)):
        ev(EV_ABS, c, v)


def down(x, y):
    global tid
    ev(EV_ABS, ABS_MT_SLOT, 0); ev(EV_ABS, ABS_MT_TID, tid); tid += 1
    at(x, y)
    ev(EV_KEY, BTN_TOUCH, 1); ev(EV_KEY, BTN_TOOL_FINGER, 1); ev(EV_SYN, 0, 0)


def up():
    ev(EV_ABS, ABS_MT_SLOT, 0); ev(EV_ABS, ABS_MT_TID, -1)
    ev(EV_KEY, BTN_TOUCH, 0); ev(EV_KEY, BTN_TOOL_FINGER, 0); ev(EV_SYN, 0, 0)


def px(u, v):
    return int(float(u) * MAXX), int(float(v) * MAXY)


print("touchscreen created", flush=True)
fifo = sys.argv[1]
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
            elif w[0] == "tap":
                down(*px(w[1], w[2])); time.sleep(0.08); up()
            elif w[0] == "drag":
                (x1, y1), (x2, y2), t = px(w[1], w[2]), px(w[3], w[4]), int(w[5])
                steps = max(1, t // 10)
                down(x1, y1)
                for i in range(1, steps + 1):
                    time.sleep(0.01)
                    at(x1 + (x2 - x1) * i // steps, y1 + (y2 - y1) * i // steps); ev(EV_SYN, 0, 0)
                time.sleep(0.15)
                up()
            print("did", line.strip(), flush=True)
