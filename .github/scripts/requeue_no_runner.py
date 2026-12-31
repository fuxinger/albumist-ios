"""Restarts the jobs that GitHub gave no runner, counted and visible (.github/workflows/ui-requeue.yml;
Fuchs 30.11.2026, BEFUNDE Z28).

GitHub cancels a job for which it could not get a Mac for a while and notes on the job's check run
"The job was not acquired by Runner of type hosted even after multiple attempts". Such a job ran no
step, so no test ran in it. On 30.11.2026 that cost two full UI runs of PR #53 (46443587120: "UI
build" and core-macos, 15 min; 46487845723: contrast, 15 min), a CI run (46463243590, 29 min) and
the daily TestFlight build (46436899782: a UI group after 83 min). Until then the strand pressed
"Re-run failed jobs" by hand: machinery, not a re-run to green (earlier_attempts.py counts a job
that never ran a step as machinery). This does it when the run has ended, under these rules, all
failing closed (in doubt, no restart):

  1. At least one job of the last attempt got no runner: it ended failure, cancelled or timed_out,
     ran no step (no steps, none started, or all queued) and its check run's annotations hold
     NOT_ACQUIRED.
  2. Every other red job of that attempt only judges or collects (WATCHED: "UI verdict (full)",
     "UI summary ...", ...). Any other red job blocks: "Re-run failed jobs" would run it again, and
     a red test is never re-run until green (CLAUDE.md). So does a job that ended otherwise (not
     green, skipped or red) or has not ended. From attempt 2 on, the earlier attempts too, read
     as the upload reads them (earlier_attempts.py): a job outside the verdicts that failed there
     in a step outside the machinery blocks, also when someone pressed "Re-run failed jobs" by
     hand after it (second review of A73, M1: the last attempt alone would not show it, and the
     red test would run a third time); a step stopped by a cancel counts as failed. So do an
     earlier job list that is missing or incomplete and a red job there whose steps are not
     listed. Z77 (2.12.2026, second review of Build 53, round 2, N2): TestFlight's UI gate only
     judges as long as each of its errors names only what the jobs without a runner left without a
     result (check_gate). Red for another reason (an older red of a group, an entry of
     .github/ui-report-only.json or hang-gate.json before a build for testers) it is red again after a restart,
     which would only take a Mac (A71): no restart.
  3. The run comes from this repository (head repository = repository).
  4. A pull request run: every pull request the run lists is open and its head is still the run's
     commit (an outdated state is never restarted; ui-supersede.yml cancels such runs). Also, for
     every run (fail-closed addition): no newer run of the same workflow on the same branch (for
     TestFlight and Nightly, whose concurrency group holds all branches, on any branch; for Mac proofs,
     whose group holds one kind of proof, only a run of the same name, mac-proof.yml run-name). The newer
     run replaces this one, and a restart joins the concurrency group again: there it would push a
     waiting newer run out (GitHub keeps one waiting run per group) or, in CI (cancel-in-progress),
     cancel a running one. And no Linux check of a pull request's commit is red (red_linux, 29.12.2026): no Mac for it (A71).
  5. The run was not cancelled as a whole: its conclusion is failure (a run cancelled by hand, by
     concurrency or by ui-supersede.yml ends "cancelled"), and no red job notes WHOLE_RUN_CANCELLED.
  6. At most six automatic restarts per run, at once and without a pause: only attempts 1 to 6 (LAST_ATTEMPT; E30-113,
     Fuchs 22.12.2026 "Ja"; two until then). On 22.12.2026 39 jobs got no Mac, and the stress pass of PR #207
     (51105415535) got one only in its fourth attempt, which had to be started by hand. A run that pauses does not stand
     in GitHub's queue. A replacement in the same run (Z28, below) counts as one of them.
  7. The restart is POST actions/runs/{id}/rerun-failed-jobs: the red jobs and the jobs after them,
     so by 1 and 2 the jobs without a runner and the verdict and summary jobs.
  Z28 (2.12.2026, E30-30; ui_replace.py): in the full run of a pull request, ui.yml's job ui-watch hands a group that
  GitHub gave no Mac to the job ui-replace, which runs it once in the same attempt under the same name. A job without
  a runner whose group has such a second job of the same attempt with a started step is done: it is not restarted, and
  when every job without a runner is done, the run is not restarted at all ("NO_REQUEUE ... replaced in this run"). A
  red replacement blocks like any red job that ran a step (rule 2). A replacement that got no Mac itself is a job
  without a runner like the other: the run is restarted as before, and then only the group's own job runs again
  (ui-replace runs only in the attempt in which the groups first start: 1, or a later one when the UI build got no Mac
  before). When a job without a runner that was not replaced (the UI build, core-macos, a
  group lost after the replacement) restarts the run, "Re-run failed jobs" also runs the replaced groups' own jobs
  again (it takes every cancelled job); the line names them. The watch job only collects (WATCHED); its step is
  machinery for earlier_attempts.py.
  A209 (24.12.2026; upload_mac.py): the upload of a TestFlight run asks for two Macs, the second one 2.5 minutes after the
  first, so that GitHub's looks for the two do not coincide. When only these two are without a runner, the restart is
  POST actions/jobs/{UI gate}/rerun instead: the gate judges once more (it only reads recorded results) and the jobs after
  it run, the wait between the two requests too, which "Re-run failed jobs" would leave out. Once a Mac of this run, in any
  attempt, has its step "Upload to TestFlight" green, the build is uploaded: no restart, but for a tag job without a
  runner, and then only that one (POST actions/jobs/{tag}/rerun). A Mac that only ended green says nothing: it may have had
  nothing to do.
  8. A restart prints "RUNNER_NOT_ACQUIRED_REQUEUE <workflow> run <id> attempt <n>: <jobs>" (n is
     the attempt that lost its runner) to the log, the job summary and a ::warning, whose message
     begins with that line (counted: docs/TESTFLIGHT.md). Every run it does not restart gets
     "NO_REQUEUE <workflow> run <id> attempt <n>: <why>". When GitHub refuses the restart:
     "REQUEUE_FAILED ...", an error, exit 1; when the API does not answer: no restart, an error,
     exit 1 (re-run the guard's job).

Runs a workflow started (E30-113, 22.12.2026). GitHub starts ui-requeue.yml (workflow_run) for no run that the workflows'
own token started: of 57 night runs, daily builds and night passes from 10. to 22.12.2026 not one reached this guard, all
423 others did. On 22.12. the UI night run 50956806863 lost its UI build at 03:04 UTC and stayed without a result. So
the clock of the night runs (conductor.py, every few minutes while it sleeps) looks for such runs itself: `sweep` takes
the failed ones that a workflow started and hands each of their attempts to the rules above once.

What the real runs of 30.11. show (fixtures in tests/fixtures/requeue): a job without a runner has no
steps, runner_id 0 and runner_name "", and the annotation above; its run ends "failure" even when that
job is the only red one (CI 46463243590; in TestFlight 46436899782 the Release smoke test was red too).
A job that waited for a runner when its run was cancelled looks the same (no steps, runner_id 0), but
its annotation reads "The run was canceled by @..." (by hand: 46472044986; ui-supersede.yml:
46393323491) or "Canceling since a higher priority waiting request for ... exists" (CI's concurrency:
46339676533), and the run ends "cancelled". So the annotation is the signal; steps and runner_id only
rule a job in or out.

Environment: GH_TOKEN (actions: write, checks: read, pull-requests: read), GITHUB_REPOSITORY,
GITHUB_API_URL, RUN_ID and RUN_ATTEMPT (the workflow_run event's), GITHUB_STEP_SUMMARY (optional).
"""
from __future__ import annotations

