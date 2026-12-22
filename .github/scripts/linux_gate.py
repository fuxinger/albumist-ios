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
  same commit: a red test is fixed in a new commit, never re-run to green (CLAUDE.md).
- The quick checks (QUICK, about a minute) are awaited up to WAIT seconds, read every POLL
  seconds; the Linux core tests (8 to 15 min) count only when already done, so a Mac run is
  never held back by them. Open, missing or unreadable checks never block: the run goes on.
- Bounded (B5): the waiting is wall-clock time, reads included, and each read of the API is one
  try of at most READ_TIMEOUT seconds a page; an error lets the run go on at once. In all at most
  WAIT seconds plus one read, far under the step's 10 minutes (5 for the second call).
- Every page of the check runs is read (B4), at most PAGES; more than that counts as unreadable.

Usage: linux_gate.py --sha <head sha> [--wait seconds] [--core-only]
`--core-only`: only "Core tests (Linux)" (a full run by hand, whose verdict carries the merge gate's name).
Environment: GH_TOKEN, GITHUB_REPOSITORY, GITHUB_API_URL (as ui_evidence.py).
"""
import argparse
import json
import os
import sys
import time
import urllib.parse
import urllib.request

LINUX = ("App rules and strings", "SwiftLint", "Core tests (Linux)")
QUICK = ("App rules and strings", "SwiftLint")
CORE = "Core tests (Linux)"
RED = ("failure", "timed_out", "action_required")
# Says nothing about the commit: the run before it counts.
NO_RESULT = ("cancelled", "skipped", "stale")
WAIT = 240
POLL = 15
READ_TIMEOUT = 20
PAGES = 3


def newest(runs):
    """{(Linux check, its check suite for the core tests): its newest run with a result, or a newer run that is still
    going}. The newest is the highest id: GitHub numbers check runs in the order it creates them."""
    latest = {}
    for run in sorted(runs, key=lambda r: r.get("id") or 0, reverse=True):
        name = run.get("name")
        key = (name, (run.get("check_suite") or {}).get("id") if name == CORE else None)
        if name not in LINUX or key in latest:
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


def main(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument("--sha", required=True)
    parser.add_argument("--wait", type=int, default=WAIT)
    parser.add_argument("--core-only", action="store_true")
    args = parser.parse_args(argv)
    status, out = gate(lambda: [run for run in check_runs(args.sha) if not args.core_only or run.get("name") == CORE], args.wait)
    print("\n".join(out))
    return status


if __name__ == "__main__":
    sys.exit(main())
