"""The hang gate from 10 s (A110, S-27, 10.12.2026): ui_tests.py gate_fail_ms, hang_report and
quality_gates with .github/hang-gate.json in mode "fail" and fail_ms 10000. Every app hang from
limit_ms (250 ms) on is still reported; only app hangs of fail_ms or more that are not in 'known'
make a group red. Checked against saved real Mac output (rule of 30.11.2026, Befund Z26): the job-log
lines of full UI runs, a night run and a Mac proof (fixtures/hang_gate/), green and red.
Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import argparse
import contextlib
import inspect
import io
import json
import os
import re
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import ui_evidence  # noqa: E402
import ui_tests  # noqa: E402
from test_ui_tests import AX_TIMEOUT, PASSED_ONE, SERVICE_INTERRUPTED  # noqa: E402

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")
FIXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "hang_gate")
PREFIX = "2026-12-10 07:58:01.123 F  Albumist[4321:9876] [app.albumist.ios:uitest] "
# What ui_tests.hang_report printed for each place of Albumist's code (one line per place).
HANG_APP = re.compile(r"^UI_HANG_APP (?P<group>\S+) (?P<count>\d+)x longest (?P<ms>\d+) ms \((?P<label>[^)]*)\) "
                      r"in \[(?P<sections>.*?)\]: (?P<stack>.*)$")
HANG_COUNT_APP = re.compile(r"^UI_HANG_COUNT (?P<group>\S+) app (?P<count>\d+)(?: \(longest (?P<ms>\d+) ms)?")


def shipped_gate() -> dict:
    with contextlib.redirect_stdout(io.StringIO()):
        return ui_tests.load_gate(os.path.join(ROOT, ui_tests.GATE_FILE))


def gate(mode="fail", fail_ms=None, known=()):
    hangs = {"mode": mode, "limit_ms": 250, "system_up_to_ms": 30000, "known": list(known)}
    if fail_ms is not None:
        hangs["fail_ms"] = fail_ms
    return {"hangs": hangs, "main_thread_checker": {"mode": "fail", "probe": True, "known": []}}


def real_groups(name: str) -> dict[str, list[str]]:
    """The app's UI_MAIN_HANG lines of each group, rebuilt from a saved job log: the system log of a pass is no
    artifact, but the job log keeps one UI_HANG_APP line per place with its longest hang, sections and frames as the
    app wrote them. So every place comes back as one line at its longest (the shorter hangs of a place with more
    than one are left out: they are shorter still and change nothing here)."""
    groups: dict[str, list[str]] = {}
    with open(os.path.join(FIXTURES, name), encoding="utf-8") as fixture:
        for line in fixture.read().splitlines():
            match = HANG_APP.match(line)
            if match:
                groups.setdefault(match["group"], []).append(
                    PREFIX + f"UI_MAIN_HANG {match['ms']} ms app in [{match['sections']}]: {match['stack']}")
    return groups


def longest_by_count_line(name: str) -> dict[str, int]:
    """Each group's longest app hang as its UI_HANG_COUNT line says (the fixture holds every place)."""
    longest = {}
    with open(os.path.join(FIXTURES, name), encoding="utf-8") as fixture:
        for line in fixture.read().splitlines():
            match = HANG_COUNT_APP.match(line)
            if match:
                longest[match["group"]] = int(match["ms"] or 0)
    return longest


class Report:
    """hang_report and quality_gates on lines written as the app writes them into a pass's system log."""

    def __init__(self, lines: list[str]):
        self.tmp = tempfile.TemporaryDirectory()
        self.log = os.path.join(self.tmp.name, "g-swiftui.txt")
        self.summary = os.path.join(self.tmp.name, "summary.md")
        with open(self.log, "w", encoding="utf-8") as f:
            f.write("Filtering the log data using \"process == 'Albumist'\"\n" + "\n".join(lines) + "\n")

    def hangs(self, name: str, settings: dict, **kwargs) -> tuple[tuple[int, int], str, str]:
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            result = ui_tests.hang_report(name, self.log, settings, summary=self.summary, **kwargs)
        with open(self.summary, encoding="utf-8") as f:
            return result, out.getvalue(), f.read()

    def red(self, name: str, settings: dict, **kwargs) -> tuple[bool, str]:
        out = io.StringIO()
        old, env = ui_tests.MTC_DYLIB, dict(os.environ)
        os.environ.pop("GITHUB_STEP_SUMMARY", None)
        try:
            ui_tests.MTC_DYLIB = "/R/usr/lib/libMainThreadChecker.dylib"
            with contextlib.redirect_stdout(out):
                # No checker reports at all (an empty console): only the hangs can make the group red.
                return ui_tests.quality_gates(name, self.log, "", settings, **kwargs), out.getvalue()
        finally:
            ui_tests.MTC_DYLIB = old
            os.environ.clear()
            os.environ.update(env)

    def close(self):
        self.tmp.cleanup()


