"""The speed of the app at night, against its own average (A176, 22.12.2026; nightly.yml, jobs "Speed and slow UI tests (macOS)" and
"Speed against its own average").

Until A176 PerformanceUITests ran in every full UI run (6.6 Mac minutes) and could not turn red: nothing compared its values, and
two of its three had none. XCTest's `measure` never wrote one here (first seen in run 44875998902, 16.11.2026; none in 78 full
runs from 5. to 22.12., and the result bundle's table PerformanceMetrics is empty too). So the tests now take the time
themselves and print it (UI_PERF), and this script reads those lines from the log of the Mac job, of this run and of the nights
before on main. Red when:

- a value of LIMITS is missing (no value is no green), or the log does not say on what it was measured;
- a value is above its factor times the median of the last NIGHTS nights with the same Xcode, iOS and simulator (SPEED_ON,
  from toolchain.json). With fewer than NEEDED such nights it only reports; a new Xcode starts a new average.

Only a night whose own verdict was green counts. With the red ones a slowdown would become the usual after seven nights and
turn green with nobody having done anything (second check of package 4, 22.12.2026, M3). So it stays red until the app is
fast again, or until somebody accepts the new level: set COUNT_FROM to the number of the last red run, with the reason
beside it; the next NEEDED nights only report and make the new average.

The factor of the analysis: 78 runs, median 147 s, 80 % between 128 and 166 s, the slowest 215 s; no run was above 1.41 times the
median of the 14 before it. So 1.6 stays quiet on a busy Mac and finds an analysis that takes two thirds longer. The launch has no
history yet, so its factor is wider until the nights have measured it. All of it shows a trend between nights on a
simulator, never what an iPhone does.

  python3 .github/scripts/speed.py on
  python3 .github/scripts/speed.py judge --run 123 [--branch main]
Environment of judge: GH_TOKEN, GITHUB_REPOSITORY (ui_evidence.api).
"""
from __future__ import annotations

import argparse
import json
import os
import re
import statistics
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import earlier_attempts  # noqa: E402
import ui_evidence  # noqa: E402

TOOLCHAIN = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "toolchain.json")
JOB = "Speed and slow UI tests (macOS)"
JUDGE = "Speed against its own average"  # the job of `judge`
WORKFLOW = "nightly.yml"
NIGHTS, NEEDED = 14, 7
COUNT_FROM = 0  # only nights after this run count; a new level that somebody has accepted (above)
LIMITS = {"launch": 2.0, "analysis": 1.6}  # what PerformanceUITests prints -> its factor
VALUE = re.compile(r"(?:^|\s)UI_PERF (\w+) (\d+(?:\.\d+)?) s\s*$", re.M)
ON = re.compile(r"(?:^|\s)SPEED_ON (.+?)\s*$", re.M)
MEASURED = re.compile(r"(?:^|\s)SPEED_JOB (\d+)\s*$", re.M)


def machine(path: str = TOOLCHAIN) -> str:
    """What the values depend on besides the app."""
    with open(path, encoding="utf-8") as f:
        pins = json.load(f)
    return f"Xcode {pins['xcode']['version']}, iOS {pins['runtime']['version']}, {pins['simulators']['pro']['name']}"


def of_log(text: str | None) -> dict:
    """{"on": machine, name: its value} of a job log. Several values of one name (five launches): their median, so that one
    stall of the Mac does not count. A line shown twice (live and in the report) shows all of them twice."""
    found: dict[str, list[float]] = {}
    for name, value in VALUE.findall(text or ""):
        found.setdefault(name, []).append(float(value))
    on = ON.search(text or "")
    return {"on": on.group(1) if on else None, **{name: statistics.median(values) for name, values in found.items()}}


def judged(now: dict, nights: list[dict]) -> tuple[list[dict], list[str]]:
    """A row for each of LIMITS and the errors. `nights`: of_log of the nights before, the newest first."""
    rows, errors = [], []
    for name, factor in LIMITS.items():
        value = now.get(name)
        before = [night[name] for night in nights if name in night and now["on"] and night["on"] == now["on"]][:NIGHTS]
        usual = statistics.median(before) if before else None
        state = "within its limit"
        if value is None:
            state = "NOT MEASURED"
            errors.append(f"{name}: no value of this run (UI_PERF {name}); no value is no green")
        elif now["on"] is None:
            state = "NOT COMPARED"
            errors.append(f"{name}: the log does not say on what it was measured (SPEED_ON); without that nothing is compared")
        elif len(before) < NEEDED:
            state = f"reported only: {len(before)} of {NEEDED} nights"
        elif value > factor * usual:
            state = "TOO SLOW"
            errors.append(f"{name}: {value:.1f} s, usually {usual:.1f} s (median of {len(before)} nights with {now['on']}); the limit "
                          f"is {factor:g} times that")
        rows.append({"name": name, "value": value, "usual": usual, "nights": len(before), "factor": factor, "state": state})
    return rows, errors


