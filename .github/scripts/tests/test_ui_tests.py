"""Unit tests for the retry rule of .github/scripts/ui_tests.py (runs on Linux, no simulator).

The log snippets are cut from real UI runs of November 2026 (job ids in the comments).
Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import argparse
import contextlib
import io
import json
import os
import re
import shutil
import sys
import tempfile
import threading
import time
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import ui_tests  # noqa: E402
import ui_groups  # noqa: E402

# Job 133263283907 (contrast pass): the runner never came up.
AX_TIMEOUT = """\
2026-11-16 12:02:56.651891+0000 AlbumistUITests-Runner[63130:167102] [Default] Running tests...
2026-11-16 12:04:02.313288+0000 AlbumistUITests-Runner[63130:167102] [Default] Failed to initialize for UI testing: Error Domain=XCTDaemonErrorDomain Code=18 "Timed out waiting for AX loaded notification" UserInfo={NSLocalizedDescription=Timed out waiting for AX loaded notification}
Testing failed:
\tAlbumistUITests-Runner (63130) encountered an error (The test runner failed to initialize for UI testing. (Underlying Error: Timed out waiting for AX loaded notification))

** TEST EXECUTE FAILED **
"""

# Job 133298844234: the simulator service dropped the connection while installing the runner.
SERVICE_INTERRUPTED = """\
2026-11-16 12:48:24.530 xcodebuild[7567:28001] [MT] IDELaunchReport: 8462062ab5750b00:8462062ab5751bc0:Launching AlbumistUITests Finished with error: Error returned in reply from CoreSimulatorService: Connection interrupted
*** If you believe this error represents a bug, please attach the result bundle at /Users/runner/work/albumist-ios/albumist-ios/build/A11yResults.xcresult
Testing failed:
\tAlbumistUITests-Runner encountered an error (Failed to install or launch the test runner. (Underlying Error: Error returned in reply from CoreSimulatorService: Connection interrupted. Software caused connection abort))
** TEST FAILED **
"""

# Job 133311154989: the runner ended inside test 1 (no "passed"/"failed" line for it), the
# restarted runner finished tests 2 to 4.
RESTART = """\
Test Suite 'AccessibilityUITests' started at 2026-11-16 13:19:00.000.
Test Case '-[AlbumistUITests.AccessibilityUITests test1_OnboardingAtLargestTextInDarkMode]' started.
    t =   212.31s Tap "Beispiel-Mediathek anlegen" Button
    t =   214.02s     Wait for app.albumist.ios to idle
Restarting after unexpected exit, crash, or test timeout; summary will include totals from previous launches.
Test Case '-[AlbumistUITests.AccessibilityUITests test2_EnglishMainScreens]' started.
A11Y_TEST_DONE english
Test Case '-[AlbumistUITests.AccessibilityUITests test2_EnglishMainScreens]' passed (558.843 seconds).
Test Case '-[AlbumistUITests.AccessibilityUITests test3_LargestTextDarkModeReduceMotion]' started.
A11Y_AUDIT_ERROR xxxl plan lower attempt 1 Audit failed to complete in time
Test Case '-[AlbumistUITests.AccessibilityUITests test3_LargestTextDarkModeReduceMotion]' passed (539.909 seconds).
Test Case '-[AlbumistUITests.AccessibilityUITests test4_Landscape]' started.
Test Case '-[AlbumistUITests.AccessibilityUITests test4_Landscape]' passed (178.609 seconds).
\t Executed 3 tests, with 0 failures (0 unexpected) in 1277.361 (1277.483) seconds
** TEST FAILED **
"""

# Job 133066518887: real findings of the accessibility tests.
A11Y_FINDING = """\
A11Y_FAIL en overview | German word 'Fotos' in English UI | label 'Also not counted: 57 Fotos von zu Hause.' | 132,228 188x38
/Users/runner/work/albumist-ios/albumist-ios/App/AlbumistUITests/AccessibilityUITests.swift:355: error: -[AlbumistUITests.AccessibilityUITests test2_EnglishMainScreens] : failed - en overview: 1 accessibility finding(s): German word 'Fotos'
Test Case '-[AlbumistUITests.AccessibilityUITests test2_EnglishMainScreens]' failed (432.008 seconds).
\t Executed 4 tests, with 2 failures (0 unexpected) in 1400.000 (1400.100) seconds
** TEST FAILED **
"""

# Job 133152839956: the simulator service dropped AND tests failed. A failed test is never
# repeated, even when the simulator was part of the story.
SERVICE_AND_ASSERTION = """\
Error returned in reply from CoreSimulatorService: Connection interrupted
/Users/runner/work/albumist-ios/albumist-ios/App/AlbumistUITests/AccessibilityUITests.swift:148: error: -[AlbumistUITests.AccessibilityUITests test1_OnboardingAtLargestTextInDarkMode] : Failed to get matching snapshots: Timed out while evaluating UI query.
Test Case '-[AlbumistUITests.AccessibilityUITests test1_OnboardingAtLargestTextInDarkMode]' failed (333.957 seconds).
** TEST FAILED **
"""

# Job 133066518646: a flow assertion.
FLOW_ASSERTION = """\
Test Case '-[AlbumistUITests.AlbumistFlowUITests test1_FullFlow]' started.
/Users/runner/work/albumist-ios/albumist-ios/App/AlbumistUITests/AlbumistFlowUITests.swift:60: error: -[AlbumistUITests.AlbumistFlowUITests test1_FullFlow] : failed - Missing: open trip for split
Test Case '-[AlbumistUITests.AlbumistFlowUITests test1_FullFlow]' failed (985.922 seconds).
** TEST FAILED **
"""

# Job 133221335842: the runner was stopped before it started a test.
RUNNER_TERMINATED = """\
Testing failed:
\tAlbumistUITests-Runner (15570) encountered an error (Test crashed with signal term while preparing to run tests.)
** TEST FAILED **
"""

# UI run 44202318875 attempt 2, job 134494213854 (flow-other): XCTest's daemon testmanagerd
# crashed during test6 (SIGSEGV, com.apple.testmanagerd); the next class ran 0 tests.
TESTMANAGERD_CRASH = """\
Test Case '-[AlbumistUITests.AlbumistFlowUITests test5_Earlier]' passed (50.0 seconds).
Test Case '-[AlbumistUITests.AlbumistFlowUITests test6_AnalysisKeepsGoingThroughBackgroundAndTabs]' started.
UI_STEP_OK progress moves in the foreground
<unknown>:0: error: -[AlbumistUITests.AlbumistFlowUITests test6_AnalysisKeepsGoingThroughBackgroundAndTabs] : Failed to get matching snapshots: Lost connection to the application (pid 1951). (Underlying Error: Couldn’t communicate with a helper application. Try your operation again.)
<unknown>:0: error: -[AlbumistUITests.AlbumistFlowUITests test6_AnalysisKeepsGoingThroughBackgroundAndTabs] : Critical process testmanagerd crashed in (null)
Test Case '-[AlbumistUITests.AlbumistFlowUITests test6_AnalysisKeepsGoingThroughBackgroundAndTabs]' failed (229.078 seconds).
\t Executed 8 tests, with 2 failures (0 unexpected) in 1871.445 (1871.476) seconds
Test Case '-[AlbumistUITests.AlbumistLockedUITests test7_LockedPlanOffersTheFreeAlbumsLeft]' started.
Restarting after unexpected exit, crash, or test timeout; summary will include totals from previous launches.
\t Executed 0 tests, with 0 failures (0 unexpected) in 0.000 (0.000) seconds
Test Suite 'Selected tests' failed at 2026-11-18 02:00:59.000.
** TEST FAILED **
"""
TESTMANAGERD_BUNDLE = [
    "result bundle: Failed to get matching snapshots: Lost connection to the application (pid 1951). (Underlying Error: "
    "Couldn’t communicate with a helper application. Try your operation again. If that fails, quit and re",
    "result bundle: Critical process testmanagerd crashed in (null)",
]
PASSED_ONE = "Test Case '-[AlbumistUITests.AlbumistFlowUITests test6_AnalysisKeepsGoingThroughBackgroundAndTabs]' passed (9.0 seconds).\n"

# Every selected test skipped itself (XCTSkip): xcodebuild succeeds without having tested anything.
SKIPPED_ONLY = """\
Test Case '-[AlbumistUITests.DeviceConditionUITests test11_LargeLibrary]' started.
Test Case '-[AlbumistUITests.DeviceConditionUITests test11_LargeLibrary]' skipped (0.012 seconds).
Test Case '-[AlbumistUITests.DeviceConditionUITests test12_StressManyPhotosICloudOnlyOffline]' started.
Test Case '-[AlbumistUITests.DeviceConditionUITests test12_StressManyPhotosICloudOnlyOffline]' skipped (0.010 seconds).
\t Executed 2 tests, with 2 tests skipped and 0 failures (0 unexpected) in 0.022 (0.030) seconds
** TEST SUCCEEDED **
"""

# Job 133113879733: a compile error (xcodebuild test builds first).
COMPILE_ERROR = """\
/Users/runner/work/albumist-ios/albumist-ios/App/Albumist/Platform/SamplePhotos.swift:162:66: error: cannot infer key path type from context; consider explicitly specifying a root type
Testing failed:
** TEST FAILED **
"""

APP_TRAP = """\
Test Case '-[AlbumistUITests.AlbumistFlowUITests test1_FullFlow]' started.
Albumist/AppModel.swift:812: Fatal error: Unexpectedly found nil while unwrapping an Optional value
Restarting after unexpected exit, crash, or test timeout; summary will include totals from previous launches.
** TEST FAILED **
"""


class DecideTests(unittest.TestCase):
    def test_green_pass_is_a_pass(self):
        self.assertEqual(ui_tests.decide(0, "** TEST EXECUTE SUCCEEDED **\n" + PASSED_ONE), ("pass", []))
        # B-R1-13 (2.12.2026): the restart log with exit 0 was "pass" here until then; it says test1 never ended and
        # "** TEST FAILED **", which exit 0 cannot outweigh (ZeroExitTests).
        verdict, reasons = ui_tests.decide(0, RESTART)
        self.assertEqual(verdict, "fail")
        self.assertIn("exit status 0, but AccessibilityUITests/test1_OnboardingAtLargestTextInDarkMode started and never ended",
                      reasons)

    def test_ax_loaded_timeout_is_retried(self):
        verdict, reasons = ui_tests.decide(65, AX_TIMEOUT)
        self.assertEqual(verdict, "retry")
        self.assertIn("AX loaded notification timed out", reasons)

    def test_service_interrupted_is_retried(self):
        verdict, reasons = ui_tests.decide(65, SERVICE_INTERRUPTED)
        self.assertEqual(verdict, "retry")
        self.assertIn("CoreSimulatorService connection lost", reasons)

    def test_runner_restart_alone_is_not_retried(self):
        # It is also what an app hang or a runner crash without a report looks like.
        verdict, reasons = ui_tests.decide(65, RESTART)
        self.assertEqual(verdict, "fail")
        self.assertIn("runner restart alone", reasons[0])

    def test_runner_restart_with_a_service_error_is_retried(self):
        log = RESTART.replace("Restarting after", "Error returned in reply from CoreSimulatorService: Connection interrupted\nRestarting after")
        self.assertEqual(ui_tests.decide(65, log)[0], "retry")

    def test_stale_service_banner_is_not_a_simulator_failure(self):
        log = "attempting to unload a stale CoreSimulatorService job\n** TEST FAILED **\n"
        self.assertEqual(ui_tests.decide(65, log)[0], "fail")

    def test_runner_restart_with_app_crash_report_is_not_retried(self):
        log = RESTART.replace("Restarting after", "Error returned in reply from CoreSimulatorService: Connection interrupted\nRestarting after")
        verdict, reasons = ui_tests.decide(65, log, ["/Users/runner/Library/Logs/DiagnosticReports/Albumist-2026-11-16-131900.ips"])
        self.assertEqual(verdict, "fail")
        self.assertTrue(any("Albumist-2026-11-16-131900.ips" in r for r in reasons))

    def test_crash_report_wins_over_an_infra_signature(self):
        verdict, _ = ui_tests.decide(65, SERVICE_INTERRUPTED, ["/tmp/AlbumistUITests-Runner-2026-11-16.ips"])
        self.assertEqual(verdict, "fail")

    def test_accessibility_finding_is_not_retried(self):
        verdict, reasons = ui_tests.decide(65, A11Y_FINDING)
        self.assertEqual(verdict, "fail")
        self.assertIn("accessibility finding", reasons)

    def test_failed_test_is_not_retried_even_with_a_service_error(self):
        verdict, reasons = ui_tests.decide(65, SERVICE_AND_ASSERTION)
        self.assertEqual(verdict, "fail")
        self.assertIn("a test failed", reasons)

    def test_green_pass_without_any_test_fails(self):
        log = "Test Suite 'Selected tests' started.\n\t Executed 0 tests, with 0 failures (0 unexpected)\n** TEST EXECUTE SUCCEEDED **\n"
        verdict, reasons = ui_tests.decide(0, log)
        self.assertEqual(verdict, "fail")
        self.assertIn("no test ran", reasons[0])

    def test_green_pass_where_every_test_skipped_itself_fails(self):
        # G5-08 (review of 18.11.2026): a group whose every test skips itself (XCTSkip, e.g.
        # DeviceConditionUITests test11 in a quick run and test12 outside the stress run) ran no
        # test; it must never count as green.
        verdict, reasons = ui_tests.decide(0, SKIPPED_ONLY)
        self.assertEqual(verdict, "fail")
        self.assertIn("no test passed", reasons[0])
        self.assertIn("2 skipped", reasons[0])
        # One passed test next to the skipped ones: green, as before.
        self.assertEqual(ui_tests.decide(0, PASSED_ONE + SKIPPED_ONLY), ("pass", []))
        # A repeat that ran only tests which skip themselves passes when the first pass of the
        # same group passed a test (the repeat runs only what did not pass there).
        self.assertEqual(ui_tests.decide(0, SKIPPED_ONLY, earlier=PASSED_ONE), ("pass", []))
        self.assertEqual(ui_tests.decide(0, SKIPPED_ONLY, earlier=AX_TIMEOUT)[0], "fail")

    def test_classify_takes_the_first_pass_of_a_repeat(self):
        # The manual `classify` decides like `run`: a repeat is judged with its first pass.
        with tempfile.TemporaryDirectory() as folder:
            first, repeat = os.path.join(folder, "first.log"), os.path.join(folder, "retry.log")
            for path, text in ((first, PASSED_ONE + SERVICE_INTERRUPTED), (repeat, SKIPPED_ONLY)):
                with open(path, "w", encoding="utf-8") as f:
                    f.write(text)
            for extra, verdict in (([], "fail"), (["--earlier", first], "pass")):
                with self.subTest(extra=extra):
                    with contextlib.redirect_stdout(io.StringIO()) as out:
                        self.assertEqual(ui_tests.main(["classify", repeat, "--status", "0"] + extra), 0)
                    self.assertTrue(out.getvalue().startswith(verdict + ":"), out.getvalue())

    def test_assertion_is_not_retried(self):
        self.assertEqual(ui_tests.decide(65, FLOW_ASSERTION)[0], "fail")

    def test_fatal_error_in_the_app_is_not_retried(self):
        verdict, reasons = ui_tests.decide(65, APP_TRAP)
        self.assertEqual(verdict, "fail")
        self.assertIn("Swift runtime error (Fatal error)", reasons)

    def test_runner_stopped_before_any_test_is_retried(self):
        verdict, reasons = ui_tests.decide(65, RUNNER_TERMINATED)
        self.assertEqual(verdict, "retry")
        self.assertEqual(reasons, ["test runner stopped before the tests"])

    # Job 141057598167 (flow-other, load 687): the runner started, no test began, XCTest gave up
    # after 900 s and stopped the runner with SIGABRT.
    RUNNER_HUNG = """\
2026-11-28 18:08:59.244454+0000 AlbumistUITests-Runner[12048:41422] [Default] Running tests...
2026-11-28 18:23:34.279 xcodebuild[10801:37828] [MT] IDETestOperationsObserverDebug: 900.549 elapsed -- Testing started completed.
Testing failed:
\tAlbumistUITests-Runner (12048) encountered an error (Test crashed with signal abrt while preparing to run tests.)
** TEST EXECUTE FAILED **
"""
    BUNDLE_ABRT = ["result bundle: Test crashed with signal abrt while preparing to run tests."]

    def test_runner_hung_before_any_test_is_retried(self):
        verdict, reasons = ui_tests.decide(65, self.RUNNER_HUNG, bundle=list(self.BUNDLE_ABRT))
        self.assertEqual((verdict, reasons), ("retry", ["test runner hung before the tests"]))

    def test_a_second_hang_is_red_not_no_result(self):
        # A repeat that hangs again ends red (ONE_REPEAT), like a late launch.
        _, reasons = ui_tests.decide(65, self.RUNNER_HUNG, bundle=list(self.BUNDLE_ABRT))
        self.assertTrue(all(reason.startswith(ui_tests.ONE_REPEAT) for reason in reasons))
        # The whole repeat: SelectionTests.test_a_runner_that_hangs_again_on_the_repeat_is_red.

    def test_the_boundary_and_the_other_wording(self):
        at = self.RUNNER_HUNG.replace("900.549 elapsed", "600.000 elapsed")
        self.assertEqual(ui_tests.decide(65, at, bundle=list(self.BUNDLE_ABRT))[0], "retry")
        below = self.RUNNER_HUNG.replace("900.549 elapsed", "599.900 elapsed")
        self.assertEqual(ui_tests.decide(65, below, bundle=list(self.BUNDLE_ABRT))[0], "fail")
        other = self.RUNNER_HUNG.replace("while preparing to run tests", "before establishing connection")
        self.assertEqual(ui_tests.decide(65, other)[0], "retry")

    def test_anything_else_beside_a_hung_runner_stays_red(self):
        for extra in ("Fatal error: Unexpectedly found nil\n", "A11Y_FAIL contrast on start\n",
                      "Test Suite 'AlbumistFlowUITests' started at 2026-11-28 18:09:00.000\n"):
            with self.subTest(extra=extra):
                self.assertEqual(ui_tests.decide(65, extra + self.RUNNER_HUNG, bundle=list(self.BUNDLE_ABRT))[0], "fail")
        other = list(self.BUNDLE_ABRT) + ["result bundle: something else"]
        self.assertEqual(ui_tests.decide(65, self.RUNNER_HUNG, bundle=other)[0], "fail")
        # The suites XCTest starts before any test code do not count as a started class.
        suites = "Test Suite 'All tests' started at x\nTest Suite 'AlbumistUITests.xctest' started at x\n"
        self.assertEqual(ui_tests.decide(65, suites + self.RUNNER_HUNG, bundle=list(self.BUNDLE_ABRT))[0], "retry")

    def test_an_abrt_without_the_long_wait_stays_red(self):
        short = self.RUNNER_HUNG.replace("900.549 elapsed", "42.100 elapsed")
        self.assertEqual(ui_tests.decide(65, short, bundle=list(self.BUNDLE_ABRT))[0], "fail")
        no_wait = "\n".join(l for l in self.RUNNER_HUNG.splitlines() if "elapsed" not in l)
        self.assertEqual(ui_tests.decide(65, no_wait, bundle=list(self.BUNDLE_ABRT))[0], "fail")

    def test_an_abrt_after_a_test_started_stays_red(self):
        started = "Test Case '-[AlbumistUITests.AlbumistFlowUITests test1d_Search]' started.\n" + self.RUNNER_HUNG
        self.assertEqual(ui_tests.decide(65, started, bundle=list(self.BUNDLE_ABRT))[0], "fail")

    def test_an_app_crash_report_keeps_a_hung_runner_red(self):
        verdict, _ = ui_tests.decide(65, self.RUNNER_HUNG, crash_reports=["/tmp/Albumist-2026-11-28.ips"],
                                     bundle=list(self.BUNDLE_ABRT))
        self.assertEqual(verdict, "fail")

    # Job 159276752846 (undo, 24.12.2026, load 375-600, Z539): the same hang under Xcode 27.2. XCTest's own watch over a wait that
    # does not end stopped the runner sooner, worded it otherwise, and its stop left a crash report of the runner.
    RUNNER_STALLED = """\
2026-12-24 07:09:48.817583+0000 AlbumistUITests-Runner[6341:25354] [Default] Running tests...
2026-12-24 07:14:40.637 xcodebuild[4742:20524] [MT] IDETestOperationsObserverDebug: 317.229 elapsed -- Testing started completed.
2026-12-24 07:14:40.637 xcodebuild[4742:20524] [MT] IDETestOperationsObserverDebug: 0.000 sec, +0.000 sec -- start
2026-12-24 07:14:40.637 xcodebuild[4742:20524] [MT] IDETestOperationsObserverDebug: 317.229 sec, +317.229 sec -- end

Test session results, code coverage, and logs:
\t/Users/runner/work/albumist-ios/albumist-ios/build/undo.xcresult

Testing failed:
\tAlbumistUITests-Runner (6341) encountered an error (The test runner crashed while preparing to run tests: \
AlbumistUITests-Runner at -[XCTWaiter(StallHandling) handleStalledWait:])

** TEST EXECUTE FAILED **

