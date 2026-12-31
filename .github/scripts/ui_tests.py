"""Runs one group of UI tests on its own simulator, and repeats only what the simulator lost.

Every UI job (ui.yml) uses this script, so all of them treat a failure the same way:

  pick  --device pro|se
      Prints the UDID of the simulator for the job, both pinned in .github/toolchain.json: the
      image's iPhone Pro ("pro", the screenshots of the UI flow) or a newly created iPhone SE
      ("se", the small iPhone of the accessibility tests), on the pinned runtime. No fallback.
  boot  --udid U [--reduce-motion] [--ready-file F]
      Boots the simulator (three attempts: CoreSimulator on the hosted Macs sometimes aborts
      the first bootstatus), grants photo access, fixes the status bar and writes the
      accessibility settings. With --ready-file it writes "ok" or "failed" there at the end,
      so the boot can run in the background while the build products are downloaded.
  run   --udid U --name N (--xctestrun F | --project P --scheme S) [--only T]... [--skip T]...
        [--reduce-motion] [--increase-contrast] [--video F] [--out DIR] [--deadline EPOCH]
      Runs the tests (T is "Class" or "Class/testMethod" of AlbumistUITests), prints the
      report lines for the log (steps, screenshots, accessibility findings, restart context,
      crash reports, SwiftUI runtime warnings), a last line "UI_RESULT NAME pass|fail|infra"
      (ui_evidence.py reads it) and exits with the result: 0, 1, or 75 when every pass failed
      on the simulator or XCTest alone (no test result; it writes DIR/no-test-result, and
      ui.yml fails the job in "No test result (simulator or XCTest failed in every pass)",
      which ui_evidence.py counts as no result rather than red). While a pass runs, the Mac
      answers the tests' request lines in the log (class HostGrants; xcodebuild gets
      TEST_RUNNER_ALBUMIST_HOST_HELPER=1, so the tests know someone answers): a test that reset
      the photo access (the CI simulator then answers "denied" without asking) prints
      UI_HOST_GRANT_PHOTOS [<answer file>], and the access is given back (`simctl privacy grant`;
      then "granted" or "failed" is written to the test's answer file, `write_host_answer`); a device
      test about to launch the app again prints "UI_HOST_TERMINATE_APP <epoch second> [<pid>]
      [<answer file>]", and the running app is ended by the Mac instead of XCTest's terminate, which failed on an
      idle app in UI run 44446270757 (test07): with the app's process id exactly that process
      (SIGTERM, then SIGKILL; `end_app_process`), without it with `simctl terminate`, and
      "ended" or "not ended" is written to the answer file. The test only reads the app's state
      meanwhile and ends it through XCTest itself after 60 s, or soon after "ended" when XCTest
      still reads the app as running; a request older than 30 s (or
      without its second) is not answered any more, and a call that timed out is not repeated
      (`terminate_app`), so the Mac's end does not land on the next launch.
  settle --udid U [--limit S]
      Waits like every pass does before its first test (`settle`, below) and always exits 0;
      ci.yml's "Fresh simulator" step uses it after its boot.
  classify LOG [--status N] [--crash-report F]... [--bundle-json F] [--earlier FIRST_LOG]
      Prints what `run` would decide for a finished pass (for trying the rules on a log;
      without --bundle-json the result bundle counts as clean). For a repeat, --earlier names
      the log of the group's first pass, as `run` passes it (a test that passed there counts).

The retry rule (`decide`): a pass that failed is repeated ONCE, on a simulator that is shut
down, ERASED (app, photos, the runner's marker files) and booted and prepared again like a
new one, and only for the tests that did not pass (-only-testing as before, plus
-skip-testing for every test that passed), when all of these hold:
  - the log (or a simctl call right after the pass) shows an explicit failure of the
    simulator service or of the test runner before it ran a test: "Error returned in reply
    from CoreSimulatorService", "CoreSimulatorService: Connection interrupted", "Timed out
    waiting for AX loaded notification", "failed to initialize for UI testing", "Failed to
    install or launch the test runner", "Failed to establish communication with the test
    runner", "device is not booted", a runner stopped with SIGTERM before its first test.
    "Restarting after unexpected exit, crash, or test timeout" alone is NOT enough: it is
    also what an app hang or crash looks like;
  - no log line points at the app or the tests: no failed test case or suite, no ": error:"
    line (other than the infrastructure lines above; but a test's own ": error: -[...]", a
    "Test Case ... failed" or a crash other than SIGTERM counts even when it quotes one), no
    recorded issue, no A11Y_FAIL, no "Fatal error", "Crash:", "crashed", "Test crashed with signal ..." (other than the SIGTERM
    above) or "execution time allowance";
  - no crash report of the app or the test runner (~/Library/Logs/DiagnosticReports/Albumist*)
    was written during the pass (other than the one XCTest's stop of a stalled runner writes, `stall_report`);
  - the result bundle agrees: no test case failed with a message other than the
    infrastructure ones above, no issue outside a test, and it can be read at all (a JSON
    object with a list "testNodes").
A crash of XCTest's daemon testmanagerd during a test ("Critical process testmanagerd crashed",
the app lost with it; `daemon_crash`) also counts as such a failure: the failure lines it caused
are taken out, anything else still counts, and the tests that did not pass are repeated. That
goes beyond "a simulator failure before the first test": a test that had already started is
run again (decision of 18.11.2026, for the owner to confirm; docs/TESTFLIGHT.md). It is counted
(FLAKY_RETRY with the reason, also "app lost + daemon crash in <test>" when the app was lost in
that test without a crash report), and if the daemon crashes again in the same test in the
repeat, the group is red (likely app-caused, e.g. a huge accessibility tree).
A pass still running at --deadline (the job's time limit minus a margin, ui.yml) is stopped:
with a test still running a hang, red, never repeated (UI_HANG); with none running (between
tests, before the first) a deadline line that counts as infrastructure (UI_DEADLINE). A repeat
is not started with less than 30 min left (10 min after the erase): then no result. While a pass runs, failed test cases and ": error: -["
lines are echoed into the job log at once (UI_LIVE), so a cancel after a failure stays red.
Before every pass (first and repeat) `settle` waits up to 5 min until the simulator answers a
trivial process (launchctl) twice in a row in under 2 s (the Mac is starved after the boot; SIM_SETTLE with
the load, SIM_TOP), never into the 10 min a repeat keeps; then the pass starts anyway. No test
is repeated for it.
A watchdog (class Watchdog) stops a pass early when the simulator leaves "Booted" before
the first test started (two checks 20 s apart); the UI_WATCHDOG line it leaves in the log is
one of the infrastructure failures above, and the stop counts as FLAKY_BOOT. It never stops a
pass in which a test has started (the log is read again right before the stop, so a test that
started while simctl was being asked counts too).
Anything else is never repeated: a real failure stays red. That includes XCTest losing the
app at a launch ("Application ... does not have a process ID", device test 04 of UI run
44066730498): it is not repeated (one exception below), but the verdict says which side it points at
(`lost_app_at_launch`), from the crash reports and the app's own launch record (the device,
accessibility and map tests print "UI_FACT app process P started T UTC" from the file the app writes at launch):
a crash report means the app crashed; a process that started 30 s or more after the test's
"UI_FACT clock T launch" means the simulator began the launch late (simulator/XCTest side);
a process that started at once means the app itself did not come up in time (app side);
without a record of a new process the cause stays open. The exception (Z4, 27.11.,
`lost_while_up`): when that loss is the pass's only failure, no crash report was written and the
app's own record shows it in the foreground within 60 s of the launch request, without a long
stall, staying there until the next test's end of the app ended that same process, XCTest lost
an app that had come up; the pass is repeated once on a fresh simulator, counted,
and a red repeat is red. After an end of the app that took 8 s or more, the test also asks the
Mac to wait for the simulator before the launch (UI_HOST_SETTLE). A pass that ran no test at all
fails (a renamed test would otherwise make an empty, green selection), and so does a group in
which no test passed because every test skipped itself (XCTSkip; G5-08), and a repeat whose
selection would be empty is not started (only possible when every --only entry is a single
test; a class or skip-only selection always starts the repeat, see `retry_arguments`). Both passes keep their own log and result bundle
(NAME.xcresult, NAME-retry.xcresult); the screenshots of the tests that passed in the first
pass are printed from its log.
"""
from __future__ import annotations

import argparse
import contextlib
import glob
import json
import os
import re
import signal
import subprocess
import sys
import tempfile
import threading
import time

import standstill

TARGET = "AlbumistUITests"
BUNDLE_ID = "app.albumist.ios"

# Lines of the xcodebuild log that go into the job log. PREVIEW_JPEG lines carry the
# screenshots (the gallery is built from them), A11Y_ lines the accessibility findings.
REPORT = re.compile(r"error:|UI_STEP|UI_SWEEP|UI_TIMING|UI_PERF|UI_FACT|UI_HOST|UI_STRESS|UI_FLAKY|A11Y_|PREVIEW_JPEG|Test Case|Executed|\*\* |"
                    r"Testing failed|Fatal error|crashed|Restarting after|unexpected exit|encountered an error|"
                    r"notification not received, will attempt to continue")
REPORT_LIMIT = 15000

# XCTest waits up to 60 s for the app to come to rest before and after each touch, and then says so ("App animations
# complete notification not received, will attempt to continue.", Apple forum 74466). Measured on six full runs
# (17.-22.12.2026): test1e stood still for three minutes in four of them, right on a trip's page. Counted per test.
NEVER_AT_REST = re.compile(r"\bApp (.+?) notification not received, will attempt to continue")

# Explicit failures of the simulator service or of the test runner before its first test
# (seen on the hosted Macs, Nov 2026). Matched per line.
INFRA = [
    (re.compile(r"Error returned in reply from CoreSimulatorService|CoreSimulatorService: Connection (?:interrupted|invalid)"),
     "CoreSimulatorService connection lost"),
    (re.compile(r"Timed out waiting for AX loaded notification"), "AX loaded notification timed out"),
    (re.compile(r"failed to initialize for UI testing", re.I), "test runner failed to initialize"),
    (re.compile(r"Failed to install or launch the test runner"), "test runner not installed or launched"),
    (re.compile(r"Failed to establish communication with the test runner"), "no connection to the test runner"),
    (re.compile(r"Test runner exited before starting test execution"), "test runner exited before the tests"),
    (re.compile(r"test runner hung before establishing connection", re.I), "test runner hung before connecting"),
    (re.compile(r"\bdevice is not booted\b"), "simulator not booted"),
    # SIGTERM to a runner that had not started a test yet (the simulator was going away).
    (re.compile(r"Test crashed with signal term (?:before establishing connection|while preparing to run tests)"),
     "test runner stopped before the tests"),
    # Put in by `runner_hung` (decide): XCTest waited RUNNER_HUNG_AFTER s or more for a runner
    # that never started a test and then stopped it with SIGABRT (flow-other, job 141057598167,
    # load 687: "Running tests..." then 900 s nothing). Only then; any other abrt stays real.
    (re.compile(r"test runner hung before its first test \(XCTest stopped it\)"), "test runner hung before the tests"),  # RUNNER_HUNG_REASON
    # Written by this script's watchdog (run_pass): the simulator left "Booted" before the first
    # test started, so the pass was stopped instead of waiting for xcodebuild to notice.
    (re.compile(r"^UI_WATCHDOG simulator \S+ left Booted"), "simulator shut down before the tests (watchdog)"),
    # Written by run_pass: the deadline came while no test was running (between tests, before
    # the first one, xcodebuild winding up): the time ran out, not a test.
    (re.compile(r"^UI_DEADLINE\b"), "pass stopped at the job's deadline with no test running"),
]

# Anything here is about the app or the tests: never repeated. Matched per line, on lines
# that are not one of the infrastructure lines above.
REAL = [
    (re.compile(r"Test [Cc]ase '.*' failed"), "a test failed"),
    (re.compile(r"Test Suite '.*' failed"), "a test suite failed"),
    (re.compile(r": error:"), "an error was recorded"),
    (re.compile(r"recorded an issue"), "an issue was recorded"),
    (re.compile(r"with [1-9]\d* failures?\b"), "failures counted"),
    (re.compile(r"\bA11Y_FAIL\b"), "accessibility finding"),
    (re.compile(r"Fatal error"), "Swift runtime error (Fatal error)"),
    (re.compile(r"Test crashed with signal"), "a test crashed"),
    (re.compile(r"\bCrash:"), "a crash"),
    (re.compile(r"\bcrashed\b", re.I), "something crashed"),
    (re.compile(r"execution time allowance"), "a test ran out of time"),
    # Written by run_pass when a test was still running at the job's deadline (--deadline): a
    # hang is a finding (the app or a test never got done), never repeated.
    (re.compile(r"^UI_HANG\b"), "hang: the pass did not end before the job's deadline"),
    (re.compile(r"\*\* (?:TEST )?BUILD FAILED \*\*"), "build failed"),
]

# A test's own failure, even on a line that also quotes one of the infrastructure messages
# (an assertion whose text contains a CoreSimulatorService error is still an assertion).
STRONG_REAL = [
    (re.compile(r": error: -\["), "an error was recorded"),
    (re.compile(r"Test [Cc]ase .* failed"), "a test failed"),
    (re.compile(r"Test crashed with signal (?!term)"), "a test crashed"),
]

# XCTest's daemon testmanagerd crashed (UI run 44202318875 attempt 2, job 134494213854: SIGSEGV
# in com.apple.testmanagerd, responsible process SimulatorTrampoline). The test that was running
# then fails with "Lost connection to the application" and "Critical process testmanagerd
# crashed", and the runner restarts. That is the simulator's XCTest side, not the app: those
# lines, that test's "failed" line and the failure counts are taken out before the log is
# judged (daemon_crash); anything else that failed still counts, and so does a crash report of
# the app. The tests that did not pass run once more like after a simulator failure.
DAEMON_CRASH = re.compile(r"Critical process testmanagerd crashed")
# A testmanagerd crash in a test whose app was lost too, with no app crash report: still repeated,
# but named in the reasons (and so in the flaky record) as "app lost + daemon crash".
APP_LOST = re.compile(r"Lost connection to the application|does not have a process ID|is not running")
DAEMON_LOST = re.compile(r"Critical process testmanagerd crashed|Lost connection to the application"
                         r"|Couldn.t communicate with a helper application")
ERROR_OF = re.compile(r": error: -\[\w+\.(\w+) (\w+)\] : ")
FAILED_CASE = re.compile(r"Test [Cc]ase '-\[\w+\.(\w+) (\w+)\]' failed")
AGGREGATE = re.compile(r"Test Suite '.*' failed|with [1-9]\d* failures?\b")

# Echoed into the job log while a pass runs (HostGrants.check).
LIVE = re.compile(r"Test [Cc]ase '.*' failed|: error: -\[")
# Characters of such a line in its copy at once (UI_LIVE); the pass's report prints the whole line (ui_evidence.py).
LIVE_CUT = 400

# Lines that carry data, not messages (base64 screenshots and video).
DATA_LINE = re.compile(r"PREVIEW_JPEG|UI_VIDEO_B64")

CASE = re.compile(r"Test Case '-\[(?:[\w]+)\.(\w+) (\w+)\]' (passed|failed|skipped)")
STARTED = re.compile(r"Test Case '-\[\w+\.\w+ \w+\]' started")
# Written by `run` when every pass failed on the simulator or XCTest alone, so the group has no
# test result (exit NO_TEST_EXIT): the workflow fails the job in a step of its own, and
# ui_evidence.py counts it neither green nor red.
NO_TEST_RESULT = "no-test-result"
# A repeat needs an erase and boot (up to ~25 min seen) and its tests: not started with less than
# this left before --deadline, nor after an erase that left less than RETRY_AFTER_RESET. The
# group then has no result (exit NO_TEST_EXIT) instead of a repeat cut off as a hang.
RETRY_BEFORE_RESET = 30 * 60
RETRY_AFTER_RESET = 10 * 60
NO_TEST_EXIT = 75
PASSED = ("Passed", "Skipped", "Expected Failure")


# ---------------------------------------------------------------------------------------------
# The decision (pure functions; unit tests in tests/test_ui_tests.py)


def finished_tests(log: str) -> dict[str, str]:
    """{"Class/test": "passed" | "failed" | "skipped"} from the XCTest lines of a log."""
    result: dict[str, str] = {}
    for cls, test, state in CASE.findall(log):
        name = f"{cls}/{test}"
        if result.get(name) != "failed":
            result[name] = state
    return result


def is_infra(line: str) -> list[str]:
    return [reason for pattern, reason in INFRA if pattern.search(line)]


def strong_real(line: str) -> list[str]:
    """Reasons from STRONG_REAL: these count even on a line that is also an infrastructure line."""
    return [reason for pattern, reason in STRONG_REAL if pattern.search(line)]


def scan(text: str) -> tuple[list[str], list[str]]:
    """(real reasons, infrastructure reasons) found in a log, line by line."""
    real: list[str] = []
    infra: list[str] = []
    for line in text.splitlines():
        if DATA_LINE.search(line):
            continue
        real += [reason for reason in strong_real(line) if reason not in real]
        found = is_infra(line)
        if found:
            infra += [r for r in found if r not in infra]
            continue
        real += [reason for pattern, reason in REAL if pattern.search(line) and reason not in real]
    return real, infra


def bundle_findings(tests: dict) -> list[str]:
    """Problems in `xcresulttool get test-results tests` output that are not the simulator's:
    any failure message that is not an infrastructure line (or that is one but also names a
    test's own failure, STRONG_REAL), and any test case that did not pass without saying why.
    Tests that never started are not in the bundle."""
    findings: list[str] = []

    def children(node: dict) -> list[dict]:
        found = node.get("children") or []
        return [child for child in found if isinstance(child, dict)] if isinstance(found, list) else []

    def messages(node: dict) -> list[str]:
        found = []
        for child in children(node):
            if child.get("nodeType") == "Failure Message":
                found.append(child.get("name", ""))
            found += messages(child)
        return found

    def walk(node: dict) -> None:
        kind = node.get("nodeType")
        if kind == "Failure Message":
            text = node.get("name", "")
            if strong_real(text) or not is_infra(text):
                findings.append(f"result bundle: {text[:200]}")
        if kind == "Test Case" and node.get("result") not in PASSED and not messages(node):
            findings.append(f"result bundle: {node.get('name', '?')} {node.get('result', 'no result')} without a message")
        for child in children(node):
            walk(child)

    for node in children({"children": tests.get("testNodes")}):
        walk(node)
    return findings


LOST_APP = re.compile(r"does not have a process ID")
LAUNCH_CLOCK = re.compile(r"UI_FACT clock (\d\d):(\d\d):(\d\d(?:\.\d)?) launch\b")
APP_PROCESS = re.compile(r"UI_FACT app process (\d+) started (\d\d):(\d\d):(\d\d(?:\.\d)?) UTC")
LATE_START = 30.0
# The app's own record of reaching the screen (UITestLifecycle, read from the file the app writes).
APP_UP = re.compile(r"UI_FACT app lifecycle (?:foreground|active) at (\d\d):(\d\d):(\d\d(?:\.\d)?) UTC")
MAIN_STALL = re.compile(r"UI_FACT main stall (\d+(?:\.\d+)?) s from")
# A stall that never ended leaves only these (the app writes "main stall" when one ends).
MAIN_STACK = re.compile(r"UI_FACT main stack after (\d+(?:\.\d+)?) s of the stall")
APP_LEFT = re.compile(r"UI_FACT app lifecycle (?:resign-active|background)\b")
# A step of the test between the launch and the loss: then it was not lost at the launch.
TEST_STEP = re.compile(r"UI_STEP|UI_FACT clock \S+ wait (?:start|end)")
# Z4 (27.11.): the app came up this soon after the launch request, its main thread never stalled
# this long, and XCTest still lost it minutes later. Seen: up after 15-30 s, stalls of 2.1-2.2 s.
UP_WITHIN = 60.0
UP_STALL_LIMIT = 5.0


def clock_seconds(match: re.Match, first: int) -> float:
    return int(match.group(first)) * 3600 + int(match.group(first + 1)) * 60 + float(match.group(first + 2))


def app_came_up(lines: list[str], index: int) -> tuple[float, float] | None:
    """For the lost app of lines[index]: (s from the launch request to the new process, s to the
    app's first foreground/active) when the app's own record shows that it came up within
    UP_WITHIN s and its main thread never stalled UP_STALL_LIMIT s or more (also a stall that
    never ended, seen only as "main stack after N s"), it never left the screen afterwards, and
    the next test's end of the app (UI_HOST_TERMINATE_APP ... <pid>) ended that same process;
    else None.

    The record is printed after the failure, up to the next test's start; the launch request
    must come right before the failure in the same test, with no test step between them."""
    launch = process = up = None
    for earlier in reversed(lines[:index]):
        if STARTED.search(earlier) or TEST_STEP.search(earlier):
            break
        if launch := LAUNCH_CLOCK.search(earlier):
            break
    ended = False
    for number, later in enumerate(lines[index + 1:]):
        if STARTED.search(later):
            # The same process stayed until the next test's end of the app ended it.
            ended = bool(process) and any(
                (term := HOST_TERMINATE.search(line)) and term.group(2) == process.group(1)
                for line in lines[index + 1 + number:index + 1 + number + 40])
            break
        stall = MAIN_STALL.search(later) or MAIN_STACK.search(later)
        if stall and float(stall.group(1)) >= UP_STALL_LIMIT:
            return None
        process = process or APP_PROCESS.search(later)
        if process and not up:
            up = APP_UP.search(later)
        elif up and APP_LEFT.search(later):
            return None
    if not (launch and process and up and ended):
        return None
    start = (clock_seconds(process, 2) - clock_seconds(launch, 1)) % 86_400
    shown = (clock_seconds(up, 1) - clock_seconds(launch, 1)) % 86_400
    return (start, shown) if start <= shown <= UP_WITHIN else None


