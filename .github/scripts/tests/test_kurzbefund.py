"""kurzbefund.py (BAU-LISTE B2 #10): the short finding of a red job, against saved real outputs
(fixtures/kurzbefund/): a test red on the Mac, machinery, the stress pass, Swift Testing on Linux, a time limit, a
build error and no test result (the last one is ui_tests.py's own output for two passes that lost the simulator: no
real red job of that kind was among the last 120 red UI runs), and the verdict's merge against the real job list of
PR #105's first full run (48251522500: two core jobs red, four groups cancelled by the next push)."""
import contextlib
import io
import json
import os
import re
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))  # test_sanitizer_report, also run as tests.test_kurzbefund
import kurzbefund  # noqa: E402
import mac_keep  # noqa: E402

FIXTURES = os.path.join(os.path.dirname(__file__), "fixtures", "kurzbefund")


def fixture(name: str) -> str:
    return os.path.join(FIXTURES, name)


def read(path: str) -> str:
    with open(path, encoding="utf-8") as handle:
        return handle.read()


def finding(*names: str, status: str = "failure", steps: str | None = None, no_result: str | None = None) -> dict:
    return kurzbefund.job_finding("T", [fixture(n) for n in names], status, steps, no_result)


class JobTests(unittest.TestCase):
    def test_ui_night_8_12_names_the_three_timeouts_once(self):
        # UI night 47968584243: each error is in the log twice (live and at the end), counted once.
        found = finding("ui-large-library-47968584243.txt")
        self.assertEqual(found["kind"], "test red")
        self.assertEqual([t["test"] for t in found["tests"]], ["DeviceConditionUITests/test11_LargeLibrary"] * 3)
        self.assertEqual({t["where"] for t in found["tests"]}, {"DeviceConditionUITests.swift:1402"})
        self.assertIn("map took 37 s with a large library (limit 15 s)", found["tests"][0]["message"])
        self.assertTrue(found["verdicts"][0].startswith("UI_VERDICT large-library first: fail"))
        self.assertEqual(found["app_hangs"], (14, 1484))
        self.assertFalse(found["crash"])
        lines = read(fixture("ui-large-library-47968584243.txt")).splitlines()
        self.assertIn(": error: -[AlbumistUITests.DeviceConditionUITests test11_LargeLibrary]", lines[found["excerpt"]["line"] - 1])

    def test_failed_to_terminate_is_named_as_machinery(self):
        # UI night 47733734432 (Z146): XCTest's terminate raced the Mac's; the failure has no place ("<unknown>:0").
        found = finding("ui-terminate-47733734432.txt")
        self.assertEqual(found["kind"], "test red")
        self.assertEqual(found["tests"][0]["where"], "")
        self.assertIn("Failed to terminate app.albumist.ios:14565", found["tests"][0]["message"])
        self.assertEqual(found["machinery"], ["Failed to terminate"])
        text = "\n".join(kurzbefund.markdown(found))
        self.assertIn("Machinery text in the log (the Mac or XCTest, BEFUNDE Z22): Failed to terminate", text)
        self.assertNotIn("(:", text)

    def test_the_stress_pass_says_the_still_line_and_ignores_the_script_echo(self):
        # Weekly stress 47588972937 (Z122): the step's own script, printed by GitHub, has "Restarting after" in a grep
        # pattern; that is no crash.
        found = finding("stress-50000-47588972937.txt")
        self.assertEqual(len(found["tests"]), 1)
        self.assertIn("The progress line stood still 14.2 s", found["tests"][0]["message"])
        self.assertEqual(found["tests"][0]["where"], "DeviceConditionUITests.swift:1647")
        self.assertFalse(found["crash"])
        self.assertIn("\x1b[36;1m", read(fixture("stress-50000-47588972937.txt")))

    def test_swift_testing_on_linux_and_no_machinery_from_printed_source(self):
        # Core tests (Linux) of PR #105 (job 148122818685): two issues of one test; the summary line "✘ Test run with
        # ..." is no test, and kAXErrorServerNotFound in a comment of the printed source is no machinery.
        found = finding("core-linux-148122818685.txt")
        self.assertEqual([t["test"] for t in found["tests"]], ["theLargeAtlasIsTappedBetweenTheBars()"] * 2)
        self.assertEqual([t["where"] for t in found["tests"]], ["UITestHelperSourceTests.swift:251", "UITestHelperSourceTests.swift:254"])
        self.assertEqual(found["machinery"], [])
        self.assertIn("kAXErrorServerNotFound", read(fixture("core-linux-148122818685.txt")))

    def test_a_time_limit_is_said_with_its_numbers(self):
        # Nightly 47958745539 (Z148).
        found = finding("nightly-macos-47958745539.txt")
        self.assertEqual(found["timing"], ["labels later: 10.277348416 seconds over 10.0 seconds at AlbumistEngineTests/LabelsLaterTests.swift:269"])
        self.assertEqual(found["tests"][0]["where"], "LabelsLaterTests.swift:269")

    def test_counts_by_the_job_summarys_rules_where_the_log_lists_every_test(self):
        # Nightly macOS 47958745539: swift test prints every test (test_summary.py's lines); the UI groups do not.
        found = finding("nightly-macos-47958745539.txt")
        self.assertEqual(found["counts"]["passed"], 4)
        self.assertIn("- Tests in the log: ", "\n".join(kurzbefund.markdown(found)))
        ui = finding("ui-large-library-47968584243.txt")
        self.assertEqual(ui["counts"]["passed"], 0)
        self.assertFalse(any(l.startswith("- Tests in the log") for l in kurzbefund.markdown(ui)))

    def test_a_compile_error_is_build_red(self):
        # UI build 139841167032 (26.11.): the error is printed twice, with GitHub's script echo before it.
        found = finding("ui-build-139841167032.txt")
        self.assertEqual(found["kind"], "build red")
        self.assertEqual(len(found["build_errors"]), 1)
        self.assertTrue(found["build_errors"][0].startswith("UITestScreenProbe.swift:18: non-Sendable 'any XCUIElementSnapshot'"))
        self.assertTrue(found["build_failed"])
        self.assertEqual(found["tests"], [])

    def test_no_test_result_says_why(self):
        found = finding("no-result-ui-tests-out.txt", no_result=fixture("no-test-result"))
        self.assertEqual(found["kind"], "no result")
        self.assertEqual(found["no_result"], "CoreSimulatorService connection lost; test runner not installed or launched")
        self.assertTrue(any("retry: infra" in v for v in found["verdicts"]))
        # Without the marker file the infra line alone says the same.
        self.assertEqual(finding("no-result-ui-tests-out.txt")["kind"], "no result")

    def test_without_test_output_cancelled_or_setup(self):
        self.assertEqual(kurzbefund.job_finding("T", ["/nonexistent"], "cancelled", None, None)["kind"], "cancelled")
        steps = json.dumps({"checkout": {"outcome": "success"}, "download": {"outcome": "failure", "conclusion": "failure"}})
        found = kurzbefund.job_finding("T", [], "failure", steps, None)
        self.assertEqual(found["kind"], "red without test output")
        self.assertEqual(found["steps"], ["download (failure)"])
        self.assertEqual(kurzbefund.failed_steps("not json"), [])


