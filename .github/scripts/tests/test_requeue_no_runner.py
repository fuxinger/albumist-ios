"""Unit tests for .github/scripts/requeue_no_runner.py and .github/workflows/ui-requeue.yml: the
jobs GitHub gave no Mac are restarted, counted (BEFUNDE Z28, Fuchs 30.11.2026).

The fixtures (fixtures/requeue/*.json) are real answers of GitHub's REST API for this repository,
read on 30.11.2026 after the events; each file's "source" says when and which calls, and "what"
what happened. They are an excerpt: each answer keeps only the fields the guard reads.
  - the run (GET actions/runs/{id}/attempts/{n}, as the guard sees it right after that attempt):
    id, path, workflow_id, run_number, run_attempt, event, status, conclusion, head_sha,
    head_branch, head_repository.full_name, repository.full_name, pull_requests (number,
    head.sha), created_at, updated_at. Missing: name, display_title, the URLs and node ids,
    actor, triggering_actor, head_commit, referenced_workflows, check_suite_id, run_started_at
    and the rest of the repository objects.
  - the jobs of the attempt: total_count; per job id, name, status, conclusion, runner_id; for
    the red jobs also started_at, completed_at, runner_name, labels and the steps (name, status,
    conclusion, started_at). Missing: the steps and times of the other jobs, the steps' number
    and completed_at, run_id, head_sha, workflow_name, runner_group, the URLs and node ids.
  - the annotations of the red jobs: annotation_level, title, message. Missing: path, the lines
    and columns, raw_details, blob_href.
  - the pull requests: number, state, draft, head (sha, ref, repo.full_name), base.ref. Missing:
    everything else (title, body, user, labels, ...).
  - the newest runs of the workflow (per_page=20, on the run's branch or on all): total_count;
    per run id, run_number, status, head_sha, created_at. Missing: everything else.
A derived case changes an answer on purpose; its test says what and why. The fixtures of
fixtures/z28 (2.12.2026, PR #74 and #75; ReplacementRequeueTests) are cut the same way, with the
times, runner and steps of every job (test_ui_replace.py).

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import contextlib
import copy
import datetime as dt
import glob
import io
import json
import os
import re
import sys
import tempfile
import unittest
import urllib.error
import urllib.request
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import earlier_attempts  # noqa: E402
import requeue_no_runner  # noqa: E402
import speed  # noqa: E402
import ui_evidence  # noqa: E402
import ui_groups  # noqa: E402
from test_workflows import dispatch_context, gh_expr, job_blocks, job_field, pr_context, strip_comment  # noqa: E402
from test_ui_replace import GREEN_79, LOST_74, PR74, PR75, PR79, Z28, job_by_id, replacement, watcher  # noqa: E402
from test_ui_replace import load as load_doc  # noqa: E402
import ui_replace  # noqa: E402

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")
FIXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "requeue")
REPO = "fuxinger/albumist-ios"  # the fixtures' repository (public)

A = "a-ui-contrast-no-mac-46487845723-1"
B = "b-ui-build-no-mac-46443587120-1"
C = "c-testflight-daily-46436899782-1"
CI = "ci-ios-no-mac-46463243590-1"
D = "d-ui-contrast-red-46456160253-1"
E_SUPERSEDED = "e-ui-superseded-46393323491-1"
E_CONCURRENCY = "e-ci-concurrency-46339676533-2"
E_BY_HAND = "e-ui-cancelled-by-hand-46472044986-1"
F = "f-ui-green-46375923230-1"
CONTRAST = "UI one accessibility audit of the main screens (small iPhone) [contrast app 45e4be1c4b1f tests 9570b617dd1b]"
PROOF = "g-mac-proof-no-mac-51125411496-4"  # 22.12.2026, E30-113
NIGHT = "h-ui-night-no-mac-50956806863-1"
REQUEUED = "GitHub gave these jobs no runner"
# PR #74's jobs (fixtures/z28): the three groups GitHub gave no Mac, and core-macos.
FF = "UI full flow, video, atlas and library [flow-full app c6f6ade6a6e7 tests d6d3c955aeb5]"
C74 = "UI one accessibility audit of the main screens (small iPhone) [contrast app c6f6ade6a6e7 tests 9facedcd6cb3]"
FO = "UI other flows, purchase and search [flow-other app c6f6ade6a6e7 tests ff45243fad37]"
CORE74 = "Core and app tests hard (macOS) [core app c6f6ade6a6e7 tests 3bc09ce4faa5]"


def read(path):
    with open(os.path.join(ROOT, path), encoding="utf-8") as f:
        return f.read()


def fixture(name, folder=FIXTURES):
    with open(os.path.join(folder, name + ".json"), encoding="utf-8") as f:
        return json.load(f)


class Api:
    """The GET answers of one fixture, as the guard's `call` (ui_evidence.api). A path the fixture
    does not hold raises ApiError, so a test also shows what the guard did not read. The run
    listing holds what GitHub listed when the run ended, when the guard runs: runs created later
    are left out, unless as_read (the listing as it was read, hours later)."""

    def __init__(self, name, as_read=False, folder=FIXTURES):
        self.answers = fixture(name, folder)["answers"]
        self.run = next(v for k, v in self.answers.items() if re.fullmatch(r"actions/runs/\d+", k))
        # The checks of its commit (since 29.12.2026, not in the fixtures): none is red.
        self.checks = f"commits/{self.run['head_sha']}/check-runs"
        self.answers.setdefault(self.checks, {"total_count": 0, "check_runs": []})
        if name == PROOF:
            # This run predates the Linux wait job. Model free places unless the test supplies a queue.
            self.answers["actions/runs"] = {"total_count": 0, "workflow_runs": []}
        self.as_read = as_read
        self.calls = []

    def __call__(self, path, **params):
        self.calls.append((path, params))
        if path not in self.answers:
            raise ui_evidence.ApiError(f"GitHub API: {path}: HTTP Error 404: Not Found")
        answer = copy.deepcopy(self.answers[path])
        if path.endswith("/runs") and not self.as_read and isinstance(answer.get("workflow_runs"), list):
            answer["workflow_runs"] = [r for r in answer["workflow_runs"] if r["created_at"] <= self.run["updated_at"]]
        return answer

    def paths(self):
        return [path for path, _ in self.calls]

    def jobs(self):
        return next(v for k, v in self.answers.items() if k.endswith("/jobs"))["jobs"]

    def job(self, name):
        return next(job for job in self.jobs() if job["name"] == name)


def decide(api, attempt=None):
    return requeue_no_runner.decide(api.run["id"], attempt or api.run["run_attempt"], api, REPO)


class RealRunTests(unittest.TestCase):
    """The runs of 30.11.2026, as GitHub answered."""

    def test_a_the_contrast_group_without_a_mac_is_restarted(self):
        # PR #53 at 7fa65648: the contrast group (ui-late) waited 19:32-19:47 UTC for a Mac; the
        # verdict is red because of it. Restarted by hand at 19:49 UTC then, it got a Mac at once.
        api = Api(A)
        self.assertEqual(decide(api), requeue_no_runner.Decision(True, "UI flow", REQUEUED, (CONTRAST,)))
        self.assertEqual(api.paths(), ["actions/runs/46487845723", "actions/runs/46487845723/attempts/1/jobs",
                                       "check-runs/142121823960/annotations", "check-runs/142131468496/annotations",
                                       "pulls/53", api.checks, "actions/workflows/417922234/runs"])
        self.assertEqual(api.calls[1][1], {"per_page": 100})
        self.assertEqual(api.calls[-1][1], {"per_page": 20, "branch": "claude/project-thread-h6mv71"})

    def test_b_ui_build_and_core_macos_without_a_mac_are_restarted(self):
        # Derived: PR #53's head as when the run ended (15:07 UTC). The fixture's pull request was
        # read at 20:11, after two more pushes (87828a0b at 15:56, 7fa65648 at 18:45).
        api = Api(B)
        api.answers["pulls/53"]["head"]["sha"] = api.run["head_sha"]
        self.assertEqual(decide(api), requeue_no_runner.Decision(
            True, "UI flow", REQUEUED, ("UI build", "Core and app tests hard (macOS)")))

    def test_b_with_the_job_that_waits_for_the_build_red_it_is_restarted_too(self):
        # Derived (BAU-LISTE B3, 2.12.2026): since then the groups need "UI build has a Mac" (wait_build.py started),
        # which ends red when its build got no runner; it ran its steps. It only waits, so it must not stop the restart
        # of the build (WATCHED); the restart runs it and the groups after it again.
        api = Api(B)
        api.answers["pulls/53"]["head"]["sha"] = api.run["head_sha"]
        build = api.job("UI build")
        api.jobs().append(dict(build, id=build["id"] + 1, name=requeue_no_runner.BUILD_STARTED, conclusion="failure",
                               runner_id=1000006999, runner_name="GitHub Actions 1000006999", labels=["ubuntu-24.04"],
                               steps=[{"name": "Set up job", "status": "completed", "conclusion": "success"},
                                      {"name": "Wait until the UI build has a Mac", "status": "completed",
                                       "conclusion": "failure"}]))
        # Its annotation is wait_build.py's error line (the run's own cancel note is on the build, not on it).
        api.answers[f"check-runs/{build['id'] + 1}/annotations"] = [
            {"annotation_level": "failure", "title": "UI build", "message": "UI build ended cancelled, no runner: no test "
             "ran here. The job \"UI build\" of this run says why; a build that got no runner is restarted with this job "
             "(ui-requeue.yml)."}]
        self.assertEqual(decide(api), requeue_no_runner.Decision(
            True, "UI flow", REQUEUED, ("UI build", "Core and app tests hard (macOS)")))

    def test_b_a_group_red_while_waiting_for_its_build_stops_the_restart(self):
        # Derived (second review B3, M1, a documented limit): after "Re-run failed jobs" by hand, "UI build has a Mac" is
        # carried over and the groups start beside their build; when that build then gets no runner, they end red in
        # their step "Wait for the UI build" (wait_build.py done) after their first steps ran. The guard does not tell
        # that step from a test: no automatic restart, a person re-runs (docs/TESTFLIGHT.md, B3). Rare: a build red with
        # a Mac, a re-run by hand, and then no runner for the build.
        api = Api(B)
        api.answers["pulls/53"]["head"]["sha"] = api.run["head_sha"]
        build = api.job("UI build")
        at = "2026-11-30T15:08:00Z"
        steps = [{"name": name, "status": "completed", "conclusion": "success", "started_at": at}
                 for name in ("Set up job", "Note when the job started", "Select pinned Xcode",
                              "Boot simulator (in the background)")]
        steps += [{"name": "Wait for the UI build", "status": "completed", "conclusion": "failure", "started_at": at}]
        api.jobs().append(dict(build, id=build["id"] + 2, conclusion="failure", runner_id=1000007001,
                               name="UI device conditions [device app c6f6ade6a6e7 tests 6f058671700b]",
                               runner_name="GitHub Actions 1000007001", labels=["xcode-27"], steps=steps))
        found = decide(api)
        self.assertFalse(found.requeue)
        self.assertIn("after its steps had started", found.reason)

    def test_b_as_read_hours_later_it_is_outdated(self):
        self.assertEqual(decide(Api(B)).reason, "pull request #53 is at 7fa65648 now, this run tested 8ce5c6a8: an outdated "
                                                "state is never restarted (ui-supersede.yml cancels such runs)")

    def test_ci_the_ios_job_without_a_mac_is_restarted(self):
        # PR #55: "iOS build and tests (macOS)" waited 16:43-17:12 UTC; the only red job, the run ends "failure".
        api = Api(CI)
        self.assertEqual(decide(api), requeue_no_runner.Decision(True, "CI", REQUEUED, ("iOS build and tests (macOS)",)))
        self.assertEqual(api.paths()[-3:], ["pulls/55", api.checks, "actions/workflows/417799180/runs"])
        self.assertEqual(api.calls[-1][1], {"per_page": 20, "branch": "claude/project-thread-24cm1r"})

    def test_c_the_daily_testflight_build_is_not_restarted(self):
        # The accessibility group waited 15:11-16:35 UTC for a Mac, but "Release build smoke test
        # (UI)" was cancelled in "Build for testing (Release)" (the job ended 14:24 UTC): "Re-run failed jobs" would
        # build it again, and its upload job would refuse the upload anyway (earlier_attempts.py:
        # a cancelled build step blocks).
        api = Api(C)
        self.assertEqual(decide(api), requeue_no_runner.Decision(
            False, "TestFlight", "job Release build smoke test (UI) is cancelled after its steps had started: a red test or "
                                 "build is never re-run until green"))
        self.assertEqual(api.paths(), ["actions/runs/46436899782", "actions/runs/46436899782/attempts/1/jobs"])

    def test_c_with_the_smoke_test_green_it_would_be_restarted(self):
        # Derived: the same run with "Release build smoke test (UI)" green. The lost job is the UI
        # flow's, called by testflight.yml; TestFlight's queue is one for all branches.
        api = Api(C)
        api.job("Release build smoke test (UI)")["conclusion"] = "success"
        lost = "UI flow / UI accessibility (small iPhone) [accessibility app 57820ccb7359 tests 06f73678da8f]"
        self.assertEqual(decide(api), requeue_no_runner.Decision(True, "TestFlight", REQUEUED, (lost,)))
        self.assertEqual(api.calls[-1], ("actions/workflows/418308114/runs", {"per_page": 20}))
        self.assertNotIn("pulls/", " ".join(api.paths()))

    def test_c_with_the_ui_gate_red_by_the_lost_job_it_is_restarted_too(self):
        # Since Build 53 (2.12.2026) testflight.yml runs its UI gate after a red UI flow too (--ui-red): the group without
        # a runner has no green of this run, so the gate is red. It only judges recorded results, so it does not stop the
        # restart (second review round 1, M1 a); a red test keeps its own group job red, which does.
        api = Api(C)
        api.job("Release build smoke test (UI)")["conclusion"] = "success"
        gate = api.job(requeue_no_runner.TESTFLIGHT_UI_GATE)
        api.answers[f"check-runs/{gate['id']}/annotations"] = [
            {"annotation_level": "failure", "title": "UI accessibility", "message": "its job in this run ended cancelled "
             "without a green result; with a red UI flow a green of another run does not stand in for it"}]
        gate.update(
            conclusion="failure", started_at="2026-11-30T16:36:00Z", completed_at="2026-11-30T16:37:00Z",
            steps=[{"name": "Set up job", "status": "completed", "conclusion": "success", "started_at": "2026-11-30T16:36:00Z"},
                   {"name": "UI groups green for this app and test code", "status": "completed", "conclusion": "failure",
                    "started_at": "2026-11-30T16:36:10Z"}])
        lost = "UI flow / UI accessibility (small iPhone) [accessibility app 57820ccb7359 tests 06f73678da8f]"
        self.assertEqual(decide(api), requeue_no_runner.Decision(True, "TestFlight", REQUEUED, (lost,)))
        # With a red test in another group the run is not restarted, gate or not.
        api = Api(C)
        api.job("Release build smoke test (UI)")["conclusion"] = "success"
        other = next(j for j in api.jobs() if j["name"].startswith("UI flow / ") and "[" in j["name"] and j["name"] != lost
                     and j["conclusion"] == "success")
        other.update(conclusion="failure", steps=[
            {"name": "Set up job", "status": "completed", "conclusion": "success", "started_at": "2026-11-30T15:20:00Z"},
            {"name": "Run UI tests", "status": "completed", "conclusion": "failure", "started_at": "2026-11-30T15:25:00Z"}])
        decision = decide(api)
        self.assertFalse(decision.requeue)
        self.assertIn(other["name"], decision.reason)

    # Z77: the real error annotations of TestFlight's UI gate in run 46916890340 (Build 55, job 143655135341, read on
    # 2.12.2026): GitHub's own note on the failed step, and contrast red for this app and its test code.
    GATE_55 = [{"annotation_level": "failure", "title": "", "message": "Process completed with exit code 1."},
               {"annotation_level": "failure", "title": "UI contrast", "message": "red for this app and this test code in "
                "https://github.com/fuxinger/albumist-ios/actions/runs/46916890340/job/143646550677. A red test is never "
                "re-run to green: fix it (the test or the app changes) and start a new run."}]
    LOST_C = "UI flow / UI accessibility (small iPhone) [accessibility app 57820ccb7359 tests 06f73678da8f]"
    S1 = ". With a red UI flow only a red that .github/ui-report-only.json covers may stand (Build 53, second review S1)."

    @staticmethod
    def gate_red(api, *errors):
        """Derived from run C: its UI gate ran (since Build 53 also after a red UI flow) and is red with GitHub's note
        and these errors (title, message) as ui_evidence.gate writes them."""
        gate = api.job(requeue_no_runner.TESTFLIGHT_UI_GATE)
        gate.update(conclusion="failure", steps=[
            {"name": "Set up job", "status": "completed", "conclusion": "success", "started_at": "2026-11-30T16:36:00Z"},
            {"name": "UI groups green for this app and test code", "status": "completed", "conclusion": "failure",
             "started_at": "2026-11-30T16:36:10Z"}])
        api.answers[f"check-runs/{gate['id']}/annotations"] = RealRunTests.GATE_55[:1] + [
            {"annotation_level": "failure", "title": title, "message": message} for title, message in errors]
        return api

    def test_c_z77_a_gate_red_only_for_the_jobs_without_a_mac_is_restarted(self):
        # Run C as GitHub answered (accessibility without a runner), the smoke test green: the gate names only that group.
        api = Api(C)
        api.job("Release build smoke test (UI)")["conclusion"] = "success"
        self.gate_red(api, ("UI accessibility", "its job in this run ended cancelled without a green result; with a red UI "
                            "flow a green of another run does not stand in for it (Build 53, second review S1)"))
        self.assertEqual(decide(api), requeue_no_runner.Decision(True, "TestFlight", REQUEUED, (self.LOST_C,)))
        # Derived: the UI build got no runner instead, its groups were skipped, "UI build has a Mac" is red. The gate
        # names the build, the job that waits for it and the groups without any result: all left so by the build.
        api = Api(C)
        api.job("Release build smoke test (UI)")["conclusion"] = "success"
        build = api.job("UI flow / UI build")
        build.update(conclusion="cancelled", runner_id=0, steps=[])
        api.answers[f"check-runs/{build['id']}/annotations"] = api.answers["check-runs/141948654836/annotations"]
        for job in api.jobs():
            if ui_evidence.JOB_NAME.search(job["name"]) and job["name"].startswith("UI flow / "):
                job.update(conclusion="skipped", steps=[])
        waits = f"UI flow / {requeue_no_runner.BUILD_STARTED}"
        api.jobs().append({"id": build["id"] + 1, "name": waits, "status": "completed", "conclusion": "failure",
                           "runner_id": 1000006999, "steps": [{"name": "Wait until the UI build has a Mac", "status": "completed",
                                                               "conclusion": "failure", "started_at": "2026-11-30T15:00:00Z"}]})
        api.answers[f"check-runs/{build['id'] + 1}/annotations"] = [
            {"annotation_level": "failure", "title": "UI build", "message": "UI build ended cancelled, no runner"}]
        self.gate_red(api, ("UI flow red", f"UI flow / UI build: cancelled in this run{self.S1}"),
                      ("UI flow red", f"{waits}: failure in this run{self.S1}"),
                      ("UI accessibility", "no green full result for this app and this test code"))
        self.assertEqual(decide(api), requeue_no_runner.Decision(True, "TestFlight", REQUEUED, ("UI flow / UI build",)))

    def test_c_z77_a_gate_red_for_another_reason_is_not_restarted(self):
        why = f"job {requeue_no_runner.TESTFLIGHT_UI_GATE} is red for more than the jobs without a runner ("
        # Run C (accessibility without a runner) with the gate's real errors of Build 55, as if that red of contrast
        # were older: after a restart the gate would be red again.
        api = Api(C)
        api.job("Release build smoke test (UI)")["conclusion"] = "success"
        self.gate_red(api)
        api.answers[f"check-runs/{api.job(requeue_no_runner.TESTFLIGHT_UI_GATE)['id']}/annotations"] = self.GATE_55
        decision = decide(api)
        self.assertFalse(decision.requeue)
        self.assertTrue(decision.reason.startswith(why + "UI contrast: red for this app and this test code in https://"),
                        decision.reason)
        # N2 (second review of Build 53, round 2): the big gate red for entries without the owner's release (its own
        # text); the Release smoke test got no runner, accessibility green. Until Z77 this took a Mac for 25-30 min.
        entry = {"test": "AlbumistFlowUITests/test1b_AtlasLibrarySearch", "finding": "Z38", "since": "2026-12-02"}
        with mock.patch.object(ui_evidence, "report_only_entries", return_value=[entry]):
            unreleased = ui_evidence.report_only_notes(testers=True)[1]
        self.assertEqual(len(unreleased), 1)
        # The same for an accepted hang (Z395), whose reason is free text and may start like an error of a lost job.
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "hang-gate.json")
            with open(path, "w", encoding="utf-8") as f:
                json.dump({"hangs": {"mode": "fail", "known": [{"stack": "x", "why": requeue_no_runner.GATE_NONE + "yet"}]},
                           "main_thread_checker": {"mode": "fail", "known": []}}, f)
            hangs = ui_evidence.hang_gate_notes(path)
        self.assertEqual(len(hangs), 1)
        api = Api(C)
        api.job(self.LOST_C)["conclusion"] = "success"
        smoke = api.job("Release build smoke test (UI)")
        smoke.update(steps=[], runner_id=0)
        api.answers[f"check-runs/{smoke['id']}/annotations"] = api.answers["check-runs/141948654836/annotations"]
        for title, note in (("UI report only before a build for testers", unreleased[0]),
                            ("UI hangs accepted before a build for testers", hangs[0])):
            self.gate_red(api, (title, note))
            decision = decide(api)
            self.assertFalse(decision.requeue)
            self.assertTrue(decision.reason.startswith(why + title + ": "), decision.reason)
        # No error of its own (it stopped before it judged), or an error that names no job without a runner: unclear.
        for errors in ((), (("UI flow red", f"UI flow: none of its jobs listed for run 46436899782{self.S1}"),),
                       (("UI contrast", "its job in this run ended cancelled without a green result"),)):
            with self.subTest(errors=errors):
                api = Api(C)
                api.job("Release build smoke test (UI)")["conclusion"] = "success"
                self.assertFalse(decide(self.gate_red(api, *errors)).requeue)

    def test_z77_the_gate_writes_the_errors_the_guard_reads(self):
        # check_gate reads ui_evidence.gate's texts and the names testflight.yml gives the flows: a change there must
        # change the guard too.
        source, testflight = read(".github/scripts/ui_evidence.py"), read(".github/workflows/testflight.yml")
        for text in (f'"error", "{requeue_no_runner.GATE_FLOW_RED}"', "{job['name']}: {ended} in this run",
                     "{ui_red}: the job of group {g}, which this gate", f"{requeue_no_runner.GATE_NO_RESULT}{{planned[",
                     f"{requeue_no_runner.GATE_NONE}{{mode}} result", "f\"UI {d['group']}\""):
            self.assertIn(text, source)
        for flow in requeue_no_runner.GATE_FLOWS:
            self.assertIn(f'red=(--ui-red "{flow[:-len(" / ")]}")', testflight)

    def test_d_a_red_contrast_test_is_never_restarted(self):
        # PR #53 at 87828a0b: contrast red in "Run UI tests" (Z27). Nothing after the job list is read.
        api = Api(D)
        decision = decide(api)
        self.assertFalse(decision.requeue)
        self.assertEqual(decision.reason, "job UI one accessibility audit of the main screens (small iPhone) [contrast app "
                                          "45e4be1c4b1f tests 8205bf12a900] is failure after its steps had started: a red "
                                          "test or build is never re-run until green")
        self.assertEqual(len(api.calls), 2)

    def test_e_runs_cancelled_as_a_whole_are_never_restarted(self):
        # By ui-supersede.yml after a newer push, by CI's concurrency, by hand: the run ends
        # "cancelled", also with jobs that waited for a Mac.
        for name in (E_SUPERSEDED, E_CONCURRENCY, E_BY_HAND):
            with self.subTest(run=name):
                api = Api(name)
                decision = decide(api)
                self.assertFalse(decision.requeue)
                self.assertEqual(decision.reason, "the run was cancelled as a whole (by hand, by concurrency or by ui-supersede.yml)")
                self.assertEqual(len(api.calls), 1)

    def test_e_the_cancel_shows_in_the_annotations_too(self):
        # Derived: the same runs as if they had ended "failure". CI's concurrency, attempt 2: the iOS
        # job without a step reads "Canceling since a higher priority waiting request ...". Attempt 1
        # was cancelled by hand while that job was in "Select pinned Xcode", machinery since E30-215: the annotation blocks. One
        # step later, in "Generate Xcode project", no machinery, that alone blocks (rule 2).
        whole = ("the run was cancelled as a whole (iOS build and tests (macOS): \"Canceling "
                 "since a higher priority waiting request for ci-refs/pull/48/merge exists\")")
        for step, reason in (("Select pinned Xcode", whole),
                             ("Generate Xcode project", "job iOS build and tests (macOS) is cancelled in attempt 1 in Generate Xcode "
                                                        "project: a red test or build is never re-run until green"),
                             (None, whole)):  # None: that job of attempt 1 ran no step
            with self.subTest(step=step):
                api = Api(E_CONCURRENCY)
                api.run["conclusion"] = "failure"
                first = api.answers["actions/runs/46339676533/attempts/1/jobs"]["jobs"]
                ios = next(job for job in first if job["name"] == "iOS build and tests (macOS)")
                stopped = next(s for s in ios["steps"] if s["conclusion"] == "cancelled")
                self.assertEqual(stopped["name"], "Select pinned Xcode")
                if step:
                    stopped["name"] = step
                else:
                    ios["steps"] = []
                self.assertEqual(decide(api, 2).reason, reason)
        # By hand and by ui-supersede.yml: a job of these runs had started its steps (that alone
        # blocks); the jobs that waited for a Mac read "The run was canceled by @...".
        for name, by in ((E_BY_HAND, "@fuxinger."), (E_SUPERSEDED, "@github-actions[bot].")):
            with self.subTest(run=name):
                api = Api(name)
                api.run["conclusion"] = "failure"
                self.assertIn("after its steps had started", decide(api).reason)
                waiting = [job for job in api.jobs() if requeue_no_runner.ran_a_step(job) is False]
                notes = {job["id"]: api.answers[f"check-runs/{job['id']}/annotations"] for job in waiting}
                watched = requeue_no_runner.WATCHED[".github/workflows/ui.yml"]
                lost, why = requeue_no_runner.lost_jobs(watched, waiting, notes)
                self.assertEqual(lost, ())
                self.assertTrue(why.startswith("the run was cancelled as a whole (") and why.endswith(f"The run was canceled by {by}\")"),
                                why)

    def test_f_a_green_run_is_left_alone(self):
        api = Api(F)
        self.assertEqual(decide(api), requeue_no_runner.Decision(False, "UI flow", "the run ended success: nothing to restart"))
        self.assertEqual(len(api.calls), 1)


class NightTests(unittest.TestCase):
    """The night run (nightly.yml) whose Mac jobs got no Mac (second check of package 4, 22.12.2026, M1)."""

    MAC = "Clean build, stress, load and app tests (macOS)"
    TSAN = "Thread Sanitizer / Thread Sanitizer, app unit tests (macOS)"
    NOTE = "The job was not acquired by Runner of type hosted even after multiple attempts"

    def decide(self, lost, red=()):
        """The guard's answer for a night whose jobs `lost` got no Mac and whose jobs `red` failed with one."""
        jobs = []
        for number, name in enumerate(("Stress and load tests (Linux)", self.MAC, self.TSAN, speed.JOB, speed.JUDGE), 1):
            # The judge runs also after a speed job without a Mac, and is red without its values.
            ended = "failure" if name in red or name == speed.JUDGE and speed.JOB in lost else "success"
            steps = [{"name": "Run", "status": "completed", "conclusion": ended, "number": 1, "started_at": "2026-12-23T01:05:00Z"}]
            jobs.append({"id": number, "name": name, "status": "completed", "conclusion": "cancelled" if name in lost else ended,
                         "runner_id": 0 if name in lost else 7, "run_attempt": 1, "steps": [] if name in lost else steps})
        run = {"id": 5, "path": ".github/workflows/nightly.yml", "run_attempt": 1, "status": "completed", "conclusion": "failure",
               "event": "workflow_dispatch", "head_repository": {"full_name": REPO}, "repository": {"full_name": REPO}, "run_number": 50,
               "workflow_id": 77, "head_branch": "main", "head_sha": "a" * 40}

        def call(path, **params):
            if path == "actions/runs/5":
                return copy.deepcopy(run)
            if path.endswith("/jobs"):
                return {"total_count": len(jobs), "jobs": copy.deepcopy(jobs)}
            if path.startswith("check-runs/"):
                name = jobs[int(path.split("/")[1]) - 1]["name"]
                return [{"annotation_level": "failure", "message": self.NOTE if name in lost else "Process completed with exit code 1."}]
            return {"total_count": 1, "workflow_runs": [copy.deepcopy(run)]}
        return requeue_no_runner.decide(5, 1, call, REPO)

    def test_every_job_without_a_mac_is_restarted(self):
        for lost in ((self.MAC,), (speed.JOB,), (self.MAC, speed.JOB), (self.MAC, self.TSAN, speed.JOB)):
            with self.subTest(lost=lost):
                self.assertEqual(self.decide(lost), requeue_no_runner.Decision(True, "Nightly", REQUEUED, lost))

    def test_a_red_job_of_the_night_blocks_the_restart(self):
        for red in (self.MAC, speed.JOB, self.TSAN):
            with self.subTest(red=red):
                lost = self.TSAN if red == self.MAC else self.MAC
                found = self.decide((lost,), (red,))
                self.assertFalse(found.requeue)
                self.assertIn("after its steps had started", found.reason)


