#!/usr/bin/env bash
# Build the WagonOS ISO.   sudo pacman -S --needed archiso && sudo ./iso/build-iso.sh
# Output: iso/out/wagonos-<date>-x86_64.iso
set -Eeuo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
TOP="$(dirname "$HERE")"
die() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }
trap 'die "a command failed on line $LINENO"' ERR

(( EUID == 0 )) || die "run it with sudo:  sudo $0"
# On GitHub Actions (CI=true) it runs as root in a container, with no sudo user.
[[ -n "${SUDO_USER:-}" || "${CI:-}" == true ]] || die "run it with sudo from your own account"
command -v mkarchiso >/dev/null || die "archiso isn't installed:  sudo pacman -S archiso"
[[ -f "$TOP/repo/wagonos.db.tar.gz" ]] || die "build the WagonOS packages first (./build-repo.sh)"
# the installer's pacman opens wagonos.db (repo-add makes it a link to the .tar.gz)
[[ -f "$TOP/repo/wagonos.db" ]] || die "repo/wagonos.db is missing (./build-repo.sh makes it)"

# The installer installs WagonOS from a copy of the repo inside the live system.
dest="$HERE/profile/airootfs/opt/wagonos/repo"
mkdir -p "$dest"
find "$dest" -mindepth 1 -maxdepth 1 -type f -delete       # only files directly in that one folder
cp "$TOP"/repo/*.pkg.tar.zst "$TOP"/repo/wagonos.db* "$TOP"/repo/wagonos.files* "$dest/"

work="$(mktemp -d /var/tmp/wagonos-iso.XXXXXX)"            # archiso's scratch space, removed by -r
out="$HERE/out"
mkdir -p "$out"
mkarchiso -v -r -w "$work" -o "$out" "$HERE/profile"
[[ -z "${SUDO_USER:-}" ]] || chown -R "$SUDO_USER:" "$out" "$dest"
echo
ls -lh "$out"/*.iso
