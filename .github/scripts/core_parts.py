#!/usr/bin/env python3
"""The core tests on Linux, in parts that run side by side (ci.yml and ui.yml, jobs core-linux-part and core-linux).

One job built and ran all of them until 23.12.2026: the build took 6.7 min (longest 10.3) and the tests 9.1 (longest 14.8) in
202 jobs since 22.12., and on a slow runner the watchdog stopped them after 15 (BEFUNDE Z413, Z509). Each part builds only the
test programs it runs, which takes 2 to 5 min instead of 7.5 (container, 4 cores), and its tests take less than 4.

  python3 .github/scripts/core_parts.py build PART   builds the test programs of the part, with CORE_CACHE from Swift's compile cache
  python3 .github/scripts/core_parts.py test PART    runs them one after the other, all of them also after a red one
  python3 .github/scripts/core_parts.py logs DIR     the log of every part (ci.yml) in DIR, one path a line

`test` is red when a program is red or reports no test at all: a part that ran nothing is no green (as BEFUNDE Z414). Every test
runs in exactly one part: the engine's program is split by one expression, once as --filter and once as --skip, so a suite that
is new or renamed runs in "engine"; a test target without a part, and a load test in a program the part "load" does not run, are
red in test_core_parts.py.
"""
from __future__ import annotations

import os
import re
import signal
import subprocess
import sys
import threading
from collections.abc import Sequence

import core_cache

# The engine's suites over many made-up libraries: half of its time in six of its 164 suites (measured 23.12.2026: the program
# took 448 s in one piece, 219 and 228 s in these two).
LIBRARIES = ("ForwardedCasesTests", "LibraryKindTests", "LibraryPropertyTests", "LibraryRuleTests", "RandomLibraryTests",
             "SelfCheckCampaignTests")
ENGINE = "AlbumistEngineTests"
OF_LIBRARIES = rf"^{ENGINE}\.({'|'.join(LIBRARIES)})/"
LOAD_TESTS = "LoadTests"

# At most eight tests at once. Without it all 1,309 tests of the engine begin together: each waits minutes for a thread while its
# time limit runs, so whichever has one is red on a slow machine without a fault of the app (BEFUNDE Z663, Z697, Z698, Z700). With
# it a test's limit starts when its turn comes. An option, not the variable the Macs set (ci.yml, nightly.yml): should a later
# Swift no longer know it, `swift test` stops with an error instead of running all at once again.
AT_ONCE = ("--parallel", "--experimental-maximum-parallelization-width", "8")

# Part: its test programs, each with what else `swift test` gets. The load test has a machine of its own: its time limits
# assume that nothing else runs.
PARTS = {
    "libraries": ((ENGINE, (*AT_ONCE, "--filter", OF_LIBRARIES)),),
    "engine": ((ENGINE, (*AT_ONCE, "--skip", OF_LIBRARIES)),),
    "map": (("AlbumistMapTests", AT_ONCE),),
    "core": (("AlbumistCoreTests", AT_ONCE), ("AlbumistStoreTests", AT_ONCE), ("AlbumistDemoPlanTests", AT_ONCE),
             ("AlbumistUITestLogicTests", AT_ONCE), ("AlbumistOwnerCheckTests", AT_ONCE), ("AlbumistOwnWorldTests", AT_ONCE)),
    "load": ((ENGINE, ("--filter", LOAD_TESTS)), ("AlbumistMapTests", ("--filter", LOAD_TESTS)),
             ("AlbumistOwnerCheckTests", ("--filter", LOAD_TESTS))),
}
LOAD = "load"  # ci.yml only
REST_SECONDS = 30  # for the rest of the output once a program has ended
RAN = re.compile(r"Test run with (\d+) tests? ")


def build(part: str, run=subprocess.call, options: Sequence[str] = ()) -> int:
    """swift build knows the program of a test target by this name; --product stops at the library without its runner."""
    for program in dict.fromkeys(name for name, _ in PARTS[part]):
        if status := run(["swift", "build", "--target", f"{program}-test-runner", *options]):
            return status
    return 0


def echo(command: list[str], env: dict) -> tuple[int, int]:
    """Runs `command`, its output passed on line by line: (exit status, number of tests it reports)."""
    # On a hang the watchdog (swift_test_watch.py) sends SIGQUIT to every process of the session: Swift's runtime then writes
    # where each thread stands. This script must live on and pass that on. A handler, not SIG_IGN, which `command` would inherit.
    signal.signal(signal.SIGQUIT, lambda *_: None)
    ran: list[int] = []
    process = subprocess.Popen(command, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace",
                               bufsize=1)

    def pump() -> None:
        for line in process.stdout:
            sys.stdout.write(line)
            sys.stdout.flush()
            if found := RAN.search(line):
                ran.append(int(found.group(1)))

    reader = threading.Thread(target=pump, daemon=True)
    reader.start()
    status = process.wait()
    # A helper the tests left behind may hold the output open: no hang of a test (as in swift_test_watch.py).
    reader.join(timeout=REST_SECONDS)
    return status, sum(ran)


def test(part: str, run=echo) -> int:
    env = dict(os.environ, ALBUMIST_LOAD_TEST="1") if part == LOAD else dict(os.environ)
    red = 0
    for program, more in PARTS[part]:
        status, ran = run(["swift", "test", "--skip-build", "--test-product", program, *more], env)
        print(f"CORE_PART {part}: {program} ran {ran} tests, exit {status}", flush=True)
        if not ran:
            print(f"::error title=No test ran::{program} in the part {part} (core_parts.py)", flush=True)
        if status or not ran:
            red = red or status or 1
    return red


def log(part: str) -> str:
    return f"core-{part}.log"


def main(argv: list[str]) -> int:
    match argv:
        case ["build", part] if part in PARTS:
            # Only where the workflow names the folder: a pull request and a push to main (T39, core_cache.py).
            if folder := os.environ.get("CORE_CACHE"):
                return core_cache.build(part, folder, lambda run, options: build(part, run, options))
            return build(part)
        case ["test", part] if part in PARTS:
            return test(part)
        case ["logs", folder]:
            print("\n".join(os.path.join(folder, log(part)) for part in PARTS))
            return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