class CorePartTests(unittest.TestCase):
    """A part of the core tests on Linux that got no runner (Z413, 23.12.2026): "Core tests (Linux)" is red for it after a step of
    its own, which must not keep the run from its restart. A red test still does."""

    PARTS = ("libraries", "engine", "map", "core")
    NOTE = [{"annotation_level": "failure", "message": NightTests.NOTE}]
    WORKFLOWS = ((".github/workflows/ci.yml", ""), (".github/workflows/ui.yml", ""), (".github/workflows/testflight.yml", "Tests / "),
                 (".github/workflows/testflight.yml", "UI flow / "))

    def judged(self, workflow, before, ends, whole=earlier_attempts.CORE_LINUX_SUM):
        """(why the job list stops a restart, the jobs without a runner); `ends`: part -> its red step, None: no runner."""
        def job(number, name, red, lost=False):
            steps = [{"name": step, "status": "completed", "conclusion": end, "started_at": "2026-12-23T22:00:00Z"} for step, end in
                     (("Set up job", "success"), (red or "Build and test", "failure" if red else "success"), ("Upload log", "skipped"))]
            return {"id": number, "name": before + name, "status": "completed", "runner_id": 0 if lost else 7, "run_attempt": 1,
                    "conclusion": "failure" if red or lost else "success", "steps": [] if lost else steps}
        jobs = [job(n, f"Core tests, {part} (Linux)", ends.get(part), part in ends and not ends[part]) for n, part in enumerate(self.PARTS, 1)]
        jobs.append(job(9, earlier_attempts.CORE_LINUX, whole))
        watched = requeue_no_runner.WATCHED[workflow]
        notes = {j["id"]: self.NOTE if not j["steps"] else [{"message": "Process completed with exit code 1."}] for j in jobs}
        why = requeue_no_runner.check_jobs(watched, jobs)
        lost, more = requeue_no_runner.lost_jobs(watched, jobs, notes)
        earlier = requeue_no_runner.check_earlier(watched, [(1, {"total_count": len(jobs), "jobs": jobs})])
        return why or more, lost, earlier

    def test_a_part_without_a_runner_is_restarted(self):
        for workflow, before in self.WORKFLOWS:
            with self.subTest(workflow=workflow, before=before):
                self.assertEqual(self.judged(workflow, before, {"map": None}), (None, (f"{before}Core tests, map (Linux)",), None))

    def test_a_red_part_blocks_the_restart(self):
        for workflow, before in self.WORKFLOWS:
            for ends in ({"map": "Build and test"}, {"map": "Build and test", "core": None}, {"core": "Build the core and its tests"}):
                with self.subTest(workflow=workflow, before=before, ends=ends):
                    why, _, earlier = self.judged(workflow, before, ends)
                    self.assertIn("a red test or build is never re-run until green", why)
                    self.assertIn("a red test or build is never re-run until green", earlier)

    def test_a_red_test_in_the_job_itself_blocks_the_restart(self):
        # A run from before the parts: the job ran the tests. And a sum that is red in another step is no mere sum.
        for step in ("Build and test", "Whether all time limits held"):
            why, _, _ = self.judged(".github/workflows/ci.yml", "", {"map": None}, whole=step)
            self.assertIn("job Core tests (Linux) is failure after its steps had started", why)

    def test_testflights_gate_is_red_only_for_the_part(self):
        watched = requeue_no_runner.WATCHED[".github/workflows/testflight.yml"]
        part, whole = "UI flow / Core tests, map (Linux)", "UI flow / Core tests (Linux)"
        sum_step = {"name": earlier_attempts.CORE_LINUX_SUM, "conclusion": "failure", "started_at": "2026-12-23T22:00:00Z"}
        for steps, red in (([sum_step], False), ([dict(sum_step, name="Build and test")], True)):
            jobs = [{"id": 1, "name": part, "conclusion": "failure", "steps": []}, {"id": 2, "name": whole, "conclusion": "failure", "steps": steps},
                    {"id": 3, "name": requeue_no_runner.TESTFLIGHT_UI_GATE, "conclusion": "failure", "steps": [sum_step]}]
            said = {3: [{"annotation_level": "failure", "title": requeue_no_runner.GATE_FLOW_RED, "message": f"{name}: failure in this run."}
                        for name in (part, whole)]}
            self.assertEqual(requeue_no_runner.check_gate(watched, jobs, (part,), said) is not None, red)


