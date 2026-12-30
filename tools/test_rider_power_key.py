"""Drive the production key scanner without resetting a real board."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


class RiderPowerKeyTest(unittest.TestCase):
    def test_usb_gesture_and_power_key(self):
        compiler = shutil.which("cc")
        if not compiler:
            self.skipTest("host C compiler not installed")
        with tempfile.TemporaryDirectory() as directory:
            tmp = Path(directory)
            for header in ("system/includes.h", "app_config.h", "asm/power_interface.h",
                           "asm/wdt.h", "debug.h"):
                (tmp / header).parent.mkdir(exist_ok=True)
                (tmp / header).touch()
            for charge in (0, 1):
                with self.subTest(charge=charge):
                    exe = tmp / "power_key"
                    subprocess.run([
                        compiler, "-std=c99", "-Wall", "-Wextra", "-Werror",
                        "-I", tmp, "-I", ROOT / "apps/rider_core_temp/include",
                        f"-DTCFG_CHARGE_ENABLE={charge}",
                        ROOT / "tools/test_rider_power_key.c", "-o", exe,
                    ], check=True)
                    subprocess.run([exe], check=True)
