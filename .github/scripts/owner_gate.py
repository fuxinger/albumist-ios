"""The owner build of testflight.yml (gate owner): on the owner's word the app that was tested already goes to
TestFlight at once, without a new test in its run, internal only (testFlightInternalTestingOnly). His words of
2.12.2026, 19:10 and 19:11 ("Ich wollte ihn sofort!!!! Die Prüfungen waren schon grün!!!", "Nein; sofort!"), with
the rules of the second review of that evening (E30-36): no red of this app passes silently.

  python3 .github/scripts/owner_gate.py words
      Step "The owner's words checked" of the job "Upload setup", with every gate. Reads GATE, OWNER_WORD and
      OWNER_ACCEPTS from the environment, never from the script's text. The owner's words (input owner_word) are
      needed with the gate owner and, when given, hold with the gate fast too (its path check then yields): at
      least WORDS_MIN characters without the spaces, a date (2.12., 2.12.2026, 02.12.26 or 2026-12-02) and no
      control character (a line break would start a workflow command of its own). They go to $GITHUB_OUTPUT
      (words=...) for the tag message. owner_accepts with any other gate than owner is an error: it would
      accept nothing there.
  python3 .github/scripts/owner_gate.py gate --groups flow-full --stress 10000-15 [--light]
      Step "UI groups green for this app and test code" of the job ui-gate, gate owner; OWNER_ACCEPTS from the
      environment. Exits 0 only when, for exactly this app (its fingerprint, ui_groups.py) and from earlier runs
      (ui_evidence.py reads every run of ui.yml, testflight.yml and ui-stress.yml of the last 90 days):
        - the groups of --groups and the stress pass of --stress are green for their own test code and not red
          (the owner build stands on them: they cannot be accepted, and neither can a red smoke test, which
          runs the full flow);
        - no other UI group is red for its test code and core-macos is not red for its key, nor, while it has no
          green for that key, for an older one (A176, 22.12.2026: its key left the core tests out, so an older red
          stands under another key); a group without any result does not block (not every app has every group's
          run), the summary names it;
        - "Core tests (Linux)" (core-linux) of the UI runs of this app is not red in a step outside the machinery: since
          A176 it is the only place before the merge that runs the core tests, with the hard time limits. A red
          of a commit with other core tests counts only without a green for these; one whose commit git cannot
          read counts; a job a newer push stopped is no result (earlier_attempts.red_steps);
        - CI (every job "Tests / ..."), Thread Sanitizer and the Release build smoke test of the TestFlight runs
          of this app: none red in a step outside the machinery (earlier_attempts.failed_steps and
          is_machinery: a stopped test did not pass either), and each of them green in one TestFlight run whose
          commit git reads and has this app (in doubt it does not count). A run whose commit git cannot read
          may be this app: its reds count;
      except what the owner accepts by name in owner_accepts: a UI group, core-macos, core-linux, ci, tsan or release-smoke
      (ci, tsan and release-smoke also when their earlier green is missing). A word that accepts nothing is an
      error (a typo). Each accepted word is named in the annotations, the summary and on $GITHUB_OUTPUT
      (accepted=..., and first in text=..., for the tag message and "Was testen").
      While the small gate of ui-groups.json holds (A184, E30-123, Fuchs 23.12.2026: everything but what protects his
      library runs once a night and holds no build of his), the build stands on the groups of that gate instead of --groups,
      and of CI only on its Linux jobs; its "Core tests (Linux)" may also be those of a full UI run of this app with the same
      core tests (core_before, A189). The stress pass, the other UI groups, core-macos, the Release smoke test and Thread
      Sanitizer (A189, E30-125) are named when red and hold nothing.
  python3 .github/scripts/owner_gate.py linux
      Step "Core tests of this app before" of the job "Upload setup", gate small while the small gate holds (A189). Writes
      core_green=<run id> to $GITHUB_OUTPUT when "Core tests (Linux)" passed with the hard time limits and the load test on
      exactly these files (the same git tree) in CI on main or a TestFlight run, or in CI of the pull request just merged when
      no time limit was exceeded there and nothing of its branch speaks against it (load_in_pull_request, A190), or, while CI on
      main still runs them, in a full or night UI run (which has no load test); and when none of these was red for this app and these core tests. Then
      CI's own do not run a second time in this run. Anything else, also an API that does not answer, leaves it empty and
      the tests run. Never red. With --last (right before that build's upload) the other way round: without such a green it
      waits for CI on main while that still runs them, and is red without one after that, after any red, or when that cannot be read.

  python3 .github/scripts/owner_gate.py held LOG LOG
      CI's job "Core tests (Linux)" (A190): writes held=true to $GITHUB_OUTPUT when both logs are there and none names an
      exceeded time limit (TIMING_OVER, only reported on a pull request), else held=false. Names each exceeded one as a warning of
      this job and first in its summary (Z696): the check is green and one that must be read before a merge. Never red.

Environment: that of ui_evidence.py (GH_TOKEN, GITHUB_REPOSITORY, GITHUB_RUN_ID, GITHUB_API_URL, GITHUB_OUTPUT,
GITHUB_STEP_SUMMARY), and GATE, OWNER_WORD, OWNER_ACCEPTS. Not part of the UI harness (ui_groups.py): no UI
workflow runs it, so a change here leaves every group's green standing.
"""
from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
import time
from datetime import datetime, timedelta, timezone

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import earlier_attempts  # noqa: E402
import timing_report  # noqa: E402
import ui_evidence  # noqa: E402
import ui_groups  # noqa: E402

