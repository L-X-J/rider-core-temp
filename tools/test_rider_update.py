"""Check the actual boot registration code with private, in-memory VM and BTIF."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
RIDER = ROOT / "apps/rider_core_temp"


class RiderUpdateTest(unittest.TestCase):
    def test_registration_and_address_binding(self):
        compiler = shutil.which("cc")
        if not compiler:
            self.skipTest("host C compiler not installed")
        with tempfile.TemporaryDirectory() as directory:
            tmp = Path(directory)
            (tmp / "system").mkdir()
            for name in ("app_config", "app_main", "bt_common", "btcontroller_config",
                         "syscfg_id", "system/includes", "user_cfg", "debug"):
                (tmp / (name + ".h")).touch()
            for board, charge, factory in [(1, 1, 0), (1, 1, 1), (0, 0, 0), (1, 0, 1)]:
                with self.subTest(v004=board, charge=charge, factory=factory):
                    exe = tmp / "board"
                    subprocess.run([
                        compiler, "-std=c99", "-Wall", "-Wextra", "-Werror",
                        "-I", tmp, "-I", RIDER / "include", "-I", RIDER / "modules/system",
                        f"-DRIDER_BOARD_V004={board}", f"-DTCFG_CHARGE_ENABLE={charge}",
                        f"-DRIDER_FACTORY_V004={factory}",
                        ROOT / "tools/test_rider_update.c", "-o", exe,
                    ], check=True)
                    subprocess.run([exe], check=True)


if __name__ == "__main__":
    unittest.main()
