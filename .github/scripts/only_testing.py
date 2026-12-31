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

import ui_groups


def sources(folder):
    """The Swift files under `folder` without their line comments."""
    found = []
    for path in sorted(glob.glob(os.path.join(glob.escape(folder), "**", "*.swift"), recursive=True)):
        with open(path, encoding="utf-8") as f:
            found.append(re.sub(r"^\s*//.*$", "", f.read(), flags=re.M))
    return found


def swift_tests(source):
    """Swift Testing selectors in this target, including the suite path and external parameter labels."""
    stack, kind, marked = [], None, False
    tokens = r"\b(?:struct|class|enum|actor|extension)\s+([\w.]+)|[{}]|@Test\b|\bfunc\s+(\w+)(?:\s*\(([^()]*)\))?"
    for token in re.finditer(tokens, ui_groups.strip_swift(source)):
        if token[1]:
            kind = token[1].replace(".", "/")
        elif token[0] == "{":
            stack.append(kind)
            kind, marked = None, False
        elif token[0] == "}":
            if stack:
                stack.pop()
            marked = False
        elif token[0] == "@Test":
            marked = True
        elif token[2]:
            test, marked = marked, False
            if not test or not stack or not all(stack) or token[3] is None:
                continue
            labels = []
            for part in token[3].split(",") if token[3].strip() else []:
                label = re.match(r"\s*(\w+)(?:\s+\w+)?\s*:", part)
                if not label:
                    break
                labels.append(label[1] + ":")
            else:
                yield f"{'/'.join(stack)}/{token[2]}({''.join(labels)})"


def selectors(folder):
    files = sources(folder)
    # Use the UI plan's XCTest inventory for inherited methods and extensions too.
    names = set(ui_groups.all_tests({str(i): ui_groups.SwiftFile(str(i), text) for i, text in enumerate(files)}))
    names.update(name for text in files for name in swift_tests(text))
    return names | {name.rsplit("/", 1)[0] for name in names}


def in_vain(names, app="App"):
    """The names of which the target, a type or the test does not exist."""
    targets, wrong = {}, []
    for name in names:
        target, _, selector = name.partition("/")
        if target not in targets:
            targets[target] = selectors(os.path.join(app, target))
        if selector not in targets[target]:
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
