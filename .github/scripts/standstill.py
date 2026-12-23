#!/usr/bin/env python3
"""What the app does while XCTest waits for it to come to rest (A176, 23.12.2026; Mac proof, mode ui, only).

XCTest waits up to 60 s before every tap for the app's animations to end and its main thread to be idle, then goes
on and only its raw log says so ("notification not received"). Test1e stood still like this three times in a row in
four of six full runs. While xcodebuild's log says nothing new for QUIET_S, this prints once per standstill
  UI_STANDSTILL <n> ...            how long, in which test
  UI_STANDSTILL_MAIN ...           the main thread's stack (`sample`): busy, or asleep in mach_msg
  UI_STANDSTILL_LAYER ...          every layer that has an animation (lldb): its view, size, animation and repeats
It reads the demo library's app on the simulator only, and never decides anything."""
import os
import re
import subprocess
import tempfile
import threading
import time

QUIET_S = 12
MOST = 6
APP = "Albumist.app/Albumist"

# Objective-C for lldb: every layer below the app's windows with an animation. Plain `id`s, no `for ... in` and no
# format strings: no framework is imported, so lldb knows neither the types behind them nor which calls are variadic.
LAYERS = """
id out = (id)[(id)NSClassFromString(@"NSMutableString") performSelector:@selector(string)];
id queue = (id)[(id)NSClassFromString(@"NSMutableArray") performSelector:@selector(array)];
id app = (id)[(id)NSClassFromString(@"UIApplication") performSelector:@selector(sharedApplication)];
(void)[queue performSelector:@selector(addObjectsFromArray:) withObject:(id)[(id)[app valueForKey:@"windows"] valueForKey:@"layer"]];
int seen = 0;
while ((unsigned long)[queue count] > 0 && seen < 20000) {
  id layer = (id)[queue objectAtIndex:(unsigned long)0];
  (void)[queue removeObjectAtIndex:(unsigned long)0];
  seen = seen + 1;
  id keys = (id)[layer performSelector:@selector(animationKeys)];
  int count = keys == nil ? 0 : (int)(unsigned long)[keys count];
  for (int index = 0; index < count; index++) {
    id key = (id)[keys objectAtIndex:(unsigned long)index];
    id animation = (id)[layer performSelector:@selector(animationForKey:) withObject:key];
    id facts = (id)[(id)NSClassFromString(@"NSMutableArray") performSelector:@selector(array)];
    (void)[facts performSelector:@selector(addObject:) withObject:(id)[layer description]];
    (void)[facts performSelector:@selector(addObject:) withObject:(id)[(id)[layer valueForKey:@"bounds"] description]];
    (void)[facts performSelector:@selector(addObject:) withObject:key];
    (void)[facts performSelector:@selector(addObject:) withObject:(id)[animation description]];
    (void)[facts performSelector:@selector(addObject:) withObject:@"duration, repeats:"];
    (void)[facts performSelector:@selector(addObject:) withObject:(id)[(id)[animation valueForKey:@"duration"] description]];
    (void)[facts performSelector:@selector(addObject:) withObject:(id)[(id)[animation valueForKey:@"repeatCount"] description]];
    id above = layer;
    for (int up = 0; up < 14 && above != nil; up++) {
      id owner = (id)[above valueForKey:@"delegate"];
      if (owner != nil) {
        (void)[facts performSelector:@selector(addObject:) withObject:(id)[(id)[owner performSelector:@selector(class)] description]];
      }
      above = (id)[above valueForKey:@"superlayer"];
    }
    (void)[out performSelector:@selector(appendString:) withObject:@"ANIMATED "];
    (void)[out performSelector:@selector(appendString:)
      withObject:(id)[(id)[facts valueForKey:@"description"] performSelector:@selector(componentsJoinedByString:) withObject:@" | "]];
    (void)[out performSelector:@selector(appendString:) withObject:@"\\n"];
  }
  id below = (id)[layer valueForKey:@"sublayers"];
  if (below != nil) { (void)[queue performSelector:@selector(addObjectsFromArray:) withObject:below]; }
}
(void)[out performSelector:@selector(appendString:) withObject:@"LAYERS SEEN"];
out
"""


