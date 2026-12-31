"""The unit tests of the CI scripts run on all cores (script_tests.py, Z805): never green when a file was red, ended early or ran nothing.
Run: python3 -m unittest discover -s .github/scripts/tests -p test_script_tests.py"""
import contextlib
import io
import os
import shutil
import sys
import tempfile
import time
import unittest

import yaml

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import script_tests  # noqa: E402
import test_workflows as tw  # noqa: E402

TEST = "import os, sys, unittest\n{before}\nclass A(unittest.TestCase):\n    def test_a(self):\n        {body}\n"


class ScriptTestsTests(unittest.TestCase):
    def setUp(self):
        self.root = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.root)

    def write(self, name, body="pass", before="", text=None):
        with open(os.path.join(self.root, name), "w", encoding="utf-8") as file:
            file.write(TEST.format(body=body, before=before) if text is None else text)

    def run_all(self, seconds=60):
        with contextlib.redirect_stdout(io.StringIO()) as out:
            code = script_tests.main(["--jobs", "4"], self.root, seconds)
        return code, out.getvalue()

    def test_green_only_with_every_file(self):
        self.write("test_a.py")
        self.write("test_b.py", "print('::notice::said'); print('to stderr', file=sys.stderr)")
        self.write("test_c.py", "self.skipTest('not here')")
        self.write("helper.py", text="raise SystemExit('no test')")
        code, log = self.run_all()
        self.assertEqual(code, 0)
        self.assertIn("SCRIPT_TESTS: 3 files, 3 tests green, 4 at once", log)
        self.assertTrue(log.endswith("red: none\n"))
        # In the order it was said: without that, the first run on GitHub (31.12.2026) took what a test printed for the end of the file.
        self.assertRegex(log, r"(?s)::notice::said\nto stderr\n.*\nOK\n")

    def test_one_red_file_is_red(self):
        cases = {"fails": dict(body="self.fail('the reason')"), "raises": dict(body="raise ValueError('the reason')"),
                 "does not load": dict(before="import the_reason"), "ends while loading": dict(before="sys.exit(0)"),
                 "ends in a test": dict(body="os._exit(0)"), "is killed": dict(body="os.kill(os.getpid(), 9)"),
                 "ends after its tests": dict(before="import atexit; atexit.register(os._exit, 3)"),
                 "says something after its OK": dict(before="import atexit; atexit.register(print, 'one more thing')"),
                 "is empty": dict(text=""), "has no test": dict(text="import unittest\n"), "cannot be read": dict(text="def (")}
        self.write("test_a.py")
        self.write("test_z.py")
        for name, how in cases.items():
            with self.subTest(name):
                self.write("test_m.py", **how)
                code, log = self.run_all()
                self.assertEqual(code, 1)
                self.assertIn("SCRIPT_TESTS: 3 files, 2 tests green", log)
                self.assertTrue(log.endswith("red: test_m.py\n"))
                self.assertIn("=== RED test_m.py", log)
                if "the_reason" in str(how) or "the reason" in str(how):
                    self.assertRegex(log.partition("=== RED")[2], "the.reason")

    def test_a_file_that_hangs_is_red_by_its_name(self):
        """Second check, K1: until its end nothing of it stood in the log, and the job's own limit names no test. With a helper that
        outlives it and holds its output open."""
        self.write("test_a.py")
        self.write("test_m.py", "import subprocess, time; subprocess.Popen(['sleep', '20'], start_new_session=True); time.sleep(60)")
        begun = time.monotonic()
        code, log = self.run_all(seconds=3)
        self.assertLess(time.monotonic() - begun, 15)
        self.assertEqual(code, 1)
        self.assertRegex(log.partition("=== RED test_m.py")[2], r"(?s)test_a \(test_m\.A\S*\) \.\.\. .*\ntest_m\.py was stopped after 3 s")
        self.assertTrue(log.endswith("red: test_m.py\n"))

    def test_a_folder_without_tests_is_red(self):
        self.write("helper.py")
        self.assertEqual(self.run_all()[0], 1)

    def test_it_runs_what_unittest_finds(self):
        """A file in a folder of its own, a package, would be found by unittest and not here."""
        inside = sorted(os.path.relpath(os.path.join(path, name), script_tests.FOLDER) for path, _, names in os.walk(script_tests.FOLDER)
                        for name in names if name.startswith("test") and name.endswith(".py"))
        self.assertEqual(sorted(script_tests.files(script_tests.FOLDER)), inside)
        self.assertIn(os.path.basename(__file__), inside)

    def test_ci_runs_them_so(self):
        job = yaml.safe_load(tw.read(os.path.join(tw.ROOT, ".github", "workflows", "ci.yml")))["jobs"]["lint"]
        step = next(step for step in job["steps"] if step.get("name") == "CI scripts (unit tests)")
        self.assertEqual(step["run"], "python3 .github/scripts/script_tests.py")
        self.assertFalse({"if", "continue-on-error"} & set(step))
        self.assertLess(script_tests.SECONDS + 90, 60 * job["timeout-minutes"])


if __name__ == "__main__":
    unittest.main()