class OutputTests(unittest.TestCase):
    def test_at_most_60_lines_and_one_annotation_line(self):
        with tempfile.TemporaryDirectory() as folder:
            log = os.path.join(folder, "log.txt")
            with open(log, "w", encoding="utf-8") as out:
                for n in range(100):
                    out.write(f"/x/A.swift:{n + 1}: error: -[M.Class test{n}] : XCTAssertTrue failed - number {n}, 50 % done: yes\n")
                    out.write(f"/x/B.swift:{n + 1}:3: error: cannot find 'x{n}' in scope\n")
                    out.write(f"TIMING_LIMIT_FAILED step {n}: 11 seconds over 10.0 seconds\n")
            found = kurzbefund.job_finding("UI flow, other: one", [log], "failure", None, None)
            lines = kurzbefund.markdown(found)
            self.assertLessEqual(len(lines), kurzbefund.MAX_LINES)
            note = kurzbefund.annotation(found["title"], lines)
            self.assertEqual(note.count("\n"), 0)
            self.assertTrue(note.startswith("::error title=Kurzbefund UI flow%2C other%3A one::"))
            self.assertIn("50 %25 done", note)

    def test_writes_log_summary_and_artifact_files(self):
        with tempfile.TemporaryDirectory() as folder:
            summary = os.path.join(folder, "summary.md")
            out = os.path.join(folder, "kb")
            with mock.patch.dict(os.environ, {"GITHUB_STEP_SUMMARY": summary}), \
                    contextlib.redirect_stdout(io.StringIO()) as printed:
                code = kurzbefund.main(["job", "--title", "UI large library", "--log", fixture("ui-terminate-47733734432.txt"),
                                        "--status", "failure", "--out", out])
            self.assertEqual(code, 0)
            text = printed.getvalue()
            self.assertIn("KURZBEFUND_BEGIN\n### Kurzbefund: UI large library (test red)", text)
            self.assertIn("\nKURZBEFUND_END\n::error title=Kurzbefund UI large library::", text)
            self.assertIn("Failed to terminate", read(summary))
            saved = json.loads(read(os.path.join(out, "kurzbefund.json")))
            self.assertEqual(saved["kind"], "test red")
            self.assertTrue(read(os.path.join(out, "kurzbefund.md")).startswith("### Kurzbefund"))

    def test_never_fails(self):
        with contextlib.redirect_stdout(io.StringIO()) as printed, \
                mock.patch.object(kurzbefund, "job_finding", side_effect=RuntimeError("boom")):
            self.assertEqual(kurzbefund.main(["job", "--title", "T"]), 0)
        self.assertIn("::warning title=Kurzbefund::not written (RuntimeError: boom)", printed.getvalue())
        with tempfile.TemporaryDirectory() as folder, contextlib.redirect_stdout(io.StringIO()):
            # A folder where a log was named, and an output folder that cannot be made: still exit 0.
            self.assertEqual(kurzbefund.main(["job", "--title", "T", "--log", folder, "--out", "/proc/no/such"]), 0)


