#!/usr/bin/env python3
"""The numbers of the morning report and of the weekly build-pipeline KPI, as one small report
(BAU-LISTE B2 #9; Fuchs 4.12.2026 on moving routine work into the pipeline: "Ja 1 und 2 kann man
machen").

A thread gathered these call by call through the API every morning and every Thursday. One run of
kennzahl.yml now reads them (conductor.py starts it at 07:00 UTC, before the morning report and the
weekly KPI; by hand too) and writes Markdown (the job summary and the artifact `kennzahl`) and JSON
(the same artifact). Everything also goes to the job log as KENNZAHL_ lines, and the headline to the
job as notices (check-run annotations): a thread in a container reads those two (its proxy refuses
artifact downloads, and the REST API does not serve the job summary). Nothing is written to the
repository and nothing is decided: it never fails its run (exit 0; the step also has
continue-on-error and its own time limit).

What it reads, for the last DAYS days up to now:
  - first the limits of the project instructions (E30-15): a full UI run of a pull request from
    Ready to its verdict "well under 70 minutes" (each one at 70 or more is named), and at most 1 in
    10 finished UI runs red without a real fault. A red attempt is judged by its red jobs with the
    rules of the UI gate and the upload check (flaky_history.outcome): "no result" (simulator or
    XCTest in every pass) and "machinery" (runner, download, checkout, boot) are never a real fault;
    "test red" (a test, the app or its build) and "verdict only" (no job red, the verdict
    refused, as the lock after a red of the same app and tests does) need a look. So the share is
    given as at least (sure) and at most (all red);
  - every full UI run of a pull request ("UI verdict (full)" finished, a Mac used): Ready (the run's
    creation) to the verdict, to its first Mac job, the Mac queue's wait (the plan job's MAC_QUEUE
    line, one call each), its longest Mac job, its Mac minutes, attempts; a verdict without a Mac
    (documentation) is only counted;
  - red and cancelled attempts of UI flow, TestFlight and the stress pass, with their kind;
  - main: the newest run of each night workflow, of the daily build and of TestFlight, and the
    newest build tag (build-NN);
  - the open pull requests with the full verdict of their head commit and their newest UI run;
  - the entries of .github/ui-report-only.json and the days they still hold (a build for testers
    needs an empty list or the owner's word per entry).
Not here: the Mac idle time while work was ready (A31, mac_idle.py; minutes of calls per day).

Usage: GH_TOKEN=... GITHUB_REPOSITORY=owner/repo kennzahl.py [--days 1] [--out build/kennzahl] [--max-calls 250]
"""
from __future__ import annotations

import argparse
import collections
import datetime
import json
import os
import re
import statistics
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import earlier_attempts  # noqa: E402
import flaky_history  # noqa: E402
import ui_evidence  # noqa: E402
import upload_mac  # noqa: E402

FULL_VERDICT = "UI verdict (full)"
RUN_LIMIT = 70  # minutes from Ready to the verdict: "deutlich unter 70 Minuten" (project instructions)
UNREAL_LIMIT = 0.1  # "höchstens 1 von 10 Läufen rot ohne echten Fehler"
UI_WORKFLOWS = flaky_history.WORKFLOWS  # UI flow, TestFlight, the stress pass
# The newest run on main of each: the night (conductor.py TIMETABLE), the daily build, TestFlight.
MAIN_WORKFLOWS = ("code-checks.yml", "ui-stress.yml", "nightly.yml", "sanitize.yml", "codeql.yml", "ui.yml", "daily-build.yml",
                  "testflight.yml")
MAX_CALLS = 250  # a week: about 90 runs to read (2.–9.12.2026: 68 UI flow, 12 TestFlight, 7 stress)
DEADLINE = 480  # seconds; the step has timeout-minutes: 10
UNREAL = ("no result", "machinery")
PLAN = "UI plan (which groups run)"
# The Mac queue's wait, in the plan job's log (mac_queue.py): "MAC_QUEUE go after 12 min: ...".
QUEUE = re.compile(r"MAC_QUEUE(?:_UNCHECKED)? .*?go(?:es)? after (\d+) min")
KINDS = ("test red", "verdict only", "no result", "machinery", "cancelled")
# Jobs that only judge or sum up others (red whenever something before them was, or a gate
# refused): never the cause of a red attempt. Names as GitHub shows them (after " / " for a job of
# a called workflow).
SUMMING = ("UI verdict", "UI stress verdict", "UI known red", "UI summary", "UI groups without a Mac", "UI gate",
           "Repeats and flaky tests", "Tag the TestFlight build", "Dependabot", "UI results of the Macs")


