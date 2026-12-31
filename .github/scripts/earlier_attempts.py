"""Checks the earlier attempts of a TestFlight run before its upload ("Re-run failed jobs").

The owner's rule: flaky tests are counted and fixed, never hidden. So a red test is never re-run
to green: after a red test the fix goes into a new commit and a NEW run. "Re-run failed jobs" is
only for a failure of the machinery, a step in MACHINERY_STEPS or with a MACHINERY_PREFIXES name:
a runner or container that did not start, a simulator that did not boot, an artifact, a checkout,
XcodeGen or the simulator runtime (pinned downloads) that did not arrive, an upload to App Store Connect that broke off. Every
other step that did not pass blocks: tests, lint rules, builds, the archive and its check, the
project generation. It goes by the step, not by the cause: a step stopped
by a cancel or a timeout, or one a lost runner left unfinished, counts like a failed one (a test
that was stopped did not pass). A job that never ran a step (no runner) counts as machinery.

  python3 .github/scripts/earlier_attempts.py --attempt 3 jobs-1.json jobs-2.json
  python3 .github/scripts/earlier_attempts.py --attempt 2 --job "Core and app tests hard (macOS)" jobs-1.json

Also ui.yml's verdict (since 27.11.), for its job "Core and app tests hard (macOS)" and, since A176
(22.12.2026), its job "Core tests (Linux)" with the hard time limits, whose parts count under its name
(core_parts.py): a red app or core test there is never re-run to green either.

Each file is the answer of GET /repos/{repo}/actions/runs/{run_id}/attempts/{n}/jobs for one
earlier attempt, in order (testflight.yml fetches them with curl). Prints a warning for each
machinery failure and an error for every other one, writes a table to $GITHUB_STEP_SUMMARY and
`text=<one line>` to $GITHUB_OUTPUT (for the tag message), and exits 1 when an earlier attempt
failed outside the machinery; nothing switches that off (the emergency "force" that uploaded
without tests was removed, the owner's decision 17.11.). A job that a re-run carried over
unchanged appears again in every later attempt with the same start and end time; it is counted once, and each job is one row. It fails closed: a missing,
unreadable or partial answer (more jobs than one page of 100) also exits 1, and so does any answer that is not the whole
job list of its attempt as GitHub gives it (valid_answer).
"""
from __future__ import annotations

import argparse
import json
import os
import re
import sys