def lost_app_at_launch(log: str, crash_reports: list[str] | None = None) -> list[str]:
    """Which side a lost app at a launch points at (see the module text); [] when none was lost.

    Always a reason for "fail" (it is added to the real reasons, never repeated)."""
    def seconds(match: re.Match, first: int) -> float:
        return int(match.group(first)) * 3600 + int(match.group(first + 1)) * 60 + float(match.group(first + 2))

    lines = [line for line in log.splitlines() if not DATA_LINE.search(line)]
    reasons: list[str] = []
    for index, line in enumerate(lines):
        if not (LOST_APP.search(line) and strong_real(line)):
            continue
        launch = None
        for earlier in reversed(lines[:index]):
            if STARTED.search(earlier):
                break
            launch = launch or LAUNCH_CLOCK.search(earlier)
        process = None
        for later in lines[index + 1:]:
            if STARTED.search(later):
                break
            process = process or APP_PROCESS.search(later)
        if crash_reports:
            reason = "XCTest lost the app at a launch, and a crash report was written (app side)"
        elif up := app_came_up(lines, index):
            reason = (f"XCTest lost the app at a launch although the app came up: process after {up[0]:.0f} s, "
                      f"on screen after {up[1]:.0f} s, no crash report (XCTest side)")
        elif launch and process:
            late = (seconds(process, 2) - seconds(launch, 1)) % 86_400
            if late >= LATE_START:
                reason = (f"XCTest lost the app at a launch: no crash report, the simulator started the app "
                          f"process {late:.0f} s after the launch request (simulator/XCTest side)")
            else:
                reason = (f"XCTest lost the app at a launch: the app process started after {late:.0f} s "
                          f"but did not come up (app side)")
        else:
            reason = "XCTest lost the app at a launch: no crash report, no launch record of a new app process (cause open)"
        if reason not in reasons:
            reasons.append(reason)
    return reasons


LAUNCH_FAIL = re.compile(r"Failed to launch <XCUIApplication|Timed out while launching application")
LATE_LAUNCH_REASON = "launch timed out:"


def late_launch(log: str, crash_reports: list[str] | None = None) -> list[str]:
    """A launch that XCTest gave up on because the simulator started the app process late
    (rule of 26.11., coordinator for Fuchs): every failure of the pass is a launch failure, no
    crash report was written, and for each the app process started LATE_START s or more after
    the launch request (UI_FACT clock ... launch, UI_FACT app process ... started). The delay
    then lies before any code of the app ran. Stress run 45722861565: 110 s to the process, 44 s
    more to the app's first code, at load 700-804; in green runs 4-8 s. Such a pass is repeated
    once on a fresh simulator, counted like every repeat; a red repeat is a real finding.
    [] when the picture is not this one."""
    if crash_reports:
        return []
    lines = [line for line in log.splitlines() if not DATA_LINE.search(line)]
    errors = [index for index, line in enumerate(lines) if strong_real(line)]
    if not errors or not all(LAUNCH_FAIL.search(lines[index]) or AGGREGATE.search(lines[index])
                             or FAILED_CASE.search(lines[index]) for index in errors):
        return []
    launches = [index for index in errors if LAUNCH_FAIL.search(lines[index])]
    if not launches:
        return []

    def seconds(match: re.Match, first: int) -> float:
        return int(match.group(first)) * 3600 + int(match.group(first + 1)) * 60 + float(match.group(first + 2))

    reasons = []
    for index in launches:
        launch = process = None
        for earlier in reversed(lines[:index]):
            if STARTED.search(earlier):
                break
            launch = LAUNCH_CLOCK.search(earlier) if launch is None else launch
        for later in lines[index + 1:]:
            # The next launch's process is not this launch's (second review of PR #40: a launch
            # that started none, then a good one, read as one launch 303 s late).
            if STARTED.search(later) or LAUNCH_CLOCK.search(later):
                break
            process = process or APP_PROCESS.search(later)
        if not (launch and process):
            return []
        late = (seconds(process, 2) - seconds(launch, 1)) % 86_400
        if late < LATE_START:
            return []
        reasons.append(f"{LATE_LAUNCH_REASON} the simulator started the app process {late:.0f} s after the launch "
                       f"request, no crash report (simulator side, repeated once)")
    return reasons[:1]


LOST_UP_REASON = "app up, XCTest lost it:"
RUNNER_HUNG_REASON = "test runner hung before the tests"
# Reasons for which a pass is repeated once only; a repeat that is not green is red, never "no result".
# A runner that hangs before its first test again is a finding too (second review of PR #40: a hang
# in the test bundle's own start would hang every time, and "no result" would invite a third run).
ONE_REPEAT = (LATE_LAUNCH_REASON, LOST_UP_REASON, RUNNER_HUNG_REASON)


def lost_while_up(log: str, crash_reports: list[str] | None = None) -> list[str]:
    """XCTest lost the app at a launch ("does not have a process ID") although the app came up
    (Z4, 27.11.): every failure of the pass is such a loss, no crash report was written, and for
    each the app's own record shows its new process and its first foreground/active within
    UP_WITHIN s of the launch request, without a main-thread stall of UP_STALL_LIMIT s
    (`app_came_up`). The app was then on screen for minutes while XCTest still waited for it:
    device test02 in jobs 140195305412 and 140208691916 (PR #29, 26.11.), test07 in job
    139048797216 (25.11.): on screen after 15-30 s, the failure 3-4 min later, load 290-740.
    Each came right after an end of the app that took 11-21 s (median 1.8 s). Such a pass is
    repeated once on a fresh simulator, counted like every repeat; a red repeat is a real
    finding. [] when the picture is not this one."""
    if crash_reports:
        return []
    lines = [line for line in log.splitlines() if not DATA_LINE.search(line)]
    errors = [index for index, line in enumerate(lines) if strong_real(line)]
    lost = [index for index in errors if LOST_APP.search(lines[index]) and ERROR_OF.search(lines[index])]
    if not lost or not all(index in lost or AGGREGATE.search(lines[index]) or FAILED_CASE.search(lines[index])
                           for index in errors):
        return []
    reasons = []
    for index in lost:
        up = app_came_up(lines, index)
        if up is None:
            return []
        reasons.append(f"{LOST_UP_REASON} the app's process started {up[0]:.0f} s and its screen {up[1]:.0f} s "
                       f"after the launch request, no crash report (XCTest side, repeated once)")
    return reasons[:1]


def daemon_crash_tests(log: str) -> set[tuple[str, str]]:
    """(class, test) of each test in which testmanagerd crashed."""
    hit = set()
    for line in log.splitlines():
        match = ERROR_OF.search(line)
        if match and DAEMON_CRASH.search(line):
            hit.add(match.groups())
    return hit


def daemon_crash(log: str, bundle: list[str]) -> tuple[str, list[str], list[str]]:
    """(log, bundle findings, reasons) with the failure that a crash of testmanagerd caused taken
    out (see DAEMON_CRASH); unchanged and [] when it did not crash."""
    lines = log.splitlines()
    if not any(DAEMON_CRASH.search(line) for line in lines):
        return log, bundle, []
    hit = daemon_crash_tests(log)
    lost = sorted({e.groups() for line in lines if (e := ERROR_OF.search(line)) and e.groups() in hit
                   and APP_LOST.search(line)})
    reasons = ["XCTest daemon testmanagerd crashed"]
    if lost:
        reasons.append("app lost + daemon crash in " + ", ".join(f"{c}/{t}" for c, t in lost)
                       + " (no app crash report)")
    kept = []
    for line in lines:
        error, failed = ERROR_OF.search(line), FAILED_CASE.search(line)
        if DAEMON_CRASH.search(line) or AGGREGATE.search(line):
            continue  # the counts sum up the "failed" lines; another failure has its own line
        if error and error.groups() in hit and DAEMON_LOST.search(line):
            continue
        if failed and failed.groups() in hit:
            continue
        kept.append(line)
    return "\n".join(kept), [b for b in bundle if not DAEMON_LOST.search(b)], reasons


RUNNER_ABRT = re.compile(r"Test crashed with signal abrt (?:before establishing connection|while preparing to run tests)")
RUNNER_WAIT = re.compile(r"IDETestOperationsObserverDebug: (\d+(?:\.\d+)?) elapsed -- Testing started completed")
RUNNER_HUNG_AFTER = 600
# Xcode 27.2 stops the same runner sooner and words it otherwise (Z539, undo, job 159276752846, 24.12.2026, load 375-600: the runner
# launched at 07:09:44, the report at 07:12:04, xcodebuild done after 317 s): XCTest's own watch over a wait that does not end
# (`handleStalledWait`) ended it. The line itself names the stall; xcodebuild's whole time only has to be RUNNER_STALLED_AFTER s or
# more, so that a runner that gives up at once stays red.
RUNNER_STALLED = re.compile(r"The test runner crashed while preparing to run tests: AlbumistUITests-Runner at "
                            r"-\[XCTWaiter\(StallHandling\) handleStalledWait:\]")
RUNNER_STALLED_AFTER = 120
# A test class's suite that started (its class setUp is test code); "All tests" and the bundle's
# own suite start before any test code runs.
SUITE_STARTED = re.compile(r"Test Suite '(?!All tests'|Selected tests'|AlbumistUITests\.xctest')[^']+' started")
RUNNER_HUNG_LINE = "test runner hung before its first test (XCTest stopped it)"

# B-R1-13 (2.12.2026, from patch 15 of ChatGPT's review): exit status 0 alone is not green. xcodebuild ends 0 only when
# every test passed (it is not told to retry failures), so a pass whose own log says otherwise is red, never repeated:
# a test case that failed, a suite that failed, a count of failures, "** TEST FAILED **", a test that started and never
# ended. An expected failure (XCTExpectFailure, e.g. AccessibilityUITests.audit) is none of these: XCTest writes
# "<file>:<line>: Expected failure in -[...]", the test passes, and the summary counts no failure ("with 0 failures (0
# unexpected)"; "unexpected" counts thrown errors and exceptions, not expected failures).
ZERO_EXIT_RED = re.compile(r"Test Suite '.*' failed|\b[1-9]\d* failures? \(\d+ unexpected\)|^\s*\*\* TEST (?:EXECUTE )?FAILED \*\*\s*$")


def zero_exit_red(log: str) -> list[str]:
    """Why a pass with exit status 0 is red after all (ZERO_EXIT_RED), or [] when its log agrees."""
    reasons = []
    failed = sorted(name for name, state in finished_tests(log).items() if state == "failed")
    if failed:
        reasons.append(f"exit status 0, but a test failed: {', '.join(failed)}")
    said = next((line.strip() for line in log.splitlines() if not DATA_LINE.search(line) and ZERO_EXIT_RED.search(line)), None)
    if said:
        reasons.append(f"exit status 0, but the log says: {said[:200]}")
    unfinished = running_test(log)
    if unfinished:
        reasons.append(f"exit status 0, but {unfinished} started and never ended")
    return reasons


def stall_report(path: str) -> bool:
    """Whether the crash report at `path` is the one XCTest's stop of a stalled runner writes (Z539): the runner's own, SIGABRT, with
    `handleStalledWait` on the faulting thread. One that cannot be read, or of anything else, is not."""
    if not os.path.basename(path).startswith("AlbumistUITests-Runner"):
        return False
    try:
        with open(path, encoding="utf-8", errors="replace") as report_file:
            lines = crash_summary(report_file.read())
    except OSError:
        return False
    # The frames of an exception's backtrace are another cause.
    return ("exception EXC_CRASH SIGABRT" in lines and "last exception backtrace" not in lines
            and any(re.search(r"XCTestCore -\[XCTWaiter\(StallHandling\) handleStalledWait:\]", line) for line in lines))


def runner_hung(log: str, bundle: list[str]) -> tuple[str, list[str]]:
    """The log and bundle with XCTest's SIGABRT of a hung runner named as such (an infrastructure
    line), only when no test or test class started and XCTest's testing had run RUNNER_HUNG_AFTER s
    or more (its "elapsed -- Testing started completed") before it gave up (job 141057598167: 900.5 s, then "Test crashed with signal abrt
    while preparing to run tests"). No app code ran then. Unchanged otherwise: an abrt after a
    short wait, or once a test started, is a crash and stays red. Since Xcode 27.2 XCTest names the stall
    itself, after RUNNER_STALLED_AFTER s or more (RUNNER_STALLED, Z539)."""
    if STARTED.search(log) or SUITE_STARTED.search(log):
        return log, bundle
    waited = max((float(m.group(1)) for m in RUNNER_WAIT.finditer(log)), default=0)
    for stopped, after in ((RUNNER_ABRT, RUNNER_HUNG_AFTER), (RUNNER_STALLED, RUNNER_STALLED_AFTER)):
        if stopped.search(log) and waited >= after:
            # The bundle's finding for it is the same stop: left out (an infrastructure line, like in the log).
            return stopped.sub(RUNNER_HUNG_LINE, log), [f for f in bundle if not stopped.search(f)]
    return log, bundle


def decide(status: int, log: str, crash_reports: list[str] | None = None, probe: str = "",
           bundle: list[str] | None = None, earlier: str = "") -> tuple[str, list[str]]:
    """("pass" | "retry" | "fail", reasons) for one finished pass.

    status: exit code of xcodebuild; log: its whole output; crash_reports: paths of Albumist*
    reports written during the pass; probe: output of a simctl call made right after the pass
    (says whether the simulator is still there); bundle: `bundle_findings` of the pass's
    result bundle (or the reason it could not be read); earlier: the log of the group's first
    pass when this is its repeat. Both the log and the bundle must show nothing about the app
    before a pass is repeated.

    A green pass needs a test that passed, in it or in the group's first pass (the repeat runs
    only what did not pass there): a group whose every test skipped itself (XCTSkip) tested
    nothing and is red, never green (G5-08 of the review of 18.11.2026). And its log must agree
    with the exit status 0 (zero_exit_red, B-R1-13).
    """
    ran = finished_tests(log)
    if status == 0:
        contradiction = zero_exit_red(log)
        if contradiction:
            return "fail", contradiction
        if not ran:
            return "fail", ["no test ran (a renamed test, or a selection that matches nothing)"]
        if "passed" not in [*finished_tests(earlier).values(), *ran.values()]:
            skipped = sum(1 for state in ran.values() if state == "skipped")
            return "fail", [f"no test passed: {skipped} skipped themselves (XCTSkip), so the group tested nothing"]
        return "pass", []
    log, bundle, daemon = daemon_crash(log, list(bundle or []))
    stalled = RUNNER_STALLED.search(log)
    log, bundle = runner_hung(log, bundle)
    if stalled and not RUNNER_STALLED.search(log):
        # XCTest's stop of the stalled runner writes a report of its own; any other report is a finding.
        crash_reports = [path for path in crash_reports or [] if not stall_report(path)]
    real, infra = scan(log)
    infra[:0] = daemon
    up = lost_while_up(log, crash_reports)
    if not up:
        real += [reason for reason in lost_app_at_launch(log, crash_reports) if reason not in real]
    if crash_reports:
        real.append("crash report " + ", ".join(os.path.basename(p) for p in crash_reports))
    late = late_launch(log, crash_reports) or up
    if late and all(LAUNCH_FAIL.search(finding) or LOST_APP.search(finding) for finding in bundle or []):
        # Every reason the log gives must come from the launch failure and the lines XCTest
        # writes around any failure; anything else (an accessibility finding, a hang, a Fatal
        # error, a recorded issue) keeps it red (second review 26.11.).
        launch_lines = [line for line in log.splitlines()
                        if LAUNCH_FAIL.search(line) or (up and LOST_APP.search(line)) or FAILED_CASE.search(line)
                        or AGGREGATE.search(line) or "TEST EXECUTE FAILED" in line or "Executed " in line]
        explained = scan("\n".join(launch_lines))[0]
        if all(reason in explained for reason in real):
            return "retry", late
    real += list(bundle or [])
    if real:
        return "fail", real
    for line in probe.splitlines():
        infra += [r for r in is_infra(line) if r not in infra]
    if infra:
        return "retry", infra
    return "fail", ["no explicit simulator failure (unknown cause; a runner restart alone is not repeated)"]


def retry_arguments(only: list[str], skip: list[str], log: str) -> list[str] | None:
    """xcodebuild selection for the repeat: the same tests minus every test that passed or
    was skipped in the first pass.

    None (no repeat) only when every --only entry is a single test ("Class/test") that passed,
    was skipped or is in --skip: then there is nothing left to name. In every other case a
    selection is returned, also when nothing may be left to run: with a class in --only
    ("AccessibilityUITests") or with no --only at all (the flow-other group selects by
    --skip only) the script cannot tell from the log whether the class or target holds tests
    that never started, so the repeat starts with the passed tests skipped. If none is left,
    that repeat runs no test and `decide` fails it ("no test ran"): the group stays red."""
    done = [name for name, state in finished_tests(log).items() if state in ("passed", "skipped")]
    if only and all("/" in t and (t in done or t in skip) for t in only):
        return None
    return selection(only, skip + [name for name in done if name not in skip])


def selection(only: list[str], skip: list[str]) -> list[str]:
    return [f"-only-testing:{TARGET}/{t}" for t in only] + [f"-skip-testing:{TARGET}/{t}" for t in skip]


def restart_context(log: str, before: int = 60, limit: int = 400) -> list[str]:
    """What XCTest logged before each "Restarting after" (a runner that ended inside a test
    leaves no "passed"/"failed" line; this says where and why)."""
    lines = log.splitlines()
    picked: list[int] = []
    for index, line in enumerate(lines):
        if "Restarting after" in line:
            picked += [i for i in range(max(0, index - before), index + 1) if i not in picked]
    out = [f"{i + 1}:{lines[i][:300]}" for i in sorted(picked) if "PREVIEW_JPEG" not in lines[i]]
    return out[:limit]


# ---------------------------------------------------------------------------------------------
# Simulator


def watchdog_should_stop(log: str, states: list[str]) -> bool:
    """True when a pass is to be stopped: no test has started yet and the last two checks of the
    simulator (20 s apart) both found it known and not "Booted". A pass in which any test
    started is never stopped: whatever happens then is for the tests and `decide` to judge."""
    if STARTED.search(log):
        return False
    last = states[-2:]
    return len(last) == 2 and all(state and state != "Booted" for state in last)


def watchdog_bundle(findings: list[str]) -> list[str]:
    """Result bundle findings of a pass the watchdog stopped before any test, or that was stopped
    at the job's deadline (UI_HANG stays a finding from the log): a bundle that
    xcodebuild could not finish is expected then and is no finding; anything it does say still
    counts (and blocks the repeat)."""
    return [f for f in findings if not f.startswith("result bundle not readable")]


def flaky_record(name: str, first_log: str, retry_reasons: list[str], retry_log: str | None,
                 retry_result: str | None, boot_retries: list[str] | None = None) -> dict:
    """What a group's run says about flakiness, for build/flaky-NAME.json and the FLAKY lines.

    retries: every repeat after a simulator failure (also one that failed, and one that could
    not start); flaky: every test that passed only in that repeat, with the reason and what
    the first pass made of it ("failed" or "not started"), and every test that retried a step
    inside itself (its UI_FLAKY_RETRY line, first: INSIDE); boot: failed boot attempts."""
    record = {"group": name, "boot": list(boot_retries or []), "retries": [], "flaky": []}
    for test, why in dict.fromkeys(INSIDE_RETRY.findall(first_log + "\n" + (retry_log or ""))):
        record["flaky"].append({"test": test, "first": INSIDE, "reason": why})
    if retry_result is None and not retry_reasons:
        return record
    record["retries"].append({"reasons": retry_reasons, "result": retry_result or "not started"})
    first = finished_tests(first_log)
    for test, state in finished_tests(retry_log or "").items():
        if state == "passed":
            record["flaky"].append({"test": test, "first": first.get(test, "not started"),
                                    "reason": "; ".join(retry_reasons)})
    return record


# A UI test that retries a step inside itself prints "UI_FLAKY_RETRY <Class.test> <reason>"
# (DeviceConditionUITests test07). Counted and shown like a test that passed only on a repeat
# (flaky-*.json, FLAKY line, job and run summary, the flaky warning the TestFlight gate repeats
# for reused results); it does not block, like the other flaky tests: the rule is to count and
# fix them, and a test that still fails after its own retry is red anyway.
INSIDE_RETRY = re.compile(r"\bUI_FLAKY_RETRY (\S+) (.+?)\s*$", re.M)
INSIDE = "retried inside the test"


def flaky_lines(record: dict) -> list[str]:
    lines = [f"FLAKY_BOOT {record['group']} {reason}" for reason in record.get("boot", [])]
    lines += [f"FLAKY_RETRY {record['group']} {r['result']} ({'; '.join(r['reasons'])})" for r in record.get("retries", [])]
    lines += [f"FLAKY {f['test']} {f['reason']} " + (f"({INSIDE})" if f["first"] == INSIDE else
                                                     f"(first pass: {f['first']}; passed on the repeat)")
              for f in record.get("flaky", [])]
    return lines


SWEEP_SKIP = re.compile(r"\bUI_SWEEP_SKIP (.+?)\s*$")


def sweep_skips(log: str) -> list[dict]:
    """The rows the tap-through sweep (UI test 3) left out, from its UI_SWEEP_SKIP lines, in
    order and each once: {"where": "Vorschläge › Länder und Orte", "why": "section header or
    footer text"}. The sweep skips a cell without its own label that has fewer than two texts
    and no image as a section header or footer; listed in the run summary so that a real row
    skipped that way is seen."""
    found: list[dict] = []
    for line in log.splitlines():
        match = SWEEP_SKIP.search(line)
        if not match or ": error:" in line:
            continue
        text = match.group(1)
        why = re.match(r"^(.*?) \(([^()]*)\)$", text)
        entry = {"where": why.group(1), "why": why.group(2)} if why else {"where": text, "why": ""}
        if entry not in found:
            found.append(entry)
    return found


def sweep_summary(records: list[dict]) -> str:
    """Markdown: every row the sweep left out, per group ("" when no group has any)."""
    rows = [(r["group"], s) for r in records for s in r.get("sweep_skips", [])]
    if not rows:
        return ""
    cell = lambda text: text.replace("|", "\\|")  # noqa: E731
    md = ["### UI test 3: rows the tap-through sweep did not tap", "",
          f"{len(rows)} row(s) left out. \"section header or footer text\" is a cell without its own label "
          "with fewer than two texts and no image; if a real row is listed so, the sweep missed it.", "",
          "| Group | Where | Why |", "|---|---|---|"]
    md += [f"| {group} | {cell(s['where'])} | {cell(s['why'])} |" for group, s in rows]
    return "\n".join(md) + "\n"