Testing started
"""
    BUNDLE_STALLED = ["result bundle: The test runner crashed while preparing to run tests: AlbumistUITests-Runner at "
                      "-[XCTWaiter(StallHandling) handleStalledWait:]"]
    STALL_REPORT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "z539", "runner-stalled.ips")

    def stall_reports(self, name="AlbumistUITests-Runner-2026-12-24-071251.ips", change=None):
        """The path of the crash report of job 159276752846 (kept without the machine's identifiers), its body changed by `change`,
        in a folder of its own."""
        folder = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, folder)
        with open(self.STALL_REPORT, encoding="utf-8") as report:
            head, _, rest = report.read().partition("\n")
        body = json.loads(rest)
        if change:
            change(body)
        path = os.path.join(folder, name)
        with open(path, "w", encoding="utf-8") as report:
            report.write(head + "\n" + json.dumps(body))
        return [path]

    def stalled(self, log=None, reports=None, bundle=None):
        return ui_tests.decide(65, self.RUNNER_STALLED if log is None else log,
                               crash_reports=self.stall_reports() if reports is None else reports,
                               bundle=list(self.BUNDLE_STALLED if bundle is None else bundle))

    def test_a_runner_xctest_stopped_as_stalled_is_retried_once(self):
        self.assertEqual(self.stalled(), ("retry", ["test runner hung before the tests"]))
        # The report can come late or be missing: the line and the bundle say the same.
        self.assertEqual(self.stalled(reports=[])[0], "retry")

    def test_a_stalled_runner_needs_the_wait_and_no_started_test(self):
        for wait, verdict in (("120.000", "retry"), ("119.900", "fail"), ("42.100", "fail")):
            with self.subTest(wait=wait):
                self.assertEqual(self.stalled(self.RUNNER_STALLED.replace("317.229 elapsed", f"{wait} elapsed"))[0], verdict)
        # Beside a line of its own that is infrastructure, too: the report is left out only with a hang that counts.
        quoted = self.RUNNER_STALLED.replace("317.229 elapsed", "60.000 elapsed").replace(
            "error (The test", "error (Failed to initialize for UI testing. The test")
        self.assertEqual(self.stalled(quoted, bundle=[])[0], "fail")
        self.assertEqual(self.stalled(quoted, reports=[], bundle=[])[0], "retry")
        no_wait = "\n".join(line for line in self.RUNNER_STALLED.splitlines() if "elapsed" not in line)
        self.assertEqual(self.stalled(no_wait)[0], "fail")
        for started in ("Test Case '-[AlbumistUITests.AlbumistFlowUITests test1d_Search]' started.\n",
                        "Test Suite 'AlbumistFlowUITests' started at 2026-12-24 07:09:49.000\n"):
            with self.subTest(started=started):
                self.assertEqual(self.stalled(started + self.RUNNER_STALLED)[0], "fail")

    def test_any_other_crash_of_the_runner_stays_red(self):
        stop = "AlbumistUITests-Runner at -[XCTWaiter(StallHandling) handleStalledWait:]"
        for other in ("AlbumistUITests-Runner at swift_unexpectedError", "AlbumistUITests-Runner",
                      "Albumist at -[XCTWaiter(StallHandling) handleStalledWait:]"):
            with self.subTest(other=other):
                self.assertEqual(self.stalled(self.RUNNER_STALLED.replace(stop, other))[0], "fail")
                self.assertEqual(self.stalled(bundle=[self.BUNDLE_STALLED[0].replace(stop, other)])[0], "fail")
        for extra in ("Fatal error: Unexpectedly found nil\n", "A11Y_FAIL contrast on start\n"):
            with self.subTest(extra=extra):
                self.assertEqual(self.stalled(extra + self.RUNNER_STALLED)[0], "fail")
        self.assertEqual(self.stalled(bundle=self.BUNDLE_STALLED + ["result bundle: something else"])[0], "fail")

    def test_only_the_report_of_the_stop_itself_is_left_out(self):
        def elsewhere(body):
            for frame in body["threads"][2]["frames"]:
                if "handleStalledWait" in frame["symbol"]:
                    frame["symbol"] = "UITestSupport.launch()"

        backtrace = [{"imageIndex": 0, "symbol": "objc_exception_throw", "symbolLocation": 60}]
        for case, reports in (("the app beside it", self.stall_reports() + self.stall_reports("Albumist-2026-12-24-071250.ips")),
                              ("another place in the runner", self.stall_reports(change=elsewhere)),
                              ("another signal", self.stall_reports(change=lambda body: body["exception"].update(signal="SIGSEGV"))),
                              ("not the faulting thread", self.stall_reports(change=lambda body: body.update(faultingThread=0))),
                              ("no faulting thread", self.stall_reports(change=lambda body: body.pop("faultingThread"))),
                              ("an exception", self.stall_reports(change=lambda body: body.update(lastExceptionBacktrace=backtrace))),
                              ("no such file", ["/nowhere/AlbumistUITests-Runner-2026-12-24-071251.ips"])):
            with self.subTest(case=case):
                verdict, reasons = self.stalled(reports=reports)
                self.assertEqual(verdict, "fail")
                self.assertTrue(any(reason.startswith("crash report ") for reason in reasons), reasons)
        broken = self.stall_reports()
        with open(broken[0], "w", encoding="utf-8") as report:
            report.write("{}\nhandleStalledWait SIGABRT")
        self.assertEqual(self.stalled(reports=broken)[0], "fail")
        # Its log says where the runner hung (no bundle is kept once the repeat is green); any other report's says the faulting thread.
        for change, times in ((None, 1), (elsewhere, 0)):
            with contextlib.redirect_stdout(io.StringIO()) as out:
                ui_tests.print_crash_reports(self.stall_reports(change=change), "first")
            self.assertEqual(len(re.findall(r"UI_CRASH_SUMMARY  +\d+ \S+ -\[XCAXClient_iOS loadAccessibility:\]", out.getvalue())), times)
        # Without XCTest's line in the log its report is a finding like any other.
        self.assertEqual(ui_tests.decide(65, self.RUNNER_HUNG, crash_reports=self.stall_reports(), bundle=list(self.BUNDLE_ABRT))[0], "fail")

    def test_runner_crash_inside_a_test_is_not_retried(self):
        log = RUNNER_TERMINATED.replace("Test crashed with signal term while preparing to run tests", "Test crashed with signal trap")
        self.assertEqual(ui_tests.decide(65, log)[0], "fail")

    def test_compile_error_is_not_retried(self):
        self.assertEqual(ui_tests.decide(65, COMPILE_ERROR), ("fail", ["an error was recorded"]))

    def test_unknown_failure_is_not_retried(self):
        log = "Test Case '-[AlbumistUITests.AlbumistFlowUITests test2_LargeTextDarkMode]' passed (54.787 seconds).\n** TEST FAILED **\n"
        self.assertEqual(ui_tests.decide(65, log)[0], "fail")

    def test_result_bundle_must_agree(self):
        # The log only shows the simulator, but the bundle has a real issue: no repeat.
        verdict, reasons = ui_tests.decide(65, SERVICE_INTERRUPTED, bundle=["result bundle: Crash: Albumist (4242)"])
        self.assertEqual(verdict, "fail")
        self.assertIn("result bundle: Crash: Albumist (4242)", reasons)

    def test_unreadable_result_bundle_blocks_the_repeat(self):
        verdict, _ = ui_tests.decide(65, AX_TIMEOUT, bundle=["result bundle not readable (no such file)"])
        self.assertEqual(verdict, "fail")

    def test_simulator_gone_after_the_pass_counts_as_infra(self):
        log = "Test Case '-[AlbumistUITests.AlbumistFlowUITests test2_LargeTextDarkMode]' started.\n** TEST FAILED **\n"
        probe = ("An error was encountered processing the command (domain=com.apple.CoreSimulator.SimError, code=405):\n"
                 "Process spawn via launchd failed because device is not booted.\n")
        self.assertEqual(ui_tests.decide(65, log, probe=probe)[0], "retry")


FIXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures")
STAMP = re.compile(r"^﻿?\d{4}-\d\d-\d\dT[\d:.]+Z ")
PASS_EXIT = re.compile(r"^UI_PASS_TIME \S+ \S+ \d+ s \(exit (\d+)\)$")


def job_log_pass(*path):
    """(exit status or None, report) of a job log cut to one pass (fixtures/green_passes, fixtures/b53): its lines without
    GitHub's time stamps and without the lines ui_tests.py writes itself, which are not in xcodebuild's log."""
    with open(os.path.join(FIXTURES, *path), encoding="utf-8") as f:
        lines = [STAMP.sub("", line) for line in f.read().splitlines()]
    status = next((int(m.group(1)) for line in lines if (m := PASS_EXIT.match(line))), None)
    own = ("UI_LIVE ", "UI_PASS_TIME ", "UI_VERDICT ", "UI_RESULT ")
    return status, "\n".join(line for line in lines if not line.startswith(own)) + "\n"


class ZeroExitTests(unittest.TestCase):
    """B-R1-13 (2.12.2026, from patch 15 of ChatGPT's review): exit status 0 is green only when the pass's own log agrees
    (ui_tests.zero_exit_red). fixtures/green_passes: five real green passes as their job logs show them, each cut to the
    report of its pass (test case, suite, summary and "** " lines, every line that says failed or failure, the counted
    retries; no screenshots, no main thread stacks): the four groups of UI run 46848285102 (attempt 2, 2.12.2026) and
    accessibility of UI run 46341539415 (30.11.2026), whose test3 audit hung inside its XCTExpectFailure block and
    was tried again. So do all 64 passes with exit 0 in 73 real job logs of 21.11. to 2.12.2026 (read, not kept)."""

    def test_real_green_passes_stay_green(self):
        names = sorted(os.listdir(os.path.join(FIXTURES, "green_passes")))
        self.assertEqual(len(names), 5)
        for name in names:
            with self.subTest(name=name):
                status, report = job_log_pass("green_passes", name)
                self.assertEqual(status, 0)
                self.assertEqual(ui_tests.decide(status, report), ("pass", []))

    def test_the_real_build_53_output_with_exit_0_is_red(self):
        # flow-full of Build 53 (job 143216838205): xcodebuild said 65. Had it said 0, the pass was green until then.
        _, report = job_log_pass("b53", "flow-full-143216838205.txt")
        self.assertEqual(ui_tests.decide(0, report), ("fail", [
            "exit status 0, but a test failed: AlbumistFlowUITests/test1b_AtlasLibrarySearch",
            "exit status 0, but the log says: Executed 3 tests, with 1 failure (0 unexpected) in 1179.925 (1180.043) seconds"]))
        self.assertEqual(ui_tests.decide(65, report)[0], "fail")

    # Recreated, not real: an expected failure of AccessibilityUITests.audit (XCTExpectFailure, "Failed to get matching
    # snapshot"). No log of ours shows one: the job log keeps only the report lines (these two are none), and the whole
    # xcodebuild log is an artifact the container cannot load. Xcode 27's format as public xcodebuild output shows it
    # (xcsift issue 102): two lines, then the test case "passed"; the summary counts no failure.
    EXPECTED_FAILURE = (
        "XCTExpectFailure: matcher accepted Assertion Failure at AccessibilityUITests.swift:657: Failed to get matching "
        "snapshot: Timed out while evaluating UI query.\n"
        "/Users/runner/work/albumist-ios/albumist-ios/App/AlbumistUITests/AccessibilityUITests.swift:657: Expected failure "
        "in -[AlbumistUITests.AccessibilityUITests test3_LargestTextDarkModeReduceMotion]: Failed to get matching snapshot: "
        "Timed out while evaluating UI query.Reason: (The screen changed during the accessibility audit)\n")

    def test_an_expected_failure_stays_green(self):
        _, report = job_log_pass("green_passes", "accessibility-141597608625.txt")
        end = "Test Case '-[AlbumistUITests.AccessibilityUITests test3_LargestTextDarkModeReduceMotion]' passed"
        self.assertEqual(report.count(end), 1)
        self.assertEqual(ui_tests.decide(0, report.replace(end, self.EXPECTED_FAILURE + end)), ("pass", []))
        # "with 1 failure (0 unexpected)" is a real failure: "unexpected" counts thrown errors, not expected failures
        # (Build 53 above: test1b failed, "with 1 failure (0 unexpected)"). An expected failure counts in neither.
        counted = report.replace("with 0 failures (0 unexpected)", "with 1 failure (0 unexpected)", 1)
        self.assertEqual(ui_tests.decide(0, counted)[0], "fail")

    def test_each_contradiction_alone_is_red(self):
        green = "** TEST EXECUTE SUCCEEDED **\n" + PASSED_ONE
        self.assertEqual(ui_tests.decide(0, green), ("pass", []))
        for extra, why in ((FLOW_ASSERTION.replace("** TEST FAILED **\n", ""), "a test failed"),
                           ("Test Suite 'Selected tests' failed at 2026-11-18 02:00:59.000.\n", "the log says"),
                           ("\t Executed 5 tests, with 1 test skipped and 1 failure (0 unexpected) in 9.0 (9.1) seconds\n",
                            "the log says"),
                           ("** TEST EXECUTE FAILED **\n", "the log says"),
                           ("Test Case '-[AlbumistUITests.DeviceConditionUITests test10_EmptyLibrary]' started.\n",
                            "started and never ended")):
            with self.subTest(extra=extra):
                verdict, reasons = ui_tests.decide(0, green + extra, earlier=PASSED_ONE)
                self.assertEqual(verdict, "fail")
                self.assertTrue(any(why in reason for reason in reasons), reasons)


# Reviewer's adversarial cases (16.11.): each must NOT be repeated.
R = "Restarting after unexpected exit, crash, or test timeout in AlbumistFlowUITests.test1_FullFlow(); summary will include totals from previous launches.\n"
ADVERSARIAL = {
    "runner segv, test-named line": "Test Case '-[AlbumistUITests.AlbumistFlowUITests test1_FullFlow]' started.\n" + R +
        "Testing failed:\n\tAlbumistFlowUITests.test1_FullFlow(): Test crashed with signal segv.\n** TEST FAILED **\n",
    "runner abrt, Crash: line": "Test Case '-[AlbumistUITests.AccessibilityUITests test3_X]' started.\n" + R +
        "Testing failed:\n\ttest3_X(): Crash: AlbumistUITests-Runner (1234) at specialized Array.subscript\n** TEST FAILED **\n",
    "app crash (XCTest wording)": "Test Case '-[AlbumistUITests.AlbumistFlowUITests test2_X]' started.\n" + R +
        "Testing failed:\n\tAlbumist (app.albumist.ios) crashed in specialized AppModel.apply()\n** TEST FAILED **\n",
    "test timeout": "Test Case '-[AlbumistUITests.AlbumistFlowUITests test1_FullFlow]' started.\n" + R +
        "Testing failed:\n\ttest1_FullFlow(): Test exceeded execution time allowance of 10 minutes\n** TEST FAILED **\n",
    "new-style failed line": "Test case 'AlbumistFlowUITests.test1_FullFlow()' failed on 'iPhone 17 Pro' (985.9 seconds)\n" + R + "** TEST FAILED **\n",
    "suite failed only (setUp error)": "Test Suite 'AlbumistFlowUITests' failed at 2026-11-16.\nCoreSimulatorService: Connection interrupted\n** TEST FAILED **\n",
    "issue outside test (<unknown>:0)": "<unknown>:0: error: AlbumistUITests : Failed to launch app\nLost connection to testmanagerd\n** TEST FAILED **\n",
    "A11Y_FAIL tab-separated": "A11Y_FAIL\ten overview | x\nCoreSimulatorService: Connection interrupted\n** TEST FAILED **\n",
    "swift testing issue": "\u2718 Test foo() recorded an issue at X.swift:3\nCoreSimulatorService\n",
    "hang: app never idles then runner killed": "Test Case '-[AlbumistUITests.AlbumistFlowUITests test1_FullFlow]' started.\n"
        "    t = 214.02s     Wait for app.albumist.ios to idle\n" + R + "** TEST FAILED **\n",
}


class AdversarialTests(unittest.TestCase):
    def test_none_is_repeated(self):
        for name, log in ADVERSARIAL.items():
            with self.subTest(name):
                verdict, reasons = ui_tests.decide(65, log)
                self.assertEqual(verdict, "fail", f"{name}: {reasons}")

    def test_none_is_repeated_even_when_the_simulator_is_gone_afterwards(self):
        probe = "Process spawn via launchd failed because device is not booted.\n"
        for name, log in ADVERSARIAL.items():
            if name == "hang: app never idles then runner killed":
                continue  # a dead simulator after a bare restart is the one infra case (test above)
            with self.subTest(name):
                self.assertEqual(ui_tests.decide(65, log, probe=probe)[0], "fail")


def case(name, result, *messages):
    return {"nodeType": "Test Case", "name": name, "result": result,
            "children": [{"nodeType": "Failure Message", "name": m} for m in messages]}


def bundle(*cases, top_messages=()):
    return {"testNodes": [{"nodeType": "Test Plan", "name": "AlbumistUI", "result": "Failed", "children": [
        {"nodeType": "UI test bundle", "name": "AlbumistUITests", "result": "Failed",
         "children": [{"nodeType": "Failure Message", "name": m} for m in top_messages] + [
             {"nodeType": "Test Suite", "name": "AlbumistFlowUITests", "result": "Failed", "children": list(cases)}]}]}]}


class BundleTests(unittest.TestCase):
    def test_passed_tests_and_an_infra_message_are_clean(self):
        tree = bundle(case("test2_LargeTextDarkMode()", "Passed"),
                      case("test1_FullFlow()", "Failed",
                           "AlbumistUITests-Runner encountered an error (Failed to install or launch the test runner. "
                           "(Underlying Error: Error returned in reply from CoreSimulatorService: Connection interrupted))"))
        self.assertEqual(ui_tests.bundle_findings(tree), [])

    def test_crash_message_is_a_finding(self):
        tree = bundle(case("test1_FullFlow()", "Failed", "Crash: Albumist (4242) at AppModel.apply()"))
        self.assertEqual(len(ui_tests.bundle_findings(tree)), 1)

    def test_failed_test_without_a_message_is_a_finding(self):
        self.assertEqual(len(ui_tests.bundle_findings(bundle(case("test3_TapThroughSweep()", "Failed")))), 1)

    def test_issue_outside_any_test_is_a_finding(self):
        tree = bundle(case("test2()", "Passed"), top_messages=["Failed to launch app.albumist.ios"])
        self.assertEqual(len(ui_tests.bundle_findings(tree)), 1)

    def test_skipped_and_expected_failures_are_clean(self):
        self.assertEqual(ui_tests.bundle_findings(bundle(case("a()", "Skipped"), case("b()", "Expected Failure"))), [])

    def test_infra_quoted_in_a_test_failure_message_is_a_finding(self):
        # A test's own failure that quotes the simulator service is still the test's failure.
        quoted = ("/Users/runner/work/App/AlbumistUITests/AlbumistFlowUITests.swift:60: error: "
                  "-[AlbumistUITests.AlbumistFlowUITests test1_FullFlow] : failed - "
                  "Error returned in reply from CoreSimulatorService: Connection interrupted")
        self.assertEqual(len(ui_tests.bundle_findings(bundle(case("test1_FullFlow()", "Failed", quoted)))), 1)
        crashed = "Test crashed with signal abrt (CoreSimulatorService: Connection interrupted)"
        self.assertEqual(len(ui_tests.bundle_findings(bundle(case("test1_FullFlow()", "Failed", crashed)))), 1)


class ParseBundleTests(unittest.TestCase):
    """xcresulttool output that is not an object with a list "testNodes" is not readable (no repeat)."""

    def test_valid_output_is_parsed(self):
        import json
        self.assertEqual(ui_tests.parse_bundle(json.dumps(bundle(case("a()", "Passed")))), [])
        self.assertEqual(len(ui_tests.parse_bundle(json.dumps(bundle(case("a()", "Failed", "boom"))))), 1)

    def test_other_shapes_are_not_readable(self):
        for text in ["[]", "null", "42", '"tests"', "{}", '{"testNodes": null}', '{"testNodes": {}}',
                     '{"devices": []}', "not json", ""]:
            with self.subTest(text=text):
                findings = ui_tests.parse_bundle(text)
                self.assertEqual(len(findings), 1)
                self.assertTrue(findings[0].startswith("result bundle not readable"), findings)
                self.assertEqual(ui_tests.decide(65, AX_TIMEOUT, bundle=findings)[0], "fail")

    def test_odd_nodes_inside_the_list_do_not_crash(self):
        self.assertEqual(ui_tests.parse_bundle('{"testNodes": [1, "x", {"children": 3}]}'), [])


class StrongRealTests(unittest.TestCase):
    """A test's own failure counts even on a line that also quotes a simulator service error."""

    SERVICE = "Error returned in reply from CoreSimulatorService: Connection interrupted"

    def check(self, line, reason):
        real, infra = ui_tests.scan(line + "\n")
        self.assertIn(reason, real)
        self.assertIn("CoreSimulatorService connection lost", infra)
        self.assertEqual(ui_tests.decide(65, SERVICE_INTERRUPTED + line + "\n")[0], "fail")

    def test_error_of_a_test_quoting_the_service(self):
        self.check("/Users/runner/work/App/AlbumistUITests/AccessibilityUITests.swift:148: error: "
                   "-[AlbumistUITests.AccessibilityUITests test1_OnboardingAtLargestTextInDarkMode] : " + self.SERVICE,
                   "an error was recorded")

    def test_failed_test_case_quoting_the_service(self):
        self.check("Test Case '-[AlbumistUITests.AlbumistFlowUITests test1_FullFlow]' failed (12.0 seconds). " + self.SERVICE,
                   "a test failed")

    def test_crash_signal_quoting_the_service(self):
        self.check("AlbumistUITests-Runner encountered an error (Test crashed with signal abrt. " + self.SERVICE + ")",
                   "a test crashed")

    def test_sigterm_before_the_tests_stays_infrastructure(self):
        self.assertEqual(ui_tests.scan(RUNNER_TERMINATED)[0], [])
        self.assertEqual(ui_tests.decide(65, RUNNER_TERMINATED)[0], "retry")


class SelectionTests(unittest.TestCase):
    def test_no_repeat_when_every_named_test_passed(self):
        log = "Test Case '-[AlbumistUITests.AlbumistFlowUITests test1_FullFlow]' passed (12.0 seconds).\n"
        self.assertIsNone(ui_tests.retry_arguments(["AlbumistFlowUITests/test1_FullFlow"], [], log))
        contrast = "AccessibilityUITests/test5_IncreasedContrastAndReducedTransparency"
        self.assertIsNone(ui_tests.retry_arguments([contrast], [contrast], ""))

    def test_repeat_of_a_named_test_that_did_not_pass(self):
        self.assertEqual(ui_tests.retry_arguments(["AlbumistFlowUITests/test1_FullFlow"], [], AX_TIMEOUT),
                         ["-only-testing:AlbumistUITests/AlbumistFlowUITests/test1_FullFlow"])

    def test_retry_skips_the_tests_that_passed(self):
        arguments = ui_tests.retry_arguments(
            ["AccessibilityUITests"], ["AccessibilityUITests/test5_IncreasedContrastAndReducedTransparency"], RESTART)
        self.assertEqual(arguments, [
            "-only-testing:AlbumistUITests/AccessibilityUITests",
            "-skip-testing:AlbumistUITests/AccessibilityUITests/test5_IncreasedContrastAndReducedTransparency",
            "-skip-testing:AlbumistUITests/AccessibilityUITests/test2_EnglishMainScreens",
            "-skip-testing:AlbumistUITests/AccessibilityUITests/test3_LargestTextDarkModeReduceMotion",
            "-skip-testing:AlbumistUITests/AccessibilityUITests/test4_Landscape",
        ])

    def test_class_and_skip_only_selections_always_start_the_repeat(self):
        # The log cannot tell whether a class holds tests that never started: the repeat runs
        # with the passed tests skipped, and if none is left it runs no test and fails.
        log = "".join(f"Test Case '-[AlbumistUITests.AccessibilityUITests test{i}]' passed (1.0 seconds).\n" for i in (1, 2))
        self.assertEqual(ui_tests.retry_arguments(["AccessibilityUITests"], [], log), [
            "-only-testing:AlbumistUITests/AccessibilityUITests",
            "-skip-testing:AlbumistUITests/AccessibilityUITests/test1",
            "-skip-testing:AlbumistUITests/AccessibilityUITests/test2"])
        self.assertEqual(ui_tests.retry_arguments([], ["AlbumistFlowUITests/test1_FullFlow"], log)[0],
                         "-skip-testing:AlbumistUITests/AlbumistFlowUITests/test1_FullFlow")
        self.assertEqual(ui_tests.decide(0, "** TEST SUCCEEDED **\n")[0], "fail")

    def test_retry_of_a_runner_that_never_started_repeats_everything(self):
        self.assertEqual(ui_tests.retry_arguments([], ["AccessibilityUITests", "AlbumistFlowUITests/test1_FullFlow"], AX_TIMEOUT),
                         ["-skip-testing:AlbumistUITests/AccessibilityUITests",
                          "-skip-testing:AlbumistUITests/AlbumistFlowUITests/test1_FullFlow"])

    def test_finished_tests(self):
        self.assertEqual(ui_tests.finished_tests(RESTART), {
            "AccessibilityUITests/test2_EnglishMainScreens": "passed",
            "AccessibilityUITests/test3_LargestTextDarkModeReduceMotion": "passed",
            "AccessibilityUITests/test4_Landscape": "passed",
        })

    def run_with_passes(self, logs, reset_ok=True, deadline=0, contrast_only=None, calls=None):
        """command_run with faked passes (status 65 unless the log says otherwise). `calls`, a
        list, gets ("pass", label, selection) and ("reset", increase_contrast) in order."""
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        queue = list(logs)
        calls = [] if calls is None else calls

        def fake_reset(udid, reduce_motion, increase_contrast):
            calls.append(("reset", increase_contrast))
            return reset_ok

        def fake_pass(args, label, chosen, build):
            calls.append(("pass", label, chosen))
            text = queue.pop(0)
            return (0 if "** TEST SUCCEEDED **" in text else 65), text, "none.xcresult", 0.0, False
        fakes = {"run_pass": fake_pass, "crash_reports": lambda since: [], "other_crash_reports": lambda since: [],
                 "sh": lambda *a, **k: (0, "/Users/runner"), "read_bundle": lambda path: [],
                 "reset": fake_reset, "swiftui_warnings": lambda path: 0, "boot_retries": lambda out: [],
                 "write_flaky": lambda args, record: None,
                 # The hang and checker gates have their own tests (test_quality_gates.py); the
                 # faked passes run no app, so a checker in fail mode would find no launch.
                 "quality_gates": lambda *a, **k: False}
        saved = {k: getattr(ui_tests, k) for k in fakes}
        for k, v in fakes.items():
            setattr(ui_tests, k, v)
        try:
            args = argparse.Namespace(
                out=folder.name, only=[], skip=[], increase_contrast=False, reduce_motion=False, video=None,
                a11y_summary=False, name="device", udid="X", deadline=deadline, contrast_only=contrast_only or [])
            with contextlib.redirect_stdout(io.StringIO()) as log:
                code = ui_tests.command_run(args)
        finally:
            for k, v in saved.items():
                setattr(ui_tests, k, v)
        marker = os.path.join(folder.name, ui_tests.NO_TEST_RESULT)
        return code, os.path.exists(marker), log.getvalue()

    def test_a_simulator_lost_in_every_pass_is_no_result(self):
        # Both passes lost the simulator before any test started: exit 75 and the marker.
        code, marker, log = self.run_with_passes([AX_TIMEOUT, SERVICE_INTERRUPTED])
        self.assertEqual((code, marker), (ui_tests.NO_TEST_EXIT, True))
        self.assertIn("No test result", log)
        self.assertIn("UI_RESULT device infra", log)
        # No repeat possible (the simulator did not come back): the same.
        self.assertEqual(self.run_with_passes([RUNNER_TERMINATED], reset_ok=False)[:2], (ui_tests.NO_TEST_EXIT, True))
        # The repeat failed in a test: red.
        self.assertEqual(self.run_with_passes([AX_TIMEOUT, FLOW_ASSERTION])[:2], (1, False))
        # A failure that is not the simulator's (here a compile error): red.
        code, marker, log = self.run_with_passes([COMPILE_ERROR])
        self.assertEqual((code, marker), (1, False))
        self.assertIn("UI_RESULT device fail", log)
        self.assertIn("UI_RESULT device pass", self.run_with_passes(["** TEST SUCCEEDED **\n" + PASSED_ONE])[2])

    def test_the_contrast_phase_runs_on_an_erased_simulator_with_increase_contrast(self):
        # 27.11. (four groups): accessibility runs tests 1-4, then test5 after an erase with
        # Increase Contrast on (its own job "contrast" before).
        test5 = "AccessibilityUITests/test5_IncreasedContrastAndReducedTransparency"
        green = "** TEST SUCCEEDED **\n" + PASSED_ONE
        calls = []
        code, marker, log = self.run_with_passes([green, green], contrast_only=[test5], calls=calls)
        self.assertEqual((code, marker), (0, False), log)
        self.assertEqual(calls, [("pass", "first", []), ("reset", True),
                                 ("pass", "contrast", [f"-only-testing:AlbumistUITests/{test5}"])])
        self.assertIn("UI_RESULT device pass", log)
        # A failed test in either phase: red; the other phase still runs.
        calls = []
        code, marker, log = self.run_with_passes([FLOW_ASSERTION, green], contrast_only=[test5], calls=calls)
        self.assertEqual((code, marker, len(calls)), (1, False, 3))
        self.assertIn("UI_RESULT device fail", log)
        code, marker, log = self.run_with_passes([green, FLOW_ASSERTION], contrast_only=[test5])
        self.assertEqual((code, marker), (1, False))
        self.assertIn("UI_VERDICT device contrast: fail", log)
        # The contrast phase lost the simulator in both passes: no result, never green; its
        # repeat erases again with Increase Contrast on.
        calls = []
        code, marker, log = self.run_with_passes([green, AX_TIMEOUT, AX_TIMEOUT], contrast_only=[test5], calls=calls)
        self.assertEqual((code, marker), (ui_tests.NO_TEST_EXIT, True), log)
        self.assertEqual([c for c in calls if c[0] == "reset"], [("reset", True), ("reset", True)])
        self.assertEqual(calls[-1][1], "contrast-retry")
        # ... but a red in the first phase stays red.
        self.assertEqual(self.run_with_passes([FLOW_ASSERTION, AX_TIMEOUT, AX_TIMEOUT], contrast_only=[test5])[:2],
                         (1, False))
        # The simulator did not come back after the erase: no result.
        code, marker, log = self.run_with_passes([green], reset_ok=False, contrast_only=[test5])
        self.assertEqual((code, marker), (ui_tests.NO_TEST_EXIT, True), log)
        self.assertIn("contrast phase not started", log)
        # Too little time left before the erase: not started, no result.
        code, marker, log = self.run_with_passes([green], deadline=time.time() + ui_tests.RETRY_BEFORE_RESET - 60,
                                                 contrast_only=[test5])
        self.assertEqual((code, marker), (ui_tests.NO_TEST_EXIT, True), log)
        self.assertIn("min left before the job's deadline", log)
        # Without --contrast-only nothing is erased between passes.
        calls = []
        self.run_with_passes([green], calls=calls)
        self.assertEqual(calls, [("pass", "first", [])])

    def test_a_contrast_phase_whose_erase_ate_the_time_does_not_start(self):
        # Blind review 27.11.: after the erase the phase needs RETRY_AFTER_RESET like a repeat,
        # or test5 would be cut off by the deadline (a false red); and a phase that never
        # started is no repeat in the flaky record.
        args = argparse.Namespace(name="accessibility", udid="X", reduce_motion=True,
                                  deadline=time.time() + ui_tests.RETRY_BEFORE_RESET + 600)

        def slow_reset(udid, reduce_motion, increase_contrast):
            args.deadline = time.time() + ui_tests.RETRY_AFTER_RESET - 60
            return True
        saved = ui_tests.reset, ui_tests.run_phase
        ui_tests.reset = slow_reset
        ui_tests.run_phase = lambda *a, **k: self.fail("the phase must not run")
        try:
            with contextlib.redirect_stdout(io.StringIO()) as log:
                test5 = "AccessibilityUITests/test5_IncreasedContrastAndReducedTransparency"
                phase = ui_tests.contrast_phase(args, [test5])
        finally:
            ui_tests.reset, ui_tests.run_phase = saved
        self.assertEqual((phase["failed"], phase["infra_only"]), (True, True))
        self.assertEqual(phase["record"], {"retries": [], "flaky": []})
        self.assertIn("the erase took until", log.getvalue())

    def test_a_late_launch_is_repeated_once_and_a_late_repeat_is_red(self):
        # Rule of 26.11.: one repeat; late again is a real finding, never "no result".
        code, marker, log = self.run_with_passes([LATE_LAUNCH, LATE_LAUNCH])
        self.assertEqual((code, marker), (1, False), log)
        self.assertIn("the repeat after a late launch was not green either", log)
        self.assertIn("UI_RESULT device fail", log)
        # The repeat passed: green, with the repeat counted.
        code, marker, log = self.run_with_passes([LATE_LAUNCH, "** TEST SUCCEEDED **\n" + PASSED_ONE])
        self.assertEqual((code, marker), (0, False), log)

    def test_a_runner_that_hangs_again_on_the_repeat_is_red(self):
        # Second review of PR #40: one counted repeat; a second hang is a finding, never "no result".
        hung = DecideTests.RUNNER_HUNG
        code, marker, log = self.run_with_passes([hung, hung])
        self.assertEqual((code, marker), (1, False), log)
        self.assertIn("the repeat after a runner that hung before its first test was not green either", log)
        self.assertIn("UI_RESULT device fail", log)
        code, marker, log = self.run_with_passes([hung, "** TEST SUCCEEDED **\n" + PASSED_ONE])
        self.assertEqual((code, marker), (0, False), log)
        self.assertIn("test runner hung before the tests", log)
        # Xcode 27.2's wording of the same hang (Z539).
        stalled = DecideTests.RUNNER_STALLED
        code, marker, log = self.run_with_passes([stalled, stalled])
        self.assertEqual((code, marker), (1, False), log)
        self.assertIn("the repeat after a runner that hung before its first test was not green either", log)
        self.assertEqual(self.run_with_passes([stalled, "** TEST SUCCEEDED **\n" + PASSED_ONE])[:2], (0, False))

    def test_an_app_xctest_lost_although_it_came_up_is_repeated_once_and_a_red_repeat_is_red(self):
        # Z4 (27.11.): one repeat on a fresh simulator, counted; the same again is red.
        code, marker, log = self.run_with_passes([LOST_UP, LOST_UP])
        self.assertEqual((code, marker), (1, False), log)
        self.assertIn("the repeat after an app XCTest lost although it came up was not green either", log)
        self.assertIn("UI_RESULT device fail", log)
        code, marker, log = self.run_with_passes([LOST_UP, "** TEST SUCCEEDED **\n" + PASSED_ONE])
        self.assertEqual((code, marker), (0, False), log)
        self.assertIn("app up, XCTest lost it:", log)

    def test_a_group_whose_every_test_skipped_itself_is_red(self):
        # G5-08: never green, also not as "no result": the selection tested nothing.
        code, marker, log = self.run_with_passes([SKIPPED_ONLY])
        self.assertEqual((code, marker), (1, False))
        self.assertIn("UI_VERDICT device first: fail (no test passed", log)
        self.assertIn("UI_RESULT device fail", log)
        # The first pass lost the simulator before any test, the repeat only skipped: red.
        self.assertEqual(self.run_with_passes([AX_TIMEOUT, SKIPPED_ONLY])[:2], (1, False))
        # The first pass passed a test and then lost the simulator; the repeat ran only the
        # tests that skip themselves: the group passed a test, so green.
        code, marker, log = self.run_with_passes([PASSED_ONE + SERVICE_INTERRUPTED, SKIPPED_ONLY])
        self.assertEqual((code, marker), (0, False), log)
        self.assertIn("UI_RESULT device pass", log)

    def test_a_testmanagerd_crash_is_repeated_and_no_red_on_its_own(self):
        verdict, reasons = ui_tests.decide(65, TESTMANAGERD_CRASH, bundle=TESTMANAGERD_BUNDLE)
        self.assertEqual((verdict, reasons[0]), ("retry", "XCTest daemon testmanagerd crashed"))
        # The repeat runs test6 and the test the restart left unfinished.
        self.assertEqual(ui_tests.retry_arguments(["AlbumistFlowUITests", "AlbumistLockedUITests"], [], TESTMANAGERD_CRASH),
                         ["-only-testing:AlbumistUITests/AlbumistFlowUITests", "-only-testing:AlbumistUITests/AlbumistLockedUITests",
                          "-skip-testing:AlbumistUITests/AlbumistFlowUITests/test5_Earlier"])
        # The app was lost in the same test, without an app crash report: still repeated, but named.
        self.assertIn("app lost + daemon crash in AlbumistFlowUITests/test6_AnalysisKeepsGoingThroughBackgroundAndTabs "
                      "(no app crash report)", reasons)
        # Crashed again in the same test: red (likely app-caused); the repeat lost the simulator
        # alone: no result; the repeat fails in a test: red; passes: green.
        code, marker, log = self.run_with_passes([TESTMANAGERD_CRASH, TESTMANAGERD_CRASH])
        self.assertEqual((code, marker), (1, False))
        self.assertIn("testmanagerd crashed again in the same test", log)
        self.assertEqual(self.run_with_passes([TESTMANAGERD_CRASH, AX_TIMEOUT])[:2], (ui_tests.NO_TEST_EXIT, True))
        self.assertEqual(self.run_with_passes([TESTMANAGERD_CRASH, FLOW_ASSERTION])[:2], (1, False))
        self.assertEqual(self.run_with_passes([TESTMANAGERD_CRASH, "** TEST SUCCEEDED **\n" + PASSED_ONE])[:2], (0, False))

    def stress_step(self, elapsed, photos=10000, minutes=15):
        import subprocess
        import test_workflows as workflows
        text = workflows.read(os.path.join(workflows.ROOT, ".github", "workflows", "ui-stress.yml"))
        step = next(run for name, _, run in workflows.job_steps(text, "stress") if name == "Stress run")
        # Exercise the actual limit, invocation and verdict without starting the background processes.
        limit = step[step.index("limit=$(("):step.index("\n( sleep")]
        check = step[step.index("WATCHDOG=$!") + len("WATCHDOG=$!"):step.index('kill "$WATCHDOG"')]
        script = """
started=1000
LOG=first.log
date() { echo "$end"; }
python3() { echo "$@" > arguments; echo "UI_RESULT stress pass"; }
""" + limit + "\n" + check + '\ncat arguments\nexit "$status"\n'
        with tempfile.TemporaryDirectory() as folder:
            with open(os.path.join(folder, "first.log"), "w", encoding="utf-8") as log:
                log.write("Test Case '-[AlbumistUITests.DeviceConditionUITests test12_StressManyPhotosICloudOnlyOffline]' passed (1689 s).\n")
            return subprocess.run(["bash", "-c", script], cwd=folder, capture_output=True, text=True,
                                  env=dict(os.environ, STRESS_PHOTOS=str(photos), STRESS_MINUTES=str(minutes), end=str(1000 + elapsed)))

    def test_stress_deadline_reaches_the_retry(self):
        step = self.stress_step(47 * 60)
        self.assertEqual(step.returncode, 0, step.stderr)
        match = re.search(r"--deadline (\d+)", step.stdout)
        deadline = int(match[1]) if match else 0
        crash = TESTMANAGERD_CRASH.replace("AlbumistFlowUITests test6_AnalysisKeepsGoingThroughBackgroundAndTabs",
                                          "DeviceConditionUITests test12_StressManyPhotosICloudOnlyOffline")
        calls = []
        with mock.patch.object(time, "time", return_value=1000 + 47 * 60):
            code, _, log = self.run_with_passes([crash, "** TEST SUCCEEDED **\n" + PASSED_ONE], deadline=deadline, calls=calls)
        self.assertEqual(code, ui_tests.NO_TEST_EXIT, log)
        self.assertIn("retry skipped", log)
        self.assertEqual(len(calls), 1)
        self.assertEqual(deadline, 1000 + 48 * 60)

    def test_a_late_stress_pass_cannot_turn_green(self):
        import ui_evidence
        for photos, minutes, limit in ((10000, 15, 48), (50000, 45, 130), (60000, 45, 130)):
            with self.subTest(photos=photos):
                self.assertEqual(self.stress_step(limit * 60 - 1, photos, minutes).returncode, 0)
                late = self.stress_step(limit * 60, photos, minutes)
                self.assertEqual(late.returncode, 1, late.stdout)
                self.assertTrue(ui_evidence.red_in_log(late.stdout, "stress"))

    def test_a_pass_past_the_deadline_is_stopped_and_red(self):
        import subprocess
        import time
        process = subprocess.Popen(["sleep", "30"])
        started = time.time()
        status, hung = ui_tests.wait_until(process, time.time() + 1, grace=5)
        self.assertTrue(hung)
        self.assertNotEqual(status, 0)
        self.assertLess(time.time() - started, 10)
        quick = subprocess.Popen(["true"])
        self.assertEqual(ui_tests.wait_until(quick, time.time() + 30), (0, False))
        # SIGINT first, so xcodebuild can write its result bundle; a process that ends on it is
        # not waited for until SIGTERM.
        import sys
        import tempfile
        marker = os.path.join(tempfile.mkdtemp(), "sigint")
        polite = subprocess.Popen([sys.executable, "-c",
                                   "import signal, sys, time\n"
                                   f"def stop(*_):\n    open({marker!r}, 'w').close(); sys.exit(0)\n"
                                   "signal.signal(signal.SIGINT, stop)\nprint('ready', flush=True)\ntime.sleep(30)"],
                                  stdout=subprocess.PIPE)
        polite.stdout.readline()
        started = time.time()
        status, hung = ui_tests.wait_until(polite, time.time() + 0.5, grace=20)
        self.assertEqual((status, hung), (1, True), "stopped at the deadline is never green")
        self.assertTrue(os.path.exists(marker), "SIGINT came first")
        self.assertLess(time.time() - started, 10)
        os.remove(marker)
        # The lines run_pass writes: with a test still running a hang, a finding, never repeated;
        # with none running the time ran out (infrastructure).
        log = ("Test Case '-[AlbumistUITests.A t1]' started.\nTest Case '-[AlbumistUITests.A t1]' passed (1.0 seconds).\n"
               "Test Case '-[AlbumistUITests.A t2]' started.\n")
        self.assertEqual(ui_tests.running_test(log), "A/t2")
        self.assertIsNone(ui_tests.running_test(log + "Test Case '-[AlbumistUITests.A t2]' failed (9.0 seconds).\n"))
        verdict, reasons = ui_tests.decide(1, log + "UI_HANG pass first: A/t2 still running at the job's deadline; "
                                                    "xcodebuild stopped\n")
        self.assertEqual(verdict, "fail")
        self.assertIn("hang: the pass did not end before the job's deadline", reasons)
        idle = log.rsplit("Test Case", 1)[0] + "UI_DEADLINE pass first stopped at the job's deadline with no test running\n"
        self.assertEqual(ui_tests.decide(1, idle), ("retry", ["pass stopped at the job's deadline with no test running"]))
        # No repeat this close to the deadline: no result rather than a repeat cut off as a hang.
        code, marker, out = self.run_with_passes([idle], deadline=time.time() + 20 * 60)
        self.assertEqual((code, marker), (ui_tests.NO_TEST_EXIT, True))
        self.assertIn("UI_VERDICT retry skipped", out)
        self.assertEqual(self.run_with_passes([idle, "** TEST SUCCEEDED **\n" + PASSED_ONE],
                                              deadline=time.time() + 60 * 60)[:2], (0, False))

    def test_failures_are_echoed_while_the_pass_runs(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        path = os.path.join(folder.name, "log.txt")
        with open(path, "w", encoding="utf-8") as log:
            log.write("Test Case '-[AlbumistUITests.A t]' started.\n/x.swift:3: error: -[AlbumistUITests.A t] : XCTAssertTrue failed\n"
                      "Test Case '-[AlbumistUITests.A t]' failed (1.0 seconds).\nPREVIEW_JPEG x: error: -[\nTest Case '-[Sort")
        watcher = ui_tests.HostGrants("U", path, grant=lambda: None)
        with contextlib.redirect_stdout(io.StringIO()) as out:
            watcher.check()
        lines = out.getvalue().splitlines()
        self.assertEqual(lines, ["UI_LIVE /x.swift:3: error: -[AlbumistUITests.A t] : XCTAssertTrue failed",
                                 "UI_LIVE Test Case '-[AlbumistUITests.A t]' failed (1.0 seconds)."])

    def test_a_failure_in_the_last_seconds_is_echoed_once_at_the_stop(self):
        # Ü5 (2.12.2026): the watcher looks every 2 s; a failure written after its last look was only in the pass's
        # report, never live, so a cancel right after the pass did not see it. stop() looks once more: what came after
        # the last look, the last line too when xcodebuild left it without a line end; nothing twice, no request answered.
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        path = os.path.join(folder.name, "log.txt")
        with open(path, "w", encoding="utf-8") as log:
            log.write("Test Case '-[AlbumistUITests.A t]' started.\n/x.swift:3: error: -[AlbumistUITests.A t] : first\n")
        granted = []
        watcher = ui_tests.HostGrants("U", path, interval=3600, grant=lambda: granted.append(1))
        with contextlib.redirect_stdout(io.StringIO()) as out:
            watcher.start()
            watcher.check()  # the watcher's last look during the pass
            with open(path, "a", encoding="utf-8") as log:
                log.write("/x.swift:9: error: -[AlbumistUITests.A t] : last\nUI_HOST_GRANT_PHOTOS\n"
                          "Test Case '-[AlbumistUITests.A t]' failed (1.0 seconds).")
            watcher.stop()
        self.assertFalse(watcher.is_alive())
        self.assertEqual(out.getvalue().splitlines(), ["UI_LIVE /x.swift:3: error: -[AlbumistUITests.A t] : first",
                                                       "UI_LIVE /x.swift:9: error: -[AlbumistUITests.A t] : last",
                                                       "UI_LIVE Test Case '-[AlbumistUITests.A t]' failed (1.0 seconds)."])
        self.assertEqual(granted, [])

    def test_a_testmanagerd_crash_does_not_hide_a_real_failure(self):
        other = ("Test Case '-[AlbumistUITests.AlbumistFlowUITests test5_Earlier]' started.\n"
                 "/x/AlbumistFlowUITests.swift:12: error: -[AlbumistUITests.AlbumistFlowUITests test5_Earlier] : "
                 "XCTAssertTrue failed\n"
                 "Test Case '-[AlbumistUITests.AlbumistFlowUITests test5_Earlier]' failed (3.0 seconds).\n")
        verdict, reasons = ui_tests.decide(65, other + TESTMANAGERD_CRASH.split("\n", 1)[1])
        self.assertEqual(verdict, "fail")
        self.assertIn("a test failed", reasons)
        # An app crash report is the app's side, also with the daemon crash.
        self.assertEqual(ui_tests.decide(65, TESTMANAGERD_CRASH, ["/r/Albumist-2026-11-18-015619.ips"])[0], "fail")
        # A bundle finding other than the lost connection still counts.
        self.assertEqual(ui_tests.decide(65, TESTMANAGERD_CRASH, bundle=["result bundle: XCTAssertEqual failed"])[0], "fail")

    def test_space_separated_matrix_values(self):
        parsed = []

        def fake_run(a):
            parsed.append((a.only, a.skip))
            return 0
        original = ui_tests.command_run
        ui_tests.command_run = fake_run
        try:
            ui_tests.main(["run", "--udid", "X", "--name", "n", "--only", "A B/c", "--skip", "", "--skip", "D"])
        finally:
            ui_tests.command_run = original
        self.assertEqual(parsed, [(["A", "B/c"], ["D"])])

    def test_restart_context_shows_the_lines_before_the_restart(self):
        context = ui_tests.restart_context(RESTART, before=2)
        self.assertEqual(len(context), 3)
        self.assertIn("Wait for app.albumist.ios to idle", context[1])
        self.assertTrue(context[2].startswith("5:Restarting after"))


class FlakyTests(unittest.TestCase):
    """Every repeat and every test that passed only on it is recorded; nothing is repeated silently."""

    RETRY_LOG = ("Test Case '-[AlbumistUITests.AccessibilityUITests test1_OnboardingAtLargestTextInDarkMode]' passed (300.0 seconds).\n"
                 "Test Case '-[AlbumistUITests.AccessibilityUITests test2_EnglishMainScreens]' failed (12.0 seconds).\n")

    def test_no_repeat_no_record(self):
        record = ui_tests.flaky_record("flow-full", RESTART, [], None, None)
        self.assertEqual((record["retries"], record["flaky"]), ([], []))
        self.assertEqual(ui_tests.flaky_lines(record), [])

    def test_tests_that_passed_only_on_the_repeat(self):
        record = ui_tests.flaky_record("accessibility", RESTART, ["simulator not booted"], self.RETRY_LOG, "fail")
        self.assertEqual(record["retries"], [{"reasons": ["simulator not booted"], "result": "fail"}])
        self.assertEqual(record["flaky"], [{"test": "AccessibilityUITests/test1_OnboardingAtLargestTextInDarkMode",
                                            "first": "not started", "reason": "simulator not booted"}])
        lines = ui_tests.flaky_lines(record)
        self.assertEqual(lines[0], "FLAKY_RETRY accessibility fail (simulator not booted)")
        self.assertTrue(lines[1].startswith("FLAKY AccessibilityUITests/test1_OnboardingAtLargestTextInDarkMode simulator not booted"))

    def test_a_repeat_that_could_not_start_is_recorded(self):
        record = ui_tests.flaky_record("flow-other", AX_TIMEOUT, ["AX loaded notification timed out"], None,
                                       "not started (simulator did not come back)")
        self.assertEqual(len(record["retries"]), 1)
        self.assertEqual(record["flaky"], [])

    def test_boot_retries_are_recorded(self):
        record = ui_tests.flaky_record("flow-full", "", [], None, None, ["bootstatus failed (attempt 1 of 3)"])
        self.assertEqual(ui_tests.flaky_lines(record), ["FLAKY_BOOT flow-full bootstatus failed (attempt 1 of 3)"])

    def test_retries_inside_a_test_are_counted(self):
        # DeviceConditionUITests test07 (claude/test-speed) prints this when it tries a second album.
        line = ("UI_FLAKY_RETRY DeviceConditionUITests.test07_InterruptedPlanContinueAndUndo slow plan for Trip was done "
                "before the app was closed (31 s after the tap), retried with a second album\n")
        log = "Test Case '-[AlbumistUITests.DeviceConditionUITests test07_InterruptedPlanContinueAndUndo]' started.\n" + line
        record = ui_tests.flaky_record("device", log + line, [], None, None)  # printed twice: counted once
        self.assertEqual(record["flaky"], [{"test": "DeviceConditionUITests.test07_InterruptedPlanContinueAndUndo",
                                            "first": ui_tests.INSIDE, "reason": line.split(" ", 2)[2].strip()}])
        self.assertEqual(record["retries"], [])
        self.assertEqual(ui_tests.flaky_lines(record), [
            "FLAKY DeviceConditionUITests.test07_InterruptedPlanContinueAndUndo " + line.split(" ", 2)[2].strip()
            + " (retried inside the test)"])
        markdown, lines = ui_tests.flaky_summary([record])
        self.assertIn("0 test(s) passed only on the repeat, 1 retry(ies) inside a test", markdown)
        self.assertIn("| device | flaky | DeviceConditionUITests.test07_InterruptedPlanContinueAndUndo | retried inside the test |",
                      markdown)
        # flaky-device.json and the warning that the TestFlight gate repeats for a reused green.
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        args = argparse.Namespace(out=folder.name, name="device")
        with contextlib.redirect_stdout(io.StringIO()) as printed:
            ui_tests.write_flaky(args, record)
        with open(os.path.join(folder.name, "flaky-device.json"), encoding="utf-8") as f:
            self.assertEqual(json.load(f)["flaky"], record["flaky"])
        self.assertIn("::warning title=UI device flaky::1 retry(ies) inside a test: DeviceConditionUITests.test07", printed.getvalue())

    def test_run_summary_counts_every_group(self):
        records = [ui_tests.flaky_record("accessibility", RESTART, ["simulator not booted"], self.RETRY_LOG, "fail"),
                   ui_tests.flaky_record("flow-full", RESTART, [], None, None, ["bootstatus failed (attempt 1 of 3)"]),
                   ui_tests.flaky_record("flow-other", "", [], None, None)]
        markdown, lines = ui_tests.flaky_summary(records)
        self.assertIn("1 repeat(s) after a simulator failure, 1 test(s) passed only on the repeat, 0 retry(ies) inside a test, "
                      "1 failed boot attempt(s), "
                      "over 3 pass record(s)", markdown)
        self.assertIn("| accessibility | flaky | AccessibilityUITests/test1_OnboardingAtLargestTextInDarkMode | not started |", markdown)
        self.assertEqual(len(lines), 3)

    def test_summary_command_reads_the_records(self):
        import json
        import tempfile
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "flaky-accessibility.json")
            with open(path, "w") as f:
                json.dump(ui_tests.flaky_record("accessibility", RESTART, ["simulator not booted"], self.RETRY_LOG, "pass"), f)
            self.assertEqual(ui_tests.main(["flaky-summary", path, os.path.join(folder, "missing.json")]), 0)


class SweepStrictTests(unittest.TestCase):
    """G5-10 (review of 18.11.2026): the tap-through sweep (AlbumistFlowUITests test3) checked rows
    strictly only in "Vorschläge"; on "Übersicht", "Mediathek", "Alben" and every screen one level
    down a row that did nothing was only a UI_SWEEP_NOOP line in the log. Every list it walks is
    strict now: each NOOP line is followed by a failure, or by `return 0`, which check() fails."""

    ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")

    def swift(self):
        with open(os.path.join(self.ROOT, "App", "AlbumistUITests", "AlbumistFlowUITests.swift"), encoding="utf-8") as f:
            return f.read()

    @staticmethod
    def lenient(source: str) -> list[int]:
        """Lines whose code (comments and string literals left out) names a `strict` switch."""
        code = ui_groups.strip_swift(source)
        return [i + 1 for i, line in enumerate(code.splitlines()) if re.search(r"\bstrict\b", line)]

    def test_no_list_is_walked_leniently(self):
        self.assertEqual(self.lenient("// strict in every list\nlet s = \"strict\"\n"), [])
        self.assertEqual(self.lenient("func sweep(depth: Int, strict: Bool = false) {}\n"), [1])
        self.assertEqual(self.lenient(self.swift()), [])

    def test_every_dead_row_fails_the_test(self):
        lines = self.swift().splitlines()
        noops = [i for i, line in enumerate(lines) if "UI_SWEEP_NOOP" in line and "print(" in line]
        self.assertGreaterEqual(len(noops), 4)  # the sweep's rows, and the search's three
        for i in noops:
            with self.subTest(line=i + 1, text=lines[i].strip()[:80]):
                self.assertRegex(lines[i + 1], r"^\s*(XCTFail\(|XCTAssert\w*\(|return 0\s*$)")
        # A screen whose sweep reached nothing (the search's `return 0`) fails in check().
        self.assertRegex(self.swift(), r"if reached == 0 \{ XCTFail\(")


class SweepSkipTests(unittest.TestCase):
    """Rows the tap-through sweep (UI test 3) leaves out appear in the run's UI summary (review 16.11.)."""

    LOG = ("Test Case '-[AlbumistUITests.AlbumistFlowUITests test3_TapThroughEveryScreen]' started.\n"
           "UI_SWEEP_OK Vorschläge › Reisen 2024 → Reisen 2024\n"
           "UI_SWEEP_SKIP Vorschläge › Länder und Orte (section header or footer text)\n"
           "UI_SWEEP_SKIP Vorschläge row 7 (no label, no text)\n"
           "UI_SWEEP_SKIP Mediathek › Alles rückgängig machen (changes the library)\n"
           "UI_SWEEP_SKIP Vorschläge › Länder und Orte (section header or footer text)\n"
           "UI_SWEEP_SKIP Suchen › Strand › photo (not hittable)\n"
           "/x/AlbumistFlowUITests.swift:9: error: -[AlbumistUITests.AlbumistFlowUITests test3] : UI_SWEEP_SKIP quoted (x)\n")

    def test_skip_lines_are_collected_once_each(self):
        self.assertEqual(ui_tests.sweep_skips(self.LOG), [
            {"where": "Vorschläge › Länder und Orte", "why": "section header or footer text"},
            {"where": "Vorschläge row 7", "why": "no label, no text"},
            {"where": "Mediathek › Alles rückgängig machen", "why": "changes the library"},
            {"where": "Suchen › Strand › photo", "why": "not hittable"},
        ])

    def test_a_label_with_brackets_keeps_its_reason(self):
        skips = ui_tests.sweep_skips("UI_SWEEP_SKIP Alben › Urlaub (Italien) 2024 (section header or footer text)\n")
        self.assertEqual(skips, [{"where": "Alben › Urlaub (Italien) 2024", "why": "section header or footer text"}])

    def test_run_summary_lists_the_skipped_rows(self):
        record = ui_tests.flaky_record("flow-other", self.LOG, [], None, None)
        record["sweep_skips"] = ui_tests.sweep_skips(self.LOG) + [{"where": "Alben › A | B", "why": "section header or footer text"}]
        markdown, lines = ui_tests.flaky_summary([record, ui_tests.flaky_record("flow-full", "", [], None, None)])
        self.assertEqual(lines, [])
        self.assertIn("### UI test 3: rows the tap-through sweep did not tap", markdown)
        self.assertIn("5 row(s) left out", markdown)
        self.assertIn("| flow-other | Vorschläge › Länder und Orte | section header or footer text |", markdown)
        self.assertIn("| flow-other | Alben › A \\| B |", markdown)

    def test_no_section_without_skips(self):
        markdown, _ = ui_tests.flaky_summary([ui_tests.flaky_record("flow-full", "", [], None, None)])
        self.assertNotIn("tap-through sweep", markdown)

    def test_the_group_job_summary_shows_skips_even_without_repeats(self):
        import json
        import tempfile
        from types import SimpleNamespace
        with tempfile.TemporaryDirectory() as folder:
            summary = os.path.join(folder, "summary.md")
            record = ui_tests.flaky_record("flow-other", self.LOG, [], None, None)
            record["sweep_skips"] = ui_tests.sweep_skips(self.LOG)
            saved = os.environ.get("GITHUB_STEP_SUMMARY")
            os.environ["GITHUB_STEP_SUMMARY"] = summary
            try:
                with contextlib.redirect_stdout(io.StringIO()):
                    ui_tests.write_flaky(SimpleNamespace(out=folder, name="flow-other"), record)
            finally:
                if saved is None:
                    os.environ.pop("GITHUB_STEP_SUMMARY")
                else:
                    os.environ["GITHUB_STEP_SUMMARY"] = saved
            with open(summary, encoding="utf-8") as f:
                self.assertIn("Vorschläge › Länder und Orte", f.read())
            with open(os.path.join(folder, "flaky-flow-other.json"), encoding="utf-8") as f:
                self.assertEqual(len(json.load(f)["sweep_skips"]), 4)

    def test_summary_command_prints_the_skips_of_every_group(self):
        import json
        import tempfile
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "flaky-flow-other.json")
            record = ui_tests.flaky_record("flow-other", self.LOG, [], None, None)
            record["sweep_skips"] = ui_tests.sweep_skips(self.LOG)
            with open(path, "w", encoding="utf-8") as f:
                json.dump(record, f)
            out, err = io.StringIO(), io.StringIO()
            with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
                self.assertEqual(ui_tests.main(["flaky-summary", path]), 0)
            self.assertIn("| flow-other | Vorschläge row 7 | no label, no text |", out.getvalue())
            self.assertIn("::notice title=UI sweep::4 row(s)", err.getvalue())


class WatchdogTests(unittest.TestCase):
    """The watchdog stops a pass only before its first test, and only for a simulator that left "Booted"."""

    STARTED_LOG = "Test Case '-[AlbumistUITests.AccessibilityUITests test1_OnboardingAtLargestTextInDarkMode]' started.\n"
    STOPPED = ("2026-11-16 15:24:03.524929+0000 AlbumistUITests-Runner[6264:25895] [Default] Running tests...\n"
               "UI_WATCHDOG simulator 900A5BAA-B5B5-4706-B7C3-D0C89A4F6B80 left Booted (state Shutdown) before the first test; "
               "pass stopped\n")

    def test_stops_only_after_two_checks_without_booted(self):
        self.assertFalse(ui_tests.watchdog_should_stop("", ["Booted", "Booted"]))
        self.assertFalse(ui_tests.watchdog_should_stop("", ["Shutdown"]))
        self.assertFalse(ui_tests.watchdog_should_stop("", ["Booted", "Shutdown"]))
        self.assertTrue(ui_tests.watchdog_should_stop("", ["Booted", "Shutdown", "Shutdown"]))
        self.assertTrue(ui_tests.watchdog_should_stop("", ["Shutting Down", "Shutdown"]))

    def test_unknown_state_never_stops(self):
        self.assertFalse(ui_tests.watchdog_should_stop("", ["", ""]))
        self.assertFalse(ui_tests.watchdog_should_stop("", ["Shutdown", ""]))

    def test_never_stops_once_a_test_started(self):
        self.assertFalse(ui_tests.watchdog_should_stop(self.STARTED_LOG, ["Shutdown", "Shutdown"]))

    def test_a_stopped_pass_is_repeated(self):
        self.assertEqual(ui_tests.decide(-15, self.STOPPED),
                         ("retry", ["simulator shut down before the tests (watchdog)"]))

    def test_a_quoted_watchdog_line_is_not_infrastructure(self):
        line = "AlbumistFlowUITests.swift:60: error: -[AlbumistUITests.AlbumistFlowUITests test1_FullFlow] : UI_WATCHDOG simulator X left Booted"
        self.assertEqual(ui_tests.is_infra(line), [])

    def test_a_stopped_pass_with_a_real_line_is_not_repeated(self):
        self.assertEqual(ui_tests.decide(-15, self.STOPPED + "A11Y_FAIL en overview | x\n")[0], "fail")

    def test_bundle_of_a_stopped_pass(self):
        self.assertEqual(ui_tests.watchdog_bundle(["result bundle not readable (no such file)"]), [])
        self.assertEqual(ui_tests.watchdog_bundle(["result bundle: Crash: Albumist (4242)"]), ["result bundle: Crash: Albumist (4242)"])
        verdict, _ = ui_tests.decide(-15, self.STOPPED, bundle=ui_tests.watchdog_bundle(["result bundle not readable (x)"]))
        self.assertEqual(verdict, "retry")

    def run_watchdog(self, log_text, states, start_test_at_check=None):
        """start_test_at_check: number of the device_state call (from 1) during which a test starts,
        i.e. its "started" line reaches the log while simctl is being asked."""
        import subprocess
        import tempfile
        with tempfile.NamedTemporaryFile("w", suffix=".txt", delete=False) as log:
            log.write(log_text)
        process = subprocess.Popen(["sleep", "30"])
        answers = iter(states)
        calls = [0]
        original = ui_tests.device_state

        def fake_state(udid):
            calls[0] += 1
            if calls[0] == start_test_at_check:
                with open(log.name, "a") as started:
                    started.write(self.STARTED_LOG)
            return next(answers, states[-1])
        ui_tests.device_state = fake_state
        try:
            dog = ui_tests.Watchdog("U", log.name, process, interval=0.05)
            dog.start()
            dog.join(timeout=5)
            if dog.is_alive():
                dog.stop()
                dog.join(timeout=5)
            stopped = process.poll() is not None
        finally:
            ui_tests.device_state = original
            if process.poll() is None:
                process.kill()
            process.wait()
            os.remove(log.name)
        return dog.fired, stopped

    def test_watchdog_thread_stops_the_process(self):
        self.assertEqual(self.run_watchdog("", ["Booted", "Shutdown", "Shutdown"]), ("Shutdown", True))

    def test_watchdog_thread_leaves_a_started_pass_alone(self):
        self.assertEqual(self.run_watchdog(self.STARTED_LOG, ["Shutdown", "Shutdown"]), ("", False))

    def test_a_test_started_during_the_state_check_is_not_stopped(self):
        # Review 16.11. (probe.py): the log was read before device_state (up to 30 s), so a test
        # that started during the second check was still stopped. The log is read again first.
        self.assertEqual(self.run_watchdog("", ["Shutdown", "Shutdown"], start_test_at_check=2), ("", False))
        self.assertEqual(self.run_watchdog("", ["Booted", "Shutdown", "Shutdown"], start_test_at_check=3),
                         ("", False))


class GroupTests(unittest.TestCase):
    """The UI groups of ui.yml: every test runs in exactly one group (no test twice, none lost)."""

    ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")

    def workflow(self):
        return open(os.path.join(self.ROOT, ".github", "workflows", "ui.yml"), encoding="utf-8").read()

    def groups(self):
        """{group: {field: value}} of .github/ui-groups.json (ui.yml's matrix comes from it, see
        ui_groups.py), in order; booleans as GitHub hands them to the job ("true")."""
        with open(os.path.join(self.ROOT, ".github", "ui-groups.json"), encoding="utf-8") as f:
            listed = json.load(f)["groups"]
        return {g["group"]: {k: ("true" if v is True else v) for k, v in g.items() if v is not False and k != "group"}
                for g in listed}

    def ui_tests(self):
        """Every test method of the AlbumistUITests target, as "Class/test", read from the files on
        disk the same way ui_groups.py reads them (multi-line declarations, extensions, inherited
        tests)."""
        import glob
        import ui_groups
        contents = {}
        for path in sorted(glob.glob(os.path.join(self.ROOT, "App", "AlbumistUITests", "*.swift"))):
            with open(path, encoding="utf-8") as f:
                contents["App/AlbumistUITests/" + os.path.basename(path)] = f.read()
        return sorted(ui_groups.all_tests(ui_groups.ui_files(ui_groups.DictTree(contents))))

    @staticmethod
    def selected(test, only, skip):
        """Whether xcodebuild runs `test` with -only-testing `only` and -skip-testing `skip`."""
        def hits(entries):
            return any(test == e or test.startswith(e + "/") for e in entries)
        return (not only or hits(only)) and not hits(skip)

    def test_four_groups_large_library_and_the_slow_tests(self):
        groups = self.groups()
        # 27.11.: four groups of a pull request's run and CI's macOS job are the account's five
        # Macs; device-flows was split up. Since the evening contrast is its own group again,
        # since E30-121 (23.12.2026) started after the UI build on the Mac it frees (after_build, job ui-late).
        # 29.11. (S5): the walk of the accessibility group became image tests in CI's macOS job
        # (ScreenImageTests); Apple's audit is one short test in the contrast group.
        # A184 (E30-123, 23.12.2026): undo, the second group of the small gate (SmallGateGroupTests).
        self.assertEqual(set(groups), {"large-library", "device", "flow-other", "contrast", "flow-full", "undo", "slow-tests"})
        audit = "AccessibilityUITests/test6_MainScreensAuditedOnce"
        self.assertEqual(groups["contrast"]["only"], audit)
        self.assertNotIn("increase_contrast", groups["contrast"])
        self.assertNotIn("contrast_only", groups["contrast"])
        self.assertEqual((groups["contrast"]["device"], groups["contrast"]["reduce_motion"], groups["contrast"]["after_build"]),
                         ("se", "true", "true"))
        for name in ("device", "flow-other", "flow-full", "undo", "large-library", "slow-tests"):
            with self.subTest(group=name):
                self.assertEqual(groups[name]["device"], "pro")
                self.assertNotIn("reduce_motion", groups[name])
                self.assertNotIn("contrast_only", groups[name])
        # test1 first on its fresh simulator, then test1b on its library.
        self.assertEqual(groups["flow-full"]["only"].split()[:2],
                         ["AlbumistFlowUITests/test1_FullFlow", "AlbumistFlowUITests/test1b_AtlasLibrarySearch"])
        # 27.11. (speed first): the large library (26.8 min) and the tap-through sweep run before
        # uploads, at night and by hand only, in a group of their own that pull requests leave out.
        self.assertEqual(groups["large-library"]["device"], "pro")
        self.assertEqual(set(groups["large-library"]["only"].split()),
                         {"DeviceConditionUITests/test11_LargeLibrary", "AlbumistFlowUITests/test3_TapThroughSweep"})
        # A176 (22.12.2026): what left the full run of a pull request runs at night (test_speed.py) and before a build for
        # testers: no gate reads the night (second check of package 4, M4).
        self.assertEqual(set(groups["slow-tests"]["only"].split()), self.SLOW)

    def test_at_most_four_groups_at_a_time(self):
        # The account's five Macs: core-macos, the UI build and three groups, then contrast on the build's Mac (E30-121,
        # 23.12.2026). Three at a time too when TestFlight calls it (test_workflows.py ReleaseSmokeTests), else four.
        # From A100 to E30-32 (2.12.2026) the Mac queue could lower it under its cap.
        self.assertIn("\n      max-parallel: ${{ (inputs.release || (needs.plan.outputs.late_count != '' && "
                      "needs.plan.outputs.late_count != '0')) && 3 || 4 }}\n", self.workflow())
        with open(os.path.join(self.ROOT, ".github", "ui-groups.json"), encoding="utf-8") as f:
            listed = json.load(f)["groups"]
        on_pull_requests = [g["group"] for g in listed if g.get("pull_requests", True) is not False]
        at_once = [g for g in on_pull_requests if not next(x for x in listed if x["group"] == g).get("after_build")]
        # With the full gate undo waits for the first of the three longer groups (max-parallel 3): it is short, so the run
        # does not take longer (A184, 23.12.2026).
        self.assertEqual(at_once, ["flow-other", "device", "flow-full", "undo"])
        self.assertEqual([g for g in on_pull_requests if g not in at_once], ["contrast"])
        # The plan sends contrast to ui-late (after the UI build, one at a time, on the Mac it frees) when all groups of a
        # pull request's run start.
        import ui_evidence
        self.assertEqual(ui_evidence.MAC_GROUPS, 4)
        self.assertRegex(self.workflow(), r"\n  ui-late:\n(.*\n)*?    needs: \[plan, build\]\n")
        self.assertRegex(self.workflow(), r"\n      max-parallel: 1\n      matrix: \$\{\{ fromJSON\(needs\.plan\.outputs\.late_matrix\) \}\}\n")
        # The longest in a full run start first (TestFlight runs three at a time); a pull
        # request's run leaves large-library out.
        self.assertEqual(list(self.groups())[:3], ["large-library", "flow-other", "device"])
        # contrast, the shortest, last: in TestFlight (three at a time) it never holds back a long one.
        self.assertEqual(list(self.groups())[-1], "contrast")
        # ui-late shares ui's steps, whose deadline assumes 150 min (second review 27.11.).
        timeouts = re.findall(r"\n  ui(?:-late)?:\n(?:.*\n)*?    timeout-minutes: (\d+)\n", self.workflow())
        self.assertEqual(timeouts, ["150", "150"])

    def test_other_flows_skip_exactly_what_the_others_run(self):
        groups = self.groups()
        others = set()
        for name in ("large-library", "device", "flow-full", "undo", "contrast", "slow-tests"):
            others |= set(groups[name]["only"].split()) | set(groups[name].get("contrast_only", "").split())
        covered = {t for t in others if not any(t != o and t.startswith(o + "/") for o in others)}
        self.assertEqual(set(groups["flow-other"]["skip"].split()), covered)
        self.assertEqual(groups["flow-other"]["only"], "")

    # A184 (E30-123, Fuchs 23.12.2026): "der große Durchgang auf dem Mac, der auch Alben anlegt und rückgängig macht". By
    # name, so that none of them leaves the gate of his builds by a changed line in ui-groups.json.
    SMALL = {"AlbumistFlowUITests/test1_FullFlow", "AlbumistFlowUITests/test1b_AtlasLibrarySearch",
             "AlbumistFlowUITests/test5_InterruptedPlanCanBeLeftAndRetried",
             "ShowAndHandwritingUITests/test4_SettingsAboutShowsTheAppsIconAndItsTapsOpenTheHiddenSettings",
             "AlbumistFlowUITests/test1c_UndoFromHistory", "DeviceConditionUITests/test05_UndoWhenDeletionIsDeclinedOrIgnored",
             "DeviceConditionUITests/test07_InterruptedPlanContinueAndUndo",
             "DeviceConditionUITests/test08_RemoveManagedAlbumAndUndo", "FrameUITests/test3_CreateFromCardThenUndo"}

    def test_the_small_gate_holds_everything_that_makes_or_takes_back_albums(self):
        with open(os.path.join(self.ROOT, ".github", "ui-groups.json"), encoding="utf-8") as f:
            listed = {g["group"]: g for g in json.load(f)["groups"]}
        small = [name for name, g in listed.items() if g.get("small") is True]
        self.assertEqual(small, ["flow-full", "undo"])
        run = [t for name in small for t in listed[name]["only"].split()]
        self.assertEqual(sorted(run), sorted(self.SMALL))
        self.assertLessEqual(self.SMALL, set(self.ui_tests()))
        # On pull requests as well, on the big iPhone, and at most 40 minutes with its app start (Fragen, 23.12.2026).
        for name in small:
            self.assertNotIn("pull_requests", listed[name])
            self.assertNotIn("after_build", listed[name])
            self.assertLessEqual(listed[name]["budget_min"], 40)
        # The nightly run leaves out only what nightly.yml runs itself (test_speed.py).
        self.assertEqual([name for name, g in listed.items() if g.get("night", True) is False], ["slow-tests"])

    # Left out of a pull request's run (A176): the group slow-tests, and nightly.yml's speed job (test_speed.py checks that it
    # asks for exactly these).
    SLOW = {"PerformanceUITests", "ShowAndHandwritingUITests/test1_FirstFullAnalysisShowsItsHundredPercentOnce",
            "ShowAndHandwritingUITests/test5_HoldingTheVersionRowOpensTheHiddenSettings"}

    def test_every_ui_test_runs_in_exactly_one_group(self):
        groups = self.groups()
        tests = self.ui_tests()
        self.assertGreater(len(tests), 20)
        self.assertTrue(any(t.startswith("DeviceConditionUITests/") for t in tests))
        classes = {t.split("/")[0] for t in tests}
        for name, fields in groups.items():
            for entry in fields["only"].split() + fields["skip"].split():
                with self.subTest(group=name, entry=entry):
                    # A renamed test would otherwise select nothing (or skip nothing) silently.
                    self.assertIn(entry, tests if "/" in entry else classes)
        for test in tests:
            with self.subTest(test=test):
                runs = [name for name, f in groups.items() if self.selected(test, f["only"].split(), f["skip"].split())]
                runs += [f"{name} (contrast phase)" for name, f in groups.items()
                         if f.get("contrast_only") and self.selected(test, f["contrast_only"].split(), [])]
                self.assertEqual(len(runs), 1, f"{test} runs in {runs or 'no group'}")

    def test_the_stress_run_is_not_part_of_the_ui_run(self):
        # DeviceConditionUITests/test12 skips itself without ALBUMIST_STRESS_PHOTOS; only
        # ui-stress.yml (by hand, weekly and in every TestFlight run) sets it.
        self.assertNotIn("ALBUMIST_STRESS_PHOTOS", self.workflow())
        stress = open(os.path.join(self.ROOT, ".github", "workflows", "ui-stress.yml"), encoding="utf-8").read()
        self.assertIn("TEST_RUNNER_ALBUMIST_STRESS_PHOTOS", stress)
        self.assertNotIn("pull_request", stress)
        self.assertNotIn("push:", stress)
        self.assertIn("toolchain.py xcode --runtime", stress)
        self.assertIn("pick_simulator.py --role pro", stress)


class HostGrantTests(unittest.TestCase):
    """A test that reset the photo access asks the Mac to give it back (UI_HOST_GRANT_PHOTOS)."""

    def test_requests_are_counted_per_line(self):
        log = "x\nUI_HOST_GRANT_PHOTOS\nTest Case '-[AlbumistUITests.DeviceConditionUITests test09]' started.\nUI_HOST_GRANT_PHOTOS\n"
        self.assertEqual(ui_tests.host_grant_requests(log), 2)

    def test_the_answer_is_not_a_request(self):
        self.assertEqual(ui_tests.host_grant_requests("UI_HOST photo access granted\nUI_HOST_GRANT_PHOTOS_X\n"), 0)

    def test_the_watcher_grants_once_per_request(self):
        granted = []
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "log.txt")
            with open(path, "w") as log:
                log.write("UI_HOST_GRANT_PHOTOS\nhalf a li")
            grants = ui_tests.HostGrants("U", path, interval=0.01, grant=lambda: granted.append(1))
            grants.check()
            with open(path, "a") as log:
                log.write("ne\nUI_HOST_GRANT_PHOTOS\n")
            grants.check()
            grants.check()
        self.assertEqual(len(granted), 2)

    # Device test09 waited 190 s after each grant request for an end of the app that never came
    # (9 of 9 requests in UI runs 44617747359, 44630953220 and job 136352444126). A request that
    # names an answer file gets "granted" or "failed" there once the grant is done.
    DEVICE = "/Users/runner/Library/Developer/CoreSimulator/Devices/U/data/Containers/Data/Application/X/tmp"

    def test_a_request_with_an_answer_file_is_read_with_its_path(self):
        log = f"UI_HOST_GRANT_PHOTOS {self.DEVICE}/uitest-host-answer-1A2B\nUI_HOST_GRANT_PHOTOS\n"
        self.assertEqual(ui_tests.host_requests(log), [("grant", None, f"{self.DEVICE}/uitest-host-answer-1A2B"),
                                                       ("grant", None, None)])
        self.assertEqual(ui_tests.host_grant_requests(log), 2)
        # A relative path or a second word is no request (the line is not the test's).
        self.assertEqual(ui_tests.host_requests("UI_HOST_GRANT_PHOTOS tmp/a\nUI_HOST_GRANT_PHOTOS /a b\n"), [])

    def test_the_watcher_answers_after_the_grant_with_its_result(self):
        done = []
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "log.txt")
            with open(path, "w") as log:
                log.write("UI_HOST_GRANT_PHOTOS /D/a\nUI_HOST_GRANT_PHOTOS\nUI_HOST_GRANT_PHOTOS /D/b\n")
            results = iter([True, True, False])
            watcher = ui_tests.HostGrants("U", path, interval=0.01,
                                          grant=lambda: done.append("grant") or next(results),
                                          answer=lambda answer, text: done.append((answer, text)))
            watcher.check()
        self.assertEqual(done, ["grant", ("/D/a", "granted"), "grant", "grant", ("/D/b", "failed")])

    def test_the_answer_is_written_only_into_a_test_file_of_this_simulator(self):
        with tempfile.TemporaryDirectory() as root, mock.patch.dict(os.environ, {"HOME": root}):
            devices = os.path.join(root, "Library", "Developer", "CoreSimulator", "Devices")
            folder = os.path.join(devices, "U", "data", "tmp")
            os.makedirs(folder)
            good = os.path.join(folder, "uitest-host-answer-0F-9")
            with contextlib.redirect_stdout(io.StringIO()):
                self.assertTrue(ui_tests.write_host_answer("U", good, "granted"))
                with open(good, encoding="utf-8") as answer:
                    self.assertEqual(answer.read(), "granted\n")
                other = os.path.join(devices, "V", "tmp")
                os.makedirs(other)
                # A folder that only names this simulator: not under ~/Library/Developer/CoreSimulator.
                fake = os.path.join(root, "elsewhere", "Devices", "U", "data", "tmp")
                os.makedirs(fake)
                for path in (os.path.join(other, "uitest-host-answer-1"),          # another simulator
                             os.path.join(folder, "Albumist.sqlite"),                # not an answer file
                             os.path.join(folder, "..", "uitest-host-answer-1"),   # climbs out
                             os.path.join(folder, "missing", "uitest-host-answer-1"),
                             os.path.join(fake, "uitest-host-answer-1"),           # outside, "/Devices/U/" in it
                             "uitest-host-answer-1"):
                    self.assertFalse(ui_tests.write_host_answer("U", path, "granted"), path)
            self.assertEqual(sorted(os.listdir(folder)), ["uitest-host-answer-0F-9"])
            self.assertEqual(os.listdir(other), [])
            self.assertEqual(os.listdir(fake), [])

    def test_the_answer_follows_no_link_out_of_the_simulator(self):
        """A folder of the simulator that is a link to elsewhere, and a link planted at the name
        of the half-written file: neither makes the Mac write outside the simulator's folder."""
        with tempfile.TemporaryDirectory() as root, mock.patch.dict(os.environ, {"HOME": root}):
            folder = os.path.join(root, "Library", "Developer", "CoreSimulator", "Devices", "U", "data", "tmp")
            os.makedirs(folder)
            outside = os.path.join(root, "outside")
            os.makedirs(outside)
            victim = os.path.join(outside, "victim")
            with open(victim, "w", encoding="utf-8") as f:
                f.write("keep\n")
            os.symlink(outside, os.path.join(folder, "link"))
            os.symlink(victim, os.path.join(folder, ".uitest-host-answer-2.partial"))
            with contextlib.redirect_stdout(io.StringIO()):
                self.assertFalse(ui_tests.write_host_answer("U", os.path.join(folder, "link", "uitest-host-answer-1"), "granted"))
                self.assertTrue(ui_tests.write_host_answer("U", os.path.join(folder, "uitest-host-answer-2"), "granted"))
            self.assertEqual(sorted(os.listdir(outside)), ["victim"])
            with open(victim, encoding="utf-8") as f:
                self.assertEqual(f.read(), "keep\n")
            answer = os.path.join(folder, "uitest-host-answer-2")
            self.assertFalse(os.path.islink(answer))
            with open(answer, encoding="utf-8") as f:
                self.assertEqual(f.read(), "granted\n")
            # No half-written file is left behind (the planted link stays as it was).
            self.assertEqual(sorted(os.listdir(folder)), [".uitest-host-answer-2.partial", "link", "uitest-host-answer-2"])