class RuleTests(unittest.TestCase):
    """Derived from (a), one rule each; fail closed."""

    def assertNo(self, api, reason, attempt=None):
        decision = decide(api, attempt)
        self.assertFalse(decision.requeue)
        self.assertEqual(decision.reason, reason)
        return decision

    JOBS_A = "actions/runs/46487845723/attempts/{}/jobs"

    @staticmethod
    def check(name, conclusion, number=1, suite=9, status="completed"):
        return {"id": number, "name": name, "status": status, "conclusion": conclusion, "check_suite": {"id": suite}}

    def test_no_mac_for_a_commit_with_a_red_linux_check(self):
        # Z719: a draft's UI run has no core tests of its own any more, so its jobs do not show that CI's are red.
        def look(*checks, **more):
            api = Api(A)
            api.answers[api.checks] = dict({"total_count": len(checks), "check_runs": list(checks)}, **more)
            for check in checks:
                api.answers.setdefault(f"check-runs/{check['id']}/annotations", [{"message": "Process completed with exit code 1."}])
            return api
        engine = "Core tests, engine (Linux)"
        for name in (engine, "SwiftLint", "App rules and strings"):
            self.assertNo(look(self.check(name, "failure")), f"{name} is red on this commit: no Mac for it (A71)")
        for checks in ([self.check(engine, "success")], [self.check(engine, None, status="in_progress")], [self.check(engine, "cancelled")],
                       [self.check("SwiftLint", "failure"), self.check("SwiftLint", "success", 2)],  # its newest result counts
                       [self.check("UI verdict (full)", "failure")]):
            self.assertTrue(decide(look(*checks)).requeue, checks)
        # A part GitHub gave no runner is not red: that run is restarted for it.
        api = look(self.check(engine, "failure"))
        api.answers["check-runs/1/annotations"] = [{"annotation_level": "failure", "message": NightTests.NOTE}]
        self.assertTrue(decide(api).requeue)
        # Fail closed: no answer, or more checks than are read.
        with self.assertRaises(ValueError):
            decide(look(self.check(engine, "success"), total_count=301))
        api = look()
        del api.answers[api.checks]
        with self.assertRaises(ui_evidence.ApiError):
            decide(api)

    def test_a_red_job_that_only_asks_for_macs_does_not_block(self):
        api = Api(A)
        for number, (_, name) in enumerate(requeue_no_runner.mac_keep.ROUNDS.values(), 700):
            api.jobs().append(dict(api.job(CONTRAST), id=number, name=name, conclusion="failure", steps=[
                {"name": "Run actions/checkout", "status": "completed", "conclusion": "failure", "started_at": "2026-12-29T00:00:00Z"}]))
            api.answers[f"check-runs/{number}/annotations"] = [{"message": "Process completed with exit code 128."}]
        self.assertEqual(decide(api).jobs, (CONTRAST,))

    def attempt_2(self, name=A, first=None):
        """Derived: the run of `name` in attempt 2, which lost the same jobs as attempt 1 (its jobs
        again), with `first` (a jobs answer) as attempt 1, by default its own attempt 1."""
        api = Api(name)
        jobs = next(path for path in api.answers if path.endswith("/attempts/1/jobs"))
        api.run["run_attempt"] = 2
        api.answers[jobs.replace("/1/", "/2/")] = copy.deepcopy(api.answers[jobs])
        if first is not None:
            api.answers[jobs] = first
        return api

    def test_at_most_six_restarts(self):
        api = Api(A)
        api.run["run_attempt"] = 7
        self.assertNo(api, "attempt 7: at most 6 automatic restarts per run", 7)
        self.assertEqual(len(api.calls), 1)
        # Derived: contrast got no Mac six times in a row; the sixth restart is the last.
        api = self.attempt_2()
        api.run["run_attempt"] = 6
        for attempt in range(3, 7):
            api.answers[self.JOBS_A.format(attempt)] = copy.deepcopy(api.answers[self.JOBS_A.format(1)])
        self.assertEqual(decide(api, 6), requeue_no_runner.Decision(True, "UI flow", REQUEUED, (CONTRAST,)))
        self.assertEqual(api.paths()[:7], ["actions/runs/46487845723"] + [self.JOBS_A.format(n) for n in (6, 1, 2, 3, 4, 5)])
        # A red test in any of the five before blocks for good.
        red = fixture(D)["answers"]["actions/runs/46456160253/attempts/1/jobs"]
        api.answers[self.JOBS_A.format(4)] = red
        self.assertIn("is failure in attempt 4 in Run UI tests: a red test or build is never re-run until green",
                      decide(api, 6).reason)
        # Attempt 2 lost contrast again: the second restart, after a look at attempt 1.
        api = self.attempt_2()
        self.assertEqual(decide(api, 2), requeue_no_runner.Decision(True, "UI flow", REQUEUED, (CONTRAST,)))
        self.assertEqual(api.paths()[:3], ["actions/runs/46487845723", self.JOBS_A.format(2), self.JOBS_A.format(1)])
        self.assertEqual(api.calls[2][1], {"per_page": 100})

    def test_a_red_test_of_an_earlier_attempt_blocks(self):
        # Second review of A73, M1. Derived: attempt 1 of (a) as (d) at 87828a0b, contrast red in
        # "Run UI tests"; someone pressed "Re-run failed jobs" by hand (against CLAUDE.md), and in
        # attempt 2 GitHub gave contrast no Mac, as in (a). Attempt 2 alone looks like (a); only
        # attempt 1 shows the red test, which a restart would run a third time.
        red = fixture(D)["answers"]["actions/runs/46456160253/attempts/1/jobs"]
        api = self.attempt_2(first=red)
        contrast = "UI one accessibility audit of the main screens (small iPhone) [contrast app 45e4be1c4b1f tests 8205bf12a900]"
        self.assertNo(api, f"job {contrast} is failure in attempt 1 in Run UI tests: a red test or build is never re-run until green", 2)
        self.assertEqual(api.paths(), ["actions/runs/46487845723", self.JOBS_A.format(2), self.JOBS_A.format(1)])
        # The same with attempt 1's test cancelled in the middle (by hand or a timeout): a test that
        # was stopped did not pass (earlier_attempts.py).
        stopped = copy.deepcopy(red)
        job = next(job for job in stopped["jobs"] if job["name"] == contrast)
        job["conclusion"] = "cancelled"
        next(step for step in job["steps"] if step["name"] == "Run UI tests")["conclusion"] = "cancelled"
        self.assertNo(self.attempt_2(first=stopped),
                      f"job {contrast} is cancelled in attempt 1 in Run UI tests: a red test or build is never re-run until green", 2)

    def test_an_earlier_red_verdict_does_not_block(self):
        # Derived: (b) twice, GitHub gave "UI build" and core-macos no Mac in attempt 2 either.
        # Attempt 1's verdict is red in "macOS core tests with hard time limits" (core-macos had no
        # result), which earlier_attempts.py does not count as machinery; the verdict only judges
        # the other jobs, and those are in the list themselves (rule 2).
        api = self.attempt_2(B)
        api.answers["pulls/53"]["head"]["sha"] = api.run["head_sha"]
        rows = earlier_attempts.earlier_failures([(1, api.answers["actions/runs/46443587120/attempts/1/jobs"])])
        self.assertEqual([(row["job"], row["steps"], row["machinery"]) for row in rows if not row["machinery"]],
                         [("UI verdict (full)", ["macOS core tests with hard time limits"], False)])
        self.assertEqual(decide(api, 2), requeue_no_runner.Decision(
            True, "UI flow", REQUEUED, ("UI build", "Core and app tests hard (macOS)")))
        # A job outside the verdicts with the same red step blocks.
        api = self.attempt_2(B)
        api.answers["pulls/53"]["head"]["sha"] = api.run["head_sha"]
        jobs = api.answers["actions/runs/46443587120/attempts/1/jobs"]["jobs"]
        next(job for job in jobs if job["name"] == "UI verdict (full)")["name"] = "Core tests (Linux)"
        self.assertNo(api, "job Core tests (Linux) is failure in attempt 1 in macOS core tests with hard time limits: a red "
                           "test or build is never re-run until green", 2)

    def test_the_earlier_attempts_are_read_whole(self):
        # An empty list is no answer either, also when the count agrees (second review of A73, round 2, N8).
        for change in ({"total_count": 11}, {"jobs": []}, {"total_count": 0, "jobs": []}, {"jobs": None}):
            with self.subTest(change=change):
                api = self.attempt_2()
                api.answers[self.JOBS_A.format(1)].update(change)
                self.assertNo(api, "the job list of attempt 1 is missing or incomplete", 2)
        api = self.attempt_2()
        del api.answers[self.JOBS_A.format(1)]
        with self.assertRaises(ui_evidence.ApiError):
            decide(api, 2)
        # A red job of attempt 1 whose steps are not listed: unknown, never machinery.
        api = self.attempt_2()
        first = api.answers[self.JOBS_A.format(1)]["jobs"]
        del next(job for job in first if job["name"] == CONTRAST)["steps"]
        self.assertNo(api, f"job {CONTRAST} is cancelled in attempt 1 and its steps are not listed", 2)

    def test_a_run_restarted_already_is_left_alone(self):
        api = Api(A)
        api.run.update(run_attempt=2, status="in_progress", conclusion=None)
        self.assertNo(api, "the run is at attempt 2 (in_progress) now: restarted already", 1)
        # Second review of A73, K1: attempt 2 has ended too (red again) when the guard of attempt 1
        # reads the run; that guard leaves it to attempt 2's own.
        api = Api(A)
        api.run["run_attempt"] = 2
        self.assertNo(api, "the run is at attempt 2 (completed) now: restarted already", 1)
        self.assertEqual(len(api.calls), 1)

    def test_the_run_names_its_number_workflow_and_branch(self):
        # Second review of A73, K1: without them the guard could not ask for newer runs.
        for change in ({"run_number": None}, {"run_number": "473"}, {"workflow_id": None}, {"workflow_id": 0}):
            with self.subTest(change=change):
                api = Api(A)
                api.run.update(change)
                self.assertNo(api, "the run's number or workflow is not in the answer")
                self.assertEqual(len(api.calls), 1)
        api = Api(A)
        api.run["head_branch"] = None
        self.assertNo(api, "the run names no branch")
        self.assertEqual(len(api.calls), 1)
        # TestFlight and Nightly have one queue for all branches: their newer runs are asked for on
        # any branch, so the branch is not needed.
        api = Api(C)
        api.job("Release build smoke test (UI)")["conclusion"] = "success"
        api.run["head_branch"] = None
        self.assertTrue(decide(api).requeue)

    def test_the_pull_request_is_open_and_still_at_this_commit(self):
        api = Api(A)
        api.answers["pulls/53"]["state"] = "closed"
        self.assertNo(api, "pull request #53 is closed")
        api = Api(A)
        api.answers["pulls/53"]["head"]["sha"] = "1966e59483f90997490e61accef012f2cbaac8fc"
        self.assertNo(api, "pull request #53 is at 1966e594 now, this run tested 7fa65648: an outdated state is never "
                           "restarted (ui-supersede.yml cancels such runs)")
        # As the run reads after 20:22: PR #53 merged, PR #56 opened on the same branch at 1966e594.
        api = Api(A)
        api.run["pull_requests"] = [{"number": 56, "head": {"sha": "1966e59483f90997490e61accef012f2cbaac8fc"}}]
        api.answers["pulls/56"] = fixture(E_SUPERSEDED)["answers"]["pulls/56"]
        self.assertIn("pull request #56 is at 1966e594 now", decide(api).reason)
        api = Api(A)
        api.run["pull_requests"] = []
        self.assertNo(api, "no pull request lists this run")
        api = Api(A)
        api.run["pull_requests"] = [{"head": {"sha": api.run["head_sha"]}}]
        self.assertNo(api, "a pull request of this run has no number")

    def test_a_newer_run_of_the_workflow_blocks(self):
        # The listing as read at 20:25: #474 and #475 of PR #56 started at 20:22 on the same branch.
        self.assertNo(Api(A, as_read=True), "run 46505469518 of this workflow is newer and replaces this one; a restart "
                                            "would join the concurrency group again and could push it out")
        api = Api(A)
        api.answers["actions/workflows/417922234/runs"] = {"total_count": 0}
        self.assertNo(api, "the newest runs of this workflow are not readable")

    def test_never_a_fork(self):
        api = Api(A)
        api.run["head_repository"]["full_name"] = "someone/albumist-ios"
        self.assertNo(api, f"the run comes from someone/albumist-ios, not from {REPO}")
        self.assertEqual(len(api.calls), 1)
        api = Api(A)
        api.run["head_repository"] = None
        self.assertNo(api, f"the run comes from None, not from {REPO}")
        api = Api(A)
        self.assertFalse(requeue_no_runner.decide(46487845723, 1, api, "someone/albumist-ios").requeue)

    def test_only_the_watched_workflows(self):
        api = Api(A)
        api.run["path"] = ".github/workflows/sanitize.yml"
        self.assertEqual(decide(api), requeue_no_runner.Decision(
            False, ".github/workflows/sanitize.yml", "not a workflow this guard watches (ui-requeue.yml)"))

    def test_only_a_run_that_ended_failure(self):
        for conclusion in ("timed_out", "skipped", "neutral", "action_required", "startup_failure", "stale", None):
            with self.subTest(conclusion=conclusion):
                api = Api(A)
                api.run["conclusion"] = conclusion
                self.assertNo(api, f"the run ended {conclusion}: nothing to restart")

    def test_the_job_list_is_whole_and_every_job_ended(self):
        jobs = "actions/runs/46487845723/attempts/1/jobs"
        for change in ({"total_count": 11}, {"jobs": []}, {"total_count": 0, "jobs": []}, {"jobs": None}):
            with self.subTest(change=change):
                api = Api(A)
                api.answers[jobs].update(change)
                self.assertNo(api, "the job list of this attempt is missing or incomplete")
        api = Api(A)
        api.job("UI verdict (full)")["status"] = "in_progress"
        self.assertNo(api, "job UI verdict (full) is in_progress")
        for conclusion in ("action_required", "stale", None):
            with self.subTest(conclusion=conclusion):
                api = Api(A)
                api.job("UI build")["conclusion"] = conclusion
                self.assertNo(api, f"job UI build ended {conclusion}")

    def test_a_lost_job_ran_no_step_and_has_github_s_note(self):
        api = Api(A)
        del api.job(CONTRAST)["steps"]
        self.assertNo(api, f"job {CONTRAST} is cancelled and its steps are not listed")
        api = Api(A)
        api.job(CONTRAST)["steps"] = [{"name": "Set up job", "status": "completed", "conclusion": "success",
                                       "started_at": "2026-11-30T19:47:00Z"}]
        self.assertNo(api, f"job {CONTRAST} is cancelled after its steps had started: a red test or build is never re-run "
                           "until green")
        api = Api(A)
        api.answers["check-runs/142121823960/annotations"] = []
        self.assertNo(api, f"job {CONTRAST} is cancelled without a step and without GitHub's note \"was not acquired by Runner\"")

    def test_a_step_that_never_started_is_no_step(self):
        ran = requeue_no_runner.ran_a_step
        self.assertIsNone(ran({}))
        self.assertFalse(ran({"steps": []}))
        self.assertFalse(ran({"steps": [{"status": "queued", "started_at": None}]}))
        self.assertFalse(ran({"steps": [{"status": "queued", "started_at": "2026-11-30T19:47:00Z"}]}))
        self.assertTrue(ran({"steps": [{"status": "in_progress", "started_at": "2026-11-30T19:47:00Z"}]}))

    def test_any_other_red_job_blocks(self):
        # "UI known red": the verdict is red anyway (A71); a restart would only take Macs.
        api = Api(A)
        api.jobs().append({"id": 1, "name": "UI known red (verdict will be red)", "status": "completed", "conclusion": "failure",
                           "steps": [{"name": "Known red", "status": "completed", "conclusion": "failure",
                                      "started_at": "2026-11-30T18:46:00Z"}]})
        self.assertIn("UI known red (verdict will be red) is failure after its steps had started", decide(api).reason)
        # The verdict alone red: no job went without a runner.
        api = Api(A)
        api.job(CONTRAST)["conclusion"] = "success"
        self.assertNo(api, "no job of this attempt went without a runner")

    def test_an_unreadable_answer_is_no_restart(self):
        api = Api(A)
        del api.answers["check-runs/142131468496/annotations"]
        with self.assertRaises(ui_evidence.ApiError):
            decide(api)


