#!/usr/bin/env python3
"""Kurzbefund: what failed in a red job, in at most about 60 lines (BAU-LISTE B2 #10; Fuchs 4.12.2026, 15:05: "Ja 1 und 2
kann man machen").

Every red job of the build line (UI groups, CI, the nightly runs, the stress pass, TestFlight's Release smoke test)
ends with the step "Upload Kurzbefund (only when red)" (`if: failure() || cancelled()`, continue-on-error, a short
timeout; the local action .github/actions/kurzbefund, an "Upload " step: machinery for earlier_attempts.py). It calls

  kurzbefund.py job --title TITLE [--log FILE]... [--status STATUS] [--steps JSON] [--no-result FILE] [--out DIR]
                    [--quiet]

and reads only the job's own outputs on the runner: the logs of its test or build step (ui_tests.py's
build/ui-tests-out.txt, swift test logs, xcodebuild logs; a file that is missing is left out), `job.status` and the
outcomes of the steps that have an id (`toJSON(steps)`). TITLE is the job's name without the evidence bracket, so the
verdict finds its job. It writes
  - the Kurzbefund into the job log, between the lines KURZBEFUND_BEGIN and KURZBEFUND_END,
  - the same to $GITHUB_STEP_SUMMARY,
  - kurzbefund.md and kurzbefund.json into DIR, which the workflow keeps as the artifact kurzbefund-<job>,
  - one ::error annotation with the whole text: a thread reads it with one REST call
    (GET /repos/{repo}/check-runs/{job id}/annotations); REST has no call for the job summary.
--quiet (the UI groups and the stress pass): only the job summary and the files, nothing into the job log, no
annotation. ui_evidence.py reads the logs of exactly these jobs to judge them (red_in_log: a cancel without a test
result is no result, not red; reported_only), and a line copied into the log after the tests (an annotation is
written into the log too) could change that: a red marker after the last "retry" verdict would turn a cancel into a
red that holds the key for good. The verdicts annotate for them instead (their logs are no evidence). Every line of
the text starts with "#", "-", " ", "|" or "`" (the excerpt's lines with "| "), so no copied line starts a log line.
The UI verdict puts the groups' Kurzbefunde together (`merge --title TITLE [--jobs FILE] [--steps JSON] DIR...`, one
annotation and the artifact kurzbefund), so one call on the verdict job says why a whole UI run is red. FILE is the
run's job list (GET /repos/{repo}/actions/runs/{id}/jobs): a Kurzbefund whose job is green by now (a later attempt)
is left out, and a red job without one is named with the step that failed. A TestFlight run skips both verdicts; there
the job "Repeats and flaky tests" merges (title "TestFlight run"; second review M2, 9.12.2026). A reader that judges a
job by its log leaves the loud Kurzbefund out (`without`; conductor.red_before_cancel, second review M3).

What it says: the kind ("test red", "no result" and "cancelled" as in flaky_history.py; "build red" when the compiler
failed and no test ran; "red without test output" when no log shows why, then the failed step says where), the steps
with an id that did not pass, the failed tests with their message and file:line (XCTest, Swift Testing, XCTest on
Linux), compile errors, time limits that failed, the UI tests' own verdict lines (UI_VERDICT, UI_RESULT), the Thread
Sanitizer's reports (their SUMMARY lines), whether a crash report or a hang of the app is in the log, messages that
are known machinery (the Mac or XCTest, not the app: BEFUNDE Z22) and a few lines of the log around the first error.
Where a log lists every test (swift test), it also counts them by the rules of the job summary (test_summary.py), so
both say the same. It decides nothing: it never changes a verdict, an upload or a retry, and it never fails (exit 0
whatever happens).

Tests: .github/scripts/tests/test_kurzbefund.py against saved real outputs (tests/fixtures/kurzbefund/).
"""
from __future__ import annotations

import argparse
import json
import os
import re
import sys

try:  # the job summary's rules for a test's result line (same folder); without it there is no count
    import test_summary
except ImportError:  # pragma: no cover
    test_summary = None

