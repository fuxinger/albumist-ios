"""Unit tests for sanitizer_report.py (the opt-in Thread Sanitizer run, sanitize.yml).

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import contextlib
import io
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import sanitizer_report  # noqa: E402

FIXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "z302")


def read_fixture(name):
    with open(os.path.join(FIXTURES, name), encoding="utf-8") as f:
        return f.read()

RACE = """Test Case '-[AlbumistTests.ThumbnailTests testBatch]' started.
==================
WARNING: ThreadSanitizer: Swift access race (pid=4242)
  Modifying access of Swift variable at 0x7b0c00001234 by thread T3:
    #0 ThumbnailCache.store(_:for:) ThumbnailCache.swift:41 (Albumist:arm64+0x1000)
    #1 closure #1 in ThumbnailLoader.load() ThumbnailLoader.swift:88 (Albumist:arm64+0x2000)

  Previous read of size 8 at 0x7b0c00001234 by main thread:
    #0 ThumbnailCache.image(for:) ThumbnailCache.swift:30 (Albumist:arm64+0x3000)

SUMMARY: ThreadSanitizer: Swift access race ThumbnailCache.swift:41 in ThumbnailCache.store(_:for:)
==================
Test Case '-[AlbumistTests.ThumbnailTests testBatch]' passed (0.512 seconds).
"""


# The end of a run as swift test writes it: a green step needs one (BEFUNDE Z414).
ENDED = "◇ Test run started.\n✔ Test run with 56 tests in 7 suites passed after 0.03 seconds.\n"

class ReportTests(unittest.TestCase):
    def test_clean_log_passes(self):
        markdown, marks = sanitizer_report.summary({"app.log": "Test Suite 'All tests' passed\n"})
        self.assertEqual(marks, 0)
        self.assertIn("No ThreadSanitizer report", markdown)

    def test_a_race_is_shown_with_both_stacks_and_fails(self):
        markdown, marks = sanitizer_report.summary({"app.log": RACE})
        self.assertEqual(marks, 2)
        self.assertIn("1x Swift access race ThumbnailCache.swift:41", markdown)
        self.assertIn("#1 closure #1 in ThumbnailLoader.load()", markdown)
        self.assertIn("Previous read of size 8", markdown)

    def test_same_race_twice_is_one_entry_with_its_count(self):
        markdown, _ = sanitizer_report.summary({"a.log": RACE, "b.log": RACE + RACE})
        self.assertIn("3x Swift access race", markdown)
        self.assertIn("**1 distinct report(s)**", markdown)

    def test_lines_outside_a_block_still_fail(self):
        text = "FATAL: ThreadSanitizer: unexpected memory mapping 0x7f0000000000-0x7f0000001000\n"
        markdown, marks = sanitizer_report.summary({"core.log": text})
        self.assertEqual(marks, 1)
        self.assertIn("unexpected memory mapping", markdown)

    def test_an_unrelated_fence_does_not_hide_the_log(self):
        text = "==================\nsome banner\n==================\nThreadSanitizer: reported 1 warnings\n"
        blocks, loose = sanitizer_report.reports(text)
        self.assertEqual(blocks, [])
        self.assertEqual(loose, ["ThreadSanitizer: reported 1 warnings"])

    def test_exit_status(self):
        with tempfile.TemporaryDirectory() as folder:
            clean, dirty = os.path.join(folder, "clean.log"), os.path.join(folder, "dirty.log")
            open(clean, "w").write(ENDED)
            open(dirty, "w").write(RACE)
            with open(os.devnull, "w") as null:
                stdout, stderr = sys.stdout, sys.stderr
                sys.stdout = sys.stderr = null
                try:
                    self.assertEqual(sanitizer_report.main([clean]), 0)
                    self.assertEqual(sanitizer_report.main([clean, dirty]), 1)
                finally:
                    sys.stdout, sys.stderr = stdout, stderr

    def run_main(self, args, files):
        with tempfile.TemporaryDirectory() as folder:
            paths = []
            for name, text in files.items():
                path = os.path.join(folder, name)
                with open(path, "w") as f:
                    f.write(text)
                paths.append(path)
            out, err = io.StringIO(), io.StringIO()
            with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
                status = sanitizer_report.main(args + paths)
            return status, out.getvalue() + err.getvalue()

    def test_a_slow_test_under_tsan_is_a_warning(self):
        # Seen on Linux 21.11.: the wall-clock limit of this test fails only under TSan.
        log = ("✘ Test placeHeavyLibraryMatchesQuickly() recorded an issue at DecisionLifecycleTests.swift:662:9: "
               "Expectation failed: (seconds → 13.872977888000001) < (5 → 5.0)\n"
               "✘ Test placeHeavyLibraryMatchesQuickly() failed after 14.1 seconds with 1 issue.\n"
               "✘ Test run with 1568 tests in 204 suites failed after 1418.667 seconds with 7 issues.\n")
        status, out = self.run_main(["--tests", "failure"], {"core.log": log})
        self.assertEqual(status, 0)
        self.assertIn("1 test(s) failed under TSan", out)
        self.assertIn("placeHeavyLibraryMatchesQuickly()", out)

    def test_a_failed_test_is_named_with_what_it_said(self):
        # Run 51284914857 (23.12.2026): green with "4 test(s) failed", all explained as wall-clock limits. One was not:
        # everyQuestionCanStopIt read a counter back as 0, a fault of the compiler with -O (BEFUNDE Z457).
        log = ("✘ Test everyQuestionCanStopIt() recorded an issue at TripDetectorStopTests.swift:75:9: Expectation failed: "
               "questions > 3 && questions < assets.count / 100\n"
               "✘ Test everyQuestionCanStopIt() recorded an issue at TripDetectorStopTests.swift:80:9: Expectation failed: later\n"
               "✘ Test everyQuestionCanStopIt() failed after 78.351 seconds with 1 issue.\n"
               "✘ Test \"Photos find the nearest\" recorded an issue with 1 argument n → 3 at FilmJourneyWorkTests.swift:157:9: "
               "Expectation failed: `shares`\n"
               "✘ Test \"Photos find the nearest\" with 2 test cases failed after 103.097 seconds with 1 issue.\n"
               "✘ Test silent() failed after 1.0 seconds with 1 issue.\n"
               "✘ Test run with 2737 tests in 327 suites failed after 87.565 seconds with 70 issues.\n")
        status, out = self.run_main(["--tests", "failure"], {"core.log": log})
        self.assertEqual(status, 0)
        self.assertIn("3 test(s) failed under TSan", out)
        self.assertIn("- `everyQuestionCanStopIt()`: TripDetectorStopTests.swift:75: Expectation failed: questions > 3 && ", out)
        self.assertNotIn("later", out)
        self.assertIn('- `"Photos find the nearest"`: FilmJourneyWorkTests.swift:157: Expectation failed: shares\n', out)
        self.assertIn("- `silent()`\n", out)
        self.assertIn("says nothing about time is no slow test", out)

    def test_a_crash_or_a_failed_step_without_a_failed_test_is_red(self):
        status, out = self.run_main(["--tests", "failure"], {"core.log": "✔ Test a() passed\nerror: Exited with unexpected signal code 11\n"})
        self.assertEqual(status, 1)
        self.assertIn("did not run through", out)
        status, _ = self.run_main(["--tests", "failure"], {"core.log": "error: compile failed\n"})
        self.assertEqual(status, 1)
        status, _ = self.run_main(["--tests", "failure"], {"core.log": "TEST_HANG x() running for 2700 s\n✘ Test y() failed\n"})
        self.assertEqual(status, 1)
        # Stopped at the step's time limit: failed tests in the log but no end of the run.
        status, out = self.run_main(["--tests", "failure"], {"core.log": "✘ Test y() failed after 1 seconds with 1 issue.\n"})
        self.assertEqual(status, 1)
        self.assertIn("never reported its end", out)

    def test_a_test_program_that_never_ended_is_red_also_beside_failed_tests(self):
        # BEFUNDE Z302 (17.12.2026): swift test runs one program per test target; the last one hung to the watchdog's
        # deadline after five had ended, and the report took any end for the end of all: green with "28 test(s)
        # failed under TSan".
        log = ("◇ Test run started.\n✔ Test run with 56 tests in 7 suites passed after 0.03 seconds.\n"
               "◇ Test run started.\n✘ Test slow() failed after 300 seconds with 1 issue.\n"
               "✘ Test run with 754 tests in 73 suites failed after 320.1 seconds with 1 issue.\n"
               "◇ Test run started.\n✘ Test other() failed after 900 seconds with 1 issue.\n")
        status, out = self.run_main(["--tests", "failure"], {"core.log": log})
        self.assertEqual(status, 1)
        self.assertIn("a test run never reported its end: ", out)
        self.assertIn("3 test run(s) started, 2 reported their end", out)
        # With the last end the same log is the warning it always was.
        status, out = self.run_main(["--tests", "failure"], {"core.log": log + "✘ Test run with 2439 tests in 295 suites "
                                                                              "failed after 699.8 seconds with 45 issues.\n"})
        self.assertEqual(status, 0)
        self.assertIn("2 test(s) failed under TSan", out)

    def test_the_watchdogs_deadline_is_red(self):
        # Exit 124 of swift_test_watch.py: the tests were stopped, whatever the log says.
        log = ("◇ Test run started.\n✘ Test slow() failed after 300 seconds with 1 issue.\n"
               "✘ Test run with 4 tests in 1 suite failed after 301 seconds with 1 issue.\n")
        status, out = self.run_main(["--tests", "failure", "--status", "124"], {"core.log": log})
        self.assertEqual(status, 1)
        self.assertIn("the watchdog stopped the tests at its deadline (exit 124", out)
        self.assertEqual(self.run_main(["--status", "1", "--tests", "failure"], {"core.log": log})[0], 0)
        # The watchdog's hang lines in a log are red too, also without the status.
        self.assertEqual(self.run_main(["--tests", "failure"], {"core.log": log + "TEST_HANG x() running for 3597 s\n"})[0], 1)

    def test_a_status_given_and_not_that_of_a_test_run_is_red(self):
        # Second review of Z302, K2: given but empty (the step's own time limit stopped it before it wrote the status)
        # or any status but 0, 1 and the watchdog's 124: the command did not end as a test run does, even when the log
        # looks complete. Not given at all (the macOS job): the log decides, as before.
        log = ("◇ Test run started.\n✘ Test slow() failed after 300 seconds with 1 issue.\n"
               "✘ Test run with 4 tests in 1 suite failed after 301 seconds with 1 issue.\n")
        for status in ("", " ", "2", "125", "137"):
            with self.subTest(status=status):
                code, out = self.run_main(["--tests", "failure", "--status", status], {"core.log": log})
                self.assertEqual(code, 1)
                self.assertIn(f"the tests ended with exit status {status.strip() or 'unknown'} (a test run ends with 0 or 1)", out)
        self.assertEqual(self.run_main(["--tests", "failure"], {"core.log": log})[0], 0)

    def test_the_real_logs_of_two_nights(self):
        # fixtures/z302: the lines of tsan-core.log (artifact tsan-core-log) that start or end a test run, the failed
        # tests and the last lines. 50073367979 (17.12.2026, BEFUNDE Z302): six runs started, five ended, the watchdog
        # stopped the core's tests after 60 min (exit 124, its TEST_HANG lines only in the console); the report said
        # green. 49946572929 (16.12.2026): six runs, six ends, failed tests only (wall-clock limits under TSan).
        red = read_fixture("tsan-core-50073367979.log")
        green = read_fixture("tsan-core-49946572929.log")
        for status in ("124", "1"):
            with self.subTest(status=status):
                code, out = self.run_main(["--tests", "failure", "--status", status], {"tsan-core.log": red})
                self.assertEqual(code, 1)
                self.assertIn("tsan-core.log: 6 test run(s) started, 5 reported their end", out)
        code, out = self.run_main(["--tests", "failure", "--status", "1"], {"tsan-core.log": green})
        self.assertEqual(code, 0)
        self.assertIn("7 test(s) failed under TSan", out)
        # A parameterized test is named without its count of cases.
        self.assertIn("`aBigLibraryDecidesWithoutAWait(photos:)`", out)

    def test_xcodebuild_without_the_end_of_its_tests_is_red(self):
        # Second review of Z302, M1: the macOS job's log (fixtures/z302: xcodebuild's first lines, the starts and ends
        # of the runs and its last lines, nightly 49946572929) cut off before Swift Testing's run began, as a hang there
        # and the step's time limit would leave it: XCTest's run is complete, Swift Testing's never started, and with
        # a failed XCTest case the report said "1 test(s) failed under TSan", green.
        real = read_fixture("tsan-app-49946572929.log")
        failed = "Test Case '-[AlbumistTests.FilmProofTests testTitle]' failed (1.024 seconds).\n"
        whole = real.replace("** TEST SUCCEEDED **", "** TEST FAILED **")
        cut = real.split("◇ Test run started.", 1)[0]
        self.assertEqual(self.run_main(["--tests", "success"], {"tsan-app.log": real, "tsan-app-console.log": ""})[0], 0)
        code, out = self.run_main(["--tests", "failure"], {"tsan-app.log": failed + whole, "tsan-app-console.log": ""})
        self.assertEqual(code, 0)
        self.assertIn("1 test(s) failed under TSan", out)
        code, out = self.run_main(["--tests", "failure"], {"tsan-app.log": failed + cut, "tsan-app-console.log": ""})
        self.assertEqual(code, 1)
        self.assertIn("tsan-app.log: xcodebuild never reported the end of its tests", out)
        # swift test (Linux) writes no such line and needs none.
        self.assertNotIn("xcodebuild", read_fixture("tsan-core-49946572929.log"))

    def test_runs_of_xctest_and_swift_testing_in_one_log(self):
        # xcodebuild (the macOS job): XCTest brackets its run in "All tests", Swift Testing prints its own run.
        xctest = ("Test Suite 'All tests' started at 2026-12-17 01:10:15.077.\n"
                  "Test Suite 'FilmProofTests' started at 2026-12-17 01:10:15.080.\n"
                  "Test Case '-[AlbumistTests.FilmProofTests testA]' failed (1.0 seconds).\n"
                  "Test Suite 'FilmProofTests' failed at 2026-12-17 01:10:18.429.\n"
                  "\t Executed 30 tests, with 1 failure (0 unexpected) in 2.914 (3.349) seconds\n")
        swift_testing = "◇ Test run started.\n✔ Test run with 180 tests in 42 suites passed after 319.953 seconds.\n"
        ended = "Test Suite 'All tests' failed at 2026-12-17 01:10:18.430.\n"
        self.assertEqual(self.run_main(["--tests", "failure"], {"app.log": xctest + ended + swift_testing, "console.log": ""})[0], 0)
        # XCTest's suites each say "Executed", the run ends only with "All tests".
        status, out = self.run_main(["--tests", "failure"], {"app.log": xctest + swift_testing})
        self.assertEqual(status, 1)
        self.assertIn("1 test run(s) started, 0 reported their end", out)
        self.assertEqual(self.run_main(["--tests", "failure"], {"app.log": xctest + ended + "◇ Test run started.\n"})[0], 1)
        # A filtered XCTest run ("Selected tests") and a log with only "Executed" (no start at all) end too.
        selected = xctest.replace("'All tests'", "'Selected tests'") + "Test Suite 'Selected tests' failed at 01:10.\n"
        self.assertEqual(self.run_main(["--tests", "failure"], {"app.log": selected})[0], 0)
        self.assertEqual(self.run_main(["--tests", "failure"], {"app.log": xctest.split("\n", 1)[1]})[0], 0)

    def test_the_options_in_any_order(self):
        self.assertEqual(sanitizer_report.arguments(["--status", "124", "--tests", "failure", "a.log"]),
                         ("failure", "124", ["a.log"]))
        self.assertEqual(sanitizer_report.arguments(["--tests", "failure", "a.log", "b.log"]), ("failure", None, ["a.log", "b.log"]))
        self.assertEqual(sanitizer_report.arguments(["a.log"]), ("success", None, ["a.log"]))
        self.assertEqual(sanitizer_report.arguments(["--status", " ", "a.log"]), ("success", "", ["a.log"]))

    def test_a_race_is_red_even_when_every_test_passed(self):
        status, _ = self.run_main(["--tests", "success"], {"core.log": RACE})
        self.assertEqual(status, 1)
        status, _ = self.run_main(["--tests", "success"], {"core.log": "✔ Test a() passed\n" + ENDED})
        self.assertEqual(status, 0)

    def test_a_green_step_without_a_test_is_red(self):
        # BEFUNDE Z414: `swift test` ends with 0 when it found no test (a filter that names nothing, the wrong testing
        # library), and the report said "No ThreadSanitizer report": a green night that had checked nothing.
        empty = "◇ Test run started.\n✔ Test run with 0 tests in 0 suites passed after 0.001 seconds.\n"
        xctest = "Test Suite 'All tests' started at 1.\n\t Executed 0 tests, with 0 failures (0 unexpected) in 0.000 (0.000) seconds\n" \
                 "Test Suite 'All tests' passed at 2.\n"
        for name, files in {"no test": {"core.log": empty}, "XCTest without a test": {"core.log": xctest}, "nothing written": {"core.log": ""},
                            "no log": {}, "a build only": {"core.log": "Build complete! (412.80s)\n"}}.items():
            with self.subTest(name):
                status, out = self.run_main(["--tests", "success", "--status", "0"], files)
                self.assertEqual(status, 1)
                self.assertIn("no test program reported a test", out)
                self.assertIn("::error title=Thread Sanitizer::", out)
        # swift test runs one program per target: one without a test of the part beside one with tests is fine.
        status, out = self.run_main(["--tests", "success", "--status", "0"], {"core.log": empty + ENDED})
        self.assertEqual((status, "did not run through" in out), (0, False))

    def test_a_green_step_with_a_test_program_that_never_ended_is_red(self):
        status, out = self.run_main(["--tests", "success", "--status", "0"], {"core.log": ENDED + "◇ Test run started.\n"})
        self.assertEqual(status, 1)
        self.assertIn("2 test run(s) started, 1 reported their end", out)

    def test_a_missing_log_is_red_also_after_a_green_step(self):
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(sanitizer_report.main(["--tests", "success", "/nowhere/core.log"]), 1)


if __name__ == "__main__":
    unittest.main()
