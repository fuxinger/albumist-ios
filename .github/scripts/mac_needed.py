#!/usr/bin/env python3
"""Does the run of a draft pull request still need a Mac?

Why (measured 22.12.2026 over the runs since 15.12.): 14 of the 20 finished Mac jobs of CI on pull requests, 619 of 960
Mac minutes, ran on a commit whose full UI run (ui.yml) tested the same once more. In 6 of the 14 the draft was marked
ready before the job had even asked for its Mac: GitHub decides the job's condition by the event, which still says
"draft". On 22.12. that job of #204 held a Mac for 47 minutes while the last group of the pull request's own full run
waited 38 minutes for one. The draft's smoke test had the same gap (BEFUNDE Z364).

Asked right before a Mac would be ordered: by ci.yml (job mac-needed, after the Linux checks) and by the plan of ui.yml's
smoke run. No Mac when, on this very commit,
- the pull request is ready for review by now: its full UI run tests everything these jobs test
  (test_workflows.py ReadyPullRequestTests), and only "UI verdict (full)" opens the merge; or
- the commit's message has the mark [linux]: the strand asks for the Linux checks only (after them it marks the pull
  request ready). [skip ci] starts nothing at all.
Anything else, also an unreadable answer or a newer head, orders the Mac as before: this never says that something was
tested, it only leaves a double out. A run that is not a draft's never asks.

Usage: mac_needed.py --pr <number> --sha <head sha of the event>
Environment: GH_TOKEN (contents and pull-requests: read), GITHUB_REPOSITORY, GITHUB_API_URL, GITHUB_OUTPUT
(needed=true|false, why=<text>).
"""
from __future__ import annotations

import argparse
import json
import os
import sys
import time
import urllib.request

MARK = "[linux]"


def api(path: str):
    """JSON of a REST call on this repository: twice at most, 20 s each, so that both questions end within the step's 2
    minutes. Its own call: importing another script would make every change of that script a change of the UI tests'
    harness (ui_groups.harness_files), with full Mac runs for it."""
    url = f"{os.environ.get('GITHUB_API_URL', 'https://api.github.com')}/repos/{os.environ['GITHUB_REPOSITORY']}/{path}"
    request = urllib.request.Request(url, headers={
        "Accept": "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28",
        "Authorization": f"Bearer {os.environ['GH_TOKEN']}"})
    for last in (False, True):
        try:
            with urllib.request.urlopen(request, timeout=20) as response:
                return json.loads(response.read())
        except (OSError, ValueError):
            if last:
                raise
            time.sleep(5)


def decide(pull: dict, commit: dict, sha: str) -> tuple[bool, str]:
    """(a Mac is needed, why) from the pull request and the commit as GitHub has them now."""
    if MARK in ((commit.get("commit") or {}).get("message") or "").lower():
        return False, f"the commit asks for the Linux checks only ({MARK})"
    if (pull.get("head") or {}).get("sha") != sha:
        return True, "a newer commit is the head of the pull request"
    if pull.get("draft") is False and pull.get("state") == "open":
        return False, "the pull request is ready for review by now, its full UI run tests this commit"
    return True, "the pull request is a draft"


def main(argv=None, call=api, env=os.environ) -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--pr", required=True, type=int)
    parser.add_argument("--sha", required=True)
    args = parser.parse_args(argv)
    try:
        needed, why = decide(call(f"pulls/{args.pr}"), call(f"commits/{args.sha}"), args.sha)
    except Exception as error:  # noqa: BLE001 - an unreadable answer never leaves a test out
        needed, why = True, f"unreadable ({error})".replace("\n", " ")
    print(f"MAC_NEEDED {'yes' if needed else 'no'}: {why}")
    if not needed:
        print(f"::notice title=No Mac for this draft::{why}")
    if output := env.get("GITHUB_OUTPUT"):
        with open(output, "a", encoding="utf-8") as f:
            f.write(f"needed={'true' if needed else 'false'}\nwhy={why}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