CORE_WORD = "core-macos"
LINUX_WORD, LINUX_JOB = "core-linux", earlier_attempts.CORE_LINUX  # the job of ui.yml (CI's of the same name: the word ci)
UI_FLOW = "ui.yml"
TESTFLIGHT = "testflight.yml"
# The jobs of testflight.yml whose earlier result counts for an owner build (second review S2): the word that
# accepts them, the job's name (GitHub names the jobs of a called workflow "<name> / <its job>"), and the jobs of
# it that must have passed for a green (a tuple of names: one of them). The others may be skipped: a TestFlight run has
# no SwiftLint, Changes, browser app or macOS Thread Sanitizer job. test_owner_gate.py checks the names against the
# workflows. CI's Mac job has a name of its own in a TestFlight run since E30-121 (23.12.2026; runs before it: the plain
# one); the Thread Sanitizer has two parts of new names since 23.12.2026 (BEFUNDE Z402, Z444), and a run without one of
# them is no green: in a run from before, "engine" was only a part of the engine; then the tests run once more.
CHECKS = (
    ("ci", "Tests", ("App rules and strings", "Core tests (Linux)",
                     ("iOS build and tests (macOS, TestFlight)", "iOS build and tests (macOS)"))),
    ("tsan", "Thread Sanitizer", ("Thread Sanitizer, whole engine (Linux)", "Thread Sanitizer, all but the engine (Linux)")),
    ("release-smoke", "Release build smoke test (UI)", ()),
)
# With the small gate (A184) CI's Linux jobs; CI's Mac job is skipped in such a run, and its red (or the Release smoke
# test's) in an earlier run of the big gate holds nothing. Nor does the Thread Sanitizer's since A189 (E30-125, Fuchs
# 23.12.2026, "Aber das muss trotzdem auf jeden Fall schneller werden"): it runs every night (sanitize.yml, conductor.py).
LIGHT_CHECKS = (("ci", "Tests", ("App rules and strings", "Core tests (Linux)")),)
NIGHT_WORDS = ("tsan", "release-smoke")
# The same without the core tests, where core_before found them green (A189).
LIGHT_CHECKS_CORE_BEFORE = (("ci", "Tests", ("App rules and strings",)),)
LOAD_LOOKS = 12
CI = "ci.yml"
LIMITS_HELD = "Time limits held on "  # ci.yml, core-linux: this step and the commit it tested (A190)
LIMIT_OVER = "Time limit exceeded in this part"  # ci.yml, core-linux-part: runs only then, also in a job a newer push stopped (Z696)
OVER_BEFORE_MERGE = "Time limit exceeded, look before the merge"
OVER_MEANS = ("Only reported on a pull request, but hard on main and in the build after the merge: compare with earlier runs first "
              "(docs/TESTFLIGHT.md, \"Gerissene Zeitgrenzen vor dem Zusammenführen\")")
PULL_REQUEST_DAYS = 3
TESTS_PASSED = re.compile(r"Test run with \d+ tests? .*passed")
SOFT_STEP = "Documentation only (no Mac job)"  # ui.yml, job verdict: runs only where the core tests' limits only report
# Only these verdicts belong to a UI run whose core-linux had the hard time limits (ui.yml: a draft's smoke test and the
# quick mode only report them, or are no full result).
HARD_VERDICTS = ("UI verdict (full)", "UI verdict (night)")
MAC_JOBS = ("Tests / iOS build and tests (macOS",)


# What makes the owner's words hold (ui_evidence.py checks the ones in the lists of accepted reds and hangs the same way).
WORDS_MIN, is_date, has_date, words_problem = (ui_evidence.WORDS_MIN, ui_evidence.is_date, ui_evidence.has_date,
                                               ui_evidence.words_problem)


def command(kind: str, title: str, message: str) -> str:
    return earlier_attempts.command(kind, title, message)


# ---------------------------------------------------------------------------------------------
# The owner's words (input owner_word)


def words(env=None) -> int:
    """The step "The owner's words checked" (see the top of this file)."""
    env = os.environ if env is None else env
    gate, raw, accepts = env.get("GATE", ""), env.get("OWNER_WORD", ""), env.get("OWNER_ACCEPTS", "")
    if accepts.strip() and gate != "owner":
        print(command("error", "Owner accepts", f"owner_accepts is for the gate owner only, not for the gate {gate or '?'}: "
                      "there it would accept nothing. Leave it empty, or take the gate owner"))
        return 1
    if gate not in ("fast", "owner"):
        if raw.strip():
            print(command("notice", "Owner's words", f"owner_word is for the gate fast or owner; the gate {gate or '?'} "
                          "does not use it"))
        return 0
    if gate == "fast" and raw == "":
        return 0  # no words: the fast gate's path check applies (next step)
    problem = words_problem(raw)
    if problem:
        shown = " ".join(raw.split())[:200]
        print(command("error", "Owner's words", f"the words in owner_word do not hold: {problem}. The gate {gate} needs "
                      f"the owner's own words on one line, at least {WORDS_MIN} characters without the spaces, with "
                      f"their date (such as 2.12. or 2.12.2026). Given: {shown!r}"))
        return 1
    text = raw.strip()
    ui_evidence.append("GITHUB_OUTPUT", f"words={text}\n")
    if gate == "fast":
        print(command("warning", "Fast gate by the owner's word", f"path check not applied: {text}"))
        ui_evidence.append("GITHUB_STEP_SUMMARY", f"### Fast gate by the owner's word (path check not applied): {text}\n")
    else:
        print(command("notice", "Owner's words", f"checked (at least {WORDS_MIN} characters without the spaces, a date): "
                      f"{text}"))
        ui_evidence.append("GITHUB_STEP_SUMMARY", f"### The owner's words (owner build, no new test in this run): {text}\n")
    return 0


# ---------------------------------------------------------------------------------------------
# What the owner accepts (input owner_accepts)


def accepts_of(text: str) -> list[str]:
    """The words of owner_accepts, in order, each once (spaces, commas or semicolons between them)."""
    found: list[str] = []
    for word in re.split(r"[\s,;]+", text.strip()):
        if word and word not in found:
            found.append(word)
    return found


def accept_problems(accepted: list[str], names: list[str], must: list[str], stress: str) -> list[str]:
    """What is wrong with the words of owner_accepts before any result is read."""
    known = [n for n in names if n not in must] + [CORE_WORD, LINUX_WORD] + [word for word, _, _ in CHECKS]
    problems = []
    for word in accepted:
        if word in must:
            problems.append(f"{word} cannot be accepted: the owner build stands on its green for this app")
        elif word == "stress" or ui_evidence.is_stress(word) or word == stress:
            problems.append(f"{word}: the stress pass cannot be accepted: the owner build stands on its green for this app")
        elif word == ui_groups.SMOKE_GROUP:
            problems.append(f"{word}: a red smoke test cannot be accepted: it runs the full flow")
        elif word not in known:
            problems.append(f"{word!r} is no word owner_accepts knows (a typo?); it knows: {' '.join(known)}")
    return problems


