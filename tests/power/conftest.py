"""Fake machines for the power tests: a /sys tree, /proc/cpuinfo and /etc under a temp dir.

Nothing here touches the real /sys or /etc: power-helper only uses WAGON_POWER_TEST_ROOT
when it is not running as root, and wagon-power only reads WAGON_POWER_SYS.
"""
import os
import stat
import subprocess
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
SETTINGS = REPO / "packages" / "wagonos-settings"
HELPER = SETTINGS / "power-helper"
WAGON_POWER = SETTINGS / "wagon-power"

CPUS = {
    "8840u": ("AuthenticAMD", "AMD Ryzen 7 8840U w/ Radeon 780M Graphics"),
    "hx370": ("AuthenticAMD", "AMD Ryzen AI 9 HX 370 w/ Radeon 890M"),
    "z1e": ("AuthenticAMD", "AMD Ryzen Z1 Extreme"),
    "unknown_mobile": ("AuthenticAMD", "AMD Ryzen 5 9999U with Radeon Graphics"),
    "desktop": ("AuthenticAMD", "AMD Ryzen 9 7950X 16-Core Processor"),
    "intel": ("GenuineIntel", "Intel(R) Core(TM) i7-1165G7 @ 2.80GHz"),
}


def write(path: Path, text: str):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)


class Machine:
    def __init__(self, root: Path):
        self.root = root
        self.ps = root / "sys/class/power_supply"
        self.log = root / "log"
        self.ryzenadj = root / "ryzenadj"
        write(self.ryzenadj, '#!/bin/sh\necho "ryzenadj $*" >> "%s"\nexit ${FAKE_RYZENADJ_RC:-0}\n' % self.log)
        self.ryzenadj.chmod(0o755)
        self.cpu("8840u")

    def cpu(self, which):
        vendor, model = CPUS[which]
        write(self.root / "proc/cpuinfo",
              f"processor\t: 0\nvendor_id\t: {vendor}\nmodel name\t: {model}\n\n"
              f"processor\t: 1\nvendor_id\t: {vendor}\nmodel name\t: {model}\n")

    def battery(self, name="BAT0", capacity=54, status="Discharging", limit=True, start=True,
                energy_now=27_000_000, energy_full=50_000_000, power_now=12_000_000):
        b = self.ps / name
        write(b / "type", "Battery\n")
        write(b / "capacity", f"{capacity}\n")
        write(b / "status", f"{status}\n")
        write(b / "energy_now", f"{energy_now}\n")
        write(b / "energy_full", f"{energy_full}\n")
        write(b / "power_now", f"{power_now}\n")
        if limit:
            write(b / "charge_control_end_threshold", "100\n")
        if start:
            write(b / "charge_control_start_threshold", "0\n")
        return b

    def charger(self, online=False, name="ADP1"):
        write(self.ps / name / "type", "Mains\n")
        write(self.ps / name / "online", "1\n" if online else "0\n")

    def mouse_battery(self):
        b = self.ps / "hidpp_battery_0"
        write(b / "type", "Battery\n")
        write(b / "scope", "Device\n")
        write(b / "capacity", "90\n")
        write(b / "status", "Discharging\n")

    def backlight(self, cur=128, maxb=255, name="amdgpu_bl1"):
        d = self.root / "sys/class/backlight" / name
        write(d / "brightness", f"{cur}\n")
        write(d / "max_brightness", f"{maxb}\n")
        write(d / "type", "raw\n")

    def cpufreq(self):
        c = self.root / "sys/devices/system/cpu/cpu0/cpufreq"
        write(c / "scaling_governor", "powersave\n")
        write(c / "energy_performance_preference", "balance_performance\n")
        write(c / "scaling_driver", "amd-pstate-epp\n")

    def read(self, rel):
        return (self.root / rel).read_text()

    def logged(self):
        return self.log.read_text().splitlines() if self.log.exists() else []

    def env(self, **extra):
        e = {k: v for k, v in os.environ.items() if not k.startswith("WAGON_")}
        e.update(WAGON_POWER_TEST_ROOT=str(self.root), WAGON_POWER_TEST_RYZENADJ=str(self.ryzenadj))
        e.update(extra)
        return e

    def helper(self, *args, **env):
        return subprocess.run([str(HELPER), *args], env=self.env(**env), capture_output=True, text=True)


@pytest.fixture
def machine(tmp_path):
    if os.geteuid() == 0:
        pytest.skip("run the tests as a normal user (as root the helper ignores the test root)")
    return Machine(tmp_path / "root")