# The core tests on Linux in ci.yml and ui.yml: this job says in its first step whether all of its parts are green, the parts
# run the tests (since 23.12.2026, core_parts.py; before, this job ran them itself).
CORE_LINUX = "Core tests (Linux)"
CORE_LINUX_SUM = "Every part of the core tests green"
MACHINERY_STEPS = {
    "Set up job", "Initialize containers", "Stop containers", "Complete job",
    "Install SQLite headers", "Install XcodeGen",
    # toolchain.py: since E30-215 (29.12.2026) it loads a simulator runtime the image lacks, so it hangs on Apple's servers. No
    # test ran yet. While it counted as a red test, one night without the download would have kept main's night verdict and every
    # build for testers red until the app changed (second check, M1). A wrong pin stays red in every attempt all the same.
    "Select pinned Xcode",
    # Core tests (Linux) in ui.yml and ci.yml: writes the reported limits into the summary, always exits 0 and finds no
    # test red. It runs after a failure too, and python3 comes with "Install SQLite headers": without that step it is
    # red as well (runs 50212986655, 49743260217, 49199910766), which is the same missing download.
    "Time limits reported",
    # sanitize.yml: the host setting TSan needs and the container its tests run in.
    "Address space for TSan", "Start the swift container",
    "Boot simulator (in the background)", "Wait for the simulator",
    # ci.yml: erases and boots the simulator before the app tests; a failure there is the
    # simulator's, no test ran yet.
    "Fresh simulator (erased and booted)",
    "Unpack build products", "Keep the retry record for the run summary",
    # ui.yml: the second try of that upload after GitHub's artifact service did not answer, and
    # the minute it waits before it; an artifact that did not arrive, no test.
    "Wait before the second try of the retry record", "Keep the retry record for the run summary (second try)",
    # This check itself: it fails on what it finds in an earlier attempt (found again from
    # there) or when the API does not answer (then a re-run of the upload job is right).
    "Earlier attempts of this run",
    # Settings, not tests (testflight.yml): the environment testflight-upload with its branch
    # rule main (upload_approval.py) and its four secrets. Set up after a failure there, a re-run
    # is right; it reads the settings anew and hides no test.
    "Upload setup checked", "App Store Connect secrets present",
    # The tag build-<run number> of an upload of this run (upload_approval.py not-uploaded): it
    # stays once set, so a re-run fails there again and hides nothing; an API error is no test.
    "Not uploaded by this run yet",
    # The UI plan (ui.yml) and the UI gate (testflight.yml) decide from the recorded results of
    # the groups alone, every time anew (ui_evidence.py): a red group stays red for them in
    # every attempt, so a re-run of them can hide nothing.
    "Plan the UI groups", "UI groups green for this app and test code",
    # testflight.yml: the same gate once more right before the upload (Z128); a red it found stays red for it.
    "UI gate again right before the upload",
    # testflight.yml, the same for the core tests that did not run in this run (A189): it decides from recorded results alone.
    "Core tests of this app again right before the upload",
    # ui-stress.yml, the same for the stress pass (decision 20.11.2026, 17:20).
    "Key of this pass and whether it runs", "Stress pass green for this app and test code",
    # ci.yml and ui.yml, job core-linux: decides from the results of its parts alone. Which test, build or download of a part
    # was red stands in the part's own job, which every reader of the core tests reads too (of_core_linux).
    CORE_LINUX_SUM,
    # ui.yml: the build products without tests (a build or artifact problem, not a test), and
    # a group whose every pass failed on the simulator or XCTest alone (ui_tests.py exit 75):
    # there is no test result, so a re-run hides none.
    "Note when the job started", "Built tests present", "No test result (simulator or XCTest failed in every pass)",
    # ui.yml and testflight.yml: a report over the last days' runs (flaky_history.py); it has
    # continue-on-error and decides nothing, so a re-run of it hides no test.
    "UI history of the last 7 days",
    # ui.yml, plan job (A100): waits up to 90 min for the run's turn on the Macs (mac_queue.py,
    # continue-on-error); it tests nothing, so a runner lost or a cancel there leaves no test to
    # hide (second review of A100 step 2, M1: else the upload stayed blocked after a re-run).
    "Mac queue (earlier full runs first)",
    # ui.yml (BAU-LISTE B3, 2.12.2026): the groups boot while the UI build runs and wait for it
    # (wait_build.py). Both steps only wait for the build job; a red build is red in its own job
    # ("Build for testing" is no machinery), and here no test ran.
    "Wait until the UI build has a Mac", "Wait for the UI build",
    # ui.yml, job ui-watch (Z28, 2.12.2026; ui_replace.py): reads the run's jobs and hands a group GitHub gave no Mac
    # to ui-replace; it tests nothing and never ends red by itself (continue-on-error), so a re-run hides no test.
    "Replace groups without a Mac (once, counted)",
    # ui.yml, jobs mac-1, mac-2, mac-more and mac-results (A186; mac_keep.py): they ask what is still to do, take it and boot a
    # simulator. What a Mac built and tested stands in "Build for testing" and "Run UI tests (1)" or "(2)".
    "Whether a Mac has come", "What is still to do", "Take the build", "Start the simulator of the first group",
    "The first group this Mac tests", "Take the first group", "Simulator for the first group",
    "The second group this Mac tests", "Take the second group", "Simulator for the second group",
    "Wait before the second try of the result (1)", "Wait before the second try of the result (2)",
    "Which groups have one", "No group left that nobody took",
}
MACHINERY_PREFIXES = ("Upload ", "Download ", "Post ", "Run actions/checkout@")
NOT_PASSED = ("failure", "timed_out", "cancelled")
PASSED_STEP = ("success", "skipped", "neutral")
CORE_LINUX_PART = re.compile(r"Core tests, .+ \(Linux\)")


def of_core_linux(name: str | None) -> bool:
    """Whether a job or check of this name can hold a red core test: the job itself or one of its parts."""
    return name == CORE_LINUX or bool(CORE_LINUX_PART.fullmatch(name or ""))


def is_machinery(step: str) -> bool:
    return step in MACHINERY_STEPS or step.startswith(MACHINERY_PREFIXES)


def _escape(text: str) -> str:
    return text.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")


def command(kind: str, title: str, message: str) -> str:
    """A ::warning or ::error line. The runner ends a title at ',' (as in "attempt 1, 2") and reads
    '%', CR and LF as escapes, so they are escaped the way it expects."""
    return f"::{kind} title={_escape(title).replace(':', '%3A').replace(',', '%2C')}::{_escape(message)}"


def failed_steps(job: dict) -> list[str]:
    """The steps a job did not pass: failed, cancelled (a cancel or a timeout stops the running
    step) or started and never finished (a runner lost in the middle of it). Steps that never
    ran are "skipped" or not listed, and a job that never started has no steps (CI 43763857204)."""
    return [s.get("name", "?") for s in job.get("steps") or []
            if s.get("conclusion") not in PASSED_STEP and (s.get("conclusion") or s.get("started_at"))]