import datetime as dt
import os
import re
import sys
import time
import urllib.error
import urllib.request
from typing import NamedTuple

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import earlier_attempts  # noqa: E402
import linux_gate  # noqa: E402
import speed  # noqa: E402
import ui_evidence  # noqa: E402
import mac_keep  # noqa: E402
import mac_places  # noqa: E402
import mac_queue  # noqa: E402
import ui_replace  # noqa: E402
import upload_mac  # noqa: E402

NOT_ACQUIRED = "was not acquired by Runner"
# How GitHub notes a cancel of the whole run on the jobs it stopped (by hand or by a token, and
# concurrency).
WHOLE_RUN_CANCELLED = ("The run was canceled by", "Canceling since a higher priority waiting request")
RED = ("failure", "cancelled", "timed_out")
GREEN = ("success", "skipped", "neutral")
LAST_ATTEMPT = 6  # restarts only after attempts 1 to 6: at most six per run (E30-113)
BOT = "github-actions[bot]"  # who starts the runs that ui-requeue.yml never sees (sweep)
SWEEP_HOURS = 24  # sweep: how old such a run may be (a run keeps its creation time through its restarts) ...
SWEEP_FRESH_MINUTES = 60  # ... and how long ago its attempt may have ended: nothing old is brought back
SWEEP_TRIES = 3  # sweep: how often an attempt without an answer is looked at
SWEEP_SECONDS = 60  # sweep: after that a look asks GitHub nothing more (the next one goes on)
COUNTED = "RUNNER_NOT_ACQUIRED_REQUEUE"
NOT_RESTARTED = "NO_REQUEUE"
FAILED = "REQUEUE_FAILED"


