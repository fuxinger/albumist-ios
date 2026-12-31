#!/usr/bin/env python3
"""Runs the unit tests of the CI scripts (.github/scripts/tests) on all cores: every test file in a process of its own.

Why (Z805): one after the other they took 151 to 272 s on GitHub (28 runs, 29. and 30.12.2026), the whole job 165 to 293 of its 300 s.
On 30.12.2026 GitHub stopped it two seconds after its last green step, and with it a TestFlight build. Every full UI run waits for this
job as well before it asks for a Mac (linux_gate.py).

Green only if every file is: its process ended with 0 and its last lines say that it ran at least one test and all were OK. A file that
ends early, runs nothing or cannot be read is red, and so is a folder without tests. Nothing is repeated.

Usage: script_tests.py [--jobs N]. One file alone: python3 -m unittest discover -s .github/scripts/tests -p test_x.py
"""
from __future__ import annotations

import argparse
import concurrent.futures
import fnmatch
import os
import re
import subprocess
import sys
import time

FOLDER = os.path.join(os.path.dirname(os.path.abspath(__file__)), "tests")
END = re.compile(r"^Ran (\d+) tests? in \S+s\n+OK(?: \([^\n]*\))?\n*\Z", re.MULTILINE)


def files(folder: str) -> list[str]:
    """What unittest itself would find there. From z to a: most of the slow ones start with s to w, and begun last they would run alone."""
    return sorted((name for name in os.listdir(folder) if fnmatch.fnmatch(name, "test*.py")), reverse=True)


def run(folder: str, name: str) -> tuple[str, int, str, float]:
    """(file, tests that ran, 0 when it is red, everything it wrote, seconds)."""
    begun = time.monotonic()
    # -u: what a test prints stands where it was printed, not after the last line, at which END looks.
    ended = subprocess.run([sys.executable, "-u", "-m", "unittest", "discover", "-s", folder, "-p", name, "-v"],
                           stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
    end = END.search(ended.stdout)
    return name, int(end[1]) if end and not ended.returncode else 0, ended.stdout, time.monotonic() - begun


def main(argv: list[str], folder: str = FOLDER) -> int:
    parser = argparse.ArgumentParser(description=__doc__.partition("\n")[0])
    parser.add_argument("--jobs", type=int, default=os.cpu_count() or 1)
    jobs = parser.parse_args(argv).jobs
    begun, names, red, tests, slowest = time.monotonic(), files(folder), [], 0, (0.0, "")
    with concurrent.futures.ThreadPoolExecutor(jobs) as pool:
        for done in concurrent.futures.as_completed([pool.submit(run, folder, name) for name in names]):
            name, ran, text, took = done.result()
            tests, slowest = tests + ran, max(slowest, (took, name))
            print(f"--- {name}: {ran or 'RED, not all'} tests, {took:.1f} s", text.rstrip(), sep="\n", flush=True)
            if not ran:
                red.append((name, text))
    for name, text in red:
        # Once more at the end, where one looks first: from the first failure on.
        print(f"\n=== RED {name}", text[max(0, text.find("\n======")):].strip()[:6000], sep="\n", flush=True)
    print(f"\nSCRIPT_TESTS: {len(names)} files, {tests} tests green, {jobs} at once, {time.monotonic() - begun:.0f} s, slowest "
          f"{slowest[1]} {slowest[0]:.0f} s, red: {', '.join(sorted(name for name, _ in red)) or 'none'}", flush=True)
    return 1 if red or not names else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
