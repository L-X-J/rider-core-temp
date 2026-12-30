"""Exercise the production flash ring, five-second scheduler and ATT snapshot."""
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
RIDER = ROOT / "apps/rider_core_temp"


class RiderLogTest(unittest.TestCase):
    def test_logging_and_snapshot(self):
        compiler = shutil.which("cc")
        if not compiler:
            self.skipTest("host C compiler not installed")
        with tempfile.TemporaryDirectory() as directory:
            tmp = Path(directory)
            (tmp / "system").mkdir()
            (tmp / "system/includes.h").write_text("""
#include <stdio.h>
#include <stdint.h>
#include <assert.h>
typedef uint8_t u8;
typedef int OS_MUTEX;
static inline int os_mutex_create(int *m) { *m = 0; return 0; }
static inline int os_mutex_pend(int *m, int t) { assert(!t && !*m); *m = 1; return 0; }
static inline int os_mutex_post(int *m) { assert(*m); *m = 0; return 0; }
uint32_t sys_timer_get_ms(void);
""")
            (tmp / "app_config.h").write_text(
                "#define RIDER_CORE_TEMP_PUBLISH_MODE 3\n#define TCFG_CHARGE_ENABLE 1\n"
            )
            exe = tmp / "log"
            subprocess.run([
                compiler, "-std=c99", "-Wall", "-Wextra", "-Werror",
                "-I", tmp, "-I", RIDER / "include", "-I", RIDER / "modules/log",
                RIDER / "modules/log/rider_log_store.c", RIDER / "modules/log/rider_log.c",
                RIDER / "modules/bt/rider_history.c", ROOT / "tools/test_rider_log.c",
                "-o", exe,
            ], check=True)
            output = subprocess.run([exe], check=True, stdout=subprocess.PIPE, text=True)
            pages = [line[4:] for line in output.stdout.splitlines() if line.startswith("MTU ")]
            fixture = ROOT / "mobile/test/fixtures/history_v2.txt"
            self.assertEqual(pages, fixture.read_text().splitlines())


if __name__ == "__main__":
    unittest.main()
