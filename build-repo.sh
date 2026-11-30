#!/usr/bin/env bash
# build-repo.sh - (for Claude/maintenance) rebuild the WagonOS pacman repo in ./repo.
# No root needed. Bump pkgrel in a package's PKGBUILD before rebuilding it, so pacman
# sees an update. Then on the PC: sudo pacman -Syu  (or Super+S -> Update system).
set -Eeuo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
cd "$HERE"
for b in dwm st slstatus slock dmenu; do
	[[ -x "suckless/$b/$b" ]] || { echo "build suckless/$b first (make)" >&2; exit 1; }
	install -m755 "suckless/$b/$b" "packages/wagonos-desktop/$b"
done
for w in doomfire xmatrix xcolormix xgameoflife xblackhole xstarfield xrain xfireflies; do
	[[ -x "suckless/wallpapers/$w/$w" ]] || { echo "build suckless/wallpapers/$w first (make)" >&2; exit 1; }
	install -m755 "suckless/wallpapers/$w/$w" "packages/wagonos-desktop/$w"
done
install -m644 suckless/wallpapers/xblackhole/ATTRIBUTION packages/wagonos-desktop/xblackhole-ATTRIBUTION
export PKGDEST="$HERE/repo" SRCDEST="$HERE/build/src" BUILDDIR="$HERE/build"
mkdir -p "$PKGDEST" "$SRCDEST"
for p in oh-my-posh wagonos-desktop wagonos-settings wagonos-bundles wagonos-art; do
	(cd "packages/$p" && makepkg -f -d --noconfirm >/dev/null)
	echo "built $p"
done
# keep only the newest file of each package, then rebuild the index
for p in oh-my-posh wagonos-desktop wagonos-settings wagonos-gaming wagonos-creator wagonos-dev wagonos-chat wagonos-handheld wagonos-win7-icons ttf-modeseven; do
	mapfile -t files < <(ls -1t repo/"$p"-[0-9]*.pkg.tar.zst 2>/dev/null)
	if (( ${#files[@]} > 1 )); then rm -f -- "${files[@]:1}"; fi
done
rm -f repo/wagonos.db* repo/wagonos.files*
repo-add -q repo/wagonos.db.tar.gz repo/*.pkg.tar.zst
ls -1 repo