def parse(text: str | None) -> datetime.datetime | None:
    return datetime.datetime.fromisoformat(text.replace("Z", "+00:00")) if text else None


def minutes(start: str | None, end: str | None) -> float | None:
    a, b = parse(start), parse(end)
    return round((b - a).total_seconds() / 60, 1) if a and b else None


def short(job: dict) -> str:
    return job.get("name", "").split(" / ")[-1]


def is_mac(job: dict) -> bool:
    return any(str(label).startswith(("xcode-", "macos")) for label in job.get("labels") or [])


def summing(job: dict) -> bool:
    return short(job).startswith(SUMMING)


def by_attempt(run: dict, jobs: list[dict]) -> dict[int, list[dict]]:
    found: dict[int, list[dict]] = collections.defaultdict(list)
    for job in jobs:
        found[int(job.get("run_attempt") or run.get("run_attempt") or 1)].append(job)
    return found


def state(run: dict, attempt: int, jobs: list[dict]) -> str | None:
    """success, failure or cancelled; None while the attempt runs. The newest attempt has the run's
    conclusion; an earlier one is red when a job of it failed."""
    if attempt == int(run.get("run_attempt") or 1):
        return run.get("conclusion") if run.get("status") == "completed" else None
    if any(job.get("conclusion") == "failure" for job in jobs):
        return "failure"
    return "cancelled" if any(job.get("conclusion") == "cancelled" for job in jobs) else "success"


def apple_red(jobs: list[dict]) -> bool:
    """Whether Apple has not accepted the build these jobs uploaded (testflight.yml, job apple)."""
    return any(job.get("name") == upload_mac.APPLE and job.get("conclusion") not in (None, "success", "skipped") for job in jobs)


def kind(jobs: list[dict]) -> str:
    """Why a red attempt was red, from the outcome of its own jobs (not the verdicts): the first of
    KINDS that one of them has; "verdict only" when none is red."""
    if apple_red(jobs):
        return "test red"  # refused by Apple (Build 123, Z579) or no answer: never the machinery's by itself, someone has to look
    found = {flaky_history.outcome(job) for job in jobs if not summing(job)}
    return next((k for k in KINDS if k in found), "verdict only")


def red_jobs(jobs: list[dict]) -> list[str]:
    return [short(j) for j in jobs if not summing(j) and flaky_history.outcome(j) not in (None, "green")]


def full_run(run: dict, jobs: list[dict]) -> dict | None:
    """A full UI run of a pull request with its verdict, or None (smoke, quick, night, running).
    Mac minutes 0 is a verdict without a Mac (documentation, E30-9)."""
    if run.get("event") != "pull_request":
        return None
    latest = by_attempt(run, jobs).get(int(run.get("run_attempt") or 1), [])
    verdict = next((j for j in latest if short(j) == FULL_VERDICT and j.get("conclusion") in ("success", "failure")), None)
    if not verdict:
        return None
    macs = [j for j in latest if is_mac(j) and (minutes(j.get("started_at"), j.get("completed_at")) or 0) > 0]
    longest = max(macs, key=lambda j: minutes(j["started_at"], j["completed_at"]) or 0, default=None)
    first = min((j["started_at"] for j in macs), default=None)
    plan = next((j for j in latest if short(j) == PLAN), None)
    return {
        "run": run["id"], "pr": [p.get("number") for p in run.get("pull_requests") or []], "branch": run.get("head_branch"),
        "sha": (run.get("head_sha") or "")[:8], "attempt": int(run.get("run_attempt") or 1), "ready": run.get("created_at"),
        "verdict_at": verdict.get("completed_at"), "verdict": verdict["conclusion"],
        "ready_to_verdict": minutes(run.get("created_at"), verdict.get("completed_at")),
        "first_mac_after": minutes(run.get("created_at"), first), "queue_minutes": None, "plan_job": plan.get("id") if plan else None,
        "longest": short(longest).split(" [")[0] if longest else None,
        "longest_minutes": minutes(longest["started_at"], longest["completed_at"]) if longest else None,
        "mac_minutes": round(sum(minutes(j["started_at"], j["completed_at"]) or 0 for j in macs), 1),
    }


