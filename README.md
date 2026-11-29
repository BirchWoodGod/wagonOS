# WagonOS

A clean, simple desktop built on Manjaro: **dwm + Ly on X11**, everything installed and
updated with **pacman** (no Flatpak, no AUR helper). Keyboard-driven, with small dmenu
menus instead of settings windows.

> The earlier Ubuntu/live-build version of WagonOS lives on the `ubuntu-live-build` branch.

## What you get

| | |
|---|---|
| Desktop | dwm with a clickable bar (music, Bluetooth, volume), Ly login, live wallpapers |
| Settings | **Super+S**: appearance (dark/light, accent colour, fonts, borders, bar, cursor, transparency, login screen), network, Bluetooth, sound, displays, launcher apps, updates, power |
| Launcher | **Super+P**: only real apps; type any command to run it |
| Shortcuts | **Super+/** lists them all; **Super+V** volume, **Super+Shift+B** Bluetooth |
| Terminal | st (scrollback, transparency) + zsh with oh-my-posh |
| Extras | `wagonfetch` (fastfetch with a live Game of Life), `claude-box` (sandboxed Claude Code) |

## Layout

| Path | What |
|---|---|
| `packages/wagonos-settings/` | Settings, menus, shell config, the app list (depends on every WagonOS app) |
| `packages/wagonos-desktop/` | Packages dwm, st and slstatus (built from `suckless/`) + `wagon-bar` |
| `packages/oh-my-posh/` | oh-my-posh release binary + themes, checksum-pinned |
| `suckless/` | dwm, st and slstatus sources with the WagonOS patches |
| `build-repo.sh` | Builds all packages into a pacman repo (`repo/`, not in git) |
| `setup.sh` | One-time setup of an existing Manjaro install (first install only) |

## Building

    make -C suckless/dwm && make -C suckless/st && make -C suckless/slstatus
    ./build-repo.sh

Then, with the repo in `/etc/pacman.conf`:

    [wagonos]
    SigLevel = Optional TrustAll
    Server = file:///path/to/wagonos/repo

updates arrive with `sudo pacman -Syu` (or Super+S -> Update system).

## Licenses

WagonOS's own scripts and configs: MIT. dwm, st and slstatus keep their original licenses
(see `suckless/*/LICENSE`). oh-my-posh is MIT (downloaded from its official releases).