def flaky_summary(records: list[dict]) -> tuple[str, list[str]]:
    """(Markdown for the run summary, FLAKY lines) over every group's record."""
    boots = sum(len(r.get("boot", [])) for r in records)
    retries = sum(len(r.get("retries", [])) for r in records)
    flaky = [f for r in records for f in r.get("flaky", []) if f.get("first") != INSIDE]
    inside = [f for r in records for f in r.get("flaky", []) if f.get("first") == INSIDE]
    lines = [line for r in records for line in flaky_lines(r)]
    md = ["### UI tests: simulator retries and flaky tests", "",
          f"{retries} repeat(s) after a simulator failure, {len(flaky)} test(s) passed only on the repeat, "
          f"{len(inside)} retry(ies) inside a test, "
          f"{boots} failed boot attempt(s), over {len(records)} pass record(s). A real test failure is never repeated.", ""]
    if lines:
        md += ["| Group | Kind | Test | First pass | Reason / result |", "|---|---|---|---|---|"]
        for r in records:
            md += [f"| {r['group']} | boot | | | {b} |" for b in r.get("boot", [])]
            md += [f"| {r['group']} | repeat | | | {x['result']}: {'; '.join(x['reasons'])} |" for x in r.get("retries", [])]
            md += [f"| {r['group']} | flaky | {f['test']} | {f['first']} | {f['reason']} |" for f in r.get("flaky", [])]
    sweep = sweep_summary(records)
    return "\n".join(md) + "\n" + ("\n" + sweep if sweep else ""), lines


def sh(command: list[str], timeout: float = 300, quiet: bool = False) -> tuple[int, str]:
    try:
        done = subprocess.run(command, capture_output=True, text=True, timeout=timeout)
        output = (done.stdout or "") + (done.stderr or "")
        code = done.returncode
    except subprocess.TimeoutExpired:
        output, code = f"timed out after {int(timeout)} s: {' '.join(command)}", 124
    except OSError as error:
        output, code = str(error), 127
    if not quiet and output.strip():
        print(output.rstrip(), flush=True)
    return code, output


def pick(device: str) -> str:
    """UDID of the pinned simulator (.github/toolchain.json): "pro" is the image's iPhone Pro
    on the pinned runtime, "se" a new iPhone SE (375 pt) created from the pinned device type on
    that runtime. No fallback: a missing simulator fails the job (exit 2 in main)."""
    script = os.path.join(os.path.dirname(os.path.abspath(__file__)), "pick_simulator.py")
    if device == "se":
        sys.path.insert(0, os.path.dirname(script))
        from pick_simulator import pins
        toolchain = pins()
        small, runtime = toolchain["simulators"]["small"], toolchain["runtime"]["identifier"]
        code, udid = sh(["xcrun", "simctl", "create", small["name"], small["create"], runtime], quiet=True)
        if code == 0 and re.fullmatch(r"[0-9A-F-]{36}", udid.strip()):
            print(f"{small['name']} ({small['create']}) on {runtime}", file=sys.stderr)
            return udid.strip()
        print(f"::error title=Pinned toolchain::could not create {small['name']} ({small['create']}) on {runtime}: "
              f"{udid.strip()[:300]}. Update .github/toolchain.json on purpose.", flush=True)
        return ""
    _, listing = sh(["xcrun", "simctl", "list", "devices", "available", "-j"], quiet=True)
    done = subprocess.run([sys.executable, script, "--role", "pro"], input=listing, capture_output=True, text=True)
    sys.stderr.write(done.stderr)
    if done.returncode != 0:
        print(f"::error title=Pinned toolchain::{done.stderr.strip()[:300]}", flush=True)
    return done.stdout.strip()


BOOT_RETRIES: list[str] = []


def timing(what: str, started: float) -> None:
    """UI_BOOT_TIMING lines: where the 2-5 min before the first test go (simulator boot, photo
    access, settings), measured per job; docs/TESTFLIGHT.md, "Messung"."""
    print(f"UI_BOOT_TIMING {what} {time.monotonic() - started:.1f} s", flush=True)


SETTLE_PROBE = 2.0
SETTLE_CALM = 2
SETTLE_LIMIT = 300
SETTLE_STEP = 10


def settle_limit(deadline: float, now: float) -> float:
    """How long `settle` may wait: SETTLE_LIMIT, but never into the RETRY_AFTER_RESET minutes
    that the retry guard in command_run promised to the tests (checked before the erase, while
    the wait comes after it)."""
    if not deadline:
        return SETTLE_LIMIT
    return max(0.0, min(SETTLE_LIMIT, deadline - now - RETRY_AFTER_RESET))


def simulator_probe(udid: str) -> float | None:
    """Seconds the simulator takes to start and end a trivial process (`simctl spawn U launchctl
    getenv HOME`: launchctl is part of every simulator runtime and `run` already asks it after a
    failed pass; it also asks the simulator's launchd); None when it failed, with why as a
    SIM_SETTLE line, so a probe that can never succeed does not pass for a slow simulator."""
    started = time.monotonic()
    code, out = sh(["xcrun", "simctl", "spawn", udid, "launchctl", "getenv", "HOME"], timeout=30, quiet=True)
    if code != 0:
        print(f"SIM_SETTLE probe failed (exit {code}): {' '.join(out.split())[:160]}", flush=True)
        return None
    return time.monotonic() - started


def settle(probe, load=lambda: os.getloadavg()[0], sleep=time.sleep, top=None,
           limit: float = SETTLE_LIMIT, step: float = SETTLE_STEP, clock=time.monotonic,
           going_on: str = "the pass starts anyway") -> bool:
    """Waits until the simulator answers quickly again (SETTLE_CALM probes in a row under
    SETTLE_PROBE s, `simulator_probe`), at most `limit` s, before a pass starts its first test.
    Every probe and the Mac's 1-minute load are a SIM_SETTLE line, what keeps the Mac busy a
    SIM_TOP line once a minute. True when it settled.

    Why: right after the simulator's boot the hosted Mac (3 cores) is starved for minutes. The
    first launch of a UI group then took 30 s (device test06, UI run 44397301774) or XCTest lost
    the app although it had started and drawn its first screen (flow-other test05, UI run
    44437759848: process after 4 s, its code after 9 s, a 2.3 s stall in dyld/os_log, "does not
    have a process ID" after 150 s). The load is logged only: on these Macs it stays at 200-850
    for minutes after the boot even when tests pass (ci.yml's SIM_SETTLE lines, CI 44437759869
    and 44397301952), so a load limit would always wait the whole time (second review of
    aadb7f1). How fast the simulator answers is what the launch needs. The pass still runs when
    it stays slow: the wait only gives the Mac its time."""
    # Measured on the clock: on a starved Mac a probe or `ps` (busiest) can take its 30 s timeout.
    start, next_top, calm = clock(), 0.0, 0
    while True:
        answer = probe()
        value = load()
        waited = clock() - start
        took = "failed" if answer is None else f"{answer:.1f} s"
        print(f"SIM_SETTLE simulator answered in {took}, load(1m)={value:.2f}, after {waited:.0f} s", flush=True)
        calm = calm + 1 if answer is not None and answer < SETTLE_PROBE else 0
        if calm >= SETTLE_CALM:
            return True
        if calm == 0 and waited >= next_top:
            next_top += 60
            for line in (top or busiest)():
                print(f"SIM_TOP {line}", flush=True)
        if waited >= limit:
            print(f"SIM_SETTLE still slow after {waited:.0f} s; {going_on}", flush=True)
            return False
        if calm == 0:
            sleep(min(step, limit - waited))