MAX_LINES = 60
MAX_TESTS = 8
MAX_BUILD_ERRORS = 6
MAX_VERDICTS = 4
EXCERPT_BEFORE = 4
EXCERPT_AFTER = 6
WIDTH = 220
MAX_READ = 40_000_000  # characters per log: a runaway log is cut, the Kurzbefund still comes

GITHUB_STAMP = re.compile(r"^﻿?\d{4}-\d\d-\d\dT[\d:.]+Z ")
LIVE_PREFIX = re.compile(r"^(?:UI_LIVE|STRESS_LIVE|STRESS_RESULT) ")
ANSI = re.compile(r"\x1b\[[0-9;]*m")
# XCTest on the Mac: "/path/File.swift:1402: error: -[Module.Class test] : message".
XCTEST_ERROR = re.compile(r"^(?P<path>\S+?):(?P<line>\d+): error: -\[(?:\w+\.)?(?P<cls>\w+) (?P<test>\w+)\] : (?P<msg>.*)$")
# XCTest on Linux: "/path/File.swift:42: error: Class.test : message".
LINUX_XCTEST_ERROR = re.compile(r"^(?P<path>\S+?):(?P<line>\d+): error: (?P<cls>\w+)\.(?P<test>\w+) : (?P<msg>.*)$")
# Swift Testing: "✘ Test name() recorded an issue at File.swift:251:9: Expectation failed: ...".
SWIFT_TESTING_ISSUE = re.compile(r"^✘ Test (?P<test>.+?) recorded an issue at (?P<path>[^\s:]+):(?P<line>\d+)(?::\d+)?: (?P<msg>.*)$")
SWIFT_TESTING_FAILED = re.compile(r"^✘ Test (?!run with )(?P<test>.+?) failed after ")
XCTEST_CASE_FAILED = re.compile(r"^Test Case '-\[(?:\w+\.)?(?P<cls>\w+) (?P<test>\w+)\]' failed\b")
COMPILE_ERROR = re.compile(r"^(?P<path>\S+?\.(?:swift|m|h|c|cpp|metal|plist|xcstrings|yml)):(?P<line>\d+):(?:\d+:)? error: (?P<msg>.*)$")
BUILD_FAILED = re.compile(r"\*\* (?:TEST )?BUILD FAILED \*\*|\berror: fatalError\b|^error: (?:emit-module|compile command) failed")
TIMING_FAILED = re.compile(r"^TIMING_LIMIT_FAILED (?P<what>.+)$")
# A report of the Thread Sanitizer (sanitizer_report.py reads the same line): its SUMMARY, once per kind and place.
TSAN = re.compile(r"SUMMARY: ThreadSanitizer: (?P<what>.+)$")
VERDICT = re.compile(r"^UI_VERDICT \S+ (?:first|retry|contrast|contrast-retry): \w+")
RESULT = re.compile(r"^UI_RESULT (?P<group>\S+) (?P<result>pass|fail|infra)\s*$")
CRASH = re.compile(r"\bUI_CRASH_REPORT\b|Restarting after|Fatal error: |Thread \d+ Crashed|\bEXC_BAD_ACCESS\b|\bSIGABRT\b|\bSIGSEGV\b"
                   r"|crashed in |\bterminated due to signal\b")
# A test still running at the job's deadline (ui_tests.py stops xcodebuild); the gate keeps it red.
# A UI pass, or the core tests stopped by their watchdog (swift_test_watch.py writes it into the log too).
HUNG = re.compile(r"^(?:UI_HANG pass |TEST_HANG )")
# The app's own main-thread hangs over the pass (reported; red only by the hang gate, .github/hang-gate.json).
APP_HANGS = re.compile(r"^UI_HANG_COUNT \S+ app (?P<count>\d+) \(longest (?P<ms>\d+) ms")
# Messages of the Mac or XCTest, not of the app (BEFUNDE Z22, Z120-Z122, Z146): a red test with one of these is
# machinery until a log line says otherwise.
MACHINERY_TEXT = re.compile(r"Failed to terminate |Failed to launch |Lost connection to the test runner|Test runner never began"
                            r"|Failed to get matching snapshot|Simulator .* (?:failed to boot|is Shutdown)|UI_WATCHDOG"
                            r"|Unable to boot|The test runner (?:exited|timed out)|kAXErrorServerNotFound")
