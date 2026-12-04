#!/bin/bash
# before logging out: keep the screen turned left (like the AYANEO), pretend the Handheld bundle
# (wagon-osk) is there, remove the test devices, then log out
B=http://10.0.2.2:8768; L=/tmp/t4a.log; exec > $L 2>&1
echo wagontest | sudo -S -v 2>/dev/null
out=$(xrandr --current | awk '$2=="connected"{print $1; exit}')
wagon-display set $out --rotate left --yes; cat ~/.config/wagonos/displays.conf
timeout 2 sh -c 'echo quit > /tmp/ftcs'; timeout 2 sh -c 'echo quit > /tmp/pad'; sleep 1
printf '#!/bin/sh\nexit 0\n' | sudo tee /usr/bin/wagon-osk >/dev/null; sudo chmod 755 /usr/bin/wagon-osk
rm -f ~/.config/wagonos/pad.conf
: > ~/.cache/wagon/touch.log; : > ~/.cache/wagon/tscroll.log; : > ~/.cache/wagon/session.log; : > ~/.cache/wagon/pad.log
curl -sT $L $B/t4a.log
pkill -x dwm