# ---------------------------------------------------------------------------------------------
# CI, Thread Sanitizer and the Release smoke test of earlier TestFlight runs (S2)


def testflight_history(app: str, verifier, call, now: datetime | None, read: set) -> list[tuple[dict, list[dict]]]:
    """[(run, jobs of every attempt)] of every TestFlight run of the last HISTORY_DAYS days that `read` does not
    hold yet and whose commit has this app or cannot be read by git. ui_evidence.fetch_history reads a run of
    this app with only older UI test code last, while calls are left; CI and the other checks have no UI test
    code, so here every such run is read."""
    repo = os.environ["GITHUB_REPOSITORY"]
    now = (now or datetime.now(timezone.utc)).replace(microsecond=0)
    start = max(now - timedelta(days=ui_evidence.HISTORY_DAYS), ui_evidence.FINGERPRINTS_SINCE)
    runs = [run for run in ui_evidence.list_runs(call, TESTFLIGHT, start, now + timedelta(hours=1))
            if run["id"] not in read and (run.get("head_repository") or {}).get("full_name") == repo]
    maybe = verifier.may_have(app, {ui_evidence.tested_sha(run) for run in runs} - {None})  # one git call first (BEFUNDE Z449)
    return [(run, ui_evidence.job_list(call, run)) for run in runs
            if (sha := ui_evidence.tested_sha(run)) is None or sha in maybe and verifier.app(sha) in (None, app)]


def own_jobs(jobs: list[dict], name: str) -> list[dict]:
    return [j for j in jobs if j.get("name") == name or (j.get("name") or "").startswith(name + " / ")]


def passed(jobs: list[dict], name: str, required: tuple) -> bool:
    """Whether the jobs of `name` in one run passed: the last attempt of each ended green or skipped, and each
    of `required` (one of its names, when it is a tuple; or the job itself, when none) green."""
    latest: dict[str, tuple] = {}
    for job in jobs:
        mark = (job.get("run_attempt") or 0, job.get("completed_at") or "", job.get("id") or 0)
        if job["name"] not in latest or mark > latest[job["name"]][0]:
            latest[job["name"]] = (mark, job)
    last = {n: job for n, (_, job) in latest.items()}
    ended = all(j.get("status") in (None, "completed") and j.get("conclusion") in ("success", "skipped")
                for j in last.values())
    needed = [[f"{name} / {r}" for r in ((names,) if isinstance(names, str) else names)] for names in required] or [[name]]
    return ended and all(any((last.get(n) or {}).get("conclusion") == "success" for n in names) for names in needed)


def check_states(history: list[tuple[dict, list[dict]]], app: str, verifier, light: bool = False,
                 core_known: bool = False) -> list[dict]:
    """One entry per row of CHECKS (`light`: of LIGHT_CHECKS, without CI's Mac job; `core_known`: without its core tests,
    which core_before found): {"word", "job", "state": green|red|missing, "green": newest run where it
    passed or None, "reds": [{"run", "job", "steps", "known"}]}."""
    states = []
    for word, name, required in (LIGHT_CHECKS_CORE_BEFORE if core_known else LIGHT_CHECKS) if light else CHECKS:
        greens, reds, seen = [], [], set()
        for run, jobs in history:
            if not (run.get("path") or "").endswith("/" + TESTFLIGHT):
                continue
            mine = [j for j in own_jobs(jobs, name) if not (light and j["name"].startswith(MAC_JOBS))]
            if not mine:
                continue
            sha = ui_evidence.tested_sha(run) or ""
            known = verifier.app(sha) if sha else None
            if known is not None and known != app:
                continue
            red = False
            for job in mine:
                # A job a re-run carried over into the next attempt (same name, start and end) is counted once.
                key = (run.get("id"), job.get("name"), job.get("started_at"), job.get("completed_at"))
                steps = [s for s in earlier_attempts.failed_steps(job) if not earlier_attempts.is_machinery(s)]
                if job.get("conclusion") in earlier_attempts.NOT_PASSED and steps:
                    red = True
                    if key not in seen:
                        seen.add(key)
                        reds.append({"run": run, "job": job, "steps": steps, "known": known is not None})
            if not red and known is not None and passed(mine, name, required):
                greens.append(run)
        newest = max(greens, key=lambda r: r.get("created_at") or "", default=None)
        state = "red" if reds else "green" if newest else "missing"
        states.append({"word": word, "job": name, "state": state, "green": newest, "reds": reds})
    return states


def linux_core_state(history: list[tuple[dict, list[dict]]], app: str, tests: str, verifier) -> dict:
    """"Core tests (Linux)" in the UI runs of this app, as an entry of check_states: green where it passed with these core
    tests (`tests`: ui_groups.linux_core_fingerprint), red where it or a part of it (core_parts.py) did not or where git
    cannot tell the commit's; "older": the reds with other core tests. A green part alone is no green."""
    greens, reds, older, seen = [], [], [], set()
    for run, jobs in history:
        if not (run.get("path") or "").endswith("/" + UI_FLOW):
            continue
        mine = [job for job in jobs if earlier_attempts.of_core_linux(job.get("name"))]
        sha = ui_evidence.tested_sha(run) or ""
        known = verifier.app(sha) if sha and mine else None
        if not mine or known is not None and known != app:
            continue
        theirs = verifier.linux_core(sha) if known is not None else None
        for job in mine:
            key = (run.get("id"), job.get("name"), job.get("started_at"), job.get("completed_at"))
            steps = earlier_attempts.red_steps(job)
            if steps and key not in seen:
                seen.add(key)
                (reds if theirs in (None, tests) else older).append(
                    {"run": run, "job": job, "steps": steps, "known": theirs is not None})
            elif job.get("name") == LINUX_JOB and job.get("conclusion") == "success" and theirs == tests:
                greens.append(run)
    return {"word": LINUX_WORD, "job": f"{LINUX_JOB} of the UI runs", "state": "red" if reds else "green" if greens else "missing",
            "green": max(greens, key=lambda r: r.get("created_at") or "", default=None), "greens": {r.get("id") for r in greens},
            "reds": reds, "older": older}