def queue_minutes(api, job_id: int) -> int | None:
    """The Mac queue's wait of a run, from its plan job's log (None when the line is not there)."""
    text = api.download(f"{flaky_history.API}/repos/{api.repo}/actions/jobs/{job_id}/logs").decode("utf-8", "replace")
    found = QUEUE.search(text)
    return int(found.group(1)) if found else None


def runs_and_jobs(api, since: datetime.datetime, capped: list[str]) -> list[tuple[dict, list[dict]]]:
    """The runs of the UI workflows created in the window, newest first, each with the jobs of all
    its attempts (none read for a run cancelled as a whole: superseded, nothing to judge)."""
    runs = []
    for workflow in UI_WORKFLOWS:
        runs += flaky_history.listing(api, f"actions/workflows/{workflow}/runs", "workflow_runs", capped, workflow,
                                      created=f">={since:%Y-%m-%dT%H:%M:%SZ}")
    runs.sort(key=lambda r: r.get("created_at", ""), reverse=True)
    out = []
    for run in runs:
        cancelled = run.get("conclusion") == "cancelled" and int(run.get("run_attempt") or 1) == 1
        jobs = [] if cancelled else flaky_history.listing(api, f"actions/runs/{run['id']}/jobs", "jobs", capped,
                                                          f"run {run['id']}", filter="all")
        out.append((run, jobs))
    return out


def judge(read: list[tuple[dict, list[dict]]]) -> dict:
    """Finished, red and cancelled attempts and the kinds of the red ones."""
    rows, finished, cancelled = [], 0, 0
    for run, jobs in read:
        attempts = by_attempt(run, jobs) or {int(run.get("run_attempt") or 1): []}
        for attempt in sorted(attempts):
            result = state(run, attempt, attempts[attempt])
            if result == "failure" and upload_mac.only_the_other_mac_missing(
                    [j for j in attempts[attempt] if flaky_history.outcome(j) not in (None, "green")], attempts[attempt]):
                result = "success"  # A209: uploaded; the second request got no Mac and none was needed
            if result in ("success", "failure"):
                finished += 1
            if result == "cancelled":
                cancelled += 1
            if result == "failure":
                rows.append({"run": run["id"], "workflow": (run.get("path") or "").rsplit("/", 1)[-1],
                             "branch": run.get("head_branch"), "event": run.get("event"), "attempt": attempt,
                             "created": run.get("created_at"), "kind": kind(attempts[attempt]),
                             "jobs": red_jobs(attempts[attempt])[:4]})
    kinds = collections.Counter(row["kind"] for row in rows)
    unreal = sum(kinds[k] for k in UNREAL)
    return {"finished": finished, "red": len(rows), "cancelled": cancelled, "kinds": {k: kinds[k] for k in KINDS},
            "unreal_at_least": unreal, "unreal_at_most": len(rows), "reds": rows}


def main_state(api) -> list[dict]:
    rows = []
    for workflow in MAIN_WORKFLOWS:
        answer = api.get(f"actions/workflows/{workflow}/runs", branch="main", per_page=5)
        runs = [r for r in answer.get("workflow_runs") or [] if r.get("event") != "pull_request"]
        if runs:
            r, said = runs[0], runs[0].get("conclusion")
            if workflow == "testflight.yml" and said == "failure":  # A209: red for the request that was not needed, or for real?
                tag = f"build-{r.get('run_number')}"
                if any(ref.get("ref") == f"refs/tags/{tag}" for ref in api.get(f"git/matching-refs/tags/{tag}") or []):
                    jobs = api.get(f"actions/runs/{r['id']}/jobs", per_page=100).get("jobs") or []
                    said = "failure (Apple has not accepted the build)" if apple_red(jobs) else "failure (build uploaded)"
            rows.append({"workflow": workflow, "run": r["id"], "created": r.get("created_at"), "event": r.get("event"),
                         "status": r.get("status"), "conclusion": said, "sha": (r.get("head_sha") or "")[:8]})
        else:
            rows.append({"workflow": workflow, "run": None})
    return rows


