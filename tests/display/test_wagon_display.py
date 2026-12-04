"""wagon display on the AYANEO Flip 1S KB: a 1080x1920 portrait panel that WagonOS turns left.

Owner's bug (2026-12-03): changing the resolution turned the screen. The menu offered the
panel's raw modes, so "1920x1080" (a landscape mode on a portrait panel) came out portrait once
turned left. Runs against tests/display/fake-xrandr, never a real X server.
"""
import json
import os
import subprocess
from pathlib import Path

import pytest

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
WAGON_DISPLAY = REPO / "packages/wagonos-desktop/wagon-display"
WAGON_ROTATE = REPO / "packages/wagonos-desktop/wagon-rotate"


class Box:
    def __init__(self, tmp: Path):
        self.tmp = tmp
        self.state = tmp / "xrandr.json"
        self.bin = tmp / "bin"
        self.bin.mkdir()
        (self.bin / "xrandr").symlink_to(HERE / "fake-xrandr")
        (self.bin / "wagon-display").symlink_to(WAGON_DISPLAY)
        self.touch_log = tmp / "touch.log"
        t = self.bin / "wagon-touch"
        t.write_text(f'#!/bin/sh\necho "$*" >> "{self.touch_log}"\n')
        t.chmod(0o755)
        self.conf = tmp / "config/wagonos/displays.conf"
        self.set_state("1080x1920", "120.00", "left")   # what wagon-rotate does at login

    def set_state(self, mode, rate, rotation, scale=None):
        self.state.write_text(json.dumps({"mode": mode, "rate": rate, "rotation": rotation, "scale": scale}))

    def get(self):
        return json.loads(self.state.read_text())

    def env(self, **extra):
        e = {"PATH": f"{self.bin}:/usr/bin:/bin", "HOME": str(self.tmp), "DISPLAY": ":fake",
             "XDG_CONFIG_HOME": str(self.tmp / "config"), "FAKE_XRANDR_STATE": str(self.state),
             "WAGON_TEST": "1"}
        e.update(extra)
        return e

    def run(self, *args, menu_answers=None, check=True):
        extra = {}
        if menu_answers is not None:
            answers = self.tmp / "answers"
            answers.write_text("\n".join(menu_answers) + "\n")
            fm = self.bin / "fake-menu"
            # picks the first item matching the next answer; logs every menu it was shown
            fm.write_text(f'''#!/bin/bash
opts="$(cat)"; p=""; while [[ $# -gt 0 ]]; do [[ $1 == -p ]] && p=$2; shift; done
a="$(head -n1 {answers})"; sed -i 1d {answers}
printf 'MENU[%s]\\n%s\\n' "$p" "$opts" >> {self.tmp}/menu.log
[[ -z "$a" ]] && exit 1; grep -m1 -- "$a" <<< "$opts" || exit 1
''')
            fm.chmod(0o755)
            extra["WAGON_MENU"] = str(fm)
        r = subprocess.run([str(WAGON_DISPLAY), *args], env=self.env(**extra), capture_output=True,
                           text=True, stdin=subprocess.DEVNULL)
        if check:
            assert r.returncode == 0, r.stderr
        return r

    def screen(self):
        out = subprocess.run(["xrandr", "--current"], env=self.env(), capture_output=True, text=True).stdout
        return next(l for l in out.splitlines() if l.startswith("eDP-1"))


@pytest.fixture
def box(tmp_path):
    return Box(tmp_path)


def landscape(box):
    return " 1920x1080+0+0 left " in box.screen() or " 1280x720+0+0 left " in box.screen()


def test_list_shows_sizes_as_seen(box):
    out = box.run("list").stdout.splitlines()
    assert out[0] == "eDP-1: 1920x1080 at 120 Hz, left (main)"
    assert out[1].split() == ["1920x1080", "native", "120", "144.11", "90", "60"]
    sizes = [l.split()[0] for l in out[1:]]
    assert "1080x1920" not in sizes                     # nothing portrait on a landscape screen
    assert all(int(s.split("x")[0]) > int(s.split("x")[1]) for s in sizes)
    assert sizes.count("1920x1080") == 1
    assert "1280x720" in sizes and all(l.split()[1] == "scaled" for l in out[2:])


def test_refresh_144_keeps_landscape(box):
    box.run("set", "eDP-1", "--rate", "144", "--yes")
    assert box.get() == {"mode": "1080x1920", "rate": "144.11", "rotation": "left", "scale": None}
    assert " 1920x1080+0+0 left " in box.screen()
    assert box.conf.read_text().splitlines()[1] == "eDP-1 1080x1920 144.11 left"
    assert "map" in box.touch_log.read_text()


def test_1920x1080_is_the_native_mode_turned(box):
    box.set_state("1080x1920", "144.11", "left")
    box.run("set", "eDP-1", "--mode", "1920x1080", "--yes")
    assert box.get() == {"mode": "1080x1920", "rate": "144.11", "rotation": "left", "scale": None}


