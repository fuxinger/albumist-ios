#!/usr/bin/env python3
"""No Mac for a commit whose Linux checks are already red (A71, Fuchs 30.11.2026: "rote Läufe
sollten vermieden werden. Zumindest die langen").

Called by the plan job of ui.yml for a pull request, after the plan and before any Mac job (every
Mac job needs the plan job), and once more with --wait 0 after the step "Mac queue" (A100: a full
run may wait up to 90 min for its turn there, long enough for the core tests to end; second review
of A100 step 2, M2). Reads the check runs of the pull request's head commit: when one of the Linux
checks (LINUX) has failed there, the plan job fails, so no UI build, no group and no macOS job
starts and the verdict is red at once instead of after an hour on the Macs.

- One check can have several runs on one commit: CI's and ui.yml's own "Core tests (Linux)", a
  pull request opened again (a new check suite), a re-run. The newest run with a result counts
  (`newest`): a run that is still going is newer than any result, so the check is open then (an
  older red under it never stops the Macs, second review of A71, B1); a cancelled or skipped run
  says nothing about the commit, the one before it counts.
- "Core tests (Linux)" counts per workflow run (check suite), and red in one of them is red (A176, 22.12.2026: ui.yml's
  own holds the merge gate's hard time limits, CI's on a pull request only reports them, so a newer green one of
  CI must not hide a red there). So a red core test of the draft's smoke run also holds back the full run of the
  same commit: a red test is fixed in a new commit, never re-run to green (CLAUDE.md). It only saves Macs: GitHub
  gives of each check suite the newest check of a name, so a red under a re-run is missing here, and so is one that
  comes after the plan. The verdict of a full run therefore reads the other runs itself (`--other-runs`), CI's too: since
  Z719 (29.12.2026) only CI runs the core tests of a draft.
- The quick checks (QUICK, about a minute) are awaited up to WAIT seconds, read every POLL
  seconds; the Linux core tests (8 to 15 min) count only when already done, so a Mac run is
  never held back by them. Open, missing or unreadable checks never block: the run goes on.
- Bounded (B5): the waiting is wall-clock time, reads included, and each read of the API is one
  try of at most READ_TIMEOUT seconds a page; an error lets the run go on at once. In all at most
  WAIT seconds plus one read, far under the step's 10 minutes (5 for the second call).
- Every page of the check runs is read (B4), at most PAGES; more than that counts as unreadable.

Usage: linux_gate.py --sha <head sha> [--wait seconds] [--core-only]
       linux_gate.py --sha <head sha> --other-runs <this run's id>
"Core tests (Linux)" always means its parts too (core_parts.py, since 23.12.2026): the job of that name only says whether
all of them are green, a red test stands in a part.
`--core-only`: only "Core tests (Linux)" (a full run by hand, whose verdict carries the merge gate's name).
`--other-runs` (step of the verdict, second review of A176): "Core tests (Linux)" in every attempt of every other run of
ui.yml and of every run of ci.yml on this commit. A failed step outside the machinery (earlier_attempts.red_steps) blocks
even while the job uploads its log. An API that does not answer blocks too: this gate fails closed.
Environment: GH_TOKEN, GITHUB_REPOSITORY, GITHUB_API_URL (as ui_evidence.py).
"""
import argparse
import json
import os
import sys
import time
import urllib.parse
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import earlier_attempts  # noqa: E402
import ui_evidence  # noqa: E402

LINUX = ("App rules and strings", "SwiftLint", "Core tests (Linux)")
QUICK = ("App rules and strings", "SwiftLint")
CORE = earlier_attempts.CORE_LINUX  # and its parts (core_parts.py)
RED = ("failure", "timed_out", "action_required")
# Says nothing about the commit: the run before it counts.
NO_RESULT = ("cancelled", "skipped", "stale")
WAIT = 240
POLL = 15
READ_TIMEOUT = 20
PAGES = 3
COUNTERPARTS = ("ui.yml", "ci.yml")  # other_runs: the workflows that run the core tests on a commit of a pull request


def newest(runs):
    """{(Linux check, its check suite for the core tests): its newest run with a result, or a newer run that is still
    going}. The newest is the highest id: GitHub numbers check runs in the order it creates them. Where a check suite has the
    parts of the core tests, they count and not the job that sums them up: it starts after the last of them, so while a
    part runs again after a lost download the old red of the sum would still stand."""
    latest = {}
    suite = lambda run: (run.get("check_suite") or {}).get("id")  # noqa: E731
    in_parts = {suite(run) for run in runs if run.get("name") != CORE and earlier_attempts.of_core_linux(run.get("name"))}
    for run in sorted(runs, key=lambda r: r.get("id") or 0, reverse=True):
        name = run.get("name")
        core = earlier_attempts.of_core_linux(name)
        key = (name, suite(run) if core else None)
        if not (core or name in LINUX) or key in latest or name == CORE and suite(run) in in_parts:
            continue
        if run.get("status") != "completed" or run.get("conclusion") not in NO_RESULT:
            latest[key] = run
    return latest