class HostTerminateTests(unittest.TestCase):
    """A device test asks the Mac to end the app before its next launch (UI_HOST_TERMINATE_APP,
    UITestAppEnd.end): XCTest's own terminate failed in UI run 44446270757
    ("Failed to terminate app.albumist.ios:20655", test07, app idle)."""

    ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")

    def test_requests_are_read_in_order_with_their_time(self):
        log = ("UI_HOST_TERMINATE_APP 1700000000\nUI_HOST_GRANT_PHOTOS\n"
               "UI_HOST app ended (1 s, attempt 1 of 2)\nUI_HOST_TERMINATE_APP_X 1\nUI_HOST_TERMINATE_APP\n")
        self.assertEqual(ui_tests.host_requests(log), [("terminate", 1700000000.0, None), ("grant", None, None),
                                                       ("terminate", None, None)])
        self.assertEqual(ui_tests.host_requests("UI_HOST_TERMINATE_APP 1700000000 35745\n"),
                         [("terminate", 1700000000.0, 35745)])
        self.assertEqual(ui_tests.host_grant_requests(log), 1)

    def test_the_watcher_ends_the_app_once_per_request_in_log_order(self):
        done = []
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "log.txt")
            with open(path, "w") as log:
                log.write("UI_HOST_TERMINATE_APP 1700000000\nUI_HOST_GRANT_PHOTOS\nUI_HOST_TERMINATE_APP 17000")
            watcher = ui_tests.HostGrants("U", path, interval=0.01, grant=lambda: done.append("grant"),
                                          terminate=lambda asked, pid: done.append(("terminate", asked)))
            watcher.check()
            with open(path, "a") as log:
                log.write("00009\n")
            watcher.check()
            watcher.check()
        self.assertEqual(done, [("terminate", 1700000000.0), "grant", ("terminate", 1700000009.0)])

    # PR #9's UI run 44464687545 (device group): ending by bundle id ended test09's NEW launch
    # (the app had ended by itself, the test launched it again, the Mac's late `simctl
    # terminate` hit the new one), and `simctl terminate` hung 20 s in test06. With the app's
    # process id the Mac ends exactly that process, SIGTERM then SIGKILL.
    APP = "/Users/runner/Library/Developer/CoreSimulator/Devices/U/data/Containers/Bundle/Application/X/Albumist.app/Albumist"

    def run_pid_end(self, alive_after, command=None):
        """`alive_after`: how many `ps` calls still see the app after the first look."""
        calls, looks = [], [0]

        def fake(cmd, timeout, quiet):
            calls.append(cmd)
            if cmd[0] == "ps":
                looks[0] += 1
                if looks[0] == 1:
                    return (0, (command or self.APP) + "\n") if command != "" else (1, "")
                return (0, self.APP + "\n") if looks[0] - 1 <= alive_after else (1, "")
            return 0, ""

        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            ended = ui_tests.end_app_process("U", 35745, run=fake, sleep=lambda s: None)
        return ended, [c for c in calls if c[0] == "kill"], out.getvalue()

    def test_a_named_process_is_ended_with_sigterm(self):
        ended, kills, out = self.run_pid_end(alive_after=1)
        self.assertTrue(ended)
        self.assertEqual(kills, [["kill", "-TERM", "35745"]])
        self.assertIn("ended by SIGTERM", out)

    def test_the_app_is_known_with_its_launch_arguments(self):
        ended, kills, _ = self.run_pid_end(alive_after=0, command=self.APP + " -AppleLanguages (de) -AlbumistUITestUnlocked")
        self.assertTrue(ended)
        self.assertEqual(kills, [["kill", "-TERM", "35745"]])

    def test_a_process_that_ignores_sigterm_gets_sigkill(self):
        ended, kills, out = self.run_pid_end(alive_after=int(ui_tests.PID_TERM_WAIT * 2) + 1)
        self.assertTrue(ended)
        self.assertEqual(kills, [["kill", "-TERM", "35745"], ["kill", "-KILL", "35745"]])
        self.assertIn("ended by SIGKILL", out)

    def test_another_process_with_that_id_is_never_ended(self):
        # The id names the app of the last launch only; a new launch has another id, and an id
        # reused by anything else (or another simulator's app) is left alone.
        for other in ("/usr/libexec/something", self.APP.replace("/Devices/U/", "/Devices/V/"),
                      self.APP.replace("Albumist.app/Albumist", "AlbumistUITests-Runner.app/AlbumistUITests-Runner")):
            with self.subTest(other):
                ended, kills, out = self.run_pid_end(alive_after=0, command=other)
                self.assertFalse(ended)
                self.assertEqual(kills, [])
                self.assertIn("not Albumist in this simulator", out)

    def test_a_failed_ps_never_counts_as_gone(self):
        # Review of bundle C: a ps that timed out or failed said "" (gone), and the Mac would
        # then answer "ended" to the test. Only a ps that answered without the process counts.
        for answer in ((124, "timed out after 10 s: ps"), (127, "No such file"), (1, "ps: illegal option")):
            with self.subTest(answer=answer):
                self.assertEqual(ui_tests.app_process("U", 35745, run=lambda cmd, timeout, quiet: answer),
                                 ui_tests.PS_FAILED)
        self.assertEqual(ui_tests.app_process("U", 35745, run=lambda cmd, timeout, quiet: (1, "")), "")
        # At the first look: no signal to an unchecked id, and not ended.
        calls = []

        def failing(cmd, timeout, quiet):
            calls.append(cmd)
            return 124, "timed out after 10 s: ps"
        with contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertFalse(ui_tests.end_app_process("U", 35745, run=failing, sleep=lambda s: None))
        self.assertEqual([c for c in calls if c[0] == "kill"], [])
        self.assertIn("ps could not check", out.getvalue())
        # After SIGTERM: a ps that keeps failing is never read as gone.
        looks = [0]

        def after_kill(cmd, timeout, quiet):
            if cmd[0] == "ps":
                looks[0] += 1
                return (0, self.APP + "\n") if looks[0] == 1 else (124, "timed out after 10 s: ps")
            return 0, ""
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertFalse(ui_tests.end_app_process("U", 35745, run=after_kill, sleep=lambda s: None))

    def test_a_process_that_is_gone_already_is_not_signalled(self):
        ended, kills, out = self.run_pid_end(alive_after=0, command="")
        self.assertTrue(ended)
        self.assertEqual(kills, [])

    def test_the_watcher_ends_by_process_id_when_the_test_names_one(self):
        ended = []
        watcher = ui_tests.HostGrants("U", "/nonexistent", grant=lambda: None)
        original_end, original_terminate = ui_tests.end_app_process, ui_tests.terminate_app
        try:
            ui_tests.end_app_process = lambda udid, pid: ended.append(("pid", pid))
            ui_tests.terminate_app = lambda udid, asked: ended.append(("bundle", asked))
            watcher.terminate_app(1700000000.0, 35745)
            watcher.terminate_app(1700000000.0, None)
        finally:
            ui_tests.end_app_process, ui_tests.terminate_app = original_end, original_terminate
        self.assertEqual(ended, [("pid", 35745), ("bundle", 1700000000.0)])

    def test_the_whole_pid_end_fits_in_the_tests_wait(self):
        self.assertLess(ui_tests.PID_TERM_WAIT + ui_tests.PID_KILL_WAIT + 10, ui_tests.TERMINATE_WAIT)

    def run_terminate(self, answers, asked=1000.0, clock=None):
        calls, now = [], [1000.0]

        def fake(command, timeout, quiet):
            calls.append((command, timeout))
            now[0] += 3
            return answers[len(calls) - 1]

        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            ended = ui_tests.terminate_app("U", asked, run=fake, clock=clock or (lambda: now[0]))
        return ended, calls, out.getvalue()

    def test_a_working_end_is_one_call(self):
        ended, calls, out = self.run_terminate([(0, "")])
        self.assertTrue(ended)
        self.assertEqual(calls, [(["xcrun", "simctl", "terminate", "U", ui_tests.BUNDLE_ID], ui_tests.TERMINATE_TIMEOUT)])
        self.assertIn("UI_HOST app ended (", out)
        self.assertIn("attempt 1 of 2", out)

    def test_a_refused_end_is_tried_once_more_and_said(self):
        ended, calls, out = self.run_terminate([(1, "Unable to terminate"), (0, "")])
        self.assertTrue(ended)
        self.assertEqual(len(calls), 2)
        self.assertIn("UI_HOST app end failed (exit 1", out)
        self.assertIn("UI_HOST app ended (", out)
        self.assertIn("attempt 2 of 2", out)

    def test_a_hung_end_is_not_tried_again(self):
        # The timed-out call may still end the app; the test then launches it again at once, and a
        # second call would end that new launch.
        ended, calls, out = self.run_terminate([(124, "timed out after 20 s: xcrun simctl terminate"), (0, "")])
        self.assertFalse(ended)
        self.assertEqual(len(calls), 1)
        self.assertIn("UI_HOST app end failed (exit 124", out)
        self.assertIn("not tried again after a timeout", out)

    def test_a_request_without_its_second_is_not_answered(self):
        ended, calls, out = self.run_terminate([(0, "")], asked=None)
        self.assertFalse(ended)
        self.assertEqual(calls, [])
        self.assertIn("skipped", out)

    def test_an_app_that_is_already_gone_is_not_ended_twice(self):
        ended, calls, out = self.run_terminate([(164, "An error was encountered processing the command "
                                                       "(domain=com.apple.CoreSimulator.SimError, code=164):\n"
                                                       "found nothing to terminate")])
        self.assertTrue(ended)
        self.assertEqual(len(calls), 1)
        self.assertIn("UI_HOST app ended before the Mac asked", out)

    def test_two_failures_are_said_and_left_to_the_test(self):
        ended, calls, out = self.run_terminate([(1, "Unable to terminate"), (1, "Unable to terminate")])
        self.assertFalse(ended)
        self.assertEqual(len(calls), 2)
        self.assertIn("UI_HOST app NOT ended after 2 attempts", out)

    def test_an_old_request_is_not_answered(self):
        # The test waits TERMINATE_WAIT s for the app to end, then ends it itself and launches it
        # again: an end that came later would hit that new launch (as the late grant did in UI
        # run 44355110562, test 09).
        ended, calls, out = self.run_terminate([(0, "")], asked=1000.0 - ui_tests.TERMINATE_FRESH - 1)
        self.assertFalse(ended)
        self.assertEqual(calls, [])
        self.assertIn("UI_HOST app end request", out)
        self.assertIn("skipped", out)

    def test_no_retry_once_the_request_is_too_old(self):
        now = [1000.0]

        def clock():
            return now[0]

        def fake(command, timeout, quiet):
            now[0] += ui_tests.TERMINATE_FRESH
            return 1, "Unable to terminate"
        with contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertFalse(ui_tests.terminate_app("U", 1000.0, run=fake, clock=clock))
        self.assertEqual(now[0], 1000.0 + ui_tests.TERMINATE_FRESH)  # one call only
        self.assertIn("skipped", out.getvalue())

    def test_the_last_end_comes_well_before_the_test_stops_waiting(self):
        # Last possible start of a call, plus its timeout and the watcher's read interval.
        self.assertLess(ui_tests.TERMINATE_FRESH + ui_tests.TERMINATE_TIMEOUT + 2, ui_tests.TERMINATE_WAIT)
        swift = open(os.path.join(self.ROOT, "App", "AlbumistUITests", "UITestAppEnd.swift"), encoding="utf-8").read()
        self.assertIn(f"static let macEndWait: TimeInterval = {ui_tests.TERMINATE_WAIT}", swift)
        # The Mac's whole end (SIGTERM, then SIGKILL) and its answer come before the test's
        # wait is over, so "ended" is read while it still waits.
        self.assertLess(ui_tests.PID_TERM_WAIT + ui_tests.PID_KILL_WAIT + 2 * 2, ui_tests.TERMINATE_WAIT)

    # Bundle C (27.11.): device test07 in the full UI run 45865545486 waited 60 s for XCTest to
    # read the app as gone although the Mac had ended its process 12 s after the request.
    DEVICE = "/Users/runner/Library/Developer/CoreSimulator/Devices/U/data/Containers/Data/Application/X/tmp"

    def test_an_end_with_an_answer_file_is_answered_after_the_end(self):
        answer = f"{self.DEVICE}/uitest-host-answer-1A"
        self.assertEqual(ui_tests.host_requests(f"UI_HOST_TERMINATE_APP 1700000000 35745 {answer}\n"),
                         [("terminate", 1700000000.0, 35745), ("ended", None, answer)])
        self.assertEqual(ui_tests.host_requests(f"UI_HOST_TERMINATE_APP 1700000000 {answer}\n"),
                         [("terminate", 1700000000.0, None), ("ended", None, answer)])
        # A relative path is no answer file; the line is no request then, as before.
        self.assertEqual(ui_tests.host_requests("UI_HOST_TERMINATE_APP 1700000000 35745 tmp/a\n"), [])
        done = []
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "log.txt")
            with open(path, "w") as out:
                out.write("UI_HOST_TERMINATE_APP 1700000000 5 /D/a\nUI_HOST_TERMINATE_APP 1700000001 6 /D/b\n"
                          "UI_HOST_TERMINATE_APP 1700000002 7\n")
            results = iter([True, False, True])
            watcher = ui_tests.HostGrants("U", path, interval=0.01,
                                          terminate=lambda asked, pid: done.append(("terminate", pid)) or next(results),
                                          answer=lambda answer, text: done.append((answer, text)))
            watcher.check()
        self.assertEqual(done, [("terminate", 5), ("/D/a", "ended"), ("terminate", 6), ("/D/b", "not ended"),
                                ("terminate", 7)])

    def test_the_mac_says_how_old_an_end_request_is_when_it_reads_it(self):
        # UI night 47733734432 (7.12., test11): the Mac began its end about 60 s after the test asked, and no line
        # said whether the request reached it late or it was busy; now each read request says its age.
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "log.txt")
            with open(path, "w") as out:
                out.write("UI_HOST_TERMINATE_APP 1700000000 5 /D/a\nUI_HOST_TERMINATE_APP\n")
            watcher = ui_tests.HostGrants("U", path, interval=0.01, terminate=lambda asked, pid: True,
                                          answer=lambda answer, text: None)
            with mock.patch.object(ui_tests.time, "time", return_value=1700000061.4), \
                    contextlib.redirect_stdout(io.StringIO()) as out:
                watcher.check()
        lines = [line for line in out.getvalue().splitlines() if "end request read" in line]
        # The second request has no second: no age to say.
        self.assertEqual(lines, ["UI_HOST end request read 61 s after the test asked"])

    def test_the_test_waits_for_a_late_answer_before_ending_the_app_itself(self):
        # UI night 47733734432 (7.12.): no answer within macEndWait, XCTest's terminate began at 60 s and failed on the
        # process the Mac ended at 86 s ("Failed to terminate app.albumist.ios:14565 ... :0"). Without an answer the
        # test waits for it (measured: 90 s after the request), and only "not ended" or none lets XCTest end it.
        with open(os.path.join(self.ROOT, "App", "AlbumistUITests", "UITestAppEnd.swift"), encoding="utf-8") as f:
            swift = f.read()
        body = swift[swift.index("static func end(_ app: XCUIApplication"):]
        body = body[:body.index("\n    }\n")]
        self.assertLess(body.index("waitForEnd("), body.index("waitForLateAnswer("))
        self.assertLess(body.index("waitForLateAnswer("), body.index("app.terminate()"))
        self.assertIn("if outcome == .running, answered { outcome = waitForLateAnswer(", body)
        self.assertLess(body.index('print("UI_HOST_TERMINATE_APP'), body.index("fflush(nil)"))
        self.assertLess(body.index("fflush(nil)"), body.index("waitForEnd("))
        self.assertIn("static let lateAnswerWait: TimeInterval = 90", swift)
        late = swift[swift.index("private static func waitForLateAnswer("):]
        late = late[:late.index("\n    }\n")]
        self.assertIn('reply == "ended" || reply == "not ended"', late)
        self.assertIn('guard reply == "ended" else { return .running }', late)

    def test_the_watcher_says_whether_its_end_left_the_app_gone(self):
        watcher = ui_tests.HostGrants("U", "/nonexistent", grant=lambda: None)
        with mock.patch.object(ui_tests, "end_app_process", lambda udid, pid: pid == 1), \
                mock.patch.object(ui_tests, "terminate_app", lambda udid, asked: False):
            self.assertTrue(watcher.terminate_app(1700000000.0, 1))
            self.assertFalse(watcher.terminate_app(1700000000.0, 2))
            self.assertFalse(watcher.terminate_app(1700000000.0, None))

    def test_the_test_names_its_answer_file_and_reads_ended(self):
        with open(os.path.join(self.ROOT, "App", "AlbumistUITests", "UITestAppEnd.swift"), encoding="utf-8") as f:
            swift = f.read()
        body = swift[swift.index("static func end(_ app: XCUIApplication"):]
        body = body[:body.index("\n    }\n")]
        self.assertIn('"uitest-host-answer-\\(UUID().uuidString)"', body)
        self.assertIn('(answered ? " \\(answer)" : "")', body)
        self.assertIn('== "ended"', swift)
        # Only "ended" shortens the wait; XCTest still ends the app (its terminate) when it reads it running.
        self.assertLess(body.index("waitForEnd("), body.index("app.terminate()"))

    def test_the_tests_know_the_helper_from_the_runner_environment(self):
        env = ui_tests.runner_env({"PATH": "/usr/bin", "TEST_RUNNER_ALBUMIST_UI_QUICK": "1"})
        self.assertEqual(env["TEST_RUNNER_ALBUMIST_HOST_HELPER"], "1")
        self.assertEqual(env["TEST_RUNNER_ALBUMIST_UI_QUICK"], "1")
        self.assertEqual(env["PATH"], "/usr/bin")
        swift = open(os.path.join(self.ROOT, "App", "AlbumistUITests", "UITestAppEnd.swift"), encoding="utf-8").read()
        # xcodebuild hands TEST_RUNNER_X to the tests as X.
        self.assertIn('environment["ALBUMIST_HOST_HELPER"] == "1"', swift)
        self.assertIn('print("UI_HOST_TERMINATE_APP \\(', swift)
        self.assertTrue(ui_tests.HOST_TERMINATE.search("UI_HOST_TERMINATE_APP 1763500000"))

    def test_every_ui_test_ends_the_app_through_the_shared_helper(self):
        # XCTest's own end failed with "Failed to terminate" in device test07 (UI run
        # 44446270757) and in accessibility test2 (TestFlight run 44461253154, job
        # 135366070532, at the relaunch inside launch()). Every UI test file ends the app with
        # UITestAppEnd.end before it makes a new XCUIApplication or calls launch() again.
        folder = os.path.join(self.ROOT, "App", "AlbumistUITests")
        for name in sorted(os.listdir(folder)):
            if not name.endswith(".swift") or name == "UITestAppEnd.swift":
                continue
            with self.subTest(name):
                swift = open(os.path.join(folder, name), encoding="utf-8").read()
                self.assertNotIn(".terminate()", swift)
                if "app = XCUIApplication()" in swift:
                    # UITestAppEnd.launch ends the app first (since the first launch of a test
                    # goes through it as well).
                    self.assertRegex(swift, r"UITestAppEnd\.(end|launch)\(app")

    def test_every_return_to_the_app_goes_through_the_wait_that_tries_again(self):
        # Device test03 in UI run 44582675590 (load 674 on the Mac): `app.activate()` after the
        # background time failed with "Failed to activate application ... (current state:
        # Running Background)", and the test was red with nothing wrong in the app.
        # UITestWait.toForeground takes such a failed activation as expected (non-strict, only
        # that message), tries again, says each extra try in a counted UI_FLAKY_RETRY line that
        # names the test, and fails the test only when the app never came to the front.
        folder = os.path.join(self.ROOT, "App", "AlbumistUITests")
        for name in sorted(os.listdir(folder)):
            if not name.endswith(".swift") or name == "UITestWait.swift":
                continue
            with self.subTest(name):
                with open(os.path.join(folder, name), encoding="utf-8") as source:
                    code = ui_groups.strip_swift(source.read())
                self.assertNotRegex(code, r"\bapp\.activate\(\)")
                for call in re.finditer(r"UITestWait\.toForeground\(", code):
                    self.assertRegex(code[call.end():call.end() + 200], r"^[^()]*\bin: self\b")
        with open(os.path.join(folder, "UITestWait.swift"), encoding="utf-8") as source:
            wait = source.read()
        body = wait[wait.index("static func toForeground("):wait.index("static func testID(")]
        self.assertIn('"Failed to activate application"', body)
        self.assertIn("isStrict = false", body)
        self.assertRegex(body, r'print\("UI_FLAKY_RETRY \\\(testID\(test\)\) ')
        self.assertIn("XCTFail(", body)
        # Device test03 in UI run 45552393361 (25.11.): the app wrote "active" a second after the
        # activation while XCTest read state 3 for 15 s more; the stale state alone made the
        # counted retry. The app's own lifecycle line counts, as it does for the Home press.
        self.assertIn("UITestLifecycle.inForeground(", body)

    def test_every_home_press_goes_through_the_wait_that_tries_again(self):
        # UI run 44497741096 (19.11.): after the Home press the app stayed in the foreground
        # for 30 s in device test03 and test06; the press was lost on the CI simulator.
        # UITestWait.toBackground tries Home once more and then brings the Settings app to the
        # front, each extra try a counted UI_FLAKY_RETRY line that names the test. No UI test
        # presses Home anywhere else, so every move to the background gets that escalation.
        folder = os.path.join(self.ROOT, "App", "AlbumistUITests")
        for name in sorted(os.listdir(folder)):
            if not name.endswith(".swift") or name == "UITestWait.swift":
                continue
            with self.subTest(name):
                with open(os.path.join(folder, name), encoding="utf-8") as source:
                    code = ui_groups.strip_swift(source.read())
                self.assertNotRegex(code, r"\.press\(\s*\.home\s*\)")
                for call in re.finditer(r"UITestWait\.toBackground\(", code):
                    self.assertRegex(code[call.end():call.end() + 200], r"^[^()]*\bin: self\b")
        with open(os.path.join(folder, "UITestWait.swift"), encoding="utf-8") as source:
            wait = source.read()
        body = wait[wait.index("static func toBackground("):wait.index("static func testID(")]
        self.assertEqual(len(re.findall(r"\.press\(\.home\)", body)), 1)  # in the loop of ways
        # The first press 8 s (20 s until 20.11.: it never had an effect on the CI simulator, in
        # 13 of 13 presses, and the second one did within 1.4 s each time).
        self.assertIn('("Home press", min(timeout, 8)), ("second Home press", 15), ("Settings app in front", 30)', body)
        # The time in the background counts from when iOS reported it, not from the first press:
        # after a late way the app stayed there 1 s only (second review of 5d730ac, 6d6baf1), and
        # AlbumistFlowUITests says "at least the old 8 s, counted once iOS has it there".
        self.assertIn("inBackgroundSince = since", body)
        self.assertIn("let wait = reached ? max(atLeast - Date().timeIntervalSince(inBackgroundSince), 1) : 0", body)
        self.assertNotRegex(body, r"atLeast - took\b")
        self.assertIn('XCUIApplication(bundleIdentifier: "com.apple.Preferences").activate()', body)
        retry = re.search(r'print\("UI_FLAKY_RETRY \\\(testID\(test\)\) ([^"]*)"\)', body)
        self.assertIsNotNone(retry)
        line = "UI_FLAKY_RETRY DeviceConditionUITests.test03_X app still in the foreground (state 4) 12 s after the Home press why, tried: second Home press"
        self.assertEqual(ui_tests.INSIDE_RETRY.findall(line)[0][0], "DeviceConditionUITests.test03_X")

    @staticmethod
    def launch_calls(source: str) -> list[int]:
        """Line numbers of `.launch()` calls (any spacing) in Swift code, comments and string
        literals left out."""
        code = ui_groups.strip_swift(source)
        return [code.count("\n", 0, m.start()) + 1 for m in re.finditer(r"\.\s*launch\s*\(\s*\)", code)]

    def test_every_launch_goes_through_the_helper_that_records_the_process_id(self):
        # The first launch of each test ended the app of the test before through a new
        # XCUIApplication without launch arguments, so `UITestAppEnd.processID` found no watch
        # file and the Mac fell back to `simctl terminate` by bundle id: the race of 945446e (a
        # late end hits the NEW launch) and simctl's hangs (device test08 of job 135412549414:
        # 114 s, "by XCTest after the Mac"). Every launch now goes through UITestAppEnd.launch,
        # which ends the last launch's app, adds -AlbumistUITestWatchMainLog when the arguments
        # lack it and notes the launch (UITestLaunchRecord), so the next end knows the process
        # from any XCUIApplication. No UI test file launches the app itself.
        folder = os.path.join(self.ROOT, "App", "AlbumistUITests")
        for sample, found in (("app.launch()", 1), ("app.launch( )", 1), ("app\n  .launch ()", 1),
                              ("// app.launch()", 0), ('print("app.launch()")', 0), ("UITestAppEnd.launch(app)", 0)):
            with self.subTest(sample=sample):
                self.assertEqual(len(self.launch_calls(sample)), found)
        for name in sorted(os.listdir(folder)):
            if not name.endswith(".swift") or name == "UITestAppEnd.swift":
                continue
            with self.subTest(name):
                with open(os.path.join(folder, name), encoding="utf-8") as f:
                    source = f.read()
                self.assertEqual(self.launch_calls(source), [], "launch through UITestAppEnd.launch(app)")
                # The helper ends the app before every launch; a plain end "before the next
                # launch" in front of it would wait a second time for an app still running
                # (60 s for the Mac, then XCTest). Ends with their own reason stay.
                self.assertEqual(ui_groups.strip_swift(source).count("UITestAppEnd.end(app)"), 0)
        with open(os.path.join(folder, "UITestAppEnd.swift"), encoding="utf-8") as f:
            helper = f.read()
        body = helper[helper.index("static func launch(_ app: XCUIApplication"):]
        body = body[:body.index("\n    }\n")]
        self.assertEqual(body.count("app.launch()"), 1)
        order = [body.index(s) for s in ("end(app", "UITestStalls.arguments(besides: app.launchArguments)",
                                         "UITestMotion.arguments(besides: app.launchArguments)",
                                         "UITestLaunchRecord.shared.launching(app.launchArguments)", "app.launch()")]
        self.assertEqual(order, sorted(order), "end, watch file, animations (A100 1b), record, then launch")
        # Every test's launch clock (compared with the app's process start by late_launch,
        # lost_app_at_launch and lost_while_up) is taken after that end, right before the launch
        # (28.11.: AccessibilityUITests had none, contrast job 141071110442), and only there.
        clock = 'UITestOnboarding.clock("launch")'
        self.assertEqual(body.count(clock), 1)
        self.assertLess(body.index("justBefore()"), body.index(clock))
        self.assertLess(body.index(clock), body.index("app.launch()"))
        self.assertLess(body.index("end(app"), body.index("justBefore()"))
        for name in sorted(os.listdir(folder)):
            if name.endswith(".swift") and name != "UITestAppEnd.swift":
                with open(os.path.join(folder, name), encoding="utf-8") as f:
                    self.assertNotIn('clock("launch")', f.read(), name)
        # The end reads the process of the last launch, and the stall report keeps it when it
        # removes the file (DeviceConditionUITests and AccessibilityUITests report in teardown).
        self.assertIn("UITestLaunchRecord.shared.processID(", helper)
        # Every test prints the app's process line when it ends (PR #41, flow job 141129784070):
        # the observer is registered at the start of every launch and reports at the test's end.
        self.assertLess(body.index("reportAtEveryTestEnd()"), body.index("end(app"))
        self.assertIn("XCTestObservationCenter.shared.addTestObserver(", helper)
        self.assertRegex(helper, r"func testCaseDidFinish\(_ testCase: XCTestCase\) \{\n\s+UITestStalls\.report\(\)")
        with open(os.path.join(folder, "UITestStalls.swift"), encoding="utf-8") as f:
            self.assertIn("UITestLaunchRecord.shared.read(", f.read())

    def test_the_test_lines_about_the_end_are_no_finding(self):
        log = ("UI_FACT clock 10:00:00.0 end the app before the next launch\nUI_HOST_TERMINATE_APP 1763500000\n"
               "UI_FACT app still running 60 s after asking the Mac to end it: XCTest ends it\n"
               "UI_TIMING app ended before the next launch 61 s (by XCTest after the Mac, ended)\n")
        self.assertEqual(ui_tests.scan(log), ([], []))
        self.assertEqual(ui_tests.lost_app_at_launch(log), [])

    def test_every_pass_gives_xcodebuild_the_runner_environment(self):
        source = open(ui_tests.__file__, encoding="utf-8").read()
        body = source.split("def run_pass(", 1)[1].split("\ndef ", 1)[0]
        self.assertIn("process = subprocess.Popen(command, stdout=log, stderr=subprocess.STDOUT, env=runner_env())", body)


