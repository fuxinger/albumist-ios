"""Unit tests for .github/scripts/swift_test_watch.py (hang report of the core tests).

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import contextlib
import io
import os
import shutil
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import kurzbefund  # noqa: E402
import swift_test_watch  # noqa: E402


class TrackerTests(unittest.TestCase):
    def test_swift_testing_and_xctest_lines(self):
        now = [0.0]
        tracker = swift_test_watch.Tracker(clock=lambda: now[0])
        for line in ["◇ Suite FullRunDisplayTests started.",
                     "◇ Test rebuildAfterCompleteRun() started.",
                     "◇ Test fastOne() started.",
                     "✔ Test fastOne() passed after 0.002 seconds.",
                     "◇ Test failing() started.",
                     "✘ Test failing() failed after 0.1 seconds with 1 issue.",
                     "Test Case '-[CoreTests.OldTests testHang]' started.",
                     "Test Case '-[CoreTests.OldTests testOk]' started.",
                     "Test Case '-[CoreTests.OldTests testOk]' passed (0.01 seconds)."]:
            tracker.feed(line + "\n")
            now[0] += 1
        self.assertEqual([n for n, _ in tracker.running()],
                         ["rebuildAfterCompleteRun()", "Case '-[CoreTests.OldTests testHang]'"])
        self.assertEqual(tracker.running()[0][1], 8)

    def test_a_test_that_recorded_an_issue_is_still_running(self):
        tracker = swift_test_watch.Tracker()
        for line in ["◇ Test hangs() started.", "✘ Test hangs() recorded an issue at X.swift:3:5: Expectation failed"]:
            tracker.feed(line)
        self.assertEqual([n for n, _ in tracker.running()], ["hangs()"])

    def test_a_name_started_twice_stays_open_until_both_end(self):
        tracker = swift_test_watch.Tracker()
        for line in ["◇ Test same() started.", "◇ Test same() started.", "✔ Test same() passed after 1 seconds."]:
            tracker.feed(line)
        self.assertEqual([n for n, _ in tracker.running()], ["same()"])


class RunTests(unittest.TestCase):
    def run_watch(self, script, seconds):
        with tempfile.TemporaryDirectory() as folder:
            log = os.path.join(folder, "log.txt")
            summary = os.path.join(folder, "summary.md")
            os.environ["GITHUB_STEP_SUMMARY"] = summary
            self.addCleanup(os.environ.pop, "GITHUB_STEP_SUMMARY", None)
            with contextlib.redirect_stdout(io.StringIO()) as out:
                code = swift_test_watch.main(["--seconds", str(seconds), "--grace", "2", "--log", log, "--",
                                              sys.executable, "-c", script])
            with open(log, encoding="utf-8") as f:
                logged = f.read()
            text = open(summary, encoding="utf-8").read() if os.path.exists(summary) else ""
            return code, out.getvalue(), logged, text

    def test_a_hang_names_the_running_test_and_fails(self):
        script = ("import time,sys\nprint('◇ Test quick() started.');print('✔ Test quick() passed after 0.1 seconds.')\n"
                  "print('◇ Test rebuildAfterCompleteRun() started.', flush=True)\ntime.sleep(60)\n")
        code, out, logged, summary = self.run_watch(script, 2)
        self.assertEqual(code, 124)
        self.assertIn("TEST_HANG rebuildAfterCompleteRun() running for", out)
        self.assertNotIn("TEST_HANG quick()", out)
        self.assertIn("::error title=Tests hung::swift test ran longer than 0 min; still running: rebuildAfterCompleteRun()", out)
        self.assertIn("rebuildAfterCompleteRun() started", logged)
        # Also in the log: the short report after the step reads only that file (BEFUNDE Z414).
        self.assertIn("\nTEST_HANG rebuildAfterCompleteRun() running for", logged)
        self.assertTrue(kurzbefund.scan(logged.splitlines())["hung"])
        self.assertIn("**Tests hung**", summary)

    @unittest.skipUnless(sys.platform.startswith("linux") and shutil.which("stdbuf"), "stdbuf: Linux only")
    def test_a_hang_is_named_although_the_program_holds_its_output_back(self):
        # `grep` writes blocks into a pipe, as Swift's test program does (BEFUNDE Z757).
        lines = "◇ Test quick() started.", "✔ Test quick() passed after 0.1 seconds.", "◇ Test slow() started."
        script = "{ printf '%s\\n' " + " ".join(f"'{line}'" for line in lines) + "; sleep 60; } | grep Test"
        with tempfile.TemporaryDirectory() as folder, contextlib.redirect_stdout(io.StringIO()) as out:
            code = swift_test_watch.main(["--seconds", "2", "--grace", "1", "--log", os.path.join(folder, "log.txt"), "--", "sh", "-c", script])
        self.assertEqual(code, 124)
        self.assertIn("TEST_HANG slow() running for", out.getvalue())
        self.assertNotIn("TEST_HANG quick()", out.getvalue())

    def test_a_test_with_arguments_ends_with_all_its_cases(self):
        # Lines of a real run (Swift 6.4.3, second check of #303): every such test stayed open for ever and hid the one that hung.
        tracker = swift_test_watch.Tracker()
        tracker.feed("◇ Test run started.")
        for number in range(12):
            if number:  # a start line now and then is missing
                tracker.feed(f"◇ Test done{number}(seed:) started.")
            for seed in 1, 2:
                tracker.feed(f"◇ Test case passing 1 argument seed → {seed} to done{number}(seed:) started.")
        tracker.feed('◇ Test "A day, passed or not" started.')
        tracker.feed("◇ Test hangs(_:) started.")
        tracker.feed("◇ Test case passing 1 argument kind → 3 to hangs(_:) started.")
        tracker.feed("◇ Test alsoHangs() started.")
        for number in range(12):
            tracker.feed(f"✔ Test done{number}(seed:) with 2 test cases passed after 1.529 seconds.")
        tracker.feed('✔ Test "A day, passed or not" passed after 0.001 seconds.')
        with contextlib.redirect_stdout(io.StringIO()) as out:
            names = swift_test_watch.report(tracker, 60)
        self.assertEqual(names, ["hangs(_:)", "alsoHangs()", "case passing 1 argument kind → 3 to hangs(_:)"])
        self.assertIn("still running: hangs(_:), alsoHangs(), case passing", out.getvalue())

    def test_without_stdbuf_it_says_so(self):
        with mock.patch.object(sys, "platform", "linux"), mock.patch.object(shutil, "which", return_value=None), \
                contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertEqual(swift_test_watch.line_by_line(["swift", "test"]), ["swift", "test"])
        self.assertIn("no stdbuf", out.getvalue())

    def test_the_sanitizer_and_the_mac_start_as_before(self):
        sanitized = ["swift", "test", "--sanitize=thread", "--parallel"]
        self.assertEqual(swift_test_watch.line_by_line(sanitized), sanitized)
        with mock.patch.object(sys, "platform", "darwin"):
            self.assertEqual(swift_test_watch.line_by_line(["swift", "test"]), ["swift", "test"])

    def test_nothing_of_the_session_is_left_running(self):
        # A child in a process group of its own (like a test runner) is stopped too.
        script = ("import os,subprocess,sys,time\n"
                  "child = subprocess.Popen([sys.executable, '-c', 'import os,time; os.setpgid(0, 0); time.sleep(120)'])\n"
                  "open(os.environ['CHILD_FILE'], 'w').write(str(child.pid))\n"
                  "print('◇ Test t() started.', flush=True)\ntime.sleep(120)\n")
        with tempfile.TemporaryDirectory() as folder:
            os.environ["CHILD_FILE"] = os.path.join(folder, "child")
            self.addCleanup(os.environ.pop, "CHILD_FILE", None)
            code, out, _, _ = self.run_watch(script, 2)
            self.assertEqual(code, 124)
            child = int(open(os.environ["CHILD_FILE"]).read())
            import time
            for _ in range(20):
                try:
                    os.kill(child, 0)
                except ProcessLookupError:
                    break
                # A zombie still answers kill(0); it is not running.
                try:
                    with open(f"/proc/{child}/stat") as f:
                        if f.read().rsplit(")", 1)[1].split()[0] == "Z":
                            break
                except OSError:
                    break
                time.sleep(0.2)
            else:
                self.fail(f"child {child} still running")

    def test_without_a_hang_the_status_is_the_commands(self):
        code, out, logged, summary = self.run_watch("print('◇ Test a() started.');print('✘ Test a() failed after 1 seconds.');"
                                                    "raise SystemExit(1)", 30)
        self.assertEqual(code, 1)
        self.assertNotIn("TEST_HANG", out)
        self.assertIn("Test a() failed", out)
        self.assertEqual(summary, "")
        code, *_ = self.run_watch("print('ok')", 30)
        self.assertEqual(code, 0)

    def test_quiet_writes_only_the_log(self):
        with tempfile.TemporaryDirectory() as folder:
            log = os.path.join(folder, "load.log")
            with contextlib.redirect_stdout(io.StringIO()) as out:
                code = swift_test_watch.main(["--seconds", "30", "--quiet", "--log", log, "--",
                                              sys.executable, "-c", "print('LOAD_ 1')"])
            self.assertEqual(code, 0)
            self.assertEqual(out.getvalue(), "")
            self.assertIn("LOAD_ 1", open(log, encoding="utf-8").read())


if __name__ == "__main__":
    unittest.main()