class ReplacementRequeueTests(unittest.TestCase):
    """Z28 (E30-30; ui_replace.py, ui.yml's jobs ui-watch and ui-replace): the restart after a replacement in the same
    run. PR #74 as GitHub answered (no replacement then; ui-requeue.yml restarted it at 11:48:20), and derived: as it
    would have ended with the replacement ui_replace.py hands on for exactly this job list (test_ui_replace.py).
    ERGEBNIS-Z28.md 4.1 and 4.3: a job without a Mac whose group has a replacement with a started step in the same
    attempt is done; a replacement counts as one of the two automatic starts; a replacement without a Mac goes the
    old way; a red replacement keeps the run red."""

    JOBS = "actions/runs/46866312711/attempts/{}/jobs"
    START = "2026-12-02T11:18:40Z"  # ui-watch ended 11:18:20 (test_ui_replace.py); the Macs came at once (assumed)
    WATCH = 143411900000

    def with_replacement(self, results=None, lost=(), core_lost=False):
        """Derived from PR #74: ui-watch (11:02:55-11:18:20) and a replacement for flow-full, contrast and flow-other
        each, which ran like the same group's green job of the healthy run #79, or like contrast's red job of
        46456160253 (results: group -> "failure"), or got no Mac itself (lost: ended 15 min later with GitHub's note).
        core_lost: core-macos got no Mac either (10:58:34-11:13:34). The verdict ended after them: green when every
        group is green, else red as read."""
        api = Api(PR74, folder=Z28)
        answer = api.answers[self.JOBS.format(1)]
        jobs = answer["jobs"]
        note = api.answers[f"check-runs/{LOST_74['contrast']}/annotations"]
        for n, (group, job_id) in enumerate(LOST_74.items()):
            own = next(job for job in jobs if job["id"] == job_id)
            new_id = 143420000001 + n
            if group in lost:
                job = dict(copy.deepcopy(own), id=new_id, created_at="2026-12-02T11:18:21Z",
                           started_at="2026-12-02T11:18:21Z", completed_at="2026-12-02T11:33:22Z")
                api.answers[f"check-runs/{new_id}/annotations"] = copy.deepcopy(note)
            elif (results or {}).get(group) == "failure":
                job = replacement(own, job_by_id(fixture(D), 142040329736), self.START, new_id)
            else:
                job = replacement(own, job_by_id(load_doc(Z28, PR79), GREEN_79[group]), self.START, new_id)
            jobs.append(job)
        jobs.append(watcher(46866312711, "2026-12-02T11:02:55Z", "2026-12-02T11:18:20Z", job_id=self.WATCH))
        if core_lost:
            core = next(job for job in jobs if job["name"].startswith("Core and app tests hard (macOS)"))
            core.update(conclusion="cancelled", runner_id=0, runner_name="", started_at=core["created_at"],
                        completed_at="2026-12-02T11:13:34Z", steps=[])
            api.answers[f"check-runs/{core['id']}/annotations"] = copy.deepcopy(note)
        if not (lost or results or core_lost):
            next(job for job in jobs if job["name"] == "UI verdict (full)")["conclusion"] = "success"
        answer["total_count"] = len(jobs)
        return api

    def test_pr74_as_github_answered_restarts_the_three_groups(self):
        self.assertEqual(decide(Api(PR74, folder=Z28)), requeue_no_runner.Decision(True, "UI flow", REQUEUED, (FF, C74, FO)))

    def test_every_group_replaced_is_no_restart(self):
        api = self.with_replacement()
        self.assertEqual(decide(api), requeue_no_runner.Decision(
            False, "UI flow", f"every job without a runner was replaced in this run ({FF}; {C74}; {FO}): "
                              "UI_LOST_REPLACED (ui.yml, ui-replace)"))
        # Decided before the pull request and the newer runs are read.
        self.assertEqual(api.paths(), ["actions/runs/46866312711", self.JOBS.format(1)]
                         + [f"check-runs/{job_id}/annotations" for job_id in LOST_74.values()])

    def test_a_replacement_without_a_mac_goes_the_old_way(self):
        # Its group is restarted with "Re-run failed jobs": in attempt 2 the group's own job in ui runs (ui-replace
        # runs only in the attempt in which the groups first start). The restart also runs the replaced groups' own jobs again (it takes every cancelled
        # job): Decision.replaced names them for the counted line.
        api = self.with_replacement(lost=("contrast",))
        self.assertEqual(decide(api), requeue_no_runner.Decision(True, "UI flow", REQUEUED, (C74,), (FF, FO)))

    def test_a_red_replacement_blocks(self):
        api = self.with_replacement(results={"contrast": "failure"})
        self.assertEqual(decide(api), requeue_no_runner.Decision(
            False, "UI flow", f"job {C74} is failure after its steps had started: a red test or build is never re-run "
                              "until green"))

    def test_core_macos_without_a_mac_is_restarted_after_a_replacement(self):
        api = self.with_replacement(core_lost=True)
        self.assertEqual(decide(api), requeue_no_runner.Decision(True, "UI flow", REQUEUED, (CORE74,), (FF, C74, FO)))

    def test_a_red_watcher_does_not_block(self):
        # Derived: ui-watch ended red (its checkout did not arrive), so nothing was replaced. It only reads the run
        # (WATCHED, MACHINERY_STEPS): the three groups are restarted as before.
        api = Api(PR74, folder=Z28)
        answer = api.answers[self.JOBS.format(1)]
        watch = watcher(46866312711, "2026-12-02T11:02:55Z", "2026-12-02T11:03:30Z", "skipped", self.WATCH)
        watch["conclusion"] = "failure"
        watch["steps"][1]["conclusion"] = "failure"
        answer["jobs"].append(watch)
        answer["total_count"] += 1
        api.answers[f"check-runs/{self.WATCH}/annotations"] = [
            {"annotation_level": "failure", "title": "", "message": "Process completed with exit code 1."}]
        self.assertEqual(decide(api), requeue_no_runner.Decision(True, "UI flow", REQUEUED, (FF, C74, FO)))
        self.assertTrue(earlier_attempts.is_machinery(ui_replace.WATCH_STEP))

    def test_a_replacement_counts_as_one_of_the_six_restarts(self):
        # Derived: attempt 1 as in test_a_replacement_without_a_mac_goes_the_old_way, restarted; in attempt 2 the
        # replaced groups' own jobs ran green, ui-replace was skipped (attempt 2), and GitHub gave contrast's own job
        # no Mac again: restarted (until 22.12.2026, with at most two restarts, refused).
        api = self.with_replacement(lost=("contrast",))
        second = copy.deepcopy(api.answers[self.JOBS.format(1)])
        note = api.answers[f"check-runs/{LOST_74['contrast']}/annotations"]
        healthy = load_doc(Z28, PR79)
        for n, job in enumerate(second["jobs"]):
            if job["id"] in (LOST_74["flow-full"], LOST_74["flow-other"]):
                group = "flow-full" if job["id"] == LOST_74["flow-full"] else "flow-other"
                second["jobs"][n] = replacement(job, job_by_id(healthy, GREEN_79[group]), "2026-12-02T11:49:00Z",
                                                143440000000 + n, attempt=2)
            elif job["id"] == LOST_74["contrast"]:
                job.update(id=143440000000 + n, run_attempt=2, created_at="2026-12-02T11:48:40Z",
                           started_at="2026-12-02T11:48:40Z", completed_at="2026-12-02T12:03:41Z")
                api.answers[f"check-runs/{job['id']}/annotations"] = copy.deepcopy(note)
            elif job["id"] == 143420000002:  # contrast's replacement: skipped in attempt 2, listed unexpanded
                second["jobs"][n] = dict(job, id=143440000000 + n, run_attempt=2, status="completed", conclusion="skipped",
                                         name="UI ${{ matrix.title }} [${{ matrix.group }} app ${{ matrix.app }} tests "
                                              "${{ matrix.tests }}]", runner_id=None, runner_name=None, steps=[])
            elif job["name"] == "UI verdict (full)":
                job.update(id=143440000000 + n, run_attempt=2)
                api.answers[f"check-runs/{job['id']}/annotations"] = copy.deepcopy(
                    api.answers["check-runs/143436087982/annotations"])
        api.answers[self.JOBS.format(2)] = second
        api.run["run_attempt"] = 2
        self.assertEqual(decide(api, 2), requeue_no_runner.Decision(True, "UI flow", REQUEUED, (C74,)))
        # The same four times more: with the replacement a restart of attempt 6 would be the seventh start.
        for attempt in (3, 4, 5, 6):
            api.answers[self.JOBS.format(attempt)] = copy.deepcopy(second)
        api.run["run_attempt"] = 5
        self.assertEqual(decide(api, 5).jobs, (C74,))
        api.run["run_attempt"] = 6
        self.assertEqual(decide(api, 6), requeue_no_runner.Decision(
            False, "UI flow", "attempt 6 after a replacement (ui-replace): at most 6 automatic starts per run, a "
                              "replacement counts as one"))
        # As in 51168494683 (22.12.2026): the UI build got no Mac in attempt 1 (here #75's), so the groups first started,
        # and were replaced, in attempt 2. It counts there too; without any replacement attempt 6 is restarted.
        api.answers[self.JOBS.format(2)] = api.answers[self.JOBS.format(1)]
        api.answers[self.JOBS.format(1)] = Api(PR75, folder=Z28).answers["actions/runs/46848285102/attempts/1/jobs"]
        self.assertIn("after a replacement (ui-replace)", decide(api, 6).reason)
        api.answers[self.JOBS.format(2)] = copy.deepcopy(second)
        self.assertEqual(decide(api, 6).jobs, (C74,))

    def test_pr75_the_build_without_a_mac_is_restarted_as_before(self):
        # The UI build is never replaced (ui-watch needs it green): ui-requeue.yml restarted the run at 09:57:15.
        self.assertEqual(decide(Api(PR75, folder=Z28)), requeue_no_runner.Decision(True, "UI flow", REQUEUED, ("UI build",)))
        # As read hours later, newer runs of its branch replace it: an outdated state is never restarted.
        self.assertEqual(decide(Api(PR75, as_read=True, folder=Z28)).reason,
                         "run 46889634897 of this workflow is newer and replaces this one; a restart would join the "
                         "concurrency group again and could push it out")

    def test_the_counted_line_names_the_groups_run_again(self):
        status, lines, summary, sent = MainTests.main(self, self.with_replacement(lost=("contrast",)))
        self.assertEqual(status, 0)
        self.assertEqual(lines[0], f"RUNNER_NOT_ACQUIRED_REQUEUE UI flow run 46866312711 attempt 1: {C74} (also again, as "
                                   f"Re-run failed jobs takes every cancelled job: {FF}; {FO}, replaced in this run)")
        self.assertEqual(sent, ["actions/runs/46866312711/rerun-failed-jobs"])
        status, lines, _, sent = MainTests.main(self, self.with_replacement())
        self.assertTrue(lines[0].startswith("NO_REQUEUE UI flow run 46866312711 attempt 1: every job without a runner was "
                                            "replaced in this run"), lines[0])
        self.assertEqual((status, sent), (0, []))


