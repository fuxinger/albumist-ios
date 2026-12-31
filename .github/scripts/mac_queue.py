#!/usr/bin/env python3
"""Full UI runs one after another, each with all five Macs (A100 step 2; E30-32).

Fuchs 2.12.2026: "Diese langen Wartezeiten sind ein echtes Problem ... Sollte maximal 30 Minuten
dauern ... und nicht viel Limit brauchen"; at 03:03: "Höchsten 3 macs aber nur wenn was anders
wichtiges ausgeht" (read: waits for a Mac) and "Sunst natürlich alle". Measured before: 85 min
median from "Ready for review" to the verdict for 51-57 min of work, two full runs at once 31 % of
the time, and GitHub hands a freed Mac to any waiting job, not to the oldest: on 1.12. the full run
46752856472 waited from 21:48 to 23:12 for its last Mac while the earlier 46748528487 still waited
for three. Fuchs 2.12.2026, 15:34 (E30-32): the cap of three Macs while something else important
waited for one is gone. Since #75 it never capped a run; counted from 30.11. it would have capped
1 of 32 full runs, for about 31 min more for the whole run. A Mac proof, CI or TestFlight job that
waits gets a freed Mac only when GitHub gives it one, like any job: no priority (1.12.: CI's Mac
job of run 46749588562 waited 72 min while four Mac jobs created after it started;
tests/fixtures/a100-queue/evening-jobs.json).

Called by the plan job of ui.yml (step "Mac queue"), after the plan and the Linux checks, before
any Mac job (every Mac job needs the plan job), in every full run: a ready pull request's run, a
run by hand, TestFlight's UI flow. Not in a draft's smoke test, the nightly run, a run with
documentation only or one without a Mac job (the step's condition). After it the plan job reads
the Linux checks of a pull request's commit once more: red by then (the run may have waited long
enough for the core tests to end), no Mac starts (second review, M2; linux_gate.py --wait 0).

1. In turn: the run goes when no full run queued before it (created earlier; in the same second
   the lower id) still waits for Macs. So the first run gets its Macs at once; the second waits
   until the first has all of them and then takes every Mac that frees.
   - Full runs (FULL): ui.yml runs of a ready pull request of this repository and runs by hand
     (by a person), and TestFlight runs (testflight.yml: UI flow, stress pass, Release smoke
     test). Not: a draft's smoke test, documentation only (its step PLAN_STEP skipped), a run
     whose own step QUEUE_STEP was skipped (no Mac job, or no queue), Dependabot, a pull request
     from a fork, the nightly runs (schedule, or started by the conductor, a bot: A72), Mac
     proofs, CI, an older run of the same pull request branch (ui-supersede.yml cancels it), a
     run of a closed pull request, runs older than MAX_AGE_HOURS.
   - Waits for Macs (`waiting`): no job listed yet; a plan job (PLAN_JOBS) still running; a Mac
     job not started yet, except a group its own run holds back (max-parallel); its UI build still
     running; or its plan or UI build ended less than SETTLE seconds ago and the Mac jobs after it
     are not listed yet (GitHub lists a job only once the jobs it needs have ended); or a group of it
     got no Mac and its job ui-watch (REPLACE_WATCH, ui_replace.py; Z28) may still replace it in the
     same run, so no later full run goes between the loss and the replacement.
2. How many Macs: all MACS in every full run, the groups GROUPS_AT_ONCE at once (ui.yml,
   max-parallel; E30-32). The queue only decides when a run goes. TestFlight's UI flow keeps its 3
   groups at once (--release, beside its stress pass and Release smoke test; not a cap) and only
   takes its turn.
3. Never blocks for ever and never fails the job: an unreadable answer (or no token), a low API
   budget (MAX_CALLS, RESERVE) or LIMIT seconds of waiting let the run go, its turn not checked,
   as before A100. Each of these is a ::warning:: and a MAC_QUEUE_UNCHECKED line in the log and
   the job summary (counted). The calls of the hour left are in MAC_QUEUE_API_CALLS.
4. API calls (GITHUB_TOKEN: 1,000 an hour for the repository, shared by every run): a full look
   reads the active runs (three lists: running, queued, running again, since a run changes
   between the two while it gets its Macs; second review, K2), the open pull requests (only when
   another pull request's UI run is active) and the jobs of every active run of a Mac workflow;
   while waiting, it reads once a minute (POLL) only the jobs of the runs ahead, all again every
   FULL_EVERY looks and before the run goes. MAC_QUEUE_API_CALLS says how many.

Log and job summary: the place in the queue, an estimate (earliest, likely, latest; no promise),
the wait and why the run went. No outputs: since E30-32 ui.yml fixes the groups at once.

Usage: mac_queue.py [--release] [--once]
  --release    TestFlight's UI flow: takes its turn (its 3 groups at once stay)
  --once       one look, no wait (where would a run stand now?)
Environment: GH_TOKEN, GITHUB_REPOSITORY, GITHUB_RUN_ID, GITHUB_API_URL, GITHUB_STEP_SUMMARY.
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import math
import os
import re
import sys
import time
import urllib.parse
import urllib.request

MACS = 5  # the account's Macs (macOS jobs at once)
GROUPS_AT_ONCE = 4  # the groups of a full run at once (ui.yml: ui, and ui-late after the build; ui_evidence.MAC_GROUPS)
RELEASE_GROUPS_AT_ONCE = 3  # in TestFlight's UI flow (ui.yml: inputs.release && 3)
POLL = 60  # seconds between looks (the task: about once a minute)
LIMIT = 90 * 60  # seconds of waiting at most; the step has 95 min, the plan job 105
GRACE = 120  # seconds a look may still take after LIMIT before it counts as the time limit
FULL_EVERY = 10  # every this many looks all active runs again, not only the runs ahead
SETTLE = 120  # seconds GitHub may take to list the Mac jobs after a plan or a UI build ended
MAX_AGE_HOURS = 12  # an older active run holds nothing up any more (as conductor.py)
READ_TIMEOUT = 20
PAGES = 3  # pages of 100 a list, at most
MAX_CALLS = 250  # calls of one run's queue in all
# Calls of the hour left for the plans and verdicts of other runs: more than one verdict needs at most
# (ui_evidence.MAX_CALLS, 300; measured 10 to 31 on 1.12.; second review, K3). flaky_history.py, which decides
# nothing, stops earlier (800). With 600, as the report, the queue gave up for 2 of the 8 full runs of the evening
# of 1.12. in the model of the hour; with 500 and the report at 800, for none (round 2, R2-M1).
RESERVE = 500

# Read in this order (K2): a run that turns from queued to running between the first two lists is in the third.
# "pending" waits for its concurrency group, "waiting" for an approval: neither takes a Mac.
ACTIVE = ("in_progress", "queued", "in_progress")
NOT_STARTED = ("queued", "requested", "pending")
# Workflows with a macOS job (test_mac_queue.py checks this against .github/workflows).
MAC_WORKFLOWS = ("ci.yml", "code-checks.yml", "codeql.yml", "mac-proof.yml", "nightly.yml", "sanitize.yml",
                 "testflight.yml", "ui-stress.yml", "ui.yml")
FULL = ("full", "testflight")
PLAN_JOBS = ("UI plan (which groups run)", "Upload setup", "Stress plan (key, reuse)")
PLAN_STEP = "Plan the UI groups"
QUEUE_STEP = "Mac queue"
GROUP = re.compile(r"\[([a-z0-9-]+) app [0-9a-f]{12} tests [0-9a-f]{12}\]$")  # ui_evidence.JOB_NAME
# The UI build job. Until E30-32 a capped run said so in its name; a run from before may still run (groups_at_once).
BUILD = re.compile(r"^UI build(?: \(at most (\d+) Macs, (\d+) groups? at once\))?$")
# Z28 (2.12.2026, E30-30): ui.yml's job ui-watch (ui_replace.py), which replaces a group GitHub gave no Mac in the
# same run. Between the loss and the replacement's job the run still waits for a Mac (`waiting`).
REPLACE_WATCH = "UI groups without a Mac (replace once, Z28)"
# Minutes (median, p90) of green Mac jobs, 30.11.-2.12.2026 (n: 47 builds, 19 core, 17 contrast,
# 15 flow-other, 14 device, 13 flow-full, 8 CI, 6 smoke, 5 Mac proofs, 3 Release smoke tests;
# large-library and the stress pass from few runs). Only for the estimate.
KEPT = re.compile(r"^UI Mac \d\b")  # A186 (mac_keep.py): these Macs build and test one group after the other
LENGTHS = (("[undo ", 15.6, 19.0),  # one run (51229408459, 23.12.2026)
           ("UI Mac ", 38.0, 54.0),  # expected (A186): the build and flow-full share two Macs, or one does it all
           ("[flow-other ", 49.1, 59.6), ("[device ", 44.9, 49.3), ("[flow-full ", 31.7, 38.0),
           # core: measured with the load test; A100 1e took it out (median 5.4 min), so less until measured anew.
           ("[contrast ", 25.0, 29.3), ("[core ", 33.6, 37.1), ("[smoke ", 21.7, 23.4), ("[large-library ", 68.0, 75.0),
           ("[slow-tests ", 34.0, 40.0),  # one night's job (51186967641)
           ("[stress-", 49.9, 52.1), ("UI build", 3.4, 3.8), ("iOS build and tests (macOS", 39.4, 47.1),
           ("Mac proof (one test class)", 15.8, 17.7), ("Release build smoke test (UI)", 28.6, 32.5))
OTHER_LENGTH = (30.0, 45.0)
START_UP = 4  # minutes a run ahead needs to start its jobs once it has Macs (plan, UI build)


class Budget(Exception):
    """Too many calls for this run, or too few left in the hour for the other runs."""


class TooLong(Exception):
    """The time limit passed during a look."""


class Api:
    """Counted GET calls to the REST API of the repository. `get(path, query)` gives (answer,
    calls left or None, optional reset time in epoch seconds). One try each, an error goes to the caller."""

    def __init__(self, get, max_calls=MAX_CALLS, reserve=RESERVE, too_long=lambda: False):
        self.get, self.max_calls, self.reserve, self.too_long = get, max_calls, reserve, too_long
        self.calls, self.left, self.reset = 0, None, None

    def __call__(self, path, **query):
        if self.calls >= self.max_calls:
            raise Budget(f"{self.calls} calls, the most for one run")
        if self.left is not None and self.left < self.reserve:
            if self.reset is None or time.time() < self.reset:
                raise Budget(f"{self.left} calls of the hour left, kept for the plans and verdicts of other runs")
            # One fresh reading at the window boundary. No new allowance if that reading fails or lacks the counter.
            self.reset = None
        if self.too_long():
            raise TooLong()
        self.calls += 1
        requested = time.time()
        answer, left, *window = self.get(path, query)
        if left is not None:
            self.left = left
            self.reset = window[0] if window and window[0] and window[0] > requested else None
        return answer


def http_get(path, query):
    """One GET of the REST API (the token of the job): (answer, calls left, reset time)."""
    api = os.environ.get("GITHUB_API_URL", "https://api.github.com")
    url = f"{api}/repos/{os.environ['GITHUB_REPOSITORY']}/{path}"
    if query:
        url += "?" + urllib.parse.urlencode(query)
    request = urllib.request.Request(url, headers={
        "Accept": "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28",
        "Authorization": f"Bearer {os.environ['GH_TOKEN']}"})
    with urllib.request.urlopen(request, timeout=READ_TIMEOUT) as response:
        left = response.headers.get("X-RateLimit-Remaining")
        reset = response.headers.get("X-RateLimit-Reset")
        return json.load(response), int(left) if left and left.isdigit() else None, int(reset) if reset and reset.isdigit() else None


def parse_time(text):
    return dt.datetime.fromisoformat(text.replace("Z", "+00:00")) if text else None


def order(run):
    """The place in the queue: created first, in the same second the lower id (never two equal)."""
    return run.get("created_at") or "", run.get("id") or 0


def workflow(run):
    return (run.get("path") or "").rsplit("/", 1)[-1]


def login(user):
    return (user or {}).get("login") or ""


def family(name):
    """'UI flow / ' for 'UI flow / UI build' (a job of a called workflow), '' for 'UI build'."""
    return name.rsplit(" / ", 1)[0] + " / " if " / " in name else ""


def base(name):
    return name.rsplit(" / ", 1)[-1]


def is_mac(job):
    return any(str(label).startswith(("xcode-", "macos")) for label in job.get("labels") or [])


def group_of(job):
    found = GROUP.search(job.get("name") or "")
    return found.group(1) if found else None


def is_group(job):
    """A UI group (or the stress pass): a job with a key in its name, not core-macos."""
    return group_of(job) not in (None, "core")


def step(job, name):
    return next((s for s in job.get("steps") or [] if str(s.get("name", "")).startswith(name)), None)


def ended_ago(job, now):
    end = parse_time(job.get("completed_at"))
    return (now - end).total_seconds() if end else math.inf


def kind(run, repo, prs):
    """What a run is for the queue (module docstring, 1.). `prs`: {head branch: open pull request}."""
    name = workflow(run)
    if name == "testflight.yml":
        return "testflight"
    if name in ("mac-proof.yml", "ci.yml"):
        return name[:-4]
    if name != "ui.yml":
        return "other"
    event, actor = run.get("event"), login(run.get("actor"))
    if event == "schedule":
        return "night"
    if event == "workflow_dispatch":
        return "night" if actor.endswith("[bot]") else "full"
    if event != "pull_request":
        return "other"
    source = (run.get("head_repository") or {}).get("full_name")
    if source and source != repo:
        return "fork"
    pr = prs.get(run.get("head_branch"))
    if actor == "dependabot[bot]" or login((pr or {}).get("user")) == "dependabot[bot]":
        return "dependabot"
    if pr is None:
        return "closed"
    return "smoke" if pr.get("draft") else "full"


def superseded(runs):
    """Ids of ui.yml pull request runs with a newer one on the same branch: ui-supersede.yml cancels
    them (and a draft's smoke test that a full run of its commit follows is no full run)."""
    newest = {}
    for run in runs:
        if workflow(run) == "ui.yml" and run.get("event") == "pull_request":
            key = ((run.get("head_repository") or {}).get("full_name"), run.get("head_branch"))
            if key not in newest or order(run) > order(newest[key]):
                newest[key] = run
    return {run["id"] for run in runs if workflow(run) == "ui.yml" and run.get("event") == "pull_request"
            and newest[((run.get("head_repository") or {}).get("full_name"), run.get("head_branch"))] is not run}


def bypass(jobs):
    """Why a ui.yml run turned out to be no full run, from its jobs, or ''."""
    for job in jobs:
        if job.get("name") == PLAN_JOBS[0]:
            plan, queue = step(job, PLAN_STEP), step(job, QUEUE_STEP)
            if plan and plan.get("conclusion") == "skipped":
                return "documentation only"
            if queue and queue.get("conclusion") == "skipped":
                return "no Mac job or not in the queue"
        if group_of(job) == "smoke":
            return "smoke test"
    return ""


def groups_at_once(jobs, fam, release):
    """The max-parallel of the groups of one called workflow (or of the run itself)."""
    if release:
        return RELEASE_GROUPS_AT_ONCE
    for job in jobs:
        found = BUILD.match(base(job.get("name") or ""))
        if found and family(job["name"]) == fam and found.group(2):
            return int(found.group(2))
    return GROUPS_AT_ONCE


def queued_macs(jobs, release=False):
    """The Mac jobs not started that wait for a Mac: of a run's groups not started only as many as its
    max-parallel still lets start (the others its own run holds back)."""
    out, free = [], {}
    # A186: one Mac is enough for a run that keeps its Macs, so once one of them works nobody waits for the other.
    kept = any(KEPT.match(base(job.get("name") or "")) and job.get("status") == "in_progress" for job in jobs)
    for job in jobs:
        if not is_mac(job) or job.get("status") not in NOT_STARTED or kept and KEPT.match(base(job["name"])):
            continue
        if is_group(job):
            fam = family(job["name"])
            if fam not in free:
                running = sum(1 for other in jobs if is_group(other) and family(other["name"]) == fam
                              and other.get("status") == "in_progress")
                free[fam] = groups_at_once(jobs, fam, release) - running
            free[fam] -= 1
            if free[fam] < 0:
                continue
        out.append(job)
    return out


def waiting(jobs, now, release=False):
    """Why a full run still waits for Macs (module docstring, 1.), or '' when it has every Mac it
    asks for now. `release`: a TestFlight run (its groups 3 at once)."""
    if not jobs:
        return "no job listed yet"
    for job in jobs:
        if base(job["name"]) in PLAN_JOBS and job.get("status") != "completed":
            return f"{job['name']} running"
    queued = queued_macs(jobs, release)
    if queued:
        return f"{len(queued)} Mac job(s) not started"
    for job in jobs:
        if not BUILD.match(base(job["name"])):
            continue
        # Since BAU-LISTE B3 (2.12.2026) the groups are listed once their build has a Mac, beside the running build;
        # then queued_macs has counted those still waiting. Before that (and in a run from before B3) they follow it.
        listed = groups_listed(jobs, family(job["name"]))
        if listed:
            # E30-121 (23.12.2026): in a run of four groups the shortest follows on the build's Mac (ui.yml, ui-late).
            # Only the plan knows whether one does, so beside three listed groups the next run waits for the build;
            # never in TestFlight's UI flow.
            if release or listed != GROUPS_AT_ONCE - 1:
                continue
            if job.get("status") != "completed":
                return f"{job['name']} running, a group may follow on its Mac"
            if job.get("conclusion") == "success" and ended_ago(job, now) < SETTLE:
                return f"{job['name']} done, a group may follow on its Mac"
            continue
        if job.get("status") != "completed":
            return f"{job['name']} running, its groups follow"
        if job.get("conclusion") == "success" and ended_ago(job, now) < SETTLE:
            return f"{job['name']} done, its groups not listed yet"
    for job in jobs:
        if base(job["name"]) not in PLAN_JOBS or job.get("conclusion") != "success" or ended_ago(job, now) >= SETTLE:
            continue
        queue, fam = step(job, QUEUE_STEP), family(job["name"])
        if (not queue or queue.get("conclusion") != "skipped") and not any(
                is_mac(other) and family(other["name"]) == fam for other in jobs):
            return f"{job['name']} done, its Mac jobs not listed yet"
    for job in jobs:
        if is_group(job) and lost_group(job) and replacement_pending(jobs, job, now):
            return f"{job['name']} got no Mac, its replacement follows ({REPLACE_WATCH})"
    return ""


def groups_listed(jobs, fam):
    """How many groups of the family `fam` (this workflow, or a called one in TestFlight) are listed."""
    return len({other["name"] for other in jobs if is_group(other) and family(other["name"]) == fam})


def lost_group(job):
    """A group job GitHub ended before it had a Mac: red, no runner, no step started (Z28)."""
    steps = job.get("steps")
    return (job.get("status") == "completed" and job.get("conclusion") in ("cancelled", "failure", "timed_out")
            and not job.get("runner_id") and isinstance(steps, list)
            and not any(s.get("started_at") and s.get("status") != "queued" for s in steps if isinstance(s, dict)))


def replacement_pending(jobs, lost, now):
    """Whether the run's ui-watch (REPLACE_WATCH) may still replace `lost` in this run: it has not ended, or it ended
    green less than SETTLE seconds ago and no second job of that group is listed yet (GitHub lists the job ui-replace
    once the watch has ended). A replacement that is listed waits like any group (queued_macs) or has its Mac."""
    fam = family(lost["name"])
    watch = [job for job in jobs if base(job.get("name") or "") == REPLACE_WATCH and family(job["name"]) == fam]
    if any(job.get("status") != "completed" for job in watch):
        return True
    twin = any(other is not lost and other.get("name") == lost["name"] for other in jobs)
    return not twin and any(job.get("conclusion") == "success" and ended_ago(job, now) < SETTLE for job in watch)


def holding(jobs):
    return sum(1 for job in jobs if is_mac(job) and job.get("status") == "in_progress")


def length(job):
    name = job.get("name") or ""
    return next(((median, p90) for part, median, p90 in LENGTHS if part in name), OTHER_LENGTH)


def wanted(jobs, release=False):
    """Macs a run ahead still asks for (rough): its jobs not started, all MACS when none is listed
    yet (its UI build, then its groups and core-macos), and its groups when its UI build runs."""
    if not any(is_mac(job) for job in jobs):
        return MACS
    more = len(queued_macs(jobs, release))
    for job in jobs:
        if BUILD.match(base(job["name"])) and job.get("status") != "completed":
            fam = family(job["name"])
            # Its build's Mac goes to a group. Its groups not listed yet ask for groups_at_once Macs after it; since
            # BAU-LISTE B3 they are listed beside the running build, and queued_macs has counted them already.
            more += (0 if groups_listed(jobs, fam) else groups_at_once(jobs, fam, release)) - 1
    return max(1, more)


def estimate(ahead, all_jobs, now):
    """(earliest, likely, latest) minutes until the run goes; a rough guess, no promise. The runs
    ahead want `wanted` Macs; free ones count at once, the others come when the Mac jobs that run
    now end (LENGTHS from their start), plus START_UP for the runs ahead to start theirs."""
    busy = []
    for jobs in all_jobs.values():
        for job in jobs:
            start = parse_time(job.get("started_at"))
            if is_mac(job) and job.get("status") == "in_progress" and start:
                gone = (now - start).total_seconds() / 60
                median, p90 = length(job)
                busy.append((max(1.0, median - gone), max(2.0, p90 - gone)))
    want = sum(wanted(jobs, release) for _, _, jobs, release in ahead)
    need, k = want - max(0, MACS - len(busy)), len(ahead)
    if need <= 0:
        return 1, START_UP + 1, 2 * START_UP * k + 2
    likely = sorted(b[0] for b in busy)
    latest = sorted(b[1] for b in busy)
    if need <= len(busy):
        soon, late = likely[need - 1], latest[need - 1]
    else:  # more Macs wanted than run now: after the last one, at least one more group
        soon, late = (likely[-1] if busy else 0) + 25, (latest[-1] if busy else 0) + 60
    return (max(1, round(soon * 0.75)), round(soon + START_UP), round(late + START_UP * (k + 1)))


class Queue:
    """What the API shows about the other runs, one look at a time."""

    def __init__(self, api, repo, own_id, now):
        self.api, self.repo, self.own_id, self.now = api, repo, own_id, now
        self.own, self.runs, self.kinds, self.jobs = None, {}, {}, {}

    def jobs_of(self, run, fresh=False):
        if fresh or run["id"] not in self.jobs:
            jobs, page = [], 1
            while True:
                answer = self.api(f"actions/runs/{run['id']}/jobs", filter="latest", per_page=100, page=page)
                jobs += answer.get("jobs") or []
                if len(jobs) >= answer.get("total_count", 0) or not answer.get("jobs") or page >= PAGES:
                    break
                page += 1
            self.jobs[run["id"]] = jobs
        return self.jobs[run["id"]]

    def active_runs(self):
        """Every active run once: the lists of ACTIVE in turn (running, queued, running again)."""
        runs = {}
        for status in ACTIVE:
            for page in range(1, PAGES + 1):
                answer = self.api("actions/runs", status=status, per_page=100, page=page)
                listed = answer.get("workflow_runs") or []
                for run in listed:
                    runs.setdefault(run["id"], run)
                if page * 100 >= answer.get("total_count", 0) or not listed:
                    break
        return list(runs.values())

    def scan(self):
        """A full look: every active run, the jobs of every Mac workflow's run. Gives the runs ahead."""
        now = self.now()
        oldest = (now - dt.timedelta(hours=MAX_AGE_HOURS)).strftime("%Y-%m-%dT%H:%M:%SZ")
        runs = [run for run in self.active_runs() if (run.get("created_at") or "") >= oldest
                or run["id"] == self.own_id]
        self.own = next((run for run in runs if run["id"] == self.own_id), None) or self.api(f"actions/runs/{self.own_id}")
        others = [run for run in runs if run["id"] != self.own_id]
        prs = {}
        if any(workflow(run) == "ui.yml" and run.get("event") == "pull_request" for run in others):
            for page in range(1, PAGES + 1):
                listed = self.api("pulls", state="open", per_page=100, page=page)
                prs.update({pr["head"]["ref"]: pr for pr in listed
                            if ((pr.get("head") or {}).get("repo") or {}).get("full_name") == self.repo})
                if len(listed) < 100:
                    break
        gone = superseded(runs + ([] if self.own in runs else [self.own]))
        self.runs = {run["id"]: run for run in others}
        self.kinds = {run["id"]: "superseded" if run["id"] in gone else kind(run, self.repo, prs) for run in others}
        self.jobs = {}
        for run in others:
            if workflow(run) in MAC_WORKFLOWS and self.kinds[run["id"]] not in ("dependabot", "closed"):
                self.jobs_of(run)
        return self.ahead([run for run in others if self.kinds[run["id"]] in FULL and order(run) < order(self.own)])

    def ahead(self, candidates, fresh=False):
        """[(run, why it waits, its jobs, release)] of the candidates that still wait for Macs."""
        out = []
        for run in sorted(candidates, key=order):
            jobs = self.jobs_of(run, fresh)
            if workflow(run) == "ui.yml" and bypass(jobs):
                self.kinds[run["id"]] = bypass(jobs)
                continue
            release = self.kinds.get(run["id"]) == "testflight"
            why = waiting(jobs, self.now(), release)
            if why:
                out.append((run, why, jobs, release))
        return out

    def recheck(self, ahead):
        """A light look: the jobs of the first run ahead that still waits (one call while it waits; the
        runs behind it are read again once it has its Macs, or in the next full look)."""
        for number, (run, _, _, _) in enumerate(ahead):
            first = self.ahead([run], fresh=True)
            if first:
                return first + ahead[number + 1:]
        return []


def describe(queue, run):
    """'run 46748528487 (pull request #69, created 21:24:43 UTC)' and the like (no names of people)."""
    what, name, branch = queue.kinds.get(run["id"], ""), workflow(run), run.get("head_branch")
    numbers = [pr.get("number") for pr in run.get("pull_requests") or [] if pr.get("number")]
    if name == "ui.yml" and run.get("event") == "pull_request":
        where = f"pull request #{numbers[0]}" if numbers else f"pull request branch {branch}"
    elif name == "ui.yml":
        where = f"by hand on {branch}" if what == "full" else f"{what} on {branch}"
    else:
        where = {"testflight": "TestFlight", "mac-proof": "Mac proof", "ci": "CI"}.get(what, name) + f" on {branch}"
    return f"run {run['id']} ({where}, created {str(run.get('created_at', ''))[11:19]} UTC)"


def capital(text):
    return text[:1].upper() + text[1:]


def decide(queue, sleep=time.sleep, clock=time.monotonic, limit=LIMIT, poll=POLL, release=False, once=False):
    """Waits for the run's turn (module docstring). Gives (log lines, summary lines). Every failure lets the run
    go with all its Macs, its turn not checked from then on, as before A100."""
    start = clock()
    log, notes = [], []
    if release:
        what = (f"{RELEASE_GROUPS_AT_ONCE} groups at once as always in TestFlight's UI flow "
                "(beside its stress pass and Release smoke test)")
    else:
        what = f"all {MACS} Macs ({GROUPS_AT_ONCE} groups at once)"

    def go(why, warn=""):
        waited = (clock() - start) / 60
        if warn:
            log.append(f"MAC_QUEUE_UNCHECKED {warn}: the run goes after {waited:.0f} min with {what}")
            log.append(f"::warning title=Mac queue (counted)::MAC_QUEUE_UNCHECKED {warn}: this run went after {waited:.0f} "
                       f"min without its turn checked, with {what} (A100: the queue never blocks for ever)")
            head = f"### Mac queue: went after {waited:.0f} min without its turn checked, {what}"
            notes.append(f"- MAC_QUEUE_UNCHECKED {warn} (counted).")
        else:
            log.append(f"MAC_QUEUE go after {waited:.0f} min: {why}")
            log.append(f"MAC_QUEUE {what}")
            head = f"### Mac queue: went after {waited:.0f} min, {what}"
            notes.append(f"- {capital(why)}.")
        # The calls of the hour left after the last one (X-RateLimit-Remaining): whether the token's hour is as short
        # as the docs say is measured from these lines (R2-M1).
        left = "unknown" if queue.api.left is None else queue.api.left
        log.append(f"MAC_QUEUE_API_CALLS {queue.api.calls} (left in the hour: {left})")
        notes.append(f"- API calls: {queue.api.calls} ({left} of the hour left).")
        return log, [head] + notes

    def place(ahead, when):
        """Log lines on the runs ahead and the estimate; gives the same as one summary line."""
        early, likely, late = estimate(ahead, queue.jobs, queue.now())
        names = "; ".join(f"{describe(queue, run)}: {why}" for run, why, _, _ in ahead)
        log.append(f"MAC_QUEUE {when}place {len(ahead) + 1}: {len(ahead)} earlier full run(s) wait for Macs: {names}")
        log.append(f"MAC_QUEUE estimate (no promise): earliest {early} min, likely {likely} min, latest {late} min")
        return (f"- Place {len(ahead) + 1} at the start: {names}. Estimate then (no promise): earliest {early} min, "
                f"likely {likely} min, latest {late} min.")

    try:
        ahead = queue.scan()
    except Budget as error:
        return go("", f"API budget ({error})")
    except Exception as error:  # noqa: BLE001 - never block a run on the API (TooLong cannot come before LIMIT)
        return go("", f"unreadable ({type(error).__name__}: {error})")
    if ahead:
        notes.append(place(ahead, ""))
    else:
        log.append("MAC_QUEUE place 1: no earlier full run waits for Macs")
        notes.append("- Place 1: no earlier full run waited for Macs.")
    looks = 0
    try:
        while ahead and not once:
            waited = clock() - start
            if waited >= limit:
                raise TooLong()
            sleep(min(poll, limit - waited))
            looks += 1
            if looks % FULL_EVERY == 0:
                ahead = queue.scan()
                if ahead:
                    place(ahead, f"after {(clock() - start) / 60:.0f} min: ")
            else:
                ahead = queue.recheck(ahead) or queue.scan()  # all active runs again before the run goes
    except TooLong:
        return go("", f"time limit ({limit // 60} min)")
    except Budget as error:
        return go("", f"API budget ({error})")
    except Exception as error:  # noqa: BLE001
        return go("", f"unreadable ({type(error).__name__}: {error})")
    if ahead:  # --once
        return go(f"one look only (--once): place {len(ahead) + 1}, this run would wait")
    return go("no earlier full run waits for Macs" + (" any more" if looks else ""))


def write(path, lines):
    if path and lines:
        with open(path, "a", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")


def main(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument("--release", action="store_true")
    parser.add_argument("--once", action="store_true")
    args = parser.parse_args(argv)
    begin = time.monotonic()
    api = Api(http_get, too_long=lambda: time.monotonic() - begin > LIMIT + GRACE)
    try:
        own_id = int(os.environ.get("GITHUB_RUN_ID") or 0)
        queue = Queue(api, os.environ.get("GITHUB_REPOSITORY", ""), own_id, lambda: dt.datetime.now(dt.timezone.utc))
        log, summary = decide(queue, release=args.release, once=args.once)
    except Exception as error:  # noqa: BLE001 - the step never fails the plan job
        log = [f"MAC_QUEUE_UNCHECKED failed ({type(error).__name__}: {error}): the run goes with all {MACS} Macs",
               f"::warning title=Mac queue (counted)::MAC_QUEUE_UNCHECKED failed ({type(error).__name__}): this run went "
               "without its turn checked"]
        summary = [f"### Mac queue: failed ({type(error).__name__}), the run went with all {MACS} Macs",
                   "- MAC_QUEUE_UNCHECKED failed (counted)."]
    print("\n".join(log), flush=True)
    write(os.environ.get("GITHUB_STEP_SUMMARY"), summary)
    return 0


if __name__ == "__main__":
    sys.exit(main())