class SanitizerTests(unittest.TestCase):
    def test_a_thread_sanitizer_report_is_named_by_its_summary(self):
        from test_sanitizer_report import RACE  # the report sanitizer_report.py's tests read
        with tempfile.TemporaryDirectory() as folder:
            log = os.path.join(folder, "tsan-app.log")
            with open(log, "w", encoding="utf-8") as out:
                out.write(RACE + RACE)
            found = kurzbefund.job_finding("Thread Sanitizer, app unit tests (macOS)", [log], "failure", None, None)
        self.assertEqual(found["kind"], "test red")
        self.assertEqual(found["sanitizer"], ["Swift access race ThumbnailCache.swift:41 in ThumbnailCache.store(_:for:)"])
        self.assertIn("  - Swift access race ThumbnailCache.swift:41 in ThumbnailCache.store(_:for:)", kurzbefund.markdown(found))


class EvidenceLogTests(unittest.TestCase):
    """ui_evidence.py judges a UI group and the stress pass by their job logs (red_in_log, reported_only). A Kurzbefund
    in such a log, as text or as an annotation (GitHub writes that into the log too), would put copied lines after the
    tests: it must stay out (--quiet)."""

    CANCEL_AFTER_RETRY = os.path.join(os.path.dirname(__file__), "fixtures", "ue3", "142475965033.txt")

    def test_quiet_writes_nothing_into_the_log(self):
        with tempfile.TemporaryDirectory() as folder, contextlib.redirect_stdout(io.StringIO()) as printed:
            out = os.path.join(folder, "kb")
            kurzbefund.main(["job", "--title", "UI smoke", "--log", self.CANCEL_AFTER_RETRY, "--status", "cancelled",
                             "--out", out, "--quiet"])
            self.assertEqual(printed.getvalue(), "")
            self.assertEqual(json.loads(read(os.path.join(out, "kurzbefund.json")))["title"], "UI smoke")
        with contextlib.redirect_stdout(io.StringIO()) as printed, \
                mock.patch.object(kurzbefund, "job_finding", side_effect=RuntimeError("Test Case '-[A.B c]' failed")):
            kurzbefund.main(["job", "--title", "T", "--quiet"])
        self.assertEqual(printed.getvalue().strip(), "::warning title=Kurzbefund::not written (RuntimeError)")

    def test_why_the_groups_are_quiet(self):
        # Job 142475965033 (1.12.): the smoke group's first pass failed on the simulator ("retry"), the run was
        # cancelled in the repeat: no result, not red. The Kurzbefund's text after it would make it red for good.
        sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
        import ui_evidence
        log = read(self.CANCEL_AFTER_RETRY)
        self.assertFalse(ui_evidence.red_in_log(log, "smoke"))
        with contextlib.redirect_stdout(io.StringIO()) as printed:
            kurzbefund.main(["job", "--title", "UI smoke", "--log", self.CANCEL_AFTER_RETRY, "--status", "cancelled"])
        self.assertTrue(ui_evidence.red_in_log(log + printed.getvalue(), "smoke"))

    def test_no_line_of_the_text_starts_like_a_log_line(self):
        names = [n for n in sorted(os.listdir(FIXTURES)) if n.endswith(".txt")]
        for name in names:
            with self.subTest(fixture=name):
                for line in kurzbefund.markdown(finding(name)):
                    self.assertTrue(line[:1] in ("#", "-", " ", "|", "`"), line)


