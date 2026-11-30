#!/usr/bin/env bash
# Test the WagonOS ISO in a virtual machine (no root; uses KVM).
#   ./iso/test-vm.sh install [uefi|bios]   hands-free install onto build/vm/disk-<mode>.qcow2
#   ./iso/test-vm.sh boot    [uefi|bios]   boot the installed disk, log in, take screenshots
#   ./iso/test-vm.sh showcase                README screenshots at 1920x1080: boots a throwaway copy
#                                            of the installed UEFI disk, updates it from GitHub first
# shellcheck disable=SC2054  # qemu options contain commas on purpose
set -Eeuo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
VM="$(dirname "$HERE")/build/vm"
action="${1:-install}" mode="${2:-uefi}"
iso="$(find "$HERE/out" -maxdepth 1 -name 'wagonos-*.iso' -printf '%T@ %p\n' 2>/dev/null | sort -rn | head -n1 | cut -d' ' -f2-)"
disk="$VM/disk-$mode.qcow2"
mkdir -p "$VM"
fw=()
if [[ "$mode" == uefi ]]; then
	[[ -f "$VM/vars-$mode.fd" ]] || cp /usr/share/edk2/x64/OVMF_VARS.4m.fd "$VM/vars-$mode.fd"
	fw=(-drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/x64/OVMF_CODE.4m.fd
	    -drive if=pflash,format=raw,file="$VM/vars-$mode.fd")
fi
mon="$VM/mon-$mode.sock"
qemu_base=(qemu-system-x86_64 -enable-kvm -cpu host -m 6144 -smp 4 "${fw[@]}"
	-drive file="$disk",if=virtio,format=qcow2 -nic user,model=virtio-net-pci
	-vga virtio -display none -monitor unix:"$mon",server,nowait -serial file:"$VM/serial-$mode.log")
monitor() { python3 -I - "$mon" "$*" <<'PY'
import socket, sys, time
s = socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); time.sleep(0.2); s.recv(65536)
s.sendall((sys.argv[2] + "\n").encode()); time.sleep(0.6); s.close()
PY
}
shot() { monitor "screendump $VM/$1.ppm"; sleep 1; magick "$VM/$1.ppm" "$VM/$1.png" && rm -f "$VM/$1.ppm"; echo "screenshot: $VM/$1.png"; }
keys() {   # all keys over one monitor connection, ~25 per second
	python3 -I - "$mon" "$@" <<'PY'
import socket, sys, time
s = socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); time.sleep(0.2); s.recv(65536)
for k in sys.argv[2:]:
    s.sendall(("sendkey %s\n" % k).encode()); time.sleep(0.04)
time.sleep(0.3); s.close()
PY
}
type_text() {
	local c t="$1" i k=()
	for (( i = 0; i < ${#t}; i++ )); do
		c="${t:i:1}"
		case "$c" in
			[a-z0-9]) k+=("$c") ;; [A-Z]) k+=("shift-${c,,}") ;; ' ') k+=(spc) ;; -) k+=(minus) ;; _) k+=(shift-minus) ;;
			.) k+=(dot) ;; /) k+=(slash) ;; \;) k+=(semicolon) ;; '|') k+=(shift-backslash) ;; '>') k+=(shift-dot) ;;
			'&') k+=(shift-7) ;; =) k+=(equal) ;; '*') k+=(shift-8) ;; ':') k+=(shift-semicolon) ;; *) ;;
		esac
	done
	keys "${k[@]}"
}

case "$action" in
install)
	[[ -n "$iso" ]] || { echo "no ISO in $HERE/out"; exit 1; }
	rm -f "$disk"; qemu-img create -q -f qcow2 "$disk" 40G
	printf '%s\n' "DISK=/dev/vda" "HOSTNAME=wagontest" "USERNAME=wagon" "PASSWORD=wagontest" \
		"TIMEZONE=America/Chicago" "KEYMAP=us" "BUNDLES=${BUNDLES:-}" > "$VM/answers"
	: > "$VM/serial-$mode.log"
	echo "installing ($mode) from $(basename "$iso") ..."
	timeout 3600 "${qemu_base[@]}" -cdrom "$iso" -boot d -fw_cfg name=opt/wagonos/answers,file="$VM/answers" \
		-fw_cfg name=opt/wagonos/installer,file="$HERE/profile/airootfs/usr/local/bin/wagon-install" &
	pid=$!
	sleep 60; shot "install-$mode-boot"
	wait "$pid" || true
	grep -a "WAGONOS-" "$VM/serial-$mode.log" | tail -n 20
	if grep -aq "WAGONOS-INSTALL-OK" "$VM/serial-$mode.log"; then echo "INSTALL OK ($mode)"; else echo "INSTALL FAILED ($mode)"; exit 1; fi
	;;