def history(call, run_id: int, branch: str) -> tuple[dict, list[dict]]:
    """of_log of run `run_id` and of the nights before it on `branch` whose own verdict was green, the newest first."""
    read = ui_evidence.log_reader(call)

    def of_run(run: dict, past: bool = True) -> dict:
        listed = ui_evidence.job_list(call, run)
        jobs = [j for j in listed if j.get("name") == JOB]
        attempt = lambda j: j.get("run_attempt", 1)  # noqa: E731
        if past:
            green = [j for j in listed if j.get("name") == JUDGE and j.get("conclusion") == "success"]
            if not green:
                return {}
            verdict = max(green, key=attempt)
            # A verdict cannot have seen a later measurement. A rerun of just the verdict can see an earlier one.
            jobs = [j for j in jobs if attempt(j) <= attempt(verdict)]
            if len(jobs) > 1:
                ids = MEASURED.findall(read(verdict["id"]) or "")
                if not ids:
                    # A verdict from before the marker (run 52650679563, 30.12.2026) names nothing. Do not guess, do not count that night.
                    print(earlier_attempts.command("notice", "Speed of the app", f"night {run['id']} not counted: its verdict names no measurement"))
                    return {}
                jobs = [j for j in jobs if ids == [str(j["id"])]]
                if not jobs:
                    raise ui_evidence.ApiError(f"run {run['id']}: unclear measurement for verdict {verdict['id']}")
        elif jobs:
            latest = max(map(attempt, jobs))
            jobs = [j for j in jobs if attempt(j) == latest]
            if len(jobs) != 1:
                raise ui_evidence.ApiError(f"run {run['id']}: unclear speed job in attempt {latest}")
            print(f"SPEED_JOB {jobs[0]['id']}")
        # A red speed job counts with the values it has: a slow UI test beside them may have failed.
        return of_log(read(jobs[0]["id"]) if jobs and jobs[0].get("conclusion") in ("success", "failure") else None)

    now = of_run({"id": run_id}, past=False)
    # Red nights and other machines may fill whole pages without contributing a single value.
    nights, seen, total, page = [], set(), None, 1
    while True:
        answer = call(f"actions/workflows/{WORKFLOW}/runs", branch=branch, status="completed", per_page=50, page=page)
        count = ui_evidence.listed_count(answer, WORKFLOW)
        batch = answer.get("workflow_runs", [])
        ids = {run["id"] for run in batch}
        if (total is not None and count != total or len(ids) != len(batch) or ids & seen
                or len(seen) + len(ids) > count or not ids and len(seen) < count):
            raise ui_evidence.ApiError(f"{WORKFLOW}: missing or inconsistent history on page {page}")
        total = count
        seen.update(ids)
        for run in sorted(batch, key=lambda r: r["id"], reverse=True):
            if COUNT_FROM < run["id"] < run_id:
                found = of_run(run)
                if found.get("on") == now["on"] and len(found) > 1:
                    nights.append(found)
                    if all(sum(name in n for n in nights) >= NIGHTS for name in LIMITS):
                        return now, nights
        if len(seen) == total or min(ids) <= COUNT_FROM:
            return now, nights
        page += 1


def judge(run_id: int, branch: str, call=ui_evidence.api) -> int:
    try:
        now, nights = history(ui_evidence.counted(call), run_id, branch)
    except ui_evidence.ApiError as error:
        print(earlier_attempts.command("error", "Speed of the app", f"incomplete comparison: {error}"))
        return 1
    rows, errors = judged(now, nights)
    seconds = lambda value: "-" if value is None else f"{value:.1f} s"  # noqa: E731
    table = [f"### Speed against its own average ({now['on'] or 'unknown'}; a simulator, for trends between nights)", "",
             "| What | This run | Usual | Nights | Limit | State |", "|---|---|---|---|---|---|"]
    table += [f"| {r['name']} | {seconds(r['value'])} | {seconds(r['usual'])} | {r['nights']} | {r['factor']:g} times | {r['state']} |"
              for r in rows]
    print("\n".join(table))
    with open(os.environ.get("GITHUB_STEP_SUMMARY", os.devnull), "a", encoding="utf-8") as out:
        out.write("\n".join(table) + "\n")
    for error in errors:
        print(earlier_attempts.command("error", "Speed of the app", error))
    return 1 if errors else 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("on")
    j = sub.add_parser("judge")
    j.add_argument("--run", type=int, required=True)
    j.add_argument("--branch", default="main")
    args = parser.parse_args(argv)
    if args.command == "on":
        print(f"SPEED_ON {machine()}")
        return 0
    return judge(args.run, args.branch)


if __name__ == "__main__":
    sys.exit(main())