FIRST_ERROR = re.compile(r": error: |^✘ Test .* recorded an issue|^TIMING_LIMIT_FAILED|Fatal error: |\*\* (?:TEST )?BUILD FAILED"
                         r"|^##\[error\]|^::error|^UI_VERDICT \S+ \S+: fail")


def plain(line: str) -> str:
    """A log line without GitHub's time stamp, colour codes and the live prefixes of ui_tests.py."""
    line = ANSI.sub("", line.rstrip("\r\n"))
    line = GITHUB_STAMP.sub("", line)
    return LIVE_PREFIX.sub("", line)


def cut(text: str, width: int = WIDTH) -> str:
    text = text.strip()
    return text if len(text) <= width else text[: width - 1] + "…"


# GitHub prints a step's own script in its log in this colour; its text (grep patterns and the like) is no finding.
SCRIPT_ECHO = re.compile(r"^(?:\ufeff?\d{4}-\d\d-\d\dT[\d:.]+Z )?\x1b\[36;1m")


def read_lines(path: str) -> list[str]:
    try:
        with open(path, encoding="utf-8", errors="replace") as handle:
            # Kept as empty lines, so the line numbers stay those of the file.
            return ["" if SCRIPT_ECHO.match(line) else plain(line) for line in handle.read(MAX_READ).splitlines()]
    except OSError:
        return []


def file_line(path: str, line: str) -> str:
    """"File.swift:12"; empty for XCTest's "<unknown>:0" (a failure without a place, like "Failed to terminate")."""
    return "" if path.startswith("<unknown>") else f"{os.path.basename(path)}:{line}"


