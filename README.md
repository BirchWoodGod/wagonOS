# WagonOS

A clean, simple desktop built on Manjaro: **dwm + Ly on X11**, everything installed and
updated with **pacman**. Keyboard-driven, with small dmenu menus instead of settings windows.
Also works on touchscreen handhelds and with a game controller.

> The earlier Ubuntu/live-build version of WagonOS lives on the `ubuntu-live-build` branch.

<p align="center">
<img src="docs/screenshots/desktop.png" width="49%" alt="The desktop: dwm's bar over a live wallpaper">
<img src="docs/screenshots/terminal.png" width="49%" alt="A terminal with wagonfetch">
</p>
<p align="center">
<img src="docs/screenshots/tiled.png" width="32%" alt="Tiled windows">
<img src="docs/screenshots/settings.png" width="32%" alt="WagonOS Settings (Super+S), Appearance">
<img src="docs/screenshots/files.png" width="32%" alt="Thunar in dark mode with the Windows 7 icons">
</p>
<p align="center">
<img src="docs/screenshots/launcher.png" width="32%" alt="The app launcher (Super+P)">
<img src="docs/screenshots/shortcuts.png" width="32%" alt="The shortcut list (Super+/)">
<img src="docs/screenshots/login.png" width="32%" alt="The Ly login screen">
</p>
<p align="center">
<img src="docs/screenshots/installer.png" width="49%" alt="The installer's summary step">
</p>

Screenshots from a virtual machine (`./iso/test-vm.sh showcase`).

## What you get