class Watched(NamedTuple):
    name: str  # the workflow's name:, as ui-requeue.yml's trigger lists it
    verdicts: tuple[str, ...]  # jobs that only judge or collect recorded results (rule 2)
    one_group: bool = False  # one concurrency group for all branches (rule 4: newer runs on any branch)
    by_title: bool = False  # the run's name says its concurrency group (rule 4: only newer runs of that name)


# By path, as the API names a run's workflow. Left out on purpose (ui-requeue.yml says why): "UI known
# red" (it says the verdict will be red: a restart would only take Macs, A71). TestFlight's UI gate is in
# since Build 53 (2.12.2026): it also runs after a red UI flow (testflight.yml, --ui-red), so a group job
# without a runner makes it red; it only judges recorded results (its step is machinery for
# earlier_attempts.py), and a real red test keeps its own group job red, which blocks a restart here. Z77: only while
# each of its errors names only what the jobs without a runner left without a result (check_gate).
TESTFLIGHT_UI_GATE = "UI gate (every group of the gate green for this app and its test code)"
TESTFLIGHT_TAG = "Tag the TestFlight build"
# Z562 (24.12.2026): red when no Mac uploaded the build although every gate is green (testflight.yml, `uploaded`). It only
# reads how the two requests ended. GitHub calls a job it gave no runner "abandoned" in `needs`, not "cancelled", so this job was red
# beside two lost requests (51573017605), and its red kept them from their restart for 15 minutes. Its rule knows the word
# now; here it stays as a second net. Alone it restarts nothing: no job went without a runner then.
UPLOAD_MISSING = "Upload missing (every gate green, no build uploaded)"
# Z77 (2.12.2026): the errors of that gate (ui_evidence.gate, --ui-red) that name only what jobs without a runner left
# without a result; every other error (a red of a group for this app and test code, an entry of
# .github/ui-report-only.json before a build for testers, the API) stays after a restart.
GATE_FLOW_RED = "UI flow red"  # "<job>: <how it ended> in this run. ..." or "<flow>: the job of group <g>, which ..."
GATE_NO_RESULT = "its job in this run ended "  # "UI <group>": its job of this run ended without a green result
GATE_NONE = "no green "  # "UI <group>": no job of this run and no green elsewhere
GATE_FLOWS = ("UI flow / ", "UI smoke test (fast gate) / ")  # the jobs of the flows the gate judges (--ui-red)
GITHUB_EXIT = re.compile(r"Process completed with exit code \d+\.")  # GitHub's own note on the failed step
# ui.yml's job that only waits until its UI build has a Mac (wait_build.py, BAU-LISTE B3, 2.12.2026): red when
# that build got no runner (or ended red otherwise, which stays red in the build's own job). Its red must not stop
# the restart of the build; in TestFlight under the names of the two calls of ui.yml.
BUILD_STARTED = "UI build has a Mac"
VERDICT = "UI verdict (full)"
MAC_RESULTS = "UI results of the Macs"
WATCHED = {
    ".github/workflows/ui.yml": Watched("UI flow", (VERDICT, "UI verdict (quick)", "UI verdict (smoke)",
                                                    "UI verdict (night)", "UI summary (retries and flaky tests)",
                                                    BUILD_STARTED,
                                                    # Z28: it only reads the run's jobs and hands on plan entries.
                                                    ui_replace.WATCH_JOB,
                                                    # A221 c: red when a group has no result; it only reads what the Macs left.
                                                    MAC_RESULTS,
                                                    # A248: they only wait and look which Macs are still missing.
                                                    *(name for _, name in mac_keep.ROUNDS.values()))),
    ".github/workflows/ci.yml": Watched("CI", ()),
    ".github/workflows/testflight.yml": Watched("TestFlight", ("Repeats and flaky tests (UI flow and stress pass)",
                                                               TESTFLIGHT_UI_GATE, UPLOAD_MISSING, f"UI flow / {BUILD_STARTED}",
                                                               f"UI smoke test (fast gate) / {BUILD_STARTED}"), True),
    # speed.JUDGE: it only reads the values of the speed job; without a Mac there it is red ("no value is no green") after
    # its steps ran, and would keep the whole night from its restart (second check of package 4, 22.12.2026, M1).
    ".github/workflows/nightly.yml": Watched("Nightly", (speed.JUDGE,), True),
    ".github/workflows/ui-stress.yml": Watched("UI stress", ("UI stress verdict",)),
    # Since E30-113 (22.12.2026) every workflow with a Mac job of its own. None of these is a gate.
    ".github/workflows/mac-proof.yml": Watched("Mac proof", (), by_title=True),
    ".github/workflows/codeql.yml": Watched("CodeQL", ()),
    ".github/workflows/code-checks.yml": Watched("Code checks", ()),
}