# Device test 04 of UI run 44066730498: XCTest lost the app at a relaunch (no crash report).
LOST_APP_LOG = """Test Case '-[AlbumistUITests.DeviceConditionUITests test04_UnreadableICloudOfflineComplete]' started.
UI_FACT app process 30001 started 11:03:22.5 UTC, its code ran from 11:03:23.4 UTC
UI_FACT atlas offline Dein Reise-Atlas, 12 Länder · 0 Städte · 12 Reisen
UI_FACT clock 11:06:36.3 launch
<unknown>:0: error: -[AlbumistUITests.DeviceConditionUITests test04_UnreadableICloudOfflineComplete] : Application 'app.albumist.ios' does not have a process ID
{record}UI_FACT main stall 2.6 s from 11:07:36.6 UTC
Test Case '-[AlbumistUITests.DeviceConditionUITests test04_UnreadableICloudOfflineComplete]' failed (372.873 seconds).
Test Case '-[AlbumistUITests.DeviceConditionUITests test06_DiskFullDuringAnalysisAndPlan]' started.
UI_FACT app process 30003 started 11:09:36.0 UTC, its code ran from 11:09:37.0 UTC
Test Case '-[AlbumistUITests.DeviceConditionUITests test06_DiskFullDuringAnalysisAndPlan]' passed (60.000 seconds).
** TEST EXECUTE FAILED **
"""


