"""wagon-power: status, menu, settings and the idle/battery watcher, on fake machines."""
import os
import subprocess
from pathlib import Path

import pytest

from conftest import HELPER, WAGON_POWER


@pytest.fixture
def wp(machine, tmp_path):
    """Run wagon-power against the fake machine; menus answer from a queue."""
    home = tmp_path / "home"
    (home / ".config").mkdir(parents=True)
    menulog = tmp_path / "menu.log"
    queue = tmp_path / "answers"
    fake_menu = tmp_path / "menu"
    fake_menu.write_text(f"""#!/bin/bash
prompt=""; while (( $# )); do [[ "$1" == -p ]] && prompt="$2"; shift; done
{{ echo "== $prompt"; cat; }} >> "{menulog}"
[[ -s "{queue}" ]] || exit 1
head -n1 "{queue}"; sed -i 1d "{queue}"
""")
    fake_menu.chmod(0o755)
    idle = tmp_path / "idle"
    idle.write_text("0\n")
    fake_idle = tmp_path / "wagon-idle"
    fake_idle.write_text(f'#!/bin/sh\ncat "{idle}"\n')
    fake_idle.chmod(0o755)
    test_log = tmp_path / "actions"

    class WP:
        m = machine
        conf = home / ".config/wagonos/power.conf"

        def env(self, **extra):
            e = machine.env(HOME=str(home), XDG_CONFIG_HOME=str(home / ".config"),
                            XDG_RUNTIME_DIR=str(tmp_path),
                            WAGON_POWER_SYS=str(machine.root / "sys"),
                            WAGON_POWER_SYSCONF=str(machine.root / "etc/wagonos/power.conf"),
                            WAGON_POWER_HELPER=str(HELPER), WAGON_MENU=str(fake_menu),
                            WAGON_TEST=str(test_log), WAGON_IDLE=str(fake_idle))
            e.update(extra)
            return e

        def run(self, *args, answers=(), **extra):
            queue.write_text("".join(a + "\n" for a in answers))
            return subprocess.run([str(WAGON_POWER), *args], env=self.env(**extra),
                                  capture_output=True, text=True, timeout=20)

        def script(self, body, **extra):
            """Source wagon-power's functions and run some bash."""
            return subprocess.run(["bash", "-c", f'WAGON_POWER_LIB=1 source "{WAGON_POWER}"\n{body}'],
                                  env=self.env(**extra), capture_output=True, text=True, timeout=20)

        def menus(self):
            return menulog.read_text() if menulog.exists() else ""

        def actions(self):
            return test_log.read_text().splitlines() if test_log.exists() else []

        def set_idle(self, seconds):
            idle.write_text(f"{int(seconds * 1000)}\n")

    return WP()


def laptop(m):
    m.battery()
    m.charger(online=False)
    m.mouse_battery()
    m.backlight()
    m.cpufreq()


# ------------------------------------------------------------ status
def test_status_laptop(wp):
    laptop(wp.m)
    r = wp.run("status")
    assert r.returncode == 0, r.stderr
    out = r.stdout
    assert "Battery:        54%, 2 h 15 min left" in out
    assert "TDP:            firmware default (range 8-28 W for AMD Ryzen 7 8840U" in out
    assert "Charge limit:   off" in out
    assert "Brightness:     50%" in out
    assert "Lid closed:     suspend on battery, suspend plugged in" in out
    assert "governor powersave, EPP balance_performance (amd-pstate-epp)" in out


def test_status_desktop_hides_battery_things(wp):
    wp.m.cpu("desktop")
    r = wp.run("status")
    assert r.returncode == 0, r.stderr
    assert "none (desktop)" in r.stdout
    for hidden in ("TDP", "Charge limit", "Lid", "Low battery", "Brightness"):
        assert hidden not in r.stdout
    assert "Screen off:     never" in r.stdout      # desktops keep the old "never"


def test_status_charging_time(wp):
    wp.m.battery(capacity=54, status="Charging")
    wp.m.charger(online=True)
    r = wp.run("status")
    assert "54%, charging, full in 1 h 55 min" in r.stdout   # (50-27)/12 h


def test_status_charge_based_battery(wp):
    b = wp.m.battery()
    for f in ("energy_now", "energy_full", "power_now"):
        (b / f).unlink()
    (b / "charge_now").write_text("2000000\n")
    (b / "charge_full").write_text("4000000\n")
    (b / "current_now").write_text("1000000\n")
    assert "54%, 2 h 0 min left" in wp.run("status").stdout


