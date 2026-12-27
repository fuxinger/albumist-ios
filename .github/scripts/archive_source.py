#!/usr/bin/env python3
"""Which unsigned archive belongs to a build (A221 c, E30-170): the Mac of the full run that tested the app builds it too.

ui.yml's Macs leave the archive as the artifact unsigned-app-<app fingerprint> (mac_keep.py, archive) and say archive-begun-<app
fingerprint> before they start. The fingerprint is ui_groups.app_fingerprint, everything that goes into the app: the UI gate
asks for green groups of exactly this fingerprint, so the app that was tested, the archive and main's commit are the same app.

  python3 archive_source.py find      job release-linux (testflight.yml), before any key is there: outputs run, name and commit
                                      of the archive for this checkout's app; found=false when there is none. Waits while a Mac is
                                      building it, WAIT_MINUTES at most. Never red: without an archive the Mac way builds.

An archive counts only when GitHub says that it comes from a run of ui.yml for a pull request of this repository, and when git
says that the merge commit of that run holds exactly this app. unsigned_archive.py then asks for the same commit in its list.
Environment: GH_TOKEN (actions: read), GITHUB_REPOSITORY, GITHUB_OUTPUT; a checkout with history (ui_evidence.Verifier).
"""
from __future__ import annotations

import datetime as dt
import os
import sys
import time
import urllib.parse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mac_keep  # noqa: E402
import ui_evidence  # noqa: E402
import ui_groups  # noqa: E402

ARCHIVE, BEGUN = "unsigned-app-", "archive-begun-"
UI = ".github/workflows/ui.yml"
# An archive takes 7 to 14 min on a Mac of its own (testflight.yml, 23. to 25.12.2026; 11.9 in the proof), its step ends after 30.
WAIT_MINUTES, POLL = 30, 30


def app(cwd: str = ui_groups.ROOT) -> str:
    return ui_groups.app_fingerprint(ui_groups.GitTree("HEAD", cwd))


def kept(name: str, get) -> list[dict]:
    """This repository's own artifacts of that name that are still there, newest first."""
    listed = get(f"actions/artifacts?name={urllib.parse.quote(name)}&per_page=100")["artifacts"]
    own = [a for a in listed if a.get("name") == name and not a.get("expired")
           and (a.get("workflow_run") or {}).get("repository_id") == (a.get("workflow_run") or {}).get("head_repository_id", 0)]
    return sorted(own, key=lambda a: a["created_at"], reverse=True)


def merge_commit(run: dict, repository: str) -> str | None:
    """The merge commit a run of ui.yml for a pull request of this repository tested; None for every other run."""
    if (str(run.get("path")).split("@")[0] != UI or run.get("event") != "pull_request"
            or (run.get("head_repository") or {}).get("full_name") != repository):
        return None
    found = ui_evidence.MERGE.match(run.get("display_title") or "")
    return found[1] if found else None


def archive(wanted: str, get, verifier, repository: str) -> dict | None:
    """The newest archive of the app `wanted`, once GitHub and git agree that it is one."""
    for artifact in kept(ARCHIVE + wanted, get):
        run = artifact["workflow_run"]["id"]
        commit = merge_commit(get(f"actions/runs/{run}"), repository)
        have = verifier.app(commit) if commit else None
        if have == wanted:
            return {"found": "true", "run": run, "name": artifact["name"], "commit": commit}
        print(f"ARCHIVE_SOURCE run {run} not taken: {f'its commit holds the app {str(have)[:12]}' if commit else 'no run of a pull request here'}")
    return None


def under_way(wanted: str, get, now: dt.datetime) -> str | None:
    """The run whose Mac builds this archive now: it said so less than WAIT_MINUTES ago and has not ended."""
    for artifact in kept(BEGUN + wanted, get):
        age = (now - dt.datetime.fromisoformat(artifact["created_at"].replace("Z", "+00:00"))).total_seconds() / 60
        run = artifact["workflow_run"]["id"]
        if age < WAIT_MINUTES and get(f"actions/runs/{run}").get("status") != "completed":
            return str(run)
    return None


def find(wanted: str, get, verifier, repository: str, sleep=time.sleep, now=lambda: dt.datetime.now(dt.timezone.utc)) -> dict:
    """The outputs of `find`. Asked again only while a Mac builds the archive, so it ends WAIT_MINUTES after that Mac began."""
    while True:
        busy = under_way(wanted, get, now())  # first: an archive that arrives between the two questions is seen
        found = archive(wanted, get, verifier, repository)
        if found or not busy:
            print(f"ARCHIVE_SOURCE app {wanted[:12]}: " + (f"run {found['run']} built it" if found else "no Mac has built it"), flush=True)
            return found or {"found": "false"}
        print(f"ARCHIVE_SOURCE app {wanted[:12]}: a Mac of run {busy} builds it now", flush=True)
        sleep(POLL)


def main() -> int:
    if sys.argv[1:] != ["find"]:
        print(__doc__)
        return 2
    out = {"found": "false"}
    try:
        out = find(app(), lambda path: mac_keep.again(lambda: mac_keep.read(path)), ui_evidence.Verifier(), os.environ["GITHUB_REPOSITORY"])
    except Exception as error:  # noqa: BLE001 - without an answer there is no archive, and the Mac way builds one
        print(f"::warning title=Unsigned archive::{type(error).__name__}: {error}")
    mac_keep.output(**out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