def main_thread(text: str, most: int = 45) -> list[str]:
    """The main thread's lines of a `sample` report, without the addresses; the frames only a few samples hit are left out."""
    lines, on, total = [], False, 0
    for line in text.splitlines():
        found = re.match(r"^[ +!:|]*(\d+) (.*)$", line)
        if not found:
            if on:
                break
            continue
        if re.match(r"^\s+\d+ Thread_", line):
            if on:
                break
            on = "main-thread" in line
            total = int(found.group(1))
            continue
        if on and int(found.group(1)) * 5 >= total:
            name = re.sub(r"\s+\(in ([^)]*)\).*$", r" [\1]", found.group(2))
            lines.append(f"{found.group(1)}/{total} {name}"[:200])
    # The first frames are the same in every app (start, UIApplicationMain, the run loop): the end says what it does.
    return lines[-most:]


def layers(text: str) -> list[str]:
    """What LAYERS answered, without lldb's own lines; an error of lldb is kept."""
    kept = [line.strip() for line in text.splitlines()
            if line.strip().startswith(("ANIMATED ", "LAYERS SEEN")) or "error:" in line]
    return [line[:700] for line in kept][:40]


def run(command: list[str], limit: float) -> str:
    try:
        done = subprocess.run(command, capture_output=True, text=True, errors="replace", timeout=limit, check=False)
    except (OSError, subprocess.TimeoutExpired) as error:
        return f"error: {type(error).__name__} {str(error)[:160]}"
    return done.stdout + done.stderr


def app_pid(processes: str) -> str | None:
    """The app's newest process on the simulator, of `ps -Ao pid=,comm=`."""
    found = [line.split(None, 1)[0] for line in processes.splitlines()
             if line.strip().endswith(APP) and "CoreSimulator" in line]
    return found[-1] if found else None


def look(pid: str) -> list[str]:
    report = run(["/usr/bin/sample", pid, "1", "5", "-mayDie"], 40)
    said = [f"UI_STANDSTILL_MAIN {line}" for line in main_thread(report)] or [f"UI_STANDSTILL_MAIN not read: {report[-200:]!r}"]
    with tempfile.NamedTemporaryFile("w", suffix=".lldb", delete=False, encoding="utf-8") as commands:
        # One line: lldb's command file ends an expression at the line's end.
        commands.write("expression -l objc -O -- " + " ".join(line.strip() for line in LAYERS.strip().splitlines()) + "\n")
        commands.write("detach\nquit\n")
    answer = run(["xcrun", "lldb", "--batch", "-p", pid, "-s", commands.name], 150)
    os.unlink(commands.name)
    return said + ([f"UI_STANDSTILL_LAYER {line}" for line in layers(answer)] or [f"UI_STANDSTILL_LAYER not read: {answer[-300:]!r}"])


class Standstill(threading.Thread):
    """Looks at the app once per standstill of xcodebuild's log, at most MOST times."""

    def __init__(self, log_path: str, out=None, look_at=None, quiet: float = QUIET_S, every: float = 1.0):
        super().__init__(daemon=True)
        self.log_path, self.quiet, self.every = log_path, quiet, every
        self.out = out or (lambda line: print(line, flush=True))
        self.look_at = look_at or (lambda: look(pid) if (pid := app_pid(run(["ps", "-Ao", "pid=,comm="], 20))) else ["UI_STANDSTILL no app"])
        self.ended = threading.Event()

    def run(self) -> None:
        looked, looks = -1, 0
        while looks < MOST and not self.ended.wait(self.every):
            try:
                size, still = os.path.getsize(self.log_path), time.time() - os.path.getmtime(self.log_path)
            except OSError:
                continue
            # Before the first test xcodebuild says nothing for minutes: no standstill of the app.
            if still < self.quiet or size == looked or (test := self.running()) is None:
                continue
            looked, looks = size, looks + 1
            self.out(f"UI_STANDSTILL {looks} at {time.strftime('%H:%M:%S', time.gmtime())}: nothing new for {still:.0f} s in {test}, "
                     f"last line: {self.last()[:160]}")
            try:
                for line in self.look_at():
                    self.out(line)
            except Exception as error:  # noqa: BLE001 - it only looks, the tests go on
                self.out(f"UI_STANDSTILL failed: {type(error).__name__} {str(error)[:160]}")

    def text(self) -> str:
        with open(self.log_path, encoding="utf-8", errors="replace") as log:
            return log.read()

    def running(self) -> str | None:
        found = re.findall(r"Test Case '-\[\w+\.(\w+ \w+)\]' (started|passed|failed)", self.text())
        return found[-1][0] if found and found[-1][1] == "started" else None

    def last(self) -> str:
        said = [line.strip() for line in self.text().splitlines() if line.strip()]
        return said[-1] if said else ""

    def stop(self) -> None:
        self.ended.set()
        self.join(timeout=5)
