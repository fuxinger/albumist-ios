"""The clock for the night runs (A72, Fuchs 30.11.2026 "Ok"; BEFUNDE Z29, Z43). For conductor.yml:
Linux, no secret, no Mac.

Why: GitHub started every schedule of this repository hours late (24.11. to 30.11.: 4.4 to 12.8
hours), and on 1.12.2026 it started some not at all: the daily build (03:30 UTC), the UI night run
(02:10) and the hourly measuring schedule of conductor.yml (merged about 07:05 UTC, no run by 18:40
UTC) never ran; the nightly run (01:00) came at 16:51 UTC. GitHub's documentation says so: under
high load a schedule is delayed, and some runs are dropped. So the night runs took Macs by day and
the daily build was missing. A schedule cannot even serve as a pulse.

How: this script is the clock. One run of conductor.yml sleeps until the next slot of TIMETABLE,
starts that workflow on main (workflow_dispatch with the run's own token, as daily-build.yml starts
TestFlight), and so on, for at most HOP_MINUTES; then conductor.yml starts its own next run (input
since) and ends. A chain of runs, one at a time (concurrency group "conductor"). A push to main and
conductor.yml's own hourly schedule (when GitHub starts it) start the chain again if it broke;
both only wait in the group while the chain runs, and the newest waiting run replaces the others.

  python3 .github/scripts/conductor.py run [--since ISO]
      Runs the clock for one hop and writes since=<ISO> (the time up to which it checked) to
      $GITHUB_OUTPUT, for the next run. Red (exit 1) when a slot was missed (no run of its
      workflow within its window, CONDUCTOR_MISSED) or a start failed (CONDUCTOR_ERROR).
  python3 .github/scripts/conductor.py plan [--now ISO]
      Prints the slots of the last and next day and whether each ran; starts nothing.

A slot counts as done when its workflow has a run on main created at or after the slot's time that
GitHub's schedule started (event schedule) or a workflow started (workflow_dispatch by
github-actions[bot], as this clock does); a run by hand does not count, so a test run by hand at
night never makes the clock skip a night. While a slot's window is open (LATE_MINUTES after its
time) and its workflow has no such run, the clock starts it. If the run list cannot be read, the
clock starts blind only a slot that came due since its last check (a missing night costs more than
a doubled one; each night workflow waits in its own concurrency group) and looks again after
RETRY_MINUTES. A start (POST) is never sent twice for one call: the next look decides.

Night runs give way to pull requests (E30-22 with E30-31 (1), Fuchs 2.12.2026) and to a TestFlight run (E30-121, Fuchs
23.12.2026: on 21.12. the upload of run 50925747529 waited 18.7 minutes for a Mac beside night runs). When a Mac job of
such a run has waited PR_WAIT_SECONDS for a Mac, the clock holds back night starts and cancels its own newest running night run
(one per look; only a run it started itself, read again before the cancel: `own`; never the daily build, never a
TestFlight run). A cancelled run is not done: the slot starts again in a gap of its window, at most MAX_RESTARTS times,
and a window that closes without a finished run is CONDUCTOR_MISSED. After the cancel the clock reads the run's finished
jobs and logs (a running job's log is not served, HTTP 404): a red that stood before the cancel stays red
(CONDUCTOR_NIGHT_RED), anything else is no result, never green. While a night run of the clock runs, it looks every
RETRY_MINUTES.

The night stress pass of 10,000 photos is the stress pass of every TestFlight run of the big and the small gate (Z128,
audit C-FND06-03, 7.12.2026; the fast and the owner gate run none, second review K3): the same key stress-10000-15 for
the same commit, and ui-stress.yml reuses a green pass of its key without a Mac. On 7.12. Build 65's run 47719549258
(from 00:00 UTC) and the clock's 47723915218 (00:40) tested the same key side by side: 53 Mac minutes for nothing. So
the clock reads the TestFlight runs on main's current commit (testflight_beside): while the newest one's stress pass has
not ended, the night pass waits, TWIN_MARGIN_MINUTES before its window closes at the latest (a missing night costs more
than a doubled one); once a pass ended green, the night pass starts and reuses it. Such a start needs no Mac, so it does
not give way to pull requests (second review M1, 9.12.2026): no hold, and no cancel while it holds no Mac and waits for
none (a pass that runs after all is cancelled as any night run). Past that wait without a green pass it gives way as
any night run. An unreadable TestFlight list holds nothing. The Sunday pass of 50,000 photos is another key, never waits.

The five Mac places (A211, BEFUNDE Z528, 24.12.2026): GitHub counts a request that waits as one of the account's five Macs
too, so a night run started beside a build took places the build needed (24.12., 01:00 UTC). A night run now starts only when
nothing more important waits for a Mac and its own Macs (Slot.macs) still fit into the five (mac_places.taken, CONDUCTOR_HOLD),
until TWIN_MARGIN_MINUTES before its window closes; then it starts all the same. That also puts the night in a row by itself.

Nights without a change (E30-121, Fuchs 23.12.2026: 7 of 21 nights since 2.12. had no new commit on main). A slot with
`unchanged` is left out when main was, at the slot's time, still the very commit its last night run ended green on
(main_unchanged): CONDUCTOR_UNCHANGED, neither started nor missed. Only a green counts, only the newest night run that
ended, and only for UNCHANGED_DAYS, so what changes without a commit (the date, GitHub's Mac image) is still tested once a
week. Anything unreadable starts the run as before. The stress pass is not among them: ui-stress.yml reuses its green by
itself.

Jobs without a Mac (E30-113, Fuchs 22.12.2026). GitHub starts ui-requeue.yml for no run that this clock or another
workflow started, so a night run that got no Mac stayed without a result. While the clock sleeps it looks for such runs
every RETRY_MINUTES and restarts them under the same rules (requeue_no_runner.sweep). That look never raises and never
counts as a problem of the clock.

Environment: GH_TOKEN, GITHUB_REPOSITORY, GITHUB_API_URL, GITHUB_OUTPUT, GITHUB_STEP_SUMMARY.
"""
from __future__ import annotations