def load_green(elsewhere: list[tuple], same) -> dict | None:
    """The newest run of `elsewhere` (core_elsewhere) that passed "Core tests (Linux)" with the hard time limits and the load
    test on exactly this code. `same`: whether a commit has the same files as this one, all of them."""
    return newest(run for run, jobs, name in elsewhere if (name != LINUX_JOB or run.get("event") == "push")
                  and same(ui_evidence.tested_sha(run) or "") and any(j.get("name") == name and j.get("conclusion") == "success" for j in jobs))


def load_in_pull_request(call, history: list[tuple[dict, list[dict]]], linux: dict, same, now: datetime) -> dict | None:
    """CI's run of the pull request just merged, when its core tests and load test passed on exactly this code and no time
    limit was exceeded (A190, step LIMITS_HELD). Found by the head of a full UI run that passed the core tests with the hard
    limits on this code: CI's run itself names only that head, so the step names the merge commit. `history`, `linux`: as in
    core_before.

    It spares the owner's build the wait for CI on main, a second look at the same tests. So nothing may speak against it: no
    run of CI on that branch in the last PULL_REQUEST_DAYS, whatever its commit or event, and none of the same head, on any
    branch at any time, was red in this job or exceeded a time limit, also in a part that a newer push stopped after its tests
    (LIMIT_OVER, Z696), and none of that head is still to come (second review of A190, S1, K2, M2)."""
    tested = [run for run, jobs in history if run["id"] in linux["greens"] and hard_run(jobs) and run.get("head_sha")
              and run.get("head_branch") not in (None, "main") and same(ui_evidence.tested_sha(run) or "")]
    heads, green = {run["head_sha"] for run in tested}, []
    looks = [(PULL_REQUEST_DAYS, {"branch": branch}) for branch in sorted({run["head_branch"] for run in tested})]
    looks += [(ui_evidence.HISTORY_DAYS, {"head_sha": head}) for head in sorted(heads)]
    read = set()
    for days, only in looks:
        for run in ui_evidence.list_runs(call, CI, now - timedelta(days=days), now + timedelta(hours=1), **only):
            if run["id"] in read or (run.get("head_repository") or {}).get("full_name") != os.environ["GITHUB_REPOSITORY"]:
                continue
            read.add(run["id"])
            jobs = [job for job in ui_evidence.job_list(call, run) if earlier_attempts.of_core_linux(job.get("name"))]
            limits = [step for job in jobs if job.get("conclusion") == "success" for step in job.get("steps") or []
                      if (step.get("name") or "").startswith(LIMITS_HELD)]  # none before A190: says nothing
            # GitHub lists the job itself only once its parts have ended.
            summed = any(job.get("name") == LINUX_JOB for job in jobs)
            coming = not summed and run.get("status") != "completed" or any(not job.get("conclusion") for job in jobs)
            # In a job still running a step to come has no conclusion yet, which says nothing; in one that has ended it says nothing good.
            over = any(step.get("name") == LIMIT_OVER and step.get("conclusion") != "skipped" and (step.get("conclusion") or job.get("conclusion"))
                       for job in jobs for step in job.get("steps") or [])
            if (over or any(earlier_attempts.red_steps(job) for job in jobs) or any(step.get("conclusion") != "success" for step in limits)
                    or run.get("head_sha") in heads and coming):
                return None
            commits = [step["name"][len(LIMITS_HELD):] for step in limits]
            if (run.get("event") == "pull_request" and run.get("head_sha") in heads
                    and any(re.fullmatch("[0-9a-f]{40}", commit) and same(commit) for commit in commits)):
                green.append(run)
    return newest(green)


def limits_held(logs: list[str]) -> int:
    """The command held: whether every log is there, holds passed tests and no exceeded time limit (timing_report.py counts
    those)."""
    texts = []
    for path in logs:
        try:
            with open(path, encoding="utf-8", errors="replace") as log:
                texts.append(log.read())
        except OSError:
            texts.append("")
    held = bool(texts) and all(TESTS_PASSED.search(text) and "TIMING_OVER" not in text for text in texts)
    print(f"LIMITS_HELD {'yes' if held else 'no'}: {len(logs)} logs")
    if exceeded := timing_report.reported(texts):
        # Z696: on #277 four runs exceeded one, nobody saw it, and Build 128 was red with it after the merge.
        for limit in exceeded:
            print(command("warning", OVER_BEFORE_MERGE, f"{limit}. {OVER_MEANS}"))
        if path := os.environ.get("GITHUB_STEP_SUMMARY"):
            with open(path, "a", encoding="utf-8") as out:
                out.write("\n".join([f"### ⚠️ {OVER_BEFORE_MERGE}: {len(exceeded)}", "", OVER_MEANS, "", *(f"- {limit}" for limit in exceeded)]) + "\n\n")
    with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as out:
        out.write(f"held={'true' if held else 'false'}\n")
    return 0


def load_coming(run: dict, jobs: list[dict], same) -> bool:
    """Whether this run of CI on main still tests exactly this code: its core tests have not ended."""
    return ((run.get("path") or "").endswith("/" + CI) and run.get("event") == "push" and run.get("status") != "completed"
            and same(run.get("head_sha") or "") and not any(j.get("name") == LINUX_JOB and j.get("status") == "completed" for j in jobs))


def core_before(history: list[tuple[dict, list[dict]]], linux: dict, elsewhere: list[tuple], same) -> dict | None:
    """The run whose core tests stand for this one's (A189): load_green, or, while CI on main still runs the load test for
    this code (the last look before the upload waits for it), a full or night UI run that passed them with the hard time
    limits. `linux`: linux_core_state. None when there is none or any run was red for this app and these core tests: a red
    is never passed over."""
    if linux["reds"]:
        return None
    if found := load_green(elsewhere, same):
        return found
    if not any(load_coming(run, jobs, same) for run, jobs, _ in elsewhere):
        return None
    return newest(run for run, jobs in history
                  if run["id"] in linux["greens"] and hard_run(jobs) and same(ui_evidence.tested_sha(run) or ""))


def newest(runs) -> dict | None:
    return max(runs, key=lambda run: run.get("created_at") or "", default=None)


