#!/bin/bash
# after a fresh login: everything must start by itself; the touchscreen shows up late
B=http://10.0.2.2:8768; L=/tmp/t4b.log; exec > $L 2>&1
d=~/ayapad; cd $d
echo wagontest | sudo -S -v 2>/dev/null
shot() { sleep 1.5; echo "$1" > /tmp/$1.ready; curl -sT /tmp/$1.ready $B/$1.ready; sleep 4; }
procs() { ps -eo pid,etimes,args | grep -E 'wagon-touch|wagon-tscroll|onboard|wagon-pad|touchegg' | grep -v grep | sed 's/^/   /'; }
mat() { for id in $(wagon-touch list | cut -f1); do echo "  matrix $id: $(xinput list-props $id | grep 'Coordinate Transformation Matrix' | sed 's/.*:\s*//')"; done; }
ptr() { python3 pointer.py; }
echo "== $(date +%T) after login, no touchscreen yet"
xrandr --current | grep ' connected'; procs
echo "  dwm env: $(tr '\0' '\n' < /proc/$(pgrep -xo dwm)/environ | grep -E '^(WAGON_SESSION|MOZ_USE_XINPUT2)=' | tr '\n' ' ')"
echo "-- session.log"; cat ~/.cache/wagon/session.log; echo "-- touch.log"; cat ~/.cache/wagon/touch.log
echo "== $(date +%T) the touchscreen appears (late, like the AYANEO's)"
sudo python3 uinput-ftcs.py /tmp/ftcs > ftcs.log 2>&1 &
t0=$(date +%s); for i in $(seq 1 30); do pgrep -x wagon-tscroll >/dev/null && break; sleep 0.5; done
echo "  wagon-tscroll running $(( $(date +%s) - t0 )) s after the touchscreen appeared"; sleep 3; procs; mat
pkill -x onboard
./evlog plain 0 0 1920 1080 > plain.log & ev=$!; sleep 1
n=$(stat -c %s plain.log); echo "drag 0.30 0.5 0.75 0.5 400" > /tmp/ftcs; sleep 2
echo "  drag one way: $(tail -c +$((n+1)) plain.log | awk '$2=="press"{print $3}' | sort | uniq -c | tr -s ' ' | tr '\n' ',')"
n=$(stat -c %s plain.log); echo "drag 0.75 0.5 0.30 0.5 400" > /tmp/ftcs; sleep 2
echo "  drag back:    $(tail -c +$((n+1)) plain.log | awk '$2=="press"{print $3}' | sort | uniq -c | tr -s ' ' | tr '\n' ',')"
n=$(stat -c %s plain.log); echo "tap 0.5 0.5" > /tmp/ftcs; sleep 1.5
echo "  tap:          $(tail -c +$((n+1)) plain.log | awk '$2=="press"{print $3}' | tr '\n' ',')"
kill $ev
echo "== doctor"; wagon touch doctor; echo "exit $?"
pkill -x onboard; st -g 120x40 -e sh -c 'wagon touch doctor; sleep 25' & sleep 3; shot doctor-fresh-login-on; pkill -f 'sleep 25'
echo "== controller after login (Handheld bundle: desktop mode on by default)"
sudo python3 uinput-pad.py /tmp/pad > pad-dev.log 2>&1 & sleep 5
wagon pad status
a=$(ptr); echo "abs RX 32767" > /tmp/pad; sleep 0.3; echo "abs RX 0" > /tmp/pad; sleep 0.3; echo "  stick: $a -> $(ptr)"
./xlog xlog > x.log & XL=$!; sleep 1.5; pkill -x onboard
python3 -c 'import ctypes as C; x=C.CDLL("libX11.so.6"); x.XOpenDisplay.restype=C.c_void_p; d=x.XOpenDisplay(None); x.XWarpPointer.argtypes=[C.c_void_p,C.c_ulong,C.c_ulong,C.c_int,C.c_int,C.c_uint,C.c_uint,C.c_int,C.c_int]; x.XDefaultRootWindow.restype=C.c_ulong; x.XDefaultRootWindow.argtypes=[C.c_void_p]; x.XWarpPointer(d,0,x.XDefaultRootWindow(d),0,0,0,0,300,500); x.XFlush.argtypes=[C.c_void_p]; x.XFlush(d)'; sleep 0.5
n=$(stat -c %s x.log)
for c in "tap A" "tap B" "tap R3" "abs RZ 255" "abs RZ 0" "abs Z 255" "abs Z 0" "abs HAT0Y -1" "abs HAT0Y 0" "abs HAT0X 1" "abs HAT0X 0" "tap X" "tap LB" "tap RB"; do echo "$c" > /tmp/pad; sleep 0.25; done
echo "  clicks and keys landed: $(tail -c +$((n+1)) x.log | awk '$2=="press"||$2=="keypress"{print $2"="$3}' | tr '\n' ' ')"
kill $XL
echo "== not running on purpose (doctor screenshot)"
pkill -f '^/bin/bash /usr/s?bin/wagon-touch watch$'; pkill -x wagon-tscroll; pkill -x onboard; sleep 1
st -g 120x40 -e sh -c 'wagon touch doctor; sleep 25' & sleep 3; shot doctor-not-running; pkill -f 'sleep 25'
wagon touch start; sleep 2; pkill -x onboard
echo "== Settings screenshots"
setsid -f wagon-settings; sleep 2; shot settings-main
./typer "Touch screen"; ./press Return; sleep 1.5; shot settings-touch-screen; ./press Escape; sleep 0.5; ./press Escape; sleep 0.5
setsid -f wagon-settings; sleep 2; ./typer "Controller"; ./press Return; sleep 1.5; shot settings-controller-handheld; ./press Escape; sleep 0.5; ./press Escape
echo quit > /tmp/pad; echo quit > /tmp/ftcs
echo "-- logs"; cat ~/.cache/wagon/session.log ~/.cache/wagon/touch.log ~/.cache/wagon/pad.log
echo "== done"; curl -sT $L $B/t4b.log