def only_sum(job: dict) -> bool:
    """Whether the job is "Core tests (Linux)" of any flow whose one red step says that not every part is green: it judges, and
    the parts beside it say why. A run from before the parts has the tests in that job, a red step of its own: not this."""
    return (job.get("name") or "").rpartition(" / ")[2] == CORE_LINUX and failed_steps(job) == [CORE_LINUX_SUM]


def red_steps(job: dict) -> list[str]:
    """The steps outside the machinery that make a job a red of its commit, for a reader of other runs: every one it did
    not pass; of a running or cancelled job only a failed one. A newer push cancels the runs of older commits, and the step it stops
    ends "cancelled" (48 of the last 500 "Core tests (Linux)", 22.12.2026, not one of them red); a step at its own time
    limit and one the job's limit stopped end "failure" (ui_evidence.classify_core), so a hang stays red."""
    if job.get("conclusion") in ("failure", "timed_out"):
        steps = failed_steps(job)
    elif job.get("conclusion") in (None, "cancelled"):
        # A failed test counts during cleanup. A step that is simply still running or was stopped by a new push does not.
        steps = [s.get("name", "?") for s in job.get("steps") or [] if s.get("conclusion") in ("failure", "timed_out")]
    else:
        return []
    return [step for step in steps if not is_machinery(step)]


def valid_answer(answer, attempt: int, run_id: int | None = None) -> str:
    """Why `answer` is not the whole job list of `attempt` (of run `run_id`) as GitHub gives it; '' when it is (A103,
    reviewer A, B-R3-01, 2.12.2026). Every real answer holds each rule (fixtures/earlier, fixtures/z28): total_count a
    whole number equal to the jobs listed (more than a page of 100 is a part), each job id once, every job completed (an
    earlier attempt has ended) and of this run and attempt, a red job with its step list, and one without steps only
    without a runner (runner_id 0: none came; null: none was asked for, fixtures/requeue). Else failed_steps would find no
    step in a red job, and it would count as machinery."""
    if not isinstance(answer, dict) or not isinstance(answer.get("jobs"), list):
        return "no job list"
    jobs, total = answer["jobs"], answer.get("total_count")
    if type(total) is not int or total != len(jobs):
        return f"{len(jobs)} jobs listed, total_count {total!r}"
    if not all(isinstance(j, dict) and type(j.get("id")) is int for j in jobs) or len({j["id"] for j in jobs}) < len(jobs):
        return "a job id missing or listed twice"
    for job in jobs:
        if job.get("status") != "completed" or job.get("run_attempt") != attempt or (run_id and job.get("run_id") != run_id):
            return f"job {job['id']}: {job.get('status')}, run {job.get('run_id')} attempt {job.get('run_attempt')}"
        steps = job.get("steps")
        if job.get("conclusion") in NOT_PASSED and (not isinstance(steps, list)
                                                    or not steps and job.get("runner_id", -1) not in (0, None)):
            return f"job {job['id']}: {job['conclusion']} without its steps"
    return ""


def earlier_failures(attempts: list[tuple[int, dict]]) -> list[dict]:
    """One entry per job name that did not pass in an earlier attempt, in order of appearance:
    {"job", "attempts", "results", "steps", "machinery"}, also "uploaded" after a failed cleanup
    of a successful upload. Copies that a re-run carried over
    (same name, start and end) are counted once, in the attempt that ran them."""
    seen = set()
    rows: dict[str, dict] = {}
    for attempt, answer in attempts:
        for job in answer.get("jobs", []):
            if job.get("conclusion") not in NOT_PASSED:
                continue
            key = (job.get("name"), job.get("started_at"), job.get("completed_at"))
            if key in seen:
                continue
            seen.add(key)
            steps = failed_steps(job)
            row = rows.setdefault(job.get("name", "?"), {"job": job.get("name", "?"), "attempts": [],
                                                         "results": [], "steps": [], "machinery": True})
            row["attempts"].append(attempt)
            row["results"].append(job["conclusion"])
            if "Remove keys" in steps:
                import upload_mac
                if upload_mac.uploaded([job]):
                    row["uploaded"] = True
            row["steps"] += [s for s in steps if s not in row["steps"]]
            # No step that did not pass: the job ended outside its steps (no runner, or lost between two).
            row["machinery"] = row["machinery"] and all(is_machinery(s) for s in steps)
    return list(rows.values())


def one_line(rows: list[dict]) -> str:
    """For the tag message, e.g. "earlier attempts: UI flow / UI device conditions (attempt 1:
    Wait for the simulator)"."""
    if not rows:
        return "earlier attempts: no failed job"
    parts = [f"{r['job']} (attempt {', '.join(map(str, r['attempts']))}: {', '.join(r['steps']) or '/'.join(r['results'])})"
             for r in rows]
    text = " ".join(("earlier attempts: " + "; ".join(parts)).splitlines())  # one line for $GITHUB_OUTPUT
    return text if len(text) <= 900 else text[:897] + "..."


