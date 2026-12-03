#!/bin/bash
# AppImage folder test. Runs INSIDE the WagonOS test VM as user wagon, in the X session.
# Serve this file, the packages and AppImages built with mk-synth.py (v1-v3 of "Synth Notes"
# with update info zsync|http://10.0.2.2:8766/Synth_Notes-latest-x86_64.AppImage.zsync, and
# bare-tool_v3.1 with --no-desktop --no-icon) on port 8766 (see DUMP/WAGONOS.md).
B=http://10.0.2.2:8766; L=~/apps.log; exec > $L 2>&1 < /dev/null
P=wagontest; d=~/apptest; mkdir -p $d; cd $d
echo $P | sudo -S -v 2>/dev/null
section() { echo; echo "=================== $*"; }
E=~/.local/share/applications; A=~/Applications
entry() { grep -h -E '^(Name|Exec|Icon|X-AppImage-Version)=' $E/wagon-appimage-*.desktop 2>/dev/null | sed 's/^/    /'; }
inlauncher() { j4-dmenu-desktop --no-generic --dmenu="cat > $d/j4list; true" </dev/null >/dev/null 2>&1; echo "  launcher lists: $(grep -iE 'synth|bare|appimagetool' $d/j4list | tr '\n' ',')"; }
up() { curl -sT "$L" $B/apps.log >/dev/null; }

section "install packages"
for f in wagonos-settings-1.0.0-40-any.pkg.tar.zst wagonos-desktop-1.0.0-22-x86_64.pkg.tar.zst; do curl -fsO $B/$f; done
pacman -Q fuse2 fuse3 squashfs-tools 2>&1
sudo pacman -Sy --noconfirm >/dev/null 2>&1
sudo pacman -U --noconfirm ./wagonos-settings-1.0.0-40-any.pkg.tar.zst ./wagonos-desktop-1.0.0-22-x86_64.pkg.tar.zst 2>&1 | grep -E 'upgrading|installing|error|warning'
pacman -Q wagonos-settings wagonos-desktop fuse2 fuse3 squashfs-tools
echo "skel: $(ls -d /etc/skel/Applications)"

section "login helpers: folder, bookmark, service"
pkill -f '^/usr/bin/python3 -I /usr/bin/wagon-apps watch'; sleep 0.3
wagon-autostart; sleep 2
echo "  ~/Applications: $(ls -ld $A | cut -c1-10)"
echo "  bookmark: $(grep Applications ~/.config/gtk-3.0/bookmarks)"
echo "  service: $(systemctl --user is-active wagon-apps.service)  watchers: $(pgrep -fc 'wagon-apps watch')"
wagon-autostart; sleep 2; echo "  after 2nd autostart, watchers: $(pgrep -fc 'wagon-apps watch')"
echo "  service DISPLAY: $(systemctl --user show-environment | grep ^DISPLAY)"
up

section "drop v1 (curl downloads straight into ~/Applications)"
curl -s --limit-rate 300k -o $A/Synth_Notes-1.0-x86_64.AppImage $B/Synth_Notes-1.0-x86_64.AppImage &
cp=$!; sleep 1.2; echo "  while downloading: size=$(stat -c %s $A/Synth_Notes-1.0-x86_64.AppImage) entries: $(ls $E | grep -c wagon-appimage)"
wait $cp; sleep 4
ls -l $A; entry; inlauncher
echo "  executable: $(test -x $A/Synth_Notes-1.0-x86_64.AppImage && echo yes)"

section "launch through the launcher (j4 picks the entry, FUSE mount)"
rm -f ~/appimage-ran.log
j4-dmenu-desktop --no-generic --term=st --dmenu="grep -m1 '^Synth Notes'" </dev/null >/dev/null 2>&1; sleep 2
echo "  ran: $(cat ~/appimage-ran.log)"
up

section "no FUSE: fallback (extract and run)"
rm -f ~/appimage-ran.log
WAGON_APPS_NOFUSE=1 wagon-apps run $A/Synth_Notes-1.0-x86_64.AppImage nofuse-arg; echo "  ran: $(cat ~/appimage-ran.log)"

