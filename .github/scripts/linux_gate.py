#!/usr/bin/env python3
"""No Mac for a commit whose Linux checks are already red (A71, Fuchs 30.11.2026: "rote Läufe
sollten vermieden werden. Zumindest die langen").

Called by the plan job of ui.yml for a pull request, before any Mac job. Reads the check runs of
the pull request's head commit: when one of the Linux checks (LINUX) has failed, the plan fails,
so no UI build, no group and no macOS job starts and the verdict is red at once instead of after
an hour on the Macs. The quick ones (QUICK, about a minute) are awaited up to WAIT seconds; the
Linux core tests (about 10 min) count only when already done, so a Mac run is never held back
by them. Pending, missing or unreadable checks never block: then the run goes on as before.

Usage: linux_gate.py --sha <head sha> [--wait seconds]
Environment: GH_TOKEN, GITHUB_REPOSITORY, GITHUB_API_URL (as ui_evidence.py).
"""
import argparse
import sys
import time

import ui_evidence

LINUX = ("App rules and strings", "SwiftLint", "Core tests (Linux)")
QUICK = ("App rules and strings", "SwiftLint")
RED = ("failure", "timed_out", "action_required")
WAIT = 240


def judge(runs):
    """(red names, quick names still pending) from the check runs of one commit."""
    red, pending = set(), set()
    for run in runs:
        name = run.get("name")
        if name not in LINUX:
            continue
        if run.get("status") == "completed":
            if run.get("conclusion") in RED:
                red.add(name)
        elif name in QUICK:
            pending.add(name)
    return sorted(red), sorted(pending)


def gate(read, wait=WAIT, sleep=time.sleep):
    """Exit status and lines to print. `read()` gives the check runs of the commit."""
    waited = 0
    while True:
        try:
            red, pending = judge(read())
        except Exception as error:  # noqa: BLE001 - never block a run on the API
            return 0, [f"LINUX_GATE unreadable ({error}): the run goes on"]
        if red:
            names = ", ".join(red)
            return 1, [f"LINUX_GATE red: {names}",
                       f"::error title=Linux checks red::{names} failed on this commit: no Mac run "
                       "(fix it on Linux first, A71)"]
        if not pending or waited >= wait:
            note = f", still running after {waited} s: {', '.join(pending)}" if pending else ""
            return 0, [f"LINUX_GATE green or pending{note}: the run goes on"]
        sleep(30)
        waited += 30


def main(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument("--sha", required=True)
    parser.add_argument("--wait", type=int, default=WAIT)
    args = parser.parse_args(argv)

    def read():
        return ui_evidence.api(f"commits/{args.sha}/check-runs", per_page=100)["check_runs"]

    status, out = gate(read, args.wait)
    print("\n".join(out))
    return status


if __name__ == "__main__":
    sys.exit(main())
