"""Exercise production 1-Wire decoding with deterministic GPIO reads."""
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]


class M601Tests(unittest.TestCase):
    def test_conversion_retry_and_recovery(self):
        compiler = shutil.which("cc")
        if not compiler:
            self.skipTest("host C compiler not installed")
        with tempfile.TemporaryDirectory() as directory:
            tmp = Path(directory)
            (tmp / "system").mkdir()
            for name in ("system/includes.h", "app_config.h", "debug.h"):
                (tmp / name).touch()
            exe = tmp / "m601"
            subprocess.run([
                compiler, "-std=c99", "-Wall", "-Wextra", "-Werror",
                "-I", tmp, "-I", ROOT / "apps/rider_core_temp/include",
                ROOT / "tools/test_rider_m601.c", "-o", exe,
            ], check=True)
            subprocess.run([exe], check=True)


if __name__ == "__main__":
    unittest.main()