class Decision(NamedTuple):
    requeue: bool
    workflow: str
    reason: str
    jobs: tuple[str, ...] = ()
    replaced: tuple[str, ...] = ()  # Z28: groups replaced in this attempt whose own job a restart runs again too
    job: int | None = None  # A209: the job the restart begins with, instead of the failed ones


def ran_a_step(job: dict) -> bool | None:
    """Whether a step of the job ran (started and not queued); None when the answer lists no steps at
    all (unknown, never "no step")."""
    steps = job.get("steps")
    if not isinstance(steps, list):
        return None
    return any(isinstance(step, dict) and step.get("started_at") and step.get("status") != "queued" for step in steps)


def messages(annotations) -> list[str]:
    return [a.get("message") or "" for a in annotations if isinstance(a, dict)] if isinstance(annotations, list) else []


def not_acquired(annotations) -> bool:
    return any(NOT_ACQUIRED in message for message in messages(annotations))


def whole_run_cancel(annotations) -> str | None:
    """The annotation that says the whole run was cancelled, if any."""
    return next((m for m in messages(annotations) if any(sign in m for sign in WHOLE_RUN_CANCELLED)), None)


def red(jobs: list[dict]) -> list[dict]:
    return [job for job in jobs if job.get("conclusion") in RED]


def only_judges(watched: Watched, job: dict) -> bool:
    """Whether the job only judges or collects what others did: a verdict, or the sum of the parts of the core tests (Z413),
    which are jobs of this list themselves and are read as every other job."""
    return job.get("name") in watched.verdicts or earlier_attempts.only_sum(job)


def check_jobs(watched: Watched, jobs: list[dict]) -> str | None:
    """Rule 2, before any annotation is read: every job ended, and a red job either judges or collects
    only, or ran no step. Why not, or None."""
    for job in jobs:
        name, conclusion = job.get("name", "?"), job.get("conclusion")
        if job.get("status") != "completed":
            return f"job {name} is {job.get('status')}"
        if conclusion in GREEN or only_judges(watched, job):
            continue
        if conclusion not in RED:
            return f"job {name} ended {conclusion}"
        ran = ran_a_step(job)
        if ran is None:
            return f"job {name} is {conclusion} and its steps are not listed"
        if ran:
            return f"job {name} is {conclusion} after its steps had started: a red test or build is never re-run until green"
    return None


def job_list(answer) -> list[dict] | None:
    """The jobs of one attempt's answer, or None when it is missing or holds only part of them (more
    than one page of 100)."""
    jobs = answer.get("jobs") if isinstance(answer, dict) else None
    if not isinstance(jobs, list) or not jobs or answer.get("total_count", 0) > len(jobs):
        return None
    return jobs


def check_earlier(watched: Watched, answers: list[tuple[int, dict]]) -> str | None:
    """Rule 2 over the earlier attempts (answers: (attempt, its jobs answer), from attempt 1 on), as
    earlier_attempts.py judges them for an upload, without the verdicts (they only judge the other
    jobs, which are in the list themselves). Why not, or None."""
    attempts = []
    for number, answer in answers:
        jobs = job_list(answer)
        if jobs is None:
            return f"the job list of attempt {number} is missing or incomplete"
        jobs = [job for job in jobs if not only_judges(watched, job)]
        for job in red(jobs):
            if not isinstance(job.get("steps"), list):
                return f"job {job.get('name', '?')} is {job.get('conclusion')} in attempt {number} and its steps are not listed"
        attempts.append((number, dict(answer, jobs=jobs)))
    for row in earlier_attempts.earlier_failures(attempts):
        if not row["machinery"]:
            when = ", ".join(map(str, row["attempts"]))
            return (f"job {row['job']} is {'/'.join(row['results'])} in attempt {when} in {', '.join(row['steps'])}: "
                    "a red test or build is never re-run until green")
    return None