def hard_run(jobs: list[dict]) -> bool:
    """Whether a UI run's core tests had the hard time limits (ui.yml, ALBUMIST_TIMING): a full or night run, not one
    of a pull request with documentation only, whose verdict has the same name (second review of A189, M1). Only a green
    verdict: in a red one that step may be skipped because an earlier one failed."""
    for job in jobs:
        if (job.get("name") or "") in HARD_VERDICTS and job.get("conclusion") == "success":
            soft = [step for step in job.get("steps") or [] if step.get("name") == SOFT_STEP]
            return bool(soft) and all(step.get("conclusion") == "skipped" for step in soft)
    return False


def main_ci(call, now: datetime, days: int = ui_evidence.HISTORY_DAYS) -> list[dict]:
    """CI on main of this repository. A manual run also enforces hard limits, so its reds count. Only pushes may
    supply the green or stand for a load test still running (load_green, load_coming)."""
    start = max(now - timedelta(days=days), ui_evidence.FINGERPRINTS_SINCE)
    listed = ui_evidence.list_runs(call, CI, start, now + timedelta(hours=1), branch="main")
    return [run for run in listed if run.get("event") in ("push", "workflow_dispatch") and run.get("head_branch") == "main"
            and (run.get("head_repository") or {}).get("full_name") == os.environ["GITHUB_REPOSITORY"]]


def of_this_app(runs: list[dict], app: str, verifier, call) -> list[tuple[dict, list[dict]]]:
    """[(run, jobs of every attempt)] of the runs that tested this app, or whose commit git cannot read (it may be this
    app's). Verifier.with_these_sources first, in one git call for all: a fingerprint takes 70 ms a commit, and the UI runs of
    five weeks had 636 (23.12.2026)."""
    shas = {ui_evidence.tested_sha(run) for run in runs} - {None}
    verifier.prefetch(shas)
    maybe = verifier.with_these_sources(shas)
    return [(run, ui_evidence.job_list(call, run)) for run in runs
            if (sha := ui_evidence.tested_sha(run)) is None or sha in maybe and verifier.app(sha) in (None, app)]


def core_history(call, app: str, verifier, now: datetime) -> list[tuple[dict, list[dict]]]:
    """The runs of this app that ran its core tests, as long as GitHub keeps them (ui_evidence.HISTORY_DAYS, as the gate
    owner reads them): UI runs and TestFlight runs of this repository (never a fork's, S2), and CI on main."""
    start = max(now - timedelta(days=ui_evidence.HISTORY_DAYS), ui_evidence.FINGERPRINTS_SINCE)
    runs = [run for workflow in (UI_FLOW, TESTFLIGHT) for run in ui_evidence.list_runs(call, workflow, start, now + timedelta(hours=1))
            if (run.get("head_repository") or {}).get("full_name") == os.environ["GITHUB_REPOSITORY"]]
    return of_this_app(runs + main_ci(call, now), app, verifier, call)


def core_elsewhere(history: list[tuple]) -> list[tuple[dict, list[dict], str]]:
    """(run, its jobs, the name of the core tests' job) of the runs outside ui.yml (second review of A189, S1): CI on main and
    TestFlight, both with hard time limits and the load test."""
    names = {CI: LINUX_JOB, TESTFLIGHT: f"Tests / {LINUX_JOB}"}
    return [(run, jobs, names[flow]) for run, jobs in history if (flow := (run.get("path") or "").rsplit("/", 1)[-1]) in names]


def reds_elsewhere(elsewhere: list[tuple], tests: str, verifier) -> list[dict]:
    """The reds among them, by the rule of linux_core_state: with these core tests, or where git cannot tell. A job that a
    newer push stopped is no result (earlier_attempts.red_steps). A red part (core_parts.py) counts like the job itself."""
    found = []
    for run, jobs, name in elsewhere:
        theirs = verifier.linux_core(ui_evidence.tested_sha(run) or "")
        called = name.removesuffix(LINUX_JOB)  # "Tests / " in a TestFlight run
        found += [{"run": run, "job": job, "steps": steps, "known": theirs is not None} for job in jobs
                  if (job.get("name") or "").startswith(called) and theirs in (None, tests)
                  and earlier_attempts.of_core_linux(job["name"].removeprefix(called)) and (steps := earlier_attempts.red_steps(job))]
    return found


def wait_for_load(call, same, now: datetime, sleep) -> None:
    """While CI on main still tests exactly this code: one look a minute, LOAD_LOOKS at most (its core tests and the load test
    take 16 to 27 minutes, a light build reaches its upload after about 14)."""
    for look in range(LOAD_LOOKS):
        if not any(load_coming(run, ui_evidence.job_list(call, run), same) for run in main_ci(call, now, 1)):
            return
        print(f"CORE_LOAD_WAIT look {look + 1} of {LOAD_LOOKS}: CI on main still runs the core tests of this code")
        sleep(60)


def linux_command(call=None, verifier=None, tree=None, now: datetime | None = None, same=None, last: bool = False,
                  sleep=time.sleep) -> int:
    """The command linux (see the top of this file)."""
    tree, _, app = ui_evidence.current(tree)
    verifier = verifier or ui_evidence.Verifier()
    same = same or same_files
    call = ui_evidence.counted(call or ui_evidence.api)
    now = now or datetime.now(timezone.utc)
    tests = ui_groups.linux_core_fingerprint(tree)

    def look() -> tuple:
        history = core_history(call, app, verifier, now)
        state, elsewhere = linux_core_state(history, app, tests, verifier), core_elsewhere(history)
        state["reds"] += reds_elsewhere(elsewhere, tests, verifier)
        green = None if state["reds"] else load_green(elsewhere, same) or load_in_pull_request(call, history, state, same, now)
        return history, state, elsewhere, green

    try:
        history, state, elsewhere, green = look()
        if last and not green and not state["reds"]:
            wait_for_load(call, same, now, sleep)
            history, state, elsewhere, green = look()
    except (ui_evidence.ApiError, KeyError) as error:
        kind, what = ("error", "; re-run this job") if last else ("warning", ": they run in this run")
        print(command(kind, "Core tests", f"earlier results not readable ({error}){what}"))
        return 1 if last else 0
    print(f"UI_API_CALLS {call.count} (budget {ui_evidence.MAX_CALLS})")
    for red in state["reds"]:
        print(command("error" if last else "warning", "Core tests red before", red_text(red)))
    if last:
        # Right before the upload: a run that ended meanwhile, or a job started again days later (M3).
        found = green
        if not found and not state["reds"]:
            print(command("error", "Core tests", "no green of them with the load test on exactly this code: CI on main was "
                          "stopped (a newer push) or took too long; start CI's job there again or build the newer commit"))
        elif found:
            print(command("notice", "Core tests", f"green with the load test on exactly this code in {found.get('html_url')}, no red"))
        return 0 if found else 1
    found = green or core_before(history, state, elsewhere, same)
    if not found:
        print(command("notice", "Core tests", f"{'red before' if state['reds'] else 'no hard green on exactly this code'}: they run in this run"))
        return 0
    print(command("notice", "Core tests reused", f"green on exactly this code, every time limit held, in {found.get('html_url')}: "
                  "not run a second time (A189)"))
    ui_evidence.append("GITHUB_OUTPUT", f"core_green={found['id']}\n")
    ui_evidence.append("GITHUB_STEP_SUMMARY", f"Core tests (Linux): green in [run {found['id']}]({found.get('html_url')}) on exactly "
                       "this code, not run a second time (A189, E30-125).\n")
    return 0