def scan(lines: list[str]) -> dict:
    """What one log says: failed tests (deduplicated: the live and the final copy of a line count once), compile
    errors, failed time limits, verdict and result lines, crash, hang, machinery texts and the first error line."""
    tests: dict[tuple[str, str], dict] = {}
    failed_names: list[str] = []
    build_errors: list[str] = []
    timing: list[str] = []
    verdicts: list[str] = []
    results: list[tuple[str, str]] = []
    crash = hung = build_failed = False
    app_hangs: tuple[int, int] | None = None
    machinery: list[str] = []
    sanitizer: list[str] = []
    ran: dict[str, str] = {}
    first: int | None = None
    for number, line in enumerate(lines):
        if test_summary is not None and (done := test_summary.SWIFT_TESTING.match(line) or test_summary.XCTEST.search(line)):
            name = test_summary.function_name(done.group(1), {})
            if ran.get(name) != "failed":
                ran[name] = done.group(2)
        found = XCTEST_ERROR.match(line) or LINUX_XCTEST_ERROR.match(line)
        if found:
            name, where = f"{found['cls']}/{found['test']}", file_line(found["path"], found["line"])
            tests.setdefault((name, where, found["msg"][:120]), {"test": name, "message": cut(found["msg"]), "where": where})
        elif (issue := SWIFT_TESTING_ISSUE.match(line)):
            where = file_line(issue["path"], issue["line"])
            tests.setdefault((issue["test"], where, issue["msg"][:120]),
                             {"test": issue["test"], "message": cut(issue["msg"]), "where": where})
        elif (compiled := COMPILE_ERROR.match(line)):
            text = f"{file_line(compiled['path'], compiled['line'])}: {cut(compiled['msg'], 180)}"
            if text not in build_errors:
                build_errors.append(text)
        if (case := XCTEST_CASE_FAILED.match(line)):
            failed_names.append(f"{case['cls']}/{case['test']}")
        elif (swift := SWIFT_TESTING_FAILED.match(line)):
            failed_names.append(swift["test"])
        if BUILD_FAILED.search(line):
            build_failed = True
        if (limit := TIMING_FAILED.match(line)) and cut(limit["what"]) not in timing:
            timing.append(cut(limit["what"]))
        if (race := TSAN.search(line)) and cut(race["what"]) not in sanitizer:
            sanitizer.append(cut(race["what"]))
        if VERDICT.match(line) and cut(line) not in verdicts:
            verdicts.append(cut(line))
        if (result := RESULT.match(line)):
            results.append((result["group"], result["result"]))
        crash = crash or bool(CRASH.search(line))
        hung = hung or bool(HUNG.match(line))
        if (hangs := APP_HANGS.match(line)):
            count, longest = int(hangs["count"]), int(hangs["ms"])
            app_hangs = (count + (app_hangs or (0, 0))[0], max(longest, (app_hangs or (0, 0))[1]))
        # Only where a failure is said (an error line, a verdict, the watchdog), not in printed source or comments.
        if (FIRST_ERROR.search(line) or line.startswith(("UI_WATCHDOG", "UI_RESULT"))) and (text := MACHINERY_TEXT.search(line)) \
                and text.group(0).strip() not in machinery:
            machinery.append(text.group(0).strip())
        if first is None and FIRST_ERROR.search(line):
            first = number
    named = {t["test"] for t in tests.values()}
    for name in failed_names:  # a failed test whose message line is not in the log
        if name not in named and not any(name.startswith(n.rstrip("()")) for n in named):
            tests.setdefault((name, ""), {"test": name, "message": "", "where": ""})
            named.add(name)
    excerpt: dict = {}
    if first is not None:
        start, end = max(0, first - EXCERPT_BEFORE), min(len(lines), first + EXCERPT_AFTER + 1)
        excerpt = {"line": first + 1, "text": [cut(l, 200) for l in lines[start:end] if l.strip()]}
    counts = {state: sum(1 for value in ran.values() if value == state) for state in ("passed", "failed", "skipped")}
    return {"tests": list(tests.values()), "build_errors": build_errors, "build_failed": build_failed, "timing": timing,
            "verdicts": verdicts, "results": results, "crash": crash, "hung": hung, "app_hangs": app_hangs,
            "machinery": machinery, "sanitizer": sanitizer, "counts": counts, "excerpt": excerpt}


def failed_steps(steps_json: str | None) -> list[str]:
    """The steps with an id that did not pass, from toJSON(steps) ("id (failure)")."""
    try:
        steps = json.loads(steps_json) if steps_json else {}
    except ValueError:
        return []
    if not isinstance(steps, dict):
        return []
    return [f"{sid} ({info.get('outcome')})" for sid, info in steps.items()
            if isinstance(info, dict) and info.get("outcome") in ("failure", "cancelled")]


def kind(found: dict, status: str | None, no_result: bool) -> str:
    """In the words of flaky_history.py (OUTCOMES), with "build red" for a compiler that failed before any test."""
    results = {r for _, r in found["results"]}
    if found["tests"] or found["timing"] or found.get("sanitizer") or "fail" in results:
        return "test red"
    if found["build_errors"] or found["build_failed"]:
        return "build red"
    if no_result or results == {"infra"}:
        return "no result"
    if status == "cancelled":
        return "cancelled"
    return "red without test output"


def scan_files(paths: list[str]) -> dict:
    """`scan` over the logs one after the other (a line counts once even when two logs have it); the excerpt is from
    the first log with an error and names it."""
    merged: dict = {}
    for path in paths:
        if not os.path.exists(path):
            continue
        found = scan(read_lines(path))
        if found["excerpt"]:
            found["excerpt"]["log"] = os.path.basename(path)
        if not merged:
            merged = found
            continue
        for key in ("tests", "build_errors", "timing", "verdicts", "machinery", "sanitizer"):
            merged[key] += [item for item in found[key] if item not in merged[key]]
        merged["results"] += found["results"]
        merged["counts"] = {state: merged["counts"][state] + found["counts"][state] for state in merged["counts"]}
        for key in ("crash", "hung", "build_failed"):
            merged[key] = merged[key] or found[key]
        if found["app_hangs"]:
            before = merged["app_hangs"] or (0, 0)
            merged["app_hangs"] = (before[0] + found["app_hangs"][0], max(before[1], found["app_hangs"][1]))
        merged["excerpt"] = merged["excerpt"] or found["excerpt"]
    return merged or scan([])


