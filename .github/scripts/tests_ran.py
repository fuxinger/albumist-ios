#!/usr/bin/env python3
"""Whether `xcodebuild test` ran any test at all (BEFUNDE Z631, 28.12.2026).

xcodebuild says "** TEST SUCCEEDED **" and ends with 0 when -only-testing names nothing that exists: Mac proof 52189543838 was
green after 12 minutes without a single test. So a green needs the count of a test library: Swift Testing's "Test run with 5
tests in 1 suite passed" or XCTest's "Executed 5 tests, with 0 failures". Both print a line for a run without tests too
("0 tests"), and a run of both libraries has one line of each: one count above 0 is enough. Tests that were all skipped
("Executed 34 tests, with 34 tests skipped") ran nothing either. A red stays red.

Usage: tests_ran.py <xcodebuild output> --status <exit status of xcodebuild> [--runs <n>]
  --runs: how many runs of xcodebuild wrote this output, one after the other; each needs its own tests (default 1).
Prints "TESTS_RAN ..." and exits with the status, or 1 when xcodebuild passed but a run had no test.
"""
import argparse
import re
import sys

COUNT = re.compile(r"(?:Test run with|Executed) (\d+) tests?\b(?:, with (\d+) tests? skipped)?")
# The last line of each run of xcodebuild.
END = re.compile(r"^\*\* TEST (?:EXECUTE )?SUCCEEDED \*\*", re.M)


def counts(text):
    """The largest count of each finished run: XCTest repeats its count for every suite around the tests."""
    ends = [match.end() for match in END.finditer(text)]
    return [max((int(n) - int(skipped or 0) for n, skipped in COUNT.findall(text[start:end])), default=0)
            for start, end in zip([0] + ends, ends)]


def verdict(text, status, runs=1):
    """(exit status, lines to print)."""
    found = counts(text)
    out = [f"TESTS_RAN {' '.join(map(str, found)) or 'none'} (exit status {status})"]
    if status == 0 and (len(found) < runs or 0 in found):
        out.append("::error title=No test ran::xcodebuild passed, but without a single test: does what -only-testing names exist "
                   "in this commit? (Z631)")
        return 1, out
    return status, out


def main(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument("output")
    parser.add_argument("--status", type=int, required=True)
    parser.add_argument("--runs", type=int, default=1)
    args = parser.parse_args(argv)
    try:
        with open(args.output, encoding="utf-8", errors="replace") as f:
            text = f.read()
    except OSError as error:
        print(f"::error title=No test ran::no output of the tests ({error})")
        return args.status or 1
    status, out = verdict(text, args.status, args.runs)
    print("\n".join(out))
    return status


if __name__ == "__main__":
    sys.exit(main())