class LostAppTests(unittest.TestCase):
    def log(self, record=""):
        return LOST_APP_LOG.replace("{record}", record)

    def test_a_late_process_start_points_at_the_simulator_and_stays_red(self):
        log = self.log("UI_FACT app process 30002 started 11:07:35.1 UTC, its code ran from 11:07:36.0 UTC\n")
        verdict, reasons = ui_tests.decide(65, log)
        self.assertEqual(verdict, "fail")
        self.assertIn("XCTest lost the app at a launch: no crash report, the simulator started the app process 59 s "
                      "after the launch request (simulator/XCTest side)", reasons)

    def test_a_prompt_process_start_points_at_the_app(self):
        log = self.log("UI_FACT app process 30002 started 11:06:38.0 UTC, its code ran from 11:07:36.0 UTC\n")
        self.assertEqual(ui_tests.lost_app_at_launch(log),
                         ["XCTest lost the app at a launch: the app process started after 2 s but did not come up (app side)"])

    def test_a_crash_report_points_at_the_app(self):
        log = self.log("UI_FACT app process 30002 started 11:07:35.1 UTC, its code ran from 11:07:36.0 UTC\n")
        self.assertEqual(ui_tests.lost_app_at_launch(log, ["/x/Albumist-2026-11-17-110700.ips"]),
                         ["XCTest lost the app at a launch, and a crash report was written (app side)"])

    def test_without_a_record_the_cause_stays_open(self):
        # The record of the earlier process (before the launch) and of the next test do not count.
        self.assertEqual(ui_tests.lost_app_at_launch(self.log()),
                         ["XCTest lost the app at a launch: no crash report, no launch record of a new app process (cause open)"])

    def test_nothing_lost_says_nothing(self):
        self.assertEqual(ui_tests.lost_app_at_launch("Test Case '-[A.B test01]' passed (1.0 seconds).\n"), [])