def job_finding(title: str, logs: list[str], status: str | None, steps_json: str | None, no_result_file: str | None) -> dict:
    merged = scan_files(logs)
    no_result = bool(no_result_file) and os.path.exists(no_result_file)
    reason = ""
    if no_result:
        try:
            with open(no_result_file, encoding="utf-8", errors="replace") as handle:
                reason = cut(handle.read(), 300)
        except OSError:
            reason = ""
    return {"title": title, "kind": kind(merged, status, no_result), "status": status or "",
            "attempt": os.environ.get("GITHUB_RUN_ATTEMPT", ""), "steps": failed_steps(steps_json), "no_result": reason,
            "logs": [os.path.basename(p) for p in logs if os.path.exists(p)], **merged}


def markdown(finding: dict, heading: str = "###") -> list[str]:
    out = [f"{heading} Kurzbefund: {finding['title']} ({finding['kind']})"]
    if finding.get("steps"):
        out.append("- Steps not passed: " + ", ".join(finding["steps"]))
    if finding.get("no_result"):
        out.append(f"- No test result: {finding['no_result']}")
    counts = finding.get("counts") or {}
    if counts.get("passed"):  # only where the log lists every test (swift test), not ui_tests.py's failures only
        out.append(f"- Tests in the log: {sum(counts.values())} ({counts['passed']} passed, {counts.get('failed', 0)} failed, "
                   f"{counts.get('skipped', 0)} skipped)")
    tests = finding.get("tests") or []
    if tests:
        out.append(f"- Failed tests ({len(tests)}):")
        for test in tests[:MAX_TESTS]:
            where = f" ({test['where']})" if test.get("where") else ""
            message = f": {test['message']}" if test.get("message") else ""
            out.append(f"  - `{test['test']}`{where}{message}")
        if len(tests) > MAX_TESTS:
            out.append(f"  - … {len(tests) - MAX_TESTS} more")
    for limit in (finding.get("timing") or [])[:MAX_TESTS]:
        out.append(f"- Time limit failed: {limit}")
    errors = finding.get("build_errors") or []
    if errors:
        out.append(f"- Compile errors ({len(errors)}):")
        out += [f"  - {e}" for e in errors[:MAX_BUILD_ERRORS]]
    races = finding.get("sanitizer") or []
    if races:
        out.append(f"- Thread Sanitizer reports ({len(races)} kinds):")
        out += [f"  - {race}" for race in races[:MAX_BUILD_ERRORS]]
    for verdict in (finding.get("verdicts") or [])[:MAX_VERDICTS]:
        out.append(f"- {verdict}")
    if finding.get("machinery"):
        out.append("- Machinery text in the log (the Mac or XCTest, BEFUNDE Z22): " + ", ".join(finding["machinery"][:4]))
    hangs = finding.get("app_hangs")
    out.append(f"- Crash report: {'yes' if finding.get('crash') else 'no'} · a test hung to the deadline: "
               f"{'yes' if finding.get('hung') else 'no'}"
               + (f" · app main-thread hangs: {hangs[0]} (longest {hangs[1]} ms)" if hangs else ""))
    excerpt = finding.get("excerpt") or {}
    if excerpt.get("text"):
        out += [f"- Log around the first error (line {excerpt['line']} of {excerpt.get('log', 'the log')}):",
                "```", *(f"| {line}" for line in excerpt["text"]), "```"]
    if len(out) > MAX_LINES:
        out = out[: MAX_LINES - 1] + ["- … cut at 60 lines"]
    return out


def escape(text: str) -> str:
    return text.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")


def annotation(title: str, lines: list[str]) -> str:
    """One ::error line that carries the whole text; the runner ends a title at ',' and ':'."""
    safe = escape(title).replace(":", "%3A").replace(",", "%2C")
    return f"::error title=Kurzbefund {safe}::{escape(chr(10).join(lines))}"


