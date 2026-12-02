#!/usr/bin/env python3
"""The UI groups boot their simulators while the UI build runs (BAU-LISTE B3, A103 Nr. 6; Fuchs 2.12.2026, 16:11:
"Kürzen zum Schluss?"). Measured in the full runs 46889634897, 46866312711 and 46848285102: a group's simulator needs
4.5 to 5 min (boot 150-165 s, photo access 40-65 s, status bar about 60 s) before its first test, and it started only
after the UI build (3.3 min), when the group needed the build job and got its Mac. Now a group asks for its Mac as
soon as the build has one, boots, and waits for the build in a step of its own.

Two waits, both for the job "UI build" of this run attempt (GET actions/runs/{id}/attempts/{n}/jobs: a job that a
re-run carried over is listed there with its result; in a TestFlight run the job of the called workflow, "UI flow /
UI build"):

  started  Job "UI build has a Mac" (Linux), which the groups need instead of the build: ends green once the build
           has a Mac (running) or has ended green, so no group asks for a Mac before its build has one. Else four
           groups could take the free Macs and wait for a build that waits for a Mac. Red when the build ended
           otherwise (no runner, failed, cancelled): then no group starts, as before.
  done     Step "Wait for the UI build" of a group, while its simulator boots: green once the build ended green; red
           when it ended otherwise (no test ran in this group, the build's own job says why).

Fails closed: a build job missing, more than one, or no readable answer until the limit ends the wait red. Both are
machinery for earlier_attempts.py (no test ran), and "UI build has a Mac" only waits (requeue_no_runner.py WATCHED:
its red never stops the restart of a build that got no runner). Each read is one try of at most READ_TIMEOUT seconds a
page. Prints UI_BUILD_WAIT lines: what it waited for, how long, how many reads (the job summary gets the same).

Usage: wait_build.py started|done [--limit seconds] [--poll seconds]
Environment: GH_TOKEN, GITHUB_REPOSITORY, GITHUB_RUN_ID, GITHUB_RUN_ATTEMPT, GITHUB_API_URL, GITHUB_STEP_SUMMARY.
"""
import argparse
import json
import os
import sys
import time
import urllib.parse
import urllib.request

BUILD = "UI build"
# Not started yet: GitHub's statuses of a job without a runner.
WAITING = ("queued", "waiting", "pending", "requested")
# started: the build may wait long for a Mac (GitHub cancels it after about 15 min without one, Z28; other jobs may
# hold every Mac for up to an hour); the job's own limit is 155 min. done: the build's limit is 30 min after its start.
LIMITS = {"started": 150 * 60, "done": 60 * 60}
# started: every second counts (the groups start after it); done: the boot takes longer than the build anyway.
POLLS = {"started": 10, "done": 30}
# After 10 min (the build waits for a Mac that other runs hold, or gets none, Z28) every 30 s: the token of a run
# shares 1,000 API calls an hour with every run of this repository (mac_queue.py, ui_evidence.py), so a wait of an
# hour reads about 160 times instead of 360.
SLOW_AFTER, SLOW_POLL = 10 * 60, 30
READ_TIMEOUT = 20
PAGES = 3


def build_jobs(jobs):
    """The UI build jobs among the jobs of one attempt: "UI build", or "<caller> / UI build" in a called workflow."""
    return [job for job in jobs if (job.get("name") or "").rsplit(" / ", 1)[-1] == BUILD]


def state(jobs, mode):
    """('wait' | 'go' | 'red', what) for the jobs of this attempt. `mode`: started or done."""
    found = [job for job in build_jobs(jobs) if job.get("conclusion") != "skipped"]
    if not found:
        return "red", f"no job \"{BUILD}\" in this run attempt"
    if len(found) > 1:
        return "red", f"{len(found)} jobs \"{BUILD}\" in this run attempt: {', '.join(j['name'] for j in found)}"
    job = found[0]
    status, conclusion = job.get("status"), job.get("conclusion")
    if status == "completed":
        if conclusion == "success":
            return "go", f"{job['name']} green (ended {job.get('completed_at') or '?'})"
        runner = "" if job.get("runner_name") or job.get("steps") else ", no runner"
        return "red", f"{job['name']} ended {conclusion}{runner}"
    if status in WAITING:
        return "wait", f"{job['name']} {status}"
    if mode == "started":
        return "go", f"{job['name']} has a Mac ({job.get('runner_name') or status}, since {job.get('started_at') or '?'})"
    return "wait", f"{job['name']} {status}"


def wait(mode, read, limit, poll, sleep=time.sleep, clock=time.monotonic):
    """(exit status, lines to print). `read()` gives the jobs of this run attempt; an error is one unreadable read."""
    start, reads, errors, last = clock(), 0, 0, ""
    while True:
        reads += 1
        try:
            verdict, what = state(read(), mode)
        except Exception as error:  # noqa: BLE001 - read again until the limit, then fail closed
            errors += 1
            verdict, what = "wait", f"unreadable ({error})"
        last = what
        waited = clock() - start
        counted = f"waited {waited:.0f} s, {reads} reads" + (f", {errors} unreadable" if errors else "")
        if verdict == "go":
            return 0, [f"UI_BUILD_WAIT {mode}: {what}; {counted}"]
        if verdict == "red":
            return 1, [f"UI_BUILD_WAIT {mode} red: {what}; {counted}",
                       f"::error title=UI build::{what}: no test ran here. The job \"{BUILD}\" of this run says why; "
                       "a build that got no runner is restarted with this job (ui-requeue.yml)."]
        if waited >= limit:
            return 1, [f"UI_BUILD_WAIT {mode} red: still {last} after {limit} s; {counted}",
                       f"::error title=UI build::no green \"{BUILD}\" within {limit // 60} min ({last}): no test ran "
                       "here."]
        sleep(min(poll if waited < SLOW_AFTER else max(poll, SLOW_POLL), limit - waited))


def attempt_jobs(timeout=READ_TIMEOUT, pages=PAGES):
    """Every job of this run attempt: one try a page, at most `pages` pages of 100."""
    api = os.environ.get("GITHUB_API_URL", "https://api.github.com")
    path = (f"{api}/repos/{os.environ['GITHUB_REPOSITORY']}/actions/runs/{os.environ['GITHUB_RUN_ID']}"
            f"/attempts/{os.environ.get('GITHUB_RUN_ATTEMPT') or 1}/jobs")
    jobs = []
    for page in range(1, pages + 1):
        request = urllib.request.Request(
            f"{path}?{urllib.parse.urlencode({'per_page': 100, 'page': page})}",
            headers={"Accept": "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28",
                     "Authorization": f"Bearer {os.environ['GH_TOKEN']}"})
        with urllib.request.urlopen(request, timeout=timeout) as response:
            answer = json.load(response)
        jobs += answer["jobs"]
        if len(jobs) >= answer["total_count"] or not answer["jobs"]:
            return jobs
    raise ValueError(f"more than {pages * 100} jobs")


def main(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", choices=sorted(LIMITS))
    parser.add_argument("--limit", type=int)
    parser.add_argument("--poll", type=int)
    args = parser.parse_args(argv)
    status, out = wait(args.mode, attempt_jobs, args.limit or LIMITS[args.mode], args.poll or POLLS[args.mode])
    print("\n".join(out))
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as f:
            f.write(out[0] + "\n")
    return status


if __name__ == "__main__":
    sys.exit(main())