class ShippedGateTests(unittest.TestCase):
    def test_the_gate_fails_from_ten_seconds_and_lists_only_what_is_proven(self):
        with open(os.path.join(ROOT, ui_tests.GATE_FILE), encoding="utf-8") as f:
            hangs = json.load(f)["hangs"]
        self.assertEqual(hangs["mode"], "fail")
        self.assertEqual(hangs["limit_ms"], 250)
        # The project's limit: no screen stands still over 10 seconds while work goes on.
        self.assertIs(type(hangs["fail_ms"]), int)
        self.assertEqual(hangs["fail_ms"], 10000)
        self.assertEqual(ui_tests.gate_fail_ms(hangs), 10000)
        # Z158 is not listed on purpose (A110 plan, 10.12.2026): when it comes again it is red. The one entry is Z395.
        self.assertEqual([(entry["why"].split(",")[0], entry["up_to_ms"]) for entry in hangs["known"]], [("Z395", 15000)])

    def test_the_shipped_comment_names_the_baseline_and_what_a_red_means(self):
        with open(os.path.join(ROOT, ui_tests.GATE_FILE), encoding="utf-8") as f:
            comment = " ".join(json.load(f)["_comment"])
        for text in ("fail_ms", "48497961201", "48468407347", "Z158", "UI_STALL_THREADS", "UI_HANG_GATE"):
            self.assertIn(text, comment)


class FailMsTests(unittest.TestCase):
    def fail_ms(self, value):
        settings = {"limit_ms": 250} if value is None else {"limit_ms": 250, "fail_ms": value}
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            return ui_tests.gate_fail_ms(settings), out.getvalue()

    def test_without_fail_ms_every_reported_hang_counts_as_before(self):
        self.assertEqual(self.fail_ms(None), (250, ""))

    def test_a_whole_number_of_ms_is_taken_never_below_the_reporting_limit(self):
        self.assertEqual(self.fail_ms(10000), (10000, ""))
        self.assertEqual(self.fail_ms(100), (250, ""))

    def test_anything_else_counts_from_the_reporting_limit_with_a_warning(self):
        # A typo must not make the gate weaker: the strictest limit, said in the log.
        for value in ("10000", "10 s", 10000.5, 0, -1, True, [10000]):
            limit, out = self.fail_ms(value)
            self.assertEqual(limit, 250, value)
            self.assertIn("::warning::.github/hang-gate.json: fail_ms", out)


