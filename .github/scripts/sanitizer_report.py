"""Finds ThreadSanitizer reports in test logs, prints them for the job summary and fails on any.

Used by .github/workflows/sanitize.yml (the Thread Sanitizer run, nightly and before an upload):

  python3 .github/scripts/sanitizer_report.py [--tests success|failure|...] [--status N] LOG... >> "$GITHUB_STEP_SUMMARY"

--tests is the outcome of the test step, --status the exit status of its command (given but empty: not known, e.g.
the step's own time limit stopped it). A failed step is red when a test process crashed (CRASH lines: a signal, a fatal
error, a test that hung), when the watchdog stopped the tests at its deadline (status 124, swift_test_watch.py), when
the status is given and not that of a test run (0, 1), when a test run that started never reported its end, and when
xcodebuild never wrote the end of its test action; failed expectations alone are listed as a warning with what each one
said, because TSan makes the wall-clock tests several times slower and they run unslowed in CI anyway. One that says
nothing about time is no slow test: the Linux run builds with -O, CI's core tests do not (BEFUNDE Z457). A run's end counts only for its own start:
`swift test` runs one program per test target, one after the other, and on 17.12.2026 (BEFUNDE Z302, nightly
50073367979) the last of six (the core's 2,439 tests) hung until the deadline while the five before it had ended, and
the job was green. A green step needs the same proof (BEFUNDE Z414): at least one test program reported its end with a
test in it, and every one that started ended; `swift test` ends with 0 also when it found no test to run, and such a
night would have checked nothing.

Every line that contains "ThreadSanitizer:" counts: a data race, a race on a Swift access
("Swift access race"), a lock-order inversion, a use of a destroyed mutex, a FATAL or CHECK
failure of the runtime itself, and the closing "ThreadSanitizer: reported N warnings". Nothing
is suppressed. A report is the block between two "==================" lines (as TSan prints it,
with both stacks and the SUMMARY line); reports with the same SUMMARY line are shown once with
their count. Exit status 1 if any line was found or the tests did not run through, 0 otherwise.
"""
from __future__ import annotations

import re
import sys

MARK = "ThreadSanitizer:"
FENCE = re.compile(r"^\s*={10,}\s*$")
# xcodebuild and swift test print the runtime's lines unchanged; a timestamp or a "[n/m]" may
# precede them in some logs.
SUMMARY = re.compile(r"SUMMARY: ThreadSanitizer: (.*)$")
BLOCK_LINES = 120


def reports(text: str) -> tuple[list[list[str]], list[str]]:
    """(report blocks, lines with the mark outside any block)."""
    blocks: list[list[str]] = []
    loose: list[str] = []
    current: list[str] | None = None
    for raw in text.splitlines():
        line = raw.rstrip()
        if FENCE.match(line):
            # TSan opens and closes each report with a fence (two reports: four fences).
            if current is None:
                current = []
            else:
                if any(MARK in l for l in current):
                    blocks.append(current)
                current = None
            continue
        if current is not None:
            current.append(line)
            if len(current) > 2000:  # a fence that was not TSan's: never swallow the log
                loose += [l for l in current if MARK in l]
                current = None
        elif MARK in line:
            loose.append(line)
    if current is not None:
        if any(MARK in l for l in current):
            blocks.append(current)
    return blocks, loose


def title(block: list[str]) -> str:
    for line in block:
        found = SUMMARY.search(line)
        if found:
            return found.group(1).strip()
    for line in block:
        if MARK in line:
            return line.strip()
    return "ThreadSanitizer report"


def summary(logs: dict[str, str]) -> tuple[str, int]:
    """Markdown for the job summary and the number of lines with the mark."""
    groups: dict[str, dict] = {}
    loose_all: list[str] = []
    marks = 0
    for name, text in logs.items():
        marks += sum(1 for line in text.splitlines() if MARK in line)
        blocks, loose = reports(text)
        for block in blocks:
            key = title(block)
            entry = groups.setdefault(key, {"count": 0, "block": block, "logs": set()})
            entry["count"] += 1
            entry["logs"].add(name)
        loose_all += [f"{name}: {line.strip()}" for line in loose]
    out = ["### Thread Sanitizer", ""]
    if not marks:
        out.append("No ThreadSanitizer report in " + ", ".join(f"`{n}`" for n in logs) + ".")
        return "\n".join(out) + "\n", 0
    out.append(f"**{len(groups)} distinct report(s)**, {marks} line(s) with `{MARK}` "
               f"in " + ", ".join(f"`{n}`" for n in logs) + ".")
    out.append("")
    for key, entry in sorted(groups.items(), key=lambda kv: -kv[1]["count"]):
        out.append(f"<details><summary>{entry['count']}x {escape(key)} ({', '.join(sorted(entry['logs']))})"
                   "</summary>")
        out.append("")
        out.append("```")
        block = entry["block"]
        out += block[:BLOCK_LINES]
        if len(block) > BLOCK_LINES:
            out.append(f"... {len(block) - BLOCK_LINES} more line(s) in the log")
        out.append("```")
        out.append("</details>")
        out.append("")
    if loose_all:
        out.append("Lines outside a report block:")
        out.append("")
        out.append("```")
        out += loose_all[:200]
        out.append("```")
    return "\n".join(out) + "\n", marks