class WithoutTests(unittest.TestCase):
    """Second review M3 (9.12.2026): a reader that judges a job by its log (conductor.red_before_cancel) leaves the
    Kurzbefund out: it quotes the job's own files after the cancel and decides nothing. Against the real log of the
    Mac proof (job 148333595181, 9.12.2026), the first job log with a Kurzbefund in it."""

    LOG = fixture("job-log-mac-proof-148333595181.log")
    STAMP = re.compile(r"^\d{4}-\d\d-\d\dT[\d:.]+Z ")

    def test_the_real_log_shows_the_text_twice_and_the_annotation_without_times(self):
        lines = read(self.LOG).split("\n")
        begin, end = lines.index(next(x for x in lines if x.endswith(" KURZBEFUND_BEGIN"))), \
            lines.index(next(x for x in lines if x.endswith(" KURZBEFUND_END")))
        text = [self.STAMP.sub("", x) for x in lines[begin + 1:end]]
        self.assertTrue(all(self.STAMP.match(x) for x in lines[begin:end + 2]))
        self.assertEqual(self.STAMP.sub("", lines[end + 1]), "##[error]" + text[0])
        self.assertEqual(lines[end + 2:end + 1 + len(text)], text[1:])  # the annotation's other lines carry no time
        self.assertTrue(lines[end + 1 + len(text)].endswith("##[end-action id=__self.__run;outcome=success;"
                                                             "conclusion=success;duration_ms=592]"))

    def test_without_leaves_exactly_the_kurzbefund_out(self):
        log = read(self.LOG)
        lines = log.split("\n")
        begin = lines.index(next(x for x in lines if x.endswith(" KURZBEFUND_BEGIN")))
        after = lines.index(next(x for x in lines if "##[end-action id=__self.__run" in x))
        self.assertEqual(kurzbefund.without(log), "\n".join(lines[:begin] + lines[after:]))
        self.assertEqual(len(re.findall(r"UI_VERDICT proof first: fail", log)), 5)  # its own line, twice two quotes
        self.assertEqual(len(re.findall(r"UI_VERDICT proof first: fail", kurzbefund.without(log))), 1)
        # Without times (a cut log), and as the step prints it (the annotation on one line, before GitHub shows it).
        bare = "\n".join(self.STAMP.sub("", x) for x in lines)
        self.assertEqual(kurzbefund.without(bare), "\n".join(self.STAMP.sub("", x) for x in lines[:begin] + lines[after:]))
        with contextlib.redirect_stdout(io.StringIO()) as printed:
            kurzbefund.main(["job", "--title", "UI smoke", "--log", EvidenceLogTests.CANCEL_AFTER_RETRY, "--status", "cancelled"])
        self.assertEqual(kurzbefund.without("before\n" + printed.getvalue() + "after"), "before\nafter")

    def test_anything_else_stays(self):
        for log in ("", "KURZBEFUND_BEGIN\n- a\n", "x\nKURZBEFUND_END\n- a", "- a\nKURZBEFUND_BEGIN\nKURZBEFUND_END\n- a"):
            with self.subTest(log=log):
                expected = "- a\n- a" if log.endswith("KURZBEFUND_END\n- a") and log.startswith("- a") else log
                self.assertEqual(kurzbefund.without(log), expected)


