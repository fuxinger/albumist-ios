"""linux_gate.py against the real check runs of two commits of PR #53 (A71): 13725a99, where
"App rules and strings" was red and the full Mac run went on anyway, and 87828a0b, all green.

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import json
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import linux_gate  # noqa: E402

FIXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "linux_gate")


def runs(sha):
    with open(os.path.join(FIXTURES, f"check-runs-{sha}.json"), encoding="utf-8") as f:
        return json.load(f)["check_runs"]


class LinuxGateTests(unittest.TestCase):
    def test_the_red_rules_of_13725a99_keep_the_macs_free(self):
        status, out = linux_gate.gate(lambda: runs("13725a99"), sleep=lambda s: None)
        self.assertEqual(status, 1)
        self.assertEqual(out[0], "LINUX_GATE red: App rules and strings")
        self.assertIn("no Mac run", out[1])

    def test_the_green_commit_87828a0b_runs(self):
        self.assertEqual(linux_gate.gate(lambda: runs("87828a0b"), sleep=lambda s: None)[0], 0)

    def test_quick_checks_are_awaited_then_the_run_goes_on(self):
        pending = [dict(run, status="in_progress", conclusion=None) for run in runs("87828a0b")]
        slept = []
        status, out = linux_gate.gate(lambda: pending, wait=60, sleep=slept.append)
        self.assertEqual((status, slept), (0, [30, 30]))
        self.assertIn("still running after 60 s: App rules and strings, SwiftLint", out[0])
        # Turning red while awaited stops the run.
        answers = iter([pending, runs("13725a99")])
        self.assertEqual(linux_gate.gate(lambda: next(answers), sleep=lambda s: None)[0], 1)

    def test_the_slow_core_tests_are_not_awaited(self):
        core_running = [dict(run, status="in_progress", conclusion=None) if run["name"] == "Core tests (Linux)" else run
                        for run in runs("87828a0b")]
        slept = []
        self.assertEqual(linux_gate.gate(lambda: core_running, sleep=slept.append)[0], 0)
        self.assertEqual(slept, [])

    def test_cancelled_and_other_checks_do_not_block(self):
        # 13725a99's core tests were cancelled by the next push: not red.
        self.assertEqual(linux_gate.judge([r for r in runs("13725a99") if r["name"] == "Core tests (Linux)"]), ([], []))
        self.assertEqual(linux_gate.judge([{"name": "UI verdict (full)", "status": "completed", "conclusion": "failure"}]), ([], []))

    def test_an_unreadable_api_never_blocks(self):
        def broken():
            raise RuntimeError("HTTP 403")
        self.assertEqual(linux_gate.gate(broken)[0], 0)


if __name__ == "__main__":
    unittest.main()
