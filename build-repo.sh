#!/usr/bin/env bash
# build-repo.sh - (for Claude/maintenance) rebuild the WagonOS pacman repo in ./repo.
# No root needed. Bump pkgrel in a package's PKGBUILD before rebuilding it, so pacman
# sees an update. Then on the PC: sudo pacman -Syu  (or Super+S -> Update system).
set -Eeuo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
cd "$HERE"
# compile the suckless programs (make only rebuilds what changed) and copy them in
for b in dwm st slstatus slock dmenu; do
	make -s -C "suckless/$b" >/dev/null
	install -m755 "suckless/$b/$b" "packages/wagonos-desktop/$b"
done
for w in doomfire xmatrix xcolormix xgameoflife xblackhole xstarfield xrain xfireflies; do
	make -s -C "suckless/wallpapers/$w" >/dev/null
	install -m755 "suckless/wallpapers/$w/$w" "packages/wagonos-desktop/$w"
done
# touch scrolling daemon and the idle-time tool (wagon-power)
make -s -C suckless/wagon-touch check >/dev/null
make -s -C suckless/wagon-touch >/dev/null
install -m755 suckless/wagon-touch/wagon-tscroll suckless/wagon-touch/wagon-idle packages/wagonos-desktop/
install -m644 suckless/wallpapers/xblackhole/ATTRIBUTION packages/wagonos-desktop/xblackhole-ATTRIBUTION
# (.pkg.tar.zst everywhere: Arch Linux ARM's makepkg.conf would make .pkg.tar.xz)
export PKGDEST="$HERE/repo" SRCDEST="$HERE/build/src" BUILDDIR="$HERE/build" PKGEXT=.pkg.tar.zst
mkdir -p "$PKGDEST" "$SRCDEST"
for p in oh-my-posh wagonos-desktop wagonos-settings wagonos-bundles; do
	(cd "packages/$p" && makepkg -f -d --noconfirm >/dev/null)
	echo "built $p"
done
# The artwork sources aren't in git (see packages/wagonos-art/PKGBUILD). Without them,
# reuse the published art packages from the GitHub "repo" release.
if [[ -f packages/wagonos-art/win7-icons.tar.gz && -f packages/wagonos-art/modeseven-font.zip ]]; then
	(cd packages/wagonos-art && makepkg -f -d --noconfirm >/dev/null)
	echo "built wagonos-art"
else
	(source packages/wagonos-art/PKGBUILD
	 for n in "${pkgname[@]}"; do
		f="$n-$pkgver-$pkgrel-any.pkg.tar.zst"
		[[ -f "repo/$f" ]] || curl -fsSL --max-time 300 -o "repo/$f" \
			"https://github.com/BirchWoodGod/wagonOS/releases/download/repo/$f"
	 done)
	echo "fetched wagonos-art (prebuilt; artwork sources not present)"
fi
# keep only the newest file of each package, then rebuild the index
mapfile -t names < <(for d in packages/*/; do (source "$d/PKGBUILD" && printf '%s\n' "${pkgname[@]}"); done)
for p in "${names[@]}"; do
	mapfile -t files < <(ls -1t repo/"$p"-[0-9]*.pkg.tar.zst 2>/dev/null)
	if (( ${#files[@]} > 1 )); then rm -f -- "${files[@]:1}"; fi
done
rm -f repo/wagonos.db* repo/wagonos.files*
repo-add -q repo/wagonos.db.tar.gz repo/*.pkg.tar.zst
ls -1 repo
