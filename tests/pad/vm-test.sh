#!/bin/bash
# tests/pad/vm-test.sh - desktop controller mode end to end, with a virtual Xbox 360 pad (uinput-pad.py).
# TEST VMs ONLY. Host: serve uinput-pad.py fakegame.py xlog (gcc -o xlog xlog.c -lX11) pointer.py press typer
# with work/ayapad-serve/put.py on :8768, install the new packages in the VM, then in its terminal:
#   bash <(curl -s 10.0.2.2:8768/vm-test.sh)     results: /tmp/t3.log (also PUT back to the host)
B=http://10.0.2.2:8768; L=/tmp/t3.log; exec > $L 2>&1
d=~/ayapad; cd $d
for f in uinput-pad.py fakegame.py xlog pointer.py press typer; do curl -fsO $B/$f; done; chmod +x xlog press typer
echo wagontest | sudo -S -v 2>/dev/null
shot() { sleep 1; echo "$1" > /tmp/$1.ready; curl -sT /tmp/$1.ready $B/$1.ready; sleep 4; }
P() { echo "$*" > /tmp/pad; }                      # send pad commands
ptr() { python3 pointer.py; }
warp() { python3 -c 'import ctypes as C,sys; x=C.CDLL("libX11.so.6"); x.XOpenDisplay.restype=C.c_void_p; d=x.XOpenDisplay(None); x.XWarpPointer.argtypes=[C.c_void_p,C.c_ulong,C.c_ulong,C.c_int,C.c_int,C.c_uint,C.c_uint,C.c_int,C.c_int]; x.XDefaultRootWindow.restype=C.c_ulong; x.XDefaultRootWindow.argtypes=[C.c_void_p]; x.XWarpPointer(d,0,x.XDefaultRootWindow(d),0,0,0,0,int(sys.argv[1]),int(sys.argv[2])); x.XFlush.argtypes=[C.c_void_p]; x.XFlush(d)' "$1" "$2"; }
moved() { local a b; a=$(ptr); P "$@"; sleep 0.9; b=$(ptr); echo "$a -> $b"; }
status() { wagon pad status | sed -n '1,3p' | sed 's/^/   /'; }
pkill -x onboard; rm -f ~/.config/wagonos/pad.conf
: > ~/.cache/wagon/pad.log
echo "== virtual Xbox 360 pad (045e:028e)"
sudo python3 uinput-pad.py /tmp/pad > pad-dev.log 2>&1 &
sleep 5; pkill -x onboard; cat ~/.cache/wagon/pad.log; status
echo "== xlog window (focused)"
./xlog xlog > x.log & XL=$!; sleep 1.5; pkill -x onboard; sleep 0.5
warp 300 500; sleep 0.3
echo "== desktop mode off (default without the Handheld bundle): right stick does nothing"
echo "  $(moved abs RX 32767; P abs RX 0)"
echo "== hold Select+Start 1 s: on"
P press SELECT; P press START; sleep 1.2; P release START; P release SELECT; sleep 0.6
status; shot pad-notify-on
echo "== right stick right / up (pointer moves)"
warp 300 500; sleep 0.2
a=$(ptr); P abs RX 32767; sleep 0.25; P abs RX 0; b=$(ptr); echo "  0.25 s full right: $a -> $b"
a=$(ptr); P abs RY -20000; sleep 0.25; P abs RY 0; b=$(ptr); echo "  0.25 s 60% up: $a -> $b"
a=$(ptr); P press L3; P abs RX 20000; sleep 0.5; P abs RX 0; P release L3; b=$(ptr); echo "  precise (L3 held) 0.5 s 60% right: $a -> $b"
a=$(ptr); P abs RX 20000; sleep 0.5; P abs RX 0; b=$(ptr); echo "  normal 0.5 s 60% right: $a -> $b"
a=$(ptr); P abs RX 32767; sleep 1.5; P abs RX -32767; sleep 1.5; P abs RX 0; b=$(ptr); echo "  1.5 s right, 1.5 s left (edges clamp): $a -> $b"
warp 300 500; sleep 0.3
echo "mark clicks" >> marks.log; : > x.log
echo "== clicks and keys into the xlog window"
P tap A; sleep 0.3; P tap B; sleep 0.3; P tap R3; sleep 0.3
P abs RZ 255; sleep 0.1; P abs RZ 0; sleep 0.3; P abs Z 255; sleep 0.1; P abs Z 0; sleep 0.3
P abs HAT0Y -1; sleep 0.1; P abs HAT0Y 0; sleep 0.2; P abs HAT0X 1; sleep 0.1; P abs HAT0X 0; sleep 0.2
P tap X; sleep 0.2; P tap LB; sleep 0.2; P tap RB; sleep 0.3
echo "  xlog got: $(grep -E 'press|keypress' x.log | grep -v release | awk '{print $2"="$3}' | tr '\n' ' ')"
echo "== drag: hold A and move"
: > x.log; P press A; P abs RX 25000; sleep 0.3; P abs RX 0; P release A; sleep 0.3
echo "  xlog got: $(cat x.log | awk '{print $2"="$3}' | tr '\n' ' ')"
echo "== left stick scrolls"
: > x.log; P abs Y 32767; sleep 0.6; P abs Y 0; sleep 0.2; P abs Y -20000; sleep 0.6; P abs Y 0; sleep 0.2; P abs X -32767; sleep 0.4; P abs X 0; sleep 0.3
echo "  buttons: $(awk '$2=="press"{print $3}' x.log | sort | uniq -c | tr -s ' ' | tr '\n' ',')"
echo "== Start = launcher, B closes it (menu: A/B = Enter/Escape)"
P tap START; sleep 1.5; echo "  dmenu after Start: $(pgrep -x dmenu >/dev/null && echo open || echo no)"; shot pad-launcher
P tap B; sleep 0.8; echo "  dmenu after B: $(pgrep -x dmenu >/dev/null && echo open || echo closed)"
echo "== Select = next window"
xprop -root _NET_ACTIVE_WINDOW; P tap SELECT; sleep 0.5; xprop -root _NET_ACTIVE_WINDOW
warp 300 500; sleep 0.3
echo "== a fullscreen game opens the pad: desktop mode steps aside"
python3 fakegame.py 12 game.log & G=$!; sleep 2.5
status
echo "  stick while the game is up: $(moved abs RX 32767; P abs RX 0)"
P tap A; P tap B; P abs RX 30000; sleep 0.3; P abs RX 0; sleep 1
echo "  game got: $(tail -n1 game.log)"; shot pad-game
grep -E "paused|back" ~/.cache/wagon/pad.log | tail -3
wait $G; sleep 2.5
echo "== game closed: back"
status
echo "  stick: $(moved abs RX 32767; P abs RX 0)"
echo "== a non-fullscreen program reading the pad (e.g. a game in a window): steps aside too"
python3 -c 'import os,time,glob; n=[e for e in glob.glob("/sys/class/input/event*") if open(e+"/device/name").read().strip()=="Microsoft X-Box 360 pad"][0]; fd=os.open("/dev/input/"+os.path.basename(n),os.O_RDONLY); time.sleep(6)' & R=$!; sleep 2.5
status; wait $R; sleep 2.5; status
echo "== Home held 1 s: off, then on again"
P press HOME; sleep 1.1; P release HOME; sleep 0.6; status
echo "  stick while off: $(moved abs RX 32767; P abs RX 0)"
P press HOME; sleep 1.1; P release HOME; sleep 0.6; status
echo "== wagon pad off / on (settings file)"
wagon pad off; sleep 1.2; status; wagon pad on; sleep 1.2; status
echo "== Settings -> Controller (screenshots)"
kill $XL; pkill -x onboard
setsid -f wagon-settings; sleep 2; ./typer "Controller"; ./press Return; sleep 1.5; shot settings-controller
./typer "Show"; ./press Return; sleep 1.5; shot settings-controller-buttons
./press Escape; sleep 0.5; ./typer "Status"; ./press Return; sleep 1.5; shot settings-controller-status
./press Escape; sleep 0.5; ./press Escape
echo "== pad.log"; cat ~/.cache/wagon/pad.log
P quit
echo "== done"; curl -sT $L $B/t3.log
