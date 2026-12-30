#!/usr/bin/env python3
"""Swift's own compile cache for the core tests on Linux (ci.yml and ui.yml, job core-linux-part; T39, A263).

Four of five compile minutes of these jobs translated code that had been translated before (29.12.2026). The compiler looks a job
up by the content of everything it reads (sources, modules, C headers, options, its own version), never by a file's time, so a
changed file is always translated anew. Only that store travels between runs, never a build folder.

Who may use it (the owner's rule: only the Linux tests, never the app; test_core_cache.py holds the workflows to it):
  a pull request reads the store of its last push or of main and saves what it added;
  a push to main reads nothing: it translates everything anew, which checks every merge without the store, and saves that;
  a TestFlight run, the night and a run by hand neither read nor save.

What the store costs in the worst case is time, never a result:
  a store that did not arrive whole is thrown away before the build;
  a build with it that fails or takes too long is no result: `CORE_CACHE_DROPPED` is printed as a warning, store and build folder
  are thrown away, and the build without it decides.

  python3 .github/scripts/core_cache.py key PART   the store's name for this commit (key=, prefix=) for $GITHUB_OUTPUT
  python3 .github/scripts/core_parts.py build PART uses it when CORE_CACHE names its folder (build() below)
"""
from __future__ import annotations

import hashlib
import os
import platform
import re
import shutil
import signal
import subprocess
import sys
import threading
import time

VERSION = 1  # one more throws every store away
BUILD_FOLDER = ".build"
# The slowest build of a part without the store took 8.8 min (22 runs up to 30.12.2026, "core"; its median is 5.8), so this only stops
# one that hangs or a very slow machine. The step (20 min) has room for a second build without the store.
SECONDS = 10 * 60
# A store grows by what each push adds to the last one (30.12.2026, "map": 350 MB for one state, 175 more for a change of the core).
# One above this is not read again: that build starts empty and saves what it needs itself, a fresh store.
LIMIT_MB = 900
# With -Rcache-compile-job the compiler says for each job whether its answer was there, and names every file it took from there.
COLOUR = r"(?:\x1b\[[\d;]*m)"
JOB = re.compile(rf"remark: {COLOUR}*cache (hit|miss) for input file '")
NOISE = re.compile(rf"remark: {COLOUR}*replay output file '|^{COLOUR}+$")


def options(folder: str) -> list[str]:
    """The compiler's own options; `swift build` has none for this yet (Swift 6.4)."""
    return [word for option in ("-explicit-module-build", "-cache-compile-job", "-cas-path", folder, "-Rcache-compile-job")
            for word in ("-Xswiftc", option)]


def names(part: str, root: str = ".", swift: str | None = None) -> tuple[str, str]:
    """(key, prefix): the key names the sources the core is built from, the prefix any store of this part, machine and Swift."""
    if swift is None:
        swift = subprocess.run(["swift", "--version"], check=True, capture_output=True, text=True).stdout
    found = re.search(r"Swift version (\S+)", swift)
    if not found:
        raise SystemExit(f"core_cache.py: no version in {swift!r}")
    with open(os.path.join(root, "Package.swift"), encoding="utf-8") as package:
        elsewhere = re.findall(r'\bpath: "([^"]+)"', package.read())
    files = {"Package.swift"}
    for folder in ("Sources", "Tests", *elsewhere):
        for path, _, inside in os.walk(os.path.join(root, folder)):
            files.update(os.path.relpath(os.path.join(path, name), root) for name in inside)
    content = hashlib.sha256()
    for name in sorted(files):
        with open(os.path.join(root, name), "rb") as file:
            content.update(f"{name}\0{hashlib.sha256(file.read()).hexdigest()}\n".encode())
    prefix = f"core-{VERSION}-{part}-{platform.machine()}-{found.group(1)}-"
    return prefix + content.hexdigest()[:20], prefix


def size_mb(folder: str) -> int:
    return sum(os.lstat(os.path.join(path, name)).st_blocks * 512 for path, _, inside in os.walk(folder) for name in inside) >> 20


class Quiet:
    """Runs a build, counts what came from the store and leaves those lines (several for each file) out of the log."""

    def __init__(self, seconds: float):
        self.end = time.monotonic() + seconds
        self.hit = self.miss = 0
        self.late = False

    def __call__(self, command: list[str]) -> int:
        process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace",
                                   start_new_session=True)

        def stop() -> None:
            self.late = True
            os.killpg(process.pid, signal.SIGKILL)

        watch = threading.Timer(max(0, self.end - time.monotonic()), stop)
        watch.start()
        try:
            with process.stdout as lines:
                for line in lines:
                    if found := JOB.search(line):
                        self.hit += found.group(1) == "hit"
                        self.miss += found.group(1) == "miss"
                    elif not NOISE.search(line):
                        sys.stdout.write(line)
                        sys.stdout.flush()
            return process.wait()
        finally:
            watch.cancel()


def build(part: str, folder: str, programs, plain=subprocess.call, seconds: float = SECONDS, env=os.environ) -> int:
    """`programs(run, options)` builds the part's test programs with `run` and says how it ended (core_parts.build)."""
    restored = env.get("CORE_CACHE_READ") == "true" and env.get("CORE_CACHE_RESTORED") == "success"
    if not restored or size_mb(folder) > LIMIT_MB:
        shutil.rmtree(folder, ignore_errors=True)
    read, begun, run = os.path.isdir(folder), time.monotonic(), Quiet(seconds)
    status = programs(run, options(folder))
    took = round(time.monotonic() - begun)
    if status:
        why = f"took longer than {round(seconds)} s" if run.late else f"ended with {status}"
        print(f"::warning title=CORE_CACHE_DROPPED::{part}: the build with the compile cache {why} after {took} s; the build without "
              "it decides", flush=True)
        shutil.rmtree(folder, ignore_errors=True)
        shutil.rmtree(BUILD_FOLDER, ignore_errors=True)
        return programs(plain, [])
    size = size_mb(folder)
    save = run.miss > 0 and env.get("CORE_CACHE_SAVED") != "true"
    print(f"CORE_CACHE {part}: {run.hit} of {run.hit + run.miss} compile jobs from the cache, {took} s, {size} MB, "
          f"{'read' if read else 'started empty'}, {'saved' if save else 'not saved'}", flush=True)
    if not run.hit + run.miss:
        print(f"::warning title=CORE_CACHE::{part}: the compiler named no job, so nothing is saved (core_cache.py, JOB)", flush=True)
    if save and env.get("GITHUB_OUTPUT"):
        with open(env["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
            output.write("save=true\n")
    return 0


def main(argv: list[str]) -> int:
    match argv:
        case ["key", part]:
            key, prefix = names(part)
            print(f"key={key}\nprefix={prefix}")
            return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
