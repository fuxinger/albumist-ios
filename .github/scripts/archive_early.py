#!/usr/bin/env python3
"""Can this TestFlight build be uploaded at all? Asked in its first job, before any Mac and any test (Z807).

Why: an app with an extension (the sun widget, E30-181) goes up from Linux only, with the archive a Mac of a pull request's full run built.
On 30.12.2026 run 52744275565 tested for nearly two hours, green, and found only at its last step that no Mac had built this app: another
pull request had come into main after that full run.

  python3 archive_early.py    job check (testflight.yml), not with the gate big (hidden_switches.py stops an extension there). Red when the
                              app holds an extension and either no Mac has built its archive and none is building it, or the run is to take
                              the Mac way, which takes no extension. Everything else is green: without an extension a Mac can build it.

Only an early word, no gate: the job release-linux looks again (archive_source.py find) and decides. So when GitHub or git gives no
answer here, this warns and lets the run go on.
Environment: LINUX ("true": this run may upload from Linux), GH_TOKEN (actions: read), GITHUB_REPOSITORY; a checkout with history.
"""
from __future__ import annotations

import datetime as dt
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import app_right  # noqa: E402
import archive_source  # noqa: E402
import mac_keep  # noqa: E402
import ui_groups  # noqa: E402

# In the last 13 full runs up to 31.12.2026 the Mac said 2 to 18 min before the verdict that it builds the archive, so a build that starts
# right after the merge finds it. Asked again all the same before a red: GitHub may name a new artifact late.
ASKED, PAUSE = 3, 45


def why_not(project: str, linux: bool, wanted, get, commits, repository: str, sleep=time.sleep,
            now=lambda: dt.datetime.now(dt.timezone.utc)) -> str | None:
    """Why this build could not be uploaded, None when nothing speaks against it. `wanted()`: the key of this checkout's archive."""
    held = app_right.extensions(project)
    if not held:
        print("ARCHIVE_EARLY no extension in the app: without an archive a Mac builds it")
        return None
    only = f"The app holds the extension {held[0]} and goes up from Linux only"
    if not linux:
        return f"{only}, but this run is to take the Mac way (its input way, or the variable LINUX_UPLOAD)."
    key = wanted()
    for left in reversed(range(ASKED)):
        busy = archive_source.under_way(key, get, now())  # first, as in archive_source.find
        found = archive_source.archive(key, get, commits, repository)
        if found or busy:
            print(f"ARCHIVE_EARLY key {key}: " + (f"run {found['run']} built it" if found else f"a Mac of run {busy} builds it now"))
            return None
        if left:
            sleep(PAUSE)
    return (f"{only}, and no Mac has built the archive of exactly this app (key {key[:12]}). Its tests would run for nothing. The archive comes "
            "from the full run of a pull request that has all of main in it; after its merge start the build again (docs/TESTFLIGHT.md, "
            "\"Ein Mac reicht\").")


def main() -> int:
    try:
        project = ui_groups.GitTree("HEAD").read("App/project.yml")
        if project is None:
            raise FileNotFoundError("App/project.yml is not in this commit")
        why = why_not(project, os.environ["LINUX"] == "true", archive_source.key,
                      lambda path: mac_keep.again(lambda: mac_keep.read(path), tries=2, pause=5), archive_source.Commits(),
                      os.environ["GITHUB_REPOSITORY"])
    except Exception as error:  # noqa: BLE001 - only an early word: release-linux looks again before the upload
        print(f"::warning title=Archive for the upload::not looked for early ({type(error).__name__}: {error})")
        return 0
    if why:
        print(f"::error title=Archive for the upload::{why}")
    return 1 if why else 0


if __name__ == "__main__":
    sys.exit(main())