class MergeTests(unittest.TestCase):
    def test_the_verdict_puts_the_groups_together(self):
        with tempfile.TemporaryDirectory() as folder:
            dirs = []
            for name, log in (("UI device", "ui-terminate-47733734432.txt"), ("UI large library", "ui-large-library-47968584243.txt")):
                d = os.path.join(folder, name.replace(" ", "-"))
                with contextlib.redirect_stdout(io.StringIO()):
                    kurzbefund.main(["job", "--title", name, "--log", fixture(log), "--status", "failure", "--out", d])
                dirs.append(d)
            dirs.append(os.path.join(folder, "missing"))
            merged, lines = kurzbefund.merge("UI verdict (full)", dirs)
        self.assertEqual(lines[0], "### Kurzbefund: UI verdict (full) (2 red jobs)")
        self.assertIn("#### Kurzbefund: UI device (test red)", lines)
        self.assertIn("#### Kurzbefund: UI large library (test red)", lines)
        self.assertTrue(any(l.startswith("- First error: ") for l in lines))
        self.assertFalse(any(l.startswith("```") for l in lines))
        self.assertLessEqual(len(lines), kurzbefund.MAX_LINES)
        self.assertEqual(len(merged["parts"]), 2)

    def test_no_group_kurzbefund(self):
        _, lines = kurzbefund.merge("UI verdict (full)", [])
        self.assertEqual(lines[1], "- No Kurzbefund of a group was found (the groups were green, or their step did not run).")

    def write_part(self, folder: str, title: str, log: str, attempt: str = "1") -> str:
        out = os.path.join(folder, title.replace(" ", "-"))
        with contextlib.redirect_stdout(io.StringIO()), mock.patch.dict(os.environ, {"GITHUB_RUN_ATTEMPT": attempt}):
            kurzbefund.main(["job", "--title", title, "--log", fixture(log), "--status", "failure", "--out", out])
        return out

    def test_a_red_testflight_run_with_its_real_job_list(self):
        # Second review M2: TestFlight run 47446098124 (4.12.2026, daily build), red only in "Release build smoke test
        # (UI)", step "Run UI tests"; its 31 jobs as GitHub listed them. The job that merges ("Repeats and flaky tests")
        # is green and not among them; a Kurzbefund of a job that is green in the list is left out.
        jobs = fixture("jobs-testflight-47446098124.json")
        with tempfile.TemporaryDirectory() as folder:
            smoke = self.write_part(folder, "Release build smoke test (UI)", "ui-terminate-47733734432.txt")
            green = self.write_part(folder, "Core tests (Linux)", "core-linux-148122818685.txt")
            merged, lines = kurzbefund.merge("TestFlight run", [smoke, green], jobs)
            alone, without = kurzbefund.merge("TestFlight run", [], jobs)
        self.assertEqual(lines[0], "### Kurzbefund: TestFlight run (1 red job)")
        self.assertEqual([p["title"] for p in merged["parts"]], ["Release build smoke test (UI)"])
        self.assertEqual(merged["red_jobs"], ["Release build smoke test (UI)"])
        self.assertEqual(without[-1], "- Red without a Kurzbefund: Release build smoke test (UI) (Run UI tests (failure))")

    def test_with_the_job_list_only_red_jobs_count(self):
        # Run 48251522500: Core tests (Linux) red with its Kurzbefund; the core job on the Mac red without one (the
        # step did not exist yet); four groups cancelled. A Kurzbefund of a group that is green in the list is left
        # out (here: "UI build", green).
        jobs = fixture("jobs-48251522500.json")
        with tempfile.TemporaryDirectory() as folder:
            dirs = [self.write_part(folder, "Core tests (Linux)", "core-linux-148122818685.txt"),
                    self.write_part(folder, "UI build", "ui-build-139841167032.txt")]
            merged, lines = kurzbefund.merge("UI verdict (full)", dirs, jobs, json.dumps({"groups": {"outcome": "failure"}}))
        self.assertEqual(lines[0], "### Kurzbefund: UI verdict (full) (6 red jobs)")
        self.assertEqual(lines[1], "- Steps of this job not passed: groups (failure)")
        self.assertIn("#### Kurzbefund: Core tests (Linux) (test red)", lines)
        self.assertNotIn("#### Kurzbefund: UI build (build red)", lines)
        self.assertEqual([p["title"] for p in merged["parts"]], ["Core tests (Linux)"])
        self.assertIn("- Steps not passed: Build and test (failure)", lines)
        red = next(l for l in lines if l.startswith("- Red without a Kurzbefund: "))
        self.assertIn("Core and app tests hard (macOS) [core app bea434352361 tests 313a9e3f25d5] "
                      "(Core tests (macOS), hard limits (failure))", red)
        self.assertIn("UI device conditions [device app bea434352361 tests 2ab7da435884] (Run UI tests (cancelled))", red)
        self.assertEqual(len(merged["red_jobs"]), 6)
        # The excerpt is left out, only its first error line stays.
        self.assertFalse(any(l.startswith(("◇", "↳")) for l in lines))
        self.assertIn("- First error: ✘ Test theLargeAtlasIsTappedBetweenTheBars() recorded an issue at "
                      "UITestHelperSourceTests.swift:251:9: Expectation failed: step.contains(\"visibleMiddle(of: atlas.frame\")", lines)
        self.assertLessEqual(len(lines), kurzbefund.MAX_LINES)

    def test_a_kurzbefund_of_an_earlier_attempt_says_so(self):
        listing = {"jobs": [{"name": "UI device conditions [device app a tests b]", "status": "completed",
                             "conclusion": "failure", "run_attempt": 2, "steps": []}]}
        with tempfile.TemporaryDirectory() as folder:
            jobs = os.path.join(folder, "jobs.json")
            with open(jobs, "w", encoding="utf-8") as out:
                json.dump(listing, out)
            part = self.write_part(folder, "UI device conditions", "ui-terminate-47733734432.txt", attempt="1")
            _, lines = kurzbefund.merge("UI verdict (full)", [part], jobs)
        self.assertIn("#### Kurzbefund: UI device conditions (Kurzbefund of attempt 1) (test red)", lines)
        self.assertFalse(any(l.startswith("- Red without a Kurzbefund") for l in lines))

    def test_an_unreadable_job_list_keeps_every_kurzbefund_and_says_so(self):
        with tempfile.TemporaryDirectory() as folder:
            part = self.write_part(folder, "UI build", "ui-build-139841167032.txt")
            _, lines = kurzbefund.merge("UI verdict (full)", [part], os.path.join(folder, "missing.json"))
        self.assertIn("#### Kurzbefund: UI build (build red)", lines)
        self.assertEqual(lines[-1], "- The run's job list was not readable: Kurzbefunde of jobs that are green by now may be among these.")

    def test_a_title_names_its_job(self):
        self.assertTrue(kurzbefund.belongs("UI build", "UI build"))
        self.assertTrue(kurzbefund.belongs("UI build", "ui / UI build"))
        self.assertTrue(kurzbefund.belongs("UI device conditions", "UI device conditions [device app a tests b]"))
        self.assertFalse(kurzbefund.belongs("UI device", "UI device conditions [device app a tests b]"))
        self.assertFalse(kurzbefund.belongs("", "UI build"))