def newest_build(api) -> dict | None:
    refs = api.get("git/matching-refs/tags/build-")
    builds = []
    for ref in refs if isinstance(refs, list) else []:
        number = ref.get("ref", "").rsplit("build-", 1)[-1]
        if number.isdigit():
            builds.append((int(number), (ref.get("object") or {}).get("sha", "")[:8]))
    if not builds:
        return None
    number, sha = max(builds)
    ref = next(r for r in refs if r.get("ref", "").endswith(f"build-{number}"))
    if (ref.get("object") or {}).get("type") == "tag":  # an annotated tag: its commit
        sha = ((api.get(f"git/tags/{ref['object']['sha']}").get("object") or {}).get("sha") or sha)[:8]
    return {"tag": f"build-{number}", "sha": sha}


def open_pulls(api, read: list[tuple[dict, list[dict]]]) -> list[dict]:
    """Each open pull request: the full verdict of its head commit (none before the full run is
    there, and none on a commit pushed with [skip ci]) and its newest UI run in the window."""
    rows = []
    pulls = api.get("pulls", state="open", per_page=100)
    for pr in pulls if isinstance(pulls, list) else []:
        head = pr.get("head") or {}
        sha = head.get("sha", "")
        checks = api.get(f"commits/{sha}/check-runs", check_name=FULL_VERDICT, filter="latest", per_page=5)
        newest = max(checks.get("check_runs") or [], key=lambda c: c.get("started_at") or "", default=None)
        mine = [(run, jobs) for run, jobs in read if run.get("event") == "pull_request" and run.get("head_branch") == head.get("ref")]
        run, jobs = mine[0] if mine else (None, [])
        latest = by_attempt(run, jobs).get(int(run.get("run_attempt") or 1), []) if run else []
        verdicts = [short(j) for j in latest if short(j).startswith("UI verdict")]
        rows.append({"pr": pr.get("number"), "title": (pr.get("title") or "")[:60], "draft": bool(pr.get("draft")),
                     "sha": sha[:8], "head_verdict": None if not newest else newest.get("conclusion") or newest.get("status"),
                     "newest_run": run["id"] if run else None, "newest_sha": (run.get("head_sha") or "")[:8] if run else None,
                     "newest_kind": verdicts[0][len("UI verdict "):].strip("()") if verdicts else None,
                     "newest_result": (run.get("conclusion") or run.get("status")) if run else None})
    return rows


def report_only(path: str, now: datetime.datetime) -> list[dict]:
    """The entries with the last day each holds and the days left counting today (0: it holds no more, or not yet:
    an entry dated in the future holds nothing, ui_evidence.report_only_split)."""
    entries = ui_evidence.report_only_entries(path)
    holding, _ = ui_evidence.report_only_split(entries, now)
    rows = []
    for entry in entries:
        until = ui_evidence.report_only_until(entry)
        rows.append({"test": entry["test"], "since": str(ui_evidence.report_only_date(entry["since"])), "until": str(until),
                     "days_left": (until - now.date()).days + 1 if entry in holding else 0, "testers_ok": "testers_ok" in entry})
    return rows


def limits(full: list[dict], reds: dict) -> list[dict]:
    """The limits of E30-15 this report can check, each with over (True, False) and its text."""
    full = [r for r in full if r["mac_minutes"] > 0]
    slow = [r for r in full if (r["ready_to_verdict"] or 0) >= RUN_LIMIT]
    found = [{"limit": f"full UI run under {RUN_LIMIT} min from Ready to its verdict", "over": bool(slow),
              "text": (", ".join(f"run {r['run']} ({'#' + str(r['pr'][0]) if r['pr'] else r['branch']}) "
                                 f"{r['ready_to_verdict']:.0f} min" for r in slow) if slow
                       else f"all {len(full)} under {RUN_LIMIT} min" if full else "no full run in the window")}]
    done = reds["finished"]
    least, most = reds["unreal_at_least"], reds["unreal_at_most"]
    share = (lambda n: f"{100 * n / done:.0f} %") if done else (lambda n: "-")
    found.append({"limit": "at most 1 in 10 finished UI runs red without a real fault", "over": bool(done) and least > UNREAL_LIMIT * done,
                  "possibly": bool(done) and most > UNREAL_LIMIT * done,
                  "text": f"at least {least} of {done} ({share(least)}: no result, machinery), at most {most} ({share(most)}: "
                          f"with {reds['kinds']['test red']} test red, {reds['kinds']['verdict only']} verdict only, "
                          f"{reds['kinds']['cancelled']} cancelled to judge)"})
    return found


