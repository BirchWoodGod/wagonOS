#!/usr/bin/python3 -I
"""fakegame.py SECONDS LOG - a pretend game for the wagon-pad VM test: a full-screen X window
(class "fakegame") that opens the Xbox 360 pad's event device like a game does and counts the
events it gets. Writes "events N" lines to LOG every half second."""
import ctypes as C
import os
import select
import struct
import sys
import time

secs, logf = float(sys.argv[1]), sys.argv[2]
node = None
for ev in sorted(os.listdir("/sys/class/input")):
    if ev.startswith("event"):
        try:
            if open(f"/sys/class/input/{ev}/device/name").read().strip() == "Microsoft X-Box 360 pad":
                node = "/dev/input/" + ev
        except OSError:
            pass
x = C.CDLL("libX11.so.6")
x.XOpenDisplay.restype = C.c_void_p
x.XOpenDisplay.argtypes = [C.c_char_p]
x.XDefaultRootWindow.restype = C.c_ulong
x.XDefaultRootWindow.argtypes = [C.c_void_p]
x.XCreateSimpleWindow.restype = C.c_ulong
x.XCreateSimpleWindow.argtypes = [C.c_void_p, C.c_ulong, C.c_int, C.c_int, C.c_uint, C.c_uint, C.c_uint, C.c_ulong, C.c_ulong]
x.XInternAtom.restype = C.c_ulong
x.XInternAtom.argtypes = [C.c_void_p, C.c_char_p, C.c_int]
x.XChangeProperty.argtypes = [C.c_void_p, C.c_ulong, C.c_ulong, C.c_ulong, C.c_int, C.c_int, C.c_void_p, C.c_int]
x.XMapWindow.argtypes = [C.c_void_p, C.c_ulong]
x.XFlush.argtypes = [C.c_void_p]
x.XStoreName.argtypes = [C.c_void_p, C.c_ulong, C.c_char_p]


class Hint(C.Structure):
    _fields_ = [("res_name", C.c_char_p), ("res_class", C.c_char_p)]


x.XSetClassHint.argtypes = [C.c_void_p, C.c_ulong, C.POINTER(Hint)]
d = x.XOpenDisplay(None)
w = x.XCreateSimpleWindow(d, x.XDefaultRootWindow(d), 0, 0, 800, 600, 0, 0, 0x803030)
h = Hint(b"fakegame", b"fakegame")
x.XSetClassHint(d, w, C.byref(h))
x.XStoreName(d, w, b"Fake Game")
fs = (C.c_ulong * 1)(x.XInternAtom(d, b"_NET_WM_STATE_FULLSCREEN", 0))
x.XChangeProperty(d, w, x.XInternAtom(d, b"_NET_WM_STATE", 0), 4, 32, 0, fs, 1)   # 4 = XA_ATOM
x.XMapWindow(d, w)
x.XFlush(d)
fd = os.open(node, os.O_RDONLY | os.O_NONBLOCK) if node else None
n, end, last = 0, time.time() + secs, 0
with open(logf, "a", buffering=1) as log:
    log.write(f"fakegame: window up, pad {node}\n")
    while time.time() < end:
        if fd is not None and select.select([fd], [], [], 0.1)[0]:
            try:
                data = os.read(fd, 24 * 64)
                n += sum(1 for i in range(0, len(data), 24) if struct.unpack("llHHi", data[i:i + 24])[2] != 0)
            except BlockingIOError:
                pass
        else:
            time.sleep(0.05)
        if time.time() - last > 0.5:
            last = time.time()
            log.write(f"events {n}\n")
    log.write(f"fakegame: done, {n} events\n")