class MainTests(unittest.TestCase):
    """The lines that count, the summary and the one POST."""

    def main(self, api, send=None):
        sent = []
        with tempfile.TemporaryDirectory() as folder:
            summary = os.path.join(folder, "summary.md")
            env = {"RUN_ID": str(api.run["id"]), "RUN_ATTEMPT": str(api.run["run_attempt"]), "GITHUB_REPOSITORY": REPO,
                   "GITHUB_STEP_SUMMARY": summary}
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                status = requeue_no_runner.main(env, api, send or sent.append)
            with open(summary, encoding="utf-8") as f:
                written = f.read()
        return status, out.getvalue().splitlines(), written, sent

    def test_a_restart_is_counted_in_the_log_the_summary_and_a_warning(self):
        status, lines, summary, sent = self.main(Api(A))
        line = f"RUNNER_NOT_ACQUIRED_REQUEUE UI flow run 46487845723 attempt 1: {CONTRAST}"
        self.assertEqual(status, 0)
        self.assertEqual(lines, [line, earlier_attempts.command(
            "warning", "Jobs without a Mac restarted",
            f"{line} (GitHub gave them no runner; attempt 2 runs them and the jobs after them)")])
        self.assertTrue(lines[1].startswith(f"::warning title=Jobs without a Mac restarted::{line} ("), lines[1])
        self.assertEqual(sent, ["actions/runs/46487845723/rerun-failed-jobs"])
        self.assertEqual(summary, f"### Jobs without a Mac\n\n{line}\n")

    def test_two_lost_jobs_on_one_line(self):
        api = Api(B)
        api.answers["pulls/53"]["head"]["sha"] = api.run["head_sha"]
        _, lines, _, _ = self.main(api)
        self.assertEqual(lines[0], "RUNNER_NOT_ACQUIRED_REQUEUE UI flow run 46443587120 attempt 1: UI build; "
                                   "Core and app tests hard (macOS)")

    def test_no_restart_is_one_line_with_the_reason(self):
        status, lines, summary, sent = self.main(Api(D))
        self.assertEqual(status, 0)
        self.assertEqual(len(lines), 1)
        self.assertTrue(lines[0].startswith("NO_REQUEUE UI flow run 46456160253 attempt 1: job UI one accessibility audit"),
                        lines[0])
        self.assertEqual(sent, [])
        self.assertEqual(summary, f"### Jobs without a Mac\n\n{lines[0]}\n")

    def test_a_refused_restart_is_an_error(self):
        def refuse(path):
            raise ui_evidence.ApiError(f"GitHub API: POST {path}: HTTP Error 403: Forbidden")
        status, lines, _, _ = self.main(Api(A), refuse)
        self.assertEqual(status, 1)
        self.assertTrue(lines[0].startswith(f"REQUEUE_FAILED UI flow run 46487845723 attempt 1: {CONTRAST} (GitHub API: POST"))
        self.assertTrue(lines[1].startswith("::error title=Jobs without a Mac not restarted::REQUEUE_FAILED"), lines[1])

    def test_without_every_answer_nothing_is_restarted(self):
        api = Api(A)
        del api.answers["pulls/53"]
        status, lines, _, sent = self.main(api)
        self.assertEqual(status, 1)
        self.assertTrue(lines[0].startswith("NO_REQUEUE run 46487845723 attempt 1: no decision (ApiError: GitHub API: pulls/53"))
        self.assertTrue(lines[1].startswith("::error title=Jobs without a Mac::NO_REQUEUE run 46487845723"), lines[1])
        self.assertEqual(sent, [])