class GrantPhotosTests(unittest.TestCase):
    def run_grant(self, codes):
        calls = []

        def fake(command, timeout, quiet):
            calls.append((command, timeout))
            code = codes[len(calls) - 1]
            return code, "" if code == 0 else "timed out after 90 s: xcrun simctl privacy"

        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            granted = ui_tests.grant_photos("U", run=fake)
        return granted, calls, out.getvalue()

    def test_a_working_grant_is_one_call(self):
        granted, calls, out = self.run_grant([0])
        self.assertTrue(granted)
        self.assertEqual(len(calls), 1)
        self.assertEqual(calls[0][0], ["xcrun", "simctl", "privacy", "U", "grant", "photos", ui_tests.BUNDLE_ID])
        self.assertIn("UI_HOST photo access granted", out)

    def test_a_hung_grant_is_tried_once_more_and_said(self):
        granted, calls, out = self.run_grant([124, 0])
        self.assertTrue(granted)
        self.assertEqual(len(calls), 2)
        self.assertIn("UI_HOST photo access grant failed (exit 124", out)
        self.assertIn("attempt 2 of 2", out)

    def test_two_failures_are_said_and_not_hidden(self):
        granted, calls, out = self.run_grant([124, 1])
        self.assertFalse(granted)
        self.assertEqual(len(calls), 2)
        self.assertIn("UI_HOST photo access NOT granted after 2 attempts", out)



class SettleTests(unittest.TestCase):
    """The wait for the simulator before a pass (ui_tests.settle; UI runs 44397301774, 44437759848)."""

    def run_settle(self, answers, limit=300, load=400.0):
        values, slept, tops, now = list(answers), [], [], [1000.0]

        def sleep(seconds):
            slept.append(seconds)
            now[0] += seconds

        def top():
            tops.append(len(slept))
            return ["99.0 R Simulator"]
        with contextlib.redirect_stdout(io.StringIO()) as log:
            settled = ui_tests.settle(lambda: values.pop(0) if len(values) > 1 else values[0], load=lambda: load,
                                      sleep=sleep, top=top, limit=limit, step=10, clock=lambda: now[0])
        return settled, slept, tops, log.getvalue()

    def test_a_quick_simulator_starts_at_once_whatever_the_load(self):
        # The load stays in the hundreds after a boot even when tests pass: it is logged only.
        settled, slept, tops, log = self.run_settle([0.3, 0.4], load=600.0)
        self.assertTrue(settled)
        self.assertEqual((slept, tops), ([], []))
        self.assertIn("SIM_SETTLE simulator answered in 0.3 s, load(1m)=600.00, after 0 s", log)

    def test_a_slow_simulator_is_waited_for_until_it_answers_quickly_twice(self):
        settled, slept, tops, log = self.run_settle([9.0, None, 1.5, 6.0, 0.8, 0.5])
        self.assertTrue(settled)
        self.assertEqual(slept, [10, 10, 10])  # after 9.0, failed and 6.0; never right after a quick answer
        self.assertEqual(tops, [0])  # once a minute, from the first value
        self.assertIn("SIM_TOP 99.0 R Simulator", log)
        self.assertIn("answered in failed", log)

    def test_the_wait_has_a_limit_and_the_pass_then_starts_anyway(self):
        settled, slept, tops, log = self.run_settle([12.0], limit=120)
        self.assertFalse(settled)
        self.assertEqual(sum(slept), 120)
        self.assertEqual(tops, [0, 6, 12])
        self.assertIn("the pass starts anyway", log)

    def test_every_pass_waits_before_xcodebuild(self):
        source = open(ui_tests.__file__, encoding="utf-8").read()
        body = source.split("def run_pass(", 1)[1].split("\ndef ", 1)[0]
        self.assertLess(body.index("settle(lambda: simulator_probe(args.udid), limit=settle_limit("),
                        body.index("subprocess.Popen"))

    def test_the_probe_asks_launchctl_and_says_why_it_failed(self):
        calls = []

        def fake_sh(command, timeout=300, quiet=False):
            calls.append(command)
            return (0, "/Users/x\n") if len(calls) == 1 else (148, "An error was encountered\nNo such process")
        with mock.patch.object(ui_tests, "sh", fake_sh), contextlib.redirect_stdout(io.StringIO()) as log:
            self.assertIsNotNone(ui_tests.simulator_probe("U"))
            self.assertIsNone(ui_tests.simulator_probe("U"))
        self.assertEqual(calls[0], ["xcrun", "simctl", "spawn", "U", "launchctl", "getenv", "HOME"])
        self.assertIn("SIM_SETTLE probe failed (exit 148): An error was encountered No such process", log.getvalue())

    def test_the_wait_never_eats_the_time_a_retry_was_promised(self):
        self.assertEqual(ui_tests.settle_limit(0, 5000.0), ui_tests.SETTLE_LIMIT)
        self.assertEqual(ui_tests.settle_limit(5000.0 + 3600, 5000.0), ui_tests.SETTLE_LIMIT)
        # 12 min left before the deadline: 2 of them for the wait, 10 for the tests.
        self.assertEqual(ui_tests.settle_limit(5000.0 + 12 * 60, 5000.0), 120)
        self.assertEqual(ui_tests.settle_limit(5000.0 + 9 * 60, 5000.0), 0)

    def test_slow_probes_count_towards_the_limit(self):
        now, slept = [0.0], []

        def probe():
            now[0] += 30  # a probe on a starved Mac: its whole timeout
            return None

        def sleep(seconds):
            slept.append(seconds)
            now[0] += seconds
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertFalse(ui_tests.settle(probe, load=lambda: 50.0, sleep=sleep, top=lambda: [], limit=120,
                                             step=10, clock=lambda: now[0]))
        self.assertLessEqual(now[0], 120 + 30)


class HostLoadTests(unittest.TestCase):
    """PASS_LOAD/PASS_TOP during a pass and HOST_QUIET before the boot (Fuchs 21.11.: overload)."""

    SIM = ("/private/var/run/com.apple.security.cryptexd/mnt/com.apple.iPhoneOS.SimulatorRuntime-v24.2.8117.0.P0I1oG"
           "/Library/Developer/CoreSimulator/Profiles/Runtimes/iOS 27.2.simruntime/Contents/Resources/RuntimeRoot"
           "/usr/libexec/backboardd")

    def test_a_simulator_process_keeps_its_name(self):
        # UI run 44890874093: the whole path was cut at 160 characters before the name.
        self.assertEqual(ui_tests.short_command(self.SIM), "sim backboardd")
        self.assertEqual(ui_tests.short_command("/usr/libexec/siriknowledged"), "/usr/libexec/siriknowledged")

    def test_top_lines_parse_ps_with_spaces_in_the_path(self):
        out = f" 38.1 Rs   {self.SIM}\n 30.9 Rs   /usr/libexec/siriknowledged\n 1.0 S /bin/a\n"
        self.assertEqual(ui_tests.top_lines(out, count=2),
                         [" 38.1 Rs  sim backboardd", " 30.9 Rs  /usr/libexec/siriknowledged"])

    def test_sampler_reports_load_top_and_summary(self):
        lines, loads = [], iter([520.0, 300.0, 700.0])
        sampler = ui_tests.LoadSampler("device first", load=lambda: next(loads), top=lambda: ["a"] * 7, out=lines.append)
        for _ in range(3):
            sampler.sample()
        sampler.stopped.set()
        lines.append(sampler.summary())
        self.assertEqual(lines.count("PASS_TOP a"), 15)
        self.assertIn("PASS_LOAD device first load(1m)=520.00", lines)
        self.assertEqual(lines[-1], "PASS_LOAD_SUMMARY device first: 3 samples, median load(1m) 520, highest 700")

    def test_sampler_without_sample_says_so(self):
        sampler = ui_tests.LoadSampler("x", interval=120, out=lambda _: None)
        self.assertIn("no sample", sampler.summary())

    def test_sampler_thread_stops_and_prints_summary(self):
        lines = []
        sampler = ui_tests.LoadSampler("x", interval=0.01, load=lambda: 1.0, top=lambda: [], out=lines.append)
        sampler.start()
        time.sleep(0.05)
        sampler.stop()
        self.assertFalse(sampler.is_alive())
        self.assertTrue(lines[-1].startswith("PASS_LOAD_SUMMARY x: "))

    def test_quiet_host_tries_the_next_command_and_never_fails(self):
        calls = []

        def run(command):
            calls.append(command)
            return (0, "") if command[0] == "sudo" and "system/com.apple.siriknowledged" in command else (3, "Boot-out failed: 3: No such process")

        lines = ui_tests.quiet_host(run=run, uid=501)
        self.assertIn(["launchctl", "bootout", "gui/501/com.apple.siriknowledged"], calls)
        self.assertTrue(lines[1].startswith("HOST_QUIET Spotlight indexing: still on (sudo -n mdutil -a -i off: exit 3"))
        self.assertEqual(lines[0], "HOST_QUIET Siri knowledge (siriknowledged): off "
                                   "(sudo -n launchctl bootout system/com.apple.siriknowledged)")

    def test_quiet_host_that_hangs_does_not_hold_the_boot(self):
        # Second review of PR #20: a root child (sudo) cannot be killed by sh's timeout, so a
        # stalled mdutil would keep `boot` from booting and turn the job red.
        lines = []
        started = time.monotonic()
        ui_tests.quiet_host_bounded(limit=0.2, quiet=lambda: time.sleep(5) or [], out=lines.append)
        self.assertLess(time.monotonic() - started, 2)
        self.assertEqual(lines, ["HOST_QUIET still at work after 0 s; the boot goes on beside it"])

    def test_what_quiet_host_did_beside_the_boot_is_told_once_after_it(self):
        # A176: mdutil that takes a minute no longer holds the simulator's start.
        lines, release = [], threading.Event()
        late = ui_tests.quiet_host_bounded(limit=0.05, quiet=lambda: release.wait(5) and ["HOST_QUIET a: off (x)"], out=lines.append)
        self.assertEqual(len(lines), 1)
        release.set()
        late(5)
        late(5)
        self.assertEqual(lines[1:], ["HOST_QUIET done after 0 s, beside the boot", "HOST_QUIET a: off (x)"])

    def test_quiet_host_that_never_ends_is_said_after_the_boot(self):
        lines = []
        late = ui_tests.quiet_host_bounded(limit=0.05, quiet=lambda: time.sleep(5) or [], out=lines.append)
        late()
        self.assertEqual(lines[1:], ["HOST_QUIET not done after 0 s"])

    def test_an_error_beside_the_boot_does_not_stop_it(self):
        lines, release = [], threading.Event()

        def broken():
            release.wait(5)
            raise UnicodeDecodeError("utf-8", b"\xff", 0, 1, "bad")

        late = ui_tests.quiet_host_bounded(limit=0.05, quiet=broken, out=lines.append)
        release.set()
        late(5)
        self.assertTrue(lines[-1].startswith("HOST_QUIET failed (UnicodeDecodeError"), lines)

    def test_a_host_that_was_quiet_in_time_is_told_before_the_boot(self):
        lines = []
        late = ui_tests.quiet_host_bounded(quiet=lambda: ["HOST_QUIET a: off (x)"], out=lines.append)
        late()
        self.assertEqual(lines, ["HOST_QUIET a: off (x)"])

    def test_quiet_host_that_raises_does_not_stop_the_boot(self):
        lines = []

        def broken():
            raise UnicodeDecodeError("utf-8", b"\xff", 0, 1, "bad")

        ui_tests.quiet_host_bounded(quiet=broken, out=lines.append)
        self.assertEqual(len(lines), 1)
        self.assertTrue(lines[0].startswith("HOST_QUIET failed (UnicodeDecodeError"), lines[0])

    def test_quiet_host_checks_what_it_did(self):
        def run(command):
            if command[:2] == ["mdutil", "-s"]:
                return 0, "/:\n\tIndexing disabled.\n"
            if command[0] == "pgrep":
                return 1, ""
            return 0, ""

        lines = ui_tests.quiet_host(run=run, uid=501)
        self.assertEqual(lines[-1], "HOST_QUIET check: Spotlight on /: Indexing disabled.; siriknowledged running: no")

    def test_sampler_halts_at_once_and_prints_nothing_after_its_summary(self):
        lines = []
        sampler = ui_tests.LoadSampler("x", interval=0.01, load=lambda: 1.0, top=lambda: [], out=lines.append)
        sampler.start()
        time.sleep(0.05)
        sampler.halt()
        sampler.finish(timeout=5)
        count = len(lines)
        time.sleep(0.05)
        sampler.sample()
        self.assertEqual(len(lines), count)
        self.assertTrue(lines[-1].startswith("PASS_LOAD_SUMMARY x: "))

    def test_a_hung_boot_is_shut_down_and_tried_again_within_its_limit(self):
        # BEFUNDE Z18: bootstatus has its own limit, and a hung boot is shut down before the next try.
        calls = []

        def fake_sh(command, timeout=300, quiet=False):
            calls.append((command[2], timeout))
            return (124 if command[2] == "bootstatus" and len([c for c in calls if c[0] == "bootstatus"]) == 1 else 0), ""

        with mock.patch.object(ui_tests, "sh", side_effect=fake_sh), mock.patch.object(ui_tests.time, "sleep"), \
                mock.patch.object(ui_tests, "BOOT_RETRIES", []), contextlib.redirect_stdout(io.StringIO()):
            self.assertTrue(ui_tests.boot("U"))
        self.assertEqual([c[0] for c in calls], ["boot", "bootstatus", "shutdown", "boot", "bootstatus"])
        self.assertTrue(all(t == ui_tests.BOOTSTATUS_LIMIT_S for name, t in calls if name == "bootstatus"))
        self.assertLess(ui_tests.BOOTSTATUS_LIMIT_S, 900)

    def test_a_boot_that_never_comes_up_is_shut_down_only_between_attempts(self):
        calls = []

        def fake_sh(command, timeout=300, quiet=False):
            calls.append(command[2])
            return (124 if command[2] == "bootstatus" else 0), ""

        with mock.patch.object(ui_tests, "sh", side_effect=fake_sh), mock.patch.object(ui_tests.time, "sleep"), \
                mock.patch.object(ui_tests, "BOOT_RETRIES", []), contextlib.redirect_stdout(io.StringIO()):
            self.assertFalse(ui_tests.boot("U"))
            self.assertEqual(len(ui_tests.BOOT_RETRIES), 3)
        self.assertEqual(calls.count("bootstatus"), 3)
        self.assertEqual(calls.count("shutdown"), 2)
        self.assertEqual(calls[-1], "bootstatus")

    def test_boot_quiets_the_host_first(self):
        order = []
        with mock.patch.object(ui_tests, "quiet_host", side_effect=lambda: order.append("quiet") or []), \
                mock.patch.object(ui_tests, "boot", side_effect=lambda udid: order.append("boot") or True), \
                mock.patch.object(ui_tests, "prepare"), tempfile.TemporaryDirectory() as out:
            self.assertEqual(ui_tests.main(["boot", "--udid", "U", "--out", out]), 0)
        self.assertEqual(order, ["quiet", "boot"])

    def test_the_boot_starts_beside_a_host_that_is_slow_to_be_quiet(self):
        order, release = [], threading.Event()

        def slow():
            release.wait(5)
            order.append("quiet")
            return ["HOST_QUIET a: off (x)"]

        def booting(udid):
            order.append("boot")
            release.set()
            time.sleep(0.1)
            return True

        with mock.patch.object(ui_tests, "quiet_host", side_effect=slow), \
                mock.patch.object(ui_tests, "QUIET_HEAD_START_S", 0.05), \
                mock.patch.object(ui_tests, "boot", side_effect=booting), mock.patch.object(ui_tests, "prepare"), \
                contextlib.redirect_stdout(io.StringIO()) as out, tempfile.TemporaryDirectory() as folder:
            self.assertEqual(ui_tests.main(["boot", "--udid", "U", "--out", folder]), 0)
        self.assertEqual(order, ["boot", "quiet"])
        self.assertIn("beside the boot\nHOST_QUIET a: off (x)", out.getvalue())

    def test_quiet_host_command_prints_and_exits_zero(self):
        with mock.patch.object(ui_tests, "quiet_host", return_value=["HOST_QUIET a: off (x)"]), \
                contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertEqual(ui_tests.main(["quiet-host"]), 0)
        self.assertIn("HOST_QUIET a: off (x)", out.getvalue())


class SimulatorWatchTests(unittest.TestCase):
    """`ui_tests.py watch` (A100 plan 2.12.2026, mac-proof.yml mode ui): a fresh simulator watched
    for fixed minutes, so that two boots compare over the same time."""

    def test_watch_looks_for_the_whole_time_and_says_when_it_was_first_calm(self):
        probes = iter([None, 5.0, 1.0, 1.5, 0.9, 3.0, 0.5])
        loads = iter([500.0, 450.0, 300.0, 200.0, 150.0, 140.0, 120.0])
        now = [0.0]
        lines = []

        def sleep(seconds):
            now[0] += seconds

        result = ui_tests.watch(lambda: next(probes), 60, load=lambda: next(loads), top=lambda: ["50.0 Rs  sim apsd"],
                                sleep=sleep, clock=lambda: now[0], step=10, out=lines.append, label="quiet")
        self.assertEqual(result["calm_after"], 30)
        self.assertEqual((result["failed"], result["probes"]), (1, 7))
        self.assertEqual(lines[0], "SIM_WATCH quiet +0 s: answered in failed, load(1m)=500")
        self.assertIn("SIM_WATCH quiet top 50.0 Rs  sim apsd", lines)
        self.assertEqual(lines[-1], "SIM_WATCH_SUMMARY quiet: calm after 30 s; 1 of 7 probes failed; "
                                    "load(1m) median 200, highest 500, last 120")
        self.assertEqual(sum(line.startswith("SIM_WATCH quiet top") for line in lines), 2)

    def test_watch_says_when_it_never_got_calm(self):
        now = [0.0]
        lines = []
        ui_tests.watch(lambda: None, 20, load=lambda: 400.0, top=lambda: [], sleep=lambda s: now.__setitem__(0, now[0] + s),
                       clock=lambda: now[0], step=10, out=lines.append)
        self.assertEqual(lines[-1], "SIM_WATCH_SUMMARY: not calm within 20 s; 3 of 3 probes failed; "
                                    "load(1m) median 400, highest 400, last 400")


