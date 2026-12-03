# shellcheck shell=sh
# WagonOS: touchscreens scroll like on a phone (one-finger drag, with momentum).
# Firefox: use XInput2 so it gets real touch events (scrolling, pinch zoom).
export MOZ_USE_XINPUT2=1
# Chromium (and the Arch chromium launcher): touch events on.
case " ${CHROMIUM_USER_FLAGS:-} " in
	*" --touch-events="*) ;;
	*) export CHROMIUM_USER_FLAGS="${CHROMIUM_USER_FLAGS:+$CHROMIUM_USER_FLAGS }--touch-events=enabled" ;;
esac
# GTK 3/4 apps scroll by touch themselves through XInput2: make sure nothing turns it off.
unset GDK_CORE_DEVICE_EVENTS
# Qt and older X apps (st, xterm, ...) get scroll-wheel events from wagon-tscroll instead.
