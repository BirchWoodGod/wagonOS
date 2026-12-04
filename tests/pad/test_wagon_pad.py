"""wagon-pad: desktop controller mode (Steam Deck style) and the Home shortcuts.

Runs the controller logic against a fake X (no display, no /dev/input, no uinput):
    ~/claude-workspace/work/venv/bin/python -m pytest tests/pad      (needs python-evdev)
The end-to-end test with a virtual Xbox 360 pad is tests/pad/vm-test.sh (test VMs only).
"""
import importlib.machinery
import importlib.util
import os
from pathlib import Path
from types import SimpleNamespace

import pytest

evdev = pytest.importorskip("evdev")
e = evdev.ecodes

REPO = Path(__file__).resolve().parents[2]
_loader = importlib.machinery.SourceFileLoader("wagon_pad", str(REPO / "packages/wagonos-settings/wagon-pad"))
_spec = importlib.util.spec_from_loader("wagon_pad", _loader)
wp = importlib.util.module_from_spec(_spec)
_loader.exec_module(wp)

STICK = SimpleNamespace(min=-32768, max=32767)
TRIG = SimpleNamespace(min=0, max=255)


class FakeX:
    def __init__(self):
        self.ev = []
        self.dx = self.dy = 0

    def key(self, name, down):
        self.ev.append(("key", name, bool(down)))

    def keys(self, *names):
        self.ev.append(("keys",) + names)

    def button(self, n, down):
        self.ev.append(("btn", n, bool(down)))

    def move(self, dx, dy):
        self.dx += dx
        self.dy += dy

    def take(self):
        out, self.ev = self.ev, []
        return out


class Clock:
    t = 100.0

    def __call__(self):
        return self.t


def make(conf=None, menu=False):
    c = dict(wp.DEFAULTS, desktop="on")
    c.update(conf or {})
    x, clock, ran, notes, saved = FakeX(), Clock(), [], [], []
    p = wp.Pad(x, menu=lambda: menu, settings=wp.Settings(c), clock=clock, run=ran.append,
               note=lambda *a: notes.append(a), save=saved.append)
    return SimpleNamespace(p=p, x=x, clock=clock, ran=ran, notes=notes, saved=saved)


def tap(p, code):
    p.key(code, 1)
    p.key(code, 0)


def run_for(t, seconds, step=0.01):
    for _ in range(int(seconds / step)):
        t.clock.t += step
        t.p.tick(step)


# ------------------------------------------------------------------ mouse
def test_right_stick_moves_pointer_and_speeds_up():
    t = make()
    t.p.axis(e.ABS_RX, 32767, STICK)
    run_for(t, 0.2)
    first = t.x.dx
    assert first > 100 and abs(t.x.dy) <= 1
    t.x.dx = 0
    run_for(t, 1.5)                       # held at the edge: acceleration kicks in
    per_sec = t.x.dx / 1.5
    assert per_sec > first / 0.2 * 1.3


def test_deadzone_and_left_stick_does_not_move_pointer():
    t = make()
    t.p.axis(e.ABS_RX, 2000, STICK)       # drift
    t.p.axis(e.ABS_X, 32767, STICK)       # the scroll stick
    run_for(t, 0.5)
    assert t.x.dx == 0 and t.x.dy == 0


def test_precision_is_slower():
    t = make()
    t.p.axis(e.ABS_RY, 20000, STICK)
    run_for(t, 0.5)
    normal = t.x.dy
    t.x.dy = 0
    t.p.key(e.BTN_THUMBL, 1)              # hold the scroll stick's click
    run_for(t, 0.5)
    assert 0 < t.x.dy < normal * 0.5
    t.p.key(e.BTN_THUMBL, 0)
    assert not t.p.precise


def test_speed_setting():
    slow, fast = make({"speed": "50"}), make({"speed": "200"})
    for t in (slow, fast):
        t.p.axis(e.ABS_RX, 20000, STICK)
        run_for(t, 0.5)
    assert fast.x.dx > slow.x.dx * 3


def test_left_stick_scrolls_with_wheel_clicks():
    t = make()
    t.p.axis(e.ABS_Y, 32767, STICK)       # push down: scroll down
    run_for(t, 1.0)
    downs = [ev for ev in t.x.take() if ev == ("btn", 5, True)]
    assert 15 <= len(downs) <= 40
    t.p.axis(e.ABS_Y, 0, STICK)
    t.p.axis(e.ABS_X, -32768, STICK)      # left: button 6
    run_for(t, 0.3)
    assert ("btn", 6, True) in t.x.take()