section "replace: v2 next to v1, then v1 deleted"
curl -s -o $A/Synth_Notes-2.0-x86_64.AppImage $B/Synth_Notes-2.0-x86_64.AppImage; sleep 4
entry; wagon-apps list
rm $A/Synth_Notes-1.0-x86_64.AppImage; sleep 3; wagon-apps list; entry
up

section "update from the embedded update info (zsync header, SHA-1 checked)"
wagon apps check
wagon apps update -y
ls $A; entry
rm -f ~/appimage-ran.log; wagon-apps run "$(ls $A/Synth_Notes-*.AppImage)"; cat ~/appimage-ran.log
up

section "sandbox on"
wagon apps sandbox synth on; wagon apps list
rm -f ~/sb-home-test ~/Downloads/sb-dl-test
WAGON_TEST_MARK=~/Downloads/sb-mark wagon-apps run "$(ls $A/Synth_Notes-*.AppImage)"
echo "  outside: home file $(ls ~/sb-home-test 2>&1 | grep -c 'No such') (1 = not created), downloads file: $(ls ~/Downloads/sb-dl-test 2>&1)"
echo "  sandbox config dir: $(find ~/.local/share/wagon/appimages/sandbox -name c)"
echo "  mounts left: $(grep -c '.mount_' /proc/mounts)"
wagon apps sandbox synth off
up

section "no .desktop, no icon"
cp_t() { curl -s -o "$A/$1" "$B/$1"; }
cp_t bare-tool_v3.1.AppImage; sleep 4; entry; inlauncher
wagon-apps run $A/bare-tool_v3.1.AppImage; tail -1 ~/appimage-ran.log

section "wagon list / remove"
wagon list | grep -E 'AppImage|wagonos-settings'
wagon -y remove bare-tool; sleep 3; entry; inlauncher

section "delete: entry and icon gone"
rm $A/Synth_Notes-*.AppImage; sleep 3; echo "  entries: $(ls $E | grep -c wagon-appimage)  icons: $(ls ~/.local/share/wagon/appimages/icons | wc -l)"; inlauncher
up

section "real AppImage from the catalog: wagon install appimagetool (pacman first, then AppImageHub)"
wagon -y install appimagetool 2>&1 | grep -v '%'
sleep 3; entry; inlauncher
wagon-apps run $A/appimagetool-x86_64.AppImage --version 2>&1 | tail -2
wagon apps check appimagetool
up

section "settings menu"
cat > ~/fm-print <<'M'
#!/bin/bash
p=""; while [[ $# -gt 0 ]]; do [[ $1 == -p ]] && p=$2; shift; done
echo "MENU[$p]:"; sed 's/^/    /'; exit 1
M
chmod +x ~/fm-print; WAGON_MENU=~/fm-print wagon-settings
cat > ~/fm <<'M'
#!/bin/bash
opts="$(cat)"; p=""; while [[ $# -gt 0 ]]; do [[ $1 == -p ]] && p=$2; shift; done
a="$(head -n1 ~/answers)"; sed -i 1d ~/answers; echo "MENU[$p]: $(tr '\n' '|' <<< "$opts")"
[[ -z "$a" ]] && exit 1; grep -m1 -- "$a" <<< "$opts" || exit 1
M
chmod +x ~/fm
printf '%s\n' "^AppImages" "^appimagetool" "^Sandbox: off" "" > ~/answers; WAGON_MENU=~/fm wagon-settings
echo "  sandbox now: $(wagon apps sandbox appimagetool)"
printf '%s\n' "^AppImages" "^appimagetool" "^Sandbox: on" "" > ~/answers; WAGON_MENU=~/fm wagon-settings
echo "  sandbox now: $(wagon apps sandbox appimagetool)"

section "Downloads: a new AppImage offers 'Move to Applications?'; file manager handler"
echo "  mime: $(xdg-mime query filetype $A/appimagetool-x86_64.AppImage) default: $(xdg-mime query default application/vnd.appimage)"
curl -s -o ~/Downloads/Synth_Notes-2.0-x86_64.AppImage.part $B/Synth_Notes-2.0-x86_64.AppImage; mv ~/Downloads/Synth_Notes-2.0-x86_64.AppImage.part ~/Downloads/Synth_Notes-2.0-x86_64.AppImage
sleep 3; echo "  notification shown (see screenshot apps-dl-offer)"
echo DONE; up