# ------------------------------------------------------------ menu
def test_menu_laptop_items(wp):
    laptop(wp.m)
    wp.run("menu")
    menu = wp.menus()
    assert "== Power and battery · 54%, 2 h 15 min left" in menu
    for item in ("TDP (CPU power limit): firmware default", "Battery charge limit: off",
                 "Screen brightness: 50%", "Dim the screen after: 3 min",
                 "Screen off: 5 min on battery, 15 min plugged in",
                 "Sleep: 15 min on battery, never plugged in", "Lid closed: suspend",
                 "Low battery: warn at 15%, suspend at 5%", "Power button: poweroff",
                 "CPU: governor powersave"):
        assert item in menu, item


def test_menu_desktop_items(wp):
    wp.m.cpu("desktop")
    wp.run("menu")
    menu = wp.menus()
    assert "== Power and battery\n" in menu
    for hidden in ("TDP", "charge limit", "brightness", "Dim", "Lid", "Low battery"):
        assert hidden not in menu, hidden
    assert "Screen off after: never" in menu and "Sleep after: never" in menu


def test_menu_charge_limit_not_supported(wp):
    wp.m.battery(limit=False, start=False)
    wp.run("menu", answers=["Battery charge limit: not supported by this battery", "OK"])
    assert "Battery charge limit: not supported by this battery" in wp.menus()
    assert "== This battery's firmware has no charge limit" in wp.menus()


def test_menu_set_charge_limit(wp):
    laptop(wp.m)
    wp.run("menu", answers=["Battery charge limit: off", "80%"])
    assert (wp.m.ps / "BAT0/charge_control_end_threshold").read_text().strip() == "80"


def test_menu_tdp_custom_slider(wp):
    laptop(wp.m)
    wp.run("menu", answers=["TDP (CPU power limit): firmware default", "Custom (pick watts)", "12 W"])
    menu = wp.menus()
    assert "== TDP in watts (8-28 W for this CPU)\n8 W\n" in menu and "\n28 W\n" in menu and "29 W" not in menu
    assert wp.m.logged() == ["ryzenadj --stapm-limit=12000 --slow-limit=12000 --fast-limit=15000"]


def test_menu_tdp_presets(wp):
    laptop(wp.m)
    wp.run("menu", answers=["TDP (CPU power limit): firmware default", "Performance (22 W)"])
    assert wp.m.logged() == ["ryzenadj --stapm-limit=22000 --slow-limit=22000 --fast-limit=27000"]


def test_menu_tdp_error_is_shown(wp):
    laptop(wp.m)
    wp.run("menu", answers=["TDP (CPU power limit): firmware default", "Max (28 W)", "OK"], FAKE_RYZENADJ_RC="1")
    assert "ryzenadj couldn't set the power limit" in wp.menus()


def test_menu_lid(wp):
    laptop(wp.m)
    wp.run("menu", answers=["Lid closed: suspend", "Plugged in (now: )", "Do nothing"])
    d = (wp.m.root / "etc/systemd/logind.conf.d/50-wagonos-power.conf").read_text()
    assert "HandleLidSwitchExternalPower=ignore" in d


def test_menu_screen_off_on_battery(wp):
    laptop(wp.m)
    wp.run("menu", answers=["Screen off: 5 min on battery, 15 min plugged in", "On battery (now: 5 min)", "2 min"])
    assert "screen_off_bat=2" in wp.conf.read_text()
    assert "xset dpms 0 0 120" in wp.actions()


def test_menu_brightness(wp):
    laptop(wp.m)
    wp.run("menu", answers=["Screen brightness: 50%", "80%"])
    assert wp.actions() == ["busctl call org.freedesktop.login1 /org/freedesktop/login1/session/auto "
                            "org.freedesktop.login1.Session SetBrightness ssu backlight amdgpu_bl1 204"]


def test_menu_low_battery(wp):
    laptop(wp.m)
    wp.run("menu", answers=["Low battery: warn at 15%, suspend at 5%", "Then (now: suspend at 5%)", "Hibernate", "7%"])
    c = wp.conf.read_text()
    assert "low_action=hibernate" in c and "low_action_at=7" in c


def test_menu_profiles_missing(wp):
    """No power-profiles-daemon: the menu offers to install it."""
    wp.m.cpu("desktop")
    env_path = "/usr/bin:/bin"   # powerprofilesctl may or may not exist here; force "missing"
    fakebin = wp.m.root / "nobin"
    fakebin.mkdir()
    (fakebin / "powerprofilesctl").write_text("#!/bin/sh\nexit 1\n")
    (fakebin / "powerprofilesctl").chmod(0o755)
    wp.run("menu", PATH=f"{fakebin}:{env_path}")
    assert "Power profiles (install power-profiles-daemon)" in wp.menus()