class SettleCommandTests(unittest.TestCase):
    """`ui_tests.py settle`: ci.yml's "Fresh simulator" waits like a UI pass (CI 44437759869:
    the load never went under 3.5, so the step always waited its whole 5 min)."""

    def test_it_probes_the_simulator_and_never_fails_the_step(self):
        seen = []

        def fake_settle(probe, limit=ui_tests.SETTLE_LIMIT, **_):
            seen.append((probe(), limit))
            return False
        with mock.patch.object(ui_tests, "settle", fake_settle), \
                mock.patch.object(ui_tests, "simulator_probe", lambda udid: {"U": 0.5}[udid]), \
                contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertEqual(ui_tests.main(["settle", "--udid", "U"]), 0)
        self.assertEqual(seen, [(0.5, ui_tests.SETTLE_LIMIT)])
        self.assertIn("UI_BOOT_TIMING wait for the simulator", out.getvalue())


class SleepRuleTests(unittest.TestCase):
    """Fixed sleeps in the UI tests (review P5-05 of 18.11.: 249 of them). A fixed sleep that
    stands in for a state the app has to reach (a screen, the background, a running plan) turns
    red on a starved Mac: device test06 waited a fixed 4 s for the background and failed (UI run
    44480215847, fixed in d8f863f with a wait for the state). New waits wait for a condition
    with a deadline; a sleep that is only pacing (an animation before a screenshot, the interval
    of a poll) says so."""

    ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")
    FOLDER = os.path.join(ROOT, "App", "AlbumistUITests")
    # sleep(s), usleep(µs), Thread.sleep(forTimeInterval:/until:), RunLoop's run(until:).
    SLEEP = re.compile(r"(?<![\w.])(u?sleep)\(|\b(Thread\.sleep)\(|\b(RunLoop\.\w+\.run)\(\s*until:")
    # Calls of sleep()/usleep() per file (code only). The count may only go down; lower it here
    # when a sleep becomes a condition wait.
    CEILING = {
        "AccessibilityUITests.swift": 4,
        "DeviceConditionUITests.swift": 9,
        "SearchUITests.swift": 1,
        "AlbumistFlowUITests.swift": 37,
        "AlbumistLockedUITests.swift": 1,
        "UITestOnboarding.swift": 1,
        # The pause of the one poll (holds, which until, screenAtRest and never use, and the quick
        # looks of an element's wait, A100 1c), toBackground's own poll, the minimum time in the
        # background, and atLeast: the rest of an old fixed time after the state was reached
        # (second review of C2). Its callers are counted in AT_LEAST.
        "UITestWait.swift": 4,
    }
    # UITestWait.atLeast calls per file (a fixed minimum after a wait; second review of C2):
    # counted like the sleeps, so a new one is a decision, not a habit.
    # AlbumistFlowUITests 14 since 20.11.: test3's own album waits like applyRecommended's 2 s before
    # the restart (fourth review of the tempo plan), so the restart does not cut the plan off.
    # ReleaseSmokeUITests none since design wave 1: the list no longer keeps a choice for later
    # (no "empfohlene auswählen" and back), the ticks open the preview themselves.
    # AlbumistFlowUITests 15 since 25.11.: the welcome's screenshot waits for its entrance (the
    # icon, the headline and the promises come in about 1.2 s after "Los geht's"; UI run
    # 45567033486 showed an empty page above the button).
    # WorldMapUITests 1 since 2.12. (A100 1c, second review of 1a-1c, K4): five screenshots of the map, which keeps
    # its animations, a second after their wait began, as XCTest's own wait gave them before 1c.
    # Without the old travel atlas (E30-109) one less in the flow and none in the accessibility walk: the passport's steps wait for
    # its elements.
    AT_LEAST = {"DeviceConditionUITests.swift": 1, "AlbumistFlowUITests.swift": 14, "WorldMapUITests.swift": 1}
    # Long sleeps (3 s or more, or a computed length) without a "// pacing:" note, per file:
    # the ones still standing in for a state. None left since the condition waits of
    # UITestWait.swift; a new one fails test_a_long_sleep_is_pacing_and_says_so.
    STATE_SLEEPS_LEFT: dict[str, int] = {}

    @classmethod
    def sleeps(cls, source: str) -> list[tuple[int, str]]:
        """(line number, argument text) of every sleep()/usleep() call in Swift code; comments
        and string literals left out."""
        code = ui_groups.strip_swift(source)
        found = []
        for m in cls.SLEEP.finditer(code):
            depth, j = 1, m.end()
            while j < len(code) and depth:
                depth += {"(": 1, ")": -1}.get(code[j], 0)
                j += 1
            kind = m.group(1) or m.group(2) or m.group(3)
            found.append((code.count("\n", 0, m.start()) + 1, kind + ":" + code[m.end():j - 1].strip()))
        return found

    @staticmethod
    def is_long(call: str) -> bool:
        """3 s or more, or a length the code computes (it can be anything)."""
        kind, argument = call.split(":", 1)
        if kind in ("sleep", "usleep"):
            literal = argument.replace("_", "")
            if not literal.isdigit():
                return True
            return int(literal) >= (3 if kind == "sleep" else 3_000_000)
        # Thread.sleep(forTimeInterval: 2), RunLoop.main.run(until: Date().addingTimeInterval(1)):
        # seconds as a literal; anything else (until: a date the code computes) is long.
        number = r"([0-9][0-9_]*(?:\.[0-9]+)?)"
        for shape in (rf"forTimeInterval:\s*{number}", rf"Date\(timeIntervalSinceNow:\s*{number}\)",
                      rf"Date\(\)\.addingTimeInterval\({number}\)"):
            found = re.fullmatch(shape, argument.strip())
            if found:
                return float(found.group(1).replace("_", "")) >= 3
        return True

    @staticmethod
    def has_pacing_note(lines: list[str], number: int) -> bool:
        """A "// pacing:" note on the sleep's line or in the comment block right above it."""
        if "// pacing:" in lines[number - 1]:
            return True
        n = number - 1
        while n >= 1 and lines[n - 1].lstrip().startswith("//"):
            if "// pacing:" in lines[n - 1]:
                return True
            n -= 1
        return False

    def files(self):
        for name in sorted(os.listdir(self.FOLDER)):
            if name.endswith(".swift"):
                with open(os.path.join(self.FOLDER, name), encoding="utf-8") as f:
                    yield name, f.read()

    def test_the_finder_reads_code_only(self):
        sample = 'sleep(1)\n// sleep(9)\nprint("sleep(9)")\nusleep(UInt32(wait * 1_000_000))\n  usleep(250_000); x()\n'
        self.assertEqual(self.sleeps(sample), [(1, "sleep:1"), (4, "usleep:UInt32(wait * 1_000_000)"), (5, "usleep:250_000")])
        self.assertEqual([self.is_long(c) for _, c in self.sleeps(sample)], [False, True, False])
        self.assertTrue(self.is_long("sleep:3"))
        self.assertTrue(self.is_long("usleep:3_000_000"))
        self.assertFalse(self.is_long("usleep:2_900_000"))
        self.assertTrue(self.has_pacing_note(["// pacing: the poll's interval", "sleep(interval)"], 2))
        self.assertTrue(self.has_pacing_note(["sleep(3) // pacing: the show's animation"], 1))
        self.assertFalse(self.has_pacing_note(["sleep(3)"], 1))
        self.assertTrue(self.has_pacing_note(["// pacing: the results", "// (more)", "sleep(3)"], 3))
        # Second review of C1: the other ways to sleep count too.
        other = ("Thread.sleep(forTimeInterval: 2)\nThread.sleep(forTimeInterval: 0.5)\nThread.sleep(until: end)\n"
                 "RunLoop.current.run(until: Date(timeIntervalSinceNow: 4))\nRunLoop.main.run(until: Date().addingTimeInterval(1))\n"
                 "app.run(x)\n")
        found = self.sleeps(other)
        self.assertEqual([n for n, _ in found], [1, 2, 3, 4, 5])
        self.assertEqual([self.is_long(c) for _, c in found], [False, False, True, True, False])
        self.assertFalse(self.has_pacing_note(["// pacing: the results", "x()", "sleep(3)"], 3))

    def test_the_number_of_fixed_sleeps_only_goes_down(self):
        counts = {name: len(self.sleeps(source)) for name, source in self.files()}
        for name, count in counts.items():
            with self.subTest(name):
                ceiling = self.CEILING.get(name, 0)
                self.assertLessEqual(count, ceiling, f"{name}: {count} fixed sleeps, at most {ceiling}: wait for a "
                                     "condition (an element, a state) with a deadline instead")
                self.assertEqual(count, ceiling, f"{name}: {count} fixed sleeps now; lower CEILING to {count}")
        self.assertEqual(set(self.CEILING) - set(counts), set(), "CEILING names a file that is gone")

    def test_the_minimums_after_a_wait_are_counted(self):
        counts = {name: len(re.findall(r"\bUITestWait\.atLeast\(", ui_groups.strip_swift(source)))
                  for name, source in self.files()}
        self.assertEqual({n: c for n, c in counts.items() if c}, self.AT_LEAST)

    def test_a_long_sleep_is_pacing_and_says_so(self):
        for name, source in self.files():
            lines = source.split("\n")
            unmarked = [f"{name}:{n} {call}" for n, call in self.sleeps(source)
                        if self.is_long(call) and not self.has_pacing_note(lines, n)]
            with self.subTest(name):
                self.assertEqual(len(unmarked), self.STATE_SLEEPS_LEFT.get(name, 0),
                                 "a sleep of 3 s or more stands in for a state: wait for it with a deadline "
                                 "(UI_STEP_MISSING and a failure when it runs out), or note "
                                 "\"// pacing: <why>\" when it is only pacing:\n" + "\n".join(unmarked))


class BudgetTests(unittest.TestCase):
    """A group's time against its budget (review P5-05; ui-groups.json budget_min)."""

    def check(self, seconds, budget):
        with tempfile.NamedTemporaryFile("r", suffix=".md") as summary, \
                mock.patch.dict(os.environ, {"GITHUB_STEP_SUMMARY": summary.name}), \
                contextlib.redirect_stdout(io.StringIO()) as out:
            within = ui_tests.budget_check("device", seconds, budget)
            with open(summary.name, encoding="utf-8") as f:
                return within, out.getvalue(), f.read()

    def test_within_the_budget_is_one_line(self):
        within, out, summary = self.check(50 * 60, 70)
        self.assertTrue(within)
        self.assertEqual(out, "UI_BUDGET device 50.0 min (budget 70 min)\n")
        self.assertEqual(summary, "")

    def test_over_the_budget_warns_and_says_so_in_the_summary(self):
        within, out, summary = self.check(75.5 * 60, 70)
        self.assertFalse(within)
        self.assertIn("UI_BUDGET device 75.5 min (budget 70 min) OVER", out)
        self.assertIn("::warning title=UI device over its time budget::device took 76 min, over its budget of 70 min", out)
        self.assertIn("**Time budget:** device took 76 min", summary)

    def test_no_budget_never_warns(self):
        within, out, _ = self.check(500 * 60, 0)
        self.assertTrue(within)
        self.assertIn("(no budget)", out)

    def test_the_run_reports_its_time_also_when_it_fails(self):
        args = argparse.Namespace(name="flow-full", budget_min=1)
        with mock.patch.object(ui_tests, "run_group", side_effect=RuntimeError("boom")), \
                mock.patch.object(ui_tests, "budget_check") as check, self.assertRaises(RuntimeError):
            ui_tests.command_run(args)
        self.assertEqual(check.call_args[0][0], "flow-full")
        self.assertEqual(check.call_args[0][2], 1)
        # A broken budget report never replaces the run's own exit code or error (second review).
        with mock.patch.object(ui_tests, "run_group", return_value=75), \
                mock.patch.object(ui_tests, "budget_check", side_effect=OSError("summary not writable")):
            self.assertEqual(ui_tests.command_run(args), 75)
        with mock.patch.object(ui_tests, "run_group", side_effect=RuntimeError("boom")), \
                mock.patch.object(ui_tests, "budget_check", side_effect=OSError("x")), self.assertRaises(RuntimeError):
            ui_tests.command_run(args)
        seen = []
        with mock.patch.object(ui_tests, "command_run", lambda a: seen.append(a.budget_min) or 0):
            self.assertEqual(ui_tests.main(["run", "--udid", "U", "--name", "n", "--budget-min", "70"]), 0)
        self.assertEqual(seen, [70])


