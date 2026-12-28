"""The measurement of a copied simulator (sim_copy_proof.py, mac-proof.yml, mode sim-copy; A221, 28.12.2026)."""
import contextlib
import io
import json
import os
import sys
import tempfile
import unittest
from unittest import mock

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))

import sim_copy_proof as proof  # noqa: E402

FIRST, COPY_1, COPY_2, MADE = (f"{n}2345678-1234-1234-1234-123456789ABC" for n in "0123")
IPHONE = "com.apple.CoreSimulator.SimDeviceType.iPhone-18-Pro"
LISTING = json.dumps({"devices": {"com.apple.CoreSimulator.SimRuntime.iOS-27-2": [
    {"udid": COPY_1, "deviceTypeIdentifier": "other"}, {"udid": FIRST, "deviceTypeIdentifier": IPHONE}]}})


class Mac:
    """simctl, du and tar as far as the proof asks them; `broken`: the simctl command that fails."""

    def __init__(self, folder, broken=None, boots=True, calm=True):
        self.folder, self.broken, self.boots, self.calm = folder, broken, boots, calm
        self.asked, self.clones = [], [COPY_1, COPY_2]

    def sh(self, command, timeout=300, quiet=False):
        self.asked.append(command)
        if command[0] == "du":
            return 1, f"du: {command[2]}/x: Permission denied\n2097152\t{command[2]}\n"
        if command[0] == "tar":
            if command[1] == "-czf":
                with open(command[2], "wb") as f:
                    f.write(b"x" * 3 * 1024 * 1024)
            else:
                os.makedirs(os.path.join(command[4], "data"))
            return (1, "tar: broken") if self.broken == "tar" else (0, "")
        word = command[2]
        if word == self.broken:
            return 148, f"An error was encountered in {word}"
        if word == "clone":
            return 0, self.clones.pop(0) + "\n"
        if word == "create":
            os.makedirs(os.path.join(self.folder, MADE, "data", "old"))
            return 0, MADE + "\n"
        return 0, LISTING if word == "list" else ""

    def words(self):
        return [c[2] + " " + c[3][0] if len(c) > 3 else c[0] for c in self.asked if c[0] == "xcrun"]

    def run(self, work):
        out = io.StringIO()
        with mock.patch.multiple(proof.ui_tests, sh=self.sh, boot=lambda udid: self.boots, prepare=lambda udid: None,
                                 settle=lambda probe, limit: self.calm, pick=lambda role: FIRST), \
                mock.patch.object(proof, "DEVICES", self.folder), contextlib.redirect_stdout(out):
            work()
        return out.getvalue()


class CopyTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = folder.name

    def test_measures_a_fresh_one_two_copies_and_an_erased_one(self):
        mac, pack = Mac(self.folder), os.path.join(self.folder, "device.tgz")
        out = mac.run(lambda: proof.measure(pack, clock=lambda: 0.0, sleep=lambda s: None))
        self.assertEqual([line.split()[1] for line in out.splitlines() if line.startswith("SIM_COPY ")],
                         ["fresh", "copy-1", "copy-2", "erased"])
        self.assertIn("SIM_COPY_DEVICE size=2048 MB", out)
        self.assertIn("SIM_COPY_PACK 3 MB", out)
        # A copy can be made only of a device that is off, and the first is off before it is copied and packed.
        self.assertEqual(mac.words(), ["shutdown 0", "clone 0", "shutdown 1", "delete 1", "clone 0", "shutdown 2", "delete 2", "erase 0"])

    def test_a_simulator_that_never_came_to_rest_has_no_number(self):
        out = Mac(self.folder, calm=False).run(lambda: proof.start("fresh", FIRST, clock=lambda: 0.0))
        self.assertIn("SIM_COPY fresh booted=0 prepared=0 calm=never", out)

    def test_anything_that_fails_is_no_number(self):
        for broken in ("shutdown", "clone", "delete", "erase", "tar"):
            with self.subTest(broken=broken), self.assertRaises(proof.Failed):
                Mac(self.folder, broken).run(lambda: proof.measure(os.path.join(self.folder, "x.tgz"), sleep=lambda s: None))
        with self.assertRaises(proof.Failed):
            Mac(self.folder, boots=False).run(lambda: proof.measure(None, sleep=lambda s: None))
        with self.assertRaises(proof.Failed):
            proof.new_udid("Unable to clone")

    def test_restores_the_device_on_another_mac(self):
        mac = Mac(self.folder)
        out = mac.run(lambda: proof.restore("device.tgz", clock=lambda: 0.0))
        self.assertIn("SIM_COPY restored booted=0", out)
        create = next(c for c in mac.asked if c[2] == "create")
        self.assertEqual(create[4], IPHONE)
        # The new device's own data is gone, not mixed with the file's.
        self.assertEqual(os.listdir(os.path.join(self.folder, MADE, "data")), [])

    def test_no_restore_without_the_pinned_simulator_or_the_file(self):
        with self.assertRaises(proof.Failed):
            proof.device_type(LISTING, "")
        with self.assertRaises(proof.Failed):
            Mac(self.folder, "tar").run(lambda: proof.restore("device.tgz"))

    def test_the_job_runs_only_in_its_mode_and_packs_no_app(self):
        import yaml
        with open(os.path.join(ROOT, ".github", "workflows", "mac-proof.yml"), encoding="utf-8") as f:
            jobs = yaml.safe_load(f)["jobs"]
        job = jobs["sim-copy"]
        self.assertEqual(job["if"], "${{ !cancelled() && inputs.mode == 'sim-copy' }}")
        self.assertIn("inputs.mode != 'sim-copy'", jobs["proof"]["if"])
        # The packed device is public for a day: Apple's simulator alone, no app was ever built or installed here.
        self.assertNotIn("xcodebuild", json.dumps(job))
        for step in job["steps"]:
            if "proof.txt" in step.get("run", "") and step["name"] != "Summary":
                # tee would hide a measurement that failed.
                self.assertIn('exit "${PIPESTATUS[0]}"', step["run"])


if __name__ == "__main__":
    unittest.main()