def collect(api, now: datetime.datetime, days: int, report_only_path: str) -> dict:
    """Everything of the report. Never raises: a part that could not be read says why."""
    since = now - datetime.timedelta(days=days)
    report: dict = {"since": f"{since:%Y-%m-%dT%H:%M:%SZ}", "until": f"{now:%Y-%m-%dT%H:%M:%SZ}", "days": days,
                    "full_runs": [], "reds": judge([]), "main": [], "build": None, "pulls": [], "report_only": [],
                    "stopped": "", "capped": ""}
    capped: list[str] = []
    read: list[tuple[dict, list[dict]]] = []
    parts = [("runs", lambda: runs_and_jobs(api, since, capped)), ("main", lambda: main_state(api)),
             ("build", lambda: newest_build(api)), ("pulls", lambda: open_pulls(api, read)),
             ("queue", lambda: [run.update(queue_minutes=queue_minutes(api, run["plan_job"]))
                                for run in report["full_runs"] if run["plan_job"] and run["mac_minutes"] > 0])]
    for name, part in parts:
        try:
            api.in_time()
            value = part()
        except flaky_history.OutOfCalls:
            break
        except flaky_history.READ_ERRORS as error:
            report["stopped"] = report["stopped"] or f"{name}: the API did not answer ({type(error).__name__}: {str(error)[:160]})"
            continue
        except Exception as error:  # a report never fails its run
            report["stopped"] = report["stopped"] or f"{name}: it failed ({type(error).__name__}: {str(error)[:160]})"
            continue
        if name == "runs":
            read += value
            report["full_runs"] = sorted((r for r in (full_run(run, jobs) for run, jobs in value) if r),
                                         key=lambda r: r["ready"] or "")
            report["reds"] = judge(value)
        elif name != "queue":
            report[name] = value
    try:
        report["report_only"] = report_only(report_only_path, now)
    except (OSError, ValueError, KeyError, TypeError) as error:
        report["stopped"] = report["stopped"] or f"report-only list: {type(error).__name__}: {str(error)[:160]}"
    report["stopped"] = report["stopped"] or api.stopped
    report["capped"] = "; ".join(capped)
    report["calls"] = api.count
    report["limits"] = limits(report["full_runs"], report["reds"])
    if capped:
        for limit in report["limits"]:
            limit["possibly"] = True
    return report


def p75(values: list[float]) -> float:
    """The 75th percentile, as the weekly KPI gives it (A100: median, p75, longest)."""
    return statistics.quantiles(values, n=4, method="inclusive")[2] if len(values) > 1 else values[0]


def cell(value) -> str:
    return "-" if value is None or value == "" else str(value)