def lost_jobs(watched: Watched, jobs: list[dict], notes: dict) -> tuple[tuple[str, ...], str | None]:
    """Rules 1 and 5 from the annotations of the red jobs (notes: job id -> annotations): (the jobs
    GitHub gave no runner, why not to restart or None)."""
    for job in red(jobs):
        cancel = whole_run_cancel(notes.get(job.get("id")))
        if cancel:
            return (), f"the run was cancelled as a whole ({job.get('name')}: \"{cancel}\")"
    lost = []
    for job in red(jobs):
        name = job.get("name", "?")
        if ran_a_step(job) is False and not_acquired(notes.get(job.get("id"))):
            lost.append(name)
        elif not only_judges(watched, job):
            return (), f"job {name} is {job.get('conclusion')} without a step and without GitHub's note \"{NOT_ACQUIRED}\""
    if not lost:
        return (), "no job of this attempt went without a runner"
    return tuple(lost), None


def check_gate(watched: Watched, jobs: list[dict], lost: tuple[str, ...], notes: dict) -> str | None:
    """Z77: why TestFlight's red UI gate stops the restart, or None (not red, or red only for the jobs without a
    runner). Each of its errors, GitHub's own note aside, must be "UI flow red" naming a job without a runner, a job
    that only waits for one (WATCHED: "UI build has a Mac") or the group of one; or "UI <group>" without a result for a
    group whose job got no runner, or, when a job of its flow got none (the UI build), for a group that did not run
    ("no green ...", "... ended skipped"). A red gate without an error of its own is unclear: no restart."""
    gate = next((job for job in red(jobs) if job.get("name") == TESTFLIGHT_UI_GATE), None)
    if gate is None:
        return None
    groups = {m.group(1) for m in map(ui_evidence.JOB_NAME.search, lost) if m}
    flow = any(name.startswith(GATE_FLOWS) for name in lost)
    judges = (job["name"] for job in red(jobs) if only_judges(watched, job))
    named = tuple(f"{name}: " for name in (*lost, *watched.verdicts, *judges))
    said = notes.get(gate.get("id"))
    errors = [(a.get("title") or "", a.get("message") or "") for a in said if isinstance(a, dict)
              and a.get("annotation_level") == "failure"] if isinstance(said, list) else []
    errors = [(title, message) for title, message in errors if title or not GITHUB_EXIT.fullmatch(message)]
    if not errors:
        return f"job {TESTFLIGHT_UI_GATE} is red without an error of its own: unclear (Z77)"
    for title, message in errors:
        if title == GATE_FLOW_RED:
            if message.startswith(named) or any(f": the job of group {g}, which" in message for g in groups):
                continue
        elif title.startswith("UI "):
            if message.startswith(GATE_NO_RESULT) and title[len("UI "):] in groups:
                continue
            if flow and message.startswith((GATE_NONE, f"{GATE_NO_RESULT}skipped ")):
                continue
        return (f"job {TESTFLIGHT_UI_GATE} is red for more than the jobs without a runner ({title}: "
                f"{' '.join(message.split())[:200]}): it would be red again after a restart (Z77)")
    return None


def check_pulls(run: dict, pulls: list[dict]) -> str | None:
    """Rule 4 for a pull request run: every pull request it lists open, its head still the run's commit."""
    if not pulls:
        return "no pull request lists this run"
    sha = run.get("head_sha") or ""
    for pull in pulls:
        number, head = pull.get("number"), (pull.get("head") or {}).get("sha") or ""
        if pull.get("state") != "open":
            return f"pull request #{number} is {pull.get('state')}"
        if head != sha:
            return (f"pull request #{number} is at {head[:8]} now, this run tested {sha[:8]}: an outdated state is never "
                    "restarted (ui-supersede.yml cancels such runs)")
    return None