class MacProofTests(unittest.TestCase):
    """Mac proofs are restarted since E30-113. Proofs of one branch run side by side, each with a name of its own
    (mac-proof.yml, run-name), so only a newer run of the same proof replaces one."""

    JOBS = ("Mac proof (one test class)",)

    def test_a_lost_mac_starts_at_the_place_check(self):
        api = Api(PROOF)
        name = job_field(read(".github/workflows/mac-proof.yml"), "places", "name")
        place = {"id": 41, "name": name, "status": "completed", "conclusion": "success", "labels": ["ubuntu-24.04"]}
        jobs = api.answers["actions/runs/51125411496/attempts/4/jobs"]
        jobs["jobs"].append(place)
        jobs["total_count"] += 1
        self.assertEqual(MainTests.main(self, api)[3], ["actions/jobs/41/rerun"])
        # Restarting at the common predecessor would run every successful sibling again.
        sibling = api.job("Mac proof (UI machinery)")
        sibling.update(conclusion="success", labels=["xcode-27"])
        self.assertEqual(MainTests.main(self, api)[3], [])
        sibling.update(conclusion="skipped")
        del place["id"]
        self.assertEqual(MainTests.main(self, api)[3], [])

    def test_a_proof_without_a_place_job_yields_to_waiting_pr_macs(self):
        api = Api(PROOF)
        pr = dict(api.run, id=1, path=".github/workflows/ui.yml", event="pull_request", status="in_progress", conclusion=None)
        api.answers["actions/runs"] = {"total_count": 1, "workflow_runs": [pr]}
        jobs = [{"name": f"UI Mac {n}", "status": "queued", "labels": ["xcode-27"]} for n in (1, 2)]
        api.answers["actions/runs/1/jobs"] = {"total_count": 2, "jobs": jobs}
        self.assertEqual(MainTests.main(self, api)[3], [])
        self.assertIn("UI Mac 1 waits for a Mac", decide(api).reason)
        jobs[0]["status"] = "in_progress"
        self.assertEqual(MainTests.main(self, api)[3], ["actions/runs/51125411496/rerun-failed-jobs"])

    def test_the_real_proof_without_a_mac_is_restarted(self):
        # 22.12.2026: four attempts in a row without a Mac, each restarted by hand.
        api = Api(PROOF)
        self.assertEqual(decide(api), requeue_no_runner.Decision(True, "Mac proof", REQUEUED, self.JOBS))
        self.assertEqual(api.calls[-1], ("actions/workflows/435148345/runs", {"per_page": 20, "branch": "claude/project-thread-wypc3x"}))

    def newer(self, title, **changes):
        api = Api(PROOF)
        api.run["display_title"] = "Mac proof film AlbumistTests/FilmProof stall=false times=1 pro a"
        api.answers["actions/workflows/435148345/runs"]["workflow_runs"].insert(
            0, {"id": 51125999999, "run_number": 245, "status": "in_progress", "head_sha": api.run["head_sha"],
                "created_at": "2026-12-22T19:00:00Z", "display_title": title, **changes})
        return api

    def test_only_a_newer_run_of_the_same_proof_blocks(self):
        # Derived: the run's name as mac-proof.yml writes it since 22.12.2026, and a newer run beside it.
        reason = "run 51125999999 of this workflow is newer and replaces this one"
        self.assertIn(reason, decide(self.newer("Mac proof film AlbumistTests/FilmProof stall=false times=1 pro a")).reason)
        self.assertTrue(decide(self.newer("Mac proof film AlbumistTests/FilmProof stall=false times=1 pro b")).requeue)
        # An answer without the name: unknown, counts as the same proof.
        api = self.newer("x")
        del api.answers["actions/workflows/435148345/runs"]["workflow_runs"][0]["display_title"]
        self.assertIn(reason, decide(api).reason)
        # Every other workflow: the name (a pull request's title) means nothing.
        api = Api(A)
        api.run["display_title"] = "one title"
        api.answers["actions/workflows/417922234/runs"]["workflow_runs"].insert(
            0, {"id": 46487900000, "run_number": 500, "status": "queued", "head_sha": api.run["head_sha"],
                "created_at": api.run["created_at"], "display_title": "another title"})
        self.assertIn("run 46487900000 of this workflow is newer", decide(api).reason)

    def test_a_red_proof_is_never_restarted(self):
        # As attempt 5 of the same run ended at 19:28 UTC: it had a Mac and its test was red.
        api = Api(PROOF)
        job = api.job(self.JOBS[0])
        job.update(conclusion="failure", runner_id=1000014000, steps=[
            {"name": "Run the proof", "status": "completed", "conclusion": "failure", "started_at": "2026-12-22T19:20:00Z"}])
        self.assertIn("is failure after its steps had started: a red test or build is never re-run", decide(api).reason)

    def test_the_run_name_holds_what_the_concurrency_group_holds(self):
        code = read(".github/workflows/mac-proof.yml")
        name = re.search(r"\nrun-name: >-\n((?:  .*\n)+)", code).group(1)
        group = re.search(r"\n  group: (.*)\n", code).group(1)
        inputs = re.findall(r"inputs\.([a-z_]+)", group)
        self.assertEqual(len(inputs), 7)
        self.assertEqual(re.findall(r"inputs\.([a-z_]+)", name), inputs)