import argparse
import dataclasses
import http.client
import datetime as dt
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import earlier_attempts  # noqa: E402
import kurzbefund  # noqa: E402
import mac_places  # noqa: E402
import mac_queue  # noqa: E402
import upload_mac  # noqa: E402
import requeue_no_runner  # noqa: E402
import ui_evidence  # noqa: E402

API = os.environ.get("GITHUB_API_URL", "https://api.github.com")
BOT = "github-actions[bot]"
UTC = dt.timezone.utc
# One run sleeps at most this long, then hands over to the next run (a GitHub-hosted job may run
# 6 hours; conductor.yml gives the step HOP_MINUTES + 15 and the job HOP_MINUTES + 55).
HOP_MINUTES = 290
# Second review R1 (2): after a red check or an unreadable run list the clock looks again this soon,
# not only at the next slot.
RETRY_MINUTES = 5
# rest_and_look: the seconds a look for jobs without a Mac may need, its own SWEEP_SECONDS (60) and one last answer of
# GitHub's at its slowest (ui_evidence.api: three tries of 60 s each and 15 s between them). If the restart after such an
# answer takes its whole minute as well, a night run starts up to 45 s late (its window is hours). Under RETRY_MINUTES,
# so it also looks while a night run runs.
LOOK_NEEDS = 270
# Second review R1 (9): catching up after a broken chain starts one slot later than this at a time
# (the next after RETRY_MINUTES), so five Mac workflows (seven Mac jobs since A176) do not ask for the account's
# five Macs at once.
STAGGER_MINUTES = 10
# A run created this long before its slot still counts for it (clock skew between GitHub's API and
# the runner; second review R1 (4)).
SKEW_MINUTES = 10
# E30-22 (2.12.2026): a pull request's Mac job that waited this long for a Mac makes night runs give way (any wait
# already holds night starts back). An estimate, not measured: GitHub may take 120 s to list Mac jobs (mac_queue.SETTLE).
PR_WAIT_SECONDS = 180
# E30-121: a slot is left out for an unchanged main only while its last green night run is younger than this (six nights: with
# the seventh it runs again, whatever main did).
UNCHANGED_DAYS = 6.5
MAIN_STEPS = 40  # merges to main after the slot that main_unchanged walks back; more start the run
# E30-22: a slot whose runs were all cancelled starts again at most this often (no endless cancel and restart).
MAX_RESTARTS = 2
# Z128: the night stress pass waits for a TestFlight run of the same commit at most until this long before its window
# closes; then it starts (ui-stress.yml reuses a green pass of the same key, or tests). Several looks of RETRY_MINUTES fit.
TWIN_MARGIN_MINUTES = 30
# Z128, second review K3 (9.12.2026): TestFlight runs without a stress pass, by their names (testflight.yml run-name): the
# fast gate runs none (job stress), the owner gate no test job. A run of the big gate keeps the workflow's name.
NO_STRESS_PASS = ("TestFlight fast build", "TestFlight owner build")
# The stress pass of a TestFlight run as GitHub names its job (testflight.yml job stress "Stress pass" calls ui-stress.yml,
# job stress), with the key of the night pass (ui_evidence.stress_group). A skipped job carries no key and proves nothing.
TWIN_PASS = "Stress pass / UI stress 10000 photos [stress-10000-15 "
TWIN_PLAN = "Stress pass / Stress plan (key, reuse)"  # its plan; ended without the pass job: this run tests none
TWIN_CALLER = "Stress pass"  # testflight.yml's job that calls ui-stress.yml
TWIN_RUNS = 3  # TestFlight runs of main's commit whose jobs are read, newest first (one call each)
# E30-31 (1): a red test in a Swift log (Swift Testing "✘ Test x() recorded an issue" or "failed after"; XCTest on
# Linux "Test Case 'x' failed ("); a test whose name only holds "failed" ("◇ Test failedStep() started.") is none.
SWIFT_RED = re.compile(r"✘ Test .+ (?:recorded an issue|failed after)|Test Case '[^']+' failed \(")
# A report of the Thread Sanitizer, as it prints one; not the bare "ThreadSanitizer:" of a step's own script, which GitHub
# writes into the log too (second review of A189, M4).
RACE_IN_LOG = re.compile(r"(?:WARNING|SUMMARY|FATAL|ERROR): ThreadSanitizer: ")
UI_GROUP_IN_LOG = re.compile(r"UI_(?:PASS|VERDICT|RESULT) ([a-z0-9-]+)[ :]")
DAILY = (0, 1, 2, 3, 4, 5, 6)  # Python's weekday(): Monday 0 ... Sunday 6


@dataclasses.dataclass(frozen=True)
class Slot:
    workflow: str
    time: str  # HH:MM UTC, as the cron lines it replaces (cron has no time zones)
    days: tuple = DAILY  # weekdays (UTC) of the slot
    inputs: tuple = ()  # (name, value) pairs for workflow_dispatch
    late: int = 180  # minutes after the slot in which it may still start
    yields: bool = True  # E30-22: gives way to pull requests (not the daily build, whose TestFlight run goes on)
    twin: bool = False  # Z128: the same pass as a TestFlight run's stress pass; waits for one on the same commit
    macs: int = 1  # A211: the Macs it asks for at once
    unchanged: bool = False  # E30-121: left out while main is the commit its last night run ended green on
    # What a cancelled run of the slot is: "restart" (it gave way: again in a gap of the window), "missed" (no result, and no
    # second run either: red when the window closes) or "done" (a cancel by hand stands: no second TestFlight run).
    cancelled: str = "restart"

    def at(self, day: dt.date) -> dt.datetime:
        hour, minute = map(int, self.time.split(":"))
        return dt.datetime(day.year, day.month, day.day, hour, minute, tzinfo=UTC)