def check_newer(run: dict, listed: list[dict]) -> str | None:
    """Rule 4 for every run: no newer run of its workflow (run_number) in the listing."""
    newer = [r for r in listed if isinstance(r, dict) and isinstance(r.get("run_number"), int)
             and r["run_number"] > run["run_number"]]
    if not newer:
        return None
    top = max(newer, key=lambda r: r["run_number"])
    return (f"run {top.get('id')} of this workflow is newer and replaces this one; a restart would join the "
            "concurrency group again and could push it out")


def decide(run_id: int, attempt: int, call=ui_evidence.api, repository: str = "") -> Decision:
    """The rules above, reading through `call` (ui_evidence.api: GET with retries, raises ApiError):
    the run (as it is now), the jobs of the attempt and of the attempts before it, the annotations
    of its red jobs, the pull requests, the newest runs of the workflow. Cheap checks first, so a
    green or cancelled run costs one call."""
    run = call(f"actions/runs/{run_id}")
    watched = WATCHED.get(run.get("path") or "")
    workflow = watched.name if watched else (run.get("path") or "unknown workflow")

    def no(reason: str) -> Decision:
        return Decision(False, workflow, reason)

    if watched is None:
        return no("not a workflow this guard watches (ui-requeue.yml)")
    if run.get("run_attempt") != attempt or run.get("status") != "completed":
        return no(f"the run is at attempt {run.get('run_attempt')} ({run.get('status')}) now: restarted already")
    conclusion = run.get("conclusion")
    if conclusion == "cancelled":
        return no("the run was cancelled as a whole (by hand, by concurrency or by ui-supersede.yml)")
    if conclusion != "failure":
        return no(f"the run ended {conclusion}: nothing to restart")
    source, home = (run.get("head_repository") or {}).get("full_name"), (run.get("repository") or {}).get("full_name")
    if not source or source != home or home != repository:
        return no(f"the run comes from {source}, not from {repository}")
    if not isinstance(attempt, int) or not 1 <= attempt <= LAST_ATTEMPT:
        return no(f"attempt {attempt}: at most {LAST_ATTEMPT} automatic restarts per run")
    if not isinstance(run.get("run_number"), int) or not run.get("workflow_id"):
        return no("the run's number or workflow is not in the answer")
    if not watched.one_group and not run.get("head_branch"):
        return no("the run names no branch")
    jobs = job_list(call(f"actions/runs/{run_id}/attempts/{attempt}/jobs", per_page=100))
    if jobs is None:
        return no("the job list of this attempt is missing or incomplete")
    why, earlier = check_jobs(watched, jobs), []
    if not why:
        earlier = [(n, call(f"actions/runs/{run_id}/attempts/{n}/jobs", per_page=100)) for n in range(1, attempt)]
        why = check_earlier(watched, earlier)
    if why:
        return no(why)
    notes = {job["id"]: call(f"check-runs/{job['id']}/annotations", per_page=100) for job in red(jobs)}
    lost, why = lost_jobs(watched, jobs, notes)
    if why or (why := check_gate(watched, jobs, lost, notes)):
        return no(why)
    # Z28: a group replaced in this run is done; a replacement counts as one of the automatic starts. ui-replace
    # runs in one attempt only, the first of the groups (ui.yml), so there is at most one.
    done = ui_replace.replaced(jobs, lost)
    lost = tuple(name for name in dict.fromkeys(lost) if name not in done)
    if not lost:
        return no(f"every job without a runner was replaced in this run ({'; '.join(done)}): "
                  f"{ui_replace.COUNTED} (ui.yml, ui-replace)")
    begin = None
    if upload_mac.uploaded([job for listed in [jobs, *(job_list(answer) or [] for _, answer in earlier)] for job in listed]):  # A209
        if TESTFLIGHT_TAG not in lost:
            return no("this run uploaded the build (A209)")
        lost = (TESTFLIGHT_TAG,)
        begin = next(job["id"] for job in jobs if job.get("name") == TESTFLIGHT_TAG)
    elif run["path"] == f".github/workflows/{mac_places.PROOF}":
        # A failed-jobs restart skips a green place check. Starting there runs all its dependents, so never replay a completed proof.
        places = [job for job in jobs if (job.get("name") or "").startswith(mac_places.PLACES)]
        failed = red(jobs)
        macs = [job for job in failed if mac_queue.is_mac(job)]
        if any(not job.get("labels") for job in failed):
            return no("unknown runner type for a lost proof job")
        if places and (macs or any(job in failed for job in places)):
            if len(places) != 1 or not any(label.startswith("ubuntu-") for label in places[0].get("labels") or []):
                return no("no unique Linux place check")
            place_id = places[0].get("id")
            if type(place_id) is not int or place_id <= 0 or places[0].get("conclusion") in ("skipped", "neutral"):
                return no("unclear place check")
            if any(job not in places and job not in macs and job.get("conclusion") != "skipped" for job in jobs) or len(macs) > 1:
                return no("a restart at Mac place could repeat another job")
            begin = place_id
        elif macs:
            # Proofs from before A211 have no wait job. Only their lost jobs may run, and only if there is room now.
            if why := mac_places.before(call, run_id) or mac_places.taken(call, need=len(macs), me=run_id):
                return no(why)
    elif set(lost) <= set(upload_mac.JOBS):
        begin = next((job["id"] for job in jobs if job.get("name") == TESTFLIGHT_UI_GATE and job.get("conclusion") == "success"), None)
    # A186: a run that keeps its Macs asks for two, and one is enough (mac_keep.py). A green verdict: nothing is missing.
    if all(mac_keep.base({"name": name}) in mac_keep.MACS.values() for name in lost) and any(
            job.get("name") == VERDICT and job.get("conclusion") == "success" for job in jobs):
        return no("the verdict is green: the other Mac of this run did everything (A186)")
    if attempt + int(any(ui_replace.wave(listed) or mac_keep.asked_again(listed) for listed in [jobs, *(job_list(answer) or [] for _, answer in earlier)])) \
            > LAST_ATTEMPT:
        return no(f"attempt {attempt} after a replacement (ui-replace): at most {LAST_ATTEMPT} automatic "
                  "starts per run, a replacement counts as one")
    if run.get("event") == "pull_request":
        numbers = [p.get("number") if isinstance(p, dict) else None for p in run.get("pull_requests") or []]
        if not all(isinstance(number, int) for number in numbers):
            return no("a pull request of this run has no number")
        why = check_pulls(run, [call(f"pulls/{number}") for number in numbers])
        if why:
            return no(why)
        red_checks = red_linux(call, run["head_sha"])
        if red_checks:
            return no(f"{', '.join(red_checks)} is red on this commit: no Mac for it (A71)")
    where = {} if watched.one_group else {"branch": run["head_branch"]}
    listed = call(f"actions/workflows/{run['workflow_id']}/runs", per_page=20, **where).get("workflow_runs")
    if not isinstance(listed, list):
        return no("the newest runs of this workflow are not readable")
    if watched.by_title:  # a run without a name in the answer counts as one of the same group
        listed = [r for r in listed if not isinstance(r, dict) or r.get("display_title", run.get("display_title"))
                  == run.get("display_title")]
    why = check_newer(run, listed)
    if why:
        return no(why)
    return Decision(True, workflow, "GitHub gave these jobs no runner", lost, done, begin)