def escape(text: str) -> str:
    return text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


CRASH = re.compile(r"Exited with (?:unexpected )?signal|Fatal error|error: Exited with|TEST_HANG |"
                   r"Test crashed with signal|Restarting after unexpected exit|\bSIGSEGV\b|\bSIGABRT\b|\bSIGILL\b")
# The start and the end of one test run, per kind: Swift Testing prints both once per test program ("◇ Test run
# started." … "✘ Test run with 2439 tests in 295 suites failed after 699.8 seconds with 45 issues."), XCTest brackets
# its run in the suite "All tests" ("Selected tests" with a filter). "Executed N tests" ends every suite of XCTest, so
# it is an end only in a log without any start.
RUNS = (
    (re.compile(r"\bTest run started\."), re.compile(r"\bTest run with \d+ tests?\b.*\b(?:passed|failed)\b")),
    (re.compile(r"\bTest Suite '(?:All|Selected) tests' started\b"),
     re.compile(r"\bTest Suite '(?:All|Selected) tests' (?:passed|failed)\b")),
)
EXECUTED = re.compile(r"\bExecuted \d+ tests?\b")
# How many tests a run that ended had: "Test run with 0 tests in 0 suites passed" and "Executed 0 tests" checked nothing.
COUNT = re.compile(r"\b(?:Test run with|Executed) (\d+) tests?\b")
# xcodebuild (the macOS job) names itself in the log's first lines and ends a whole test action with one of these;
# a log of it without either line was cut off (the step's time limit, a hang before Swift Testing's run began: second
# review of Z302, M1).
XCODEBUILD_TEST = re.compile(r"/xcodebuild test\b")
XCODEBUILD_END = re.compile(r"^\*\* TEST (?:SUCCEEDED|FAILED) \*\*\s*$", re.MULTILINE)
WATCHDOG_DEADLINE = "124"
# The exit statuses of swift test (0 green, 1 a failed test) and of the watchdog (124); any other, or none, means
# the command did not end as a test run does (the step's own time limit leaves none).
KNOWN_STATUSES = ("0", "1", WATCHDOG_DEADLINE)
# A parameterized test ends "✘ Test f(photos:) with 3 test cases failed …": named without its count of cases.
FAILED_TEST = re.compile(r"(?:✘ Test (?!run with )(.+?)(?: with \d+ test cases?)? (?:recorded an issue|failed)|Test Case '(.+?)' failed)")


ISSUE = re.compile(r"✘ Test (?!run with )(.+?)(?: with \d+ test cases?)? recorded an issue (?:with .*? )?at (\S+?:\d+)(?::\d+)?: (.*)")


def first_issues(logs: dict[str, str]) -> dict[str, str]:
    """What the first failed expectation of each test said, with its file and line."""
    said: dict[str, str] = {}
    for text in logs.values():
        for name, place, words in ISSUE.findall(text):
            said.setdefault(name, f"{place}: {words.strip()[:200]}")
    return said


def test_findings(logs: dict[str, str]) -> tuple[list[str], list[str]]:
    """(crash lines, names of failed tests) in the logs."""
    crashes: list[str] = []
    failed: list[str] = []
    for text in logs.values():
        for line in text.splitlines():
            if CRASH.search(line):
                crashes.append(line.strip())
            found = FAILED_TEST.search(line)
            if found:
                name = found.group(1) or found.group(2)
                if name not in failed:
                    failed.append(name)
    return crashes, failed


