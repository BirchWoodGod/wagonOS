#!/usr/bin/env bash
# ci/build-aarch64.sh - build the WagonOS pacman repo for ARM (aarch64) in a clean Arch Linux
# ARM system. Used by .github/workflows/aarch64.yml on GitHub's ARM runners; also works on any
# ARM Linux machine with Docker:  ./ci/build-aarch64.sh   -> ./repo (aarch64 + any packages)
set -Eeuo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
[[ "$(uname -m)" == aarch64 ]] || { echo "run this on an ARM (aarch64) machine" >&2; exit 1; }
work="${RUNNER_TEMP:-/tmp}/alarm-rootfs"; mkdir -p "$work"
url=http://os.archlinuxarm.org/os/ArchLinuxARM-aarch64-latest.tar.gz

# Arch Linux ARM's root filesystem, checked against its build key (the mirror is http only).
# Key: https://archlinuxarm.org/about/package-signing ("Arch Linux ARM Build System")
key=68B3537F39A313B3E574D06777193F152BDBE6A6
curl -fsSL --retry 3 -o "$work/alarm.tar.gz" "$url"
curl -fsSL --retry 3 -o "$work/alarm.tar.gz.sig" "$url.sig"
export GNUPGHOME="$work/gnupg"; mkdir -p -m700 "$GNUPGHOME"
curl -fsSL --retry 3 "https://keyserver.ubuntu.com/pks/lookup?op=get&options=mr&search=0x$key" | gpg -q --import
gpg --status-fd 1 --verify "$work/alarm.tar.gz.sig" "$work/alarm.tar.gz" 2>/dev/null \
	| grep -q "^\[GNUPG:\] VALIDSIG $key " || { echo "Arch Linux ARM rootfs: bad signature" >&2; exit 1; }
docker import "$work/alarm.tar.gz" wagonos-alarm:latest >/dev/null

docker run --rm -v "$HERE:/src" -e HOST_UID="$(id -u)" -e HOST_GID="$(id -g)" wagonos-alarm:latest bash -Eeuo pipefail -c '
	# containers: no free-space check, no pacman sandbox; the kernel isn'\''t needed
	sed -i -e "s/^CheckSpace/#CheckSpace/" -e "s/^#DisableSandbox/DisableSandbox/" /etc/pacman.conf
	pacman-key --init >/dev/null 2>&1
	pacman-key --populate archlinuxarm >/dev/null 2>&1
	pacman -Rdd --noconfirm linux-aarch64 linux-firmware >/dev/null 2>&1 || true
	pacman -Syu --noconfirm --needed base-devel git python libx11 libxft libxinerama libxext \
		libxrandr imlib2 fontconfig freetype2 libxcrypt ncurses libxi libxtst libxss >/dev/null
	useradd -m builder
	chown -R builder /src
	su builder -c "cd /src && ./build-repo.sh"
	chown -R "$HOST_UID:$HOST_GID" /src
'

# every package file must be in the index, and nothing built for x86_64
cd "$HERE/repo"
files=$(ls -1 ./*.pkg.tar.* | wc -l)
indexed=$(tar -tzf wagonos.db.tar.gz | grep -c '/desc$')
echo "packages: $files files, $indexed in wagonos.db"
(( files == indexed )) || { echo "wagonos.db doesn't list every package" >&2; exit 1; }
! ls ./*-x86_64.pkg.tar.* >/dev/null 2>&1 || { echo "x86_64 packages in an ARM build" >&2; exit 1; }