def red_linux(call, sha: str) -> list[str]:
    """The Linux checks that are red on the pull request's head, read as before its first Mac (linux_gate.py): they may have
    ended red since, and a draft's UI run holds no core tests of its own (Z719). One that got no runner itself is not red.
    An answer that is missing or too long raises: no restart."""
    runs = []
    for page in range(1, linux_gate.PAGES + 1):
        answer = call(f"commits/{sha}/check-runs", per_page=100, page=page)
        runs += answer["check_runs"]
        if len(runs) >= answer["total_count"]:
            break
    else:
        raise ValueError(f"{len(runs)} of {answer['total_count']} checks of {sha[:7]} listed")
    return sorted({name for (name, _), run in linux_gate.newest(runs).items() if run.get("status") == "completed"
                   and run.get("conclusion") in linux_gate.RED and not not_acquired(call(f"check-runs/{run['id']}/annotations", per_page=100))})


def post(path: str) -> None:
    """One POST without a body on this repository's API (ui_evidence.api only reads). Never repeated:
    GitHub refuses a second re-run while the first runs, and an unclear answer is reported, not retried.
    Raises ui_evidence.ApiError."""
    url = f"{ui_evidence.API}/repos/{os.environ['GITHUB_REPOSITORY']}/{path}"
    request = urllib.request.Request(url, method="POST", headers={
        "Accept": "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28",
        "Authorization": f"Bearer {os.environ['GH_TOKEN']}"})
    try:
        with urllib.request.urlopen(request, timeout=60):
            return
    except (urllib.error.URLError, TimeoutError, OSError) as error:
        raise ui_evidence.ApiError(f"GitHub API: POST {path}: {error}") from error