# The night runs, at the times of the cron lines they replace (all use a Mac), and the morning's
# numbers (Linux). asc-feedback.yml (Linux, 06:00) keeps its own schedule: late it costs no Mac.
TIMETABLE = (
    # 23:30 UTC = 00:30 in Berlin in winter: SwiftLint and Periphery on main (code-checks.yml).
    Slot("code-checks.yml", "23:30", unchanged=True),
    # 00:40 UTC: the stress pass; Sunday the full 50,000 photos, the other nights 10,000 (reused
    # when main has a green one), as the two cron lines of ui-stress.yml did. The 10,000 pass is the
    # one every TestFlight run of the big and small gate runs too (twin, Z128).
    Slot("ui-stress.yml", "00:40", (6,), (("night", "true"), ("photos", "50000"), ("minutes", "45"))),
    Slot("ui-stress.yml", "00:40", (0, 1, 2, 3, 4, 5), (("night", "true"), ("photos", "10000"), ("minutes", "15")),
         twin=True),
    # 01:00 UTC: clean build and all app tests on main (nightly.yml).
    Slot("nightly.yml", "01:00", macs=4, unchanged=True),
    # 01:10 UTC: Thread Sanitizer on Linux (sanitize.yml, no Mac: it never gives way). Until 23.12.2026 only a part of
    # nightly.yml, which a waiting pull request cancels; since A189 (E30-125) no build of the owner's runs it any more, so the
    # night has to: a cancelled one is no result, and it is said (BEFUNDE Z450). It does not start again: a second run could
    # end green over a data race the first one had found, and the clock looks only at the runs it cancelled itself.
    Slot("sanitize.yml", "01:10", yields=False, unchanged=True, cancelled="missed"),
    # 01:30 UTC: CodeQL Swift (codeql.yml).
    Slot("codeql.yml", "01:30", unchanged=True),
    # 02:10 UTC: the UI night run, large library (ui.yml with night, the same run as its schedule).
    Slot("ui.yml", "02:10", inputs=(("night", "true"),), macs=mac_places.MACS, unchanged=True),
    # 03:30 UTC = 04:30 in Berlin in winter: the daily TestFlight build (daily-build.yml decides
    # whether there is something new). Its window is longer: until 09:30 UTC the build is still
    # there in the morning.
    Slot("daily-build.yml", "03:30", late=360, yields=False, cancelled="done"),
    # 07:00 UTC: the numbers of the morning report (08:45 in Berlin) and of the weekly KPI (Thursday
    # 07:10 UTC; BAU-LISTE B2 #9, kennzahl.yml): Linux, no Mac, so it never gives way.
    Slot("kennzahl.yml", "07:00", (0, 1, 2, 4, 5, 6), (("days", "1"),), yields=False, cancelled="done"),
    Slot("kennzahl.yml", "07:00", (3,), (("days", "7"),), yields=False, cancelled="done"),
)


class ApiError(RuntimeError):
    pass


def api(path: str, method: str = "GET", body: dict | None = None, **params):
    """JSON of a REST call on this repository ({} for an empty answer, as a dispatch's 204)."""
    repo = os.environ["GITHUB_REPOSITORY"]
    url = f"{API}/repos/{repo}/{path}" + ("?" + urllib.parse.urlencode(params) if params else "")
    data = json.dumps(body).encode() if body is not None else None
    request = urllib.request.Request(url, data=data, method=method, headers={
        "Accept": "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28",
        "Authorization": f"Bearer {os.environ['GH_TOKEN']}", "Content-Type": "application/json"})
    last = None
    for attempt in range(4):
        try:
            with urllib.request.urlopen(request, timeout=60) as response:
                raw = response.read()
                return json.loads(raw) if raw else {}
        except urllib.error.HTTPError as error:
            last = error
            if error.code < 500 and error.code != 429:
                break  # asking again gives the same answer
            if method != "GET":
                break  # R2 K3: a start may have arrived; the next look at the run list decides
        # OSError covers URLError, TimeoutError and a reset connection; HTTPException a response
        # cut off (RemoteDisconnected, IncompleteRead), which urllib passes on unwrapped (R1 (2)).
        except (OSError, http.client.HTTPException, ValueError) as error:
            last = error
            if method != "GET":
                break  # R2 K3: as above, never a second start for one answer cut off
        time.sleep(10 * (attempt + 1))
    raise ApiError(f"{method} {path}: {last}")


def parse_time(text: str) -> dt.datetime:
    return dt.datetime.fromisoformat(text.replace("Z", "+00:00")).astimezone(UTC)


def iso(moment: dt.datetime) -> str:
    return moment.astimezone(UTC).strftime("%Y-%m-%dT%H:%M:%SZ")


def occurrences(start: dt.datetime, end: dt.datetime, table=TIMETABLE):
    """(slot, time) of every slot with start <= time <= end, in time order."""
    found = []
    day = start.date() - dt.timedelta(days=1)
    while day <= end.date():
        for slot in table:
            moment = slot.at(day)
            if day.weekday() in slot.days and start <= moment <= end:
                found.append((slot, moment))
        day += dt.timedelta(days=1)
    return sorted(found, key=lambda pair: (pair[1], pair[0].workflow))


def counts(run: dict) -> bool:
    """A run that GitHub's schedule or a workflow (this clock) started on main; not one by hand."""
    if run.get("head_branch") not in (None, "main"):
        return False
    if run.get("event") == "schedule":
        return True
    return run.get("event") == "workflow_dispatch" and (run.get("actor") or {}).get("login") == BOT


