#!/bin/bash
# tests/touch/vm-startup-test.sh - touch scrolling starts by itself (dwm -> wagon-helpers -> wagon-touch watch
# -> wagon-tscroll), with an "FTCS1000:00 2808:1015" touchscreen (uinput-ftcs.py) and the screen turned left.
# TEST VMs ONLY. Runs after the packages are served on :8768 and /tmp/ftcs is fed by uinput-ftcs.py
# (see vm-login-test-*.sh for the fresh-login variant). Results: /tmp/t2.log
B=http://10.0.2.2:8768; L=/tmp/t2.log; exec > $L 2>&1
d=~/ayapad; cd $d
for f in wagonos-desktop-1.0.0-24-x86_64.pkg.tar.zst wagonos-settings-1.0.0-41-any.pkg.tar.zst; do curl -fsO $B/$f; done
echo wagontest | sudo -S -v 2>/dev/null
shot() { sleep 1.5; echo "$1" > /tmp/$1.ready; curl -sT /tmp/$1.ready $B/$1.ready; sleep 4; }
procs() { ps -eo pid,args | grep -E 'wagon-touch|wagon-tscroll|onboard|wagon-pad' | grep -v grep | sed 's/^/   /'; }
mat() { for id in $(wagon-touch list | cut -f1); do echo "  matrix $id: $(xinput list-props $id | grep 'Coordinate Transformation Matrix' | sed 's/.*:\s*//')"; done; }
waitfor() { local t0=$(date +%s); for i in $(seq 1 25); do pgrep -x "$1" >/dev/null && break; sleep 0.5; done; echo "  $1 running after $(( $(date +%s) - t0 )) s: $(pgrep -x $1 | tr '\n' ' ')"; }
pkill -f '^/bin/bash /usr/s?bin/wagon-touch watch$'; pkill -x wagon-tscroll; pkill -x onboard; sleep 1
: > ~/.cache/wagon/touch.log; : > ~/.cache/wagon/tscroll.log
echo "== reinstall the fixed packages (dwm reloads)"
sudo pacman -U --noconfirm ./wagonos-desktop-1.0.0-24-x86_64.pkg.tar.zst ./wagonos-settings-1.0.0-41-any.pkg.tar.zst 2>&1 | tail -1
waitfor wagon-tscroll; sleep 5; procs; mat
echo "== who resets the matrix? map, then start Onboard"
pkill -x onboard; sleep 1; wagon-touch map; mat; setsid -f onboard >/dev/null 2>&1; sleep 3; echo "  after onboard:"; mat; sleep 4; echo "  after the watcher's next round:"; mat
grep -i "reset" ~/.cache/wagon/touch.log
echo "== doctor"; pkill -x onboard; wagon touch doctor; echo "exit $?"
st -g 120x40 -e sh -c 'wagon touch doctor; sleep 25' & sleep 3; shot touch-doctor-on; pkill -f 'sleep 25'
echo "== scrolling at rotation left"
./evlog plain 0 0 1920 1080 > plain.log & ev=$!; sleep 1
echo "mark down" >> plain.log; echo "drag 0.30 0.5 0.75 0.5 400" > /tmp/ftcs; sleep 2
echo "mark up" >> plain.log; echo "drag 0.75 0.5 0.30 0.5 400" > /tmp/ftcs; sleep 2
echo "mark tap" >> plain.log; echo "tap 0.5 0.5" > /tmp/ftcs; sleep 1.5
kill $ev; awk '/^mark/{m=$2} $2=="press"{c[m" "$3]++} END{for(k in c) print "  " k ": " c[k]}' plain.log | sort
echo "== broken on purpose: watcher and tscroll stopped"
pkill -f '^/bin/bash /usr/s?bin/wagon-touch watch$'; pkill -x wagon-tscroll; pkill -x onboard; sleep 1
wagon touch doctor | tail -n 25; echo "exit $?"
st -g 120x40 -e sh -c 'wagon touch doctor; sleep 25' & sleep 3; shot touch-doctor-off; pkill -f 'sleep 25'
echo "== dwm reload brings them back (what an update does)"
pkill -HUP -x dwm; waitfor wagon-tscroll; procs
echo "== tscroll killed: the watcher restarts it"; pkill -x wagon-tscroll; waitfor wagon-tscroll
echo "== watcher killed, then: wagon touch start"; pkill -f '^/bin/bash /usr/s?bin/wagon-touch watch$'; sleep 1; wagon touch start; procs
echo "== touch.log"; cat ~/.cache/wagon/touch.log; echo "== tscroll.log"; cat ~/.cache/wagon/tscroll.log; echo "== session.log"; cat ~/.cache/wagon/session.log
echo "== Settings -> Touch screen (screenshot)"; pkill -x onboard
setsid -f wagon-settings; sleep 2; ./typer "Touch screen"; ./press Return; sleep 1.5; shot settings-touch
./press Escape; sleep 0.5; ./press Escape
echo "== done"; curl -sT $L $B/t2.log
