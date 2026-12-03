#!/usr/bin/env bash
# WagonOS setup: turn an existing Manjaro install into WagonOS.
# Also runs on Arch Linux ARM (Apple Silicon Macs with Asahi Linux, see README). There the
# packages come from the "repo-aarch64" GitHub release (built by GitHub Actions), and apps
# that don't exist for ARM are left out.
#
# Run it as yourself (NOT with sudo in front). It asks for your password once.
#
#   ./setup.sh [--dry-run] [--debloat] [--github] [--build-here]
#
#   --dry-run   show every step and command, change nothing
#   --debloat   also remove Ollama and the bloat list below (steps 4-5). Off by default:
#               it uninstalls Flatpak and all its apps, printing (CUPS), Samba/NFS, ...
#   --github    also do the GitHub steps (7-9): login, git identity, SSH key, clone repos
#   --build-here  ARM only: build the packages on this machine (./repo) instead of using the
#               repo-aarch64 release, e.g. to try changes before they're pushed. (PCs always do.)
#
# Always (needs your password):
#   1. Full system update (pacman -Syu)
#   2. Build the package repo if ./repo is missing (./build-repo.sh), add the [wagonos]
#      pacman repo and install the WagonOS packages from it
#      (oh-my-posh, wagonos-settings with the whole app list, wagonos-desktop = dwm/st/bar)
#   3. Switch dwm, st, the bar, slock, dmenu and the live wallpapers to the packaged
#      versions (older copies in /usr/local/bin are renamed *.pre-wagonos); update the Ly config;
#      turn on Ly as the login screen if no other one is set up
# Only with --debloat:
#   4. Remove Ollama completely (program, libraries, service, models, system user)
#   5. Remove bloat: VLC + plugins, SMPlayer, Audacious, Engrampa, Viewnior, Pamac, Timeshift,
#      Pidgin, Mugshot, Yelp, Galculator, gcolor3, old wallpaper packs, Matcha theme,
#      gedit, LXAppearance, Manjaro zsh config, Manjaro store plugins, toys, KDE leftovers,
#      qBittorrent, cmus, ranger, udiskie, AppImageLauncher, DisplayCAL, printing + modem support,
#      Samba/NFS tools, Flatpak with all its apps and runtimes,
#      orphaned packages (keeps clang, lld, vulkan-headers), then cleans the package cache.
#      A guard refuses to remove anything if git, zsh, flatpak, drivers, boot or other
#      protected packages would be affected. Then: package cache down to 1 version, system log
#      capped at 200 MB, 'wait for network at boot' turned off.
# Always, your home folder (only creates what's missing; never overwrites or deletes anything):
#   6. Standard folders, ~/.zshrc (if missing), 'wagon-autostart &' in ~/.xinitrc (backed up first)
# Only with --github:
#   7. GitHub login (optional, it asks) + git name/email (private GitHub noreply address)
#   8. SSH key (if missing), added to GitHub if you logged in
#   9. Re-clone your GitHub repos (+ EXTRA_REPOS) into ~/claude-workspace/github
#      (all if logged in, public ones otherwise)
#
# Safe to run again: every step checks what's already done and skips it.
# If anything fails, it stops right there and tells you the line.
set -Eeuo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
REPO="$HERE/repo"
ARM_RELEASE=https://github.com/BirchWoodGod/wagonOS/releases/download/repo-aarch64
CLONES="$HOME/claude-workspace/github"
GH_USER=BirchWoodGod      # whose public repos to clone when not logged in to GitHub
EXTRA_REPOS=(ChupathingyCE/chupathingyce)
BLOAT=(vlc smplayer wallpapers-2018 wallpapers-juhraya matcha-gtk-theme
       cantarell-fonts electron36 electron37 ffmpeg4.4 gcovr lib32-libcap libayatana-indicator
       libinstpatch litehtml0.9 mbedtls mbedtls2 mypaint-brushes1 python-build python-installer
       python-keyutils python-pkg_resources qpdf qt6-wayland quazip-qt6 simde svt-hevc uthash
       vivaldi-ffmpeg-codecs
       audacious engrampa viewnior pamac-gtk3 timeshift timeshift-autosnap-manjaro pidgin mugshot
       yelp galculator gcolor3
       gedit lxappearance cmatrix screenfetch manjaro-zsh-config xorg-twm libpamac-flatpak-plugin
       snapd-glib plasma-wayland-protocols manjaro-wallpapers-18.0
       qbittorrent cmus ranger udiskie s-nail appimagelauncher displaycal xiccd samba nfs-utils
       manjaro-printer manjaro-modem modemmanager usb_modeswitch cups flatpak blueman pasystray)