def ran(runs: list[dict], moment: dt.datetime, gone: bool = False) -> dict | list | None:
    """The first counting run created at or after the slot's time that was not cancelled, or None (E30-31 (1): a
    run that gave way is not done). gone=True: the list of its cancelled counting runs instead."""
    found = [run for run in sorted(runs, key=lambda r: r["created_at"]) if counts(run)
             and parse_time(run["created_at"]) >= moment - dt.timedelta(minutes=SKEW_MINUTES)]
    if gone:
        return [run for run in found if run.get("conclusion") == "cancelled"]
    return next((run for run in found if run.get("conclusion") != "cancelled"), None)


def decide(now: dt.datetime, since: dt.datetime, runs_of) -> list[tuple]:
    """What to do now: a list of (action, slot, time, detail), action "start", "done", "missed" or
    "unknown". runs_of(workflow) gives its runs on main (or raises ApiError). A slot whose window
    is open and that has no counting run is started; a slot whose window closed after `since` and
    up to now without a counting run was missed (each one is reported once along the chain). When
    the runs cannot be read, only a slot that came due after `since` is started blind (a slot the
    last check already saw was started then, or was there: second review R1 (4)); the others are
    "unknown" and looked at again soon. A cancelled run is not done (E30-31 (1)): its slot starts again while its window
    is open, at most MAX_RESTARTS times, and is missed when the window closes without another run (E30-22)."""
    actions = []
    earliest = min(since, now) - dt.timedelta(minutes=max(s.late for s in TIMETABLE))
    for slot, moment in occurrences(earliest - dt.timedelta(minutes=1), now):
        deadline = moment + dt.timedelta(minutes=slot.late)
        window_open = now < deadline
        closed_now = since < deadline <= now
        if not window_open and not closed_now:
            continue
        try:
            runs = runs_of(slot.workflow)
            run = ran(runs, moment)
        except ApiError as error:
            if window_open and moment > since:
                actions.append(("start", slot, moment, f"runs unreadable ({error}); starting all the same"))
            else:
                actions.append(("unknown", slot, moment, f"runs unreadable ({error})"))
            continue
        gone = ran(runs, moment, gone=True)
        if not run and gone and slot.cancelled == "done":
            run = gone[0]  # the daily build: a cancel by hand stands, the clock starts no second TestFlight run
        if run:
            actions.append(("done", slot, moment, f"run {run['id']} ({run['event']}, {run['created_at']})"))
        elif window_open and (len(gone) > MAX_RESTARTS or gone and slot.cancelled == "missed"):
            continue  # E30-22: no endless loop; CONDUCTOR_MISSED when the window closes
        elif window_open:
            actions.append(("start", slot, moment, f"restart: run {gone[-1]['id']} was cancelled ({len(gone)} of "
                                                   f"{MAX_RESTARTS})" if gone else ""))
        else:
            actions.append(("missed", slot, moment, f"{len(gone)} run(s) cancelled, none finished" if gone
                            else "no run in its window"))
    return actions


def workflow_of(run: dict) -> str:
    return (run.get("path") or "").rsplit("/", 1)[-1]


def own(run: dict) -> bool:
    """E30-22: a night run this clock started, the only kind it may cancel: workflow_dispatch by github-actions[bot] on
    main of a TIMETABLE workflow that gives way. Not the daily build; a TestFlight run is testflight.yml's (daily-build.yml
    starts it, and it calls ui.yml and the others); a schedule run or a run by hand is not the clock's."""
    return (run.get("event") == "workflow_dispatch" and (run.get("actor") or {}).get("login") == BOT
            and run.get("head_branch") == "main" and any(s.workflow == workflow_of(run) and s.yields for s in TIMETABLE))


def slot_of(run: dict) -> tuple:
    """(slot, time) a run of the clock counts for: the latest slot of its workflow up to its creation, or (None, None)."""
    created = parse_time(run["created_at"])
    found = [(s, m) for s, m in occurrences(created - dt.timedelta(days=1), created + dt.timedelta(minutes=SKEW_MINUTES))
             if s.workflow == workflow_of(run)]
    return found[-1] if found else (None, None)


def main_unchanged(slot: Slot, moment: dt.datetime, get=None) -> str:
    """E30-121: why the slot at `moment` need not run ('' when it must): its newest night run that ended (a cancelled one is
    no result) is green, younger than UNCHANGED_DAYS, and main was still its commit at `moment`. A commit that came to main
    after `moment` is the next night's (its pull request had a full run). Raises when GitHub does not answer."""
    get = get or api
    listed = get(f"actions/workflows/{slot.workflow}/runs", branch="main", status="completed", per_page=30,
                 created=f">={iso(moment - dt.timedelta(days=UNCHANGED_DAYS))}").get("workflow_runs", [])
    ended = [run for run in listed if counts(run) and run.get("conclusion") != "cancelled"]
    last = max(ended, key=lambda run: run.get("created_at") or "", default=None)
    if last is None or last.get("conclusion") != "success" or not last.get("head_sha"):
        return ""
    green, head = last["head_sha"], (get("branches/main").get("commit") or {}).get("sha") or ""
    steps = 0
    while head and head != green:
        # Back along main (a merge's first parent is what main was before it), one small answer a commit. A commit's date is
        # when GitHub merged it: every one since `green` must be later than the slot.
        commit, steps = get(f"git/commits/{head}"), steps + 1
        if steps > MAIN_STEPS or parse_time(commit["committer"]["date"]) <= moment:
            return ""
        head = (commit.get("parents") or [{}])[0].get("sha") or ""
    if not head:
        return ""
    return f"main was still {green[:7]}, which run {last['id']} ({last.get('created_at')}) tested green"