def unfinished_runs(logs: dict[str, str]) -> tuple[bool, list[str]]:
    """(whether any test run reported its end, what did not end): per log and kind, every run that started must
    have ended. A log without any start or end (an empty console log beside xcodebuild's) says nothing."""
    ended_any, missing = False, []
    for name, text in logs.items():
        starts_without_kind = True
        for started, ended in RUNS:
            begun, done = len(started.findall(text)), len(ended.findall(text))
            ended_any = ended_any or done > 0
            starts_without_kind = starts_without_kind and begun == 0
            if done < begun:
                missing.append(f"{name}: {begun} test run(s) started, {done} reported their end")
        if starts_without_kind and EXECUTED.search(text):
            ended_any = True
        if XCODEBUILD_TEST.search(text[:4000]) and not XCODEBUILD_END.search(text):
            missing.append(f"{name}: xcodebuild never reported the end of its tests (no ** TEST SUCCEEDED/FAILED **)")
    return ended_any, missing


def nothing_checked(logs: dict[str, str]) -> list[str]:
    """Why a green test step proves nothing: no test program reported a test, or one that started never ended."""
    missing = [f"a test run never reported its end: {line}" for line in unfinished_runs(logs)[1]]
    if not any(int(count) for text in logs.values() for count in COUNT.findall(text)):
        missing.insert(0, "no test program reported a test (nothing was checked, although the step ended green)")
    return missing


def arguments(argv: list[str]) -> tuple[str, str | None, list[str]]:
    """(--tests, --status or None when not given, the logs); both options in any order, before the logs."""
    tests, status = "success", None
    while len(argv) >= 2 and argv[0] in ("--tests", "--status"):
        if argv[0] == "--tests":
            tests = argv[1]
        else:
            status = argv[1].strip()
        argv = argv[2:]
    return tests, status, argv


def main(argv: list[str]) -> int:
    tests, status, argv = arguments(argv)
    logs: dict[str, str] = {}
    for path in argv:
        try:
            with open(path, encoding="utf-8", errors="replace") as log:
                logs[path] = log.read()
        except OSError as error:
            print(f"::warning title=Thread Sanitizer::{path} not readable ({error})", file=sys.stderr)
    markdown, marks = summary(logs)
    print(markdown)
    red = bool(marks)
    if marks:
        print(f"::error title=Thread Sanitizer::{marks} line(s) with '{MARK}' (reports in the job summary)",
              file=sys.stderr)
    if tests == "success" and (missing := nothing_checked(logs)):
        red = True
        print("**The tests did not run through:**\n\n```\n" + "\n".join(missing) + "\n```\n")
        print(f"::error title=Thread Sanitizer::{missing[0]}", file=sys.stderr)
    if tests != "success":
        crashes, failed = test_findings(logs)
        ended_any, missing = unfinished_runs(logs)
        if status == WATCHDOG_DEADLINE:
            crashes.append("the watchdog stopped the tests at its deadline (exit 124, swift_test_watch.py)")
        elif status is not None and status not in KNOWN_STATUSES:
            # Given but empty: the step's own time limit stopped it before it could write the status (second review
            # of Z302, K2); any other status is no end of a test run either.
            crashes.append(f"the tests ended with exit status {status or 'unknown'} (a test run ends with 0 or 1)")
        if not ended_any:
            crashes.append("the test run never reported its end (stopped at the step's time limit?)")
        crashes += [f"a test run never reported its end: {line}" for line in missing]
        if crashes or not logs or not failed:
            # A crash, no log, or a failed step without a failed test (the build, a hang): red.
            red = True
            print("**The tests did not run through:**\n\n```\n" + "\n".join((crashes or ["no failed test named; see the log"])[:40])
                  + "\n```\n")
            print(f"::error title=Thread Sanitizer::the tests did not run through ({len(crashes)} crash line(s))",
                  file=sys.stderr)
        else:
            said = first_issues(logs)
            print(f"**{len(failed)} test(s) failed under TSan** (expectations only, no crash). Slowed several times, wall-clock "
                  "limits fail here and are checked in CI. One that says nothing about time is no slow test: look at it, the "
                  "Linux run builds with -O and CI's core tests do not (BEFUNDE Z457).\n")
            print("\n".join(f"- `{n}`" + (f": {said[n].replace('`', '')}" if n in said else "") for n in failed[:40]) + "\n")
            print(f"::warning title=Thread Sanitizer::{len(failed)} test(s) failed under TSan without a crash "
                  "(see the job summary)", file=sys.stderr)
    return 1 if red else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