def test_lower_resolution_keeps_landscape(box):
    box.run("set", "eDP-1", "--mode", "1280x720", "--rate", "144", "--yes")
    assert box.get() == {"mode": "1080x1920", "rate": "144.11", "rotation": "left", "scale": "1280x720"}
    assert " 1280x720+0+0 left " in box.screen()
    assert box.conf.read_text().splitlines()[1] == "eDP-1 1080x1920 144.11 left 1280x720"
    assert box.run("list").stdout.splitlines()[0] == "eDP-1: 1280x720 (scaled) at 144.11 Hz, left (main)"
    # a refresh change afterwards keeps the size and the rotation
    box.run("set", "eDP-1", "--rate", "60", "--yes")
    assert box.get() == {"mode": "1080x1920", "rate": "60.00", "rotation": "left", "scale": "1280x720"}
    # back to native drops the scaling
    box.run("set", "eDP-1", "--mode", "1920x1080", "--yes")
    assert box.get()["scale"] is None and box.get()["rotation"] == "left"


def test_every_xrandr_change_names_the_rotation(box):
    box.run("set", "eDP-1", "--mode", "1600x900", "--yes")
    box.run("set", "eDP-1", "--rate", "90", "--yes")
    changes = [l for l in (box.tmp / "xrandr.json.log").read_text().splitlines() if l.startswith("--output")]
    assert changes and all("--rotate left" in l for l in changes)


def test_menu_resolution_go_back_restores_mode_rotation_and_scale(box):
    box.run("set", "eDP-1", "--mode", "1280x720", "--yes")
    before = box.get()
    # Resolution -> 1600x900 -> "Go back"
    box.run("menu", menu_answers=["^Resolution", "^1600x900", "^Go back", ""])
    assert box.get() == before
    menus = (box.tmp / "menu.log").read_text()
    res = menus.split("MENU[eDP-1: resolution")[1].split("MENU[")[0].splitlines()[1:]
    assert res[0] == "1920x1080  (native)"
    assert "1280x720  (scaled, now)" in res
    assert not any(l.startswith("1080x1920") for l in res)


def test_menu_resolution_timeout_reverts(box):
    # the confirm menu closes without an answer (what the 15 s timeout does): back to before
    box.run("menu", menu_answers=["^Resolution", "^1280x720", "", ""])
    assert box.get() == {"mode": "1080x1920", "rate": "120.00", "rotation": "left", "scale": None}
    assert not box.conf.exists() or "1280x720" not in box.conf.read_text()


def test_menu_keep_lower_resolution(box):
    box.run("menu", menu_answers=["^Resolution", "^1280x720", "^Keep", ""])
    assert box.get() == {"mode": "1080x1920", "rate": "120.00", "rotation": "left", "scale": "1280x720"}


def test_menu_refresh_keeps_rotation(box):
    box.run("menu", menu_answers=["^Refresh", "^144", "^Keep", ""])
    assert box.get() == {"mode": "1080x1920", "rate": "144.11", "rotation": "left", "scale": None}


def test_rotation_change_drops_scale_when_shape_changes(box):
    box.run("set", "eDP-1", "--mode", "1280x720", "--yes")
    box.run("set", "eDP-1", "--rotate", "right", "--yes")       # still landscape: keep 1280x720
    assert box.get() == {"mode": "1080x1920", "rate": "120.00", "rotation": "right", "scale": "1280x720"}
    box.run("set", "eDP-1", "--rotate", "normal", "--yes")      # portrait: the panel as it is
    assert box.get() == {"mode": "1080x1920", "rate": "120.00", "rotation": "normal", "scale": None}


def test_login_reapplies_saved_size_and_rotation(box):
    box.run("set", "eDP-1", "--mode", "1280x720", "--rate", "144", "--yes")
    box.set_state("1080x1920", "120.00", "normal")              # fresh login: X starts unrotated
    subprocess.run(["sh", str(WAGON_ROTATE)], env=box.env(), check=True)
    assert box.get() == {"mode": "1080x1920", "rate": "144.11", "rotation": "left", "scale": "1280x720"}


def test_old_broken_saved_setting_is_healed(box):
    # what the old menu saved when you picked 1920x1080: a landscape mode on the turned panel
    box.conf.parent.mkdir(parents=True)
    box.conf.write_text("# old\neDP-1 1920x1080 60.01 left\n")
    box.run("apply")
    st = box.get()
    assert (st["mode"], st["rotation"], st["scale"]) == ("1080x1920", "left", None)
    box.conf.write_text("# old\neDP-1 1280x720 60.00 left\n")
    box.run("apply")
    st = box.get()
    assert (st["mode"], st["rotation"], st["scale"]) == ("1080x1920", "left", "1280x720")


def test_unrotated_panel_lists_raw_modes(box):
    box.set_state("1080x1920", "120.00", "normal")
    out = box.run("list").stdout.splitlines()
    assert out[1].split()[:2] == ["1080x1920", "native"]
    assert any(l.split()[0] == "1920x1080" for l in out[2:])
