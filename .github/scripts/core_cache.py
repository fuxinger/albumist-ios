#!/usr/bin/env python3
"""Swift's own compile cache for the core tests on Linux in CI (ci.yml, job core-linux-part; T39, A263).

Four of five compile minutes of these jobs translated code that had been translated before (29.12.2026). The compiler looks a job
up by the content of everything it reads (sources, modules, C headers, options, its own version), never by a file's time, so a
changed file is always translated anew. Only that store travels between runs, never a build folder.

Who may use it (the owner's rule: only the Linux tests, never the app; test_core_cache.py holds the workflows to it):
  a pull request reads the store of its last push or of main and saves what it added;
  a push to main reads nothing: it translates everything anew, which checks every merge without the store, and saves that;
  the full run before a merge (ui.yml), a TestFlight run, the night and a run by hand neither read nor save.

What the store costs in the worst case is time, never a result:
  a store that did not arrive whole is thrown away before the build; if loading it had to be stopped, the build has none;
  a build with it that fails or takes too long is no result: `CORE_CACHE_DROPPED` is printed as a warning, store and build folder
  are thrown away, and the build without it decides.

  python3 .github/scripts/core_cache.py key PART     the store's name for this commit (key=, prefix=) for $GITHUB_OUTPUT
  python3 .github/scripts/core_cache.py build PART   core_parts.py build PART, with the store when CORE_CACHE names its folder
"""
from __future__ import annotations

import contextlib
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

import core_parts

VERSION = 1  # one more throws every store away
BUILD_FOLDER = ".build"
# The slowest build of a part without the store took 8.8 min (22 runs up to 30.12.2026, "core"; its median is 5.8), so this only stops
# one that hangs or a very slow machine. The step (20 min) has room for a second build without the store.
SECONDS = 10 * 60
# A store grows by what each push adds to the last one (30.12.2026, "map": 350 MB for one state, 175 more for a change of the core).
# One above this is not read again: that build starts empty and saves what it needs itself, a fresh store. One state takes up to 688 MB, with a
# change of the core on top up to 1,259 (206 jobs on 30.12.2026); with the 900 from before, 45 of them threw their store away (Z799).
LIMIT_MB = 1500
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


def alive(session: int) -> list[int]:
    """The processes of a session that still run. Not the process group: every compiler Swift starts has a group of its own."""
    found = []
    for name in filter(str.isdigit, os.listdir("/proc")):
        try:
            with open(f"/proc/{name}/stat", encoding="utf-8", errors="replace") as file:
                state, _, _, its = file.read().rpartition(")")[2].split()[:4]
        except (FileNotFoundError, ProcessLookupError):
            continue
        if int(its) == session and state not in "ZX":
            found.append(int(name))
    return found


def end(session: int) -> None:
    """Ends every process of the session and returns when none is left, so nothing writes into a folder that is thrown away."""
    while left := alive(session):
        for process in left:
            with contextlib.suppress(ProcessLookupError):
                os.kill(process, signal.SIGKILL)
        time.sleep(0.1)


def throw_away(folder: str) -> None:
    if os.path.lexists(folder):
        shutil.rmtree(folder)  # an error here is red: the build after it must start empty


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
            end(process.pid)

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
            watch.join()
            end(process.pid)


def build(part: str, folder: str, plain=subprocess.call, seconds: float = SECONDS, env=os.environ) -> int:
    if env.get("CORE_CACHE_LOADED") != "success":
        # Stopped after its time limit, the loading may still be writing into that folder: no store at all.
        print(f"CORE_CACHE {part}: loading it ended with {env.get('CORE_CACHE_LOADED') or 'nothing'}, built without it", flush=True)
        return core_parts.build(part, plain)
    # The store of exactly these sources is read at any size: it cannot grow, and a smaller one would not be saved under its name.
    grows = env.get("CORE_CACHE_SAVE") == "true"
    if not (env.get("CORE_CACHE_READ") == "true" and env.get("CORE_CACHE_FOUND")) or grows and size_mb(folder) > LIMIT_MB:
        throw_away(folder)
    read, begun, run = os.path.isdir(folder), time.monotonic(), Quiet(seconds)
    status = core_parts.build(part, lambda command: run([*command, *options(folder)]))
    took = round(time.monotonic() - begun)
    if status or run.late:
        why = f"took longer than {round(seconds)} s" if run.late else f"ended with {status}"
        print(f"::warning title=CORE_CACHE_DROPPED::{part}: the build with the compile cache {why} after {took} s; the build without "
              "it decides", flush=True)
        throw_away(folder)
        throw_away(BUILD_FOLDER)
        return core_parts.build(part, plain)
    if not run.hit + run.miss:
        print(f"::warning title=CORE_CACHE::{part}: the compiler named no job, so nothing is saved (core_cache.py, JOB)", flush=True)
    save = run.miss > 0 and env.get("CORE_CACHE_SAVE") == "true"
    print(f"CORE_CACHE {part}: {run.hit} of {run.hit + run.miss} compile jobs from the cache, {took} s, {size_mb(folder)} MB, "
          f"{'read' if read else 'started empty'}, {'to be saved' if save else 'not saved'}", flush=True)
    if save and env.get("GITHUB_OUTPUT"):
        with open(env["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
            output.write("save=true\n")
    return 0


def main(argv: list[str]) -> int:
    match argv:
        case ["key", part] if part in core_parts.PARTS:
            key, prefix = names(part)
            print(f"key={key}\nprefix={prefix}")
            return 0
        case ["build", part] if part in core_parts.PARTS:
            folder = os.environ.get("CORE_CACHE")
            return build(part, folder) if folder else core_parts.build(part)
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