class SweepTests(unittest.TestCase):
    """The runs a workflow started: GitHub starts ui-requeue.yml for none of them (E30-113, 22.12.2026), so the clock of the
    night runs looks for them (conductor.py)."""

    NOW = dt.datetime(2026, 12, 22, 3, 10, tzinfo=dt.timezone.utc)

    def row(self, **changes):
        row = {"id": 50956806863, "run_attempt": 1, "path": ".github/workflows/ui.yml", "event": "workflow_dispatch",
               "status": "completed", "conclusion": "failure", "created_at": "2026-12-22T02:45:04Z",
               "updated_at": "2026-12-22T03:07:09Z",
               "actor": {"login": "github-actions[bot]"}, "triggering_actor": {"login": "github-actions[bot]"}}
        return dict(row, **changes)

    def sweep(self, rows, seen=None, now=None, status=0, **more):
        asked, done = [], []

        def call(path, **params):
            asked.append((path, params))
            return {"total_count": len(rows), "workflow_runs": rows}

        def restart(env, call):
            done.append((env["RUN_ID"], env["RUN_ATTEMPT"], env["GITHUB_REPOSITORY"]))
            return status
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            requeue_no_runner.sweep({} if seen is None else seen, call=call, restart=restart, now=now or self.NOW,
                                    env={"GITHUB_REPOSITORY": REPO}, **more)
        return asked, done, out.getvalue()

    def test_the_real_night_run_without_a_mac_is_restarted(self):
        # 22.12.2026, 03:04 UTC: "UI build" of the night's UI run got no Mac, and nothing restarted it.
        api, sent = Api(NIGHT), []
        api.answers["actions/runs"] = {"total_count": 1, "workflow_runs": [self.row()]}
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            requeue_no_runner.sweep({}, call=api, now=self.NOW, env={"GITHUB_REPOSITORY": REPO},
                                    restart=lambda env, asked: requeue_no_runner.main(env, asked, sent.append))
        self.assertEqual(sent, ["actions/runs/50956806863/rerun-failed-jobs"])
        self.assertTrue(out.getvalue().startswith(
            "RUNNER_NOT_ACQUIRED_REQUEUE UI flow run 50956806863 attempt 1: UI build\n"), out.getvalue())

    def test_it_asks_for_failed_runs_a_workflow_started_in_the_last_day(self):
        asked, done, _ = self.sweep([self.row()])
        self.assertEqual(asked, [("actions/runs", {"actor": "github-actions[bot]", "status": "failure",
                                                   "created": ">=2026-12-21T03:10:00Z", "per_page": 100})])
        self.assertEqual(done, [("50956806863", "1", REPO)])

    def test_left_out(self):
        for change in ({"path": ".github/workflows/conductor.yml"}, {"path": ".github/workflows/sanitize.yml"}, {"path": None},
                       {"event": "push"}, {"updated_at": "2026-12-22T02:09:59Z"}, {"updated_at": None}):
            with self.subTest(change=change):
                self.assertEqual(self.sweep([self.row(**change)])[1], [])

    def test_each_attempt_once_and_the_next_attempt_again(self):
        seen = {}
        self.assertEqual(len(self.sweep([self.row()], seen)[1]), 1)
        self.assertEqual(self.sweep([self.row()], seen)[1], [])
        self.assertEqual(self.sweep([self.row(run_attempt=2)], seen)[1], [("50956806863", "2", REPO)])

    def test_no_decision_is_tried_three_times(self):
        seen = {}
        self.assertEqual([len(self.sweep([self.row()], seen, status=1)[1]) for _ in range(5)], [1, 1, 1, 0, 0])

    def test_it_never_raises(self):
        def call(path, **params):
            raise ui_evidence.ApiError("GitHub API: actions/runs: HTTP Error 502")
        for broken in (call, lambda path, **params: {}, lambda path, **params: {"workflow_runs": [None]},
                       lambda path, **params: {"workflow_runs": [{"path": ".github/workflows/ui.yml"}]}):
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                requeue_no_runner.sweep({}, call=broken, now=self.NOW, env={})
            self.assertIn("::warning title=Jobs without a Mac::the runs a workflow started could not be read", out.getvalue())

    def test_a_look_ends_after_a_minute_and_the_next_goes_on(self):
        rows, seen = [self.row(id=n) for n in range(1, 5)], {}
        times = iter([0, 1, 10, 50, 61])  # begun, the listing, then before each run
        self.assertEqual([run for run, *_ in self.sweep(rows, seen, clock=lambda: next(times))[1]], ["1", "2"])
        self.assertEqual([run for run, *_ in self.sweep(rows, seen, clock=lambda: 0)[1]], ["3", "4"])

    def test_a_slow_answer_ends_the_decision_too(self):
        # The real night run with an API that takes 59 s an answer: the look asks for two of them, restarts nothing and
        # the next look tries again (three times at most).
        api, sent, now, seen = Api(NIGHT), [], [0.0], {}
        api.answers["actions/runs"] = {"total_count": 1, "workflow_runs": [self.row()]}

        def slow(path, **params):
            now[0] += 59.0
            return api(path, **params)
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            requeue_no_runner.sweep(seen, call=slow, now=self.NOW, env={"GITHUB_REPOSITORY": REPO}, clock=lambda: now[0],
                                    restart=lambda env, asked: requeue_no_runner.main(env, asked, sent.append))
        self.assertEqual((sent, now[0], seen), ([], 118.0, {(50956806863, 1): 1}))
        self.assertIn("not asked, this look has taken 60 s", out.getvalue())