BEGIN, END = "KURZBEFUND_BEGIN", "KURZBEFUND_END"


def without(log: str) -> str:
    """The job log without the Kurzbefund that `write` put into it: the block BEGIN ... END and, right after it, the
    same text as the ::error annotation (GitHub's log shows it as "##[error]" with the first line, then the other lines
    without a time; the step itself prints it on one line). For a reader that judges a job by its log
    (conductor.red_before_cancel, second review M3, 9.12.2026): the Kurzbefund copies lines of the job's own files into
    the log after the step that failed or was cancelled, so a red it quotes is no red of the log; it decides nothing.
    A block without its END is left as it is."""
    lines = log.split("\n")
    bare = [GITHUB_STAMP.sub("", line, count=1).rstrip("\r") for line in lines]
    kept, i = [], 0
    while i < len(lines):
        if bare[i] == BEGIN and END in bare[i + 1:]:
            end = bare.index(END, i + 1)
            text, i = bare[i + 1:end], end + 1
            if i < len(lines) and bare[i].startswith("::error title=Kurzbefund "):
                i += 1
            elif text and i < len(lines) and bare[i] == "##[error]" + text[0]:
                rest, i = set(text[1:]), i + 1
                while i < len(lines) and bare[i] in rest:
                    i += 1
            continue
        kept.append(lines[i])
        i += 1
    return "\n".join(kept)


def write(finding: dict, lines: list[str], out_dir: str | None, quiet: bool = False) -> None:
    if not quiet:
        print(BEGIN)
        print("\n".join(lines))
        print(END)
        print(annotation(finding["title"], lines))
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as handle:
            handle.write("\n" + "\n".join(lines) + "\n")
    if out_dir:
        os.makedirs(out_dir, exist_ok=True)
        with open(os.path.join(out_dir, "kurzbefund.md"), "w", encoding="utf-8") as handle:
            handle.write("\n".join(lines) + "\n")
        with open(os.path.join(out_dir, "kurzbefund.json"), "w", encoding="utf-8") as handle:
            json.dump(finding, handle, ensure_ascii=False, indent=1)


RED = ("failure", "cancelled", "timed_out")


def read_jobs(path: str | None) -> list[dict] | None:
    """The run's jobs as GET /repos/{repo}/actions/runs/{id}/jobs gives them (each job's latest attempt), or None when
    the file is missing or no such answer."""
    if not path:
        return None
    try:
        with open(path, encoding="utf-8") as handle:
            jobs = json.load(handle).get("jobs")
    except (OSError, ValueError, AttributeError):
        return None
    return [job for job in jobs if isinstance(job, dict)] if isinstance(jobs, list) else None


def belongs(title: str, job_name: str) -> bool:
    """A Kurzbefund's title is its job's name without the evidence bracket ("UI device conditions [device app ...]");
    a job of a called workflow carries the caller's job in front ("ui / UI build")."""
    name = job_name.split(" / ")[-1]
    return bool(title) and (name == title or name.startswith(title + " ["))


def steps_not_passed(job: dict) -> list[str]:
    """The steps of a job from the API that did not pass, as `failed_steps` says them ("Run UI tests (failure)")."""
    return [f"{step.get('name')} ({step.get('conclusion')})" for step in job.get("steps") or []
            if isinstance(step, dict) and step.get("conclusion") in RED]


