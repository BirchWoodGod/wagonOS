#!/usr/bin/env bash
# release.sh - publish WagonOS on GitHub (BirchWoodGod/wagonOS) with the gh CLI.
#   ./release.sh repo   upload the package repo to the "repo" release (installed systems
#                       update from it); package files no longer in ./repo are removed there.
#                       A repo built on ARM goes to "repo-aarch64" instead (Apple Silicon Macs;
#                       GitHub Actions does that one, see .github/workflows/aarch64.yml)
#   ./release.sh iso    publish the newest ISO in iso/out as release v<date> (+ SHA-256)
set -Eeuo pipefail
GH_REPO=BirchWoodGod/wagonOS
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
if ! command -v gh >/dev/null || ! gh auth status >/dev/null 2>&1; then die "log in first: gh auth login"; fi

case "${1:-}" in
repo)
	cd "$HERE/repo"
	[[ -f wagonos.db.tar.gz ]] || die "no package repo; run ./build-repo.sh"
	# x86_64 PCs update from "repo", ARM Macs from "repo-aarch64"; never mix the two.
	tag=repo title="WagonOS package repo"
	if compgen -G '*-aarch64.pkg.tar.zst' >/dev/null; then
		! compgen -G '*-x86_64.pkg.tar.zst' >/dev/null || die "./repo has both x86_64 and aarch64 packages"
		tag=repo-aarch64 title="WagonOS package repo (ARM: Apple Silicon Macs)"
	fi
	stage="$(mktemp -d)"; trap 'rm -rf "$stage"' EXIT
	cp wagonos.db.tar.gz "$stage/wagonos.db"        # pacman asks for these exact names
	cp wagonos.files.tar.gz "$stage/wagonos.files"
	if ! gh release view "$tag" -R "$GH_REPO" >/dev/null 2>&1; then
		gh release create "$tag" -R "$GH_REPO" --title "$title" --latest=false \
			--notes "pacman repo for installed WagonOS systems. Not a download: installed systems get updates from here automatically." >/dev/null
	fi
	gh release upload "$tag" -R "$GH_REPO" --clobber "$stage/wagonos.db" "$stage/wagonos.files" ./*.pkg.tar.zst
	# remove packages that are no longer in the repo (older versions)
	mapfile -t remote < <(gh release view "$tag" -R "$GH_REPO" --json assets --jq '.assets[].name')
	for a in "${remote[@]}"; do
		[[ "$a" == wagonos.db || "$a" == wagonos.files || -f "$a" ]] || gh release delete-asset "$tag" "$a" -R "$GH_REPO" -y
	done
	echo "$tag release updated: https://github.com/$GH_REPO/releases/tag/$tag"
	;;
iso)
	iso="$(find "$HERE/iso/out" -maxdepth 1 -name 'wagonos-*.iso' -printf '%T@ %p\n' | sort -rn | head -n1 | cut -d' ' -f2-)"
	[[ -n "$iso" ]] || die "no ISO in iso/out"
	tag="v$(basename "$iso" | sed -E 's/^wagonos-([0-9.]+)-.*/\1/')"
	sum="$iso.sha256"; (cd "$(dirname "$iso")" && sha256sum "$(basename "$iso")") > "$sum"
	gh release view "$tag" -R "$GH_REPO" >/dev/null 2>&1 && die "release $tag already exists"
	gh release create "$tag" -R "$GH_REPO" --title "WagonOS ${tag#v}" --notes "$(cat <<NOTES
WagonOS ${tag#v}: dwm + Ly on Manjaro, installed and updated with pacman.

**Install:** write the ISO to a USB stick (e.g. with Ventoy or \`dd\`), boot it, and follow the
installer. It erases the disk you choose (you type its name to confirm). Needs internet.

SHA-256: \`$(cut -d' ' -f1 "$sum")\`
NOTES
)" "$iso" "$sum"
	echo "ISO released: https://github.com/$GH_REPO/releases/tag/$tag"
	;;
*) sed -n '2,5p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
