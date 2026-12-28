"""A green of xcodebuild without a single test is none (tests_ran.py, BEFUNDE Z631, 28.12.2026)."""
import contextlib
import io
import os
import re
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))

import tests_ran  # noqa: E402

SWIFT = "✔ Test run with 5 tests in 1 suite passed after 0.4 seconds.\n** TEST SUCCEEDED **\n"
SWIFT_NONE = "✔ Test run with 0 tests in 0 suites passed after 0.001 seconds.\n** TEST SUCCEEDED **\n"
XCTEST = "\t Executed 2 tests, with 0 failures (0 unexpected) in 2.1 (2.2) seconds\n** TEST EXECUTE SUCCEEDED **\n"


def real(name):
    """What the Mac printed, from the job log without its time stamps."""
    with open(os.path.join(HERE, "fixtures", name), encoding="utf-8") as f:
        return re.sub(r"^\S+Z ", "", f.read(), flags=re.M)


class TestsRanTests(unittest.TestCase):
    def status(self, text, status=0, runs=1):
        code, lines = tests_ran.verdict(text, status, runs)
        self.assertEqual(code != 0 and status == 0, any(line.startswith("::error") for line in lines))
        return code

    def test_the_real_green_night_run_passes(self):
        text = real("tests_ran/green-night-51874415670.txt")
        self.assertEqual(tests_ran.counts(text), [304])
        self.assertEqual(self.status(text), 0)

    def test_the_real_runs_without_a_test_are_red(self):
        # Z631: only "** TEST SUCCEEDED **". The proof of 9.12.: XCTest's own "Executed 0 tests".
        self.assertEqual(self.status(real("tests_ran/no-test-52189543838.txt")), 1)
        self.assertEqual(self.status(real("kurzbefund/job-log-mac-proof-148333595181.log")), 1)

    def test_one_library_with_tests_is_enough(self):
        self.assertEqual(self.status(SWIFT), 0)
        self.assertEqual(self.status(XCTEST), 0)
        self.assertEqual(self.status("Executed 0 tests, with 0 failures\n" + SWIFT), 0)
        self.assertEqual(self.status(SWIFT_NONE), 1)
        self.assertEqual(self.status("Executed 34 tests, with 34 tests skipped and 0 failures\n** TEST SUCCEEDED **\n"), 1)
        self.assertEqual(self.status("Executed 34 tests, with 33 tests skipped and 0 failures\n** TEST SUCCEEDED **\n"), 0)

    def test_skipped_tests_of_swift_testing_ran_nothing(self):
        # Swift 6.4.3 counts them ("with 5 tests") and names each; a skipped suite names its tests too. The second check's K1: a
        # proof whose environment is missing skips everything.
        skipped = ("➜ Suite Two skipped.\n◇ Suite One started.\n➜ Test q(_:) skipped.\n➜ Test p() skipped.\n"
                   "➜ Test x() skipped.\n➜ Test \"A \"quoted\" name skipped: twice\" skipped: \"why, with 1 test\"\n")
        ran = "◇ Test \"A name skipped: twice\" started.\n✔ Test \"A name skipped: twice\" passed after 0.001 seconds.\n"
        end = "✔ Test run with {} tests in 2 suites passed after 0.001 seconds.\n** TEST SUCCEEDED **\n"
        self.assertEqual(tests_ran.counts(skipped + end.format(4)), [0])
        self.assertEqual(self.status(skipped + end.format(4)), 1)
        self.assertEqual(tests_ran.counts(skipped + ran + end.format(5)), [1])
        self.assertEqual(self.status(skipped + ran + end.format(5)), 0)

    def test_each_run_in_one_log_needs_its_own_tests(self):
        built = "** TEST BUILD SUCCEEDED **\n"
        self.assertEqual(self.status(built + SWIFT + SWIFT.replace("TEST ", "TEST EXECUTE "), runs=2), 0)
        self.assertEqual(self.status(SWIFT + SWIFT_NONE, runs=2), 1)
        self.assertEqual(self.status(SWIFT, runs=2), 1)
        self.assertEqual(self.status(built), 1)

    def test_a_red_stays_as_red_as_it_was(self):
        for status in (1, 65, 124):
            self.assertEqual(self.status("** TEST FAILED **\n", status), status)
            self.assertEqual(self.status(SWIFT, status), status)

    def test_an_output_that_is_missing_is_red(self):
        with tempfile.TemporaryDirectory() as folder, contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(tests_ran.main([os.path.join(folder, "none"), "--status", "0"]), 1)
            self.assertEqual(tests_ran.main([os.path.join(folder, "none"), "--status", "65"]), 65)

    def test_every_job_that_runs_app_tests_asks(self):
        # Every `xcodebuild test` and `test-without-building` of the workflows ends in this check or in screen_pass.py (the German
        # pictures) of the same step; the UI tests go through ui_tests.py, which has its own ("no test ran").
        folder, found = os.path.join(ROOT, ".github", "workflows"), 0
        for name in sorted(os.listdir(folder)):
            with open(os.path.join(folder, name), encoding="utf-8") as f:
                steps = re.split(r"\n {6}- ", re.sub(r"^\s*#.*$", "", f.read(), flags=re.M))
            for step in steps:
                if re.search(r"xcodebuild (?:test|test-without-building) \\\n", step):
                    found += 1
                    last = step[step.rindex("xcodebuild test"):]
                    with self.subTest(workflow=name, step=step.split("\n")[0]):
                        self.assertRegex(last, r"python3 \S*(?:tests_ran|screen_pass)\.py \S+ --status \"\$status\"")
        self.assertGreaterEqual(found, 8)


if __name__ == "__main__":
    unittest.main()
