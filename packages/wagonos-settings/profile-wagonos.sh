# shellcheck shell=sh
# WagonOS: Qt apps (OBS, Shotcut, Strawberry, ...) follow the GTK theme, so dark mode applies to them too.
export QT_QPA_PLATFORMTHEME=gtk3
# Firefox: scroll and zoom with your fingers on touchscreens
export MOZ_USE_XINPUT2=1