def judge(runs):
    """(red names, quick names still open) from the check runs of one commit."""
    red, pending = set(), set()
    for (name, _), run in newest(runs).items():
        if run.get("status") == "completed":
            if run.get("conclusion") in RED:
                red.add(name)
        elif name in QUICK:
            pending.add(name)
    return sorted(red), sorted(pending)


def gate(read, wait=WAIT, sleep=time.sleep, clock=time.monotonic, poll=POLL):
    """Exit status and lines to print. `read()` gives the check runs of the commit."""
    start = clock()
    while True:
        try:
            red, pending = judge(read())
        except Exception as error:  # noqa: BLE001 - never block a run on the API
            return 0, [f"LINUX_GATE unreadable ({error}): the run goes on"]
        if red:
            names = ", ".join(red)
            return 1, [f"LINUX_GATE red: {names}",
                       f"::error title=Linux checks red::{names} failed on this commit: no Mac run "
                       "(fix it on Linux first, A71; if it failed on the machinery, not a test, e.g. apt or a "
                       "download: re-run that job once, then this run)"]
        waited = clock() - start
        if not pending or waited >= wait:
            note = f", still running after {waited:.0f} s: {', '.join(pending)}" if pending else ""
            return 0, [f"LINUX_GATE green or open{note}: the run goes on"]
        sleep(min(poll, wait - waited))


def check_runs(sha, timeout=READ_TIMEOUT, pages=PAGES):
    """Every check run of the commit `sha`: one try a page, at most `pages` pages of 100."""
    api = os.environ.get("GITHUB_API_URL", "https://api.github.com")
    runs = []
    for page in range(1, pages + 1):
        query = urllib.parse.urlencode({"per_page": 100, "page": page})
        request = urllib.request.Request(
            f"{api}/repos/{os.environ['GITHUB_REPOSITORY']}/commits/{sha}/check-runs?{query}",
            headers={"Accept": "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28",
                     "Authorization": f"Bearer {os.environ['GH_TOKEN']}"})
        with urllib.request.urlopen(request, timeout=timeout) as response:
            answer = json.load(response)
        runs += answer["check_runs"]
        if len(runs) >= answer["total_count"] or not answer["check_runs"]:
            return runs
    raise ValueError(f"more than {pages * 100} check runs")


def other_runs(sha, run_id, call=ui_evidence.api):
    """Exit status and lines to print for the verdict of run `run_id` on `sha` (its own attempts: earlier_attempts.py)."""
    try:
        listed = []
        for workflow in COUNTERPARTS:
            answer = call(f"actions/workflows/{workflow}/runs", head_sha=sha, per_page=100)
            runs, total = answer["workflow_runs"], answer["total_count"]
            if len(runs) != total or any(run["head_sha"] != sha for run in runs):
                raise ValueError(f"{len(runs)} of {total} runs of {workflow} listed, or one of another commit")
            listed += runs
        if run_id not in [run["id"] for run in listed]:
            raise ValueError(f"{len(listed)} runs listed, this one not among them")
        others = [run for run in listed if run["id"] != run_id]
        jobs = [(run, job) for run in others for job in ui_evidence.job_list(call, run)
                if earlier_attempts.of_core_linux(job.get("name"))]
    except (ui_evidence.ApiError, KeyError, TypeError, ValueError) as error:
        return 1, [earlier_attempts.command("error", "Other runs of this commit", f"not readable ({error}); re-run this job "
                                            "once GitHub's API answers")]
    red = {(run["id"], job.get("name"), job.get("started_at")): (run, job, steps) for run, job in jobs
           if (steps := earlier_attempts.red_steps(job))}
    if not red:
        return 0, [f"OTHER_RUNS {len(others)} other run(s) of {sha[:7]}: no red {CORE}"]
    return 1, [earlier_attempts.command("error", f"{CORE} red on this commit",
                                        f"run {run['id']}, attempt {job.get('run_attempt')}: {job.get('conclusion') or 'failure'} in {', '.join(steps)} "
                                        f"({job.get('html_url')}). A red test is never run again to green, in no other run either: "
                                        "fix it in a new commit") for run, job, steps in red.values()]


def main(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument("--sha", required=True)
    parser.add_argument("--wait", type=int, default=WAIT)
    parser.add_argument("--core-only", action="store_true")
    parser.add_argument("--other-runs", type=int, metavar="RUN_ID")
    args = parser.parse_args(argv)
    if args.other_runs is not None:
        status, out = other_runs(args.sha, args.other_runs)
        print("\n".join(out))
        return status
    status, out = gate(lambda: [run for run in check_runs(args.sha) if not args.core_only
                                or earlier_attempts.of_core_linux(run.get("name"))], args.wait)
    print("\n".join(out))
    return status


if __name__ == "__main__":
    sys.exit(main())
