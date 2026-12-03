"""power-helper: the root half of the power settings (run through pkexec)."""
import subprocess

import pytest

from conftest import HELPER


def conf(m):
    p = m.root / "etc/wagonos/power.conf"
    return p.read_text() if p.exists() else ""


@pytest.mark.parametrize("cpu,expect", [
    ("8840u", ("8", "28", "15")),
    ("hx370", ("8", "28", "17")),
    ("z1e", ("7", "25", "15")),
    ("unknown_mobile", ("8", "15", "15")),
])
def test_limits_known_cpus(machine, cpu, expect):
    machine.cpu(cpu)
    r = machine.helper("limits")
    assert r.returncode == 0, r.stderr
    vals = dict(line.split("=", 1) for line in r.stdout.splitlines())
    assert (vals["min"], vals["max"], vals["default"]) == expect


@pytest.mark.parametrize("cpu", ["desktop", "intel"])
def test_no_tdp_on_desktop_or_intel(machine, cpu):
    machine.cpu(cpu)
    assert machine.helper("limits").returncode == 1
    r = machine.helper("set", "tdp=15")
    assert r.returncode == 1 and "not allowed" in r.stderr
    assert not machine.logged()


def test_tdp_in_range_runs_ryzenadj(machine):
    r = machine.helper("set", "tdp=20")
    assert r.returncode == 0, r.stderr
    assert machine.logged() == ["ryzenadj --stapm-limit=20000 --slow-limit=20000 --fast-limit=25000"]
    assert "tdp=20" in conf(machine)


def test_tdp_fast_limit_never_above_max(machine):
    assert machine.helper("set", "tdp=28").returncode == 0
    assert machine.logged() == ["ryzenadj --stapm-limit=28000 --slow-limit=28000 --fast-limit=28000"]


@pytest.mark.parametrize("value", ["29", "7", "0", "100", "abc", "15W", "-5", "15\nlid=ignore", "1e2", ""])
def test_tdp_out_of_range_or_junk_refused(machine, value):
    r = machine.helper("set", f"tdp={value}")
    assert r.returncode == 1
    assert not machine.logged()
    assert conf(machine) == ""


def test_ryzenadj_failure_not_saved(machine):
    r = machine.helper("set", "tdp=15", FAKE_RYZENADJ_RC="1")
    assert r.returncode == 1 and "ryzenadj" in r.stderr
    assert "tdp=" not in conf(machine)


def test_tdp_off_does_not_run_ryzenadj(machine):
    assert machine.helper("set", "tdp=15").returncode == 0
    assert machine.helper("set", "tdp=off").returncode == 0
    assert len(machine.logged()) == 1
    assert conf(machine).count("tdp=") == 1 and "tdp=off" in conf(machine)


def test_charge_limit_sets_end_and_start(machine):
    b = machine.battery()
    assert machine.helper("set", "charge_limit=80").returncode == 0
    assert (b / "charge_control_end_threshold").read_text().strip() == "80"
    assert (b / "charge_control_start_threshold").read_text().strip() == "75"
    assert "charge_limit=80" in conf(machine)
    assert machine.helper("set", "charge_limit=off").returncode == 0
    assert (b / "charge_control_end_threshold").read_text().strip() == "100"
    assert (b / "charge_control_start_threshold").read_text().strip() == "0"


def test_charge_limit_end_only_battery(machine):
    b = machine.battery(start=False)
    assert machine.helper("set", "charge_limit=60").returncode == 0
    assert (b / "charge_control_end_threshold").read_text().strip() == "60"
    assert not (b / "charge_control_start_threshold").exists()


def test_charge_limit_ignores_mouse_battery(machine):
    machine.battery()
    machine.mouse_battery()
    (machine.ps / "hidpp_battery_0" / "charge_control_end_threshold").write_text("100\n")
    assert machine.helper("set", "charge_limit=80").returncode == 0
    assert (machine.ps / "hidpp_battery_0" / "charge_control_end_threshold").read_text().strip() == "100"