class WiringTests(unittest.TestCase):
    """Every test and build job of the build line ends with the step, as .github/actions/kurzbefund and the verdicts
    expect it (BAU-LISTE B2 #10). Left out: the upload job of testflight.yml (its secrets and logs stay in it) and the
    browser build of ci.yml (no test)."""

    STEP = "Upload Kurzbefund (only when red)"
    WIRED = {
        "ui.yml": {"core-linux-part": "ui-core-linux-${{ matrix.part }}", "core-macos": "ui-core-macos", "build": "ui-build",
                   "ui": "ui-${{ matrix.group }}${{ github.job == 'ui-replace' && '-replacement' || '' }}",
                   "ui-late": "ui-${{ matrix.group }}${{ github.job == 'ui-replace' && '-replacement' || '' }}",
                   "ui-replace": "ui-${{ matrix.group }}${{ github.job == 'ui-replace' && '-replacement' || '' }}",
                   # A186: what a Mac could not do itself, and the groups it tested (their results are read on Linux).
                   **{job: "ui-${{ github.job }}" for job in mac_keep.MACS},
                   "kept": "ui-${{ matrix.group }}${{ github.job == 'ui-replace' && '-replacement' || '' }}"},
        "ci.yml": {"core-linux-part": "ci-core-linux-${{ matrix.part }}", "ios": "ci-ios", "ios-release": "ci-ios"},
        "nightly.yml": {"core-linux": "nightly-linux", "macos": "nightly-macos", "speed": "nightly-speed",
                        "release-smoke": "release-smoke"},
        # The Linux job runs in two parts (BEFUNDE Z302, Z444): tsan-linux-engine and tsan-linux (all others), from its matrix.
        "sanitize.yml": {"linux": "${{ matrix.kurzbefund }}", "mac": "tsan-mac"},
        "ui-stress.yml": {"stress": "stress"},
        "testflight.yml": {"release-smoke": "release-smoke"},
        "mac-proof.yml": {"proof": "mac-proof", "ui-proof": "mac-proof-ui"},
    }
    # ui_evidence.py judges these jobs by their logs (results: red_in_log, reported_only): quiet.
    EVIDENCE = {("ui.yml", "ui"), ("ui.yml", "ui-late"), ("ui.yml", "ui-replace"), ("ui.yml", "kept"),
                ("ui-stress.yml", "stress")}
    LEFT_OUT = {("testflight.yml", "release"), ("testflight.yml", "release-again"), ("ci.yml", "simulator"),
                ("mac-proof.yml", "archive")}

    @staticmethod
    def jobs(workflow: str) -> dict:
        import yaml
        with open(os.path.join(os.path.dirname(__file__), "..", "..", "workflows", workflow), encoding="utf-8") as handle:
            return yaml.safe_load(handle)["jobs"]

    def test_each_job_has_the_step_as_the_action_expects_it(self):
        for workflow, wired in self.WIRED.items():
            jobs = self.jobs(workflow)
            for job_id, artifact in wired.items():
                with self.subTest(workflow=workflow, job=job_id):
                    steps = [s for s in jobs[job_id]["steps"] if s.get("name") == self.STEP]
                    self.assertEqual(len(steps), 1)
                    step = steps[0]
                    self.assertEqual(step["if"], "failure() || cancelled()")
                    self.assertIs(step["continue-on-error"], True)
                    self.assertLessEqual(step["timeout-minutes"], 3)
                    self.assertEqual(step["uses"], "./.github/actions/kurzbefund")
                    given = step["with"]
                    self.assertEqual(given["name"], artifact)
                    self.assertEqual(given["status"], "${{ job.status }}")
                    self.assertEqual(given["steps"], "${{ toJSON(steps) }}")
                    self.assertEqual(given.get("quiet") == "true", (workflow, job_id) in self.EVIDENCE)
                    # The verdict finds the job by this title (kurzbefund.belongs).
                    title = re.sub(r"\$\{\{ inputs\.release && '([^']+)' \|\| '([^']+)' \}\}",
                                   lambda found: found[1 if job_id == "ios-release" else 2], given["title"])
                    case = r"(starts|ends)With\(github\.job, '([^']+)'\) && '([^']+)' \|\| "
                    title = re.sub(rf"\$\{{\{{ ((?:{case})+)'([^']*)' \}}\}}",
                                   lambda found: next((words for how, part, words in re.findall(case, found[1])  # noqa: B023
                                                       if getattr(job_id, how + "with")(part)), found[5]), title)  # noqa: B023
                    self.assertTrue(kurzbefund.belongs(title, jobs[job_id]["name"]), (title, jobs[job_id]["name"]))
                    names = [s.get("name", "") for s in jobs[job_id]["steps"]]
                    # Before the result bundles, which may take up to 15 min of a red job's time.
                    if "Upload results" in names:
                        self.assertLess(names.index(self.STEP), names.index("Upload results"))

    def test_every_test_job_is_wired_or_left_out_on_purpose(self):
        runs_tests = re.compile(r"swift test|core_parts\.py test|xcodebuild (?:test|build-for-testing|archive)|ui_tests\.py run")
        for workflow in ("ui.yml", "ci.yml", "nightly.yml", "sanitize.yml", "ui-stress.yml", "testflight.yml", "mac-proof.yml"):
            for job_id, job in self.jobs(workflow).items():
                text = json.dumps(job.get("steps") or [])
                if runs_tests.search(text):
                    with self.subTest(workflow=workflow, job=job_id):
                        self.assertTrue(job_id in self.WIRED.get(workflow, {}) or (workflow, job_id) in self.LEFT_OUT)

    def test_the_artifact_names_differ_within_a_run(self):
        # A TestFlight run holds the jobs of ci.yml, ui.yml, ui-stress.yml and sanitize.yml too; the verdict's own is
        # "kurzbefund" (it downloads kurzbefund-*, so never its own).
        names = [artifact for wired in self.WIRED.values() for artifact in wired.values()]
        # ui-late and ui-replace share the group's expression; ci.yml runs either ios or, for a build, ios-release; the
        # Release smoke test has the same steps in testflight.yml and, at night, in nightly.yml (A184). The Macs of a run
        # that keeps them share theirs, by the job's id; its groups (kept) run in no job ui (A186).
        self.assertEqual(len(set(names)), len(names) - (len(mac_keep.MACS) - 1) - 4 - 1)
        # The Thread Sanitizer's parts on Linux: each its own name, none of them another job's.
        parts = [entry["kurzbefund"] for entry in self.jobs("sanitize.yml")["linux"]["strategy"]["matrix"]["include"]]
        self.assertEqual(sorted(parts), ["tsan-linux", "tsan-linux-engine"])
        self.assertFalse(set(parts) & set(names))

    def test_a_testflight_run_says_why_it_is_red(self):
        # Second review M2 (9.12.2026): in TestFlight the verdicts of ui.yml and ui-stress.yml are skipped (release) and
        # the groups and the stress pass are quiet, so "Repeats and flaky tests" (Linux, after the UI flow, the stress
        # pass and the Release smoke test) puts the run's red jobs together, outside the upload chain.
        jobs = self.jobs("testflight.yml")
        flaky = jobs["flaky"]
        steps = {s.get("name"): s for s in flaky["steps"]}
        download = steps["Download the Kurzbefunde of the run (only when red)"]
        merge = steps["Upload Kurzbefund of the run (only when red)"]
        upload = steps["Upload the Kurzbefund of the run as an artifact (only when red)"]
        for step in (download, merge, upload):
            self.assertEqual(step["if"], "${{ !cancelled() && contains(needs.*.result, 'failure') }}")
            self.assertIs(step["continue-on-error"], True)
            self.assertLessEqual(step["timeout-minutes"], 3)
        self.assertEqual(download["with"]["pattern"], "kurzbefund-*")
        self.assertIn('kurzbefund.py merge --title "TestFlight run" --jobs kurzbefunde/jobs.json', merge["run"])
        self.assertIn("GH_TOKEN", merge["env"])
        self.assertEqual(upload["with"]["name"], "kurzbefund")
        self.assertEqual(flaky["permissions"]["actions"], "read")
        self.assertEqual(set(flaky["needs"]), {"ui", "ui-fast", "stress", "release-smoke"})
        # A job that runs out of time would make an uploaded run red: the steps' limits and about 3 minutes for the
        # others fit in the job's.
        self.assertLessEqual(sum(s.get("timeout-minutes", 0) for s in flaky["steps"]) + 3, flaky["timeout-minutes"])
        self.assertFalse([job_id for job_id, job in jobs.items() if "flaky" in (job.get("needs") or [])])  # nothing waits
        for workflow in ("ui.yml", "ui-stress.yml"):  # so the name "kurzbefund" is free in a TestFlight run
            self.assertIn("!inputs.release", self.jobs(workflow)["verdict"]["if"])

    def test_the_verdicts_put_the_red_jobs_together(self):
        for workflow, title in (("ui.yml", "UI verdict"), ("ui-stress.yml", "UI stress verdict")):
            with self.subTest(workflow=workflow):
                verdict = self.jobs(workflow)["verdict"]
                steps = {s.get("name"): s for s in verdict["steps"]}
                download = steps["Download the Kurzbefunde of the run (only when red)" if workflow == "ui.yml"
                                 else "Download the Kurzbefund of the stress pass (only when red)"]
                merge = steps["Upload Kurzbefund of the run (only when red)"]
                upload = steps["Upload the Kurzbefund of the run as an artifact (only when red)"]
                for step in (download, merge, upload):
                    self.assertEqual(step["if"], "failure()")
                    self.assertIs(step["continue-on-error"], True)
                self.assertEqual(download["with"]["pattern"], "kurzbefund-*")
                self.assertIn(f'kurzbefund.py merge --title "{title}" --jobs kurzbefunde/jobs.json', merge["run"])
                self.assertEqual(upload["with"]["name"], "kurzbefund")
                self.assertIn("actions: read", json.dumps(verdict["permissions"]).replace('"', "").replace("{", "").replace("}", ""))
                # After every step that judges: the steps before them are the verdict's own.
                names = [s.get("name") for s in verdict["steps"]]
                self.assertEqual(names[-3:], [download["name"], merge["name"], upload["name"]])


if __name__ == "__main__":
    unittest.main()