guided)   # the interactive installer, a screenshot of every screen (installs onto disk-guided)
	[[ -n "$iso" ]] || { echo "no ISO in $HERE/out"; exit 1; }
	disk="$VM/disk-guided.qcow2"; rm -f "$disk"; qemu-img create -q -f qcow2 "$disk" 40G
	qemu_base=("${qemu_base[@]/file=$VM\/disk-$mode.qcow2,/file=$disk,}")
	# fresh firmware settings too, so an old boot entry can't come before the ISO
	[[ "$mode" == uefi ]] && cp /usr/share/edk2/x64/OVMF_VARS.4m.fd "$VM/vars-guided.fd"
	qemu_base=("${qemu_base[@]/file=$VM\/vars-$mode.fd/file=$VM/vars-guided.fd}")
	"${qemu_base[@]}" -cdrom "$iso" -boot d -fw_cfg name=opt/wagonos/installer,file="$HERE/profile/airootfs/usr/local/bin/wagon-install" &
	pid=$!
	sleep 50; shot guided-01-welcome
	keys ret; sleep 6;  shot guided-02-keyboard
	keys ret; sleep 2;  shot guided-03-disk
	keys ret; sleep 2;  shot guided-04-confirm-erase
	type_text vda; keys ret; sleep 2; shot guided-05-timezone
	type_text chic; sleep 2; keys ret; sleep 2; shot guided-06-computer-name
	keys ret; sleep 2;  shot guided-07-username
	type_text wagon; keys ret; sleep 2; shot guided-08-password
	type_text wagontest; keys ret; sleep 1; type_text wagontest; keys ret; sleep 2; shot guided-09-bundles
	keys x; sleep 1; keys ret; sleep 2; shot guided-10-summary          # x: no extras, for a quick install
	keys left; sleep 1; keys ret; sleep 40; shot guided-11-installing
	# finished when the disk is big (packages written) and has stopped growing for a minute
	last=0 same=0
	for _ in $(seq 1 80); do
		sleep 15
		size=$(stat -c %s "$disk")
		if (( size == last && size > 2000000000 )); then same=$((same + 1)); else same=0; fi
		last=$size
		(( same >= 4 )) && break
	done
	shot guided-12-done
	monitor quit; wait "$pid" 2>/dev/null || true
	;;
boot)
	"${qemu_base[@]}" -boot c &
	pid=$!
	sleep 45; shot "boot-$mode-ly"
	# Ly starts in the login field on the very first boot, and in the password field once it
	# remembers the user. Clear both by typing the user name only when the login is empty.
	if [[ ! -f "$VM/ly-remembers-$mode" ]]; then type_text wagon; sleep 1; keys down; sleep 1; fi
	type_text wagontest; sleep 1; keys ret
	touch "$VM/ly-remembers-$mode"
	sleep 20; shot "boot-$mode-desktop"
	keys meta_l-p; sleep 3; shot "boot-$mode-launcher"; keys esc; sleep 1
	keys meta_l-shift-ret; sleep 6; shot "boot-$mode-terminal"
	if [[ -n "${VM_CMD:-}" ]]; then type_text "$VM_CMD"; keys ret; sleep "${VM_WAIT:-4}"; shot "boot-$mode-cmd"; fi
	monitor quit; wait "$pid" 2>/dev/null || true
	;;
showcase)   # README screenshots (docs/screenshots/), on a throwaway overlay of disk-uefi
	[[ -f "$VM/disk-uefi.qcow2" ]] || { echo "install first: $0 install uefi"; exit 1; }
	disk="$VM/disk-showcase.qcow2"; rm -f "$disk"
	qemu-img create -q -f qcow2 -b "$VM/disk-uefi.qcow2" -F qcow2 "$disk"
	cp "$VM/vars-uefi.fd" "$VM/vars-showcase.fd"
	mode=showcase
	fw=(-drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/x64/OVMF_CODE.4m.fd
	    -drive if=pflash,format=raw,file="$VM/vars-showcase.fd")
	mon="$VM/mon-showcase.sock"
	qemu-system-x86_64 -enable-kvm -cpu host -machine q35 -m 6144 -smp 4 "${fw[@]}" \
		-drive file="$disk",if=virtio,format=qcow2 -nic user,model=virtio-net-pci \
		-device virtio-vga,xres=1920,yres=1080 -display none \
		-monitor unix:"$mon",server,nowait -serial file:"$VM/serial-showcase.log" -boot c &
	pid=$!
	sleep 45
	if [[ ! -f "$VM/ly-remembers-uefi" ]]; then type_text wagon; sleep 1; keys down; sleep 1; fi
	type_text wagontest; sleep 1; keys ret; sleep 20
	# bring it up to date (the WagonOS packages from the GitHub release), then log in afresh
	keys meta_l-shift-ret; sleep 5
	type_text "sudo pacman -Syu --noconfirm"; keys ret; sleep 4; type_text wagontest; keys ret
	sleep "${VM_UPDATE_WAIT:-240}"; shot showcase-update
	type_text "exit"; keys ret; sleep 2
	keys meta_l-shift-q; sleep 8; shot showcase-01-login
	type_text wagontest; sleep 1; keys ret; sleep 25
	shot showcase-02-desktop
	keys meta_l-shift-ret; sleep 6; shot showcase-03-terminal
	keys meta_l-shift-ret; sleep 4; type_text "htop"; keys ret; sleep 4; shot showcase-04-tiled
	keys q; sleep 1; keys meta_l-shift-c; sleep 1; keys meta_l-shift-c; sleep 2
	keys meta_l-p; sleep 3; shot showcase-05-launcher; keys esc; sleep 1
	keys meta_l-s; sleep 3; shot showcase-06-settings
	keys ret; sleep 3; shot showcase-07-appearance; keys esc; sleep 1
	keys meta_l-slash; sleep 3; shot showcase-08-shortcuts; keys esc; sleep 1
	keys meta_l-e; sleep 6; shot showcase-09-files; keys meta_l-shift-c; sleep 1
	monitor quit; wait "$pid" 2>/dev/null || true
	;;
esac