def mac_waiting(now: dt.datetime, get=None) -> tuple[int, str]:
    """E30-22, E30-121: (seconds, which) of the Mac job of a pull request's or a TestFlight run that has waited longest for
    a Mac (mac_queue.queued_macs: not one its own run holds back); (-1, '') when none waits."""
    get = get or api
    longest = (-1, "")
    for status in ("queued", "in_progress"):
        runs = [(run, False) for run in get("actions/runs", event="pull_request", status=status, per_page=100)
                .get("workflow_runs", []) if mac_queue.workflow(run) in mac_queue.MAC_WORKFLOWS]
        runs += [(run, True) for run in get("actions/workflows/testflight.yml/runs", status=status, per_page=20)
                 .get("workflow_runs", [])]
        for run, release in runs:
            jobs = get(f"actions/runs/{int(run['id'])}/jobs", per_page=100).get("jobs", [])
            for job in mac_queue.queued_macs(upload_mac.needed(jobs), release):
                waited = max(0, int((now - parse_time(job.get("created_at") or iso(now))).total_seconds()))
                if waited > longest[0]:
                    longest = (waited, f"{'TestFlight ' if release else ''}run {run['id']}: {job.get('name')} waits "
                                       f"{waited} s for a Mac")
    return longest


@dataclasses.dataclass(frozen=True)
class Twin:
    """Z128: what the TestFlight runs on main's current commit mean for the night stress pass of 10,000 photos."""
    running: str = ""  # a run whose stress pass may still come: the night pass waits for it
    green: str = ""  # a stress pass of this commit that ended green: the night pass reuses it without a Mac (M1)


def testflight_beside(now: dt.datetime, get=None) -> Twin:
    """Z128: the TestFlight runs on main that test main's current commit and run a stress pass (not the fast or the owner
    gate, K3), newest first; a run by hand counts as well as the daily build's. The newest stress pass that ended decides:
    green (its job succeeded) means the night pass of the same key reuses it (ui-stress.yml's plan, no Mac); any other end
    leaves nothing to reuse (after a red, ui_evidence counts no green of that key). A newer run that may still test the
    pass (running, its pass not ended or its plan not done; a plan that ended without the pass reused one or skipped it)
    makes the night pass wait. Raises when GitHub does not answer (the caller then holds nothing)."""
    get = get or api
    head = (get("branches/main").get("commit") or {}).get("sha") or ""
    if not head:
        raise ApiError("branches/main: no commit")
    runs = [run for run in get("actions/workflows/testflight.yml/runs", per_page=20).get("workflow_runs", [])
            if run.get("head_branch") == "main" and run.get("head_sha") == head
            and not (run.get("name") or "").startswith(NO_STRESS_PASS)]
    running = ""
    for run in sorted(runs, key=lambda r: r.get("created_at") or "", reverse=True)[:TWIN_RUNS]:
        jobs = get(f"actions/runs/{int(run['id'])}/jobs", per_page=100).get("jobs", [])
        passes = [job for job in jobs if (job.get("name") or "").startswith(TWIN_PASS)]
        ended = [job for job in passes if job.get("status") == "completed"]
        if ended:
            last = max(ended, key=lambda job: job.get("completed_at") or "")
            if last.get("conclusion") != "success":
                return Twin(running)
            return Twin(running, f"TestFlight run {run['id']}: its stress pass of {head[:7]} ended green at "
                                 f"{last.get('completed_at')}")
        # Left out by the caller (the owner's build while the small gate holds, A184): one skipped job with its plain name.
        planned = any(job.get("name") == TWIN_PLAN and job.get("status") == "completed"
                      or job.get("name") == TWIN_CALLER and job.get("conclusion") == "skipped" for job in jobs)
        if run.get("status") != "completed" and (passes or not planned) and not running:
            running = f"TestFlight run {run['id']} ({run.get('status')}, since {run.get('created_at')}) tests {head[:7]}"
    return Twin(running)


def mac_jobs(run: dict, get=None) -> list[dict]:
    """M1: the Mac jobs of a run that hold a Mac or wait for one (not ended). A job that waits for others (needs) is
    listed only once it is queued."""
    get = get or api
    return [job for job in get(f"actions/runs/{int(run['id'])}/jobs", per_page=100).get("jobs", [])
            if mac_queue.is_mac(job) and job.get("status") != "completed"]


class CancelNotSent(ApiError):
    """Only a failed read makes it certain that the cancel was never sent."""


def cancel_run(run: dict, get=None) -> bool:
    """E30-22: cancels one of this clock's own running night runs, read again just before; anything else stays."""
    get = get or api
    try:
        fresh = get(f"actions/runs/{int(run['id'])}")
    except ApiError as error:
        raise CancelNotSent(str(error)) from error
    if not own(fresh) or fresh.get("status") == "completed":
        return False
    get(f"actions/runs/{int(run['id'])}/cancel", method="POST")
    return True