# Never removed, whatever the list above pulls in. The removal step refuses to run if any of
# these would go. Installed ones that are only dependencies get marked as explicit first.
PROTECT=(base sudo pacman systemd glibc bash zsh git openssh github-cli zip unzip mpv deluge
         networkmanager pipewire wireplumber xorg-server ly thunar gvfs grub mkinitcpio mhwd
         manjaro-system linux612 linux618 mesa vulkan-radeon lib32-vulkan-radeon python
         steam firefox discord)

DRY=0 DEBLOAT=0 GITHUB=0 BUILD_HERE=0
for arg in "$@"; do
	case "$arg" in
		--dry-run) DRY=1 ;;
		--debloat) DEBLOAT=1 ;;
		--github)  GITHUB=1 ;;
		--build-here) BUILD_HERE=1 ;;
		*) echo "usage: $0 [--dry-run] [--debloat] [--github] [--build-here]" >&2; exit 2 ;;
	esac
done

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
info() { printf '    %s\n' "$*"; }
warn() { printf '    \033[1;33m%s\033[0m\n' "$*"; }
die()  { printf '\n\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }
run()  { printf '    $ %s\n' "$*"; if (( ! DRY )); then "$@"; fi; }
trap 'printf "\n\033[1;31mERROR: a command failed on line %s. Nothing after it ran.\nFix the problem shown above, then run ./setup.sh again (finished steps are skipped).\033[0m\n" "$LINENO" >&2' ERR

# ================================================================ checks
step "Checking the system"
if (( DRY )); then info "dry run: nothing will be changed"; fi
(( EUID != 0 )) || die "don't put sudo in front. Run it as yourself:  ./setup.sh"
[[ "$HOME" == /home/* && -d "$HOME" ]] || die "unexpected HOME: $HOME"
distro="$(. /etc/os-release && printf '%s' "$ID")"
case "$distro" in
	manjaro) ;;
	archarm|arch) warn "$distro (not Manjaro): supported for Apple Silicon Macs; --debloat's list is Manjaro's" ;;
	*) die "this is not Manjaro or Arch Linux ARM ($distro)" ;;
esac
[[ ! -e /var/lib/pacman/db.lck ]] || die "pacman is busy (another update is running). Wait for it, then run this again."
# Where pacman gets the WagonOS packages: built here (./repo), or on ARM the GitHub release.
server="file://$REPO"
[[ "$(uname -m)" != aarch64 ]] || (( BUILD_HERE )) || server="$ARM_RELEASE"
REPO_BLOCK="
[wagonos]
SigLevel = Optional TrustAll
Server = $server"
need=(sudo pacman curl git xdg-user-dirs-update install)
[[ "$server" != file://* ]] || need+=(makepkg repo-add make cc)
(( ! GITHUB )) || need+=(gh ssh-keygen)
for c in "${need[@]}"; do
	command -v "$c" >/dev/null 2>&1 || die "missing program: $c"
done
if [[ "$server" != file://* ]]; then
	curl -fsSL --max-time 30 -o /dev/null "$server/wagonos.db" \
		|| die "can't reach the WagonOS ARM packages ($server). Check the internet connection, or use --build-here."
elif [[ ! -f "$REPO/wagonos.db.tar.gz" ]]; then
	info "the WagonOS package repo isn't built yet; building it now ($REPO)"
	run "$HERE/build-repo.sh"
fi
mirror="$(sed -n 's/^Server *= *//p' /etc/pacman.d/mirrorlist | head -n1)"
[[ -n "$mirror" ]] || die "no mirror in /etc/pacman.d/mirrorlist"
host="$(printf '%s' "$mirror" | sed -E 's#^[a-z]+://([^/]+).*#\1#')"
# (the mirror's own scheme: Arch Linux ARM's mirror is plain http)
scheme="${mirror%%://*}"
curl -fsS --max-time 15 -o /dev/null "$scheme://$host/" || curl -fsS --max-time 15 -o /dev/null -I "$scheme://$host/" \
	|| die "can't reach the package mirror ($host). Check the internet connection."
if (( GITHUB )); then
	curl -fsS --max-time 15 -o /dev/null https://github.com/ || die "can't reach github.com. Check the internet connection."
fi
# Files the WagonOS packages install must not already belong to something else.
for f in /usr/bin/oh-my-posh /etc/zsh/zshrc /etc/gtk-3.0/settings.ini /etc/gtk-4.0/settings.ini \
         /usr/bin/claude-box /usr/bin/wagon-autostart /usr/bin/wagon-settings /usr/bin/wagon-keys \
         /usr/bin/wagonfetch /usr/share/wagonos/logo.txt /etc/xdg/fastfetch/config.jsonc \
         /etc/systemd/journald.conf.d/wagonos.conf /usr/bin/wagon-audio /usr/bin/wagon-bluetooth \
         /usr/share/wagonos/wagonos.omp.json /etc/dunst/dunstrc.d/wagonos.conf /usr/bin/wagon-dmenu \
         /usr/lib/wagonos/ly-set /usr/share/polkit-1/actions/org.wagonos.ly-set.policy \
         /usr/bin/wagon-status /usr/bin/wagon-barclick; do
	if [[ -e "$f" ]]; then
		owner="$(pacman -Qqo "$f" 2>/dev/null || true)"
		[[ "$owner" == oh-my-posh || "$owner" == wagonos-settings ]] \
			|| die "$f already exists and isn't from WagonOS. Move it away first."
	fi
done
info "ok: $distro ($(uname -m)), pacman free, mirror ($host) reachable, no file conflicts"
(( DEBLOAT )) || info "steps 4-5 (remove Ollama + bloat) are skipped; add --debloat to run them"
(( GITHUB ))  || info "steps 7-9 (GitHub, SSH key, clone repos) are skipped; add --github to run them"

if (( ! DRY )); then
	info "your password is needed once for the system steps"
	sudo -v || die "sudo failed"
	# Keep sudo alive until the script ends, so it never asks twice.
	( while kill -0 "$$" 2>/dev/null; do sudo -n -v 2>/dev/null || exit 0; sleep 50; done ) &
	keepalive=$!
	trap 'kill "$keepalive" 2>/dev/null || true' EXIT
fi

# ================================================================ 1. update
step "1/9 Full system update (press Enter to accept pacman's questions)"
run sudo pacman -Syu

# ================================================================ 2. packages
step "2/9 WagonOS packages from the WagonOS pacman repo"
# From now on WagonOS updates come with a normal 'sudo pacman -Syu'.
if grep -q '^\[wagonos\]' /etc/pacman.conf; then
	info "the [wagonos] repo is already in /etc/pacman.conf"
	cur="$(sed -n '/^\[wagonos\]/,/^\[/s/^Server *= *//p' /etc/pacman.conf | head -n1)"
	[[ "$cur" == "$server" ]] || warn "it uses $cur, not $server; edit /etc/pacman.conf to switch"
else
	info "adding the [wagonos] repo to /etc/pacman.conf"
	printf '    $ (append [wagonos] repo to /etc/pacman.conf)\n'
	if (( ! DRY )); then
		printf '%s\n' "$REPO_BLOCK" | sudo tee -a /etc/pacman.conf >/dev/null
	fi
fi
run sudo pacman -Syu --needed oh-my-posh wagonos-settings wagonos-desktop

# ================================================================ 3. dwm + st + bar
step "3/9 Switching dwm, st, the bar and friends to the pacman packages, updating the Ly config"
# Old copies in /usr/local/bin would hide the packaged ones in /usr/bin. They are renamed to
# *.pre-wagonos (an earlier backup with that name is kept; the newer copy is then removed).
switched=0
for b in dwm st slstatus slock dmenu dmenu_run dmenu_path stest \
         doomfire xmatrix xcolormix xgameoflife xblackhole xstarfield xrain xfireflies; do
	f="/usr/local/bin/$b"
	[[ -e "$f" ]] || continue
	if [[ -e "$f.pre-wagonos" ]]; then run sudo rm -f -- "$f"; else run sudo mv -- "$f" "$f.pre-wagonos"; fi
	switched=1
done
(( switched )) || info "nothing in /usr/local/bin hides the WagonOS packages"
# The bar is now kept running by wagon-bar (started by wagon-autostart), not by ~/.xinitrc.
if [[ -f "$HOME/.xinitrc" ]] && grep -qx 'slstatus &' "$HOME/.xinitrc"; then
	if [[ ! -e "$HOME/.xinitrc.pre-wagonos" ]]; then run cp -p "$HOME/.xinitrc" "$HOME/.xinitrc.pre-wagonos"; fi
	run sed -i '/^slstatus &$/d' "$HOME/.xinitrc"
fi
# Start the new versions now instead of at the next login (windows stay open).
if [[ -n "${DISPLAY:-}" ]]; then
	dwm_pid="$(pgrep -u "$(id -u)" -x dwm | head -n1)"
	if [[ -n "$dwm_pid" ]] && grep -q "_DWM_TAGS" "/proc/$dwm_pid/exe" 2>/dev/null; then
		run kill -HUP "$dwm_pid"
	elif [[ -n "$dwm_pid" ]]; then
		warn "log out and back in once to start the new dwm"
	fi
	if ! pgrep -u "$(id -u)" -f '^/bin/sh /usr/bin/wagon-bar' >/dev/null; then
		run pkill -u "$(id -u)" -x slstatus || true
		run setsid -f wagon-bar
	fi
fi

# Ly's config is from an older Ly version; switch to the new one (from the .pacnew file)
# and keep your login animation. The old file is kept as config.ini.pre-wagonos.
if [[ -f /etc/ly/config.ini.pacnew ]]; then
	ly_anim="$(sed -n 's/^animation = //p' /etc/ly/config.ini | head -n1)"
	[[ "$ly_anim" =~ ^(none|doom|matrix|colormix|gameoflife)$ ]] || ly_anim=colormix
	if [[ ! -e /etc/ly/config.ini.pre-wagonos ]]; then run sudo cp -p /etc/ly/config.ini /etc/ly/config.ini.pre-wagonos; fi
	run sudo install -m644 /etc/ly/config.ini.pacnew /etc/ly/config.ini
	run sudo rm -f -- /etc/ly/config.ini.pacnew
	run sudo /usr/lib/wagonos/ly-set "animation=$ly_anim"
else
	info "Ly config is up to date"
fi

# Login screen: turn on Ly if nothing else is set up (e.g. a fresh Arch Linux ARM install).
# Another login screen (SDDM, LightDM, ...) is left alone; how to switch is printed instead.
if systemctl is-enabled ly@tty2.service >/dev/null 2>&1; then
	info "Ly is the login screen"
elif [[ -e /etc/systemd/system/display-manager.service ]]; then
	dm="$(basename "$(readlink -f /etc/systemd/system/display-manager.service)")"
	warn "the login screen is $dm, not Ly. To switch to Ly:"
	warn "  sudo systemctl disable $dm && sudo systemctl disable getty@tty2 && sudo systemctl enable ly@tty2"
else
	info "turning on Ly as the login screen (on tty2, from the next boot)"
	run sudo systemctl disable getty@tty2.service
	run sudo systemctl enable ly@tty2.service
fi

if (( DEBLOAT )); then
# ================================================================ 4. ollama
step "4/9 Removing Ollama completely"
if systemctl is-enabled ollama.service >/dev/null 2>&1 || systemctl is-active ollama.service >/dev/null 2>&1; then
	run sudo systemctl disable --now ollama.service
fi
removed_any=0
# Fixed paths only (the script-installed Ollama, its service files and its models).
for f in /usr/local/bin/ollama /usr/local/lib/ollama /etc/systemd/system/ollama.service \
         /etc/systemd/system/ollama.service.d /usr/share/ollama; do
	if [[ -e "$f" ]]; then
		run sudo rm -rf -- "$f"
		removed_any=1
	fi
done
if (( removed_any )); then run sudo systemctl daemon-reload; fi
if pacman -Qq ollama-rocm >/dev/null 2>&1; then run sudo pacman -Rs ollama-rocm; fi
if pacman -Qq ollama >/dev/null 2>&1; then run sudo pacman -Rs ollama; fi
if getent passwd ollama >/dev/null; then run sudo userdel ollama; fi
if (( ! DRY )) && getent group ollama >/dev/null; then run sudo groupdel ollama; fi
if (( DRY )) && getent group ollama >/dev/null; then info "(the ollama group is removed with the user, or by groupdel if it remains)"; fi
if (( ! removed_any )) && ! getent passwd ollama >/dev/null; then info "Ollama is not installed"; fi

# ================================================================ 5. bloat
step "5/9 Removing bloat"
remove=()
for p in "${BLOAT[@]}"; do
	if pacman -Qq "$p" >/dev/null 2>&1; then remove+=("$p"); fi
done
if command -v flatpak >/dev/null 2>&1 && [[ -n "$(flatpak list --system --columns=application 2>/dev/null)" ]]; then
	info "removing all Flatpak apps and runtimes (Bottles, Minecraft Bedrock launcher, ...)"
	# flatpak can report an error code even when everything was removed, so check the result instead.
	run sudo flatpak uninstall --system --all --delete-data --noninteractive || true
	if (( ! DRY )) && [[ -n "$(flatpak list --system --columns=application 2>/dev/null)" ]]; then
		die "some Flatpak apps are still installed (see flatpak's message above); nothing else was removed"
	fi
fi
if (( ${#remove[@]} )); then
	keep=()
	for p in "${PROTECT[@]}"; do
		if pacman -Qq "$p" >/dev/null 2>&1; then keep+=("$p"); fi
	done
	run sudo pacman -D --asexplicit "${keep[@]}"
	if (( ! DRY )); then
		# Guard: ask pacman what would really be removed, and stop if anything protected is in it.
		would="$(pacman -Rsp --print-format '%n' "${remove[@]}")"
		for p in "${PROTECT[@]}"; do
			if grep -qx -- "$p" <<< "$would"; then die "removal would take out '$p'; nothing was removed"; fi
		done
		info "guard passed: nothing protected is affected ($(wc -l <<< "$would") packages to remove)"
	fi
	run sudo pacman -Rs "${remove[@]}"
else
	info "nothing to remove"
fi
if [[ -d /var/lib/flatpak ]] && ! pacman -Qq flatpak >/dev/null 2>&1; then
	run sudo rm -rf -- /var/lib/flatpak
fi
pkill -u "$(id -u)" -x pasystray 2>/dev/null || true   # its tray icon is replaced by the clickable bar
info "cleaning the package cache (keeps only the installed version of each package)"
run sudo paccache -rk1
run sudo paccache -ruk0
info "shrinking the system log to 200 MB (WagonOS keeps it at that size from now on)"
run sudo journalctl --vacuum-size=200M
if systemctl is-enabled NetworkManager-wait-online.service >/dev/null 2>&1; then
	info "turning off 'wait for network at boot' (only slows down booting on a desktop)"
	run sudo systemctl disable NetworkManager-wait-online.service
fi
fi   # DEBLOAT

# ================================================================ 6. home folder
step "6/9 Home folder: standard folders, ~/.zshrc, ~/.xinitrc"
missing=0
for d in Desktop Documents Downloads Music Pictures Public Templates Videos; do
	[[ -d "$HOME/$d" ]] || missing=1
done
if (( missing )) || [[ ! -f "$HOME/.config/user-dirs.dirs" ]]; then
	run xdg-user-dirs-update
else
	info "standard folders: all there"
fi

if [[ -e "$HOME/.zshrc" ]]; then
	info "$HOME/.zshrc exists, left alone"
else
	info "creating $HOME/.zshrc (stops zsh's first-run wizard; WagonOS shell settings are in /etc/zsh/zshrc)"
	if (( ! DRY )); then
		printf '%s\n' "# Personal zsh tweaks. WagonOS defaults are in /etc/zsh/zshrc." \
		              "# Change the prompt theme with: wagon-theme" > "$HOME/.zshrc"
	fi
fi

xrc="$HOME/.xinitrc"
backed_up=0
backup_xinitrc() {
	if (( ! backed_up )) && [[ ! -e "$xrc.pre-wagonos" ]]; then run cp -p "$xrc" "$xrc.pre-wagonos"; fi
	backed_up=1
}
if [[ ! -f "$xrc" ]]; then
	info "$xrc not found: fine, the WagonOS session starts WagonOS without one (wagon-session)"
elif grep -q '^wagon-autostart' "$xrc"; then
	info "$xrc already starts wagon-autostart"
elif ! grep -q '^exec dwm' "$xrc"; then
	info "$xrc doesn't start dwm (another desktop's?): left alone; the WagonOS session doesn't use it"
else
	backup_xinitrc
	run sed -i '/^exec dwm/i wagon-autostart \&' "$xrc"
fi
# The live wallpaper is now started by wagon-autostart (pick it in Super+S), so drop the old line.
if [[ -f "$xrc" ]] && grep -qx 'xcolormix &' "$xrc"; then
	backup_xinitrc
	run sed -i '/^xcolormix &$/d' "$xrc"
fi

gh_ok=0
key="$HOME/.ssh/id_ed25519"
failed=()
if (( GITHUB )); then
# ================================================================ 7. github
step "7/9 GitHub login and git identity (optional)"
if gh auth status >/dev/null 2>&1; then
	info "already logged in to GitHub"
	gh_ok=1
elif (( DRY )); then
	info "would ask: 'Log in to GitHub now? [y/N]' (no = skip GitHub, clone public repos only)"
else
	read -r -p "    Log in to GitHub now? A browser opens to approve it. [y/N] " answer
	if [[ "$answer" == [yY]* ]]; then
		if run gh auth login --hostname github.com --git-protocol https --web --scopes admin:public_key; then
			gh_ok=1
		else
			warn "GitHub login didn't finish; continuing without it"
		fi
	fi
fi
if (( gh_ok )); then
	run gh auth setup-git
	if git config --global user.name >/dev/null && git config --global user.email >/dev/null; then
		info "git identity already set: $(git config --global user.name)"
	else
		gh_id="$(gh api user --jq .id)"
		gh_login="$(gh api user --jq .login)"
		gh_name="$(gh api user --jq '.name // .login')"
		run git config --global user.name "$gh_name"
		run git config --global user.email "${gh_id}+${gh_login}@users.noreply.github.com"
	fi
elif (( ! DRY )); then
	warn "skipping GitHub. Later, run ./setup.sh again and answer y to log in, upload your SSH key and clone private repos."
fi

# ================================================================ 8. ssh key
step "8/9 SSH key"
if [[ -e "$key" ]]; then
	info "$key exists, left alone"
else
	info "creating a new key: type a passphrase, or press Enter twice for none"
	run mkdir -p -m 700 "$HOME/.ssh"
	run ssh-keygen -t ed25519 -f "$key" -C "$(id -un)@$(uname -n)"
fi
if (( gh_ok )) && [[ -r "$key.pub" ]]; then
	if gh ssh-key list 2>/dev/null | grep -qF "$(cut -d' ' -f2 "$key.pub")"; then
		info "key already on GitHub"
	else
		if ! gh auth status 2>&1 | grep -q 'admin:public_key'; then
			info "GitHub needs permission to add the key; approve it in the browser"
			run gh auth refresh --hostname github.com --scopes admin:public_key
		fi
		run gh ssh-key add "$key.pub" --title "$(uname -n) (WagonOS)"
	fi
elif (( DRY )); then
	info "if logged in: uploads the key to GitHub (skipped when you skip the login)"
fi

# ================================================================ 9. repos
step "9/9 Re-cloning your GitHub repos into $CLONES"
run mkdir -p "$CLONES"
if (( gh_ok )); then
	repo_list="$(gh repo list "$(gh api user --jq .login)" --limit 300 --json nameWithOwner --jq '.[].nameWithOwner')"
else
	info "not logged in: cloning your public repos only"
	repo_list="$(curl -fsS --max-time 30 "https://api.github.com/users/$GH_USER/repos?per_page=100&type=owner" \
		| python3 -c 'import json,sys; print("\n".join(r["full_name"] for r in json.load(sys.stdin)))')" \
		|| { warn "couldn't list your public repos (GitHub API); skipping the clone step"; repo_list=""; }
fi
mapfile -t repos <<< "$repo_list"
repos+=("${EXTRA_REPOS[@]}")
for r in "${repos[@]}"; do
	[[ -n "$r" ]] || continue
	dir="$CLONES/${r#*/}"
	if [[ -d "$dir/.git" ]]; then
		info "skip $r (already cloned)"
	elif [[ -e "$dir" ]]; then
		warn "skip $r: $dir exists but isn't a git repo"
	elif ! run env GIT_TERMINAL_PROMPT=0 git clone "https://github.com/$r.git" "$dir"; then
		failed+=("$r")
	fi
done
fi   # GITHUB

# ================================================================ done
trap - ERR
step "Done"
if (( DRY )); then
	info "That was a dry run. To do it for real:  ./setup.sh"
	exit 0
fi
if (( ${#failed[@]} )); then
	warn "these repos didn't clone (run ./setup.sh again to retry just them): ${failed[*]}"
fi
if (( GITHUB )) && [[ -r "$key.pub" ]]; then
	info "Public SSH key (add it to any server's ~/.ssh/authorized_keys that you log in to):"
	info "  $(<"$key.pub")"
fi
info ""
info "Now: log out (Super+Shift+Q) and log back in through Ly to start the new dwm."
info "Then sign in to your apps (Firefox Sync, Steam, Discord, ...)."
info "Super+S = WagonOS Settings (Appearance: colors, fonts, borders, bar, cursor, login screen)"
info "Super+V = volume   Super+Shift+B = Bluetooth   Super+/ = all shortcuts   wagonfetch"
info "Log out once (Super+Shift+Q) so the new dwm starts; after that, Appearance changes apply instantly."
info "Sandboxed Claude: claude-box    Update everything: sudo pacman -Syu"
info "Undo dwm/st: sudo mv /usr/local/bin/dwm.pre-wagonos /usr/local/bin/dwm   (same for st, slock, ...)"