def markdown(report: dict) -> str:
    over = [l for l in report["limits"] if l["over"]]
    possibly = [l for l in report["limits"] if not l["over"] and l.get("possibly")]
    md = [f"### Build pipeline numbers: the last {report['days']} day(s), {report['since'][:16]} to {report['until'][:16]} UTC", ""]
    if over:
        md += ["**Over a limit (Fuchs hears it at once, E30-15):**", ""] + [f"- {l['limit']}: {l['text']}" for l in over] + [""]
    if possibly:
        md += ["**Possibly over a limit (red runs to judge):**", ""] + [f"- {l['limit']}: {l['text']}" for l in possibly] + [""]
    md += ["Limits:", ""] + [f"- {mark(l)}: {l['limit']}: {l['text']}" for l in report["limits"]] + [""]
    full = [r for r in report["full_runs"] if r["mac_minutes"] > 0]
    docs = len(report["full_runs"]) - len(full)
    times = [r["ready_to_verdict"] for r in full if r["ready_to_verdict"] is not None]
    md += ["#### Full UI runs of pull requests", ""]
    if times:
        md += [f"{len(full)} run(s) with Macs; Ready to verdict median {statistics.median(times):.0f} min, p75 {p75(times):.0f}, "
               f"max {max(times):.0f} min; "
               f"green {sum(1 for r in full if r['verdict'] == 'success')}."
               + (f" Verdicts without a Mac (documentation): {docs}." if docs else ""), "",
               "| PR | Run | Attempt | Ready (UTC) | To verdict | To first Mac | Mac queue | Longest Mac job | Mac minutes | Verdict |",
               "|---|---|---|---|---|---|---|---|---|---|"]
        for r in full:
            pr = ", ".join(f"#{n}" for n in r["pr"]) or cell(r["branch"])
            md.append(f"| {pr} | {r['run']} | {r['attempt']} | {cell(r['ready'])[5:16]} | {cell(r['ready_to_verdict'])} min | "
                      f"{cell(r['first_mac_after'])} min | {cell(r['queue_minutes'])} min | {cell(r['longest'])} "
                      f"({cell(r['longest_minutes'])} min) | {r['mac_minutes']} | {r['verdict']} |")
    else:
        md.append("None with Macs in the window." + (f" Verdicts without a Mac (documentation): {docs}." if docs else ""))
    reds = report["reds"]
    md += ["", "#### Red attempts (UI flow, TestFlight, stress pass)", "",
           f"{reds['finished']} finished, {reds['red']} red, {reds['cancelled']} cancelled. Red by kind: "
           + ", ".join(f"{k} {n}" for k, n in reds["kinds"].items()) + ".", ""]
    if reds["reds"]:
        md += ["| Run | Workflow | Branch | Event | Attempt | Kind | Red jobs |", "|---|---|---|---|---|---|---|"]
        md += [f"| {r['run']} | {r['workflow']} | {cell(r['branch'])} | {cell(r['event'])} | {r['attempt']} | {r['kind']} | "
               f"{', '.join(j.split(' [')[0] for j in r['jobs']) or '-'} |" for r in reds["reds"][:40]]
    md += ["", "#### main", "", "| Workflow | Run | Created (UTC) | Event | Result | Commit |", "|---|---|---|---|---|---|"]
    for r in report["main"]:
        md.append(f"| {r['workflow']} | {cell(r.get('run'))} | {cell(r.get('created'))[5:16]} | {cell(r.get('event'))} | "
                  f"{cell(r.get('conclusion') or r.get('status'))} | {cell(r.get('sha'))} |")
    build = report["build"]
    md += ["", f"Newest TestFlight build tag: {build['tag']} (commit {build['sha']})." if build else "Newest TestFlight build tag: -.",
           "", "#### Open pull requests", ""]
    if report["pulls"]:
        md += ["| PR | Title | Draft | Head | Full verdict of the head | Newest UI run | Its result |", "|---|---|---|---|---|---|---|"]
        md += [f"| #{p['pr']} | {p['title'].replace('|', '/')} | {'yes' if p['draft'] else 'no'} | {p['sha']} | {cell(p['head_verdict'])} | "
               f"{cell(p['newest_run'])} ({cell(p['newest_kind'])}, {cell(p['newest_sha'])}) | {cell(p['newest_result'])} |"
               for p in report["pulls"]]
    else:
        md.append("None.")
    md += ["", "#### Report-only entries (.github/ui-report-only.json)", ""]
    if report["report_only"]:
        md += ["| Test | Since | Holds through | Days left | Testers' build allowed |", "|---|---|---|---|---|"]
        md += [f"| {e['test']} | {e['since']} | {e['until']} | {e['days_left']} | {'yes' if e['testers_ok'] else 'no'} |"
               for e in report["report_only"]]
    else:
        md.append("None (the list is empty: a build for testers may go).")
    md += ["", f"API calls: {report.get('calls', 0)}."
           + (f" Stopped early: {report['stopped']}." if report["stopped"] else "")
           + (f" Lists cut: {report['capped']}." if report["capped"] else "")]
    return "\n".join(md) + "\n"


def mark(limit: dict) -> str:
    return "OVER" if limit["over"] else "to judge" if limit.get("possibly") else "ok"


