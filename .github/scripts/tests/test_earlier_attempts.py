"""Unit tests for .github/scripts/earlier_attempts.py (job lists as the GitHub API gives them).

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import contextlib
import io
import json
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import earlier_attempts  # noqa: E402


def job(name, conclusion, failed=(), cancelled=(), skipped=(), start="2026-11-17T10:00:00Z", end="2026-11-17T11:00:00Z"):
    steps = [{"name": "Set up job", "conclusion": "success"}]
    steps += [{"name": s, "conclusion": "failure"} for s in failed]
    steps += [{"name": s, "conclusion": "cancelled"} for s in cancelled]
    steps += [{"name": s, "conclusion": "skipped"} for s in skipped]
    return {"name": name, "conclusion": conclusion, "started_at": start, "completed_at": end, "steps": steps}


GREEN = job("Tests / App rules and strings", "success")
# ui.yml, plan job (A100; a re-run keeps its run's workflow and scripts, so the name before E30-32 needs no entry)
QUEUE = "Mac queue (earlier full runs first)"
# The run whose earlier attempts MainTests reads (GITHUB_RUN_ID there).
RUN = 46803029597
FIXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures")


def answer(*jobs, attempt=1):
    """`jobs` as GitHub lists them for one attempt of RUN (valid_answer): with ids, run, attempt, status and runner (a
    job without steps had none)."""
    listed = [dict({"id": attempt * 100 + number, "run_id": RUN, "run_attempt": attempt, "status": "completed",
                    "runner_id": 1000006600 + number if j.get("steps") else 0}, **j) for number, j in enumerate(jobs)]
    return {"total_count": len(listed), "jobs": listed}


def real(name, run, attempt):
    """A real answer of GitHub (fixtures/earlier, fixtures/z28): the jobs of `attempt` of `run`."""
    with open(os.path.join(FIXTURES, name), encoding="utf-8") as f:
        return json.load(f)["answers"][f"actions/runs/{run}/attempts/{attempt}/jobs"]


class FailureTests(unittest.TestCase):
    def test_a_simulator_that_did_not_boot_may_be_re_run(self):
        rows = earlier_attempts.earlier_failures(
            [(1, {"jobs": [GREEN, job("UI flow / UI device conditions", "failure", ["Wait for the simulator"])]})])
        self.assertEqual(len(rows), 1)
        self.assertTrue(rows[0]["machinery"])
        lines, markdown, blocked = earlier_attempts.report(rows, 2)
        self.assertFalse(blocked)
        self.assertTrue(lines[0].startswith("::warning title=Re-run after attempt 1::UI flow / UI device conditions"))
        self.assertIn("machinery: re-run allowed", markdown)

    def test_a_group_that_waited_for_a_red_build_may_be_re_run_but_the_build_blocks(self):
        # BAU-LISTE B3 (2.12.2026): a group boots while the UI build runs and stops red in "Wait for the UI build" when the
        # build ends red: no test ran there. The build's own red step still blocks the upload.
        group = job("UI flow / UI device conditions", "failure", ["Wait for the UI build"])
        waiter = job("UI flow / UI build has a Mac", "success")
        rows = earlier_attempts.earlier_failures([(1, {"jobs": [GREEN, waiter, group]})])
        self.assertEqual([row["machinery"] for row in rows], [True])
        self.assertFalse(earlier_attempts.report(rows, 2)[2])
        build = job("UI flow / UI build", "failure", ["Build for testing"])
        rows = earlier_attempts.earlier_failures([(1, {"jobs": [GREEN, waiter, group, build]})])
        self.assertTrue(earlier_attempts.report(rows, 2)[2])

    def test_a_red_test_or_build_blocks(self):
        for step in ("Run UI tests", "Stress run", "Build and test app", "Core tests (macOS)", "Build and test",
                     "Load test (20,000 and 100,000 photos, time and memory limits)", "Navigation rule",
                     "Build for testing", "Archive (unsigned; signed for the App Store during export)"):
            with self.subTest(step=step):
                rows = earlier_attempts.earlier_failures([(1, {"jobs": [job("Some job", "failure", [step])]})])
                lines, markdown, blocked = earlier_attempts.report(rows, 2)
                self.assertTrue(blocked)
                self.assertTrue(lines[0].startswith("::error title=Red in attempt 1::Some job: failure in " + step))
                self.assertIn("**Not uploaded**", markdown)

    def test_machinery_steps(self):
        for step in ("Set up job", "Initialize containers", "Boot simulator (in the background)",
                     "Wait for the simulator", "Fresh simulator (erased and booted)", "Download build products", "Unpack build products",
                     "Install XcodeGen", "Select pinned Xcode", "Upload to TestFlight", "Upload results", "Post Run actions/checkout@abc",
                     "Run actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1", "Earlier attempts of this run",
                     "Plan the UI groups", "UI groups green for this app and test code",
                     "Key of this pass and whether it runs", "Stress pass green for this app and test code",
                     "Keep the retry record for the run summary", "Wait before the second try of the retry record",
                     "Keep the retry record for the run summary (second try)",
                     QUEUE, "Wait until the UI build has a Mac", "Wait for the UI build"):
            with self.subTest(step=step):
                self.assertTrue(earlier_attempts.is_machinery(step))
        for step in ("Run UI tests", "Build for testing", "Generate Xcode project", "Job summary"):
            with self.subTest(step=step):
                self.assertFalse(earlier_attempts.is_machinery(step))

    def test_a_cancelled_or_unfinished_step_counts_like_a_failed_one(self):
        flow = "UI flow / UI full flow and video"
        cases = {
            # A timeout (the job fails) or a cancel stops the running test: it did not pass.
            "timeout in a test": (job(flow, "failure", cancelled=["Run UI tests"]), ["Run UI tests"], False),
            "cancel in a test": (job(flow, "cancelled", cancelled=["Run UI tests"]), ["Run UI tests"], False),
            # A cancel while the simulator boots; the steps after it never ran ("skipped").
            "cancel in the boot": (job(flow, "cancelled", cancelled=["Wait for the simulator"], skipped=["Run UI tests"]),
                                   ["Wait for the simulator"], True),
            # A runner lost in the middle of a test leaves the step started and unfinished; a
            # step that never started is not counted.
            "runner lost in a test": ({"name": flow, "conclusion": "failure", "steps": [
                {"name": "Set up job", "conclusion": "success", "started_at": "2026-11-17T10:00:00Z"},
                {"name": "Run UI tests", "conclusion": None, "started_at": "2026-11-17T10:05:00Z"},
                {"name": "Upload results", "conclusion": None, "started_at": None}]}, ["Run UI tests"], False),
            # A100 (second review of step 2, M1): the plan job of TestFlight's UI flow waits up to
            # 90 min for its turn; a runner lost or a cancel there tested nothing, a re-run is right.
            # Its Linux check after the queue is no machinery: a red there stays red.
            "runner lost in the Mac queue": ({"name": "UI flow / UI plan (which groups run)", "conclusion": "failure", "steps": [
                {"name": "Set up job", "conclusion": "success", "started_at": "2026-12-02T04:20:01Z"},
                {"name": "Plan the UI groups", "conclusion": "success", "started_at": "2026-12-02T04:20:10Z"},
                {"name": QUEUE, "conclusion": None, "started_at": "2026-12-02T04:21:30Z"}]}, [QUEUE], True),
            "cancel in the Mac queue": (job("UI flow / UI plan (which groups run)", "cancelled", cancelled=[QUEUE]), [QUEUE], True),
            "red Linux check after the queue": (job("UI flow / UI plan (which groups run)", "failure",
                                                    ["Linux checks of this commit again (after the Mac queue)"]),
                                                ["Linux checks of this commit again (after the Mac queue)"], False),
        }
        for case, (answer, steps, machinery) in cases.items():
            with self.subTest(case=case):
                rows = earlier_attempts.earlier_failures([(1, {"jobs": [answer]})])
                self.assertEqual(rows[0]["steps"], steps)
                self.assertEqual(rows[0]["machinery"], machinery)

    def test_a_cancelled_ci_run_as_the_api_gives_it(self):
        # CI 43763857204 (cancelled by a newer push): a Linux job stopped in "Initialize
        # containers" (the rest "skipped"), one stopped in its check, a Mac job that never
        # started (no steps at all).
        rows = earlier_attempts.earlier_failures([(1, {"jobs": [
            job("Core tests (Linux)", "cancelled", cancelled=["Initialize containers"],
                skipped=["Run actions/checkout@v5", "Install SQLite headers", "Build and test"]),
            job("App name check", "cancelled",
                cancelled=["Run python3 .github/scripts/name_check.py docs/launch/name-candidates.txt"]),
            {"name": "iOS build and tests (macOS)", "conclusion": "cancelled", "started_at": "2026-11-15T21:28:18Z",
             "completed_at": "2026-11-15T21:28:28Z"},
        ]})])
        self.assertEqual([(r["job"], r["steps"], r["machinery"]) for r in rows], [
            ("Core tests (Linux)", ["Initialize containers"], True),
            ("App name check", ["Run python3 .github/scripts/name_check.py docs/launch/name-candidates.txt"], False),
            ("iOS build and tests (macOS)", [], True),
        ])

    def test_a_job_without_a_failed_step_is_the_runner(self):
        rows = earlier_attempts.earlier_failures([(1, {"jobs": [job("Stress pass / UI stress 10000 photos", "failure")]})])
        self.assertTrue(rows[0]["machinery"])
        self.assertIn("(no failed step)", earlier_attempts.report(rows, 2)[0][0])

    def test_a_carried_over_failure_is_counted_once_and_each_job_is_one_row(self):
        device = job("UI flow / UI device conditions", "failure", ["Wait for the simulator"])
        stress_1 = job("Stress pass / UI stress 10000 photos", "failure", ["Boot simulator (in the background)"])
        stress_2 = job("Stress pass / UI stress 10000 photos", "failure", ["Wait for the simulator"],
                       start="2026-11-17T12:00:00Z", end="2026-11-17T12:10:00Z")
        # Attempt 2 re-ran only the stress pass; the device group's failure was carried over unchanged.
        rows = earlier_attempts.earlier_failures([(1, {"jobs": [device, stress_1]}),
                                                  (2, {"jobs": [dict(device), stress_2]})])
        self.assertEqual([r["job"] for r in rows], ["UI flow / UI device conditions", "Stress pass / UI stress 10000 photos"])
        self.assertEqual(rows[0]["attempts"], [1])
        self.assertEqual(rows[1]["attempts"], [1, 2])
        self.assertEqual(rows[1]["steps"], ["Boot simulator (in the background)", "Wait for the simulator"])
        self.assertEqual(earlier_attempts.one_line(rows),
                         "earlier attempts: UI flow / UI device conditions (attempt 1: Wait for the simulator); "
                         "Stress pass / UI stress 10000 photos (attempt 1, 2: Boot simulator (in the background), "
                         "Wait for the simulator)")
        # The runner would end the title at the comma of "1, 2".
        self.assertTrue(earlier_attempts.report(rows, 3)[0][1].startswith(
            "::warning title=Re-run after attempt 1%2C 2::Stress pass / UI stress 10000 photos: failure/failure in "
            "Boot simulator (in the background), Wait for the simulator; machinery"))

    def test_workflow_commands_are_escaped(self):
        self.assertEqual(earlier_attempts.command("error", "a, b: c", "50% done\nnext"),
                         "::error title=a%2C b%3A c::50%25 done%0Anext")

    def test_a_red_archive_always_blocks(self):
        # The emergency "force" listed this and uploaded anyway; it is gone (the owner's decision
        # 17.11., G5-02/G6-02): no mode of this check lets a failure outside the machinery through.
        rows = earlier_attempts.earlier_failures(
            [(1, {"jobs": [job("Archive and upload to TestFlight", "failure", ["Archive of the tested commit"])]})])
        lines, markdown, blocked = earlier_attempts.report(rows, 2)
        self.assertTrue(blocked)
        self.assertTrue(lines[0].startswith("::error title=Red in attempt 1::"))
        self.assertIn("**Not uploaded**", markdown)
        self.assertNotIn("FORCED", markdown + "".join(lines))

    def test_nothing_failed_before(self):
        rows = earlier_attempts.earlier_failures([(1, {"jobs": [GREEN]})])
        self.assertEqual(rows, [])
        self.assertEqual(earlier_attempts.one_line(rows), "earlier attempts: no failed job")
        self.assertIn("No job failed in attempts 1 to 1.", earlier_attempts.report(rows, 2)[1])


class MainTests(unittest.TestCase):
    run_id = RUN

    def run_main(self, answers, attempt, *extra):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        paths = []
        for number, answer in enumerate(answers, start=1):
            path = os.path.join(folder.name, f"jobs-{number}.json")
            with open(path, "w", encoding="utf-8") as f:
                f.write(answer if isinstance(answer, str) else json.dumps(answer))
            paths.append(path)
        summary, output = os.path.join(folder.name, "summary.md"), os.path.join(folder.name, "output.txt")
        saved = {k: os.environ.get(k) for k in ("GITHUB_STEP_SUMMARY", "GITHUB_OUTPUT", "GITHUB_RUN_ID")}
        os.environ.update(GITHUB_STEP_SUMMARY=summary, GITHUB_OUTPUT=output, GITHUB_RUN_ID=str(self.run_id))
        try:
            with contextlib.redirect_stdout(io.StringIO()) as log:
                code = earlier_attempts.main(["--attempt", str(attempt), *extra, *paths])
        finally:
            for k, v in saved.items():
                if v is None:
                    os.environ.pop(k, None)
                else:
                    os.environ[k] = v
        return code, log.getvalue(), self.read(summary), self.read(output)

    @staticmethod
    def read(path):
        if not os.path.exists(path):
            return ""
        with open(path, encoding="utf-8") as f:
            return f.read()

    def test_blocks_on_a_red_test_and_writes_the_tag_line(self):
        code, log, summary, output = self.run_main(
            [answer(job("Tests / iOS build and tests (macOS)", "failure", ["Build and test app"]))], 2)
        self.assertEqual(code, 1)
        self.assertIn("::error title=Red in attempt 1::", log)
        self.assertIn("| Tests / iOS build and tests (macOS) | 1 | failure | Build and test app |", summary)
        self.assertEqual(output, "text=earlier attempts: Tests / iOS build and tests (macOS) (attempt 1: Build and test app)\n")

    def test_passes_after_machinery_only(self):
        code, log, summary, output = self.run_main(
            [answer(job("Archive and upload to TestFlight", "failure", ["Upload to TestFlight"]))], 2)
        self.assertEqual(code, 0)
        self.assertIn("::warning title=Re-run after attempt 1::", log)

    def test_job_filter_reads_only_the_named_job(self):
        # ui.yml's verdict (27.11.): a red app test in core-macos blocks, a red UI group of an
        # earlier attempt does not (ui_evidence.py keeps that record by fingerprint).
        name = "Core and app tests hard (macOS)"
        red_core = [answer(job(name, "failure", ["Build and test app"]), job("UI device", "failure", ["Run UI tests"]))]
        self.assertEqual(self.run_main(red_core, 2, "--job", name)[0], 1)
        red_group = [answer(job(name, "success"), job("UI device", "failure", ["Run UI tests"]))]
        code, log, _, _ = self.run_main(red_group, 2, "--job", name)
        self.assertEqual(code, 0)
        self.assertNotIn("UI device", log)
        machinery = [answer(job(name, "failure", ["Fresh simulator (erased and booted)"]))]
        self.assertEqual(self.run_main(machinery, 2, "--job", name)[0], 0)
        # A partial answer still fails closed, before the filter.
        partial = [dict(answer(job(name, "success")), total_count=120)]
        self.assertEqual(self.run_main(partial, 2, "--job", name)[0], 1)

    def test_there_is_no_forced_mode(self):
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit) as stop:
            self.run_main([answer(job("Tests / iOS build and tests (macOS)", "failure", ["Build and test app"]))],
                          2, "--forced")
        self.assertEqual(stop.exception.code, 2)

    def test_fails_closed_when_an_attempt_is_missing_or_unreadable(self):
        self.assertEqual(self.run_main([answer()], 3)[0], 1)
        for listed in ("not json", {"message": "Not Found"}, [], dict(answer(GREEN), total_count=120)):
            with self.subTest(answer=listed):
                code, log, _, output = self.run_main([listed], 2)
                self.assertEqual(code, 1)
                self.assertIn("the jobs of attempt 1 are not readable", log)
                self.assertEqual(output, "")
        self.assertEqual(self.run_main([answer(GREEN)], 2)[0], 0)


class ValidAnswerTests(unittest.TestCase):
    """valid_answer (A103, reviewer A, B-R3-01, 2.12.2026): an answer that is not the whole job list of its attempt is not
    readable, so the upload stops (fails closed). Rule Z26: GitHub's real answers pass and give what they gave before
    (fixtures/earlier: the only TestFlight run with re-runs, Build 53, a UI run cancelled by hand; fixtures/z28: groups
    and the UI build without a Mac); the same answers cut short or changed are not readable."""

    REAL = (("earlier/testflight-44202320389.json", 44202320389, (1, 2, 3)),
            ("earlier/testflight-46803029597.json", 46803029597, (1,)),
            ("earlier/ui-46472044986.json", 46472044986, (1,)),
            ("z28/pr74-three-groups-no-mac-46866312711-1.json", 46866312711, (1,)),
            ("z28/pr75-build-no-mac-46848285102-1.json", 46848285102, (1,)),
            ("z28/pr79-healthy-46889634897-1.json", 46889634897, (1,)))

    def test_real_answers_are_whole(self):
        for name, run, attempts in self.REAL:
            for attempt in attempts:
                with self.subTest(run=run, attempt=attempt):
                    self.assertEqual(earlier_attempts.valid_answer(real(name, run, attempt), attempt, run), "")

    run_main, read = MainTests.run_main, staticmethod(MainTests.read)

    def main_of(self, run, answers, attempt, *extra):
        self.run_id = run
        return self.run_main(answers, attempt, *extra)

    def test_real_answers_give_what_they_gave(self):
        tf = [real("earlier/testflight-44202320389.json", 44202320389, n) for n in (1, 2, 3)]
        # Attempt 2 broke off in its upload to App Store Connect: machinery, so attempts 3 and 4 may upload.
        for attempt in (3, 4):
            code, log, _, _ = self.main_of(44202320389, tf[:attempt - 1], attempt)
            self.assertEqual(code, 0, log)
            self.assertIn("::warning title=Re-run after attempt 2::Upload to TestFlight: failure in Upload to TestFlight", log)
        # Build 53 as an earlier attempt: its red UI test blocks a re-run (also one reported only, docs/TESTFLIGHT.md).
        code, log, _, _ = self.main_of(46803029597, [real("earlier/testflight-46803029597.json", 46803029597, 1)], 2)
        self.assertEqual(code, 1)
        self.assertIn("::error title=Red in attempt 1::UI flow / UI full flow, video, atlas and library [flow-full app "
                      "9ea256c463da tests 6a4d04085ab1]: failure in Run UI tests.", log)
        # Groups or the UI build without a Mac (runner_id 0, no steps), and the verdict red because of them: machinery,
        # also for ui.yml's check of core-macos alone.
        for name, run, _ in self.REAL[3:5]:
            listed = real(name, run, 1)
            core = next(j["name"] for j in listed["jobs"] if j["name"].startswith("Core and app tests hard (macOS)"))
            for extra in ((), ("--job", core)):
                with self.subTest(run=run, extra=extra):
                    self.assertEqual(self.main_of(run, [listed], 2, *extra)[0], 0)
        # Cancelled by hand: a test step cut off did not pass; the jobs without a runner (0 or null) are machinery.
        cancelled = real("earlier/ui-46472044986.json", 46472044986, 1)
        code, log, _, _ = self.main_of(46472044986, [cancelled], 2)
        self.assertEqual(code, 1)
        self.assertIn("::error title=Red in attempt 1::UI other flows, purchase and search", log)
        self.assertEqual(log.count("::warning title=Re-run after attempt 1::"), 6)

    def test_the_red_linux_core_tests_of_a_real_run_block_on_their_own(self):
        # A176 (22.12.2026): ui.yml's verdict asks for "Core tests (Linux)" by name; run 48251522500 had it red.
        listed = real("earlier/ui-48251522500.json", 48251522500, 1)
        self.assertEqual(earlier_attempts.valid_answer(listed, 1, 48251522500), "")
        code, log, _, _ = self.main_of(48251522500, [listed], 2, "--job", "Core tests (Linux)")
        self.assertEqual(code, 1)
        self.assertEqual(log.count("::error title=Red in attempt 1::"), 1)
        self.assertIn("::error title=Red in attempt 1::Core tests (Linux)", log)

    def test_an_answer_cut_short_or_changed_is_not_readable(self):
        listed = real("earlier/testflight-46803029597.json", 46803029597, 1)
        jobs = listed["jobs"]
        red = next(i for i, j in enumerate(jobs) if j["conclusion"] == "failure")
        no_mac = dict(jobs[red], steps=[], runner_id=0, runner_name="")

        def changed(index, **fields):
            return dict(listed, jobs=[dict(j, **fields) if i == index else j for i, j in enumerate(jobs)])
        cases = {
            "no total_count": {"jobs": jobs},
            "total_count as text": dict(listed, total_count=str(len(jobs))),
            "total_count true for one job": {"total_count": True, "jobs": jobs[:1]},
            "a job left out": dict(listed, jobs=jobs[:-1]),
            "a job id twice": dict(listed, jobs=jobs[:-1] + [dict(jobs[-1], id=jobs[0]["id"])]),
            "a job without its id": changed(0, id=None),
            "a job still running": changed(0, status="in_progress"),
            "a job of another attempt": changed(0, run_attempt=2),
            "a job of another run": changed(0, run_id=46803029598),
            "a red job without its step list": dict(listed, jobs=[{k: v for k, v in j.items() if k != "steps"}
                                                                   if i == red else j for i, j in enumerate(jobs)]),
            "a red job with a runner and no steps": changed(red, steps=[]),
            "a red job without steps, its runner not given": dict(listed, jobs=[{k: v for k, v in no_mac.items()
                                                                                 if k != "runner_id"} if i == red else j
                                                                                for i, j in enumerate(jobs)]),
        }
        self.assertEqual(earlier_attempts.valid_answer(changed(red, steps=[], runner_id=0), 1, 46803029597), "")
        self.assertEqual(earlier_attempts.valid_answer(changed(red, steps=[], runner_id=None), 1, 46803029597), "")
        for case, wrong in cases.items():
            with self.subTest(case):
                self.assertNotEqual(earlier_attempts.valid_answer(wrong, 1, 46803029597), "")
                code, log, _, output = self.main_of(46803029597, [wrong], 2)
                self.assertEqual(code, 1)
                self.assertIn("the jobs of attempt 1 are not readable", log)
                self.assertEqual(output, "")
        # Without GITHUB_RUN_ID (by hand) the run is not checked, the rest is.
        self.assertEqual(earlier_attempts.valid_answer(cases["a job of another run"], 1), "")
        self.assertNotEqual(earlier_attempts.valid_answer(cases["a job of another attempt"], 1), "")


if __name__ == "__main__":
    unittest.main()
