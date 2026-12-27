#!/usr/bin/env python3
"""The account's five Mac places, given out by us (A211, BEFUNDE Z528).

Fuchs 24.12.2026, 00:41 and 02:08: "wir müssen den Github mac Runner Algorithmus knacken", "noch nciht zu Ende geknackt".
Measured on 420 requests of 22. to 24.12.2026 (sortly-review/bau-strecke/mac-warten): GitHub counts a request that WAITS as
one of the account's five Macs too. With fewer than five under way every second request had its Mac within 11.5 minutes; of
121 made with five or more under way 4 got one at once, and the others did not even start GitHub's 15 minutes. 74 of 194
requests of a build, a full run or CI stood behind five of our own, 64 of them only because of what could have waited: a
short proof was among the five in 62 of the 74, the stress pass in 44, the nightly run in 16.

So whatever can wait asks for a Mac only while there is a place nobody more important needs:
  - a short proof (mac-proof.yml, job "places", before its Mac job): `wait` below;
  - the night runs: conductor.py asks `taken` before it starts one.
A build for Fuchs, a full run of a ready pull request and CI ask at once, as always.

A place is free (`taken` says '') when
  1. nothing more important waits for a Mac: a TestFlight run or a full run of a ready pull request (mac_queue.queued_macs, so
     not a job its own run holds back; upload_mac.needed);
  2. fewer than MACS Mac jobs are under way, waiting ones included, and one more is kept free for the upload of a TestFlight
     run that has no Mac for it yet.
Proofs go in turn: one behind an older proof that still waits here waits for it.

Never blocks for ever and never fails the job: after LIMIT, or when it cannot say, the proof asks for its Mac as before A211
(a warning). An unreadable look counts as "wait". Linux, no secret, no Mac.

  python3 .github/scripts/mac_places.py wait     the job "places"
  python3 .github/scripts/mac_places.py show     who has the places now
Environment: GH_TOKEN, GITHUB_REPOSITORY, GITHUB_RUN_ID, GITHUB_API_URL, GITHUB_STEP_SUMMARY.
"""
from __future__ import annotations

import argparse
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mac_queue  # noqa: E402
import upload_mac  # noqa: E402

MACS = mac_queue.MACS
PROOF = "mac-proof.yml"
PLACES = "Mac place"  # the start of the waiting job's name
POLL = 120  # seconds between two looks: about ten calls each, of 1,000 an hour for all runs
LIMIT = 180 * 60  # seconds of waiting at most; the job has 195 minutes
STATUSES = ("in_progress", "queued")  # "pending" waits for its concurrency group and asks for no Mac


def active(get) -> list[dict]:
    """The runs of the workflows with a Mac job that are under way, oldest first."""
    runs = {}
    for status in STATUSES:
        for run in get("actions/runs", status=status, per_page=100).get("workflow_runs", []):
            if mac_queue.workflow(run) in mac_queue.MAC_WORKFLOWS:
                runs[run["id"]] = run
    return sorted(runs.values(), key=mac_queue.order)


def jobs_of(get, run: dict) -> list[dict]:
    return get(f"actions/runs/{int(run['id'])}/jobs", per_page=100).get("jobs", [])


def important(run: dict) -> bool:
    """A TestFlight run, or a run of a pull request or by a person that tests the app (not a short proof, not the night)."""
    name = mac_queue.workflow(run)
    if name == "testflight.yml":
        return True
    if name not in ("ui.yml", "ci.yml"):
        return False
    return not (run.get("event") == "schedule" or run.get("event") == "workflow_dispatch"
                and mac_queue.login(run.get("actor")).endswith("[bot]"))


def taken(get, need: int = 1, me: int | None = None) -> str:
    """Why a run that can wait should not ask for `need` Macs now, or '' when it may."""
    under, kept = 0, 0
    for run in active(get):
        if run["id"] == me:
            continue
        jobs = jobs_of(get, run)
        macs = [job for job in jobs if mac_queue.is_mac(job) and job.get("status") != "completed"]
        under += len(macs)
        release = mac_queue.workflow(run) == "testflight.yml"
        if important(run):
            waits = mac_queue.queued_macs(upload_mac.needed(jobs), release)
            if waits:
                return f"{mac_queue.workflow(run)} run {run['id']}: {waits[0]['name']} waits for a Mac"
        if release and not any(map(upload_mac.has_mac, jobs)) and not upload_mac.uploaded(jobs):
            kept = 1
    if under + kept + need > MACS:
        return f"{under} of {MACS} Macs under way{', one kept for the upload of a build' if kept else ''}"
    return ""


def before(get, me: int) -> str:
    """An older proof that still waits for a place, or ''."""
    for run in active(get):
        if run["id"] == me:
            return ""
        if mac_queue.workflow(run) == PROOF and any(
                (job.get("name") or "").startswith(PLACES) and job.get("status") != "completed" for job in jobs_of(get, run)):
            return f"proof {run['id']} is before this one"
    return ""


def say(line: str) -> None:
    print(line, flush=True)


def wait(get, me: int, sleep=time.sleep, clock=time.monotonic, limit: float = LIMIT, poll: float = POLL) -> str:
    """Waits for a place; returns why it went."""
    begun, told = clock(), None
    while True:
        try:
            why = before(get, me) or taken(get, me=me)
        except Exception as error:  # noqa: BLE001 - it can wait; LIMIT ends it
            why = f"unreadable ({type(error).__name__}: {error})"
        waited = clock() - begun
        if not why:
            return f"a place is free after {waited / 60:.0f} min"
        if waited + poll > limit:
            say(f"::warning title=Mac places::no place in {waited / 60:.0f} min ({why}); it asks for its Mac all the same")
            return f"time limit after {waited / 60:.0f} min: {why}"
        if why != told:
            say(f"MAC_PLACES waits: {why}")
            told = why
        sleep(poll)


def reader(max_calls: int):
    return mac_queue.Api(mac_queue.http_get, max_calls=max_calls)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("command", choices=["wait", "show"])
    if parser.parse_args(argv).command == "show":
        get = reader(100)
        for run in active(get):
            for job in jobs_of(get, run):
                if mac_queue.is_mac(job) and job.get("status") != "completed":
                    say(f"MAC_PLACES {job['status']:<11} {mac_queue.workflow(run)} {run['id']} {job['name']}")
        say(f"MAC_PLACES {taken(get) or 'a place is free'}")
        return 0
    went = wait(reader(1200), int(os.environ["GITHUB_RUN_ID"]))
    say(f"MAC_PLACES go: {went}")
    mac_queue.write(os.environ.get("GITHUB_STEP_SUMMARY"), [f"Mac place: {went}"])
    return 0


if __name__ == "__main__":
    sys.exit(main())