def test_pointer_left_swaps_sticks_and_clicks():
    t = make({"pointer": "left"})
    t.p.axis(e.ABS_X, 32767, STICK)
    run_for(t, 0.2)
    assert t.x.dx > 50
    tap(t.p, e.BTN_THUMBL)                # pointer stick click = middle
    assert t.x.take() == [("btn", 2, True), ("btn", 2, False)]


def test_clicks_and_drag():
    t = make()
    t.p.key(e.BTN_SOUTH, 1)
    t.p.axis(e.ABS_RX, 32767, STICK)
    run_for(t, 0.1)
    t.p.key(e.BTN_SOUTH, 0)
    ev = t.x.take()
    assert ev[0] == ("btn", 1, True) and ev[-1] == ("btn", 1, False) and t.x.dx > 0
    tap(t.p, e.BTN_EAST)
    assert t.x.take() == [("btn", 3, True), ("btn", 3, False)]
    tap(t.p, e.BTN_THUMBR)
    assert t.x.take() == [("btn", 2, True), ("btn", 2, False)]


def test_analog_triggers_click():
    t = make()
    t.p.axis(e.ABS_RZ, 255, TRIG)
    t.p.axis(e.ABS_RZ, 0, TRIG)
    t.p.axis(e.ABS_Z, 200, TRIG)
    t.p.axis(e.ABS_Z, 10, TRIG)
    assert t.x.take() == [("btn", 1, True), ("btn", 1, False), ("btn", 3, True), ("btn", 3, False)]


# ------------------------------------------------------------------ keys
def test_dpad_hat_holds_arrow_keys():
    t = make()
    t.p.axis(e.ABS_HAT0Y, -1, None)
    t.p.axis(e.ABS_HAT0Y, 0, None)
    t.p.axis(e.ABS_HAT0X, 1, None)
    t.p.axis(e.ABS_HAT0X, -1, None)       # rocked straight from right to left
    t.p.axis(e.ABS_HAT0X, 0, None)
    assert t.x.take() == [("key", "Up", True), ("key", "Up", False), ("key", "Right", True),
                          ("key", "Right", False), ("key", "Left", True), ("key", "Left", False)]


def test_face_and_shoulder_buttons():
    t = make()
    tap(t.p, e.BTN_NORTH)                 # X = Enter
    tap(t.p, e.BTN_TL)
    tap(t.p, e.BTN_TR)
    assert t.x.take() == [("key", "Return", True), ("key", "Return", False), ("key", "Prior", True),
                          ("key", "Prior", False), ("key", "Next", True), ("key", "Next", False)]
    tap(t.p, e.BTN_WEST)                  # Y = on-screen keyboard
    assert t.ran == [["wagon-osk"]]


def test_start_and_select_taps():
    t = make()
    tap(t.p, e.BTN_START)
    tap(t.p, e.BTN_SELECT)
    assert t.x.take() == [("keys", "Super_L", "p"), ("keys", "Super_L", "j")]


def test_in_menu_a_and_b_are_enter_and_escape():
    t = make(menu=True)
    tap(t.p, e.BTN_SOUTH)
    tap(t.p, e.BTN_EAST)
    assert t.x.take() == [("key", "Return", True), ("key", "Return", False),
                          ("key", "Escape", True), ("key", "Escape", False)]


# ------------------------------------------------------------------ switching
def test_select_start_held_toggles_without_taps():
    t = make()
    t.p.key(e.BTN_SELECT, 1)
    t.p.key(e.BTN_START, 1)
    run_for(t, 0.5)
    assert t.p.s.desktop                  # not yet
    run_for(t, 0.4)
    assert not t.p.s.desktop and t.saved == [False]
    run_for(t, 2)                         # still held: switches once
    t.p.key(e.BTN_START, 0)
    t.p.key(e.BTN_SELECT, 0)
    assert t.x.take() == [] and t.saved == [False]
    assert "off" in t.notes[-1][0]
    # off: sticks and buttons do nothing on the desktop
    t.p.axis(e.ABS_RX, 32767, STICK)
    tap(t.p, e.BTN_SOUTH)
    run_for(t, 0.3)
    assert t.x.take() == [] and t.x.dx == 0
    # and back on
    t.p.key(e.BTN_START, 1)
    t.p.key(e.BTN_SELECT, 1)
    run_for(t, 0.9)
    assert t.p.s.desktop and t.saved == [False, True]


