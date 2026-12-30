#!/usr/bin/env python3
"""Whether every test a Mac proof names exists in this commit (second review of #283, 28.12.2026).

xcodebuild leaves out what -only-testing names in vain. With one name that shows (tests_ran.py: no test, no green, BEFUNDE Z631); with
several the others still ran, and the proof was green for a class that never did. So each name is looked up in the sources
first: Target/Class or Target/Class/test, a Swift test with its brackets ("everyPageOpens()", "mainScreens(_:)").

Usage: only_testing.py "<names, space-separated>" [--app App]
Prints every name in vain and exits with 1 when there is one, or none was given.
"""
import argparse
import glob
import os
import re
import sys


def sources(folder):
    """The Swift files under `folder` without their line comments."""
    found = []
    for path in sorted(glob.glob(os.path.join(glob.escape(folder), "**", "*.swift"), recursive=True)):
        with open(path, encoding="utf-8") as f:
            found.append(re.sub(r"^\s*//.*$", "", f.read(), flags=re.M))
    return found


def in_vain(names, app="App"):
    """The names of which the target, a type or the test does not exist."""
    targets, wrong = {}, []
    for name in names:
        target, *types = name.split("/")
        files = targets.setdefault(target, sources(os.path.join(app, target)))
        # The last part is a test when it has brackets, or when it begins with a small letter as XCTest's do.
        test = types.pop() if len(types) > 1 and re.match(r"[a-z_`]|.*\(", types[-1]) else None
        for kind in types:
            files = [text for text in files if re.search(rf"\b(?:struct|class|enum|actor|extension)\s+(?:\w+\.)*{re.escape(kind)}\b", text)]
        if test and "(" not in test and not any("XCTestCase" in text for text in files):
            files = []  # a Swift test without its brackets: xcodebuild does not know that name
        if test:
            files = [text for text in files if re.search(rf"\bfunc\s+{re.escape(test.split('(')[0])}\s*[(<]", text)]
        if not types or not all(types) or not files:
            wrong.append(name)
    return wrong


def main(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument("names")
    parser.add_argument("--app", default="App")
    args = parser.parse_args(argv)
    names = args.names.split()
    wrong = in_vain(names, args.app)
    for name in wrong:
        print(f"::error title=No such test::{name} is not in this commit; xcodebuild would leave it out and still be green")
    if not names:
        print("::error title=No such test::no test was named")
    return 1 if wrong or not names else 0


if __name__ == "__main__":
    sys.exit(main())
