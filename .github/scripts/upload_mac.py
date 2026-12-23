"""The second request for the Mac that uploads (testflight.yml, jobs release, release-more and release-again; A209,
24.12.2026; Fuchs: "wir müssen den Github mac Runner Algorithmus knacken").

GitHub looks for a free Mac at once, after 5 and after 10 minutes, and gives a request up after 15 (1,076 requests from 1.
to 23.12.2026: 428 Macs in the first half minute, 64 between 5:00 and 5:20, 40 between 10:00 and 10:20). It draws lots: a
younger request got a Mac before an older one of ours in 81 cases, the oldest first in 47. After a look that found none, one
less than ten seconds later finds one in 3 to 9 of 100 cases, one 1.5 to 2.5 minutes later in 21, one 3.5 to 5 minutes later
in 28. So a second request belongs between the looks of the first, not beside it.

  python3 .github/scripts/upload_mac.py more   job release-more: waits until AFTER seconds after the first request and
                                               writes again=true to $GITHUB_OUTPUT when that one has no Mac yet

Which of two Macs uploads decides the step "Upload taken by this Mac" (an artifact name exists once). requeue_no_runner.py reads JOBS
and restarts both requests through the UI gate, so that the second one asks later than the first one again.

Environment: GH_TOKEN (actions: read), GITHUB_REPOSITORY, GITHUB_RUN_ID, GITHUB_RUN_ATTEMPT, GITHUB_OUTPUT.
"""
from __future__ import annotations

import argparse
import datetime as dt
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mac_keep  # noqa: E402

FIRST = "Archive and upload to TestFlight"
SECOND = f"{FIRST} (asked for once more)"
JOBS = (FIRST, SECOND)
AFTER = 150  # half of the five minutes between two looks


def seconds_since(moment: str | None, now: dt.datetime) -> float:
    return (now - dt.datetime.fromisoformat(moment.replace("Z", "+00:00"))).total_seconds() if moment else 0


def more(read_jobs, sleep=time.sleep, now=lambda: dt.datetime.now(dt.timezone.utc)) -> bool:
    """Whether to ask for a second Mac: the first request has none AFTER seconds after it was made. Also when GitHub does
    not say: a Mac that is not needed ends at once ("Upload taken by this Mac"), a missing one costs minutes."""
    def first() -> dict:
        try:
            return next((job for job in read_jobs() if job.get("name") == FIRST), {})
        except Exception as error:  # noqa: BLE001
            print(f"UPLOAD_MAC the jobs are unreadable ({error})", flush=True)
            return {}

    sleep(min(AFTER, max(0, AFTER - seconds_since(first().get("created_at"), now()))))
    status = first().get("status")
    again = status not in ("in_progress", "completed")
    print(f"UPLOAD_MAC after {AFTER} s: {FIRST} {status or 'unknown'}, {'asked for once more' if again else 'has its Mac'}", flush=True)
    return again


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("command", choices=["more"])
    parser.parse_args(argv)
    again = more(lambda: mac_keep.again(lambda: mac_keep.jobs_of(mac_keep.attempt()), tries=2, pause=5))
    mac_keep.output(again="true" if again else "false")
    return 0


if __name__ == "__main__":
    sys.exit(main())