def test_quick_select_start_does_not_toggle():
    t = make()
    t.p.key(e.BTN_SELECT, 1)
    t.p.key(e.BTN_START, 1)
    run_for(t, 0.2)
    t.p.key(e.BTN_SELECT, 0)
    t.p.key(e.BTN_START, 0)
    assert t.p.s.desktop and t.x.take() == []


def test_home_hold_toggles_and_aya_tap_opens_launcher():
    t = make()
    t.p.key(wp.AYA, 1)
    t.p.key(wp.AYA, 0)
    assert t.x.take() == [("keys", "Super_L", "p")]
    t.p.key(wp.AYA, 1)
    run_for(t, 1.0)
    t.p.key(wp.AYA, 0)
    assert not t.p.s.desktop and t.x.take() == []      # held: switched, no launcher


def test_home_combos_still_work():
    t = make()
    t.p.key(e.BTN_MODE, 1)
    tap(t.p, e.BTN_SOUTH)
    t.p.axis(e.ABS_HAT0X, 1, None)
    t.p.axis(e.ABS_HAT0X, 0, None)
    t.p.key(e.BTN_MODE, 0)
    assert t.x.take() == [("keys", "Super_L", "p"), ("keys", "Super_L", "2")]
    t.p.key(e.BTN_MODE, 1)
    tap(t.p, e.BTN_THUMBR)                # Home+R3: desktop mode on/off
    t.p.key(e.BTN_MODE, 0)
    assert not t.p.s.desktop


def test_pause_releases_held_buttons_and_stops():
    t = make()
    t.p.key(e.BTN_SOUTH, 1)
    t.p.axis(e.ABS_HAT0Y, 1, None)
    t.x.take()
    assert t.p.set_paused("fakegame is full screen")
    assert sorted(t.x.take()) == [("btn", 1, False), ("key", "Down", False)]
    t.p.key(e.BTN_SOUTH, 0)
    t.p.axis(e.ABS_RX, 32767, STICK)
    tap(t.p, e.BTN_EAST)
    run_for(t, 0.3)
    assert t.x.take() == [] and t.x.dx == 0
    t.p.set_paused("")
    run_for(t, 0.2)
    assert t.x.dx > 0


# ------------------------------------------------------------------ games
def S(**kw):
    c = dict(wp.DEFAULTS, desktop="on")
    c.update(kw)
    return wp.Settings(c)


@pytest.mark.parametrize("info,why", [
    (None, None),
    (("St", "st", 1, False), None),
    (("St", "st", 1, True), None),                      # full-screen terminal: still desktop
    (("firefox", "Navigator", 1, True), None),          # full-screen video
    (("steam", "steam", 1, False), "Steam is in front"),
    (("steam_app_1091500", "steam_app_1091500", 1, False), "a Steam game is in front"),
    (("halo.exe", "halo.exe", 1, False), "halo.exe (Windows game) is in front"),
    (("fakegame", "fakegame", 1, True), "fakegame is full screen"),
    (("fakegame", "fakegame", 1, False), None),
])
def test_game_window(info, why):
    assert wp.game_window(info, S()) == why


def test_game_window_user_lists():
    assert wp.game_window(("mygame", "mygame", 1, False), S(game_apps="MyGame")) == "mygame is in front"
    assert wp.game_window(("kodi", "kodi", 1, True), S(desktop_apps="kodi")) is None


def test_holders_finds_other_processes_with_the_pad_open(tmp_path):
    proc = tmp_path / "proc"
    for pid, comm, target in [(10, "fakegame", "/dev/input/event7"), (11, "steam", "/dev/input/event7"),
                              (12, "zsh", "/dev/pts/1"), (13, "game2", "/dev/input/js0")]:
        (proc / str(pid) / "fd").mkdir(parents=True)
        (proc / str(pid) / "comm").write_text(comm + "\n")
        os.symlink(target, proc / str(pid) / "fd" / "3")
    got = wp.holders({"/dev/input/event7", "/dev/input/js0"}, me=1, proc=str(proc))
    assert sorted(got) == [(10, "fakegame"), (13, "game2")]


# ------------------------------------------------------------------ settings file
def test_conf_roundtrip(tmp_path):
    f = tmp_path / "pad.conf"
    f.write_text("# mine\npointer: left\nspeed: 150\n")
    wp.write_conf("desktop", "off", str(f))
    c = wp.read_conf(str(f))
    assert c["desktop"] == "off" and c["pointer"] == "left" and c["speed"] == "150"
    assert "# mine" in f.read_text()
    s = wp.Settings(c)
    assert not s.desktop and not s.pointer_right and s.speed == 1.5 and s.games
    assert wp.Settings(dict(c, speed="9000")).speed == 4.0