def merge(title: str, folders: list[str], jobs_path: str | None = None, steps_json: str | None = None) -> tuple[dict, list[str]]:
    """The UI verdict: the Kurzbefunde of the groups (artifacts kurzbefund-<group>) in one, a few lines each. With the
    run's job list: only those of jobs that are red now, each with the steps that failed, and the red jobs without one."""
    parts = []
    for folder in folders:
        try:
            with open(os.path.join(folder, "kurzbefund.json"), encoding="utf-8") as handle:
                parts.append(json.load(handle))
        except (OSError, ValueError):
            continue
    jobs = read_jobs(jobs_path)
    red: list[dict] = []
    if jobs is not None:
        own_name = title.split(" (")[0]  # the merging job itself ("UI verdict (...)"), cancelled with its run
        red = [job for job in jobs if job.get("status") == "completed" and job.get("conclusion") in RED
               and not job.get("name", "").split(" / ")[-1].startswith(own_name)]
        kept = []
        for part in parts:
            job = next((job for job in red if belongs(part.get("title", ""), job.get("name", ""))), None)
            if job is None:
                continue  # its job is green by now (a later attempt), or it is not a job of this run
            part = {**part, "steps": part.get("steps") or steps_not_passed(job)}
            if part.get("attempt") and str(job.get("run_attempt") or part["attempt"]) != str(part["attempt"]):
                part["title"] = f"{part.get('title', '')} (Kurzbefund of attempt {part['attempt']})"
            kept.append(part)
        parts = kept
    parts.sort(key=lambda p: p.get("title", ""))
    without = [job for job in red if not any(belongs(p.get("title", "").split(" (Kurzbefund of attempt")[0], job.get("name", ""))
                                             for p in parts)]
    count = len(red) if jobs is not None else len(parts)
    out = [f"### Kurzbefund: {title} ({count} red job{'s' if count != 1 else ''})"]
    own = failed_steps(steps_json)
    if own:
        out.append("- Steps of this job not passed: " + ", ".join(own))
    budget = max(4, (MAX_LINES - 3) // max(1, len(parts)))
    for part in parts:
        lines = markdown(part, heading="####")
        excerpt = next((n for n, l in enumerate(lines) if l.startswith("- Log around")), len(lines))
        body = lines[1:excerpt]
        # The excerpt only as its first error line.
        first = next((l[2:] for l in lines[excerpt + 2:] if l.startswith("| ") and FIRST_ERROR.search(l[2:])), "")
        if first:
            body.append(f"- First error: {cut(first, 200)}")
        out += [lines[0], *body[: budget - 1]]
    if without:
        out.append("- Red without a Kurzbefund: " + "; ".join(
            f"{job.get('name', '?')}" + (f" ({', '.join(steps_not_passed(job)[:2])})" if steps_not_passed(job) else "")
            for job in without[:6]))
    if not parts and not without:
        out.append("- No Kurzbefund of a group was found (the groups were green, or their step did not run).")
    if jobs is None and jobs_path:
        out.append("- The run's job list was not readable: Kurzbefunde of jobs that are green by now may be among these.")
    if len(out) > MAX_LINES:
        out = out[: MAX_LINES - 1] + ["- … cut at 60 lines"]
    return {"title": title, "kind": "merged", "parts": parts,
            "red_jobs": [job.get("name", "") for job in red]}, out


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    sub = parser.add_subparsers(dest="command", required=True)
    job = sub.add_parser("job")
    job.add_argument("--title", required=True)
    job.add_argument("--log", action="append", default=[])
    job.add_argument("--status")
    job.add_argument("--steps")
    job.add_argument("--no-result")
    job.add_argument("--out")
    job.add_argument("--quiet", action="store_true")
    together = sub.add_parser("merge")
    together.add_argument("--title", required=True)
    together.add_argument("--out")
    together.add_argument("--jobs")
    together.add_argument("--steps")
    together.add_argument("folders", nargs="*")
    args = parser.parse_args(argv)
    try:
        if args.command == "job":
            finding = job_finding(args.title, args.log, args.status, args.steps, args.no_result)
            write(finding, markdown(finding), args.out, args.quiet)
        else:
            finding, lines = merge(args.title, args.folders, args.jobs, args.steps)
            write(finding, lines, args.out)
    except Exception as error:  # never fails the job: it decides nothing
        # Quiet: the error's type only (its text could carry a copied log line into an evidence log).
        said = "" if getattr(args, "quiet", False) else f": {cut(str(error), 200)}"
        print(f"::warning title=Kurzbefund::not written ({type(error).__name__}{said})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