def red_before_cancel(run: dict, get=None, log_of=None) -> tuple[bool, str]:
    """E30-31 (1): whether a cancelled night run showed a red before the cancel, from its finished jobs and logs (the
    log of a running job is not served, so only after the cancel). Red: a job that failed before the cancel, a step
    that failed before the step the cancel stopped, or a red test in the log of a job the cancel stopped
    (ui_evidence.red_in_log, after Ü3, for its UI group; SWIFT_RED for core tests); a log that is gone is red. Else no
    result, never green. The Kurzbefund in a log is left out (kurzbefund.without, second review M3): it quotes the job's
    files after the cancel and decides nothing. Raises when the jobs or a log cannot be read (the caller counts that as
    red)."""
    get = get or api
    log_of = log_of or ui_evidence.log_reader(ui_evidence.api)
    jobs = get(f"actions/runs/{int(run['id'])}/jobs", per_page=100).get("jobs", [])
    # The cancel: when the last job it stopped ended (an earlier "cancelled" job may have run out of time; a job that
    # ends after the cancel, as one with always(), says nothing about before it).
    cut = max((j.get("completed_at") or "" for j in jobs if j.get("conclusion") == "cancelled"), default="")
    cut = cut or run.get("updated_at") or ""
    for job in jobs:
        name, steps = job.get("name") or "", job.get("steps") or []
        if earlier_attempts.only_sum(job):
            continue  # its parts are in this list; one that only got no runner is no red (Z413)
        if job.get("conclusion") in ("failure", "timed_out") and (not cut or (job.get("completed_at") or "") <= cut):
            return True, f"job '{name}' failed before the cancel"
        if job.get("conclusion") != "cancelled":
            continue
        stop = min((s.get("number", 0) for s in steps if s.get("conclusion") == "cancelled"), default=10 ** 6)
        failed = [s for s in steps if s.get("conclusion") == "failure" and s.get("number", 0) < stop]
        if failed:
            return True, f"step '{failed[0].get('name')}' of '{name}' failed before the cancel"
        if not any(s.get("conclusion") in ("success", "failure", "cancelled") for s in steps):
            continue  # never ran: no log
        log = log_of(job["id"])
        if log is None:
            return True, f"the log of '{name}' (job {job['id']}) is gone; a red stays red"
        log = kurzbefund.without(log or "")
        named = set(UI_GROUP_IN_LOG.findall(log))
        group = mac_queue.group_of(job) or (named.pop() if len(named) == 1 else "")
        # A UI pass: only ui_evidence decides (a pass it judged machinery is no result, Ü3); else the core tests.
        if ui_evidence.red_in_log(log, group) if group else (ui_evidence.red_in_log(log, "") or SWIFT_RED.search(log)):
            return True, f"a red test in the log of '{name}' (job {job['id']})"
        if RACE_IN_LOG.search(log):
            return True, f"a data race in the log of '{name}' (job {job['id']})"
    return False, "no result: the cancel came before a verdict"


def next_slot(now: dt.datetime) -> dt.datetime:
    """Time of the next slot after now."""
    return occurrences(now + dt.timedelta(seconds=1), now + dt.timedelta(days=8))[0][1]


def runs_reader(created_after: dt.datetime):
    cache = {}

    def runs_of(workflow: str) -> list[dict]:
        if workflow not in cache:
            data = api(f"actions/workflows/{workflow}/runs", branch="main", per_page=30,
                       created=f">={iso(created_after)}")
            cache[workflow] = data.get("workflow_runs", [])
        return cache[workflow]
    return runs_of


def dispatch(slot: Slot) -> None:
    body = {"ref": "main"}
    if slot.inputs:
        body["inputs"] = dict(slot.inputs)
    api(f"actions/workflows/{slot.workflow}/dispatches", method="POST", body=body)


def say(line: str) -> None:
    print(line, flush=True)
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as f:
            f.write(line + "\n\n")


def night_after_cancel(run: dict, now: dt.datetime, judge, warn_only: bool) -> int:
    """E30-31 (1): reports a cancelled night run of the clock once; the number of problems (0 or 1)."""
    slot, moment = slot_of(run)
    label = f"{workflow_of(run)} run {run['id']}" + (f" slot={iso(moment)}" if moment else "")
    try:
        red, why = judge(run)
    except Exception as error:  # noqa: BLE001 - unclear counts as not done, and a red may hide in it
        red, why = True, f"its jobs or logs could not be read ({type(error).__name__}: {error})"
    if red:
        say(f"::{'warning' if warn_only else 'error'}::CONDUCTOR_NIGHT_RED {label}: {why} (cancelled; the red stays)")
        return 0 if warn_only else 1
    if slot is not None and now < moment + dt.timedelta(minutes=slot.late):
        say(f"CONDUCTOR_NO_RESULT {label}: {why}; not done, it starts again in its window")
        return 0
    say(f"::{'warning' if warn_only else 'error'}::CONDUCTOR_YIELDED {label}: {why}; its window is closed, not done")
    return 0 if warn_only else 1