class ThresholdTests(unittest.TestCase):
    """Made-up lines around the limit; the real ones are below (RealMacOutputTests)."""

    LINES = [PREFIX + "UI_MAIN_HANG 9949 ms app in [unmarked]: Albumist.debug.dylib Just.under()",
             PREFIX + "UI_MAIN_HANG 9950 ms app in [plan review]: Albumist.debug.dylib Just.at()",
             PREFIX + "UI_MAIN_HANG 12541 ms app in [unmarked]: Albumist.debug.dylib Long.stall()",
             PREFIX + "UI_MAIN_HANG 3100 ms app in [unmarked]: Albumist.debug.dylib Long.stall()",
             PREFIX + "UI_MAIN_HANG 905 ms app in [overview body]: Albumist.debug.dylib Short.work()",
             # Not Albumist's own code: never counted, however long (flow-full of 48497961201 had a system hang of
             # 15,559 ms, XCTest's screen readings and the start have their own kinds).
             PREFIX + "UI_MAIN_HANG 15559 ms system in [unmarked]: UIKitCore x | libdispatch.dylib y",
             PREFIX + "UI_MAIN_HANG 30000 ms test in [unmarked]: XCTAutomationSupport x | Albumist.debug.dylib V.body",
             PREFIX + "UI_MAIN_HANG 20000 ms start in [unmarked]: libsystem_kernel.dylib mach_msg2_trap",
             PREFIX + "UI_MAIN_HANG 25000 ms starved in [unmarked]: Albumist.debug.dylib V.body",
             PREFIX + "UI_MAIN_HANG 11000 ms inactive in [unmarked]: Albumist.debug.dylib V.body"]

    def setUp(self):
        self.report = Report(self.LINES)

    def tearDown(self):
        self.report.close()

    def test_app_hangs_count_from_fail_ms_less_the_watch_tick(self):
        # The watch measures a wait up to 50 ms short (MAIN_HANG_SLACK_MS), so 9,950 ms counts and 9,949 ms does not.
        (new, total), out, summary = self.report.hangs("g", gate(fail_ms=10000))
        self.assertEqual((new, total), (2, 5))
        self.assertIn("UI_HANG_GATE g mode fail, counts from 10000 ms: 2 new, 0 known, 5 long not counted (longest app hang 12541 ms)", out)
        self.assertIn("UI_HANG_APP g 2x longest 12541 ms (new, 1x 10000 ms or more) in [unmarked]: "
                      "Albumist.debug.dylib Long.stall()", out)
        self.assertIn("UI_HANG_APP g 1x longest 9950 ms (new, 1x 10000 ms or more) in [plan review]", out)
        self.assertIn("UI_HANG_APP g 1x longest 9949 ms (new, under 10000 ms) in [unmarked]", out)
        self.assertIn("UI_HANG_APP g 1x longest 905 ms (new, under 10000 ms)", out)
        self.assertIn("::error title=UI g hangs::2 hang(s) of 10000 ms or more in Albumist's own code, not in 'known'", out)
        # Every kind is still counted as before; only app hangs can count for the gate.
        self.assertIn("UI_HANG_COUNT g app 5 (longest 12541 ms", out)
        self.assertIn("UI_HANG_COUNT g system 1 (longest 15559 ms", out)
        self.assertIn("app hangs count from 10000 ms", summary)
        self.assertIn("| 2 | 12541 ms | new, 1x 10000 ms or more |", summary)

    def test_red_only_in_fail_mode_and_only_from_fail_ms(self):
        self.assertEqual(self.report.red("g", gate(fail_ms=10000))[0], True)
        self.assertIn("UI_QUALITY_GATE g red (hangs 2, Main Thread Checker 0)", self.report.red("g", gate(fail_ms=10000))[1])
        self.assertEqual(self.report.red("g", gate(fail_ms=13000))[0], False)
        self.assertEqual(self.report.red("g", gate(mode="report", fail_ms=10000))[0], False)

    def test_report_mode_warns_about_what_would_count(self):
        (new, _), out, _ = self.report.hangs("g", gate(mode="report", fail_ms=10000))
        self.assertEqual(new, 2)
        self.assertIn("::warning title=UI g hangs::2 hang(s) of 10000 ms or more in Albumist's own code (report only", out)
        self.assertNotIn("::error", out)

    def test_shorter_hangs_alone_are_a_warning_never_red(self):
        (new, total), out, _ = self.report.hangs("g", gate(fail_ms=13000))
        self.assertEqual((new, total), (0, 5))
        self.assertIn("::warning title=UI g hangs::5 hang(s) of 250 ms or more in Albumist's own code "
                      "(reported only, under the gate's 13000 ms", out)
        self.assertIn("UI_HANG_GATE g mode fail, counts from 13000 ms: 0 new, 0 known, 4 long not counted (longest app hang 12541 ms)", out)
        self.assertNotIn("::error", out)

    def test_a_known_place_counts_as_known_not_new(self):
        entry = {"stack": "Long.stall()", "up_to_ms": 12541, "why": "Z999"}
        (new, _), out, _ = self.report.hangs("g", gate(fail_ms=10000, known=[entry]))
        self.assertEqual(new, 1)
        self.assertIn("(known up to 12541 ms: Z999)", out)
        self.assertIn("1 new, 1 known", out)

    def test_a_hang_longer_than_its_entry_accepts_counts(self):
        # Z169: an entry used to hold for any length.
        entry = {"stack": "Long.stall()", "up_to_ms": 12540, "why": "Z999"}
        (new, _), out, summary = self.report.hangs("g", gate(fail_ms=10000, known=[entry]))
        self.assertEqual(new, 2)
        self.assertIn("UI_HANG_APP g 2x longest 12541 ms (known up to 12540 ms: Z999; 1x longer) in [unmarked]", out)
        self.assertIn("2 new, 0 known", out)
        self.assertIn("not in 'known' or longer than accepted there (longest 12541 ms in [unmarked]: "
                      "Albumist.debug.dylib Long.stall()", out)
        self.assertNotIn("accepted by an entry", out)
        self.assertIn("known up to 12540 ms: Z999; 1x longer", summary)
        self.assertTrue(self.report.red("g", gate(fail_ms=10000, known=[entry]))[0])

    def test_one_place_can_hold_accepted_and_longer_hangs(self):
        place = PREFIX + "UI_MAIN_HANG {} ms app in [unmarked]: Albumist.debug.dylib Slow.build()"
        report = Report([place.format(ms) for ms in (400, 11000, 14000, 16000)])
        try:
            settings = gate(fail_ms=10000, known=[{"stack": "Slow.build()", "up_to_ms": 15000, "why": "Z999"}])
            (new, total), out, _ = report.hangs("g", settings)
        finally:
            report.close()
        self.assertEqual((new, total), (1, 4))
        self.assertIn("1 new, 2 known (longest app hang 16000 ms)", out)
        self.assertIn("::warning title=UI g hangs::2 hang(s) of 10000 ms or more accepted by an entry in 'known' "
                      "(up to 15000 ms; Z999)", out)

    def test_short_hangs_at_a_known_place_are_no_warning(self):
        report = Report([PREFIX + "UI_MAIN_HANG 400 ms app in [unmarked]: Albumist.debug.dylib Slow.build()"])
        try:
            settings = gate(fail_ms=10000, known=[{"stack": "Slow.build()", "up_to_ms": 15000, "why": "Z999"}])
            (new, total), out, _ = report.hangs("g", settings)
        finally:
            report.close()
        self.assertEqual((new, total), (0, 1))
        self.assertNotIn("::warning", out)

    def test_an_entry_without_a_whole_number_of_ms_accepts_nothing(self):
        for value in (None, "15000", 15000.5, True, 0, -1):
            entry = {"stack": "Long.stall()", "why": "Z999"}
            if value is not None:
                entry["up_to_ms"] = value
            (new, _), out, _ = self.report.hangs("g", gate(fail_ms=10000, known=[entry]))
            self.assertEqual(new, 2, value)
            self.assertIn("has no whole number of ms as up_to_ms", out)

    def test_without_fail_ms_the_gate_counts_from_limit_ms_as_before(self):
        (new, total), out, _ = self.report.hangs("g", gate())
        self.assertEqual((new, total), (5, 5))
        self.assertIn("UI_HANG_APP g 1x longest 905 ms (new) in [overview body]", out)
        self.assertIn("counts from 250 ms: 5 new", out)

    def test_a_pass_without_hangs(self):
        # The app's launch line is there (every launch in a UI run writes it): checked, nothing found.
        calm = Report([PREFIX + "UI_FACT main thread checker active"])
        try:
            (new, total), out, _ = calm.hangs("g", gate(fail_ms=10000))
        finally:
            calm.close()
        self.assertEqual((new, total), (0, 0))
        self.assertIn("UI_HANG_GATE g mode fail, counts from 10000 ms: 0 new, 0 known (no app hang)", out)
        self.assertNotIn("UI_HANG_UNCHECKED", out)
        self.assertNotIn("::warning", out)
        self.assertNotIn("::error", out)


