#!/usr/bin/env python3
"""Run production GATT callbacks against a deterministic two-peer controller."""

import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
RIDER = ROOT / "apps/rider_core_temp"


class RiderGattTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        compiler = shutil.which("cc")
        if not compiler:
            raise unittest.SkipTest("host C compiler not installed")
        cls.directory = tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls.directory.cleanup)
        directory = Path(cls.directory.name)
        # Stub only SDK includes. Production product headers stay authoritative.
        for name in ("system/includes.h", "app_config.h", "debug.h",
                     "gatt_common/le_gatt_common.h", "le_common.h", "btstack/le/att.h"):
            path = directory / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("/* Host SDK boundary in tools/rider_gatt_host/host_sdk.h. */\n")
        cls.executable = directory / "rider_gatt_test"
        command = [
            compiler, "-std=c99", "-Wall", "-Wextra", "-Werror",
            "-DTCFG_CHARGE_ENABLE=1", "-DRIDER_BOARD_V004=1",
            "-include", ROOT / "tools/rider_gatt_host/host_sdk.h",
            "-I", directory, "-I", RIDER / "include", "-I", RIDER / "modules/bt",
            ROOT / "tools/test_rider_gatt.c",
            RIDER / "modules/bt/rider_temp_codec.c",
            RIDER / "modules/bt/rider_link_trace.c",
            RIDER / "modules/temp/rider_heart_rate.c",
            RIDER / "modules/bt/rider_history.c",
        ]
        cls.disabled = directory / "rider_gatt_disabled"
        cls.experiment = directory / "rider_gatt_dura"
        cls.experiment_disabled = directory / "rider_gatt_dura_disabled"
        for switch, default, experiment in ((0, cls.disabled, cls.experiment_disabled),
                                            (1, cls.executable, cls.experiment)):
            build = [*command, f"-DRIDER_LINK_TRACE_ENABLE={switch}"]
            subprocess.run([*build, "-o", default], check=True, cwd=ROOT)
            subprocess.run([*build, "-DRIDER_DURA_EXPERIMENT=1", "-o", experiment],
                           check=True, cwd=ROOT)

    def run_case(self, case):
        for exe in (self.executable, self.experiment):
            with self.subTest(build=exe.name):
                completed = subprocess.run([exe, case], check=False,
                                           capture_output=True, text=True, cwd=ROOT)
                self.assertEqual(completed.returncode, 0, completed.stdout + completed.stderr)
                self.assertIn(f"rider_gatt {case}: OK", completed.stdout)

    def test_trace_access_and_expiry(self):
        self.run_case("privacy")

    def test_trace_matches_peer_callbacks(self):
        self.run_case("trace")

    def test_trace_full_payload_and_counters(self):
        for exe in (self.executable, self.experiment):
            frame = bytes.fromhex(subprocess.check_output([exe, "trace10"], text=True, cwd=ROOT))
            self.assertEqual(len(frame), 35)
            self.assertEqual(frame[12:19], bytes.fromhex("78 56 34 12 9e ff 0a"))
            self.assertEqual(frame[29:], bytes.fromhex("01 01 02 01 f7 01"))

    def test_trace_off_preserves_profile_and_temperature(self):
        def profile(exe):
            return subprocess.check_output([exe, "profile"], cwd=ROOT)
        old = profile(self.disabled)
        new = profile(self.executable)
        self.assertEqual(old[-2:], b"\x00\x00")
        self.assertEqual(new[:len(old)-2], old[:-2])
        self.assertEqual(len(new) - len(old), 24 + 27 + 22)
        self.assertEqual(new[-2:], old[-2:])
        self.assertEqual(profile(self.experiment), new)
        self.assertEqual(profile(self.experiment_disabled), old)
        for exe in (self.disabled, self.experiment_disabled):
            self.assertIn(b"wire: OK", subprocess.check_output([exe, "wire"], cwd=ROOT))
            self.assertIn(b"control_busy: OK", subprocess.check_output([exe, "control_busy"], cwd=ROOT))

    def test_read_notify_and_split_channels(self):
        self.run_case("wire")

    def test_queue_failures_retry_current_snapshot_and_withdrawal(self):
        self.run_case("retry")

    def test_control_point_owner_and_indication_lifecycle(self):
        self.run_case("control")

    def test_cccd_validation_and_same_handle_reconnection(self):
        self.run_case("reconnect")

    def test_busy_control_response_keeps_temperature_live(self):
        self.run_case("control_busy")


if __name__ == "__main__":
    unittest.main()