def run_clock(since: dt.datetime | None, clock=None, sleep=time.sleep, start=dispatch, reader=runs_reader,
              hop_minutes: int = HOP_MINUTES, waiting=mac_waiting, cancel=cancel_run,
              judge=red_before_cancel, flights=testflight_beside, macs=mac_jobs,
              still=main_unchanged, room=None) -> tuple[dt.datetime, int]:
    """One hop. Returns (checked up to, number of problems). Never raises: a failed check is a
    problem, and the clock looks again after RETRY_MINUTES (second review R1 (2))."""
    clock = clock or (lambda: dt.datetime.now(UTC))
    room = room or (lambda need: mac_places.taken(api, need))

    def spared(run: dict, now: dt.datetime) -> str:
        """Z128, second review M1: why a waiting pull request gains no Mac by cancelling this night run ('' when it does):
        a pass of the twin slot whose TestFlight twin ended green reuses that pass and holds no Mac nor waits for one."""
        slot = slot_of(run)[0]
        if slot is None or not slot.twin:
            return ""
        try:
            green = flights(now).green
            busy = macs(run) if green else []
        except Exception as error:  # noqa: BLE001 - unreadable: cancelled as any night run
            say(f"::warning::CONDUCTOR_TESTFLIGHT_UNREADABLE run {run['id']}: {type(error).__name__}: {error}")
            return ""
        return f"{green}; this pass reuses it and holds no Mac (Z128)" if green and not busy else ""

    def unchanged(slot: Slot, moment: dt.datetime) -> str:
        """main_unchanged, once a hop for a slot it left out (later commits do not bring that slot back)."""
        if (slot.workflow, moment) not in quiet:
            try:
                why = still(slot, moment)
            except Exception as error:  # noqa: BLE001 - unreadable: the slot counts as always
                say(f"::warning::CONDUCTOR_UNCHANGED_UNREADABLE {slot.workflow} slot={iso(moment)}: {type(error).__name__}: {error}")
                return ""
            if not why:
                return ""
            quiet[slot.workflow, moment] = why
            say(f"CONDUCTOR_UNCHANGED {slot.workflow} slot={iso(moment)}: {why}; left out (E30-121)")
        return quiet[slot.workflow, moment]

    begun = clock()
    # A run without since (the first run after the merge, a push or the hourly schedule after the
    # chain broke) only warns about what the last day missed: those were reported already, or were
    # before the clock (second review R1 (8)). Red is for gaps the chain itself saw close.
    warn_only = since is None
    since = since or begun - dt.timedelta(days=1)
    end = begun + dt.timedelta(minutes=hop_minutes)
    started, judged, told, problems = set(), set(), set(), 0  # told: done and hold lines once a hop (looks are frequent)
    quiet: dict = {}  # E30-121: slots left out because main did not change, and why
    yielded = set()  # E30-22: runs this hop cancelled (a cancel takes a while; never sent twice)
    # A future hand-over is the planned end in conductor.yml. Its predecessor may have died before judging a cancel.
    # Recheck from that hop's start without moving the cutoff for blind starts.
    first = warn_only
    cancels_since = iso(since if since <= begun else min(begun, since - dt.timedelta(minutes=HOP_MINUTES)))
    say(f"CONDUCTOR_START started={iso(begun)} since={iso(since)} until={iso(end)}")
    while True:
        now = clock()
        soon = False
        try:
            runs_of = reader(now - dt.timedelta(days=2))
            actions = [(action, slot, moment, detail) for action, slot, moment, detail in decide(now, since, runs_of)
                       if not (slot.unchanged and action in ("start", "missed") and unchanged(slot, moment))]
            mine = []  # E30-22: the clock's own night runs, from the lists decide read
            for name in sorted({s.workflow for s in TIMETABLE if s.yields}):
                try:
                    mine += [run for run in runs_of(name) if own(run)]
                except ApiError:
                    soon = True
            running = [run for run in mine if run.get("status") != "completed"]
            active = [run for run in running if run["id"] not in yielded]
            waited, pr = -1, ""  # another run's Mac job waits: no night start; PR_WAIT_SECONDS: a night run gives way
            if active or any(a == "start" and s.yields for a, s, _, _ in actions):
                try:
                    waited, pr = waiting(now)
                except Exception as error:  # noqa: BLE001 - an unreadable queue cancels nothing; starts go on
                    say(f"::warning::CONDUCTOR_QUEUE_UNREADABLE {type(error).__name__}: {error}")
            late_started = False
            for action, slot, moment, detail in actions:
                # A restart (E30-22) has its own key: one per cancelled run, never a second start for one.
                key = (slot.workflow, moment, detail if detail.startswith("restart") else "")
                if action == "start" and key in started:
                    continue
                # Z128: the night pass of 10,000 photos waits for a TestFlight run's pass of the same commit (until
                # TWIN_MARGIN_MINUTES before its window closes); once one ended green, it reuses that pass without a Mac
                # and so does not wait for a pull request either (second review M1).
                twin, wait_until = Twin(), moment + dt.timedelta(minutes=slot.late - TWIN_MARGIN_MINUTES)
                if action == "start" and slot.twin and (pr or now < wait_until):
                    try:
                        twin = flights(now)
                    except Exception as error:  # noqa: BLE001 - unreadable: no wait (a doubled pass costs only Macs)
                        say(f"::warning::CONDUCTOR_TESTFLIGHT_UNREADABLE {slot.workflow} slot={iso(moment)}: "
                            f"{type(error).__name__}: {error}; it waits for no TestFlight run")
                    if twin.running and not twin.green and now < wait_until:
                        soon = True
                        if ("twin", key) not in told:
                            told.add(("twin", key))
                            say(f"CONDUCTOR_HOLD {slot.workflow} slot={iso(moment)}: {twin.running}; its stress pass tests the "
                                f"same app, this one starts after it and reuses a green pass (Z128)")
                        continue
                if action == "start" and slot.yields and pr and not twin.green:
                    soon = True
                    if ("hold", key) not in told:
                        told.add(("hold", key))
                        say(f"CONDUCTOR_HOLD {slot.workflow} slot={iso(moment)}: another run needs the Macs ({pr})")
                    continue
                if action == "start" and slot.yields and not twin.green and now < wait_until:
                    # A211: it can wait, so it asks for its Macs only when they fit into the account's five.
                    try:
                        full = room(slot.macs)
                    except Exception as error:  # noqa: BLE001 - unreadable: it starts as before A211
                        full = ""
                        say(f"::warning::CONDUCTOR_PLACES_UNREADABLE {type(error).__name__}: {error}")
                    if full:
                        soon = True
                        if ("places", key) not in told:
                            told.add(("places", key))
                            say(f"CONDUCTOR_HOLD {slot.workflow} slot={iso(moment)}: it needs {slot.macs} Mac(s); {full} (A211)")
                        continue
                if action == "start" and twin.green and pr and ("reuse", key) not in told:
                    told.add(("reuse", key))
                    say(f"CONDUCTOR_NO_HOLD {slot.workflow} slot={iso(moment)}: {twin.green}; this pass reuses it without "
                        f"a Mac, so it does not wait for that run ({pr}) (Z128)")
                if action == "start":
                    late = int((now - moment).total_seconds())
                    if late > STAGGER_MINUTES * 60:
                        if late_started:
                            soon = True  # the next late one in STAGGER_MINUTES
                            continue
                        late_started = True
                    try:
                        start(slot)
                    except ApiError as error:
                        problems += 1
                        soon = True
                        say(f"::error::CONDUCTOR_ERROR {slot.workflow} slot={iso(moment)}: {error}")
                        continue
                    started.add(key)
                    soon = soon or slot.yields  # E30-22: look again soon while a night run runs
                    say(f"CONDUCTOR_DISPATCH {slot.workflow} slot={iso(moment)} late={late}s "
                        f"inputs={dict(slot.inputs)}{' ' + detail if detail else ''}")
                elif action == "missed":
                    if warn_only:
                        say(f"::warning::CONDUCTOR_MISSED {slot.workflow} slot={iso(moment)}: {detail} (before this chain)")
                    else:
                        problems += 1
                        say(f"::error::CONDUCTOR_MISSED {slot.workflow} slot={iso(moment)}: {detail}")
                elif action == "unknown":
                    soon = True
                    say(f"::warning::CONDUCTOR_UNKNOWN {slot.workflow} slot={iso(moment)}: {detail}")
                elif (key, detail) not in told:
                    told.add((key, detail))
                    say(f"CONDUCTOR_DONE {slot.workflow} slot={iso(moment)}: {detail}")
            if waited >= PR_WAIT_SECONDS and active:
                # One cancel a look: the newest night run whose cancel gives the pull request a Mac (M1: not a pass that
                # reuses its TestFlight twin's green pass and holds no Mac).
                for newest in sorted(active, key=lambda r: r["created_at"], reverse=True):
                    why = spared(newest, now)
                    if why:
                        if ("spare", newest["id"]) not in told:
                            told.add(("spare", newest["id"]))
                            say(f"CONDUCTOR_SPARE {workflow_of(newest)} run {newest['id']}: {why}")
                        continue
                    yielded.add(newest["id"])
                    try:
                        if cancel(newest):
                            say(f"::warning::CONDUCTOR_YIELD {workflow_of(newest)} run {newest['id']} cancelled: {pr}")
                    except ApiError as error:
                        if isinstance(error, CancelNotSent):
                            yielded.remove(newest["id"])
                        say(f"::warning::CONDUCTOR_YIELD_FAILED {workflow_of(newest)} run {newest['id']}: {error}")
                    break
            for run in mine:
                if run.get("conclusion") != "cancelled" or run["id"] in judged:
                    continue
                if run["id"] not in yielded and (run.get("updated_at") or "") <= cancels_since:
                    continue
                judged.add(run["id"])
                problems += night_after_cancel(run, now, judge, first and (run.get("updated_at") or "") < iso(begun))
            if running:
                soon = True  # E30-22: a pull request that needs the Macs waits at most about RETRY_MINUTES
            # B-R4-05 (2.12.2026): a window that closed while its runs could not be read ("unknown") is looked at again;
            # since never moves past its end, so its gap is still reported, once, when the run list answers.
            since = min([now] + [moment + dt.timedelta(minutes=slot.late, seconds=-1)
                                 for action, slot, moment, _ in actions if action == "unknown"])
            warn_only = False
        except Exception as error:  # noqa: BLE001 - the clock must never end early (R1 (2))
            problems += 1
            soon = True
            say(f"::error::CONDUCTOR_ERROR check at {iso(now)}: {type(error).__name__}: {error}")
        if now >= end:
            say(f"CONDUCTOR_HOP checked up to {iso(since)}; the next run takes over")
            return since, problems
        # Sleep until the next slot, a retry, or this run's end (then check once more and hand over:
        # a run never ends early, or the chain would start runs back to back).
        wake = min(next_slot(now), end)
        if soon:
            wake = min(wake, now + dt.timedelta(minutes=RETRY_MINUTES))
        while clock() < wake:
            if sleep(min(1800.0, max(1.0, (wake - clock()).total_seconds()))) is True:
                break  # A restart during the rest may already have taken a Mac.