class PostTests(unittest.TestCase):
    """The one write: POST .../rerun-failed-jobs, never repeated."""

    class Answer:
        def __enter__(self):
            return self

        def __exit__(self, *exc):
            return False

    def test_one_post_with_the_token(self):
        seen = []
        with mock.patch.dict(os.environ, {"GITHUB_REPOSITORY": "owner/repo", "GH_TOKEN": "t0ken"}), \
                mock.patch.object(urllib.request, "urlopen", lambda request, timeout: seen.append(request) or self.Answer()):
            requeue_no_runner.post("actions/runs/7/rerun-failed-jobs")
        self.assertEqual(len(seen), 1)
        self.assertEqual(seen[0].get_method(), "POST")
        self.assertEqual(seen[0].full_url, f"{ui_evidence.API}/repos/owner/repo/actions/runs/7/rerun-failed-jobs")
        self.assertEqual(seen[0].get_header("Authorization"), "Bearer t0ken")
        self.assertIsNone(seen[0].data)

    def test_a_refusal_is_an_api_error_and_not_repeated(self):
        calls = []

        def refuse(request, timeout):
            calls.append(request)
            raise urllib.error.HTTPError(request.full_url, 403, "Forbidden", {}, None)
        with mock.patch.dict(os.environ, {"GITHUB_REPOSITORY": "owner/repo", "GH_TOKEN": "t0ken"}), \
                mock.patch.object(urllib.request, "urlopen", refuse):
            with self.assertRaises(ui_evidence.ApiError):
                requeue_no_runner.post("actions/runs/7/rerun-failed-jobs")
        self.assertEqual(len(calls), 1)


class WorkflowTests(unittest.TestCase):
    """The workflow that calls the script (.github/workflows/ui-requeue.yml)."""

    LEFT_OUT = ("daily-build.yml", "linux-upload.yml", "sanitize.yml")

    def setUp(self):
        self.text = read(".github/workflows/ui-requeue.yml")
        self.code = "\n".join(strip_comment(line) for line in self.text.splitlines())
        self.header = self.text.split("\nrun-name:", 1)[0]

    def test_the_trigger_names_the_watched_workflows(self):
        trigger = self.code.split("\non:\n", 1)[1].split("\n\n", 1)[0]
        self.assertEqual(re.findall(r"^  ([a-z_]+):", trigger, re.M), ["workflow_run"])
        found = re.search(r"\n    workflows: \[(.*)\]\n    types: \[completed\]$", trigger)
        self.assertEqual([name.strip() for name in found.group(1).split(",")],
                         [watched.name for watched in requeue_no_runner.WATCHED.values()])
        for path, watched in requeue_no_runner.WATCHED.items():
            with self.subTest(workflow=path):
                self.assertEqual(re.search(r"^name: (.*)$", read(path), re.M).group(1), watched.name)

    def test_every_mac_workflow_is_watched_or_left_out_for_a_reason(self):
        mac = set()
        for path in glob.glob(os.path.join(ROOT, ".github", "workflows", "*.yml")):
            code = "\n".join(strip_comment(line) for line in read(path).splitlines())
            if re.search(r"runs-on:\s*\S*(?:xcode|macos)", code):
                mac.add(".github/workflows/" + os.path.basename(path))
        left_out = {f".github/workflows/{name}" for name in self.LEFT_OUT}
        self.assertEqual(mac, set(requeue_no_runner.WATCHED) | (left_out - {".github/workflows/daily-build.yml"}))
        for name in self.LEFT_OUT + tuple(os.path.basename(path) for path in requeue_no_runner.WATCHED):
            with self.subTest(workflow=name):
                self.assertIn(f"({name}", self.header)

    def test_the_verdict_jobs_exist_and_run_on_linux(self):
        for path, watched in requeue_no_runner.WATCHED.items():
            text = read(path)
            names = {}
            for block in job_blocks(text).values():
                found = re.search(r"^    name: (.*)$", block, re.M)
                if found:
                    names[found.group(1)] = block
            if path.endswith("/ui.yml"):  # its verdict's name is an expression: each value it can take
                expr = re.search(r"^    name: UI verdict \(\$\{\{ (.*) \}\}\)$", text, re.M).group(1)
                block = names.pop(f"UI verdict (${{{{ {expr} }}}})")
                quick = dispatch_context("refs/heads/claude/x")
                quick["inputs"] = {"quick": True}
                contexts = (pr_context(draft=True), pr_context(), quick, dispatch_context("refs/heads/main", event="schedule"))
                for value in (gh_expr(expr, context) for context in contexts):
                    names[f"UI verdict ({value})"] = block
            for verdict in watched.verdicts:
                with self.subTest(workflow=path, job=verdict):
                    caller, _, inner = verdict.rpartition(" / ")
                    if caller:  # a job of ui.yml as a called workflow (TestFlight): "<caller> / <job of ui.yml>"
                        self.assertIn(caller, names)
                        self.assertIn("uses: ./.github/workflows/ui.yml", names[caller])
                        self.assertIn(inner, requeue_no_runner.WATCHED[".github/workflows/ui.yml"].verdicts)
                        continue
                    self.assertIn(verdict, names)
                    self.assertRegex(names[verdict], r"\n    runs-on: ubuntu-")
        ui = requeue_no_runner.WATCHED[".github/workflows/ui.yml"].verdicts
        self.assertEqual(sorted(v for v in ui if v.startswith("UI verdict")),
                         ["UI verdict (full)", "UI verdict (night)", "UI verdict (quick)", "UI verdict (smoke)"])

    def test_least_rights_and_no_code_of_the_run(self):
        self.assertIn("\npermissions: {}\n", self.code)
        block = job_blocks(self.text)["requeue"]
        rights = re.search(r"\n    permissions:\n((?:      .*\n)+)", block + "\n").group(1)
        self.assertEqual([line.strip() for line in rights.splitlines()],
                         ["actions: write", "checks: read", "contents: read", "pull-requests: read"])
        self.assertIn("persist-credentials: false", block)
        self.assertIn("sparse-checkout: .github/scripts", block)
        # workflow_run checks out the default branch: never the run's commit, branch or a secret.
        self.assertNotRegex(self.code, r"head_sha|head_branch|\bref:|secrets\.")
        self.assertLessEqual(int(re.search(r"\n    timeout-minutes: (\d+)", block).group(1)), 10)

    def test_only_this_repository_and_only_red_runs(self):
        expr = job_field(self.text, "requeue", "if").replace("${{", "").replace("}}", "")

        def event(full_name, conclusion):
            head = {"full_name": full_name} if full_name else None
            return {"github": {"repository": REPO, "event": {"workflow_run": {"head_repository": head, "conclusion": conclusion}}}}
        self.assertTrue(gh_expr(expr, event(REPO, "failure")))
        self.assertTrue(gh_expr(expr, event(REPO, "cancelled")))  # the script says why not (NO_REQUEUE)
        self.assertFalse(gh_expr(expr, event(REPO, "success")))
        self.assertFalse(gh_expr(expr, event("someone/albumist-ios", "failure")))
        self.assertFalse(gh_expr(expr, event(None, "failure")))

    def test_one_job_per_run_and_the_event_only_through_env(self):
        self.assertIn("\n  group: ui-requeue-${{ github.event.workflow_run.id }}\n  cancel-in-progress: false\n", self.code)
        for line in ("GH_TOKEN: ${{ github.token }}", "RUN_ID: ${{ github.event.workflow_run.id }}",
                     "RUN_ATTEMPT: ${{ github.event.workflow_run.run_attempt }}",
                     "run: python3 .github/scripts/requeue_no_runner.py"):
            self.assertIn(f"\n          {line}\n" if not line.startswith("run:") else f"\n        {line}\n", self.code + "\n")
        self.assertNotRegex(self.code, r"run: .*\$\{\{")

    def test_the_count_is_documented(self):
        docs = read("docs/TESTFLIGHT.md")
        self.assertIn("\n## Jobs ohne Mac (Z28, 30.11.2026)\n", docs)
        section = docs.split("\n## Jobs ohne Mac (Z28, 30.11.2026)\n", 1)[1].split("\n## ", 1)[0]
        for word in (requeue_no_runner.COUNTED, requeue_no_runner.NOT_RESTARTED, requeue_no_runner.FAILED, "ui-requeue.yml"):
            with self.subTest(word=word):
                self.assertIn(word, section)

    def test_not_part_of_the_ui_harness(self):
        # The UI groups' fingerprints (ui_groups.py) take the files the UI workflows reach; the
        # guard is no part of them, so adding or changing it never makes a green group stale.
        contents = {}
        for folder, dirs, files in os.walk(os.path.join(ROOT, ".github")):
            dirs[:] = [d for d in dirs if d != "__pycache__"]
            for name in files:
                full = os.path.join(folder, name)
                with open(full, encoding="utf-8", errors="replace") as f:
                    contents[os.path.relpath(full, ROOT).replace(os.sep, "/")] = f.read()
        new = {".github/workflows/ui-requeue.yml", ".github/scripts/requeue_no_runner.py"}
        self.assertLessEqual(new, set(contents))
        harness = ui_groups.harness_files(ui_groups.DictTree(contents))
        self.assertIn(ui_groups.HARNESS_RUNNER, harness)
        self.assertEqual(harness & new, set())
        self.assertEqual(harness, ui_groups.harness_files(ui_groups.DictTree({p: t for p, t in contents.items() if p not in new})))


if __name__ == "__main__":
    unittest.main()