| | |
|---|---|
| Desktop | dwm with a clickable bar (music, Bluetooth, volume, battery), Ly login, live wallpapers, slock lock screen |
| Settings | **Super+S**: appearance (dark/light, accent colour, fonts, borders, bar, cursor, transparency, wallpaper, login screen), network, Bluetooth, sound, displays, launcher apps, AI agent sandbox, updates, power |
| Launcher | **Super+P**: only real apps (plus AppImages in `~/Applications`); type any command to run it |
| Shortcuts | **Super+/** lists them all; **Super+V** volume, **Super+Shift+B** Bluetooth |
| Terminal | st (scrollback, transparency) + zsh with oh-my-posh (`wagon-theme` to switch prompts) |
| Apps | `wagon install/update/remove/search/list` for the repos, AppImages **and** the AUR (you read each PKGBUILD first) |
| AppImages | Drop one in `~/Applications` and it's in the launcher with its icon; new versions replace old ones, `wagon update` updates them, optional sandbox (`wagon apps`, Super+S -> AppImages) |
| AI agents | Claude Code, Codex, Gemini CLI, Aider, opencode, Cursor, Goose, Amp, Copilot CLI, ... are found automatically and run in a sandbox when you type their name: they can write only to the project you're in and their own settings, can't read `~/.ssh`, passwords, browser profiles or other agents' logins, no sudo. `wagon ai status` shows the rules; Super+S → AI coding agents changes them |
| Extras | `wagonfetch` (fastfetch with a live logo), `wagon-pad` (the controller as mouse and keyboard, like the Steam Deck's desktop mode: hold Select+Start) |

## Installing

**Fresh install (erases a disk):** download the ISO from the
[latest release](https://github.com/BirchWoodGod/wagonOS/releases/latest), write it to a USB
stick and boot it. The text installer asks for the disk, user, timezone and optional bundles.
Installed systems get WagonOS updates from the
[`repo` release](https://github.com/BirchWoodGod/wagonOS/releases/tag/repo) with a normal
`sudo pacman -Syu`.

**On an existing Manjaro install:** clone this repo and run

    ./setup.sh --dry-run     # see every step first
    ./setup.sh               # update, build + add the [wagonos] repo, install, wire up ~/.xinitrc

It builds the package repo into `./repo` if needed, installs the WagonOS packages, renames old
dwm/st/dmenu/... copies in `/usr/local/bin` to `*.pre-wagonos`, and adds `wagon-autostart &`
to `~/.xinitrc` (backed up first). Two opt-in extras:

| Flag | Does |
|---|---|
| `--debloat` | Removes Ollama and a long list of apps: **Flatpak with all its apps, printing (CUPS), Samba/NFS**, VLC, Pamac, Timeshift, ... (see the top of `setup.sh`) |
| `--github` | GitHub login, git name/email, SSH key, and clones your repos into `~/claude-workspace/github` |

Then log out and pick **WagonOS** in Ly.

**On an Apple Silicon Mac (M1/M2):** install [Asahi Linux](https://asahilinux.org/) with
[asahi-alarm](https://asahi-alarm.org/) (Arch Linux ARM; it installs from macOS next to it, and
macOS stays). Then, in the new system: `sudo pacman -S --needed git base-devel`, clone this repo
and run `./setup.sh` as above. It installs the ARM packages from the
[`repo-aarch64` release](https://github.com/BirchWoodGod/wagonOS/releases/tag/repo-aarch64),
which GitHub Actions rebuilds on every push to `main`, so updates come with `sudo pacman -Syu`
like on a PC (`--build-here` builds them on the Mac instead). There's no ISO for Macs: they only
boot what the Asahi installer sets up. setup.sh turns on Ly as the login screen if none is set
up; if one is (SDDM, ...), it prints how to switch. Differences from a PC:

- The **Gaming** bundle is Steam (x86 Steam run through FEX, from the asahi-alarm repo), Lutris and
  Prism Launcher; no Wine, MangoHud or 32-bit libraries. **Chat** (Discord) and **Handheld** aren't
  available; Discord works in Firefox. **Creator** has no OBS Studio.
- The *elementary* icon theme isn't in Arch Linux ARM (the other icon themes are).
- M3 and newer Macs aren't supported by Asahi yet.

## Optional bundles

Small packages that just pull in a set of apps. Install or remove them any time with pacman.

| Package | Apps |
|---|---|
| `wagonos-gaming` | Steam, Lutris, Wine, Prism Launcher, gamemode, MangoHud, gamescope |
| `wagonos-creator` | OBS Studio, GIMP, Shotcut, Audacity |
| `wagonos-dev` | build tools, GitHub CLI, Node.js, virt-manager/QEMU |
| `wagonos-chat` | Discord |
| `wagonos-handheld` | controller support, touch gestures, on-screen keyboard, power control, tilt sensor, Steam gaming mode |

## Layout

| Path | What |
|---|---|
| `packages/wagonos-settings/` | Settings, menus, shell config, `wagon`, the app list (depends on every WagonOS app) |
| `packages/wagonos-desktop/` | Packages dwm, st, slstatus, slock, dmenu and the live wallpapers (built from `suckless/`) + `wagon-bar` |
| `packages/wagonos-bundles/` | The optional bundles above |
| `packages/wagonos-art/` | Win7 icon theme + ModeSeven font (sources are downloaded, not in git) |
| `packages/oh-my-posh/` | oh-my-posh release binary + themes, checksum-pinned |
| `suckless/` | dwm, st, slstatus, slock, dmenu and the wallpaper programs, with the WagonOS patches |
| `iso/` | archiso profile, the `wagon-install` installer, `build-iso.sh`, `test-vm.sh` |
| `build-repo.sh` | Compiles `suckless/` and builds all packages into a pacman repo (`repo/`, not in git) |
| `release.sh` | Publishes the repo (`./release.sh repo`) or the newest ISO (`./release.sh iso`) on GitHub |
| `ci/build-aarch64.sh`, `.github/workflows/aarch64.yml` | Build the ARM packages in Arch Linux ARM on GitHub and publish `repo-aarch64` |
| `setup.sh` | Turns an existing Manjaro install into WagonOS (see above) |

## Building

    ./build-repo.sh                                  # -> repo/
    sudo pacman -S --needed archiso && sudo ./iso/build-iso.sh   # -> iso/out/*.iso
    ./iso/test-vm.sh install uefi                    # hands-free install in a VM

Bump `pkgrel` in a package's PKGBUILD before rebuilding it so pacman sees an update. Without the
artwork sources in `packages/wagonos-art/`, `build-repo.sh` reuses the published art packages.

To use a local build, add to `/etc/pacman.conf`:

    [wagonos]
    SigLevel = Optional TrustAll
    Server = file:///path/to/wagonOS/repo

## Licenses

WagonOS's own scripts and configs: MIT. dwm, st, slstatus, slock and dmenu keep their original
licenses (see `suckless/*/LICENSE`). oh-my-posh is MIT (downloaded from its official releases).
The Win7 icon theme is CC BY-NC-SA; ModeSeven is freeware.