def rest_and_look(look, nap=None, clock=time.monotonic):
    """The clock's sleep: `look`, then at most RETRY_MINUTES of rest less what the look took (run_clock sleeps on until its
    next slot). With less than LOOK_NEEDS seconds to the next slot nothing is looked at: a look and one very slow answer
    fit into them (LOOK_NEEDS)."""
    def rest(seconds: float) -> bool:
        begun = clock()
        recheck = seconds >= LOOK_NEEDS and look() is True
        (nap or time.sleep)(max(0.0, min(seconds, RETRY_MINUTES * 60) - (clock() - begun)))
        return recheck
    return rest


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    sub = parser.add_subparsers(dest="command", required=True)
    run = sub.add_parser("run")
    run.add_argument("--since", default="")
    plan = sub.add_parser("plan")
    plan.add_argument("--now", default="")
    args = parser.parse_args(argv)
    if args.command == "plan":
        now = parse_time(args.now) if args.now else dt.datetime.now(UTC)
        for action, slot, moment, detail in decide(now, now - dt.timedelta(days=1), runs_reader(now - dt.timedelta(days=2))):
            why = main_unchanged(slot, moment) if slot.unchanged and action in ("start", "missed") else ""
            action, detail = ("left out", why) if why else (action, detail)
            print(f"{action:8} {slot.workflow:16} {iso(moment)} {detail}")
        print(f"next     {iso(next_slot(now))}")
        return 0
    since = None
    if args.since:
        try:
            since = parse_time(args.since)
        except ValueError:
            say(f"::warning::since '{args.since}' unreadable; checking the last day")
    seen: dict = {}
    checked, problems = run_clock(since, sleep=rest_and_look(lambda: requeue_no_runner.sweep(seen)))
    output = os.environ.get("GITHUB_OUTPUT")
    if output:
        with open(output, "a", encoding="utf-8") as f:
            f.write(f"since={iso(checked)}\n")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