def report(rows: list[dict], attempt: int) -> tuple[list[str], str, bool]:
    """(workflow commands, summary markdown, blocked)."""
    lines, blocked = [], False
    for r in rows:
        what = f"{r['job']}: {'/'.join(r['results'])}" + (f" in {', '.join(r['steps'])}" if r["steps"] else " (no failed step)")
        when = ", ".join(map(str, r["attempts"]))
        if r.get("uploaded"):
            blocked = True
            lines.append(command("error", f"Cleanup in attempt {when}", f"{what}. Already uploaded. Do not send this build again."))
        elif r["machinery"]:
            lines.append(command("warning", f"Re-run after attempt {when}", f"{what}; machinery, a re-run is allowed"))
        else:
            blocked = True
            lines.append(command("error", f"Red in attempt {when}", f"{what}. A red test is never re-run to green: "
                                 "fix it and start a new run."))

    def counts_as(row):
        if row.get("uploaded"):
            return "already uploaded"
        return "machinery: re-run allowed" if row["machinery"] else "not machinery: fix it and start a new run"

    cell = lambda text: text.replace("|", "\\|")  # noqa: E731
    md = [f"### Attempt {attempt} of this run: the earlier attempts", ""]
    if rows:
        md += ["| Job | Attempt | Result | Failed steps | Counts as |", "|---|---|---|---|---|"]
        md += [f"| {cell(r['job'])} | {', '.join(map(str, r['attempts']))} | {'/'.join(r['results'])} | "
               f"{cell(', '.join(r['steps']) or 'none')} | "
               f"{counts_as(r)} |"
               for r in rows]
    else:
        md.append(f"No job failed in attempts 1 to {attempt - 1}.")
    if any(r.get("uploaded") for r in rows):
        md += ["", "**Already uploaded**. Cleanup failed. Check the tag and Apple's answer. Do not send this build again."]
    elif blocked:
        md += ["", "**Not uploaded**: an earlier attempt failed outside the machinery (a test, a rule, a build "
                   "or the archive). A red test is never re-run to green: fix it and start a new run."]
    return lines, "\n".join(md) + "\n", blocked


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--attempt", type=int, required=True, help="this attempt (github.run_attempt)")
    parser.add_argument("answers", nargs="*", help="jobs of attempts 1 to N-1, in order")
    # ui.yml's verdict (27.11.): only its macOS core and app tests; the UI groups have their own
    # record by fingerprint (ui_evidence.py), where a red result never counts.
    parser.add_argument("--job", action="append", default=[], help="only the jobs of this name (repeatable); of the core tests on Linux their parts too")
    args = parser.parse_args(argv)
    if len(args.answers) != args.attempt - 1:
        print(f"::error title=Earlier attempts::expected the jobs of {args.attempt - 1} earlier attempt(s), "
              f"got {len(args.answers)}")
        return 1
    attempts = []
    run_id = os.environ.get("GITHUB_RUN_ID", "")
    for number, path in enumerate(args.answers, start=1):
        try:
            with open(path, encoding="utf-8") as f:
                answer = json.load(f)
            # Fails closed: an answer without its job list, with only part of it or not of this run and attempt is no
            # answer (valid_answer; testflight.yml and ui.yml read actions/runs/$GITHUB_RUN_ID/attempts/<n>/jobs).
            why = valid_answer(answer, number, int(run_id) if run_id.isdigit() else None)
            if why:
                raise ValueError(why)
            if args.job:
                answer = dict(answer, jobs=[j for j in answer["jobs"] if j.get("name") in args.job
                                            or CORE_LINUX in args.job and of_core_linux(j.get("name"))])
            attempts.append((number, answer))
        except (OSError, ValueError, TypeError) as error:
            print(command("error", "Earlier attempts", f"the jobs of attempt {number} are not readable ({error}); "
                          "re-run this job once the API answers, or start a new run"))
            return 1
    rows = earlier_failures(attempts)
    lines, markdown, blocked = report(rows, args.attempt)
    for line in lines:
        print(line, flush=True)
    with open(os.environ.get("GITHUB_STEP_SUMMARY", os.devnull), "a", encoding="utf-8") as out:
        out.write(markdown)
    with open(os.environ.get("GITHUB_OUTPUT", os.devnull), "a", encoding="utf-8") as out:
        out.write(f"text={one_line(rows)}\n")
    return 1 if blocked else 0


if __name__ == "__main__":
    sys.exit(main())
