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

Environment: GH_TOKEN, GITHUB_REPOSITORY, GITHUB_API_URL, GITHUB_OUTPUT, GITHUB_STEP_SUMMARY.
"""
from __future__ import annotations

import argparse
import dataclasses
import http.client
import datetime as dt
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

API = os.environ.get("GITHUB_API_URL", "https://api.github.com")
BOT = "github-actions[bot]"
UTC = dt.timezone.utc
# One run sleeps at most this long, then hands over to the next run (a GitHub-hosted job may run
# 6 hours; conductor.yml gives the step HOP_MINUTES + 15 and the job HOP_MINUTES + 55).
HOP_MINUTES = 290
# Second review R1 (2): after a red check or an unreadable run list the clock looks again this soon,
# not only at the next slot.
RETRY_MINUTES = 5
# Second review R1 (9): catching up after a broken chain starts one slot later than this at a time
# (the next after RETRY_MINUTES), so five Mac workflows (six Mac jobs) do not ask for the account's
# five Macs at once.
STAGGER_MINUTES = 10
# A run created this long before its slot still counts for it (clock skew between GitHub's API and
# the runner; second review R1 (4)).
SKEW_MINUTES = 10
DAILY = (0, 1, 2, 3, 4, 5, 6)  # Python's weekday(): Monday 0 ... Sunday 6


@dataclasses.dataclass(frozen=True)
class Slot:
    workflow: str
    time: str  # HH:MM UTC, as the cron lines it replaces (cron has no time zones)
    days: tuple = DAILY  # weekdays (UTC) of the slot
    inputs: tuple = ()  # (name, value) pairs for workflow_dispatch
    late: int = 180  # minutes after the slot in which it may still start

    def at(self, day: dt.date) -> dt.datetime:
        hour, minute = map(int, self.time.split(":"))
        return dt.datetime(day.year, day.month, day.day, hour, minute, tzinfo=UTC)


# The night runs, at the times of the cron lines they replace (all use a Mac). asc-feedback.yml
# (Linux, 06:00) keeps its own schedule: late it costs no Mac.
TIMETABLE = (
    # 23:30 UTC = 00:30 in Berlin in winter: SwiftLint and Periphery on main (code-checks.yml).
    Slot("code-checks.yml", "23:30"),
    # 00:40 UTC: the stress pass; Sunday the full 50,000 photos, the other nights 10,000 (reused
    # when main has a green one), as the two cron lines of ui-stress.yml did.
    Slot("ui-stress.yml", "00:40", (6,), (("night", "true"), ("photos", "50000"), ("minutes", "45"))),
    Slot("ui-stress.yml", "00:40", (0, 1, 2, 3, 4, 5), (("night", "true"), ("photos", "10000"), ("minutes", "15"))),
    # 01:00 UTC: clean build and all app tests on main (nightly.yml).
    Slot("nightly.yml", "01:00"),
    # 01:30 UTC: CodeQL Swift (codeql.yml).
    Slot("codeql.yml", "01:30"),
    # 02:10 UTC: the UI night run, large library (ui.yml with night, the same run as its schedule).
    Slot("ui.yml", "02:10", inputs=(("night", "true"),)),
    # 03:30 UTC = 04:30 in Berlin in winter: the daily TestFlight build (daily-build.yml decides
    # whether there is something new). Its window is longer: until 09:30 UTC the build is still
    # there in the morning.
    Slot("daily-build.yml", "03:30", late=360),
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


def ran(runs: list[dict], moment: dt.datetime) -> dict | None:
    """The first counting run created at or after the slot's time, or None."""
    for run in sorted(runs, key=lambda r: r["created_at"]):
        if counts(run) and parse_time(run["created_at"]) >= moment - dt.timedelta(minutes=SKEW_MINUTES):
            return run
    return None


def decide(now: dt.datetime, since: dt.datetime, runs_of) -> list[tuple]:
    """What to do now: a list of (action, slot, time, detail), action "start", "done", "missed" or
    "unknown". runs_of(workflow) gives its runs on main (or raises ApiError). A slot whose window
    is open and that has no counting run is started; a slot whose window closed after `since` and
    up to now without a counting run was missed (each one is reported once along the chain). When
    the runs cannot be read, only a slot that came due after `since` is started blind (a slot the
    last check already saw was started then, or was there: second review R1 (4)); the others are
    "unknown" and looked at again soon."""
    actions = []
    earliest = min(since, now) - dt.timedelta(minutes=max(s.late for s in TIMETABLE))
    for slot, moment in occurrences(earliest - dt.timedelta(minutes=1), now):
        deadline = moment + dt.timedelta(minutes=slot.late)
        window_open = now < deadline
        closed_now = since < deadline <= now
        if not window_open and not closed_now:
            continue
        try:
            run = ran(runs_of(slot.workflow), moment)
        except ApiError as error:
            if window_open and moment > since:
                actions.append(("start", slot, moment, f"runs unreadable ({error}); starting all the same"))
            else:
                actions.append(("unknown", slot, moment, f"runs unreadable ({error})"))
            continue
        if run:
            actions.append(("done", slot, moment, f"run {run['id']} ({run['event']}, {run['created_at']})"))
        elif window_open:
            actions.append(("start", slot, moment, ""))
        else:
            actions.append(("missed", slot, moment, "no run in its window"))
    return actions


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


def run_clock(since: dt.datetime | None, clock=None, sleep=time.sleep, start=dispatch, reader=runs_reader,
              hop_minutes: int = HOP_MINUTES) -> tuple[dt.datetime, int]:
    """One hop. Returns (checked up to, number of problems). Never raises: a failed check is a
    problem, and the clock looks again after RETRY_MINUTES (second review R1 (2))."""
    clock = clock or (lambda: dt.datetime.now(UTC))
    begun = clock()
    # A run without since (the first run after the merge, a push or the hourly schedule after the
    # chain broke) only warns about what the last day missed: those were reported already, or were
    # before the clock (second review R1 (8)). Red is for gaps the chain itself saw close.
    warn_only = since is None
    since = since or begun - dt.timedelta(days=1)
    end = begun + dt.timedelta(minutes=hop_minutes)
    started, problems = set(), 0
    say(f"CONDUCTOR_START started={iso(begun)} since={iso(since)} until={iso(end)}")
    while True:
        now = clock()
        soon = False
        try:
            runs_of = reader(now - dt.timedelta(days=2))
            late_started = False
            actions = decide(now, since, runs_of)
            for action, slot, moment, detail in actions:
                key = (slot.workflow, moment)
                if action == "start" and key in started:
                    continue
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
                else:
                    say(f"CONDUCTOR_DONE {slot.workflow} slot={iso(moment)}: {detail}")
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
            sleep(min(1800.0, max(1.0, (wake - clock()).total_seconds())))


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
            print(f"{action:7} {slot.workflow:16} {iso(moment)} {detail}")
        print(f"next    {iso(next_slot(now))}")
        return 0
    since = None
    if args.since:
        try:
            since = parse_time(args.since)
        except ValueError:
            say(f"::warning::since '{args.since}' unreadable; checking the last day")
    checked, problems = run_clock(since)
    output = os.environ.get("GITHUB_OUTPUT")
    if output:
        with open(output, "a", encoding="utf-8") as f:
            f.write(f"since={iso(checked)}\n")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