WARNING = re.compile(r"^UI_RUNTIME_WARNING (?P<count>[ \d]{7}) (?P<key>.*?)(?: \| at .*)?$")


def syslog_from_warnings(name: str) -> list[str]:
    """A pass's system log rebuilt from its UI_RUNTIME_WARNING lines in a saved job log (swiftui_warnings prints each
    distinct line without its first 24 characters, here filled with '#', and how often it came)."""
    lines = []
    with open(os.path.join(FIXTURES, name), encoding="utf-8") as fixture:
        for line in fixture.read().splitlines():
            match = WARNING.match(line)
            if match:
                lines += ["#" * 24 + match["key"]] * int(match["count"])
    return lines


class UncheckedPassTests(unittest.TestCase):
    """A pass whose log stream recorded nothing of the app (Mac proof 48641983678): its hangs were not checked."""

    def blind_pass(self) -> list[str]:
        """simctl's error, no line of the app."""
        return syslog_from_warnings("unchecked-proof-48641983678.txt")

    def test_the_real_blind_pass_is_said_and_counted_but_not_red(self):
        lines = self.blind_pass()
        self.assertEqual(len(lines), 4)
        self.assertIn("failed because device is not booted.", "\n".join(lines))
        report = Report(lines)
        try:
            (new, total), out, _ = report.hangs("proof", shipped_gate())
            red, gate_out = report.red("proof", shipped_gate())
        finally:
            report.close()
        self.assertEqual((new, total), (0, 0))
        self.assertIn("UI_HANG_UNCHECKED proof: no launch of the app in its system log (g-swiftui.txt): hangs there were "
                      "not checked", out)
        self.assertIn("::warning title=UI proof hangs::the hang watch's lines were not recorded (UI_HANG_UNCHECKED: no "
                      "launch of the app in its system log (g-swiftui.txt)): hangs there were not checked", out)
        self.assertIn("UI_HANG_GATE proof mode fail, counts from 10000 ms: 0 new, 0 known (unchecked: no launch of the "
                      "app in its system log)", out)
        # As a group without the Main Thread Checker (UI_MTC_UNCHECKED): loud, counted, not red.
        self.assertFalse(red)
        self.assertIn("UI_HANG_UNCHECKED proof", gate_out)

    def test_a_missing_log_is_unchecked_too(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertEqual(ui_tests.hang_report("g", "/nonexistent/g-swiftui.txt", gate(fail_ms=10000), summary=""),
                             (0, 0))
        self.assertIn("UI_HANG_UNCHECKED g", out.getvalue())

    def test_a_log_with_hang_lines_but_no_launch_line_was_recorded(self):
        # Lines of the app came in (an older app, or the stream started after the launch line): checked.
        report = Report([PREFIX + "UI_MAIN_HANG 300 ms test in [unmarked]: XCTAutomationSupport x"])
        try:
            _, out, _ = report.hangs("g", gate(fail_ms=10000))
        finally:
            report.close()
        self.assertNotIn("UI_HANG_UNCHECKED", out)


class PassStreamEndedTests(unittest.TestCase):
    """A pass whose log stream ended before the pass did, beside a pass that recorded (second check of PR #117, M3):
    the group's log then holds the other pass's launch line, so only syslog_ended can tell."""

    def test_a_blind_first_pass_beside_a_seeing_repeat_is_said(self):
        # The real blind pass of Mac proof 48641983678, then a repeat whose stream recorded the app's launch.
        lines = syslog_from_warnings("unchecked-proof-48641983678.txt") + [PREFIX + "UI_FACT main thread checker active"]
        report = Report(lines)
        try:
            _, without, _ = report.hangs("g", shipped_gate())
            (new, total), out, _ = report.hangs("g", shipped_gate(), ended=["first (exit 149)"])
            red, _ = report.red("g", shipped_gate(), ended=["first (exit 149)"])
        finally:
            report.close()
        # From the group's log alone the blind pass went unsaid.
        self.assertNotIn("UI_HANG_UNCHECKED", without)
        self.assertEqual((new, total, red), (0, 0, False))
        self.assertIn("UI_HANG_UNCHECKED g: the system log stream ended before the pass did in pass first (exit 149) "
                      "(UI_SYSLOG_ENDED): hangs there were not checked", out)
        self.assertIn("::warning title=UI g hangs::the hang watch's lines were not recorded (UI_HANG_UNCHECKED: the "
                      "system log stream ended", out)
        self.assertIn("UI_HANG_GATE g mode fail, counts from 10000 ms: 0 new, 0 known (no app hang; unchecked: pass "
                      "first (exit 149))", out)

    def test_a_red_stays_red_beside_a_blind_pass(self):
        lines = [PREFIX + "UI_FACT main thread checker active"] + real_groups("red-gate-proof-48641979696.txt")["proof"]
        report = Report(lines)
        try:
            red, out = report.red("proof", shipped_gate(), ended=["retry (exit 149)"])
        finally:
            report.close()
        self.assertTrue(red)
        self.assertIn("UI_HANG_UNCHECKED proof: the system log stream ended before the pass did in pass retry", out)
        self.assertIn("1 new, 0 known (longest app hang 12111 ms; unchecked: pass retry (exit 149))", out)

    def test_syslog_ended_notes_a_stream_that_ended_and_not_one_that_runs(self):
        # Real processes. 149 was simctl's exit for "device is not booted" (SIM_SETTLE probe of Mac proof 48641983678).
        ended = subprocess.Popen([sys.executable, "-c", "import sys; sys.exit(149)"])
        ended.wait()
        running = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(60)"])
        saved = list(ui_tests.SYSLOG_ENDED)
        ui_tests.SYSLOG_ENDED.clear()
        out = io.StringIO()
        try:
            with contextlib.redirect_stdout(out):
                self.assertFalse(ui_tests.syslog_ended(running, "g", "first"))
                self.assertTrue(ui_tests.syslog_ended(ended, "g", "retry"))
            self.assertEqual(ui_tests.SYSLOG_ENDED, ["retry (exit 149)"])
        finally:
            running.kill()
            running.wait()
            ui_tests.SYSLOG_ENDED[:] = saved
        self.assertIn("UI_SYSLOG_ENDED g retry: the system log stream ended by itself (exit 149) before the pass did",
                      out.getvalue())
        self.assertNotIn("UI_SYSLOG_ENDED g first", out.getvalue())

    def test_every_pass_asks_before_it_stops_its_stream(self):
        # After stream.terminate() every stream has ended: the question comes first, once.
        source = inspect.getsource(ui_tests.run_pass)
        self.assertEqual(source.count("syslog_ended(stream, args.name, label)"), 1)
        self.assertLess(source.index("syslog_ended(stream, args.name, label)"), source.index("stream.terminate()"))


class ReleaseBuildTests(unittest.TestCase):
    """The Release build of release-smoke has no hang watch (second check of PR #117, M2): its pass is not blind."""

    def test_the_real_release_pass_is_not_checked_and_not_called_blind(self):
        lines = syslog_from_warnings("release-smoke-48464980142.txt")
        self.assertIn("Albumist[38364:1ac8c] [com.apple.Foundation:general] NSPredicate", "\n".join(lines))
        report = Report(lines)
        try:
            _, watched, _ = report.hangs("release-smoke", shipped_gate())
            (new, total), out, _ = report.hangs("release-smoke", shipped_gate(), watch=False)
            red, _ = report.red("release-smoke", shipped_gate(), watch=False)
        finally:
            report.close()
        # Where a watch belongs, a line of the app without its launch line is a blind pass.
        self.assertIn("UI_HANG_UNCHECKED release-smoke: no launch of the app", watched)
        self.assertEqual((new, total, red), (0, 0, False))
        self.assertNotIn("UI_HANG_UNCHECKED", out)
        self.assertNotIn("::warning", out)
        self.assertIn("UI_HANG_GATE release-smoke mode fail, counts from 10000 ms: 0 new, 0 known (not checked: the app "
                      "under test has no hang watch (Release build))", out)

    def test_only_the_release_smoke_test_says_its_app_has_no_watch(self):
        workflows = os.path.join(ROOT, ".github", "workflows")
        found: dict[str, list[str]] = {}
        for name in sorted(os.listdir(workflows)):
            with open(os.path.join(workflows, name), encoding="utf-8") as f:
                for line in f:
                    if "--no-hang-watch" in line and not line.lstrip().startswith("#"):
                        found.setdefault(name, []).append(line.strip())
        self.assertEqual({name: len(lines) for name, lines in found.items()}, {"testflight.yml": 1, "nightly.yml": 1})
        # The nightly run has the same job, word for word (A184, 23.12.2026; test_small_gate.py compares them).
        self.assertEqual(found["nightly.yml"], found["testflight.yml"])
        with open(os.path.join(workflows, "testflight.yml"), encoding="utf-8") as f:
            text = f.read()
        # On the continuation line of the release-smoke run (its command spans two lines).
        self.assertRegex(text, r"ui_tests\.py run [^\n]*--name release-smoke[^\n]*\\\n[^\n]*--no-hang-watch\n")


class RunGroupTests(unittest.TestCase):
    """command_run with faked passes and the real gate (second check of PR #117, M1 and K1): what the gate finds
    reaches UI_RESULT, the line ui_evidence.py judges the group by."""

    GREEN = "** TEST SUCCEEDED **\n" + PASSED_ONE
    CALM = [PREFIX + "UI_FACT main thread checker active",
            PREFIX + "UI_MAIN_HANG 3100 ms app in [unmarked]: Albumist.debug.dylib Short.work()"]

    @staticmethod
    def stalled() -> list[str]:
        """The real lines of the red Mac proof 48641979696: 12,111 ms in MainThreadStallProbe and three shorter."""
        return [PREFIX + "UI_FACT main thread checker active"] + real_groups("red-gate-proof-48641979696.txt")["proof"]

    def run_group(self, logs, system_log, no_hang_watch=False, ended=None, summary=None):
        """(exit code, whether the 'no test result' marker was written, log). `ended`: {pass label: exit status} of
        passes whose log stream ended by itself."""
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        with open(os.path.join(folder.name, "device-swiftui.txt"), "w", encoding="utf-8") as f:
            f.write("\n".join(system_log) + "\n")
        queue, ended = list(logs), ended or {}
        settings = shipped_gate()

        class Stream:
            def __init__(self, status):
                self.status = status

            def poll(self):
                return self.status

        def fake_pass(args, label, chosen, build):
            ui_tests.syslog_ended(Stream(ended.get(label)), args.name, label)
            text = queue.pop(0)
            return (0 if "** TEST SUCCEEDED **" in text else 65), text, "none.xcresult", 0.0, False
        fakes = {"run_pass": fake_pass, "crash_reports": lambda since: [], "other_crash_reports": lambda since: [],
                 "sh": lambda *a, **k: (0, "/Users/runner"), "read_bundle": lambda path: [],
                 "reset": lambda udid, reduce_motion, increase_contrast: True, "boot_retries": lambda out: [],
                 "write_flaky": lambda args, record: None, "load_gate": lambda *a: settings,
                 "mtc_dylib": lambda *a, **k: ""}
        saved = {k: getattr(ui_tests, k) for k in fakes}
        env = dict(os.environ)
        os.environ.pop("GITHUB_STEP_SUMMARY", None)
        if summary:
            os.environ["GITHUB_STEP_SUMMARY"] = summary
        for k, v in fakes.items():
            setattr(ui_tests, k, v)
        try:
            args = argparse.Namespace(
                out=folder.name, only=[], skip=[], increase_contrast=False, reduce_motion=False, video=None,
                a11y_summary=False, name="device", udid="X", deadline=0, contrast_only=[], no_hang_watch=no_hang_watch)
            with contextlib.redirect_stdout(io.StringIO()) as log:
                code = ui_tests.command_run(args)
        finally:
            for k, v in saved.items():
                setattr(ui_tests, k, v)
            os.environ.clear()
            os.environ.update(env)
        return code, os.path.exists(os.path.join(folder.name, ui_tests.NO_TEST_RESULT)), log.getvalue()

    def test_a_hang_of_ten_seconds_makes_the_group_red(self):
        code, marker, log = self.run_group([self.GREEN], self.stalled())
        self.assertEqual((code, marker), (1, False), log)
        self.assertIn("UI_QUALITY_GATE device red (hangs 1, Main Thread Checker 0)", log)
        self.assertIn("UI_RESULT device fail", log)
        self.assertTrue(ui_evidence.red_in_log(log, "device"))
        # K2: the error names the place that counted, so the Kurzbefund shows it.
        self.assertIn("::error title=UI device hangs::1 hang(s) of 10000 ms or more in Albumist's own code, not in 'known' "
                      "or longer than accepted there (longest 12111 ms in [unmarked]: libRPAC.dylib interposed_dispatch_semaphore_wait | "
                      "Albumist.debug.dylib static Albumist.MainThreadStallProbe.(stall in", log)

    def test_a_summary_write_error_cannot_erase_a_measured_hang(self):
        with tempfile.TemporaryDirectory() as folder:
            summary = os.path.join(folder, "summary.md")

            def write(path, *args, **kwargs):
                nonlocal calls
                if path == summary:
                    calls += 1
                    if calls == fail_at:
                        raise OSError(28, "No space left on device")
                return open(path, *args, **kwargs)

            for fail_at in (2, 1):
                calls = 0
                with self.subTest(fail_at=fail_at), mock.patch.object(ui_tests, "open", write, create=True):
                    code, marker, log = self.run_group([self.GREEN], self.stalled(), summary=summary)
                    self.assertEqual((code, marker), (1, False), log)
                    self.assertEqual(calls, 3)  # hangs, checker and the final pass table
                    self.assertIn("No space left on device", log)
                    self.assertIn("UI_QUALITY_GATE device red (hangs 1, Main Thread Checker 0)", log)
                    self.assertIn("UI_RESULT device fail", log)

    def test_shorter_hangs_leave_the_group_green(self):
        code, marker, log = self.run_group([self.GREEN], self.CALM)
        self.assertEqual((code, marker), (0, False), log)
        self.assertIn("UI_HANG_GATE device mode fail, counts from 10000 ms: 0 new, 0 known (longest app hang 3100 ms)", log)
        self.assertIn("UI_RESULT device pass", log)
        self.assertNotIn("UI_HANG_UNCHECKED", log)

    def test_the_gate_stays_red_when_every_pass_also_failed_on_the_simulator(self):
        # M1: both passes lost the simulator (no test result on their own), but the app hung 12 s meanwhile.
        code, marker, log = self.run_group([AX_TIMEOUT, SERVICE_INTERRUPTED], self.stalled())
        self.assertEqual((code, marker), (1, False), log)
        self.assertIn("UI_RESULT device fail", log)
        self.assertNotIn("UI_RESULT device infra", log)
        self.assertTrue(ui_evidence.red_in_log(log, "device"))
        # Without the hang it is no result, as before.
        code, marker, log = self.run_group([AX_TIMEOUT, SERVICE_INTERRUPTED], self.CALM)
        self.assertEqual((code, marker), (ui_tests.NO_TEST_EXIT, True), log)
        self.assertIn("UI_RESULT device infra", log)
        self.assertFalse(ui_evidence.red_in_log(log, "device"))

    def test_a_pass_whose_stream_ended_is_said_and_the_next_group_starts_clean(self):
        code, marker, log = self.run_group([AX_TIMEOUT, self.GREEN], self.CALM, ended={"first": 149})
        self.assertEqual((code, marker), (0, False), log)
        self.assertIn("UI_SYSLOG_ENDED device first: the system log stream ended by itself (exit 149)", log)
        self.assertIn("UI_HANG_UNCHECKED device: the system log stream ended before the pass did in pass first (exit 149)",
                      log)
        self.assertIn("UI_RESULT device pass", log)
        code, marker, log = self.run_group([self.GREEN], self.CALM)
        self.assertNotIn("UI_HANG_UNCHECKED", log)

    def test_the_release_build_without_a_watch_is_not_blind(self):
        release = syslog_from_warnings("release-smoke-48464980142.txt")
        code, marker, log = self.run_group([self.GREEN], release, no_hang_watch=True)
        self.assertEqual((code, marker), (0, False), log)
        self.assertNotIn("UI_HANG_UNCHECKED", log)
        self.assertIn("not checked: the app under test has no hang watch (Release build)", log)
        self.assertIn("UI_HANG_UNCHECKED device: no launch of the app", self.run_group([self.GREEN], release)[2])


class RealMacOutputTests(unittest.TestCase):
    """The shipped gate on what real UI runs on GitHub's Macs reported (fixtures/hang_gate/, rule of 30.11.2026)."""

    GREEN = ("green-pr115-full-48497961201.txt", "green-night-48473046176.txt", "green-flow-full-48337978925.txt")

    def check(self, name: str) -> dict[str, tuple[int, int, bool]]:
        groups = real_groups(name)
        self.assertTrue(groups, name)
        # The fixture holds every place: its longest is the group's longest app hang.
        longest = longest_by_count_line(name)
        found = {}
        for group, lines in groups.items():
            self.assertEqual(max(int(line.split("UI_MAIN_HANG ", 1)[1].split(" ", 1)[0]) for line in lines),
                             longest[group], (name, group))
            report = Report(lines)
            try:
                (new, total), _, _ = report.hangs(group, shipped_gate())
                red, out = report.red(group, shipped_gate())
            finally:
                report.close()
            found[group] = (new, total, red)
            self.assertEqual(red, "UI_QUALITY_GATE" in out)
        return found

    def test_the_baseline_runs_stay_green(self):
        # Full UI run of #115 (longest app hang 3.1 s), the night of 10.12. (5.8 s) and flow-full of #107 on a heavily
        # loaded Mac (8.1 s, the longest app hang without a real stall): many app hangs, none of 10 s.
        for name in self.GREEN:
            for group, (new, total, red) in self.check(name).items():
                self.assertGreater(total, 0, (name, group))
                self.assertEqual((new, red), (0, False), (name, group))
        self.assertEqual(sorted(self.check(self.GREEN[0])), ["contrast", "device", "flow-full", "flow-other"])

    def test_the_same_runs_were_red_from_250_ms(self):
        # Why the gate needs fail_ms (plan 9.12.): with "fail" from limit_ms every one of them would be red.
        for name in self.GREEN:
            for group, lines in real_groups(name).items():
                report = Report(lines)
                try:
                    self.assertTrue(report.red(group, gate())[0], (name, group))
                finally:
                    report.close()

    def test_z158_makes_the_device_group_red(self):
        # 53 minutes in AnalysisText.finish (job 148428345360): the only one of the group's places that counts.
        found = self.check("red-z158-device-148428345360.txt")
        self.assertEqual(found, {"device": (1, len(real_groups("red-z158-device-148428345360.txt")["device"]), True)})
        report = Report(real_groups("red-z158-device-148428345360.txt")["device"])
        try:
            _, out, _ = report.hangs("device", shipped_gate())
        finally:
            report.close()
        self.assertIn("UI_HANG_APP device 1x longest 3196980 ms (new, 1x 10000 ms or more) in [unmarked]: Foundation "
                      "type metadata accessor for Foundation.Date.FormatStyle.Symbol.Month | Albumist.debug.dylib static "
                      "Albumist.AnalysisText.finish(", out)
        self.assertIn("UI_HANG_GATE device mode fail, counts from 10000 ms: 1 new, 0 known (longest app hang 3196980 ms)",
                      out)

    Z395 = "red-z395-device-157589944545.txt"

    def test_the_overloaded_mac_of_z395_is_known(self):
        # 11.8 s while the home screen was built the first time, in 1 of 35 launches on an overloaded Mac.
        lines = real_groups(self.Z395)["device"]
        self.assertEqual(self.check(self.Z395), {"device": (0, len(lines), False)})
        report = Report(lines)
        try:
            _, out, _ = report.hangs("device", shipped_gate())
            without = shipped_gate()
            without["hangs"]["known"] = []
            self.assertTrue(report.red("device", without)[0])
        finally:
            report.close()
        self.assertIn("counts from 10000 ms: 0 new, 1 known (longest app hang 11820 ms)", out)
        # Green, but said: only the readings of the launch show whether the Mac was slow again.
        self.assertIn("::warning title=UI device hangs::1 hang(s) of 10000 ms or more accepted by an entry in 'known' "
                      "(up to 15000 ms; Z395", out)

    def test_the_same_place_is_red_again_above_its_limit(self):
        # The entry is for a slow Mac, not for a standstill: the real line of Z395 with the length of Z158, and just above 15 s.
        for ms in (15001, 3196980):
            lines = [line.replace("UI_MAIN_HANG 11820 ms", f"UI_MAIN_HANG {ms} ms") for line in real_groups(self.Z395)["device"]]
            report = Report(lines)
            try:
                self.assertTrue(report.red("device", shipped_gate())[0], ms)
            finally:
                report.close()

    def test_other_work_at_the_same_view_stays_red(self):
        # Second check (22.12.2026, M1): the entry named only MainTabs.init and RootView.body, so whatever a start value of
        # MainTabs might do one day (read a database, wait for a lock) would have passed up to 15 s.
        real = next(line for line in real_groups(self.Z395)["device"] if "UI_MAIN_HANG 11820 ms" in line)
        front, stack = real.split("]: ", 1)
        frames = stack.split(" | ")
        self.assertTrue(frames[0].startswith("SwiftUICore SwiftUI.LazyState.init"))
        outer = next(i for i, frame in enumerate(frames) if "Albumist.MainTabs.init()" in frame)
        for inner in (["Foundation -[NSCondition wait]", "Albumist.debug.dylib Albumist.ExampleStore.readAll()"],
                      ["libsqlite3.dylib sqlite3_step", "Albumist.debug.dylib Albumist.ExampleStore.count()"],
                      ["libsystem_kernel.dylib __ulock_wait2"], []):
            report = Report([front + "]: " + " | ".join(inner + frames[outer:])])
            try:
                self.assertTrue(report.red("device", shipped_gate())[0], inner)
            finally:
                report.close()

    def test_the_entry_of_z395_covers_no_other_place(self):
        # Every other place of the saved runs, stretched to 11.8 s, stays red: the entry names one place only.
        for name in (*self.GREEN, "red-z158-device-148428345360.txt", self.Z395):
            for group, lines in real_groups(name).items():
                for line in lines:
                    if "UI_MAIN_HANG 11820 ms" in line:
                        continue
                    report = Report([re.sub(r"UI_MAIN_HANG \d+ ms", "UI_MAIN_HANG 11820 ms", line)])
                    try:
                        self.assertTrue(report.red(group, shipped_gate())[0], (name, line[:200]))
                    finally:
                        report.close()

    def test_the_deliberate_stall_of_the_mac_proof_is_red(self):
        # stall_proof (mac-proof.yml): the main thread waits 12 s for a lock another thread holds; 12,541 ms measured.
        found = self.check("red-stall-proof-48447656250.txt")
        self.assertEqual(found, {"proof": (1, 4, True)})


if __name__ == "__main__":
    unittest.main()