def watch(probe, seconds: float, load=lambda: os.getloadavg()[0], top=None, sleep=time.sleep,
          clock=time.monotonic, step: float = SETTLE_STEP, out=None, label: str = "") -> dict:
    """The Mac proof's look at a fresh simulator (`mac-proof.yml`, mode ui; A100 lever 2): for
    `seconds` s a SIM_WATCH line every `step` s (how fast the simulator answered, the Mac's
    1-minute load) and its busiest processes once a minute, then SIM_WATCH_SUMMARY: when it was
    first calm by `settle`'s measure (SETTLE_CALM probes in a row under SETTLE_PROBE s), how many
    probes failed, the median and the highest load. Unlike `settle` it does not stop at the first
    calm (on a Mac at load 555 two probes in a row once answered in time, flow-other of full UI run
    46848285102), so two boots compare over the same minutes. Measures only. Its first use, Mac
    proofs 46876102389 and 46883350024 (2.12.2026): chronod's widget extensions, the lock screen
    posters with their Metal compiler and apsd were the busiest after a boot, but switching them off
    did not work, neither by `launchctl bootout` over `simctl spawn` right after the boot (no answer
    within 30 s) nor by `simctl boot --disabledJob=<label>` (they ran all the same)."""
    out = out or (lambda line: print(line, flush=True))
    top = top or busiest
    tag = f"SIM_WATCH {label}".rstrip()
    start, next_top, calm, calm_at, failed, loads = clock(), 0.0, 0, None, 0, []
    while True:
        answer = probe()
        value = load()
        at = clock() - start
        loads.append(value)
        failed += answer is None
        calm = calm + 1 if answer is not None and answer < SETTLE_PROBE else 0
        if calm >= SETTLE_CALM and calm_at is None:
            calm_at = at
        took = "failed" if answer is None else f"{answer:.1f} s"
        out(f"{tag} +{at:.0f} s: answered in {took}, load(1m)={value:.0f}")
        if at >= next_top:
            next_top += 60
            for line in top()[:6]:
                out(f"{tag} top {line}")
        if at >= seconds:
            break
        sleep(step)
    ordered = sorted(loads)
    result = {"calm_after": calm_at, "failed": failed, "probes": len(loads),
              "load_median": ordered[len(ordered) // 2], "load_highest": ordered[-1], "load_last": loads[-1]}
    calm_text = f"calm after {calm_at:.0f} s" if calm_at is not None else f"not calm within {seconds:.0f} s"
    out(f"SIM_WATCH_SUMMARY{' ' + label if label else ''}: {calm_text}; {failed} of {len(loads)} probes failed; load(1m) median "
        f"{result['load_median']:.0f}, highest {result['load_highest']:.0f}, last {result['load_last']:.0f}")
    return result


SIM_RUNTIME_MARKS = ("/CoreSimulator/Profiles/Runtimes/", "SimulatorRuntime")


def short_command(command: str) -> str:
    """A process of SIM_TOP and PASS_TOP by a name that fits the line: a process inside the
    simulator as "sim <name>". Its whole path is longer than the 160 characters a line keeps,
    so before 21.11. the name was cut off ("…/CoreSimulator/Profiles/Run", UI run 44890874093)."""
    if any(mark in command for mark in SIM_RUNTIME_MARKS):
        return "sim " + command.rstrip("/").rsplit("/", 1)[-1]
    return command


def top_lines(ps_output: str, count: int = 8) -> list[str]:
    """The first `count` lines of `ps -Ao pcpu=,state=,comm= -r` with short process names."""
    lines = []
    for line in ps_output.splitlines()[:count]:
        parts = line.split(None, 2)
        if len(parts) == 3:
            line = f"{parts[0]:>5} {parts[1]:<3} {short_command(parts[2])}"
        lines.append(line[:160])
    return lines


def busiest() -> list[str]:
    """The busiest processes on the Mac (for SIM_TOP and PASS_TOP)."""
    code, out = sh(["ps", "-Ao", "pcpu=,state=,comm=", "-r"], timeout=30, quiet=True)
    return top_lines(out) if code == 0 else []


class LoadSampler(threading.Thread):
    """During a pass: the Mac's 1-minute load and its five busiest processes every `interval` s
    (PASS_LOAD, PASS_TOP), and at the end one PASS_LOAD_SUMMARY line with the median and the
    highest load. Report only.

    Why (Fuchs 21.11.: "Gegen die Überlastung muss was gemacht werden"): the load was measured
    only while the simulator settled (SIM_SETTLE, 200-850 on 3 cores), never during the tests,
    so what keeps the Mac busy while a test waits was a guess. These lines say which processes
    (the simulator's, the Mac's own services such as siriknowledged) to switch off or move."""

    def __init__(self, name: str, interval: float = 120, load=lambda: os.getloadavg()[0], top=None, out=None):
        super().__init__(daemon=True)
        self.name_, self.interval, self.load, self.top = name, interval, load, top or busiest
        self.out = out or (lambda line: print(line, flush=True))
        self.stopped = threading.Event()
        self.samples: list[float] = []
        self.done = False

    def sample(self) -> None:
        if self.done:
            return
        value = self.load()
        self.samples.append(value)
        self.out(f"PASS_LOAD {self.name_} load(1m)={value:.2f}")
        for line in self.top()[:5]:
            self.out(f"PASS_TOP {line}")

    def run(self) -> None:
        while not self.stopped.wait(self.interval):
            self.sample()

    def summary(self) -> str:
        if not self.samples:
            return f"PASS_LOAD_SUMMARY {self.name_}: no sample (pass shorter than {self.interval:.0f} s)"
        ordered = sorted(self.samples)
        median = ordered[len(ordered) // 2]
        return (f"PASS_LOAD_SUMMARY {self.name_}: {len(ordered)} samples, median load(1m) {median:.0f}, "
                f"highest {ordered[-1]:.0f}")

    def halt(self) -> None:
        """No new sample from now on (right after xcodebuild ended)."""
        self.stopped.set()

    def finish(self, timeout: float = 10) -> None:
        """Waits briefly for a sample in flight (`ps` can take its 30 s on a starved Mac), then
        the summary; a sample that is still running prints nothing after it."""
        self.stopped.set()
        self.join(timeout=timeout)
        self.done = True
        self.out(self.summary())

    def stop(self) -> None:
        self.halt()
        self.finish()


# The Mac's own services that compete with the simulator on a 3-core runner and that no job needs.
# Switched off before the simulator boots (`quiet-host`), each one best effort and logged; a
# service that cannot be switched off changes nothing else. Measured 21.11. (UI run 44890874093,
# device, SIM_TOP right after the boot): siriknowledged 30.9 % CPU at load 520.
QUIET_HOST = (
    ("Siri knowledge (siriknowledged)", [["launchctl", "bootout", "gui/{uid}/com.apple.siriknowledged"],
                                         ["sudo", "-n", "launchctl", "bootout", "system/com.apple.siriknowledged"]]),
    # Last: on a busy Mac it does not come back for a minute (below), and what follows it waits.
    ("Spotlight indexing", [["sudo", "-n", "mdutil", "-a", "-i", "off"]]),
)


# What quiet-host left behind, logged so the next run's load numbers can be trusted (second review
# of PR #20: exit 0 alone does not show that indexing was on before or that the process is gone).
QUIET_CHECKS = (
    ("Spotlight on /", ["mdutil", "-s", "/"]),
    ("siriknowledged running", ["pgrep", "-x", "siriknowledged"]),
)


def quiet_host(run=None, uid: int | None = None) -> list[str]:
    """Switches off QUIET_HOST; returns one HOST_QUIET line per service (switched off by which
    command, or not). Never fails: these are hosted Macs whose services can change with an image."""
    run = run or (lambda command: sh(command, timeout=60, quiet=True))
    uid = os.getuid() if uid is None else uid
    lines = []
    for what, commands in QUIET_HOST:
        tried = []
        for command in commands:
            command = [part.format(uid=uid) for part in command]
            code, out = run(command)
            if code == 0:
                lines.append(f"HOST_QUIET {what}: off ({' '.join(command)})")
                break
            tried.append(f"{' '.join(command)}: exit {code} {' '.join(out.split())[:80]}".rstrip())
        else:
            lines.append(f"HOST_QUIET {what}: still on ({'; '.join(tried)})")
    checks = []
    for what, command in QUIET_CHECKS:
        code, out = run(command)
        if command[0] == "pgrep":
            checks.append(f"{what}: {'yes' if code == 0 else 'no'}")
        else:
            found = [line.strip() for line in out.splitlines() if line.strip() and not line.strip().endswith(":")]
            checks.append(f"{what}: {found[0] if found else f'exit {code}'}")
    lines.append("HOST_QUIET check: " + "; ".join(checks))
    return lines


# How long `boot` waits for quiet_host before the simulator starts beside it (A176, 23.12.2026). In
# 13 of 29 group jobs of the last seven full runs `mdutil` did not come back within its 60 s, although
# the check afterwards said "Indexing disabled" every time: the simulator only started a minute later.
QUIET_HEAD_START_S = 10


def quiet_host_bounded(limit: float = 90, quiet=None, out=None):
    """quiet_host for `boot`: in its own thread, waited for at most `limit` s, and nothing it does can
    stop the boot. `sh`'s timeout cannot kill a child that runs as root (sudo), and an exception there
    (output that is not UTF-8) would end `boot` before the simulator starts (second review of
    PR #20); either way the boot goes on and one HOST_QUIET line says why.
    Returns `late(seconds)`: what came after `limit`, printed once, for the end of the boot."""
    quiet = quiet or quiet_host
    out = out or (lambda line: print(line, flush=True))
    started = time.monotonic()
    result: dict = {}

    def work() -> None:
        try:
            result["lines"] = quiet()
        except Exception as error:  # noqa: BLE001 - report only, the boot must go on
            result["error"] = f"{type(error).__name__}: {error}"
        result["seconds"] = time.monotonic() - started

    worker = threading.Thread(target=work, daemon=True)

    def tell() -> None:
        if "error" in result:
            out(f"HOST_QUIET failed ({result['error'][:160]}); the boot goes on")
        for line in result.get("lines", []):
            out(line)

    def late(seconds: float = 0) -> None:
        if not waiting:
            return
        waiting.clear()
        worker.join(timeout=seconds)
        if worker.is_alive():
            out(f"HOST_QUIET not done after {time.monotonic() - started:.0f} s")
            return
        out(f"HOST_QUIET done after {result['seconds']:.0f} s, beside the boot")
        tell()

    worker.start()
    worker.join(timeout=limit)
    waiting = [True] if worker.is_alive() else []
    if waiting:
        out(f"HOST_QUIET still at work after {limit:.0f} s; the boot goes on beside it")
    else:
        tell()
    return late


# One boot attempt waits at most this long for `bootstatus` (BEFUNDE Z18, 30.11.2026: a boot
# hung its whole 900 s, and the job's wait step, also 900 s, ended before attempt 2 could; good
# boots took 130-285 s). A hung boot is shut down before the next attempt.
BOOTSTATUS_LIMIT_S = 420
BOOT_PAUSE_S = 15
BOOT_ATTEMPTS = 3
# What a job's "Wait for the simulator" step must wait at least (ui.yml, ui-stress.yml,
# testflight.yml; test_workflows.BootWaitTests): quieting the host (at most 90 s, today 10), every
# attempt to its limit with a minute each for `simctl boot` and the shutdown, the pauses, and two
# minutes for `prepare` after the boot (second review of Z18).
BOOT_WAIT_MIN_S = 90 + BOOT_ATTEMPTS * (BOOTSTATUS_LIMIT_S + BOOT_PAUSE_S + 120) + 120


def boot(udid: str) -> bool:
    for attempt in range(1, BOOT_ATTEMPTS + 1):
        started = time.monotonic()
        sh(["xcrun", "simctl", "boot", udid], timeout=60, quiet=True)
        timing(f"simctl boot (attempt {attempt})", started)
        code, _ = sh(["xcrun", "simctl", "bootstatus", udid, "-b"], timeout=BOOTSTATUS_LIMIT_S)
        timing(f"booted (attempt {attempt}, bootstatus {code})", started)
        if code == 0:
            return True
        BOOT_RETRIES.append(f"bootstatus failed (attempt {attempt} of {BOOT_ATTEMPTS})")
        if attempt == BOOT_ATTEMPTS:
            break
        print(f"FLAKY_BOOT {udid} bootstatus failed (attempt {attempt} of {BOOT_ATTEMPTS}), retrying", flush=True)
        sh(["xcrun", "simctl", "shutdown", udid], timeout=60, quiet=True)
        time.sleep(BOOT_PAUSE_S)
    return False


def prepare(udid: str, reduce_motion: bool = False, increase_contrast: bool = False, basics: bool = True) -> None:
    """Photo access, status bar and the accessibility settings of the job."""
    spawn = ["xcrun", "simctl", "spawn", udid]
    started = time.monotonic()
    if basics:
        if sh(["xcrun", "simctl", "privacy", udid, "grant", "photos", BUNDLE_ID], timeout=600)[0] != 0:
            print("privacy grant failed")
        timing("photo access granted", started)
        sh(["xcrun", "simctl", "status_bar", udid, "override", "--time", "9:41", "--batteryState", "charged",
            "--batteryLevel", "100", "--cellularBars", "4", "--wifiBars", "3"], timeout=120)
        timing("status bar set", started)
    if reduce_motion:
        # Settings › Accessibility › Motion. The app reads it at launch.
        sh(spawn + ["defaults", "write", "com.apple.Accessibility", "ReduceMotionEnabled", "-bool", "true"])
        _, value = sh(spawn + ["defaults", "read", "com.apple.Accessibility", "ReduceMotionEnabled"], quiet=True)
        print(f"A11Y_SETTING ReduceMotionEnabled={value.strip()}", flush=True)
    if increase_contrast:
        if sh(["xcrun", "simctl", "ui", udid, "increase_contrast", "enabled"])[0] != 0:
            sh(spawn + ["defaults", "write", "com.apple.Accessibility", "DarkenSystemColors", "-bool", "true"])
        sh(spawn + ["defaults", "write", "com.apple.Accessibility", "EnhancedBackgroundContrastEnabled", "-bool", "true"])
        _, darken = sh(spawn + ["defaults", "read", "com.apple.Accessibility", "DarkenSystemColors"], quiet=True)
        _, enhanced = sh(spawn + ["defaults", "read", "com.apple.Accessibility", "EnhancedBackgroundContrastEnabled"], quiet=True)
        print(f"A11Y_SETTING DarkenSystemColors={darken.strip()} EnhancedBackgroundContrastEnabled={enhanced.strip()}", flush=True)
    timing("prepared", started)


def reset(udid: str, reduce_motion: bool, increase_contrast: bool) -> bool:
    """Shut down, erase, boot and prepare again: the repeat starts like a new group (the app,
    its data, the photo library and the runner's marker files are gone, so a repeated test 1
    meets the welcome screen and checks every step again)."""
    sh(["xcrun", "simctl", "shutdown", udid], timeout=180)
    if sh(["xcrun", "simctl", "erase", udid], timeout=300)[0] != 0:
        print("UI_SIM_ERASE_FAILED", flush=True)
        return False
    print("UI_SIM_ERASED", flush=True)
    if not boot(udid):
        return False
    prepare(udid, reduce_motion, increase_contrast)
    return True


def parse_bundle(text: str) -> list[str]:
    """`bundle_findings` of `xcresulttool get test-results tests` output, or why it is not
    readable (then no repeat): it must be a JSON object with a list "testNodes"."""
    try:
        tests = json.loads(text)
    except ValueError as error:
        return [f"result bundle not readable ({error})"]
    if not isinstance(tests, dict) or not isinstance(tests.get("testNodes"), list):
        return [f"result bundle not readable (no testNodes list in {text.strip()[:120]!r})"]
    return bundle_findings(tests)


def read_bundle(path: str) -> list[str]:
    """`bundle_findings` of a result bundle, or why it could not be read (then no repeat)."""
    code, output = sh(["xcrun", "xcresulttool", "get", "test-results", "tests", "--path", path], timeout=300, quiet=True)
    if code != 0:
        return [f"result bundle not readable ({output.strip()[:200]})"]
    return parse_bundle(output)


def crash_reports(since: float) -> list[str]:
    """Crash reports of the app or the test runner written since `since`."""
    folder = os.path.expanduser("~/Library/Logs/DiagnosticReports")
    found = []
    for path in glob.glob(os.path.join(folder, "**", "Albumist*"), recursive=True):
        try:
            if os.path.getmtime(path) >= since - 5:
                found.append(path)
        except OSError:
            pass
    return sorted(found)


def other_crash_reports(since: float) -> list[str]:
    folder = os.path.expanduser("~/Library/Logs/DiagnosticReports")
    found = []
    for path in glob.glob(os.path.join(folder, "**", "*.ips"), recursive=True):
        name = os.path.basename(path)
        try:
            recent = os.path.getmtime(path) >= since - 5
        except OSError:
            recent = False
        if recent and not name.startswith("Albumist") and re.search(r"testmanagerd|XCTest|Runner|CoreSimulator|SpringBoard", name):
            found.append(path)
    return sorted(found)[:10]


# ---------------------------------------------------------------------------------------------
# One pass


class Recorder(threading.Thread):
    """Video of the sorting show in the full flow: starts when the test opens the plan
    ("UI_STEP_OK open plan") and stops a few seconds after the plan is done ("UI_TIMING apply")."""

    def __init__(self, udid: str, log_path: str, video: str):
        super().__init__(daemon=True)
        self.udid, self.log_path, self.video = udid, log_path, video
        self.stop_flag = threading.Event()
        self.offset = 0
        self.tail = ""
        self.lines: list[str] = []

    def seen(self, pattern: str) -> bool:
        """Reads only what was added to the log since the last call (it grows to tens of MB)."""
        try:
            with open(self.log_path, encoding="utf-8", errors="replace") as log:
                log.seek(self.offset)
                chunk = log.read()
                self.offset = log.tell()
        except OSError:
            chunk = ""
        text = self.tail + chunk
        complete, _, self.tail = text.rpartition("\n")
        self.lines += [l.rstrip() for l in complete.split("\n") if "UI_STEP_OK" in l or "UI_TIMING" in l]
        return any(re.search(pattern, line) for line in self.lines)

    def run(self) -> None:
        while not self.stop_flag.is_set() and not self.seen(r"UI_STEP_OK open plan"):
            time.sleep(1)
        if self.stop_flag.is_set():
            return
        recording = subprocess.Popen(["xcrun", "simctl", "io", self.udid, "recordVideo", "--codec=h264", "--force", self.video],
                                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        for _ in range(240):
            if self.stop_flag.is_set() or self.seen(r"UI_TIMING apply"):
                break
            time.sleep(1)
        time.sleep(3)
        recording.send_signal(signal.SIGINT)
        try:
            recording.wait(timeout=30)
        except subprocess.TimeoutExpired:
            recording.kill()

    def stop(self) -> None:
        self.stop_flag.set()
        self.join(timeout=60)


# "UI_HOST_GRANT_PHOTOS [<answer file>]": with a file (DeviceConditionUITests.grantFromHost) the
# Mac writes its answer there once the grant has ended (`write_host_answer`).
HOST_GRANT = re.compile(r"(?:^|\s)UI_HOST_GRANT_PHOTOS(?: (/\S+))?\s*$")
# UITestAppEnd.end: "UI_HOST_TERMINATE_APP <epoch second of the request> [<app process id>]
# [<answer file>]". With a file the Mac writes "ended" or "not ended" there once its end is
# done: XCTest can read the app as running long after its process is gone (device test07 in
# the full UI run 45865545486: the Mac ended it 12 s after the request, XCTest still read it
# running 60 s later and only its own terminate, 17 s, ended the wait).
HOST_TERMINATE = re.compile(r"(?:^|\s)UI_HOST_TERMINATE_APP(?: (\d+))?(?: (\d+))?(?: (/\S+))?\s*$")
# UITestAppEnd.launch after an end that took SLOW_END s or more: "UI_HOST_SETTLE <answer file>".
# The Mac waits until the simulator answers quickly again (`settle`, at most LAUNCH_SETTLE_LIMIT
# s) and writes "settled" or "busy" there; the test launches then (Z4, 27.11.).
HOST_SETTLE = re.compile(r"(?:^|\s)UI_HOST_SETTLE (/\S+)\s*$")
LAUNCH_SETTLE_LIMIT = 60
LAUNCH_SETTLE_STEP = 5


def host_grant_requests(text: str) -> int:
    """How many complete lines of `text` ask the Mac to give the photo access back."""
    return sum(1 for line in text.split("\n") if HOST_GRANT.search(line))


def host_requests(text: str) -> list[tuple[str, float | None, int | str | None]]:
    """The requests to the Mac in the complete lines of `text`, in log order: ("grant", None,
    answer file or None) for UI_HOST_GRANT_PHOTOS, ("settle", None, answer file) for
    UI_HOST_SETTLE, ("terminate", epoch second or None, process id or None) for
    UI_HOST_TERMINATE_APP, followed by ("ended", None, answer file) when that line names one."""
    found: list[tuple[str, float | None, int | str | None]] = []
    for line in text.split("\n"):
        if match := HOST_GRANT.search(line):
            found.append(("grant", None, match.group(1)))
        elif match := HOST_SETTLE.search(line):
            found.append(("settle", None, match.group(1)))
        elif match := HOST_TERMINATE.search(line):
            found.append(("terminate", float(match.group(1)) if match.group(1) else None,
                          int(match.group(2)) if match.group(2) else None))
            if match.group(3):
                found.append(("ended", None, match.group(3)))
    return found


GRANT_TRIES = 2
GRANT_TIMEOUT = 90


def grant_photos(udid: str, run=sh, tries: int = GRANT_TRIES, timeout: float = GRANT_TIMEOUT) -> bool:
    """`simctl privacy grant photos`, tried again once with a fresh call when it fails.

    UI run 44108052342 (device test 09): the call hung until its 120 s timeout, and the app's
    launches in that time waited for it (one began 55 s late, 4 s after the call was killed),
    so the access stayed taken away and test 09 and, through it, test 10 failed. A normal grant
    takes about a second. Every try is in the log ("UI_HOST ... attempt N of M"); the tests'
    own checks decide as before (a grant that never came stays a red test)."""
    for attempt in range(1, tries + 1):
        started = time.monotonic()
        code, output = run(["xcrun", "simctl", "privacy", udid, "grant", "photos", BUNDLE_ID], timeout=timeout, quiet=True)
        took = time.monotonic() - started
        if code == 0:
            print(f"UI_HOST photo access granted ({took:.0f} s, attempt {attempt} of {tries})", flush=True)
            return True
        detail = " ".join(output.split())[:200]
        print(f"UI_HOST photo access grant failed (exit {code}, {took:.0f} s, attempt {attempt} of {tries})"
              + (f": {detail}" if detail else ""), flush=True)
    print(f"UI_HOST photo access NOT granted after {tries} attempts; the test that asked will fail on it", flush=True)
    return False


# The answer to a grant request that named a file. Device test09 waited 190 s after each of its
# three requests for iOS to end the app (UI runs 44617747359, 44630953220 and job 136352444126:
# 9 of 9 requests, the app was never ended by a grant), about 9.5 minutes of the device group.
# With the answer the test goes on as soon as the grant is done (or has failed). Only a file
# of this simulator's test runner is written (inside its folder under SIMULATOR_DEVICES, links
# resolved, the name the test gives it), never anything else the log names: a path that only
# contains "/Devices/<UDID>/", a folder that is a link to elsewhere and a link planted at the
# half-written file's name are all refused or not followed.
HOST_ANSWER_NAME = re.compile(r"^uitest-host-answer-[A-Za-z0-9-]{1,64}$")
# Where CoreSimulator keeps the simulators (read at each call: `~` is the runner's home).
SIMULATOR_DEVICES = "~/Library/Developer/CoreSimulator/Devices"


def write_host_answer(udid: str, path: str, answer: str) -> bool:
    """Writes `answer` ("granted"/"failed", "settled"/"busy" or "ended"/"not ended") to the test's answer file `path`; True when written."""
    folder, name = os.path.split(path)
    device = os.path.realpath(os.path.join(os.path.expanduser(SIMULATOR_DEVICES), udid))
    real_folder = os.path.realpath(folder) if folder else ""
    if not os.path.isabs(path) or ".." in path.split("/") or not HOST_ANSWER_NAME.match(name) \
            or not udid or "/" in udid or not real_folder.startswith(device + "/") or not os.path.isdir(real_folder):
        print(f"UI_HOST answer not written: {path[:200]} is no answer file of this simulator's tests", flush=True)
        return False
    partial = None
    try:
        # A new file of its own (mkstemp: a random name, O_EXCL, so a planted link is never
        # followed), then renamed over the answer file.
        handle, partial = tempfile.mkstemp(dir=real_folder, prefix=f".{name}.", suffix=".partial")
        with os.fdopen(handle, "w", encoding="utf-8") as out:
            out.write(answer + "\n")
        os.replace(partial, os.path.join(real_folder, name))
        partial = None
    except OSError as error:
        print(f"UI_HOST answer not written ({error}); the test waits as before", flush=True)
        return False
    finally:
        if partial is not None:
            try:
                os.unlink(partial)
            except OSError:
                pass
    print(f"UI_HOST answer '{answer}' written for the test", flush=True)
    return True


# Ending the app from the Mac (terminate_app). The test waits TERMINATE_WAIT s for the app to be
# gone and then ends it through XCTest and launches it again; an end from the Mac after that would
# hit the new launch (as the late photo grant did in UI run 44355110562, test 09). So a call is
# only started while the request is younger than TERMINATE_FRESH s, and the last one ends (its
# timeout) well before the test stops waiting. A test that named an answer file waits for the
# Mac's answer up to `lateAnswerWait` s longer while none came (`UITestAppEnd.waitForLateAnswer`,
# UI night 47733734432, 7.12.); a request this function skips is answered "not ended" at once.
TERMINATE_TRIES = 2
TERMINATE_TIMEOUT = 20
TERMINATE_FRESH = 30
TERMINATE_WAIT = 60
# simctl's answer when the app is not running (any more): nothing left to end.
NOTHING_TO_TERMINATE = re.compile(r"found nothing to terminate", re.I)


def terminate_app(udid: str, asked: float | None, run=sh, clock=time.time, tries: int = TERMINATE_TRIES,
                  timeout: float = TERMINATE_TIMEOUT) -> bool:
    """`simctl terminate U app.albumist.ios` for a test that asked (UI_HOST_TERMINATE_APP at the
    epoch second `asked`), tried again once when simctl refuses (not after a timeout: that call
    may still end the app, and a second one would then hit the test's next launch), never for a
    request older than TERMINATE_FRESH s or without its second. True when the app is gone (also when it was gone already).

    Why: in UI run 44446270757 (test07) XCTest's own terminate inside `launch()` failed with
    "Failed to terminate app.albumist.ios:20655" although the app stood idle; simctl ends the app
    through CoreSimulator instead of XCTest. The test only reads the app's state meanwhile (no
    tap, no query of the app), so XCTest has nothing in flight that the end could break. Every
    try is in the log ("UI_HOST ... attempt N of M"); when the app is not gone the test ends it
    through XCTest as before."""
    for attempt in range(1, tries + 1):
        # Without its second a request cannot be dated: not answered (it might be old).
        age = clock() - asked if asked is not None else float("inf")
        if age >= TERMINATE_FRESH:
            print(f"UI_HOST app end request from {age:.0f} s ago skipped (attempt {attempt} of {tries}): "
                  "the test ends the app itself after its wait", flush=True)
            return False
        started = time.monotonic()
        code, output = run(["xcrun", "simctl", "terminate", udid, BUNDLE_ID], timeout=timeout, quiet=True)
        took = time.monotonic() - started
        if code == 0:
            print(f"UI_HOST app ended ({took:.0f} s, attempt {attempt} of {tries})", flush=True)
            return True
        detail = " ".join(output.split())[:200]
        if code != 124 and NOTHING_TO_TERMINATE.search(output):
            print(f"UI_HOST app ended before the Mac asked ({took:.0f} s, attempt {attempt} of {tries}): {detail}", flush=True)
            return True
        print(f"UI_HOST app end failed (exit {code}, {took:.0f} s, attempt {attempt} of {tries})"
              + (f": {detail}" if detail else ""), flush=True)
        if code == 124:
            # A timed-out simctl may still end the app later (CoreSimulator goes on without its
            # client). The test then sees the app gone and launches it again at once; a second
            # call would end that new launch. So no second call after a timeout.
            print("UI_HOST app end not tried again after a timeout: the test ends the app through XCTest "
                  "if it is still there", flush=True)
            return False
    print(f"UI_HOST app NOT ended after {tries} attempts; the test ends it through XCTest", flush=True)
    return False


# Ending exactly the app process the test named (UI_HOST_TERMINATE_APP <second> <pid>). Two
# failures on PR #9's UI run 44464687545 (device group, job 135384078482) came from ending by
# bundle id: in test09 the app ended by itself (iOS ends it when the photo access is taken
# away) right after the test asked, the test saw it gone and launched it again, and the Mac's
# `simctl terminate`, read from the log up to 2 s later, ended that NEW launch ("no photo
# access: continue" missing, app not running after the relaunch); in test06 `simctl
# terminate` hung for 20 s on the app left by test04, and XCTest then failed with "Failed to
# terminate". A process id cannot name the next launch, and the simulator's apps are processes
# of the Mac, so the Mac ends it itself: SIGTERM, then SIGKILL after PID_TERM_WAIT s. The id is
# only used when its command line is the app inside this simulator (its Devices/UDID folder
# and APP_PATH followed by its arguments), so a
# reused id never ends anything else.
PID_TERM_WAIT = 10
PID_KILL_WAIT = 5
APP_PATH = "/Albumist.app/Albumist"


# What `app_process` says when `ps` itself failed (a timeout, an error text): the process may
# still be there, so it never counts as gone (review of bundle C, 27.11.: the Mac now answers
# "ended" to the test, which then stops waiting for XCTest's state).
PS_FAILED = "?"


def app_process(udid: str, pid: int, run=sh) -> str | None:
    """The command line of process `pid` when it is this simulator's app, "" when there is no
    such process (ps answered and listed nothing: exit 0 or 1 without output), PS_FAILED when
    ps gave no answer to go by, None when it is another process."""
    code, output = run(["ps", "-o", "command=", "-p", str(pid)], timeout=10, quiet=True)
    command = output.strip()
    if code not in (0, 1):
        return PS_FAILED
    if not command:
        return ""
    if code != 0:
        return PS_FAILED
    return command if f"/Devices/{udid}/" in command and (APP_PATH + " " in command + " ") else None


def end_app_process(udid: str, pid: int, run=sh, sleep=time.sleep) -> bool:
    """Ends the app process `pid` of simulator `udid` (SIGTERM, then SIGKILL); True when it is gone."""
    started = time.monotonic()
    found = app_process(udid, pid, run)
    if found is None:
        print(f"UI_HOST app end skipped: process {pid} is not Albumist in this simulator", flush=True)
        return False
    if found == "":
        print(f"UI_HOST app process {pid} had ended already", flush=True)
        return True
    if found == PS_FAILED:
        # No signal to an id nobody checked; the test ends the app through XCTest after its wait.
        print(f"UI_HOST app end skipped: ps could not check process {pid}", flush=True)
        return False
    for signal_name, wait in (("TERM", PID_TERM_WAIT), ("KILL", PID_KILL_WAIT)):
        run(["kill", f"-{signal_name}", str(pid)], timeout=10, quiet=True)
        for _ in range(int(wait * 2)):
            if app_process(udid, pid, run) == "":
                print(f"UI_HOST app process {pid} ended by SIG{signal_name} "
                      f"({time.monotonic() - started:.0f} s)", flush=True)
                return True
            sleep(0.5)
        print(f"UI_HOST app process {pid} still there {time.monotonic() - started:.0f} s after SIG{signal_name}", flush=True)
    return False


class HostGrants(threading.Thread):
    """Answers the tests' requests to the Mac, in log order, each time a test asks: gives the
    photo access back (UI_HOST_GRANT_PHOTOS, DeviceConditionUITests.grantFromHost; the CI
    simulator shows no iOS question after an access reset, and Settings opens on its first page,
    not on Albumist's), ends the app before the next launch (UI_HOST_TERMINATE_APP,
    UITestAppEnd.end; `terminate_app`) and, after a slow end, waits for the simulator before the
    launch (UI_HOST_SETTLE, UITestAppEnd.launch; `settle`)."""

    def __init__(self, udid: str, log_path: str, interval: float = 2, grant=None, terminate=None, answer=None,
                 calm=None):
        super().__init__(daemon=True)
        self.udid, self.log_path, self.interval = udid, log_path, interval
        self.grant = grant or self.grant_photos
        self.terminate = terminate or self.terminate_app
        self.calm = calm or self.settle_simulator
        self.answer = answer or (lambda path, text: write_host_answer(self.udid, path, text))
        self.stopped = threading.Event()
        # Guards the reading of the log (offset, tail): the last look in `stop` may come while the thread still answers.
        self.reading = threading.Lock()
        self.offset = 0
        self.tail = ""

    def grant_photos(self) -> bool:
        return grant_photos(self.udid)

    def settle_simulator(self) -> bool:
        return settle(lambda: simulator_probe(self.udid), limit=LAUNCH_SETTLE_LIMIT, step=LAUNCH_SETTLE_STEP,
                      going_on="the launch goes on")

    def terminate_app(self, asked: float | None, pid: int | None = None) -> bool:
        # With the app's process id: exactly that process (`end_app_process`); without (a
        # launch that wrote no id yet), by bundle id as before. True when the app is gone.
        if pid is not None:
            return end_app_process(self.udid, pid)
        return terminate_app(self.udid, asked)

    def check(self, last: bool = False) -> None:
        """Reads what was added to the log since the last call; one answer per complete request line. `last` (from
        `stop`): xcodebuild has ended, so a line without its line end is whole too, and no request is answered."""
        with self.reading:
            try:
                with open(self.log_path, encoding="utf-8", errors="replace") as log:
                    log.seek(self.offset)
                    chunk = log.read()
                    self.offset = log.tell()
            except OSError:
                chunk = ""
            complete, _, self.tail = (self.tail + chunk).rpartition("\n")
            if last:
                complete, self.tail = f"{complete}\n{self.tail}", ""
        # Whether the end of the request just before an "ended" one left the app gone.
        ended = False
        for kind, asked, detail in [] if last else host_requests(complete):
            if kind == "grant":
                granted = self.grant()
                # The test waits for this answer instead of a fixed 190 s (`write_host_answer`).
                if isinstance(detail, str):
                    self.answer(detail, "granted" if granted else "failed")
            elif kind == "settle":
                if isinstance(detail, str):
                    self.answer(detail, "settled" if self.calm() else "busy")
            elif kind == "ended":
                # The test stops waiting for XCTest's state on "ended" (UITestAppEnd.end).
                if isinstance(detail, str):
                    self.answer(detail, "ended" if ended else "not ended")
            else:
                # How old the request is when the Mac reads it (UI night 47733734432, 7.12.: the Mac began its end
                # about 60 s after the test asked, so the test's own end raced it; no line said where the time went).
                if asked is not None:
                    print(f"UI_HOST end request read {max(0.0, time.time() - asked):.0f} s after the test asked", flush=True)
                ended = self.terminate(asked, detail) is True
        # A failure shows in the job log at once, not only when the pass ends: a run cancelled
        # (or a runner lost) after it is still red for ui_evidence.py.
        for line in complete.splitlines():
            if LIVE.search(line) and not DATA_LINE.search(line):
                print(f"UI_LIVE {line[:LIVE_CUT]}", flush=True)

    def run(self) -> None:
        while not self.stopped.wait(self.interval):
            self.check()

    def stop(self) -> None:
        self.stopped.set()
        self.join(timeout=30)
        # Ü5 (2.12.2026): one last look, so a failure of the pass's last seconds (the thread looks every `interval`)
        # shows as UI_LIVE too, once: it reads on from where the thread stopped reading.
        self.check(last=True)


# Z158 (9.12.2026): the app's main thread stood still for 53 min in a type metadata accessor (UI run 48337978925,
# job 148428345360), and only its own stack was known. Apple's `sample` from the Mac read no stack on GitHub's Macs
# (an empty call graph with and without sudo, Mac proofs 48411928218 and 48432122568), so the app's hang watch reads
# every thread itself once its main thread has not answered for 10 s, and once more from 150 s on
# (MainThreadWatch+Threads.swift; StallThreads in the core): "UI_STALL_THREADS ..." and one "UI_STALL_THREAD ..."
# line per thread in the pass's live system log, echoed into the job log while the pass runs (StallThreadEcho).
STALL_THREAD = re.compile(r"\[app\.albumist\.ios:uitest\] (UI_STALL_THREADS? .*?)\s*$")
STALL_THREAD_LINES = 200


class StallThreadEcho(threading.Thread):
    """During a pass: the app's UI_STALL_THREADS and UI_STALL_THREAD lines from the pass's live system log
    (`<name>-swiftui.txt`, compact style: "<date> <time> F  Albumist[<pid>:<tid>] [app.albumist.ios:uitest] <line>"),
    from byte `offset` (where the file ended when the pass began) on, echoed into the job log every `interval` s, at
    most STALL_THREAD_LINES (three readings of a few dozen threads). As they come, not after the pass: a pass that never
    ends keeps them too (Z67, 10.12.2026: the device group of PR #114 lost its Mac after 65 min in "Run UI tests", with
    no log and no artifact; lines printed after the pass would have gone with it). `stop` takes a last look."""

    def __init__(self, path: str, offset: int = 0, interval: float = 5, out=None):
        super().__init__(daemon=True)
        self.path, self.offset, self.interval = path, offset, interval
        self.out = out or (lambda line: print(line, flush=True))
        self.stopped = threading.Event()
        # Guards the reading (offset, tail): the last look in `stop` may come while the thread still reads.
        self.reading = threading.Lock()
        self.tail = b""
        self.echoed = 0
        self.more = 0

    def check(self, last: bool = False) -> None:
        """Echoes the lines completed since the last look; `last`: the pass has ended, so a line without its line end is
        whole too, and the lines over the limit are counted in one line."""
        with self.reading:
            try:
                with open(self.path, "rb") as log:
                    log.seek(self.offset)
                    chunk = log.read()
                    self.offset = log.tell()
            except OSError:
                chunk = b""
            complete, _, self.tail = (self.tail + chunk).rpartition(b"\n")
            if last:
                complete, self.tail = complete + b"\n" + self.tail, b""
            for found in map(STALL_THREAD.search, complete.decode("utf-8", errors="replace").splitlines()):
                if not found:
                    continue
                if self.echoed < STALL_THREAD_LINES:
                    self.out(found.group(1))
                    self.echoed += 1
                else:
                    self.more += 1
            if last and self.more:
                self.out(f"UI_STALL_THREAD ... {self.more} more in {os.path.basename(self.path)}")
                self.more = 0

    def run(self) -> None:
        while not self.stopped.wait(self.interval):
            self.check()

    def stop(self) -> None:
        self.stopped.set()
        self.join(timeout=30)
        self.check(last=True)


def stall_thread_lines(path: str, offset: int = 0) -> list[str]:
    """What StallThreadEcho echoes of the pass from byte `offset` on, read at once (its tests)."""
    lines: list[str] = []
    StallThreadEcho(path, offset, out=lines.append).check(last=True)
    return lines


def device_state(udid: str) -> str:
    """"Booted", "Shutdown", ... of a simulator, or "" when simctl does not say (then unknown)."""
    code, listing = sh(["xcrun", "simctl", "list", "devices", "-j"], timeout=30, quiet=True)
    if code != 0:
        return ""
    try:
        for entries in json.loads(listing).get("devices", {}).values():
            for d in entries:
                if d.get("udid") == udid:
                    return str(d.get("state", ""))
    except (ValueError, AttributeError):
        pass
    return ""


class Watchdog(threading.Thread):
    """Stops xcodebuild when the simulator leaves "Booted" before the first test started.

    Hosted Macs sometimes lose the simulator 1-5 min into a pass ("Test crashed with signal term
    while preparing to run tests", then "device is not booted"; UI run 43893790053 lost 4-5 min
    per group waiting for xcodebuild to give up). The stop is written to the log as a
    UI_WATCHDOG line (an infrastructure line for `decide`) and counted as FLAKY_BOOT; the pass is
    then repeated once on an erased simulator like any other simulator failure."""

    def __init__(self, udid: str, log_path: str, process: subprocess.Popen, interval: float = 20):
        super().__init__(daemon=True)
        self.udid, self.log_path, self.process, self.interval = udid, log_path, process, interval
        self.stopped = threading.Event()
        self.fired = ""

    def read_log(self) -> str:
        try:
            with open(self.log_path, encoding="utf-8", errors="replace") as log:
                return log.read()
        except OSError:
            return ""

    def run(self) -> None:
        states: list[str] = []
        while not self.stopped.wait(self.interval):
            text = self.read_log()
            if STARTED.search(text):
                return
            states.append(device_state(self.udid))
            if watchdog_should_stop(text, states):
                # device_state can take up to 30 s; a test that started meanwhile must not be
                # stopped, so the log is read again right before the stop.
                if STARTED.search(self.read_log()):
                    return
                self.fired = states[-1]
                print(f"UI_WATCHDOG simulator {self.udid} is {self.fired} before the first test; stopping the pass", flush=True)
                self.process.terminate()
                try:
                    self.process.wait(timeout=60)
                except subprocess.TimeoutExpired:
                    self.process.kill()
                return

    def stop(self) -> None:
        self.stopped.set()


# Handed to the tests (xcodebuild passes TEST_RUNNER_X on as X): the Mac answers UI_HOST_ lines
# (HostGrants). Without it (a run in Xcode) the tests do not ask the Mac to end the app.
HOST_HELPER = "TEST_RUNNER_ALBUMIST_HOST_HELPER"


def runner_env(base: dict | None = None) -> dict:
    """The environment of xcodebuild for a pass: the job's own plus HOST_HELPER=1."""
    env = dict(os.environ if base is None else base)
    env[HOST_HELPER] = "1"
    if MTC_DYLIB:
        env["TEST_RUNNER_ALBUMIST_MTC_DYLIB"] = MTC_DYLIB
        if MTC_PROBE_ON:
            env["TEST_RUNNER_ALBUMIST_MTC_PROBE"] = "1"
    return env


# Set by run_group (mtc_dylib, the gate's probe): the Main Thread Checker for every app launch.
MTC_DYLIB = ""
MTC_PROBE_ON = False
CONSOLES: list[str] = []
# The passes of the group whose system log stream ended before the pass did (syslog_ended; the hang gate's
# UI_HANG_UNCHECKED), as "<label> (exit <status>)".
SYSLOG_ENDED: list[str] = []


def syslog_ended(stream, name: str, label: str) -> bool:
    """Whether the pass's system log stream ended by itself before the pass did; then the pass is noted in
    SYSLOG_ENDED and said in the log (UI_SYSLOG_ENDED). The stream is started once per pass, before xcodebuild: in Mac
    proof 48641983678 (10.12.2026) the simulator was not booted then, the stream ended at once ("device is not
    booted"), and no line of the app came in while the test ran (Z167); the same when the simulator shuts down during
    the pass. The app's hang lines after that were never recorded (second check of PR #117, M3)."""
    status = stream.poll()
    if status is None:
        return False
    SYSLOG_ENDED.append(f"{label} (exit {status})")
    print(f"UI_SYSLOG_ENDED {name} {label}: the system log stream ended by itself (exit {status}) before the pass did; "
          "the app's lines after that were not recorded", flush=True)
    return True


def swiftui_stream_command(udid: str) -> list[str]:
    """The live system log of a pass (`<name>-swiftui.txt`): SwiftUI's runtime warnings, the
    app's faults (UI_MAIN_HANG, UI_MAIN_STALL and the main thread checker line are faults,
    UITestSupport `note`) and navigation warnings.

    At the default level, not `--level debug` (until 25.11.): streaming at debug level makes
    every process of the simulator hand its debug and info messages to diagnosticd, which
    then filters them by the predicate. In the full UI run 45662948348 the simulator's
    diagnosticd was the second largest process after the app (PASS_TOP, about a quarter of
    a core on average in the device group), and every line the gates read from this file was
    a fault (UI_RUNTIME_WARNING type `F`). The default level keeps default, error and fault
    messages, so no line the gates use is lost.

    Not proven by a run: that SwiftUI's navigation warning ("no matching navigationDestination")
    and "Publishing changes from within view updates" arrive as faults too. They are Xcode
    runtime issues, which SwiftUI logs as faults, but run 45662948348 was green and had none
    (second review 25.11.). The first run that shows one settles it."""
    return ["xcrun", "simctl", "spawn", udid, "log", "stream", "--style", "compact",
            "--predicate", 'process == "Albumist" AND (subsystem == "com.apple.SwiftUI" OR messageType == fault '
                           'OR eventMessage CONTAINS[c] "navigationDestination")']


def run_pass(args, label: str, chosen: list[str], build: bool) -> tuple[int, str, str, float, bool]:
    """One xcodebuild run; returns (status, log text, result bundle path, start time, whether
    the watchdog stopped it)."""
    suffix = "" if label == "first" else f"-{label}"
    log_path = os.path.join(args.out, f"{args.name}{suffix}-log.txt")
    result = os.path.join(args.out, f"{args.name}{suffix}.xcresult")
    if args.xctestrun:
        command = ["xcodebuild", "test-without-building", "-xctestrun", args.xctestrun]
    else:
        command = ["xcodebuild", "test" if build else "test-without-building", "-project", args.project,
                   "-scheme", args.scheme, "CODE_SIGNING_ALLOWED=NO"]
    # One simulator, one test at a time, said explicitly: a scheme or Xcode default that turned
    # parallel testing on would clone the simulator on a 3-core, 7 GB runner (ChatGPT's pipeline
    # review 27.11.); every timing and repeat rule here assumes a single test process.
    command += ["-parallel-testing-enabled", "NO"]
    command += ["-destination", f"id={args.udid}", "-resultBundlePath", result] + chosen
    # A Mac proof's repeats of one test (mac-proof.yml input `iterations`; Z145: a rare red needs many tries); the
    # groups of ui.yml never pass it. Only the first pass: a repeat pass runs what failed once.
    iterations = getattr(args, "iterations", 1) or 1
    if label == "first" and iterations > 1:
        command += ["-test-iterations", str(iterations)]
    settled = time.monotonic()
    settle(lambda: simulator_probe(args.udid), limit=settle_limit(getattr(args, "deadline", 0) or 0, time.time()))
    timing(f"wait for the simulator before the {label} pass", settled)
    print(f"UI_PASS {args.name} {label}: {' '.join(chosen) or 'all tests'}", flush=True)
    # SwiftUI reports broken navigation (link without destination) and similar runtime problems
    # only in the system log, so it is recorded during the whole pass.
    swiftui_path = os.path.join(args.out, f"{args.name}-swiftui.txt")
    stall_offset = os.path.getsize(swiftui_path) if os.path.isfile(swiftui_path) else 0
    with open(swiftui_path, "a") as swiftui:
        stream = subprocess.Popen(swiftui_stream_command(args.udid), stdout=swiftui, stderr=subprocess.STDOUT)
    recorder = None
    if args.video and not os.path.exists(args.video):
        recorder = Recorder(args.udid, log_path, args.video)
        recorder.start()
    started = time.time()
    with open(log_path, "w") as log:
        process = subprocess.Popen(command, stdout=log, stderr=subprocess.STDOUT, env=runner_env())
        watchdog = Watchdog(args.udid, log_path, process)
        watchdog.start()
        grants = HostGrants(args.udid, log_path)
        grants.start()
        sampler = LoadSampler(f"{args.name} {label}")
        sampler.start()
        echo = StallThreadEcho(swiftui_path, stall_offset)
        echo.start()
        # Mac proof only (mac-proof.yml, mode ui): what the app does while XCTest waits for it to come to rest (A176).
        still = standstill.Standstill(log_path) if os.environ.get("UI_STANDSTILL") else None
        if still:
            still.start()
        status, hung = wait_until(process, getattr(args, "deadline", 0) or 0)
        sampler.halt()
        if still:
            still.stop()
        grants.stop()
        echo.stop()
        watchdog.stop()
        watchdog.join(timeout=90)
        sampler.finish()
    if hung:
        with open(log_path, encoding="utf-8", errors="replace") as log:
            test = running_test(log.read())
        with open(log_path, "a") as log:
            if test:
                log.write(f"\nUI_HANG pass {label}: {test} still running at the job's deadline; xcodebuild stopped\n")
            else:
                log.write(f"\nUI_DEADLINE pass {label} stopped at the job's deadline with no test running\n")
        print(f"::error title=UI {args.name}::The {label} pass did not end before the job's deadline"
              + (f" ({test} hangs); stopped." if test else "; no test was running, stopped."), flush=True)
        status = status or 1
    if watchdog.fired:
        with open(log_path, "a") as log:
            log.write(f"\nUI_WATCHDOG simulator {args.udid} left Booted (state {watchdog.fired}) before the first test; "
                      "pass stopped\n")
        BOOT_RETRIES.append(f"simulator left Booted (state {watchdog.fired}) before the first test of the {label} pass; "
                            "stopped by the watchdog")
        status = status or 1
    syslog_ended(stream, args.name, label)
    stream.terminate()
    if recorder:
        recorder.stop()
    # Before a repeat erases the simulator: the Main Thread Checker writes only to this file.
    CONSOLES.append(collect_console(args.udid, args.out, args.name, label))
    print(f"UI_PASS_TIME {args.name} {label} {int(time.time() - started)} s (exit {status})", flush=True)
    with open(log_path, encoding="utf-8", errors="replace") as log:
        text = log.read()
    # A pass stopped by the watchdog or at the deadline may leave a result bundle xcodebuild
    # could not finish; command_run then drops only the "not readable" finding (watchdog_bundle).
    return status, text, result, started, bool(watchdog.fired) or hung


RUNNING = re.compile(r"Test Case '-\[\w+\.(\w+) (\w+)\]' (started|passed|failed|skipped)")


def running_test(log: str) -> str | None:
    """"Class/test" of a test case that started and has no passed/failed/skipped line yet."""
    open_tests: list[str] = []
    for match in RUNNING.finditer(log):
        name = f"{match.group(1)}/{match.group(2)}"
        if match.group(3) == "started":
            open_tests.append(name)
        elif name in open_tests:
            open_tests.remove(name)
    return open_tests[-1] if open_tests else None


def wait_until(process, deadline: float, grace: float = 30) -> tuple[int, bool]:
    """(exit status, whether it hung): waits for `process` until the epoch second `deadline`
    (0: no deadline), then stops it: SIGINT first, which lets xcodebuild end the test and write
    its result bundle like Ctrl-C does; after `grace` seconds SIGTERM, after `grace` more SIGKILL."""
    if not deadline:
        return process.wait(), False
    try:
        return process.wait(timeout=max(1.0, deadline - time.time())), False
    except subprocess.TimeoutExpired:
        pass
    for stop in (lambda: process.send_signal(signal.SIGINT), process.terminate):
        stop()
        try:
            return process.wait(timeout=grace) or 1, True
        except subprocess.TimeoutExpired:
            continue
    process.kill()
    return process.wait() or 1, True


def never_at_rest(text: str) -> list[str]:
    """One line per test in which XCTest gave up waiting for the app to come to rest, with how often and for what."""
    test, counts = "before the first test", {}
    for line in text.splitlines():
        if begun := re.search(r"Test Case '-\[\w+\.(\w+) (\w+)\]' started", line):
            test = f"{begun.group(1)}.{begun.group(2)}"
        elif waited := NEVER_AT_REST.search(line):
            kinds = counts.setdefault(test, {})
            kinds[waited.group(1)] = kinds.get(waited.group(1), 0) + 1
    return [f"UI_NEVER_AT_REST {test} " + ", ".join(f"{kind} {count}" for kind, count in sorted(kinds.items()))
            for test, kinds in counts.items()]


def report(text: str, status: int, label: str) -> None:
    printed = 0
    for line in text.splitlines():
        if REPORT.search(line) and "/SourcePackages/" not in line:
            print(line)
            printed += 1
            if printed >= REPORT_LIMIT:
                print(f"UI_REPORT_CUT {label}: more than {REPORT_LIMIT} lines")
                break
    for line in never_at_rest(text):
        print(line)
    # A pass that fails before any test runs leaves nothing for the filter above.
    if status != 0 and "Test Case" not in text:
        for line in [l for l in text.splitlines() if "PREVIEW_JPEG" not in l][-40:]:
            print(f"UI_LOG_TAIL {label} {line[:400]}")
    for line in restart_context(text):
        print(f"UI_RESTART_CONTEXT {label} {line}")


CRASH_FRAMES = 25


def crash_summary(text: str, main_thread: bool = False) -> list[str]:
    """`crash_lines`, never raising: a damaged or foreign report must not end the group without
    its retry and result (second review of 976b084)."""
    try:
        return crash_lines(text, main_thread)
    except Exception:  # noqa: BLE001 - only a report: the run goes on without its summary
        return []


def crash_lines(text: str, main_thread: bool = False) -> list[str]:
    """The decisive part of an .ips crash report (a JSON header line, then a JSON body): the
    exception, the termination, the faulting thread with its name, queue and first CRASH_FRAMES
    frames (image and symbol), the app's last exception backtrace and `asi`. Device test03 in UI
    run 46231233600 (job 141247987362): SIGSEGV on thread 21, but the first 6000 characters
    printed only part of the main thread, and the result bundle's upload failed, so the crash
    could be placed neither in the app nor in the system. [] when the text is no such report.
    main_thread: only the main thread's frames, all of them (what a stalled runner hung in, Z539)."""
    _, _, rest = text.partition("\n")
    try:
        body = json.loads(rest)
    except ValueError:
        return []
    if not isinstance(body, dict) or not isinstance(body.get("threads"), list):
        return []
    images = [image.get("name") or image.get("path") or "?" for image in body.get("usedImages") or [] if isinstance(image, dict)]

    def frame(entry: dict) -> str:
        index = entry.get("imageIndex")
        image = images[index] if isinstance(index, int) and 0 <= index < len(images) else "?"
        symbol = entry.get("symbol") or f"+{entry.get('imageOffset', '?')}"
        return f"{image} {symbol}" + (f" + {entry['symbolLocation']}" if "symbolLocation" in entry else "")

    if main_thread:
        main = [thread for thread in body["threads"] if isinstance(thread, dict) and thread.get("queue") == "com.apple.main-thread"]
        return [f"  {number} {frame(entry)[:200]}" for thread in main[:1] for number, entry in enumerate(thread.get("frames") or [])
                if isinstance(entry, dict)]
    lines = []
    exception = body.get("exception") or {}
    if exception:
        lines.append("exception " + " ".join(str(exception.get(key)) for key in ("type", "signal", "subtype") if exception.get(key)))
    termination = body.get("termination") or {}
    if termination:
        lines.append("termination " + " ".join(str(termination.get(key)) for key in ("namespace", "indicator") if termination.get(key)))
    if body.get("asi"):
        lines.append(f"asi {json.dumps(body['asi'], ensure_ascii=False)[:600]}")
    threads = body["threads"]
    faulting = body.get("faultingThread")
    if isinstance(faulting, int) and 0 <= faulting < len(threads) and isinstance(threads[faulting], dict):
        thread = threads[faulting]
        lines.append(f"faulting thread {faulting}" + "".join(f" {key} {thread[key]}" for key in ("name", "queue") if thread.get(key)))
        lines += [f"  {number} {frame(entry)}" for number, entry in enumerate((thread.get("frames") or [])[:CRASH_FRAMES])
                  if isinstance(entry, dict)]
    backtrace = body.get("lastExceptionBacktrace") or []
    if backtrace:
        lines.append("last exception backtrace")
        lines += [f"  {number} {frame(entry)}" for number, entry in enumerate(backtrace[:CRASH_FRAMES]) if isinstance(entry, dict)]
    return lines


def print_crash_reports(paths: list[str], label: str) -> None:
    for path in paths:
        print(f"UI_CRASH_REPORT {label} {path}")
        try:
            with open(path, encoding="utf-8", errors="replace") as report_file:
                text = report_file.read()
        except OSError as error:
            text = str(error)
        # The decisive lines first (the faulting thread need not be the main thread), then the
        # head of the report as before.
        for line in crash_summary(text):
            print(f"UI_CRASH_SUMMARY {line}")
        if stall_report(path):
            # The report names only XCTest's watch; when the repeat is green, no result bundle keeps where the runner hung.
            for line in ["main thread (where the runner hung)"] + crash_summary(text, main_thread=True):
                print(f"UI_CRASH_SUMMARY {line}")
        for line in text[:6000].splitlines()[:150]:
            print(f"UI_CRASH {line}")


def command_run(args) -> int:
    began = time.time()
    try:
        return run_group(args)
    finally:
        try:
            budget_check(args.name, time.time() - began, getattr(args, "budget_min", 0) or 0)
        except Exception as error:  # a report: never in place of the run's exit code or error
            print(f"UI_BUDGET {args.name}: not checked ({type(error).__name__}: {error})", flush=True)


def budget_check(name: str, seconds: float, budget_min: float) -> bool:
    """The group's time against its budget (review P5-05: one verdict took 84 min, nobody saw
    which group grew). Prints UI_BUDGET; over the budget a warning on the run page and a line in
    the job summary. Never red: a slow Mac is no test result. True when within the budget."""
    minutes = seconds / 60
    within = not budget_min or minutes <= budget_min
    budget = f"budget {budget_min:g} min" if budget_min else "no budget"
    print(f"UI_BUDGET {name} {minutes:.1f} min ({budget}){'' if within else ' OVER'}", flush=True)
    if not within:
        text = (f"{name} took {minutes:.0f} min, over its budget of {budget_min:g} min "
                "(.github/ui-groups.json, budget_min): a slow Mac or a test that grew; see UI_PASS_TIME and UI_TIMING")
        print(f"::warning title=UI {name} over its time budget::{text}", flush=True)
        path = os.environ.get("GITHUB_STEP_SUMMARY")
        if path:
            with open(path, "a", encoding="utf-8") as out:
                out.write(f"\n**Time budget:** {text}\n")
    return within


def run_phase(args, only: list[str], skip: list[str], increase_contrast: bool, first: str = "first") -> dict:
    """One selection of the group on the prepared simulator: its pass and, after a simulator
    failure, the repeat on an erased one (prepared again with `increase_contrast`). `first` names
    the pass ("first", or "contrast" for the second phase of a group with --contrast-only); its
    repeat is "retry" or "contrast-retry". Returns its passes, its flaky record (without the boot
    retries), its logs, whether its last pass failed and whether only on the simulator or XCTest."""
    again_label = "retry" if first == "first" else f"{first}-retry"
    chosen = selection(only, skip)
    status, text, bundle_path, started, stopped = run_pass(args, first, chosen, build=True)
    report(text, status, first)
    crashes = crash_reports(started) if status else []
    # Whether the simulator is still there after a failed pass ("device is not booted").
    probe = sh(["xcrun", "simctl", "spawn", args.udid, "launchctl", "getenv", "HOME"], timeout=60, quiet=True)[1] if status else ""
    bundle = read_bundle(bundle_path) if status else []
    if stopped:
        bundle = watchdog_bundle(bundle)
    verdict, reasons = decide(status, text, crashes, probe[:4000], bundle)
    print(f"UI_VERDICT {args.name} {first}: {verdict}" + (f" ({'; '.join(reasons)})" if reasons else ""), flush=True)
    print_crash_reports(crashes + other_crash_reports(started) if status else [], first)
    passes = [(first, 0 if verdict == "pass" else (status or 1), verdict, reasons, text)]
    first_log, retry_reasons, retry_log, retry_result = text, [], None, None
    stays_red = False
    if verdict == "retry":
        retry_reasons = reasons
        retry = retry_arguments(only, skip, text)
        if retry is None:
            stays_red = True
            print(f"UI_VERDICT {args.name}: every selected test passed, nothing to repeat; the failed pass stays red")
        else:
            print(f"::warning title=UI {args.name}::The simulator failed ({'; '.join(reasons)}); no test found a problem. "
                  "The tests that did not pass run once more on an erased simulator.")
            deadline = getattr(args, "deadline", 0) or 0
            if deadline and deadline - time.time() < RETRY_BEFORE_RESET:
                print(f"UI_VERDICT retry skipped: {max(0, deadline - time.time()) / 60:.0f} min left before the job's "
                      "deadline, too little for an erase and a repeat")
                retry_result = "not started (too little time before the deadline)"
            elif not reset(args.udid, args.reduce_motion, increase_contrast):
                print("UI_VERDICT retry impossible: the simulator did not come back after the erase")
                retry_result = "not started (simulator did not come back)"
            elif deadline and deadline - time.time() < RETRY_AFTER_RESET:
                print(f"UI_VERDICT retry skipped: the erase took until {max(0, deadline - time.time()) / 60:.0f} min "
                      "before the job's deadline")
                retry_result = "not started (too little time before the deadline)"
            else:
                status, text, bundle_path, started, stopped = run_pass(args, again_label, retry, build=False)
                report(text, status, again_label)
                crashes = crash_reports(started) if status else []
                bundle = read_bundle(bundle_path) if status else []
                verdict, reasons = decide(status, text, crashes, bundle=watchdog_bundle(bundle) if stopped else bundle,
                                          earlier=first_log)
                # "infra": the repeat failed on the simulator or XCTest alone again.
                final = {"pass": "pass", "retry": "infra"}.get(verdict, "fail")
                if final == "infra" and any(r.startswith(ONE_REPEAT) for r in retry_reasons):
                    # Rule of 26.11.: one repeat for a late launch (and, Z4, for an app XCTest lost
                    # although it came up); a repeat that is not green is a real finding (second
                    # review: "no result" would hide it).
                    final = "fail"
                    cause = "a late launch" if any(r.startswith(LATE_LAUNCH_REASON) for r in retry_reasons) \
                        else "a runner that hung before its first test" if RUNNER_HUNG_REASON in retry_reasons \
                        else "an app XCTest lost although it came up"
                    reasons = [f"the repeat after {cause} was not green either (counted as red)"] + reasons
                again = daemon_crash_tests(first_log) & daemon_crash_tests(text)
                if final == "infra" and again:
                    # The daemon crashed again in the same test: likely caused by what the test
                    # does in the app (a huge accessibility tree, ...), so red, not "no result".
                    final = "fail"
                    reasons = ["testmanagerd crashed again in the same test: "
                               + ", ".join(f"{c}/{t}" for c, t in sorted(again)) + " (likely app-caused)"] + reasons
                print(f"UI_VERDICT {args.name} {again_label}: {final}" + (f" ({'; '.join(reasons)})" if reasons else ""), flush=True)
                print_crash_reports(crashes + other_crash_reports(started) if status else [], again_label)
                passes.append((again_label, 0 if final == "pass" else (status or 1), final, reasons, text))
                retry_log, retry_result = text, final
        if retry is None:
            retry_reasons = []
    record = flaky_record(args.name, first_log, retry_reasons, retry_log, retry_result)
    # The result is the last pass: the first one when nothing was repeated, else the repeat
    # (which ran every test that had not passed in the first one).
    failed = passes[-1][1] != 0
    infra_only = failed and passes[-1][2] in ("retry", "infra") and not stays_red
    return {"passes": passes, "record": record, "log": first_log + "\n" + (retry_log or ""),
            "failed": failed, "infra_only": infra_only}


# The second phase of a group with --contrast-only (the small iPhone group "accessibility" since
# 27.11.: AccessibilityUITests test5 left its own job "contrast", so that the groups of a full UI
# run and CI's macOS job fit the account's five Macs at once). After the first phase the
# simulator is shut down, erased, booted and prepared again with Reduce Motion as before and
# Increase Contrast and Reduce Transparency on (reset), so test5 meets the same fresh simulator
# as in its own job: the welcome screen, no library, the switches on before the app's first
# launch. Too little time before the job's deadline (before the erase, or after it, as for a
# repeat) or a simulator that does not come back: no result for the group (infra), never a green
# and never a red cut off by the deadline. A phase that did not start is no repeat: the flaky
# record keeps it out of "retries".
def contrast_phase(args, only: list[str]) -> dict:
    def left() -> float:
        deadline = getattr(args, "deadline", 0) or 0
        return deadline - time.time() if deadline else float("inf")
    print(f"UI_PHASE {args.name} contrast: erase, Increase Contrast on, then {' '.join(only)}", flush=True)
    started = time.monotonic()
    why = ""
    if left() < RETRY_BEFORE_RESET:
        why = f"{max(0, left()) / 60:.0f} min left before the job's deadline"
    elif not reset(args.udid, args.reduce_motion, True):
        why = "the simulator did not come back after the erase"
    elif left() < RETRY_AFTER_RESET:
        why = f"the erase took until {max(0, left()) / 60:.0f} min before the job's deadline"
    timing("contrast phase: simulator erased and prepared", started)
    if why:
        reasons = [f"contrast phase not started ({why})"]
        print(f"::warning title=UI {args.name}::{reasons[0]}: no result for this group", flush=True)
        print(f"UI_VERDICT {args.name} contrast: infra ({reasons[0]})", flush=True)
        return {"passes": [("contrast", 1, "infra", reasons, "")], "log": "", "failed": True, "infra_only": True,
                "record": {"retries": [], "flaky": []}}
    return run_phase(args, only, [], True, first="contrast")


def run_group(args) -> int:
    global MTC_DYLIB, MTC_PROBE_ON
    os.makedirs(args.out, exist_ok=True)
    gate = load_gate()
    MTC_DYLIB = ""
    if gate["main_thread_checker"].get("inject", True):
        found = mtc_dylib(args.udid)
        if not found:
            print("::warning title=UI Main Thread Checker::library of the simulator runtime not found: "
                  "this group runs without the checker", flush=True)
        elif not mtc_preflight(args.udid, found):
            print(f"::warning title=UI Main Thread Checker::{found} stopped a test launch: this group runs without "
                  "the checker", flush=True)
        else:
            MTC_DYLIB = found
    MTC_PROBE_ON = bool(gate["main_thread_checker"].get("probe"))
    print(f"UI_MTC_DYLIB {MTC_DYLIB or 'none (the app runs without the Main Thread Checker)'}", flush=True)
    CONSOLES.clear()
    SYSLOG_ENDED.clear()
    if args.increase_contrast:
        prepare(args.udid, increase_contrast=True, basics=False)
    phases = [run_phase(args, args.only, args.skip, args.increase_contrast)]
    contrast_only = getattr(args, "contrast_only", None) or []
    if contrast_only:
        phases.append(contrast_phase(args, contrast_only))
    passes = [p for phase in phases for p in phase["passes"]]
    record = phases[0]["record"]
    for phase in phases[1:]:
        record["retries"] += phase["record"]["retries"]
        record["flaky"] += phase["record"]["flaky"]
    record["boot"] = boot_retries(args.out)
    record["sweep_skips"] = sweep_skips("\n".join(phase["log"] for phase in phases))
    write_flaky(args, record)
    # A test that failed in any phase makes the group red; otherwise a phase without a result
    # (the simulator or XCTest failed in every pass of it, or it could not start) leaves the
    # group without one (never green).
    failed = any(phase["failed"] for phase in phases)
    infra_only = failed and not any(phase["failed"] and not phase["infra_only"] for phase in phases)
    system_log_path = os.path.join(args.out, f"{args.name}-swiftui.txt")
    if swiftui_warnings(system_log_path) != 0:
        failed, infra_only = True, False
    # The video first: its base64 lines are most of the job log, and the reports below are read
    # from the log's end (a tail of 350 lines held only video in UI run 44870948643).
    if args.video:
        video_to_log(args.video)
    # A red of the hang or Main Thread Checker gate is a measurement of the app itself (a hang of fail_ms or more in
    # its own code, a report of UI work off the main thread): it stays red when every pass also failed on the
    # simulator or XCTest, as the SwiftUI warnings above. Until A110 it became "no result" then, and a green re-run
    # of the job dropped the measured hang (second check of PR #117, M1).
    if quality_gates(args.name, system_log_path, "\n".join(CONSOLES), gate,
                     watch=not getattr(args, "no_hang_watch", False), ended=SYSLOG_ENDED,
                     output="\n".join(p[4] for p in passes)):
        failed, infra_only = True, False
    if args.a11y_summary:
        joined = "\n".join(p[4] for p in passes)
        print(f"A11Y_SUMMARY {args.name} fails {joined.count('A11Y_FAIL ')} warnings {joined.count('A11Y_WARN ')}")
    write_summary(args.name, passes)
    # The line ui_evidence.py reads in the job log: only "fail" is a red for the group's key.
    result = "infra" if infra_only else ("fail" if failed else "pass")
    print(f"UI_RESULT {args.name} {result}", flush=True)
    if infra_only:
        # Every pass failed on the simulator or XCTest alone (the repeat too, or it could not
        # start): no test result for the group. The workflow fails the job in its own step "No
        # test result (simulator or XCTest failed in every pass)" instead of "Run UI tests".
        reasons = "; ".join(passes[-1][3]) or "no reason found"
        with open(os.path.join(args.out, NO_TEST_RESULT), "w", encoding="utf-8") as marker:
            marker.write(reasons + "\n")
        print(f"::warning title=UI {args.name}::No test result: the simulator or XCTest failed in every pass "
              f"({reasons}). Neither green nor red for this group; start it again.")
        return NO_TEST_EXIT
    return 1 if failed else 0


# --- Hang watch and Main Thread Checker (owner's decision 16.11.2026) -----------------------------

GATE_FILE = ".github/hang-gate.json"
CONSOLE_FILE = "albumist-console.log"
MAIN_HANG = re.compile(r"\bUI_MAIN_HANG (\d+) ms (\w+) in \[(.*?)\]:\s*(.*?)\s*$")  # a hang without a stack ends in "]: "
MTC_STATE = re.compile(r"\bUI_FACT main thread checker (active|not active)\b")
MTC_START = re.compile(r"Main Thread Checker: (.+?)\s*$")
MTC_FRAME = re.compile(r"^\s*\d+\s+(\S+)\s+0x[0-9a-fA-F]+\s+(.*?)\s*$")
MTC_PROBE = "MainThreadCheckerProbe"
OWN_IMAGES = ("Albumist", "Albumist.debug.dylib")
HANG_KINDS = ("app", "test", "start", "inactive", "starved", "system", "unknown")
# The app's ping goes out up to one watch tick (50 ms, MainThreadWatch.tick) after the main thread
# last answered, so a wait is measured up to 50 ms short: a line from limit - 50 ms counts.
MAIN_HANG_SLACK_MS = 50
# A system app the preflight launches with the checker inserted (always on the simulator).
PREFLIGHT_APP = "com.apple.Preferences"


def load_gate(path: str = "") -> dict:
    """The gate settings (GATE_FILE in the checkout this script belongs to, whatever the working
    directory); a missing or broken file means 'report' for both (never red by accident)."""
    path = path or os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", GATE_FILE)
    default = {"hangs": {"mode": "report", "limit_ms": 250, "known": []},
               "main_thread_checker": {"mode": "report", "inject": True, "probe": True, "known": []}}
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
        if not isinstance(data, dict) or not all(isinstance(data.get(k, {}), dict) for k in default):
            raise ValueError("not an object of objects")
    except (OSError, ValueError) as error:
        print(f"::warning::{path} not readable ({error}): hang watch and Main Thread Checker only report", flush=True)
        return default
    for key, value in default.items():
        data.setdefault(key, {})
        for field, fallback in value.items():
            data[key].setdefault(field, fallback)
    return data


def known_up_to(entry: dict) -> int:
    """Up to how many ms a hang at a 'known' place is accepted: the entry's 'up_to_ms' (Z169, 22.12.2026). An entry
    used to hold for any length, so one for a slow place would also have let the 53 minutes of Z158 pass there. Without
    a whole number of ms the entry accepts nothing, with a warning: a typo must not make the gate weaker."""
    value = entry.get("up_to_ms")
    if isinstance(value, bool) or not isinstance(value, int) or value <= 0:
        print(f"::warning::{GATE_FILE}: 'known' hang {entry.get('stack')!r} has no whole number of ms as up_to_ms "
              f"({value!r}): its hangs count", flush=True)
        return 0
    return value


def known_entry(known: list[dict], *texts: str) -> dict | None:
    """The 'known' entry whose place is part of one of the texts."""
    for entry in known:
        places = [entry.get(k) for k in ("stack", "api") if entry.get(k)]
        if places and any(place in text for place in places for text in texts):
            return entry
    return None


def parse_hangs(text: str, limit_ms: int) -> list[dict]:
    hangs = []
    for line in text.splitlines():
        match = MAIN_HANG.search(line)
        if match and int(match.group(1)) >= limit_ms:
            hangs.append({"ms": int(match.group(1)), "kind": match.group(2),
                          "sections": match.group(3), "stack": match.group(4)})
    return hangs


# What the app's own file says of a stall of its main thread (UITestStalls prints it): how long it was, the whole stack read
# 2 s, 5 s and then every 5 s into it (MainThreadWatch.nextStackAt), and at 10 s one line for every thread (StallThreads).
STALL_LENGTH = re.compile(r"UI_FACT main stall (\d+(?:\.\d+)?) s from (\S+) UTC")
STALL_READING = re.compile(r"UI_FACT main stack after (\d+(?:\.\d+)?) s of the stall from (\S+) UTC:(.*)")
READING_HEAD = re.compile(r"UI_FACT UI_STALL_THREADS after (\S+) s of the (.*?)(\S+) UTC: (\d+) threads")
READING_THREAD = re.compile(r"UI_FACT (UI_STALL_THREAD (\d+)/(\d+) (.*))")
READING_LIMIT = 1000  # StallThreads.lineLimit: a line of this length was cut
# At most this long before the first reading, between two and after the last one: shorter than fail_ms, so code of ours that no
# reading saw cannot have stood that long at a stretch.
READING_GAP = 6.0
# So many readings at least: fewer than three say too little of a hang that counts (2 s, 5 s and 10 s into it).
READINGS = 3
# A reading that was due this short before the stall ended may be missing.
READING_LATE = 0.3


def shader_up_to(settings: dict) -> int:
    """Up to how many ms a hang can be Metal's (the gate's 'shader_up_to_ms'); without a whole number of ms none is, with a
    warning when something else stands there: a typo must not make the gate weaker (as known_up_to)."""
    value = settings.get("shader_up_to_ms")
    if value is None:
        return 0
    if isinstance(value, bool) or not isinstance(value, int) or value <= 0:
        print(f"::warning::{GATE_FILE}: shader_up_to_ms {value!r} is no whole number of ms: every hang of ours counts", flush=True)
        return 0
    return value


def is_entry_frame(frame: str) -> bool:
    """The entry point at the bottom of every stack of the main thread (as HangKind.isAppFrame)."""
    image, _, symbol = frame.strip().partition(" ")
    symbol = re.sub(r" \+ \d+$", "", symbol)
    return image in OWN_IMAGES and (symbol == "main" or "$main" in symbol or "entry_point" in symbol)


def in_shader_compiler(stack: str) -> bool:
    """Whether a whole stack of the main thread waits for Metal's shader compiler with nothing of ours on it but the entry
    point: no frame that names Albumist in any way. Without the entry point the stack was cut, and what called Metal is
    not known."""
    frames = [frame.strip() for frame in stack.split(" | ")]
    entries = [frame for frame in frames if is_entry_frame(frame)]
    return (bool(entries) and not any("Albumist" in frame for frame in frames if frame not in entries)
            and any(frame.startswith("Metal ") and "MTLCompiler" in frame for frame in frames))


def may_hold_the_compiler(thread: str) -> bool:
    """Whether a thread's line (StallThreads.line) can be code of ours that the main thread waits for: a frame of ours on a
    thread that waits or is in Metal itself (the globe and the film make their pipelines off the main thread), or a cut line."""
    text = READING_THREAD.search(thread)
    describe, _, stack = text[4].partition(": ") if text else ("", "", "")
    if not stack or len(text[1]) >= READING_LIMIT:
        return True
    if describe.startswith("'main' "):
        return False
    return "Albumist" in stack and (" running " not in f"{describe} " or "Metal " in stack or "MTL" in stack)


class StallReadings:
    """The app's readings of its stalls in the passes' output, by the time of day a stall began."""

    def __init__(self, output: str):
        self.lengths: dict[str, float] = {}
        self.stacks: dict[str, dict[float, str]] = {}
        self.threads: dict[str, dict[int, str]] = {}
        self.thread_count: dict[str, int] = {}
        threads_after: dict[str, str] = {}
        reading = None  # the stall the UI_STALL_THREAD lines below a head belong to
        for line in output.splitlines():
            if match := STALL_READING.search(line):
                self.keep(self.stacks.setdefault(match[2], {}), float(match[1]), match[3].strip())
            elif match := STALL_LENGTH.search(line):
                self.lengths[match[2]] = max(float(match[1]), self.lengths.get(match[2], 0.0))
            elif match := READING_HEAD.search(line):
                # Only the first reading of a stall: from 150 s on there is a second one (StallThreads.againAfter).
                first = threads_after.setdefault(match[3], match[1]) if match[2] == "stall from " else ""
                reading = match[3] if first == match[1] else None
                if reading:
                    self.thread_count[reading] = max(int(match[4]), self.thread_count.get(reading, 0))
            elif reading and (match := READING_THREAD.search(line)):
                self.keep(self.threads.setdefault(reading, {}), int(match[2]), line)
        self.ambiguous = self.match_starts()

    def match_starts(self) -> set[str]:
        """The stacks use the original clock, the duration line uses end minus whole milliseconds.
        A rounding boundary can separate them by one tenth. Never share a reading between stalls."""
        day = 864000
        by_time = {}
        for start in self.stacks.keys() | self.thread_count.keys():
            if (tick := self.tenth(start)) is not None:
                by_time.setdefault(tick % day, []).append(start)
        candidates, used = {}, {}
        for start in self.lengths:
            if (tick := self.tenth(start)) is None:
                continue
            matches = [name for delta in (-1, 0, 1) for name in by_time.get((tick + delta) % day, [])]
            if matches:
                candidates[start] = matches
                for name in matches:
                    used[name] = used.get(name, 0) + 1
        ambiguous = set()
        for start, matches in candidates.items():
            if len(matches) != 1 or used[matches[0]] != 1:
                ambiguous.add(start)
            elif start != matches[0]:
                self.lengths[matches[0]] = self.lengths.pop(start)
        return ambiguous

    @staticmethod
    def tenth(start: str) -> int | None:
        # Swift rounds the seconds field on its own, so 59.99 can print as 60.0.
        if m := re.fullmatch(r"([01]\d|2[0-3]):([0-5]\d):([0-5]\d\.\d|60\.0)", start):
            return int(m[1]) * 36000 + int(m[2]) * 600 + int(m[3].replace(".", ""))
        return None

    @staticmethod
    def keep(seen: dict, key, text: str) -> None:
        """Two different texts for one moment: two launches that stalled at the same time of day, so neither is known."""
        seen[key] = text if seen.get(key, text) == text else ""

    def in_the_compiler(self, start: str) -> str:
        """What proves that the stall from `start` was a wait for Metal's shader compiler; empty when nothing does."""
        if start in self.ambiguous:
            return ""
        length, seen, threads = self.lengths[start], self.stacks.get(start, {}), self.threads.get(start, {})
        due = 1 + int(max(length - READING_LATE, 0) // 5)
        times = [0.0, *sorted(seen), length]
        if len(seen) < max(READINGS, due) or any(later - earlier > READING_GAP for earlier, later in zip(times, times[1:])):
            return ""
        if not all(in_shader_compiler(stack) for stack in seen.values()):
            return ""
        count = self.thread_count.get(start, 0)
        if not count or set(threads) != set(range(1, count + 1)) or any(may_hold_the_compiler(line) for line in threads.values()):
            return ""
        return f"read {', '.join(f'{t:.1f}' for t in sorted(seen))} s into the stall from {start} UTC, {count} threads read"


def shader_waits(hangs: list[dict], output: str, slack: float = 0.06) -> dict[int, str]:
    """{index in `hangs`: the readings} of the app hangs in which the main thread waited for Metal's shader compiler (Z168).
    A hang's kind comes from one reading 0.2 s into it. In UI run 51352477410 (23.12.2026, group undo) that one saw a card
    being laid out, and the four readings from 2 s to 15 s all saw Apple's drawing wait for the simulator's compiler, on a
    Mac with a load of 411: 18.2 s that were not ours. Only what the readings prove counts (StallReadings.in_the_compiler):
    every reading that was due, at least READINGS, none further apart than READING_GAP from the start to the end, each in the
    compiler, and no thread of ours that could hold it. A hang is found by its length; when a stall of the same length is not
    proven, or there are fewer stalls than hangs of any kind, none of them is (a stall that ran past the end of a test has no
    line)."""
    readings = StallReadings(output)
    proven = {}
    for index, hang in enumerate(hangs):
        same = [start for start, length in readings.lengths.items() if abs(length - hang["ms"] / 1000) <= slack]
        proofs = [readings.in_the_compiler(start) for start in same]
        alike = sum(abs(other["ms"] - hang["ms"]) <= 2000 * slack for other in hangs)
        if hang["kind"] == "app" and proofs and all(proofs) and alike <= len(proofs):
            proven[index] = "; ".join(proofs)
    return proven


def proven_shader_waits(hangs: list[dict], output: str, settings: dict, fail: int) -> dict[int, str]:
    """shader_waits for the hangs that would count, up to the gate's limit. An error in it must not open the gate
    (quality_gates turns one into 'not red' for the whole group): then every hang counts, with a warning."""
    try:
        most = shader_up_to(settings)
        return {i: proof for i, proof in shader_waits(hangs, output).items() if fail - MAIN_HANG_SLACK_MS <= hangs[i]["ms"] <= most}
    except Exception as error:  # noqa: BLE001 - see above
        print(f"::warning::the later readings of the main thread could not be checked ({error!r}): every hang of ours counts", flush=True)
        return {}


# The main thread in the reading of every thread, 10 s into a stall, and from how many percent of a core on it computes itself. The
# share alone decides: every wait of the simulator read 0 %, the stall of Z798 100 % and that of Z797 75.8 %, the last one in Mach's
# state "uninterruptible".
MAIN_THREAD = re.compile(r"UI_STALL_THREAD \d+/\d+ 'main' qos \S+ .*?\bcpu (\d+(?:\.\d+)?) %: ")
COMPUTES_FROM = 50.0
# The readings of the main thread up to that one (s): what it did later says nothing about whom it computed for.
THREADS_READ_BY = 11.0
# Kinds that come from the frames of one reading alone, 0.2 s into the hang (HangKind), so later readings may know better.
# `start`, `inactive` and `starved` come from the app's or the Mac's state and stay what they are, by design.
IOS_ALONE = ("system", "unknown")
KINDS_OF_ONE_READING = (*IOS_ALONE, "test")
WAYS_TO_WAIT = ("libsystem_", "libdispatch.", "libc++", "libobjc", "libRPAC.", "Foundation -[NSCondition")
TEST_IMAGES = ("XCT", "libXCT", "libAX", "AXRuntime", "AXCore")


def system_up_to(settings: dict) -> int:
    """Up to how many ms a hang that no reading ties to Albumist stays uncounted (the gate's 'system_up_to_ms'); without a whole
    number of ms every one of fail_ms or more counts, with a warning: a typo must not make the gate weaker (as known_up_to)."""
    value = settings.get("system_up_to_ms")
    if isinstance(value, bool) or not isinstance(value, int) or value <= 0:
        print(f"::warning::{GATE_FILE}: system_up_to_ms {value!r} is no whole number of ms: every hang of iOS alone counts too", flush=True)
        return 0
    return value


def frames_of(stack: str) -> list[str]:
    return [re.sub(r" \+ \d+$", "", frame.strip()) for frame in stack.split(" | ")]


def is_test_frame(frame: str) -> bool:
    """XCTest and the accessibility runtime it reads the screen with (as HangKind.isTestFrame)."""
    image = frame.strip().split(" ", 1)[0]
    return "Accessibility" in image or image.startswith(TEST_IMAGES)


def is_whole(stack: str) -> bool:
    """Down to the entry point: a reading holds the 64 deepest frames, and XCTest stands near the bottom."""
    return any(map(is_entry_frame, stack.split(" | ")))


def place_of_ours(stack: str) -> str:
    """Our place in a later reading's whole stack, written as the hang's own line writes it (HangKind.shortStack), when HangKind
    would call that stack `app`; else empty: none of our code but the entry point, or XCTest asked for it."""
    frames = frames_of(stack)
    own = [i for i, frame in enumerate(frames)
           if frame.split(" ", 1)[0] in OWN_IMAGES and not is_entry_frame(frame) and "MainThreadWatch" not in frame]
    if not own or any(is_test_frame(frame) for frame in frames[own[0]:]):
        return ""
    return " | ".join(([frames[own[0] - 1]] if own[0] else []) + [frames[i] for i in own[:6]])


def waited_in(stack: str) -> str:
    """One place of a whole stack for a line of the log: Metal's shader compiler, or the innermost frame that is not one of the
    system's own ways to wait."""
    if in_shader_compiler(stack):
        return "Metal's shader compiler"
    frames = frames_of(stack)
    return next((frame for frame in frames if not frame.startswith(WAYS_TO_WAIT)), frames[0])[:100]


def what_was_read(readings: StallReadings, starts: list[str]) -> str:
    """For the log: where the later readings of the stalls saw the main thread, and the threads with our code beside it. Such a thread
    alone does not count: it may hold what the main thread waits for (an app fault), or just wait for Vision as in every analysis."""
    seen = [f"{after:.1f} s {waited_in(stack)}" for start in starts for after, stack in sorted(readings.stacks.get(start, {}).items()) if stack]
    beside = [match[4] for start in starts for _, line in sorted(readings.threads.get(start, {}).items())
              if (match := READING_THREAD.search(line)) and "Albumist" in match[4] and "MainThreadWatch" not in match[4]
              and not match[4].startswith("'main' ")]
    ours = []
    for text in beside[:3]:
        thread, _, stack = text.partition(": ")
        ours.append(f"a thread of ours beside it: {thread}: " + " | ".join(f for f in stack.split(" | ") if "Albumist" in f)[:300])
    return "; ".join([*seen, *ours]) or "no later reading of it"


def stalls_of(readings: StallReadings, seconds: float, slack: float) -> list[str]:
    """The starts of the stalls of that length; when there is none, of those whose own line was lost, by their last reading."""
    same = [start for start, length in readings.lengths.items() if abs(length - seconds) <= slack]
    return same or [start for start, seen in readings.stacks.items()
                    if start not in readings.lengths and -READING_LATE <= seconds - max(seen) <= READING_GAP]


def hangs_without_a_line(hangs: list[dict], output: str, fail: int, slack: float = 0.06) -> list[dict]:
    """The stalls of fail_ms or more in the app's own file that no UI_MAIN_HANG line of the system log tells of, as hangs of kind
    `unknown`: the system log lost such a line in 1 of 26 launches (Z107), and then nothing said that the app had stood still."""
    left = [hang["ms"] / 1000 for hang in hangs]
    missing = []
    for start, length in sorted(StallReadings(output).lengths.items()):
        if length * 1000 < fail - MAIN_HANG_SLACK_MS:
            continue
        if line := next((seconds for seconds in left if abs(seconds - length) <= slack), None):
            left.remove(line)
        else:
            missing.append({"ms": round(length * 1000), "kind": "unknown", "sections": "unmarked",
                            "stack": f"no line in the system log for the stall from {start} UTC"})
    return missing


def late_hangs(hangs: list[dict], output: str, settings: dict, fail: int, slack: float = 0.06) -> tuple[dict[int, tuple[str, str]], dict[int, str]]:
    """The hangs of fail_ms or more whose first reading did not call them `app` (Z798, 30.12.2026). In the night run 52650679563 the
    main thread stood 153.6 s in SwiftUI's layout of our photo grid; the one reading 0.2 s into it saw only frames of iOS, so it was
    `system` and the group green. Returns ({index: (place, proof)} of those that are Albumist's after all, {index: what the
    readings saw} of the others, which are said loudly but do not count). Ours is
    - one of KINDS_OF_ONE_READING when a later reading (2 s, 5 s, then every 5 s) saw our code (place_of_ours; after a first reading
      in XCTest only a whole stack says who called it),
    - one of IOS_ALONE when the main thread itself computed in the reading of every thread at 10 s (COMPUTES_FROM) and no reading up
      to then saw XCTest or Metal's shader compiler: iOS computes on it only for our views,
    - one of IOS_ALONE when it is longer than system_up_to_ms, whatever it waited for."""
    ours: dict[int, tuple[str, str]] = {}
    others: dict[int, str] = {}
    long = {i: hang for i, hang in enumerate(hangs) if hang["kind"] != "app" and hang["ms"] >= fail - MAIN_HANG_SLACK_MS}
    if not long:
        return ours, others
    readings = StallReadings(output)
    most = system_up_to(settings)
    for index, hang in long.items():
        kind = hang["kind"]
        starts = stalls_of(readings, hang["ms"] / 1000, slack)
        stacks = [(start, after, stack) for start in starts for after, stack in sorted(readings.stacks.get(start, {}).items())]
        places = [(place, start, after) for start, after, stack in stacks
                  if (kind != "test" or is_whole(stack)) and (place := place_of_ours(stack))]
        # A compiler or XCTest reading explains only its own stall, never another of the same length.
        elsewhere = {start for start, after, stack in stacks if after <= THREADS_READ_BY
                     and (in_shader_compiler(stack) or any(map(is_test_frame, stack.split(" | "))))}
        computed = [(start, match[1]) for start in starts if start not in elsewhere for line in readings.threads.get(start, {}).values()
                    if (match := MAIN_THREAD.search(line)) and float(match[1]) >= COMPUTES_FROM]
        if kind in KINDS_OF_ONE_READING and places:
            place, start, _ = places[0]
            when = ", ".join(f"{after:.1f}" for _, other, after in places if other == start)
            ours[index] = (place, f"our code was read {when} s into the stall from {start} UTC")
        elif kind in KINDS_OF_ONE_READING and readings.ambiguous.intersection(starts):
            ours[index] = (hang["stack"], "ambiguous start times for the later readings")
        elif kind in IOS_ALONE and computed:
            start, cpu = computed[0]
            ours[index] = (hang["stack"], f"the main thread itself computed (cpu {cpu} %) at the reading of every thread of the stall from {start} UTC")
        elif kind in IOS_ALONE and hang["ms"] > most:
            ours[index] = (hang["stack"], f"longer than {most} ms, whatever it waited for ({what_was_read(readings, starts)})")
        else:
            others[index] = what_was_read(readings, starts)
    return ours, others


def proven_late_hangs(hangs: list[dict], output: str, settings: dict, fail: int) -> tuple[dict[int, tuple[str, str]], dict[int, str]]:
    """late_hangs; an error in it must not open the gate (as in proven_shader_waits): then every such hang of iOS alone counts."""
    try:
        return late_hangs(hangs, output, settings, fail)
    except Exception as error:  # noqa: BLE001 - see above
        print(f"::warning::the later readings of the main thread could not be checked ({error!r}): every long hang of iOS alone counts",
              flush=True)
        long = {i: hang for i, hang in enumerate(hangs) if hang["kind"] != "app" and hang["ms"] >= fail - MAIN_HANG_SLACK_MS}
        unread = "its later readings could not be checked"
        return ({i: (hang["stack"], unread) for i, hang in long.items() if hang["kind"] in KINDS_OF_ONE_READING},
                {i: unread for i, hang in long.items() if hang["kind"] not in KINDS_OF_ONE_READING})


def gate_fail_ms(settings: dict) -> int:
    """From how many ms an app hang counts for the gate (A110, 10.12.2026): the gate's 'fail_ms',
    never below 'limit_ms'. Without it every reported app hang counts (as before A110). A value
    that is no whole number of ms counts from 'limit_ms' too, with a warning: a typo must not make
    the gate weaker (test_quality_gates.py checks the shipped file)."""
    limit = int(settings["limit_ms"])
    value = settings.get("fail_ms")
    if value is None:
        return limit
    if isinstance(value, bool) or not isinstance(value, int) or value <= 0:
        print(f"::warning::{GATE_FILE}: fail_ms {value!r} is no whole number of ms: hangs count from {limit} ms",
              flush=True)
        return limit
    return max(value, limit)


@contextlib.contextmanager
def quality_report(name: str, part: str):
    """Keep the other gate's findings and the count already measured before a summary write."""
    try:
        yield
    except Exception as error:  # noqa: BLE001 - a broken report must not hide the test result
        print(f"::warning title=UI {name}::{part} report failed: {error!r}", flush=True)


def hang_report(name: str, log_path: str, gate: dict, summary: str | None = None, watch: bool = True,
                ended: list[str] | tuple = (), output: str = "") -> tuple[int, int]:
    """The group's hangs of 250 ms or more (UI_MAIN_HANG lines of the app, from the system log of
    every pass): UI_HANG_COUNT per kind, UI_HANG_APP per place of Albumist's code (count, longest,
    sections), UI_HANG_GATE, a table in the job summary; UI_HANG_UNCHECKED when the log holds no
    launch of the app or the log stream of a pass ended before the pass (`ended`, from syslog_ended).
    `watch` False: the app under test has no hang watch (the Release build of release-smoke), so a
    log without its lines is no blind pass. Returns (new app hangs, all app hangs); new = of the
    gate's fail_ms or more (gate_fail_ms; measured up to MAIN_HANG_SLACK_MS short, as limit_ms) and
    not in the gate's 'known' list, or longer than its entry there accepts (known_up_to). Shorter app
    hangs are reported the same way, but never count. `output`: the passes' test output with the app's
    later readings; a hang they prove to be Metal's is `system`, never silently (shader_waits), and a long one they prove to be
    ours counts although its first reading saw only iOS (late_hangs)."""
    settings = gate["hangs"]
    limit = int(settings["limit_ms"])
    fail = gate_fail_ms(settings)
    try:
        with open(log_path, encoding="utf-8", errors="replace") as f:
            text = f.read()
    except OSError:
        text = ""
    hangs = parse_hangs(text, limit - MAIN_HANG_SLACK_MS)
    try:
        lost = hangs_without_a_line(hangs, output, fail) if watch else []
    except Exception as error:  # noqa: BLE001 - as in proven_late_hangs; the hangs the system log has are still checked
        print(f"::warning::the app's own list of its stalls could not be read ({error!r})", flush=True)
        lost = []
    hangs += lost
    waits = proven_shader_waits(hangs, output, settings, fail)
    late, others = proven_late_hangs(hangs, output, settings, fail)
    for index, (place, proof) in late.items():
        hang = hangs[index]
        print(f"UI_HANG_LATE {name} {hang['ms']} ms counts as app: {proof}; its first reading saw ({hang['kind']}): {hang['stack']}", flush=True)
        hang["kind"], hang["stack"] = "app", place
    for index, seen in others.items():
        hang = hangs[index]
        print(f"UI_HANG_LONG {name} {hang['ms']} ms {hang['kind']}, not counted: {seen}; its first reading saw: {hang['stack']}", flush=True)
        print(f"::warning title=UI {name} hangs::a hang of {hang['ms']} ms ({hang['kind']}) was not seen in Albumist's code and does not count "
              f"({seen}; UI_HANG_LONG, docs/TESTFLIGHT.md, Hänger-Tor)", flush=True)
    for index, proof in waits.items():
        hang = hangs[index]
        hang["kind"] = "system"
        print(f"UI_HANG_SHADER {name} {hang['ms']} ms counts as system: the main thread waited for Metal's shader compiler, "
              f"{proof}; its first reading saw: {hang['stack']}", flush=True)
        print(f"::warning title=UI {name} hangs::a hang of {hang['ms']} ms was not Albumist's code but Metal's shader compiler "
              f"({proof}; UI_HANG_SHADER, docs/TESTFLIGHT.md, Hänger-Tor)", flush=True)
    # Every launch of the app in a UI run writes its Main Thread Checker line (MainThreadCheckerProbe.launched).
    # Without one, and without any hang line, the log stream recorded nothing of the app: in Mac proof 48641983678
    # (10.12.2026) the simulator was not booted when the stream started ("Process spawn via launchd failed because
    # device is not booted"), and the stream is started once per pass. A pass whose stream ended early beside a pass
    # that recorded is caught by syslog_ended (second check of PR #117, M3). The hangs there were not checked: said
    # loudly and counted, but not red, as a group without the Main Thread Checker (UI_MTC_UNCHECKED). A Release build
    # has no watch (UITestSupport.isRunning is false there): nothing to check, no warning (second check, M2).
    no_launch = watch and not MTC_STATE.search(text) and "UI_MAIN_HANG " not in text
    blind = [f"no launch of the app in its system log ({os.path.basename(log_path)})"] if no_launch else []
    if watch and ended:
        blind.append(f"the system log stream ended before the pass did in pass {', '.join(ended)} (UI_SYSLOG_ENDED)")
    if blind:
        print(f"UI_HANG_UNCHECKED {name}: {'; '.join(blind)}: hangs there were not checked", flush=True)
        print(f"::warning title=UI {name} hangs::the hang watch's lines were not recorded (UI_HANG_UNCHECKED: "
              f"{'; '.join(blind)}): hangs there were not checked", flush=True)
    kinds: dict[str, list[int]] = {}
    for hang in hangs:
        kinds.setdefault(hang["kind"], []).append(hang["ms"])
    for kind in HANG_KINDS:
        values = kinds.get(kind, [])
        print(f"UI_HANG_COUNT {name} {kind} {len(values)}" + (f" (longest {max(values)} ms, total {sum(values)} ms)" if values else ""),
              flush=True)
    places: dict[str, dict] = {}
    for hang in hangs:
        if hang["kind"] != "app":
            continue
        place = places.setdefault(hang["stack"], {"counting": [], "count": 0, "longest": 0, "sections": set()})
        place["count"] += 1
        place["longest"] = max(place["longest"], hang["ms"])
        place["sections"].add(hang["sections"])
        if hang["ms"] >= fail - MAIN_HANG_SLACK_MS:
            place["counting"].append(hang["ms"])
    new = known = shorter = 0
    rows = []
    worst = ""
    for stack, place in sorted(places.items(), key=lambda kv: (-kv[1]["longest"], -kv[1]["count"])):
        entry = known_entry(settings["known"], stack)
        # Of the hangs that count, an entry accepts those up to its own limit; a longer one at the same place still counts.
        up_to = known_up_to(entry) if entry else 0
        accepted = sum(ms <= up_to for ms in place["counting"])
        counts = len(place["counting"]) - accepted
        known += accepted
        new += counts
        if accepted:
            # Never silent (second check, 22.12.2026, M2): the entry stands for a slow Mac, and only the readings of
            # this launch show whether it was one again.
            print(f"::warning title=UI {name} hangs::{accepted} hang(s) of {fail} ms or more accepted by an entry in "
                  f"'known' (up to {up_to} ms; {entry.get('why', '')}); longest here {place['longest']} ms: compare this "
                  "launch with the others (UI_STALL_THREADS, UI_FACT app load; docs/TESTFLIGHT.md, Hänger-Tor)", flush=True)
        if entry is None:
            shorter += place["count"] - counts
        # The longest place that counts goes into the error itself: the Kurzbefund shows the lines before the
        # first error, and the UI_HANG_APP line of that place, printed first, fell out of it (second check, K2).
        if counts and not worst:
            cut = stack if len(stack) <= 200 else stack[:200] + "..."
            worst = f"longest {place['longest']} ms in [{', '.join(sorted(place['sections']))}]: {cut}; "
        if entry and counts:
            label = f"known up to {up_to} ms: {entry.get('why', '')}; {counts}x longer"
        elif entry:
            label = f"known up to {up_to} ms: {entry.get('why', '')}"
        elif fail == limit:
            label = "new"
        elif counts:
            label = f"new, {counts}x {fail} ms or more"
        else:
            label = f"new, under {fail} ms"
        print(f"UI_HANG_APP {name} {place['count']}x longest {place['longest']} ms ({label}) "
              f"in [{', '.join(sorted(place['sections']))}]: {stack}", flush=True)
        rows.append(f"| {place['count']} | {place['longest']} ms | {label} | "
                    f"{', '.join(sorted(place['sections']))} | `{stack.replace('|', '¦')}` |")
    total = len(kinds.get("app", []))
    longest = (f"longest app hang {max(kinds['app'])} ms" if kinds.get("app")
               else "unchecked: no launch of the app in its system log" if no_launch
               else "not checked: the app under test has no hang watch (Release build)" if not watch
               else "no app hang")
    if watch and ended:
        longest += f"; unchecked: pass {', '.join(ended)}"
    shader = f", {len(waits)} in Metal's shader compiler" if waits else ""
    shader += f", {len(late)} counted at a second look" if late else ""
    shader += f", {len(others)} long not counted" if others else ""
    print(f"UI_HANG_GATE {name} mode {settings['mode']}, counts from {fail} ms: {new} new, {known} known{shader} ({longest})",
          flush=True)
    if settings["mode"] == "fail" and new:
        print(f"::error title=UI {name} hangs::{new} hang(s) of {fail} ms or more in Albumist's own code, not in "
              f"'known' or longer than accepted there ({worst}UI_HANG_APP lines; .github/hang-gate.json)", flush=True)
    elif new:
        print(f"::warning title=UI {name} hangs::{new} hang(s) of {fail} ms or more in Albumist's own "
              "code (report only; UI_HANG_APP lines)", flush=True)
    elif shorter:
        print(f"::warning title=UI {name} hangs::{shorter} hang(s) of {limit} ms or more in Albumist's own code "
              f"(reported only, under the gate's {fail} ms; UI_HANG_APP lines)", flush=True)
    path = summary if summary is not None else os.environ.get("GITHUB_STEP_SUMMARY")
    if path:
        counts = ", ".join(f"{k} {len(kinds.get(k, []))}" for k in HANG_KINDS)
        with quality_report(name, "hang summary"), open(path, "a", encoding="utf-8") as out:
            out.write(f"\n**Hangs ≥ {limit} ms ({name}, mode {settings['mode']}, app hangs count from {fail} ms; "
                      f"measured up to {MAIN_HANG_SLACK_MS} ms short, so counted from {limit - MAIN_HANG_SLACK_MS} ms):** "
                      f"{counts}{shader}\n")
            if rows:
                out.write("\n| Count | Longest | Status | Sections | Albumist frames |\n|---|---|---|---|---|\n")
                out.write("\n".join(rows[:25]) + "\n")
    return new, total


def parse_mtc(text: str) -> list[dict]:
    """The Main Thread Checker's reports in the app's console file: the API it names and the
    frames of its backtrace."""
    reports: list[dict] = []
    current = None
    for line in text.splitlines():
        start = MTC_START.search(line)
        if start:
            current = {"api": start.group(1), "frames": []}
            reports.append(current)
            continue
        if current is None:
            continue
        frame = MTC_FRAME.match(line)
        if frame:
            current["frames"].append(f"{frame.group(1)} {frame.group(2)}")
        elif current["frames"] and not line.strip().startswith(("PID:", "Backtrace:")):
            current = None
    return reports


def mtc_place(report: dict) -> str:
    """Albumist's frames of a report (at most 5), else its first 3 frames."""
    own = [f for f in report["frames"] if f.split(" ", 1)[0] in OWN_IMAGES][:5]
    return " | ".join(own or report["frames"][:3])


def main_thread_checker_report(name: str, console_text: str, system_log: str, gate: dict,
                               summary: str | None = None) -> int:
    """The checker's reports of the group (UI_MTC lines, one per place) and whether it watched:
    every launch logs 'UI_FACT main thread checker active|not active', and with the probe every
    launch makes one deliberate report. Returns the number of new reports (not the probe, not
    'known')."""
    settings = gate["main_thread_checker"]
    states = MTC_STATE.findall(system_log)
    reports = parse_mtc(console_text)
    probes = [r for r in reports if any(MTC_PROBE in f for f in r["frames"])]
    real = [r for r in reports if r not in probes]
    print(f"UI_MTC_STATE {name} launches with the checker {states.count('active')}, without {states.count('not active')}, "
          f"probe reports {len(probes)}, other reports {len(real)}", flush=True)
    warnings = []
    if states.count("not active"):
        warnings.append(f"{states.count('not active')} launch(es) without the Main Thread Checker")
    if settings.get("probe") and len(probes) < states.count("active"):
        warnings.append(f"only {len(probes)} of {states.count('active')} launches' deliberate probe reports reached the console "
                        "file: reports of the other launches may be lost")
    places: dict[str, dict] = {}
    for r in real:
        place = places.setdefault(f"{r['api']} @ {mtc_place(r)}", {"count": 0, "api": r["api"], "stack": mtc_place(r)})
        place["count"] += 1
    new = 0
    rows = []
    for key, place in sorted(places.items(), key=lambda kv: -kv[1]["count"]):
        entry = known_entry(settings["known"], place["api"], place["stack"])
        if entry is None:
            new += place["count"]
        label = f"known: {entry.get('why', '')}" if entry else "new"
        print(f"UI_MTC {name} {place['count']}x ({label}) {key}", flush=True)
        rows.append(f"| {place['count']} | {label} | {place['api']} | `{place['stack'].replace('|', '¦')}` |")
    for warning in warnings:
        print(f"::warning title=UI {name} Main Thread Checker::{warning}", flush=True)
    if new:
        level = "error" if settings["mode"] == "fail" else "warning"
        print(f"::{level} title=UI {name} Main Thread Checker::{new} report(s) of UI work off the main thread (UI_MTC lines)",
              flush=True)
    path = summary if summary is not None else os.environ.get("GITHUB_STEP_SUMMARY")
    if path:
        with quality_report(name, "Main Thread Checker summary"), open(path, "a", encoding="utf-8") as out:
            out.write(f"\n**Main Thread Checker ({name}, mode {settings['mode']}):** {len(real)} report(s), "
                      f"{states.count('active')} launch(es) watched, probe {'seen' if probes else 'not seen'}"
                      + (f"; {'; '.join(warnings)}" if warnings else "") + "\n")
            if rows:
                out.write("\n| Count | Status | API | Frames |\n|---|---|---|---|\n" + "\n".join(rows[:25]) + "\n")
    return new


def mtc_dylib(udid: str, run=sh, exists=os.path.exists) -> str:
    """The Main Thread Checker library of the simulator runtime `udid` runs on ('' when there is
    none): <runtimeRoot>/usr/lib/libMainThreadChecker.dylib, the copy Xcode itself inserts into a
    simulator app (the macOS one in Xcode's usr/lib would stop every launch)."""
    status, devices = run(["xcrun", "simctl", "list", "devices", "-j"], timeout=60, quiet=True)
    status2, runtimes = run(["xcrun", "simctl", "list", "runtimes", "-j"], timeout=60, quiet=True)
    if status or status2:
        return ""
    try:
        runtime = next(key for key, items in json.loads(devices).get("devices", {}).items()
                       if any(d.get("udid") == udid for d in items))
        root = next(r.get("runtimeRoot", "") for r in json.loads(runtimes).get("runtimes", [])
                    if r.get("identifier") == runtime)
    except (ValueError, StopIteration, AttributeError):
        return ""
    candidate = f"{root}/usr/lib/libMainThreadChecker.dylib" if root else ""
    return candidate if candidate and exists(candidate) else ""


def mtc_preflight(udid: str, dylib: str, run=sh, sleep=time.sleep, retried: bool = False) -> bool:
    """Launches a system app with the checker inserted and sees it still running after 5 s: a
    library that cannot load stops every process it is inserted into, and the UI tests would
    then fail at every launch, looking like a simulator failure. False: run without it."""
    env_name = "SIMCTL_CHILD_DYLD_INSERT_LIBRARIES"
    previous = os.environ.get(env_name)
    os.environ[env_name] = dylib
    try:
        status, out = run(["xcrun", "simctl", "launch", "--terminate-running-process", udid, PREFLIGHT_APP],
                          timeout=90, quiet=True)
    finally:
        if previous is None:
            os.environ.pop(env_name, None)
        else:
            os.environ[env_name] = previous
    match = re.search(r":\s*(\d+)\s*$", out.strip())
    if (status or not match) and not retried:
        # A simulator still settling after its boot: once more after a pause.
        print(f"UI_MTC_PREFLIGHT launch failed, again in 30 s ({out.strip()[-200:]})", flush=True)
        sleep(30)
        return mtc_preflight(udid, dylib, run, sleep, retried=True)
    if status or not match:
        print(f"UI_MTC_PREFLIGHT launch failed ({out.strip()[-300:]})", flush=True)
        return False
    sleep(5)
    alive, _ = run(["ps", "-p", match.group(1)], timeout=30, quiet=True)
    run(["xcrun", "simctl", "terminate", udid, PREFLIGHT_APP], timeout=60, quiet=True)
    print(f"UI_MTC_PREFLIGHT {PREFLIGHT_APP} with the checker {'kept running' if alive == 0 else 'ended at once'}", flush=True)
    end_preflight_app(match.group(1), run, sleep)
    return alive == 0


def end_preflight_app(pid: str, run=sh, sleep=time.sleep) -> bool:
    """Settings must not stay in front of the tests: XCTest then launches the app from it, and the
    app's status bar shows the way back ("◀ Settings"), an element of another process. That was in
    3 of 22 contrast runs, each after a slow preflight whose `simctl terminate` timed out unchecked
    (Z106, 2.12.2026: Settings still ran 78 s later; the start page audit found an "Element has no
    description" without an element in one of them). Kills it, only while that pid is still Settings."""
    status, name = run(["ps", "-p", pid, "-o", "comm="], timeout=30, quiet=True)
    if status != 0 or "Preferences" not in name:
        return True
    run(["kill", "-9", pid], timeout=30, quiet=True)
    sleep(2)
    status, name = run(["ps", "-p", pid, "-o", "comm="], timeout=30, quiet=True)
    ended = status != 0 or "Preferences" not in name
    print(f"UI_MTC_PREFLIGHT {PREFLIGHT_APP} still ran after simctl terminate: {'killed' if ended else 'still running'}", flush=True)
    return ended


def collect_console(udid: str, out: str, name: str, label: str, run=sh) -> str:
    """Copies the app's console file (all launches of the pass) next to the logs and empties it
    for the next pass; returns its text ('' when the app never ran)."""
    status, container = run(["xcrun", "simctl", "get_app_container", udid, BUNDLE_ID, "data"], timeout=60, quiet=True)
    container = container.strip().splitlines()[-1] if status == 0 and container.strip() else ""
    if not container:
        return ""
    source = os.path.join(container, "tmp", CONSOLE_FILE)
    try:
        with open(source, encoding="utf-8", errors="replace") as f:
            text = f.read()
        os.remove(source)
    except OSError:
        return ""
    with open(os.path.join(out, f"{name}-console-{label}.txt"), "w", encoding="utf-8") as copy:
        copy.write(text)
    return text


def geometry_bursts(lines: list[str], gap: float = 2.0, limit: int = 40) -> list[str]:
    """Z7: when SwiftUI's "Geometry action is cycling" came, to the tenth of a second, in bursts
    (lines at most `gap` s apart). The minutes of UI_RUNTIME_WARNING could not place them: in
    UI run 46223139395 the device group had 29 such lines, 7 in each minute with a launch, and
    none of the app's 28 watched geometry actions logged a cycle. A burst's time beside the
    tests' `UI_FACT clock` lines and launches names the screen it came on."""
    bursts: list[list] = []
    for line in lines:
        if "Geometry action is cycling" not in line:
            continue
        match = re.match(r"\d{4}-\d\d-\d\d (\d\d):(\d\d):(\d\d\.\d+)", line)
        if not match:
            continue
        hours, minutes, seconds = int(match.group(1)), int(match.group(2)), float(match.group(3))
        at = hours * 3600 + minutes * 60 + seconds
        if bursts and at < bursts[-1][1] - 43200:
            at += 86400  # past midnight
        if bursts and at - bursts[-1][1] <= gap:
            bursts[-1][1] = at
            bursts[-1][2] += 1
        else:
            bursts.append([at, at, 1])

    def clock(at: float) -> str:
        return f"{int(at // 3600) % 24:02d}:{int(at % 3600 // 60):02d}:{at % 60:04.1f}"

    shown = [f"UI_GEOMETRY_BURST {clock(start)} to {clock(end)}: {count}x" for start, end, count in bursts[:limit]]
    if len(bursts) > limit:
        shown.append(f"UI_GEOMETRY_BURST ... {len(bursts) - limit} more")
    return shown


def swiftui_warnings(path: str) -> int:
    """Prints the app's unique runtime warnings; 1 when a navigation link leads nowhere."""
    try:
        with open(path, encoding="utf-8", errors="replace") as log:
            lines = log.read().splitlines()
    except OSError:
        return 0
    counts: dict[str, int] = {}
    minutes: dict[str, dict[str, int]] = {}
    for line in lines:
        if re.search(r"^Filtering|^Timestamp|SwiftUI:Scenes|_UIHostingView|renderbox|UI_MAIN_HANG|UI_FACT main thread checker|UI_STALL_THREAD",
                     line):
            continue
        key = line[24:]
        counts[key] = counts.get(key, 0) + 1
        # The minute of the line (compact style: "2026-11-21 05:01:02.123 ..."), so a warning is
        # placed beside the screen the tests checked then (`UI_FACT clock`); A28: "Geometry action
        # is cycling" came 84 times in a pass without saying on which screen.
        stamp = line[11:16] if re.match(r"\d{4}-\d\d-\d\d \d\d:\d\d", line) else ""
        if stamp:
            per = minutes.setdefault(key, {})
            per[stamp] = per.get(stamp, 0) + 1
    for key, count in sorted(counts.items(), key=lambda kv: -kv[1])[:40]:
        per = minutes.get(key, {})
        at = ", ".join(f"{m} {n}x" for m, n in sorted(per.items())[:12]) + (" ..." if len(per) > 12 else "")
        print(f"UI_RUNTIME_WARNING {count:>7} {key}" + (f" | at {at}" if at else ""))
    for line in geometry_bursts(lines):
        print(line)
    text = "\n".join(lines)
    if re.search(r"Publishing changes from within view updates|Modifying state during view update", text, re.I):
        print("::warning::SwiftUI state was changed during a view update (see UI_RUNTIME_WARNING)")
    if re.search(r"no matching navigationDestination|NavigationLink is presenting|cannot be activated", text, re.I):
        print("::error::SwiftUI navigation warning in the UI run (a link leads nowhere)")
        return 1
    return 0


# The largest copy of the video printed into a job log. The log is read through the GitHub
# API, which hands out a job's log in one piece: with a 20 MB video in it (the sorting show
# of design wave 3, UI run 44878163259) nothing before the video could be read, not even the
# failing test. Under this size the log of the full flow stays readable with its screenshots.
VIDEO_LOG_LIMIT = 3_000_000

# Smaller copies first tried, largest first: the simulator records portrait, so each preset's
# box gives a copy about half its height wide.
VIDEO_LOG_PRESETS = ("Preset960x540", "Preset640x480")
def quality_gates(name: str, system_log_path: str, console: str, gate: dict, watch: bool = True,
                  ended: list[str] | tuple = (), output: str = "") -> bool:
    """Hang watch and Main Thread Checker for the group; True when a gate in mode 'fail' found
    something new. Never raises: a report that cannot be made is a warning, not a red run.
    `watch`, `ended` and `output`: hang_report."""
    new_hangs = new_mtc = 0
    with quality_report(name, "hang"):
        new_hangs, _ = hang_report(name, system_log_path, gate, watch=watch, ended=ended, output=output)
    with quality_report(name, "Main Thread Checker"):
        try:
            with open(system_log_path, encoding="utf-8", errors="replace") as f:
                system_log = f.read()
        except OSError:
            system_log = ""
        new_mtc = main_thread_checker_report(name, console, system_log, gate)
    checker = gate.get("main_thread_checker", {})
    # A group that ran without the checker (its library not found, or the preflight launch failed
    # twice on a settling simulator) has no verdict on it. Loud, but not red: making it red let a
    # simulator hiccup block a TestFlight upload through release-smoke and stress, which run the
    # same groups code (second review 21.11.). UI_MTC_UNCHECKED counts such groups.
    if checker.get("mode") == "fail" and checker.get("inject", True) and not MTC_DYLIB:
        print(f"UI_MTC_UNCHECKED {name}", flush=True)
        print(f"::warning title=UI {name} Main Thread Checker::the group ran WITHOUT the checker (UI_MTC_DYLIB): "
              "its launches were not checked", flush=True)
    red = (new_hangs > 0 and gate["hangs"]["mode"] == "fail") or (new_mtc > 0 and checker["mode"] == "fail")
    if red:
        print(f"UI_QUALITY_GATE {name} red (hangs {new_hangs}, Main Thread Checker {new_mtc})", flush=True)
    return red


def video_to_log(video: str) -> None:
    """Artifact downloads are not reachable from every reviewer's machine, so a smaller copy
    of the video is also printed into the log (base64 chunks, like the screenshots), when one
    is small enough for the log to stay readable (`VIDEO_LOG_LIMIT`); else a line says why
    not, and the artifact keeps the whole video."""
    if not os.path.exists(video):
        print("UI_VIDEO missing (the plan was not applied in this run)")
        return
    print(f"UI_VIDEO {os.path.basename(video)}")
    small = video[:-4] + "-small.mp4"
    size = None
    for preset in VIDEO_LOG_PRESETS:
        if sh(["avconvert", "--source", video, "--output", small, "--preset", preset, "--replace"],
              timeout=300, quiet=True)[0] != 0 or not os.path.exists(small):
            continue
        size = os.path.getsize(small)
        print(f"UI_VIDEO_SIZE {size} ({preset})")
        if size <= VIDEO_LOG_LIMIT:
            break
    if size is None or size > VIDEO_LOG_LIMIT:
        print(f"UI_VIDEO_NOT_PRINTED no copy of at most {VIDEO_LOG_LIMIT} bytes "
              f"(smallest {size if size is not None else 'none'}): the artifact sorting-show-video has it")
        return
    import base64
    data = base64.b64encode(open(small, "rb").read()).decode()
    for index in range(0, len(data), 60000):
        print(f"UI_VIDEO_B64 {index // 60000 + 1} {data[index:index + 60000]}")


def boot_retries(out: str) -> list[str]:
    """Failed boot attempts of this job: the background boot (boot --out) and any reset here."""
    found = []
    path = os.path.join(out, "boot-retries.json")
    try:
        with open(path, encoding="utf-8") as f:
            found = json.load(f)
        os.remove(path)  # counted once, by the first run of the job
    except (OSError, ValueError):
        pass
    return [str(x) for x in found if isinstance(x, str)] + BOOT_RETRIES


def write_flaky(args, record: dict) -> None:
    """build/flaky-NAME.json (collected by the UI summary job), FLAKY lines in the log and,
    when anything was repeated or the sweep left rows out, rows in the job summary. Nothing is
    repeated silently."""
    with open(os.path.join(args.out, f"flaky-{args.name}.json"), "w", encoding="utf-8") as f:
        json.dump(record, f, indent=1)
    lines = flaky_lines(record)
    for line in lines:
        print(line, flush=True)
    repeated = [f["test"] for f in record["flaky"] if f["first"] != INSIDE]
    inside = [f["test"] for f in record["flaky"] if f["first"] == INSIDE]
    if record["flaky"]:
        parts = ([f"{len(repeated)} test(s) passed only on the repeat: {', '.join(repeated)}"] if repeated else []) \
            + ([f"{len(inside)} retry(ies) inside a test: {', '.join(inside)}"] if inside else [])
        print(f"::warning title=UI {args.name} flaky::{'; '.join(parts)}", flush=True)
    path = os.environ.get("GITHUB_STEP_SUMMARY")
    if path and (lines or record.get("sweep_skips")):
        with open(path, "a", encoding="utf-8") as out:
            out.write("\n" + flaky_summary([record])[0])


def write_summary(name: str, passes) -> None:
    path = os.environ.get("GITHUB_STEP_SUMMARY")
    if not path:
        return
    rows = []
    for label, status, verdict, reasons, text in passes:
        tests = finished_tests(text)
        counts = {s: sum(1 for v in tests.values() if v == s) for s in ("passed", "failed", "skipped")}
        rows.append(f"| {name} | {label} | {'✅' if status == 0 else '❌'} {verdict} | {counts['passed']} | "
                    f"{counts['failed']} | {counts['skipped']} | {'; '.join(reasons)} |")
    with open(path, "a", encoding="utf-8") as out:
        out.write("\n| Group | Pass | Result | Passed | Failed | Skipped | Why |\n|---|---|---|---|---|---|---|\n")
        out.write("\n".join(rows) + "\n")


# ---------------------------------------------------------------------------------------------


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("pick")
    p.add_argument("--device", choices=["pro", "se"], default="pro")
    b = sub.add_parser("boot")
    b.add_argument("--udid", required=True)
    b.add_argument("--reduce-motion", action="store_true")
    b.add_argument("--ready-file")
    b.add_argument("--out", default="build")
    f = sub.add_parser("flaky-summary")
    f.add_argument("records", nargs="*")
    r = sub.add_parser("run")
    r.add_argument("--udid", required=True)
    r.add_argument("--name", required=True)
    r.add_argument("--xctestrun")
    r.add_argument("--project", default="App/Albumist.xcodeproj")
    r.add_argument("--scheme", default="AlbumistUI")
    r.add_argument("--only", action="append", default=[])
    r.add_argument("--skip", action="append", default=[])
    r.add_argument("--iterations", type=int, default=1, help="Mac proof only: run the first pass's tests this often")
    r.add_argument("--reduce-motion", action="store_true")
    r.add_argument("--increase-contrast", action="store_true")
    r.add_argument("--contrast-only", action="append", default=[],
                   help="tests of a second phase after the first: erased simulator, Increase Contrast on")
    r.add_argument("--video")
    r.add_argument("--a11y-summary", action="store_true")
    r.add_argument("--no-hang-watch", action="store_true",
                   help="the app under test has no hang watch (the Release build of release-smoke): a system log "
                        "without its lines is no blind pass (UI_HANG_UNCHECKED)")
    r.add_argument("--budget-min", type=float, default=0,
                   help="the group's time budget in minutes (.github/ui-groups.json); over it: a warning, not red")
    r.add_argument("--out", default="build")
    r.add_argument("--deadline", type=float, default=0,
                   help="epoch second by which a pass must end (the job's limit minus a margin); 0: none")
    sub.add_parser("quiet-host")
    v = sub.add_parser("watch", help="the Mac proof's look at a fresh simulator (mac-proof.yml, mode ui)")
    v.add_argument("--udid", required=True)
    v.add_argument("--seconds", type=float, default=240)
    v.add_argument("--label", default="")
    w = sub.add_parser("settle")
    w.add_argument("--udid", required=True)
    w.add_argument("--limit", type=float, default=SETTLE_LIMIT)
    c = sub.add_parser("classify")
    c.add_argument("log")
    c.add_argument("--status", type=int, default=65)
    c.add_argument("--crash-report", action="append", default=[])
    c.add_argument("--bundle-json", help="output of `xcrun xcresulttool get test-results tests` for the pass")
    c.add_argument("--earlier", help="for a repeat: the log of the group's first pass")
    args = parser.parse_args(argv)
    # Space-separated lists are allowed too (matrix values in ui.yml).
    for key in ("only", "skip", "contrast_only"):
        if hasattr(args, key):
            setattr(args, key, [t for value in getattr(args, key) for t in value.split()])

    if args.command == "pick":
        udid = pick(args.device)
        if not udid:
            print("no simulator found", file=sys.stderr)
            return 1
        print(udid)
        return 0
    if args.command == "quiet-host":
        quiet_host_bounded()
        return 0
    if args.command == "watch":
        watch(lambda: simulator_probe(args.udid), args.seconds, label=args.label)
        return 0
    if args.command == "boot":
        # Before the boot, in every job that boots a simulator this way (ui.yml, ui-stress.yml,
        # testflight.yml): the boot is when the Mac is most starved (SIM_SETTLE).
        quiet_late = quiet_host_bounded(limit=QUIET_HEAD_START_S)
        ok = boot(args.udid)
        quiet_late()
        if BOOT_RETRIES:
            os.makedirs(args.out, exist_ok=True)
            with open(os.path.join(args.out, "boot-retries.json"), "w", encoding="utf-8") as f:
                json.dump(BOOT_RETRIES, f)
        if ok:
            prepare(args.udid, reduce_motion=args.reduce_motion)
        else:
            print("simulator did not boot")
        if args.ready_file:
            with open(args.ready_file, "w") as ready:
                ready.write("ok\n" if ok else "failed\n")
        return 0 if ok else 1
    if args.command == "run" and args.xctestrun is not None and not os.path.isfile(args.xctestrun):
        print(f"::error::--xctestrun '{args.xctestrun}' is not a file (no .xctestrun in the build products?)")
        return 2
    if args.command == "flaky-summary":
        records = []
        for path in args.records:
            try:
                with open(path, encoding="utf-8") as f:
                    records.append(json.load(f))
            except (OSError, ValueError) as error:
                print(f"::warning title=UI summary::{path} not readable ({error})")
        markdown, lines = flaky_summary(records)
        for line in lines:
            print(line, file=sys.stderr)
        flaky = sum(len(r.get("flaky", [])) for r in records)
        retries = sum(len(r.get("retries", [])) for r in records)
        if flaky or retries:
            print(f"::notice title=UI flaky tests::{retries} repeat(s) after a simulator failure, "
                  f"{flaky} test(s) passed only on the repeat", file=sys.stderr)
        skipped = sum(len(r.get("sweep_skips", [])) for r in records)
        if skipped:
            print(f"::notice title=UI sweep::{skipped} row(s) not tapped by the tap-through sweep "
                  "(listed in the run summary)", file=sys.stderr)
        print(markdown)
        return 0
    if args.command == "settle":
        started = time.monotonic()
        settle(lambda: simulator_probe(args.udid), limit=args.limit, going_on="the next step starts anyway")
        timing("wait for the simulator", started)
        return 0
    if args.command == "classify":
        with open(args.log, encoding="utf-8", errors="replace") as log:
            text = log.read()
        bundle = []
        if args.bundle_json:
            with open(args.bundle_json, encoding="utf-8") as tests:
                bundle = parse_bundle(tests.read())
        earlier = ""
        if args.earlier:
            with open(args.earlier, encoding="utf-8", errors="replace") as first:
                earlier = first.read()
        verdict, reasons = decide(args.status, text, args.crash_report, bundle=bundle, earlier=earlier)
        print(f"{verdict}: {'; '.join(reasons)}")
        return 0
    return command_run(args)


if __name__ == "__main__":
    sys.exit(main())
