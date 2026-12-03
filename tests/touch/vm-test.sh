#!/bin/bash
# vm-test.sh - wagon-tscroll end-to-end test. Runs INSIDE a WagonOS test VM (never on a real
# machine: it creates a uinput touchscreen, which the local X server would use).
# On the host: build-repo.sh, then serve repo/*.pkg.tar.zst, uinput-touch, evlog (make in this
# folder: gcc -o uinput-touch uinput-touch.c; gcc -o evlog evlog.c -lX11), touch.script,
# st.script and this file with python3 -m http.server --bind 127.0.0.1 8765; start the VM
# (work/wagon-pr-home/vm.sh NAME start), log in, open st and type: curl -s 10.0.2.2:8765/vm-test.sh | bash
# Results go to the VM's serial port (build/vm/serial-NAME.log). Pass when:
#   tap = press 1; drag = press 5 only; flick = press 5 going on after the finger lifts;
#   hold = press 3; native-drag (dmenu window) = press 1 + drag; two-fingers = no wheel;
#   mousepad "handles touch itself"; st scrolls back (button 4 lines in ts.log).
B=http://10.0.2.2:8765
P=wagontest
d=/tmp/hp; mkdir -p $d; cd $d
for f in wagonos-desktop-1.0.0-20-x86_64.pkg.tar.zst wagonos-settings-1.0.0-36-any.pkg.tar.zst uinput-touch evlog touch.script st.script; do curl -fsSO $B/$f; done
chmod +x uinput-touch evlog
echo "$P" | sudo -S -v 2>/dev/null
ser() { sudo -n tee -a /dev/ttyS0 >/dev/null; }
echo "== HPOW START" | ser
echo "$P" | sudo -S pacman -U --noconfirm ./wagonos-desktop-1.0.0-20-x86_64.pkg.tar.zst ./wagonos-settings-1.0.0-36-any.pkg.tar.zst 2>&1 | tail -5 | ser
pacman -Q wagonos-desktop wagonos-settings | ser
pkill -x wagon-tscroll; sleep 0.5
./evlog plain 0 0 960 1080 > plain.log &
./evlog dmenu 960 0 960 1080 > native.log &
sleep 1
wagon-tscroll -v 2> ts.log &
sleep 1
echo "$P" | sudo -S ./uinput-touch 1920 1080 < touch.script > marks.log 2>/dev/null
sleep 1
{ echo "== marks"; cat marks.log; echo "== plain"; cat plain.log; echo "== native"; cat native.log; } | ser
pkill -f "^./evlog"
# GTK app: must be handed over
mousepad >/dev/null 2>&1 & sleep 3
echo "tap 960 600" > tap.script; echo "wait 500" >> tap.script
echo "$P" | sudo -S ./uinput-touch 1920 1080 < tap.script >/dev/null 2>&1
pkill -x mousepad
# st scrollback by touch
st -e sh -c 'seq 1 300; exec sh' & sleep 2
echo "$P" | sudo -S ./uinput-touch 1920 1080 < st.script > marks2.log 2>/dev/null
{ cat marks2.log; echo "== ts.log"; cat ts.log; echo "== HPOW DONE"; } | ser
