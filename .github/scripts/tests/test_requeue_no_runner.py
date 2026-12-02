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
A derived case changes an answer on purpose; its test says what and why.

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import contextlib
import copy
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
import ui_evidence  # noqa: E402
import ui_groups  # noqa: E402
from test_workflows import dispatch_context, gh_expr, job_blocks, job_field, pr_context, strip_comment  # noqa: E402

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
REQUEUED = "GitHub gave these jobs no runner"


def read(path):
    with open(os.path.join(ROOT, path), encoding="utf-8") as f:
        return f.read()


def fixture(name):
    with open(os.path.join(FIXTURES, name + ".json"), encoding="utf-8") as f:
        return json.load(f)


class Api:
    """The GET answers of one fixture, as the guard's `call` (ui_evidence.api). A path the fixture
    does not hold raises ApiError, so a test also shows what the guard did not read. The run
    listing holds what GitHub listed when the run ended, when the guard runs: runs created later
    are left out, unless as_read (the listing as it was read, hours later)."""

    def __init__(self, name, as_read=False):
        self.answers = fixture(name)["answers"]
        self.run = next(v for k, v in self.answers.items() if re.fullmatch(r"actions/runs/\d+", k))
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
                                       "pulls/53", "actions/workflows/417922234/runs"])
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

    def test_b_as_read_hours_later_it_is_outdated(self):
        self.assertEqual(decide(Api(B)).reason, "pull request #53 is at 7fa65648 now, this run tested 8ce5c6a8: an outdated "
                                                "state is never restarted (ui-supersede.yml cancels such runs)")

    def test_ci_the_ios_job_without_a_mac_is_restarted(self):
        # PR #55: "iOS build and tests (macOS)" waited 16:43-17:12 UTC; the only red job, the run ends "failure".
        api = Api(CI)
        self.assertEqual(decide(api), requeue_no_runner.Decision(True, "CI", REQUEUED, ("iOS build and tests (macOS)",)))
        self.assertEqual(api.paths()[-2:], ["pulls/55", "actions/workflows/417799180/runs"])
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
        # was cancelled by hand while that job was in "Select pinned Xcode", no machinery: that
        # alone blocks (rule 2); with that job of attempt 1 without a step, the annotation does.
        api = Api(E_CONCURRENCY)
        api.run["conclusion"] = "failure"
        self.assertEqual(decide(api, 2).reason, "job iOS build and tests (macOS) is cancelled in attempt 1 in Select pinned "
                                                "Xcode: a red test or build is never re-run until green")
        api = Api(E_CONCURRENCY)
        api.run["conclusion"] = "failure"
        first = api.answers["actions/runs/46339676533/attempts/1/jobs"]["jobs"]
        next(job for job in first if job["name"] == "iOS build and tests (macOS)")["steps"] = []
        self.assertEqual(decide(api, 2).reason, "the run was cancelled as a whole (iOS build and tests (macOS): \"Canceling "
                                                "since a higher priority waiting request for ci-refs/pull/48/merge exists\")")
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


class RuleTests(unittest.TestCase):
    """Derived from (a), one rule each; fail closed."""

    def assertNo(self, api, reason, attempt=None):
        decision = decide(api, attempt)
        self.assertFalse(decision.requeue)
        self.assertEqual(decision.reason, reason)
        return decision

    JOBS_A = "actions/runs/46487845723/attempts/{}/jobs"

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

    def test_at_most_two_restarts(self):
        api = Api(A)
        api.run["run_attempt"] = 3
        self.assertNo(api, "attempt 3: at most 2 automatic restarts per run", 3)
        self.assertEqual(len(api.calls), 1)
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
        api.run["path"] = ".github/workflows/mac-proof.yml"
        self.assertEqual(decide(api), requeue_no_runner.Decision(
            False, ".github/workflows/mac-proof.yml", "not a workflow this guard watches (ui-requeue.yml)"))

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

    LEFT_OUT = ("daily-build.yml", "mac-proof.yml", "code-checks.yml", "codeql.yml", "sanitize.yml")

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
        self.assertNotIn("Mac proof", found.group(1))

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