def same_files(sha: str) -> bool:
    """Whether the commit holds exactly the files of HEAD (the same git tree): then its core tests read, built and ran the
    same, tests, scripts, workflow and documents included (second review of A189, M2)."""
    trees = [subprocess.run(["git", "rev-parse", "--verify", "--quiet", f"{commit}^{{tree}}"], cwd=ui_groups.ROOT,
                            env=ui_groups.no_lazy_fetch(), capture_output=True, text=True) for commit in ("HEAD", sha)]
    return bool(sha) and all(t.returncode == 0 for t in trees) and trees[0].stdout == trees[1].stdout != ""


def red_text(red: dict) -> str:
    job = red["job"]
    doubt = "" if red["known"] else ", commit not readable here (may be this app)"
    return (f"{job.get('name')}: {job.get('conclusion') or 'failure'} in {', '.join(red['steps'])} "
            f"(run {red['run'].get('id')}, {(ui_evidence.tested_sha(red['run']) or '?')[:7]}{doubt}; {job.get('html_url', '')})")


def check_rows(states: list[dict]) -> str:
    rows = ["| Earlier TestFlight and UI runs of this app | State | Green in | Red in |", "|---|---|---|---|"]
    for s in states:
        run = s["green"]
        green = f"[run {run.get('id')}]({run.get('html_url', '')}) ({(run.get('head_sha') or '')[:7]})" if run else "-"
        state = {"green": "green", "red": "RED", "missing": "no green"}[s["state"]]
        reds = "; ".join([red_text(r) for r in s["reds"]] + [f"with other core tests: {red_text(r)}" for r in s.get("older", ())])
        reds = reds.replace("|", "\\|") or "-"
        rows.append(f"| {s['word']} ({s['job']}) | {state} | {green} | {reds} |")
    return "\n".join(rows) + "\n"


# ---------------------------------------------------------------------------------------------
# The gate