class VideoToLogTests(unittest.TestCase):
    """The copy of the sorting show's video in the job log stays small enough for the log to be
    read through the API (UI run 44878163259: a 20 MB copy hid even the failing test)."""

    def run_video(self, sizes):
        """`sizes`: the bytes each preset's copy has, in the order tried; None: avconvert fails."""
        calls = []
        with tempfile.TemporaryDirectory() as root:
            video = os.path.join(root, "sorting-show.mp4")
            with open(video, "wb") as f:
                f.write(b"v" * 100)

            def fake_sh(command, timeout=300, quiet=False):
                calls.append(command[command.index("--preset") + 1])
                size = sizes[len(calls) - 1]
                if size is None:
                    return 1, "avconvert failed"
                with open(command[command.index("--output") + 1], "wb") as f:
                    f.write(b"s" * size)
                return 0, ""
            with mock.patch.object(ui_tests, "sh", fake_sh), contextlib.redirect_stdout(io.StringIO()) as log:
                ui_tests.video_to_log(video)
        return calls, log.getvalue()

    def test_a_small_copy_is_printed(self):
        calls, log = self.run_video([1000, 1000])
        self.assertEqual(calls, ["Preset960x540"])
        self.assertIn("UI_VIDEO_B64 1 ", log)
        self.assertNotIn("UI_VIDEO_NOT_PRINTED", log)

    def test_a_smaller_preset_is_tried_when_the_first_is_too_large(self):
        calls, log = self.run_video([ui_tests.VIDEO_LOG_LIMIT + 1, 2000])
        self.assertEqual(calls, ["Preset960x540", "Preset640x480"])
        self.assertIn("UI_VIDEO_SIZE 2000 (Preset640x480)", log)
        self.assertIn("UI_VIDEO_B64 1 ", log)

    def test_a_copy_too_large_for_the_log_is_not_printed(self):
        calls, log = self.run_video([ui_tests.VIDEO_LOG_LIMIT + 1, ui_tests.VIDEO_LOG_LIMIT + 1])
        self.assertEqual(len(calls), 2)
        self.assertNotIn("UI_VIDEO_B64", log)
        self.assertIn("UI_VIDEO_NOT_PRINTED", log)

    def test_the_whole_video_is_never_printed_when_no_copy_can_be_made(self):
        calls, log = self.run_video([None, None])
        self.assertEqual(len(calls), 2)
        self.assertNotIn("UI_VIDEO_B64", log)
        self.assertIn("UI_VIDEO_NOT_PRINTED", log)

    def test_the_printed_copy_stays_under_the_limit(self):
        # Base64 of the largest copy that is printed, in lines of 60,000 characters.
        lines = -(-((ui_tests.VIDEO_LOG_LIMIT + 2) // 3 * 4) // 60000)
        self.assertLessEqual(lines * 60000, 4_100_000)


class SwiftUIStreamTests(unittest.TestCase):
    """The live system log of a pass streams at the default level (25.11.: debug level made
    the simulator's diagnosticd the second largest process) and still sees every line the
    gates read."""

    def test_streams_at_the_default_level(self):
        command = ui_tests.swiftui_stream_command("UDID")
        self.assertEqual(command[:6], ["xcrun", "simctl", "spawn", "UDID", "log", "stream"])
        self.assertNotIn("--level", command)
        self.assertNotIn("debug", command)
        self.assertNotIn("info", command)

    def test_keeps_faults_swiftui_and_navigation_warnings(self):
        command = ui_tests.swiftui_stream_command("UDID")
        predicate = command[command.index("--predicate") + 1]
        self.assertIn('process == "Albumist"', predicate)
        self.assertIn("messageType == fault", predicate)
        self.assertIn('subsystem == "com.apple.SwiftUI"', predicate)
        self.assertIn("navigationDestination", predicate)

    def test_the_apps_gate_lines_are_faults(self):
        """UI_MAIN_HANG, UI_MAIN_STALL and the main thread checker line come from
        MainThreadWatch.note; at the default level they arrive only as faults (or default)."""
        root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")
        with open(os.path.join(root, "App", "Albumist", "Platform", "UITestSupport.swift"), encoding="utf-8") as f:
            source = f.read()
        note = re.search(r"private func note\(_ text: String\) \{\s*(.*?)\n\s*\}", source, re.S)
        self.assertIsNotNone(note)
        self.assertIn("logger.fault(", note.group(1))
        self.assertNotRegex(source, r"logger\.(debug|info)\(")


# Stress run 45722861565 (job 139598107998), cut down: XCTest gave up on the launch while the
# simulator was still starting the app process (110 s after the request, load 700-804).
LATE_LAUNCH = """\
Test Case '-[AlbumistUITests.DeviceConditionUITests test12_StressManyPhotosICloudOnlyOffline]' started.
UI_FACT clock 00:21:01.8 launch
/Users/runner/work/albumist-ios/albumist-ios/App/AlbumistUITests/UITestAppEnd.swift:41: error: -[AlbumistUITests.DeviceConditionUITests test12_StressManyPhotosICloudOnlyOffline] : Failed to launch <XCUIApplicationImpl: 0x106603f40 app.albumist.ios at /x/Albumist.app> via Xcode (Timed out while launching application via Xcode)
UI_FACT app process 15253 started 00:22:51.6 UTC, its code ran from 00:23:36.0 UTC
Test Case '-[AlbumistUITests.DeviceConditionUITests test12_StressManyPhotosICloudOnlyOffline]' failed (190.465 seconds).
\t Executed 1 test, with 1 failure (0 unexpected) in 190.465 (190.579) seconds
** TEST EXECUTE FAILED **
"""


# Contrast job 141071110442 (PR #37, 28.11., load up to 752): the relaunch in AccessibilityUITests
# test5, the lines as xcodebuild wrote them, plus the launch clock that UITestAppEnd.launch now
# prints for every test (AccessibilityUITests printed none, so the late start was not seen).
CONTRAST_LATE = """\
Test Case '-[AlbumistUITests.AccessibilityUITests test5_IncreasedContrastAndReducedTransparency]' started.
UI_FACT app process 6754 started 18:59:18.1 UTC, its code ran from 18:59:26.3 UTC
UI_FACT app lifecycle foreground at 18:59:27.4 UTC
UI_FACT app lifecycle active at 18:59:28.1 UTC
UI_FACT clock 19:06:39.5 end the app before the next launch
UI_TIMING app ended before the next launch 2 s (by the Mac, ended)
{clock}<unknown>:0: error: -[AlbumistUITests.AccessibilityUITests test5_IncreasedContrastAndReducedTransparency] : Failed to launch \
<XCUIApplicationImpl: 0x104c65740 app.albumist.ios at /x/Albumist.app> via Xcode: Timed out while launching application via Xcode.
UI_FACT app process 19656 started 19:09:02.3 UTC, its code ran from 19:09:13.6 UTC
UI_FACT app lifecycle foreground at 19:09:14.9 UTC
Test Case '-[AlbumistUITests.AccessibilityUITests test5_IncreasedContrastAndReducedTransparency]' failed (694.366 seconds).
\t Executed 1 test, with 1 failure (0 unexpected) in 694.366 (694.384) seconds
** TEST EXECUTE FAILED **
"""
CONTRAST_LATE_BUNDLE = ["result bundle: Failed to launch <XCUIApplicationImpl: 0x104c65740 app.albumist.ios at /x/Albumist.app> "
                        "via Xcode: Timed out while launching application via Xcode."]

# Z4: device test02 of job 140208691916 (PR #29, 26.11.), the lines of that test as xcodebuild
# wrote them: the end before took 21 s, the app was on screen 15 s after the launch request, and
# XCTest said "does not have a process ID" 3.5 min later. No crash report.
LOST_UP = """\
Test Case '-[AlbumistUITests.DeviceConditionUITests test02_LowBatteryAndLowPowerModeWording]' started.
UI_FACT clock 23:10:48.7 end the app before the next launch
UI_HOST_TERMINATE_APP 1795734648 17772
UI_TIMING app ended before the next launch 21 s (by the Mac, ended)
UI_FACT clock 23:11:10.2 launch
<unknown>:0: error: -[AlbumistUITests.DeviceConditionUITests test02_LowBatteryAndLowPowerModeWording] : Application 'app.albumist.ios' does not have a process ID
UI_FACT app process 21345 started 23:11:15.5 UTC, its code ran from 23:11:24.3 UTC
UI_FACT app lifecycle foreground at 23:11:24.9 UTC
UI_FACT app lifecycle active at 23:11:25.1 UTC
{extra}Test Case '-[AlbumistUITests.DeviceConditionUITests test02_LowBatteryAndLowPowerModeWording]' failed (233.198 seconds).
Test Case '-[AlbumistUITests.DeviceConditionUITests test03_BackgroundExpiryAndRelaunchContinue]' started.
UI_FACT clock 23:14:39.8 end the app before the next launch
UI_HOST_TERMINATE_APP 1795734879 21345
UI_TIMING app ended before the next launch 3 s (by the Mac, ended)
UI_FACT clock 23:14:43.7 launch
UI_FACT app process 22569 started 23:14:45.9 UTC, its code ran from 23:14:55.3 UTC
UI_FACT app lifecycle active at 23:14:57.2 UTC
UI_FACT main stall 2.2 s from 23:14:58.6 UTC
Test Case '-[AlbumistUITests.DeviceConditionUITests test03_BackgroundExpiryAndRelaunchContinue]' passed (60.000 seconds).
\t Executed 2 tests, with 1 failure (0 unexpected) in 293.198 (293.2) seconds
** TEST EXECUTE FAILED **
"""
LOST_UP_BUNDLE = ["result bundle: Application 'app.albumist.ios' does not have a process ID"]


# Flow job 141129784070 (PR #41, 28.11., load about 590 right after the boot): the first test of the
# pass, the simulator started the app late. The lines as xcodebuild wrote them (with the launch
# clock of e9c1617), plus the process line that the report at every test's end now prints (flow
# tests printed none, so late_launch had nothing to compare and the pass was red).
FLOW_FIRST_LATE = """\
Test Suite 'FlowUITests' started at 2026-11-28 22:31:02.118.
Test Case '-[AlbumistUITests.FlowUITests test1d_TripWorkshop]' started.
UI_FACT clock 22:31:03.4 launch
<unknown>:0: error: -[AlbumistUITests.FlowUITests test1d_TripWorkshop] : Failed to launch \
<XCUIApplicationImpl: 0x10a2c4f10 app.albumist.ios at /x/Albumist.app> via Xcode: Timed out while launching application via Xcode.
Test Case '-[AlbumistUITests.FlowUITests test1d_TripWorkshop]' failed (612.804 seconds).
{process}Test Case '-[AlbumistUITests.FlowUITests test1e_TripShare]' started.
UI_FACT clock 22:41:20.0 launch
UI_FACT app process 8120 started 22:41:24.9 UTC, its code ran from 22:41:27.0 UTC
Test Case '-[AlbumistUITests.FlowUITests test1e_TripShare]' passed (41.210 seconds).
\t Executed 2 tests, with 1 failure (0 unexpected) in 654.014 (654.020) seconds
** TEST EXECUTE FAILED **
"""
FLOW_FIRST_LATE_PROCESS = "UI_FACT app process 7311 started 22:33:41.7 UTC, its code ran from 22:33:55.2 UTC\n"


class FlowFirstLaunchLateTests(unittest.TestCase):
    """28.11. (coordinator, from PR #41): a late start at the very first launch of a flow pass is
    repeated once too, now that every test prints the app's process line when it ends."""

    def test_the_process_line_after_the_test_end_makes_it_a_counted_repeat(self):
        log = FLOW_FIRST_LATE.replace("{process}", FLOW_FIRST_LATE_PROCESS)
        verdict, reasons = ui_tests.decide(65, log, bundle=list(CONTRAST_LATE_BUNDLE))
        self.assertEqual(verdict, "retry", reasons)
        self.assertTrue(reasons[0].startswith(ui_tests.LATE_LAUNCH_REASON))
        self.assertIn("158 s after the launch request", reasons[0])

    def test_without_the_process_line_it_stays_red(self):
        # As in job 141129784070: the next test's process is not this launch's.
        log = FLOW_FIRST_LATE.replace("{process}", "")
        self.assertEqual(ui_tests.decide(65, log, bundle=list(CONTRAST_LATE_BUNDLE))[0], "fail")

    def test_a_process_on_time_stays_red(self):
        log = FLOW_FIRST_LATE.replace("{process}", FLOW_FIRST_LATE_PROCESS.replace("22:33:41.7", "22:31:20.0"))
        self.assertEqual(ui_tests.decide(65, log, bundle=list(CONTRAST_LATE_BUNDLE))[0], "fail")

    def test_a_late_start_again_on_the_repeat_is_red(self):
        log = FLOW_FIRST_LATE.replace("{process}", FLOW_FIRST_LATE_PROCESS)
        self.assertTrue(any(ui_tests.decide(65, log, bundle=list(CONTRAST_LATE_BUNDLE))[1][0].startswith(prefix)
                            for prefix in ui_tests.ONE_REPEAT))


    def test_a_flow_app_lost_although_it_came_up_is_a_counted_repeat_too(self):
        # Side effect of the report at every test end (second review of b8ceefd): flow tests now
        # print the app's own record after the "failed" line, so Z4 (lost_while_up) judges them as
        # it judges the device tests; before, such a loss there was always red.
        record = ("UI_FACT app process 21345 started 23:11:15.5 UTC, its code ran from 23:11:24.3 UTC\n"
                  "UI_FACT app lifecycle foreground at 23:11:24.9 UTC\nUI_FACT app lifecycle active at 23:11:25.1 UTC\n")
        failed = "Test Case '-[AlbumistUITests.DeviceConditionUITests test02_LowBatteryAndLowPowerModeWording]' failed (233.198 seconds).\n"
        log = LOST_UP.replace("{extra}", "").replace(record, "").replace(failed, failed + record)
        log = log.replace("DeviceConditionUITests test02_LowBatteryAndLowPowerModeWording", "FlowUITests test1d_TripWorkshop")
        verdict, reasons = ui_tests.decide(65, log, bundle=list(LOST_UP_BUNDLE))
        self.assertEqual(verdict, "retry", reasons)
        self.assertTrue(reasons[0].startswith(ui_tests.LOST_UP_REASON), reasons)
        self.assertEqual(ui_tests.decide(65, log.replace(record, ""), bundle=list(LOST_UP_BUNDLE))[0], "fail")


class ContrastLateLaunchTests(unittest.TestCase):
    """28.11. (coordinator, from PR #37): a late start in a test other than the device tests is
    repeated once too, now that every launch prints its clock."""

    def test_with_the_launch_clock_it_is_a_late_launch(self):
        log = CONTRAST_LATE.replace("{clock}", "UI_FACT clock 19:06:41.6 launch\n")
        verdict, reasons = ui_tests.decide(65, log, bundle=list(CONTRAST_LATE_BUNDLE))
        self.assertEqual(verdict, "retry", reasons)
        self.assertTrue(reasons[0].startswith(ui_tests.LATE_LAUNCH_REASON))
        self.assertIn("141 s after the launch request", reasons[0])

    def test_without_it_the_start_cannot_be_judged_and_stays_red(self):
        # As in job 141071110442 before the fix: the gap the launch clock closes.
        log = CONTRAST_LATE.replace("{clock}", "")
        self.assertEqual(ui_tests.decide(65, log, bundle=list(CONTRAST_LATE_BUNDLE))[0], "fail")

    def test_the_next_launchs_process_is_not_this_ones(self):
        # A launch that started no process, then one that did: not one launch that came late.
        log = CONTRAST_LATE.replace("{clock}", "UI_FACT clock 19:06:41.6 launch\n").replace(
            "UI_FACT app process 19656", "UI_FACT clock 19:08:59.0 launch\nUI_FACT app process 19656")
        self.assertEqual(ui_tests.decide(65, log, bundle=list(CONTRAST_LATE_BUNDLE))[0], "fail")

    def test_a_crash_report_keeps_it_red(self):
        log = CONTRAST_LATE.replace("{clock}", "UI_FACT clock 19:06:41.6 launch\n")
        verdict, _ = ui_tests.decide(65, log, crash_reports=["/x/Albumist-2026.ips"], bundle=list(CONTRAST_LATE_BUNDLE))
        self.assertEqual(verdict, "fail")


class LostWhileUpTests(unittest.TestCase):
    """Z4 (27.11.): XCTest lost an app whose own record shows it on screen soon after the launch
    request: repeated once on a fresh simulator, counted. Anything else about the app keeps it red."""

    def log(self, extra=""):
        return LOST_UP.replace("{extra}", extra)

    def test_the_three_cases_of_25_and_26_11_are_repeated_once(self):
        verdict, reasons = ui_tests.decide(65, self.log(), bundle=LOST_UP_BUNDLE)
        self.assertEqual(verdict, "retry")
        self.assertEqual(reasons, ["app up, XCTest lost it: the app's process started 5 s and its screen 15 s after the "
                                   "launch request, no crash report (XCTest side, repeated once)"])
        self.assertTrue(reasons[0].startswith(ui_tests.ONE_REPEAT))
        # Foreground alone counts (job 140195305412: on screen after 30 s, no "active" before the end).
        only_foreground = self.log().replace("UI_FACT app lifecycle active at 23:11:25.1 UTC\n", "") \
            .replace("foreground at 23:11:24.9", "foreground at 23:11:40.0")
        self.assertIn("its screen 30 s", ui_tests.decide(65, only_foreground, bundle=LOST_UP_BUNDLE)[1][0])

    def test_a_crash_report_keeps_it_red_on_the_app(self):
        verdict, reasons = ui_tests.decide(65, self.log(), crash_reports=["/x/Albumist-2026.ips"], bundle=LOST_UP_BUNDLE)
        self.assertEqual(verdict, "fail")
        self.assertIn("XCTest lost the app at a launch, and a crash report was written (app side)", reasons)

    def test_an_app_that_never_came_up_or_came_up_late_stays_red(self):
        never = self.log().replace("UI_FACT app lifecycle foreground at 23:11:24.9 UTC\n", "") \
            .replace("UI_FACT app lifecycle active at 23:11:25.1 UTC\n", "")
        verdict, reasons = ui_tests.decide(65, never, bundle=LOST_UP_BUNDLE)
        self.assertEqual(verdict, "fail")
        self.assertIn("XCTest lost the app at a launch: the app process started after 5 s but did not come up (app side)", reasons)
        late = self.log().replace("foreground at 23:11:24.9", "foreground at 23:12:30.0").replace("active at 23:11:25.1", "active at 23:12:30.2")
        self.assertEqual(ui_tests.decide(65, late, bundle=LOST_UP_BUNDLE)[0], "fail")
        # The record of the earlier process (before the launch) and of the next test do not count.
        no_record = self.log().replace("UI_FACT app process 21345 started 23:11:15.5 UTC, its code ran from 23:11:24.3 UTC\n", "")
        self.assertEqual(ui_tests.decide(65, no_record, bundle=LOST_UP_BUNDLE)[0], "fail")

    def test_a_long_main_stall_points_at_the_app_and_stays_red(self):
        verdict, _ = ui_tests.decide(65, self.log("UI_FACT main stall 6.0 s from 23:11:26.0 UTC\n"), bundle=LOST_UP_BUNDLE)
        self.assertEqual(verdict, "fail")
        # Short stalls (2.1-2.2 s in all three cases) do not.
        self.assertEqual(ui_tests.decide(65, self.log("UI_FACT main stall 2.1 s from 23:11:26.0 UTC\n"),
                                         bundle=LOST_UP_BUNDLE)[0], "retry")

    def test_a_hang_that_never_ended_stays_red(self):
        # The app writes "main stall" only when a stall ends; a hang for good leaves stack lines.
        hang = "".join(f"UI_FACT main stack after {n}.0 s of the stall from 23:11:26.0 UTC: x\n" for n in (2, 5, 10))
        self.assertEqual(ui_tests.decide(65, self.log(hang), bundle=LOST_UP_BUNDLE)[0], "fail")

    def test_a_loss_after_test_steps_is_no_launch_loss_and_stays_red(self):
        later = self.log().replace("UI_FACT clock 23:11:10.2 launch\n",
                                   "UI_FACT clock 23:11:10.2 launch\nUI_STEP_OK prepared\n")
        self.assertEqual(ui_tests.decide(65, later, bundle=LOST_UP_BUNDLE)[0], "fail")

    def test_an_app_that_left_the_screen_or_was_not_ended_later_stays_red(self):
        left = self.log("UI_FACT app lifecycle resign-active at 23:11:30.0 UTC\n")
        self.assertEqual(ui_tests.decide(65, left, bundle=LOST_UP_BUNDLE)[0], "fail")
        gone = self.log("UI_FACT app lifecycle background at 23:11:30.0 UTC\n")
        self.assertEqual(ui_tests.decide(65, gone, bundle=LOST_UP_BUNDLE)[0], "fail")
        # The next test ended another process (or none): not shown that the app stayed.
        other = self.log().replace("UI_HOST_TERMINATE_APP 1795734879 21345", "UI_HOST_TERMINATE_APP 1795734879 21399")
        self.assertEqual(ui_tests.decide(65, other, bundle=LOST_UP_BUNDLE)[0], "fail")

    def test_over_midnight_it_still_counts(self):
        night = (self.log().replace("23:11:10.2 launch", "23:59:58.0 launch")
                 .replace("started 23:11:15.5", "started 00:00:03.0").replace("foreground at 23:11:24.9", "foreground at 00:00:12.0")
                 .replace("active at 23:11:25.1", "active at 00:00:13.0"))
        self.assertIn("its screen 14 s", ui_tests.decide(65, night, bundle=LOST_UP_BUNDLE)[1][0])

    def test_any_other_failure_keeps_it_red(self):
        other = self.log("/x/DeviceConditionUITests.swift:120: error: -[AlbumistUITests.DeviceConditionUITests "
                         "test02_LowBatteryAndLowPowerModeWording] : XCTAssertTrue failed - Stromsparmodus\n")
        verdict, reasons = ui_tests.decide(65, other, bundle=LOST_UP_BUNDLE)
        self.assertEqual(verdict, "fail")
        # The verdict still names the side of the loss.
        self.assertTrue(any("although the app came up" in r and "(XCTest side)" in r for r in reasons), reasons)
        self.assertEqual(ui_tests.decide(65, self.log(), bundle=LOST_UP_BUNDLE + ["result bundle: XCTAssertTrue failed"])[0],
                         "fail")


class LaunchSettleTests(unittest.TestCase):
    """Z4 (27.11.): after an end of the app that took 8 s or more, the test asks the Mac to wait
    for the simulator before the launch (UI_HOST_SETTLE <answer file>)."""

    def test_the_request_is_read_and_answered_after_the_wait(self):
        device = "/Users/runner/Library/Developer/CoreSimulator/Devices/U/data/Containers/Data/Application/X/tmp"
        log = f"UI_HOST_SETTLE {device}/uitest-host-answer-1A\nUI_HOST_SETTLE\nUI_HOST_SETTLE tmp/a\n"
        self.assertEqual(ui_tests.host_requests(log), [("settle", None, f"{device}/uitest-host-answer-1A")])
        self.assertEqual(ui_tests.host_grant_requests(log), 0)
        done = []
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "log.txt")
            with open(path, "w") as out:
                out.write("UI_HOST_SETTLE /D/a\nUI_HOST_TERMINATE_APP 1700000000 5\nUI_HOST_SETTLE /D/b\n")
            results = iter([True, False])
            watcher = ui_tests.HostGrants("U", path, interval=0.01, calm=lambda: done.append("settle") or next(results),
                                          terminate=lambda asked, pid: done.append(("terminate", pid)),
                                          answer=lambda answer, text: done.append((answer, text)))
            watcher.check()
        self.assertEqual(done, ["settle", ("/D/a", "settled"), ("terminate", 5), "settle", ("/D/b", "busy")])

    def test_the_settle_waits_at_most_a_minute(self):
        calls = []
        with mock.patch.object(ui_tests, "settle", lambda probe, **kw: calls.append(kw) or True):
            self.assertTrue(ui_tests.HostGrants("U", "/nonexistent").settle_simulator())
        self.assertEqual(calls, [{"limit": 60, "step": 5, "going_on": "the launch goes on"}])

    def test_the_app_end_asks_only_after_a_slow_end(self):
        root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")
        with open(os.path.join(root, "App", "AlbumistUITests", "UITestAppEnd.swift"), encoding="utf-8") as f:
            helper = f.read()
        body = helper[helper.index("static func launch(_ app: XCUIApplication"):]
        body = body[:body.index("\n    }\n")]
        self.assertIn("if let took = lastEnd, took >= slowEnd { settleAfterSlowEnd(took) }", body)
        self.assertLess(body.index("end(app"), body.index("settleAfterSlowEnd"))
        self.assertLess(body.index("settleAfterSlowEnd"), body.index("justBefore()"),
                        "the launch clock is taken after the wait, so the process start is measured from the launch")
        self.assertIn("static let slowEnd: TimeInterval = 8", helper)
        self.assertIn('print("UI_HOST_SETTLE \\(answer)")', helper)
        self.assertIn('"uitest-host-answer-', helper.split("static func settleAfterSlowEnd", 1)[1])


class LateLaunchTests(unittest.TestCase):
    """Rule of 26.11.: a launch the simulator started 30 s or more late, with no crash report,
    is repeated once on a fresh simulator; anything else stays red."""

    def test_late_process_start_is_repeated_once(self):
        verdict, reasons = ui_tests.decide(65, LATE_LAUNCH, bundle=["result bundle: Failed to launch <XCUIApplicationImpl: 0x1 app>"])
        self.assertEqual(verdict, "retry")
        self.assertIn("110 s after the launch request", reasons[0])

    def test_a_crash_report_keeps_it_red(self):
        verdict, _ = ui_tests.decide(65, LATE_LAUNCH, crash_reports=["/x/Albumist-2026.ips"])
        self.assertEqual(verdict, "fail")

    def test_a_quick_process_start_is_the_apps_side(self):
        quick = LATE_LAUNCH.replace("started 00:22:51.6 UTC", "started 00:21:10.0 UTC")
        self.assertEqual(ui_tests.decide(65, quick)[0], "fail")

    def test_no_process_line_keeps_it_red(self):
        missing = "\n".join(l for l in LATE_LAUNCH.splitlines() if "app process" not in l)
        self.assertEqual(ui_tests.decide(65, missing)[0], "fail")

    def test_another_failure_in_the_pass_keeps_it_red(self):
        other = LATE_LAUNCH + "/x/A.swift:9: error: -[AlbumistUITests.AlbumistFlowUITests test3_TapThroughSweep] : XCTAssertTrue failed - no plan\n"
        self.assertEqual(ui_tests.decide(65, other)[0], "fail")

    def test_any_other_reason_in_the_log_keeps_it_red(self):
        for extra in ("A11Y_FAIL contrast light overview: 2 findings", "UI_HANG pass first: X/y still running",
                      "Fatal error: Unexpectedly found nil", "/x/A.swift:3: Test x() recorded an issue at A.swift:3"):
            with self.subTest(extra=extra):
                self.assertEqual(ui_tests.decide(65, LATE_LAUNCH + extra + "\n")[0], "fail")

    def test_another_finding_in_the_result_bundle_keeps_it_red(self):
        verdict, _ = ui_tests.decide(65, LATE_LAUNCH, bundle=["result bundle: XCTAssertTrue failed - no plan"])
        self.assertEqual(verdict, "fail")


class NeverAtRestTests(unittest.TestCase):
    """XCTest waits up to 60 s for an app that does not come to rest: seen in the log and counted per test (23.12.2026)."""

    LOG = """\
Test Case '-[AlbumistUITests.AlbumistFlowUITests test1d_TripWorkshop]' started.
    t =     1.20s     Wait for app.albumist.ios to idle
Test Case '-[AlbumistUITests.AlbumistFlowUITests test1d_TripWorkshop]' passed (266.000 seconds).
Test Case '-[AlbumistUITests.AlbumistFlowUITests test1e_AdjustShowsWhereThePhotosGo]' started.
    t =   147.39s     App animations complete notification not received, will attempt to continue.
    t =   269.48s     App animations complete notification not received, will attempt to continue.
    t =   391.80s     App event loop idle notification not received, will attempt to continue.
Test Case '-[AlbumistUITests.AlbumistFlowUITests test1e_AdjustShowsWhereThePhotosGo]' passed (401.000 seconds).
"""

    def test_each_wait_is_in_the_report_and_counted_per_test(self):
        with contextlib.redirect_stdout(io.StringIO()) as out:
            ui_tests.report(self.LOG, 0, "first")
        printed = out.getvalue()
        self.assertEqual(printed.count("notification not received, will attempt to continue"), 3)
        self.assertNotIn("Wait for app.albumist.ios", printed)
        self.assertIn("UI_NEVER_AT_REST AlbumistFlowUITests.test1e_AdjustShowsWhereThePhotosGo "
                      "animations complete 2, event loop idle 1\n", printed)
        self.assertNotIn("UI_NEVER_AT_REST AlbumistFlowUITests.test1d", printed)

    def test_an_app_at_rest_leaves_no_line(self):
        self.assertEqual(ui_tests.never_at_rest(self.LOG.split("Test Case '-[AlbumistUITests.AlbumistFlowUITests test1e")[0]), [])


class CrashSummaryTests(unittest.TestCase):
    """Device test03 in UI run 46231233600 (job 141247987362): SIGSEGV on thread 21 while the
    main thread loaded an accessibility bundle; the first 6000 characters held only part of the
    main thread, so the crash could not be placed. The summary names the faulting thread."""

    @staticmethod
    def report(**body) -> str:
        header = json.dumps({"app_name": "Albumist", "bug_type": "309"})
        main = {"frames": [{"imageIndex": 1, "symbol": "NSClassFromString", "symbolLocation": 12}] * 40}
        filler = [{"frames": [{"imageIndex": 1, "symbol": "mach_msg2_trap"}]} for _ in range(20)]
        crashed = {"name": "worker", "queue": "com.apple.root.default-qos",
                   "frames": [{"imageIndex": 0, "symbol": "AppModel.thing()", "symbolLocation": 300},
                              {"imageIndex": 2, "imageOffset": 4242}]}
        content = {"exception": {"type": "EXC_BAD_ACCESS", "signal": "SIGSEGV", "subtype": "KERN_INVALID_ADDRESS at 0x000000000000012c"},
                   "termination": {"namespace": "SIGNAL", "indicator": "Segmentation fault: 11"},
                   "faultingThread": 21, "threads": [main] + filler + [crashed],
                   "usedImages": [{"name": "Albumist.debug.dylib"}, {"name": "Foundation"}, {"path": "/x/libsystem"}]}
        content.update(body)
        return header + "\n" + json.dumps(content, indent=2)

    def test_the_faulting_thread_is_named_with_its_frames_although_it_is_not_the_main_thread(self):
        text = self.report()
        self.assertNotIn("AppModel.thing", text[:6000])  # the old head would not have shown it
        lines = ui_tests.crash_summary(text)
        self.assertIn("exception EXC_BAD_ACCESS SIGSEGV KERN_INVALID_ADDRESS at 0x000000000000012c", lines)
        self.assertIn("termination SIGNAL Segmentation fault: 11", lines)
        self.assertIn("faulting thread 21 name worker queue com.apple.root.default-qos", lines)
        self.assertIn("  0 Albumist.debug.dylib AppModel.thing() + 300", lines)
        self.assertIn("  1 /x/libsystem +4242", lines)

    def test_the_last_exception_backtrace_and_asi_are_kept_and_frames_are_capped(self):
        frames = [{"imageIndex": 1, "symbol": f"f{n}"} for n in range(40)]
        lines = ui_tests.crash_summary(self.report(lastExceptionBacktrace=frames, asi={"libsystem_c.dylib": ["abort() called"]}))
        self.assertTrue(any(line.startswith("asi ") and "abort() called" in line for line in lines))
        start = lines.index("last exception backtrace")
        self.assertEqual(lines[start + 1:], [f"  {n} Foundation f{n}" for n in range(ui_tests.CRASH_FRAMES)])

    def test_text_that_is_no_ips_report_gives_nothing(self):
        for text in ["", "Incident Identifier: X\nProcess: Albumist", '{"a": 1}\n{"threads": "no list"}', '{}\n[1, 2]',
                     "{}\n{broken"]:
            self.assertEqual(ui_tests.crash_summary(text), [], text)

    def test_a_faulting_thread_out_of_range_still_gives_the_exception(self):
        lines = ui_tests.crash_summary(self.report(faultingThread=99))
        self.assertTrue(lines[0].startswith("exception EXC_BAD_ACCESS"))
        self.assertFalse(any(line.startswith("faulting thread") for line in lines))

    def test_the_report_prints_the_summary_before_the_head(self):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "Albumist-2026-11-29-062637.ips")
            with open(path, "w", encoding="utf-8") as f:
                f.write(self.report())
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                ui_tests.print_crash_reports([path], "device first")
        printed = out.getvalue().splitlines()
        first_head = next(n for n, line in enumerate(printed) if line.startswith("UI_CRASH "))
        summary = [n for n, line in enumerate(printed) if line.startswith("UI_CRASH_SUMMARY ")]
        self.assertTrue(summary and max(summary) < first_head)
        self.assertIn("UI_CRASH_SUMMARY faulting thread 21 name worker queue com.apple.root.default-qos", printed)

    def test_wrongly_typed_fields_never_raise(self):
        # A damaged or foreign report: no summary, but the run goes on (second review of 976b084).
        for body in [{"exception": "x"}, {"termination": [1]}, {"usedImages": 3}, {"threads": [{"frames": {"a": 1}}], "faultingThread": 0},
                     {"threads": [{"frames": 7}], "faultingThread": 0}, {"lastExceptionBacktrace": {"a": 1}}, {"lastExceptionBacktrace": 5}]:
            self.assertIsInstance(ui_tests.crash_summary(self.report(**body)), list, body)
        self.assertEqual(ui_tests.crash_summary("{}\n" + "[" * 100_000 + "]" * 100_000), [])



class DemoTapAtRestTests(unittest.TestCase):
    """TestFlight run 47446098124 (release smoke): the test tapped "Beispiel-Mediathek anlegen" while
    the analysis of the simulator's own photos grew the start page above the button (the row of
    photos). The tap was aimed at the button's place before that, landed on the demo card's title
    (screen recording of the test), seeded nothing, and the test waited out its 900 s. The onboarding
    helper taps the demo button only through `tapDemoAtRest`: the analysis at rest first, then the
    button brought clear of the tab bar, then the tap."""

    PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..",
                        "App", "AlbumistUITests", "UITestOnboarding.swift")

    @staticmethod
    def body(code: str, signature: str) -> str:
        """The braces' content of the function that starts with `signature` in `code`."""
        start = code.index(signature)
        j = code.index("{", start) + 1
        depth = 1
        begin = j
        while depth:
            depth += {"{": 1, "}": -1}.get(code[j], 0)
            j += 1
        return code[begin:j - 1]

    def code(self) -> str:
        with open(self.PATH, encoding="utf-8") as f:
            return ui_groups.strip_swift(f.read())

    def test_the_demo_button_is_tapped_only_once_the_start_page_is_at_rest(self):
        code = self.code()
        self.assertEqual(code.count("demo.tap()"), 1, "the demo button is tapped outside tapDemoAtRest")
        body = self.body(code, "static func tapDemoAtRest(")
        self.assertLess(body.index("guard demoAtRest(app, demo, in: test) else { return }"), body.index("demo.tap()"))
        body = self.body(code, "static func demoAtRest(")
        rest = body.index("waitStable(timeout: 300) { analysisIdle(app) }")
        gone = body.index("guard demo.exists else {")
        reach = body.index("UITestScreens.Cards.reach(demo, in: app)")
        self.assertLess(rest, gone)
        self.assertLess(gone, reach)

    # The first tap on the demo button in every UI test file: `tap(demo, "...")`, the flow tests'
    # `tapDemoUnlessSeeded(demo)` and a plain `demo.tap()` (string texts are blanked by strip_swift).
    DEMO_TAP = re.compile(r"(?<![\w.])tap\(demo, |tapDemoUnlessSeeded\(demo\)|(?<![\w.])demo\.tap\(\)")

    def test_every_demo_tap_in_the_ui_tests_waits_for_the_start_page_at_rest(self):
        # Z119, the other places (handover 9.12.): the accessibility audit's onboardAndSeed, the
        # search tests, `prepare` of the flow and device tests and the map tests' seeding tapped the
        # button right after the onboarding, while the analysis of the simulator's own photos could
        # still grow the page.
        # Each tap now follows `UITestOnboarding.demoAtRest` in the two lines above. One exception:
        # AlbumistFlowUITests test1 taps only after the empty-library hint, which shows once the
        # first analysis is done.
        folder = os.path.dirname(self.PATH)
        checked = {}
        for name in sorted(os.listdir(folder)):
            if not name.endswith(".swift"):
                continue
            with open(os.path.join(folder, name), encoding="utf-8") as f:
                code = ui_groups.strip_swift(f.read())
            skip = []
            for helper in ("func tapDemoAtRest(", "func tapDemoUnlessSeeded("):
                if helper in code:
                    start = code.index(helper)
                    skip.append((start, start + len(self.body(code, helper)) + len(helper) + 200))
            for match in self.DEMO_TAP.finditer(code):
                if any(a <= match.start() < b for a, b in skip):
                    continue
                line = code.count("\n", 0, match.start()) + 1
                start = match.start()
                for _ in range(3):  # the statement's own line and up to two lines above it
                    start = max(0, code.rfind("\n", 0, start))
                before = code[start:match.start()]
                at_rest = "UITestOnboarding.demoAtRest(app, demo, in: " in before
                after_hint = "hint.waitUntilExists(" in code[max(0, match.start() - 1500):match.start()]
                self.assertTrue(at_rest or after_hint, f"{name}:{line}: the demo button is tapped without waiting for rest")
                checked[f"{name}:{line}"] = "rest" if at_rest else "hint"
        self.assertEqual(sorted(name.split(":")[0] for name, how in checked.items() if how == "rest"),
                         ["AccessibilityUITests.swift", "AlbumistFlowUITests.swift", "DeviceConditionUITests.swift",
                          "SearchUITests.swift", "WorldMapUITests.swift"], checked)
        self.assertEqual([name.split(":")[0] for name, how in checked.items() if how == "hint"], ["AlbumistFlowUITests.swift"], checked)

    def test_both_ways_to_the_demo_library_tap_at_rest(self):
        # The onboarding of a fresh simulator, and an app past the onboarding that still offers it.
        body = self.body(self.code(), "static func completeIfNeeded(")
        self.assertEqual(body.count("tapDemoAtRest(app, demo, in: test)"), 2)
        self.assertNotIn("demo.tap()", body)


if __name__ == "__main__":
    unittest.main()