def test_charge_limit_not_supported(machine):
    machine.battery(limit=False, start=False)
    r = machine.helper("set", "charge_limit=80")
    assert r.returncode == 1 and "no charge limit" in r.stderr
    assert conf(machine) == ""


def test_charge_limit_firmware_refuses(machine):
    b = machine.battery()
    (b / "charge_control_end_threshold").chmod(0o444)
    r = machine.helper("set", "charge_limit=80")
    assert r.returncode == 1
    assert "charge_limit" not in conf(machine)


@pytest.mark.parametrize("value", ["49", "101", "8O", "80;reboot", "080080", " 80"])
def test_charge_limit_junk_refused(machine, value):
    b = machine.battery()
    assert machine.helper("set", f"charge_limit={value}").returncode == 1
    assert (b / "charge_control_end_threshold").read_text().strip() == "100"


def test_lid_and_power_button_dropin(machine):
    r = machine.helper("set", "lid=suspend", "lid_ac=ignore", "power_button=suspend")
    assert r.returncode == 0, r.stderr
    d = machine.read("etc/systemd/logind.conf.d/50-wagonos-power.conf")
    assert "[Login]" in d
    assert "HandleLidSwitch=suspend" in d
    assert "HandleLidSwitchExternalPower=ignore" in d
    assert "HandlePowerKey=suspend" in d
    assert machine.logged() == ["reload-logind"]


@pytest.mark.parametrize("pair", ["lid=lock", "power_button=reboot", "lid=suspend\nHandlePowerKey=ignore",
                                  "HandleLidSwitch=ignore", "shell=/bin/sh", "tdp", "=5"])
def test_unknown_or_bad_settings_refused(machine, pair):
    r = machine.helper("set", pair)
    assert r.returncode == 1
    assert conf(machine) == ""
    assert not (machine.root / "etc/systemd/logind.conf.d/50-wagonos-power.conf").exists()


def test_all_or_nothing(machine):
    b = machine.battery()
    r = machine.helper("set", "charge_limit=80", "tdp=99")
    assert r.returncode == 1
    assert (b / "charge_control_end_threshold").read_text().strip() == "100"
    assert conf(machine) == "" and not machine.logged()


def test_apply_reapplies_saved(machine):
    b = machine.battery()
    assert machine.helper("set", "charge_limit=85", "tdp=18").returncode == 0
    (b / "charge_control_end_threshold").write_text("100\n")      # firmware reset (e.g. after sleep)
    machine.log.unlink()
    assert machine.helper("apply").returncode == 0
    assert (b / "charge_control_end_threshold").read_text().strip() == "85"
    assert machine.logged() == ["ryzenadj --stapm-limit=18000 --slow-limit=18000 --fast-limit=22000"]


def test_apply_goes_on_when_one_part_fails(machine):
    b = machine.battery()
    (machine.root / "etc/wagonos").mkdir(parents=True)
    (machine.root / "etc/wagonos/power.conf").write_text("tdp=18\ncharge_limit=80\n")
    r = machine.helper("apply", FAKE_RYZENADJ_RC="1")
    assert r.returncode == 1
    assert (b / "charge_control_end_threshold").read_text().strip() == "80"


def test_apply_ignores_hand_edited_junk(machine):
    (machine.root / "etc/wagonos").mkdir(parents=True)
    (machine.root / "etc/wagonos/power.conf").write_text("tdp=60\n")
    assert machine.helper("apply").returncode == 0
    assert not machine.logged()


def test_needs_root_without_test_root():
    import os
    env = {k: v for k, v in os.environ.items() if not k.startswith("WAGON_")}
    r = subprocess.run([str(HELPER), "set", "tdp=15"], env=env, capture_output=True, text=True)
    assert r.returncode == 1 and "root" in r.stderr


def test_policy_points_at_helper():
    from conftest import SETTINGS
    pol = (SETTINGS / "org.wagonos.power.policy").read_text()
    assert "/usr/lib/wagonos/power-helper" in pol
    assert "<allow_any>auth_admin</allow_any>" in pol