def gate(run_id: int | None, accepts: str = "", must: str = "flow-full", stress: str = "10000-15", call=None,
         verifier=None, tree=None, now: datetime | None = None, light: bool = False, same=None) -> int:
    """The owner build's gate (see the top of this file). `must`: the groups that must be green (--groups),
    `stress`: <photos>-<minutes> of the stress pass that must be green, `accepts`: the input owner_accepts.
    `light`: the run is a light one (testflight.yml, output light of the job check, which the build's tag and notes name
    too); only then, and only while this commit holds the small gate (A184), is less asked."""
    tree, groups, app = ui_evidence.current(tree)
    names = groups.names()
    light = light and groups.small
    required = groups.small_names() if light else must.split()
    size = ui_evidence.STRESS_GROUP.match(f"stress-{stress}") if stress else None
    unknown = [g for g in required if g not in names]
    if not required or unknown or not size:
        print(command("error", "Owner gate", f"unknown group(s) {' '.join(unknown)} or stress size {stress!r}; --groups "
                      f"needs some of: {' '.join(names)}; --stress <photos>-<minutes>"))
        return 1
    stress_name = ui_evidence.stress_group(*size.groups())
    accepted = accepts_of(accepts)
    problems = accept_problems(accepted, names, required, stress_name)
    for problem in problems:
        print(command("error", "Owner accepts", problem))
    if problems:
        return 1
    core_tests = ui_groups.core_fingerprint(tree)
    verifier = verifier or ui_evidence.Verifier()
    call = ui_evidence.counted(call or ui_evidence.api)
    try:
        info: dict = {}
        wanted = ui_evidence.keys(groups, size.groups(), core=core_tests)
        history = ui_evidence.fetch_history(app, run_id, verifier, call=call, now=now, info=info, core=True, keys=wanted)
        history += testflight_history(app, verifier, call, now, {run["id"] for run, _ in history})
        entries = ui_evidence.results(history, logs=ui_evidence.log_reader(call), now=now)
        # What the light gate does not ask for holds no build, a red or a lost result alike.
        waiting = ui_evidence.unsettled(history, run_id, ui_evidence.group_keys(groups, required if light else names), verifier)
    except (ui_evidence.ApiError, KeyError) as error:
        print(f"UI_API_CALLS {call.count} (budget {ui_evidence.MAX_CALLS})")
        text = ui_evidence.unreadable(error) if isinstance(error, ui_evidence.ApiError) else \
            f"earlier results not readable completely ({error}); {ui_evidence.again('')}"
        print(command("error", "Owner gate", text))
        return 1
    print(f"UI_API_CALLS {call.count} (budget {ui_evidence.MAX_CALLS})")
    if info.get("older_skipped"):
        print(command("notice", "Owner gate", f"{info['older_skipped']} UI run(s) with only older test code of this app "
                      "not read (call budget); the warning 'UI red cleared by a shared change' may miss them"))
    decisions = [ui_evidence.decide_mode(n, app, groups, entries, verifier, False) for n in names]
    smoke = ui_evidence.smoke_red(app, groups, entries, verifier)
    pass_of = ui_evidence.decide(stress_name, app, ui_evidence.stress_fingerprint(groups, *size.groups()), entries, verifier)
    core = ui_evidence.decide(ui_groups.CORE_GROUP, app, core_tests, entries, verifier)
    linux = linux_core_state(history, app, ui_groups.linux_core_fingerprint(tree), verifier)
    core_known = False
    if light:
        # A189: only in a light run the core tests may come from CI on main, for exactly this code; a red there counts as one
        # of a UI run (those of TestFlight runs count below, as before).
        now = now or datetime.now(timezone.utc)
        try:
            main_runs = of_this_app(main_ci(call, now), app, verifier, call)
            core_known = (load_green(core_elsewhere(history + main_runs), same or same_files)
                          or load_in_pull_request(call, history, linux, same or same_files, now)) is not None
        except (ui_evidence.ApiError, KeyError) as error:
            print(command("error", "Owner gate", f"earlier core tests not readable ({error}); {ui_evidence.again('')}"))
            return 1
        main = reds_elsewhere(core_elsewhere(main_runs), ui_groups.linux_core_fingerprint(tree), verifier)
        linux["reds"], linux["state"] = linux["reds"] + main, "red" if main else linux["state"]
    checks = check_states(history, app, verifier, light, core_known=core_known)
    rows = decisions + smoke + [pass_of, core]

    blocked, used, parts, taken, short = False, set(), [], [], []
    # Named, never blocking: not every app has every group's run (the owner's word of 2.12.2026, E30-36).
    missing = [d["group"] for d in decisions if d["state"] == "missing" and d["group"] not in required]
    missing += [CORE_WORD] if core["state"] == "missing" else []
    missing += [LINUX_WORD] if linux["state"] == "missing" else []

    def block(title: str, why: str) -> None:
        nonlocal blocked
        blocked = True
        print(command("error", title, why))

    def take(word: str, state: str, what: str) -> None:
        used.add(word)
        taken.append(f"{word} ({what})")
        short.append(f"{word} ({state})")
        print(command("warning", f"Accepted on the owner's word: {word}", f"{what}; owner_accepts, not green"))

    # Until the group is known, this could be a required test that no word accepts.
    for url in waiting:
        parts.append(f"UI red not settled: {url}")
        block("UI red not settled", f"{url} has a Mac result still to check. Check the group jobs before the upload.")
    aside = [d for d in decisions + [pass_of, core] if light and d["group"] not in required]
    called = lambda d: CORE_WORD if d is core else d["group"]  # noqa: E731
    for d in aside:
        if d["state"] == "red":
            print(command("warning", f"{called(d)} red at night", "red for this app and this test code in "
                          + ", ".join(e["url"] for e in d["reds"]) + "; it holds no build of the owner's (small gate, A184), "
                          "but it is a finding and stops a build for testers"))
    if aside:
        parts.append("not checked: " + ", ".join(f"{called(d)} ({'no result' if d['state'] == 'missing' else d['state']})" for d in aside))
        missing = [m for m in missing if m == LINUX_WORD]
    if light:
        # CI's Mac job, the Release smoke test and Thread Sanitizer, red in an earlier TestFlight run: named like the rest of
        # the night.
        for s in check_states(history, app, verifier):
            mac = [r for r in s["reds"] if s["job"] not in [c["job"] for c in checks] or r["job"]["name"].startswith(MAC_JOBS)]
            if mac:
                print(command("warning", f"{s['job']} red", "red for this app in " + "; ".join(red_text(r) for r in mac)
                              + "; it holds no build of the owner's (small gate, A184), but it is a finding and stops a build "
                              "for testers"))
    for d in decisions + smoke + [pass_of]:
        if d in aside:
            continue
        group = d["group"]
        if d["state"] == "green":
            e = d["evidence"]
            parts.append(f"{group} reused from run {e['run_id']} ({e['sha'][:7]})"
                         + (" (red, reported only)" if e["result"] == "reported" else ""))
            print(command("notice", f"UI {group} reused", f"green for this app and test code in {e['url']}"))
            if e["result"] == "reported":
                print(f"UI_REPORT_ONLY {group} {e['job_id']} {e['log']}")
            continue
        reds = ", ".join(e["url"] for e in d["reds"])
        if group in required or group == stress_name:
            block(f"UI {group}", f"red for this app and this test code in {reds}: the owner build stands on its green, "
                  "which no word can replace" if d["state"] == "red" else
                  f"no green full result for this app and this test code: the owner build stands on it (an earlier run "
                  "must have passed it; take the small or the big gate)")
        elif group == ui_groups.SMOKE_GROUP:
            block("UI smoke test", f"red for this app and its smoke test code in {reds}: it runs the full flow, which no "
                  "word can replace")
        elif d["state"] == "red" and group in accepted:
            take(group, "red", f"red for this app and this test code in {reds}")
        elif d["state"] == "red":
            block(f"UI {group}", f"red for this app and this test code in {reds}. A red test is never passed silently: "
                  f"fix it, or the owner names {group} in owner_accepts")
    if light:
        pass
    elif core["state"] == "red":
        reds = ", ".join(e["url"] for e in core["reds"])
        if CORE_WORD in accepted:
            take(CORE_WORD, "red", f"red for this app and its core test code in {reds}")
        else:
            block(ui_groups.CORE_JOB, f"red for this app and its core test code in {reds}: fix it, or the owner names "
                  f"{CORE_WORD} in owner_accepts")
    elif core["state"] == "green":
        parts.append(f"{CORE_WORD} green in run {core['evidence']['run_id']}")
    elif core["older_reds"]:
        what = (f"red for this app with older test code in {', '.join(e['url'] for e in core['older_reds'])}, and not green "
                "since for its test code now")
        if CORE_WORD in accepted:
            take(CORE_WORD, "red with older test code", what)
        else:
            block(ui_groups.CORE_JOB, f"{what}: a full UI run of this app, or the owner names {CORE_WORD} in owner_accepts")
    if linux["state"] == "red":
        what = f"red in a UI run of this app{' or in CI on main' if light else ''}: " + "; ".join(red_text(r) for r in linux["reds"])
        if LINUX_WORD in accepted:
            take(LINUX_WORD, "red", what)
        else:
            block(f"Owner gate: {LINUX_JOB}", f"{what}. A red test is never passed silently: fix it, or the owner names "
                  f"{LINUX_WORD} in owner_accepts")
    elif linux["state"] == "green":
        parts.append(f"{LINUX_WORD} green in run {linux['green'].get('id')}")
    elif linux["older"]:
        what = ("red in a UI run of this app with other core tests: " + "; ".join(red_text(r) for r in linux["older"])
                + ", and not green since for its core tests now")
        if LINUX_WORD in accepted:
            take(LINUX_WORD, "red with other core tests", what)
        else:
            block(f"Owner gate: {LINUX_JOB}", f"{what}: a full UI run of this app, or the owner names {LINUX_WORD} in "
                  "owner_accepts")
    for s in checks:
        if s["state"] == "green":
            parts.append(f"{s['word']} green in run {s['green'].get('id')} ({(s['green'].get('head_sha') or '')[:7]})")
            continue
        what = ("red in a TestFlight run of this app: " + "; ".join(red_text(r) for r in s["reds"]) if s["state"] == "red"
                else "no green in a TestFlight run whose commit has this app")
        if s["word"] in accepted:
            take(s["word"], "red" if s["state"] == "red" else "no green", what)
        else:
            block(f"Owner gate: {s['job']}", f"{what}. Needed for an owner build, unless the owner names {s['word']} in "
                  "owner_accepts")
    for word in accepted:
        if word not in used and light and word in NIGHT_WORDS:
            # Second review of A189, K2: it holds no build of his any more, so his word is not needed, but it is no typo.
            print(command("notice", "Owner accepts", f"{word} runs at night and holds no build of the owner's (A184, A189)"))
        elif word not in used:
            block("Owner accepts", f"owner_accepts names {word}, but for this app it is neither red nor missing a "
                  "needed green: nothing to accept (a typo?)")
    if missing:
        print(command("notice", "Owner gate", f"no result for this app and their test code (not checked, they do not "
                      f"block an owner build): {' '.join(missing)}"))
    flaky = ui_evidence.flaky_notes(rows, call)
    cleared = ui_evidence.cleared_notes(decisions, groups, verifier)
    expired, _ = ui_evidence.report_only_notes(now)
    for note in flaky:
        print(command("warning", "Flaky in a reused UI group", note))
    for note in cleared:
        print(command("warning", "UI red cleared by a shared change", note))
    for note in expired:
        print(command("warning", "UI report only expired", note))

    scope = f"owner build, no new test in this run; must be green: {' '.join(required)}" + ("" if light else f", stress pass {stress}")
    md = [f"### UI groups for app {app[:ui_groups.SHORT]} ({scope}): {'NOT green' if blocked else 'green'}", "",
          ui_evidence.table(rows), check_rows(checks + [linux])]
    if waiting:
        md += [f"- UI red not settled: {url}" for url in waiting] + [""]
    if taken:
        md += ["Accepted on the owner's word (owner_accepts), not green:", ""] + [f"- {t}" for t in taken] + [""]
    if missing:
        md += [f"No result for this app and their test code (not checked; they do not block an owner build): "
               f"{', '.join(missing)}.", ""]
    if flaky:
        md += ["Flaky tests in reused results (passed only on a repeat; counted, to be fixed):", ""]
        md += [f"- {n}" for n in flaky] + [""]
    if cleared:
        md += ["Red with older test code, cleared only by shared files (check that this was the fix):", ""]
        md += [f"- {n}" for n in cleared] + [""]
    if expired:
        md += ["Reported only (.github/ui-report-only.json):", ""] + [f"- {n}" for n in expired] + [""]
    if blocked and light:
        md.append(f"**Not green** (no upload): an owner build needs {', '.join(required)} green for exactly this app and "
                  "their test code, CI's Linux jobs green in a TestFlight run of this app (its core tests also in a full UI run) "
                  "and nothing of them red, except what the owner names in owner_accepts.")
    elif blocked:
        md.append(f"**Not green** (no upload): an owner build needs {', '.join(required)} and the stress pass green for "
                  "exactly this app and their test code, CI, Thread Sanitizer and the Release smoke test green in a "
                  "TestFlight run of this app, and nothing of this app red, except what the owner names in owner_accepts.")
    ui_evidence.append("GITHUB_STEP_SUMMARY", "\n".join(md) + "\n")
    # The accepted words first: the text is cut at 900 characters (tag message).
    head = [f"accepted on the owner's word, not green: {', '.join(short)}"] if short else []
    tail = [f"no result: {' '.join(missing)}"] if missing else []
    text = f"UI groups ({scope}): " + "; ".join(head + parts + tail)
    ui_evidence.append("GITHUB_OUTPUT", f"text={' '.join(text.splitlines())[:900]}\n"
                                        f"accepted={' '.join(w for w in accepted if w in used)}\n")
    return 1 if blocked else 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("words", help="the owner's words (GATE, OWNER_WORD, OWNER_ACCEPTS from the environment)")
    b = sub.add_parser("linux", help="whether the core tests of this app were green before (A189)")
    b.add_argument("--last", action="store_true", help="right before the upload: red when any of them was red")
    held = sub.add_parser("held", help="whether no time limit was exceeded in these logs (A190)")
    held.add_argument("logs", nargs="+")
    g = sub.add_parser("gate", help="the owner build's gate (OWNER_ACCEPTS from the environment)")
    g.add_argument("--groups", required=True, help="the groups that must be green for this app (no word accepts them)")
    g.add_argument("--stress", required=True, help="<photos>-<minutes>: the stress pass that must be green")
    g.add_argument("--light", action="store_true", help="a light run (A184; testflight.yml, output light)")
    args = parser.parse_args(argv)
    if args.command == "words":
        return words()
    if args.command == "linux":
        return linux_command(last=args.last)
    if args.command == "held":
        return limits_held(args.logs)
    run_id = int(os.environ.get("GITHUB_RUN_ID", "0") or 0) or None
    return gate(run_id, os.environ.get("OWNER_ACCEPTS", ""), must=args.groups, stress=args.stress.strip(),
                light=args.light)


if __name__ == "__main__":
    sys.exit(main())