def main(env=os.environ, call=ui_evidence.api, send=post) -> int:
    run_id, attempt = int(env["RUN_ID"]), int(env["RUN_ATTEMPT"])
    commands, status = [], 0
    try:
        decision = decide(run_id, attempt, call, env.get("GITHUB_REPOSITORY", ""))
    except Exception as error:  # noqa: BLE001 - fail closed: no restart without every answer
        line = f"{NOT_RESTARTED} run {run_id} attempt {attempt}: no decision ({type(error).__name__}: {error})"
        commands.append(earlier_attempts.command("error", "Jobs without a Mac", f"{line}. Re-run this job."))
        status = 1
    else:
        jobs = "; ".join(decision.jobs)
        if not decision.requeue:
            line = f"{NOT_RESTARTED} {decision.workflow} run {run_id} attempt {attempt}: {decision.reason}"
        else:
            try:
                send(f"actions/jobs/{decision.job}/rerun" if decision.job else f"actions/runs/{run_id}/rerun-failed-jobs")
            except Exception as error:  # noqa: BLE001 - the restart did not happen as far as is known
                line = f"{FAILED} {decision.workflow} run {run_id} attempt {attempt}: {jobs} ({error})"
                commands.append(earlier_attempts.command(
                    "error", "Jobs without a Mac not restarted",
                    f"{line}. Unless attempt {attempt + 1} of the run is there, press \"Re-run failed jobs\" by hand."))
                status = 1
            else:
                again = (f" (also again, as Re-run failed jobs takes every cancelled job: {'; '.join(decision.replaced)}, "
                         "replaced in this run)") if decision.replaced else ""
                line = f"{COUNTED} {decision.workflow} run {run_id} attempt {attempt}: {jobs}{again}"
                commands.append(earlier_attempts.command(
                    "warning", "Jobs without a Mac restarted",
                    f"{line} (GitHub gave them no runner; attempt {attempt + 1} runs them and the jobs after them)"))
    print(line)
    for command in commands:
        print(command)
    summary = env.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as f:
            f.write(f"### Jobs without a Mac\n\n{line}\n")
    return status


def sweep(seen: dict, call=ui_evidence.api, restart=main, now=None, clock=time.monotonic, env=os.environ) -> bool:
    """One look for failed runs that a workflow started (ui-requeue.yml never sees them; the module's text): each attempt
    goes to main() once a clock's run (`seen`: attempt -> tries), one without an answer at most SWEEP_TRIES times. Never
    raises, and asks nothing more after SWEEP_SECONDS. True if the clock should check for a possible restart."""
    begun, now = clock(), now or dt.datetime.now(dt.timezone.utc)
    recheck = False

    def in_time(path, **params):
        if clock() - begun > SWEEP_SECONDS:
            raise ui_evidence.ApiError(f"GitHub API: {path}: not asked, this look has taken {SWEEP_SECONDS} s")
        return call(path, **params)
    try:
        since, fresh = ((now - age).strftime("%Y-%m-%dT%H:%M:%SZ")
                        for age in (dt.timedelta(hours=SWEEP_HOURS), dt.timedelta(minutes=SWEEP_FRESH_MINUTES)))
        listed = in_time("actions/runs", actor=BOT, status="failure", created=f">={since}", per_page=100)["workflow_runs"]
        for run in listed:
            attempt = (run["id"], run["run_attempt"])
            if run.get("path") not in WATCHED or run.get("event") != "workflow_dispatch" or \
                    (run.get("updated_at") or "") < fresh or seen.get(attempt, 0) >= SWEEP_TRIES:
                continue
            if clock() - begun > SWEEP_SECONDS:
                break
            seen[attempt] = seen.get(attempt, 0) + 1
            recheck = True  # Even a lost response may mean a new Mac request.
            if restart(dict(env, RUN_ID=str(attempt[0]), RUN_ATTEMPT=str(attempt[1])), in_time) == 0:
                seen[attempt] = SWEEP_TRIES
    except Exception as error:  # noqa: BLE001 - the clock goes on, the next look tries again
        print(f"::warning title=Jobs without a Mac::the runs a workflow started could not be read "
              f"({type(error).__name__}: {error})", flush=True)
    return recheck


if __name__ == "__main__":
    sys.exit(main())