def log_lines(report: dict) -> list[str]:
    """KENNZAHL_ lines for the job log and the notices on the job (one REST call reads them)."""
    reds = report["reds"]
    full = [r for r in report["full_runs"] if r["mac_minutes"] > 0]
    times = [r["ready_to_verdict"] for r in full if r["ready_to_verdict"] is not None]
    lines = [f"KENNZAHL_WINDOW since={report['since']} until={report['until']} days={report['days']} calls={report.get('calls', 0)}"]
    lines += [f"KENNZAHL_LIMIT {mark(l).replace(' ', '_')} {l['limit']}: {l['text']}" for l in report["limits"]]
    lines += [f"KENNZAHL_FULL_RUN run={r['run']} pr={','.join(map(str, r['pr'])) or '-'} branch={r['branch']} attempt={r['attempt']} "
              f"ready_to_verdict={r['ready_to_verdict']} to_first_mac={r['first_mac_after']} mac_queue={r['queue_minutes']} "
              f"mac_minutes={r['mac_minutes']} verdict={r['verdict']}" for r in full]
    lines.append(f"KENNZAHL_REDS finished={reds['finished']} red={reds['red']} cancelled={reds['cancelled']} "
                 + " ".join(f"{k.replace(' ', '_')}={n}" for k, n in reds["kinds"].items()))
    lines += [f"KENNZAHL_RED run={r['run']} workflow={r['workflow']} branch={r['branch']} event={r['event']} attempt={r['attempt']} "
              f"kind={r['kind'].replace(' ', '_')} jobs={'; '.join(j.split(' [')[0] for j in r['jobs']) or '-'}" for r in reds["reds"][:40]]
    lines += [f"KENNZAHL_MAIN workflow={r['workflow']} run={r.get('run')} created={r.get('created')} "
              f"result={r.get('conclusion') or r.get('status')} sha={r.get('sha')}" for r in report["main"]]
    if report["build"]:
        lines.append(f"KENNZAHL_BUILD tag={report['build']['tag']} sha={report['build']['sha']}")
    lines += [f"KENNZAHL_PR pr={p['pr']} draft={str(p['draft']).lower()} head_verdict={p['head_verdict']} newest_run={p['newest_run']} "
              f"newest_kind={p['newest_kind']} newest_result={p['newest_result']}" for p in report["pulls"]]
    lines += [f"KENNZAHL_REPORT_ONLY test={e['test']} until={e['until']} days_left={e['days_left']}"
              for e in report["report_only"]]
    if report["stopped"]:
        lines.append(f"KENNZAHL_STOPPED {report['stopped']}")
    if report["capped"]:
        lines.append(f"KENNZAHL_INCOMPLETE {report['capped']}")
    median = f"{statistics.median(times):.0f}" if times else "-"
    entries = len(report["report_only"])
    # As notices on the job (check-run annotations), escaped as the runner reads them ('%', ',' and ':' in a title).
    lines.append(earlier_attempts.command(
        "notice", f"Kennzahl ({report['days']} day(s))",
        f"{len(full)} full PR run(s) with Macs, Ready to verdict median {median} min; {reds['red']} of {reds['finished']} "
        f"finished UI runs red (at least {reds['unreal_at_least']} without a real fault, at most {reds['unreal_at_most']}); "
        f"{len(report['pulls'])} open PR(s); {entries} report-only entr{'y' if entries == 1 else 'ies'}"))
    lines += [earlier_attempts.command("warning", "Kennzahl over its limit", f"{l['limit']}: {l['text']}")
              for l in report["limits"] if l["over"]]
    return lines


def main(argv: list[str] | None = None, api=None, now: datetime.datetime | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--days", type=int, default=1)
    parser.add_argument("--out", default=os.path.join("build", "kennzahl"))
    parser.add_argument("--max-calls", type=int, default=MAX_CALLS)
    parser.add_argument("--report-only", default=ui_evidence.REPORT_ONLY_FILE)
    args = parser.parse_args(argv)
    try:
        if api is None:
            token, repo = os.environ.get("GH_TOKEN", ""), os.environ.get("GITHUB_REPOSITORY", "")
            if not token or not repo:
                print("KENNZAHL_STOPPED no GH_TOKEN or GITHUB_REPOSITORY, nothing read")
                return 0
            api = flaky_history.Api(token, repo, args.max_calls)
            api.max_pages = 3
        api.deadline = DEADLINE
        report = collect(api, now or datetime.datetime.now(datetime.timezone.utc), max(1, args.days), args.report_only)
        os.makedirs(args.out, exist_ok=True)
        with open(os.path.join(args.out, "kennzahl.md"), "w", encoding="utf-8") as f:
            f.write(markdown(report))
        with open(os.path.join(args.out, "kennzahl.json"), "w", encoding="utf-8") as f:
            json.dump(report, f, ensure_ascii=False, indent=1)
        print("\n".join(log_lines(report)))
    except Exception as error:  # a report never fails its run
        print(f"KENNZAHL_STOPPED it failed ({type(error).__name__}: {str(error)[:200]})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
