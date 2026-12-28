"""The second request for the Mac that uploads (testflight.yml, jobs release, release-more and release-again; A209,
24.12.2026; Fuchs: "wir müssen den Github mac Runner Algorithmus knacken"). Since A221 c (28.12.2026) this is the reserve: a
build whose archive a Mac of the full UI run made is signed and uploaded on Linux (release-linux), and no Mac is asked for.

GitHub looks for a free Mac at once, after 5 and after 10 minutes, and gives a request up after 15 (1,076 requests from 1.
to 23.12.2026: 428 Macs in the first half minute, 64 between 5:00 and 5:20, 40 between 10:00 and 10:20). It draws lots: a
younger request got a Mac before an older one of ours in 81 cases, the oldest first in 47. After a look that found none, one
less than ten seconds later finds one in 3 to 9 of 100 cases, one 1.5 to 2.5 minutes later in 21, one 3.5 to 5 minutes later
in 28. So a second request belongs between the looks of the first, not beside it.

  python3 .github/scripts/upload_mac.py more   job release-more: waits until AFTER seconds after the first request and
                                               writes again=true to $GITHUB_OUTPUT when that one has no Mac yet

  python3 .github/scripts/upload_mac.py mine   on the Mac, before the archive and again after it: mine=true when the
                                               upload is this job's, false when the other Mac began first

Of two Macs the one that began first in this attempt has the upload, also when it ended red: a red archive is never made up
for by the other one. That order comes from GitHub's list of the jobs, not from an artifact's name: GitHub takes the same
name twice in one run (probe 24.12.2026). requeue_no_runner.py restarts both requests through the UI gate, so that the
second one asks later than the first one again, and nothing but the tag once the build is uploaded.

Environment: GH_TOKEN (actions: read), GITHUB_REPOSITORY, GITHUB_RUN_ID, GITHUB_RUN_ATTEMPT, GITHUB_JOB, GITHUB_OUTPUT.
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
LINUX = "Sign on Linux and upload to TestFlight"  # release-linux (A221 c): it asks for no Mac, and once it uploaded the two above are skipped
SENDS, HANDS_OVER = "Upload sent to Apple", "Upload handed to a Mac"  # its steps: the one that sends, and "Apple certainly has nothing"
APPLE = "Apple's answer to the build"
IDS = {"release": FIRST, "release-again": SECOND}  # GITHUB_JOB, the names above (test_upload_mac.py checks them)
UPLOAD_STEP = "Upload to TestFlight"
AFTER = 150  # half of the five minutes between two looks


def seconds_since(moment: str | None, now: dt.datetime) -> float:
    return (now - dt.datetime.fromisoformat(moment.replace("Z", "+00:00"))).total_seconds() if moment else 0


def more(read_jobs, sleep=time.sleep, now=lambda: dt.datetime.now(dt.timezone.utc)) -> bool:
    """Whether to ask for a second Mac: the first request has none AFTER seconds after it was made. Also when GitHub does
    not say: a Mac that is not needed ends at once (`mine`), a missing one costs minutes."""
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


def has_mac(job: dict) -> bool:
    """Whether this job asks for the upload's Mac and got one in its attempt. A job that waits or was given up has the runner 0
    (and a started_at all the same: never a Mac, whatever its runner says); a result taken over from an earlier attempt began before GitHub listed it in this one."""
    return (job.get("name") in JOBS and bool(job.get("runner_id"))
            and (job.get("status") == "in_progress"
                 or (job.get("status") == "completed" and (job.get("started_at") or "") >= (job.get("created_at") or ""))))


def holder(jobs: list[dict]) -> str | None:
    """The job of this attempt whose upload it is: the one that began first; in the same second the first request."""
    return min((job for job in jobs if has_mac(job)), key=lambda job: (job["started_at"], JOBS.index(job["name"])), default={}).get("name")


def needed(jobs: list[dict]) -> list[dict]:
    """The jobs without the request that nobody needs any more: once one of the two has its Mac, the other one waits for nothing."""
    return [job for job in jobs if job.get("name") not in JOBS or has_mac(job)] if any(map(has_mac, jobs)) else jobs


def uploaded(jobs: list[dict]) -> bool:
    """Whether one of these jobs (of any attempts) uploaded the build."""
    return any(step.get("name") == UPLOAD_STEP and step.get("conclusion") == "success"
               for job in jobs if job.get("name") in (*JOBS, LINUX) for step in job.get("steps") or [])


def unclear(attempts: list[list[dict]]) -> bool:
    """Whether Linux sent the build in one of these attempts (oldest first) and does not know what became of it, or Apple refused it.
    The newest time it sent decides: a hand-over that came before it reached that step says nothing about the time before."""
    for jobs in reversed(attempts):
        for job in jobs:
            steps = {step.get("name"): step.get("conclusion") for step in job.get("steps") or []}
            if job.get("name") == LINUX and steps.get(SENDS) not in (None, "skipped"):
                return not (steps[SENDS] == "success" and "success" in (steps.get(HANDS_OVER), steps.get(UPLOAD_STEP)))
    return False


def only_the_other_mac_missing(red: list[dict], jobs: list[dict]) -> bool:
    """Whether the attempt with these jobs uploaded the build and nothing but the request that was not needed is red."""
    return uploaded(jobs) and all(job.get("name") in JOBS and not job.get("runner_id") for job in red)


def mine(read_attempt, me: str, attempt: int, tries: int = 6, pause: float = 10, sleep=time.sleep) -> bool:
    """Whether the upload is this job's. Raises when GitHub does not list this job on its Mac, or when a Mac of this run
    uploaded the build already."""
    for left in reversed(range(tries)):
        jobs = read_attempt(attempt)
        if any(job.get("name") == me and has_mac(job) for job in jobs):
            break
        if not left:
            raise LookupError(f"GitHub does not list {me} on its Mac")
        sleep(pause)
    first = holder(jobs)
    if first != me:
        print(f"UPLOAD_MAC not needed: {first} began before {me}", flush=True)
        return False
    attempts = [jobs if n == attempt else read_attempt(n) for n in range(1, attempt + 1)]
    if any(map(uploaded, attempts)):
        raise LookupError("this run uploaded the build already; without its tag re-run only the job \"Tag the TestFlight build\"")
    if unclear(attempts):
        raise LookupError("Linux sent this build already, and Apple refused it or has not said that it has it (or the app sends its report and "
                          "had not exactly one internal tester): the same number never goes twice. linux-upload.yml, step check, shows Apple's "
                          "state; start a new run")
    print(f"UPLOAD_MAC the upload is with {me}", flush=True)
    return True


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("command", choices=["more", "mine"])
    if parser.parse_args(argv).command == "mine":
        try:
            yes = mine(lambda n: mac_keep.again(lambda: mac_keep.jobs_of(n)), IDS[os.environ["GITHUB_JOB"]], mac_keep.attempt())
        except Exception as error:  # noqa: BLE001 - nothing is uploaded without knowing
            print(f"::error title=Upload::{type(error).__name__}: {error}")
            return 1
        mac_keep.output(mine="true" if yes else "false")
        return 0
    again = more(lambda: mac_keep.again(lambda: mac_keep.jobs_of(mac_keep.attempt()), tries=2, pause=5))
    mac_keep.output(again="true" if again else "false")
    return 0


if __name__ == "__main__":
    sys.exit(main())