def test_profile_set(wp):
    fakebin = wp.m.root / "bin"
    fakebin.mkdir()
    (fakebin / "powerprofilesctl").write_text("#!/bin/sh\n[ \"$1\" = get ] && echo balanced\n"
                                             "[ \"$1\" = list ] && printf '  performance:\\n* balanced:\\n  power-saver:\\n'\nexit 0\n")
    (fakebin / "powerprofilesctl").chmod(0o755)
    path = f"{fakebin}:/usr/bin:/bin"
    wp.run("menu", answers=["Power profile: balanced", "power-saver"], PATH=path)
    assert "performance\nbalanced\npower-saver" in wp.menus()
    assert wp.actions() == ["powerprofilesctl set power-saver"]


# ------------------------------------------------------------ CLI
def test_cli_set_refuses_junk(wp):
    assert wp.run("set", "sleep_bat", "abc").returncode == 1
    assert wp.run("set", "low_action", "rm").returncode == 1
    assert wp.run("set", "evil", "1").returncode == 1
    assert not wp.conf.exists()


def test_cli_tdp_and_charge(wp):
    laptop(wp.m)
    assert wp.run("tdp", "balanced").returncode == 0
    assert wp.run("charge-limit", "90").returncode == 0
    assert wp.run("charge-limit").stdout.strip() == "90"
    assert "now=15" in wp.run("tdp").stdout
    r = wp.run("tdp", "40")
    assert r.returncode == 1 and "not allowed" in r.stderr


def test_wagon_dispatches_power():
    wagon = WAGON_POWER.parent / "wagon"
    assert "power)" in wagon.read_text()


def test_apply_on_desktop_does_nothing(wp):
    wp.m.cpu("desktop")
    wp.run("apply")
    assert wp.actions() == []


def test_apply_on_laptop(wp):
    laptop(wp.m)
    wp.run("apply")
    assert wp.actions() == ["xset s off", "xset +dpms", "xset dpms 0 0 300", "watch"]


# ------------------------------------------------------------ the watcher
def test_watch_dims_and_restores(wp):
    laptop(wp.m)
    r = wp.script(f'''
echo 200000 > "$(dirname "$WAGON_IDLE")/idle"; watch_once; echo dimmed=$W_DIMMED
echo 2000 > "$(dirname "$WAGON_IDLE")/idle"; watch_once; echo dimmed=$W_DIMMED''')
    assert "dimmed=1\ndimmed=0" in r.stdout, r.stderr
    sets = [a.split()[-1] for a in wp.actions() if a.startswith("busctl")]
    assert sets == ["76", "127"]          # 30%, then back to 50%


def test_watch_sleeps_on_battery_once(wp):
    laptop(wp.m)
    wp.set_idle(16 * 60)
    wp.script("watch_once; watch_once; watch_once")
    assert wp.actions().count("systemctl suspend") == 1


def test_watch_no_sleep_on_ac_by_default(wp):
    laptop(wp.m)
    wp.m.charger(online=True)
    wp.set_idle(3 * 3600)
    wp.script("watch_once")
    assert "systemctl suspend" not in wp.actions()


def test_watch_respects_inhibitors(wp):
    laptop(wp.m)
    wp.set_idle(16 * 60)
    wp.script("watch_once", WAGON_INHIBITED="1")
    assert "systemctl suspend" not in wp.actions()


def test_watch_low_battery(wp):
    laptop(wp.m)
    (wp.m.ps / "BAT0/capacity").write_text("4\n")
    wp.script('''
WAGON_NOW=1000 watch_once; WAGON_NOW=1030 watch_once; WAGON_NOW=1061 watch_once; WAGON_NOW=1200 watch_once''')
    acts = wp.actions()
    notes = [a for a in acts if a.startswith("notify-send")]
    assert len(notes) == 2 and "Battery low: 4%" in notes[0] and "suspend in 1 minute" in notes[1]
    assert acts.count("systemctl suspend") == 1


def test_watch_low_battery_plugged_in_cancels(wp):
    laptop(wp.m)
    (wp.m.ps / "BAT0/capacity").write_text("4\n")
    wp.script('''
WAGON_NOW=1000 watch_once
echo 1 > "$WAGON_POWER_SYS/class/power_supply/ADP1/online"
WAGON_NOW=1061 watch_once''')
    assert "systemctl suspend" not in wp.actions()


def test_watch_screen_off_follows_charger(wp):
    laptop(wp.m)
    wp.script('''
watch_once
echo 1 > "$WAGON_POWER_SYS/class/power_supply/ADP1/online"
watch_once''')
    dpms = [a for a in wp.actions() if a.startswith("xset dpms")]
    assert dpms == ["xset dpms 0 0 300", "xset dpms 0 0 900"]
