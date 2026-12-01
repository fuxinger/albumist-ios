#!/usr/bin/env python3
"""Whether the German pass of the screen images ran (rebuild stage S5, A71).

A pass that ran nothing is no pass (second review of S5): it needs the language line of
theRunDrawsInItsOwnLanguage, the screens of mainScreens and the test cases. ScreenImageTests is a
Swift Testing suite: its cases are "Test run with 4 tests" and "✔ Test name() passed" lines;
XCTest's "Test Case" lines never come. The inline grep before this script counted those and made
run 46443587120 red with 95 screens drawn (BEFUNDE Z25/Z26). Its rules are tested against
excerpts of the real output of two Mac runs, the green and the red case (tests/fixtures/
screen_pass: the lines the step printed to the job log, without time stamps and preview images;
the whole file is an artifact the proxy cannot fetch), and against real Swift Testing lines.

Usage: screen_pass.py <xcodebuild output> --status <exit status of xcodebuild>
Prints "SCREEN_PASS de: ..." and exits with the status, or 1 when xcodebuild passed but the pass
ran nothing.
"""
import argparse
import re
import sys

LANGUAGE = re.compile(r"SCREEN_LANGUAGE de ")
SCREEN = re.compile(r"SCREEN_TREE [a-zA-Z]+ de-")
CASE = re.compile(r"Test run with [1-9][0-9]* tests?|(?:✔|✘) Test [A-Za-z0-9_]+\(.* (?:passed|failed) after")


def counts(text):
    lines = text.splitlines()
    return (sum(1 for line in lines if LANGUAGE.search(line)),
            sum(1 for line in lines if SCREEN.search(line)),
            sum(1 for line in lines if CASE.search(line)))


def verdict(text, status):
    """(exit status, lines to print)."""
    language, screens, cases = counts(text)
    out = [f"SCREEN_PASS de: language lines {language}, screens {screens}, test case lines {cases}"]
    if status == 0 and 0 in (language, screens, cases):
        out.append("::error title=Screen images in German::the German pass ran no screen "
                   f"(language {language}, screens {screens}, cases {cases})")
        return 1, out
    return status, out


def main(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument("output")
    parser.add_argument("--status", type=int, required=True)
    args = parser.parse_args(argv)
    try:
        with open(args.output, encoding="utf-8", errors="replace") as f:
            text = f.read()
    except OSError as error:
        print(f"::error title=Screen images in German::no output of the German pass ({error})")
        return 1
    status, out = verdict(text, args.status)
    print("\n".join(out))
    return status


if __name__ == "__main__":
    sys.exit(main())
