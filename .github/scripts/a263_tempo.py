#!/usr/bin/env python3
"""A263, only on the branch claude/project-thread-xvpuvb, never merged: what Apple's own extras cost our UI tests.

Every UI test of ours is filmed by XCTest in full resolution (xctestrun: PreferredScreenCaptureFormat screenRecording), runs with
the thread performance checker inside the app and writes XCTest's debug lines to the app's console, a million lines a pass. This
probe runs the same test again and again, as today (A) and without them (B), once more with the simulator's own services quiet
(C), and adds up the processor seconds of every program, so the answer does not hang on one Mac's mood.

Prints lines beginning with A263_ only: numbers and names of programs, nothing private."""
import argparse
import collections
import glob
import os
import plistlib
import re
import subprocess
import sys
import threading
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

APP = "app.albumist.ios"


def say(text: str) -> None:
    print("A263_" + text, flush=True)


def run(command: list[str], timeout: float = 60) -> tuple[int, str]:
    try:
        done = subprocess.run(command, capture_output=True, text=True, errors="replace", timeout=timeout)
        return done.returncode, done.stdout + done.stderr
    except subprocess.TimeoutExpired:
        return 124, f"timed out after {timeout:.0f} s"
    except OSError as error:
        return 127, str(error)


# MARK: processor seconds of every program

def seconds(text: str) -> float:
    """`ps -o time`: [[days-]hours:]minutes:seconds.hundredths."""
    days, _, rest = text.rpartition("-")
    total = 0.0
    for part in rest.split(":"):
        total = total * 60 + float(part)
    return total + (float(days) * 86400 if days else 0)


def program(command: str) -> str:
    """A short name: `sim` in front of what runs inside the simulator, containers without their ids."""
    inside = "/Containers/Bundle/" in command or ".simruntime/" in command or "/RuntimeRoot/" in command
    name = command.rstrip("/").rsplit("/", 1)[-1].strip() or command
    name = re.sub(r"\d{5,}", "#", name)
    return ("sim " if inside else "") + name[:44]


def reading(text: str) -> dict[int, tuple[str, float]]:
    found = {}
    for line in text.splitlines():
        match = re.match(r"\s*(\d+)\s+([\d:.\-]+)\s+(.+)", line)
        if match:
            try:
                found[int(match[1])] = (program(match[3]), seconds(match[2]))
            except ValueError:
                continue
    return found


class Meter(threading.Thread):
    """Reads `ps` every few seconds, so a program that ends in between is counted up to its last reading."""

    def __init__(self, interval: float = 3):
        super().__init__(daemon=True)
        self.interval, self.first, self.last, self.done = interval, {}, {}, threading.Event()

    def look(self) -> None:
        now = reading(run(["ps", "-Ao", "pid=,time=,comm="], 30)[1])
        for pid, (name, spent) in now.items():
            key = (pid, name)
            # A program that began after the first reading counts from zero.
            self.first.setdefault(key, spent if not self.last_seen else 0.0)
            self.last[key] = spent
        self.last_seen = True

    def run(self) -> None:
        while not self.done.wait(self.interval):
            self.look()

    def begin(self) -> "Meter":
        self.last_seen = False
        self.look()
        self.start()
        return self

    def end(self) -> collections.Counter:
        self.done.set()
        self.join(30)
        self.look()
        total = collections.Counter()
        for key, spent in self.last.items():
            total[key[1]] += max(0.0, spent - self.first[key])
        return total


# MARK: the variants

def variant(source: str, name: str, film: bool, checker: bool, lines: bool, reports: bool) -> str:
    """A copy of the test run file beside the original (its paths are relative to its folder), some extras off."""
    with open(source, "rb") as file:
        plan = plistlib.load(file)
    for key, target in plan.items():
        if key.startswith("__") or not isinstance(target, dict):
            continue
        if not film:
            target["PreferredScreenCaptureFormat"] = "screenshots"
            target["SystemAttachmentLifetime"] = "keepNever"
        if not checker:
            target["UITargetAppPerformanceAntipatternCheckerEnabled"] = False
            environment = target.get("EnvironmentVariables", {})
            if "libRPAC" in environment.get("DYLD_INSERT_LIBRARIES", ""):
                del environment["DYLD_INSERT_LIBRARIES"]
            for extra in [k for k in environment if k.startswith("PERFC_")]:
                del environment[extra]
        if not lines:
            target.get("EnvironmentVariables", {}).pop("OS_ACTIVITY_DT_MODE", None)
            target.setdefault("UITargetAppEnvironmentVariables", {})["OS_ACTIVITY_DT_MODE"] = "NO"
        if not reports:
            target["DiagnosticCollectionPolicy"] = 0
    path = os.path.join(os.path.dirname(source), f"a263-{name}.xctestrun")
    with open(path, "wb") as file:
        plistlib.dump(plan, file)
    return path


CHAOS_TESTS = "AlbumistFlowUITests/test1c_UndoFromHistory AlbumistFlowUITests/test5_InterruptedPlanCanBeLeftAndRetried"


def chaotic(source: str, seed: int) -> str:
    """The test run file with a library in the app that hands Swift's concurrent jobs on in a random order (a263_chaos.c)."""
    library = "/tmp/a263-chaos.dylib"
    if not os.path.exists(library):
        code = os.path.join(os.path.dirname(os.path.abspath(__file__)), "a263_chaos.c")
        status, out = run(["xcrun", "--sdk", "iphonesimulator", "clang", "-arch", "arm64", "-mios-simulator-version-min=26.0", "-O2",
                           "-dynamiclib", "-o", library, code], 120)
        say(f"CHAOS built status={status} {' '.join(out.split())[:300]}")
    with open(source, "rb") as file:
        plan = plistlib.load(file)
    for key, target in plan.items():
        if key.startswith("__") or not isinstance(target, dict):
            continue
        app = target.setdefault("UITargetAppEnvironmentVariables", {})
        app["DYLD_INSERT_LIBRARIES"] = ":".join(filter(None, [app.get("DYLD_INSERT_LIBRARIES", ""), library]))
        app["CHAOS"] = str(seed)
    path = os.path.join(os.path.dirname(source), f"a263-chaos-{seed}.xctestrun")
    with open(path, "wb") as file:
        plistlib.dump(plan, file)
    return path


ACTIVITY = re.compile(r"^\s*t = +([0-9.]+)s +(.*)$")


def kinds(log: str) -> dict[str, tuple[float, int]]:
    """Seconds and count of each kind of step of XCTest, from its own `t = …` lines."""
    found: dict[str, list] = collections.defaultdict(lambda: [0.0, 0])
    before = None
    for line in log.splitlines():
        if "started." in line and "Test Case" in line:
            before = None
        match = ACTIVITY.match(line)
        if not match:
            continue
        at, text = float(match[1]), match[2]
        if before:
            found[before[1]][0] += max(0.0, at - before[0])
            found[before[1]][1] += 1
        kind = ("start" if text.startswith(("Open ", "Launch ", "Setting up automation")) else "idle" if "to idle" in text else
                "exists" if text.startswith("Checking existence") else "reports" if text.startswith("Checking for reports") else
                "find" if text.startswith(("Find ", "Requesting snapshot", "Get ")) else
                "tap" if text.startswith(("Tap", "Swipe", "Synthesize", "Press", "Scroll")) else
                "picture" if "attachment" in text else "wait" if text.startswith("Wait") else "other")
        before = (at, kind)
    return {k: (round(v[0], 1), v[1]) for k, v in found.items()}


def one_pass(ui, args, label: str, plan: str, stream: bool) -> None:
    keep = ui.swiftui_stream_command
    if not stream:
        ui.swiftui_stream_command = lambda udid: ["sleep", "100000"]
    options = argparse.Namespace(udid=args.udid, out=args.out, name="tempo", xctestrun=plan, project="", scheme="", video=None,
                                 deadline=time.time() + 420, iterations=1)
    chosen = [f"-only-testing:AlbumistUITests/{test}" for test in args.only.split()]
    meter, begun = Meter().begin(), time.time()
    try:
        status, log, _, _, _ = ui.run_pass(options, label, chosen, False)
    finally:
        ui.swiftui_stream_command = keep
    took, spent = time.time() - begun, meter.end()
    tests = re.findall(r"Test Case '-\[\w+\.\w+ (\w+)\]' (passed|failed) \(([0-9.]+) seconds\)", log)
    console = len(ui.CONSOLES[-1]) if ui.CONSOLES else -1
    say(f"PASS {label} status={status} seconds={took:.0f} cpu={sum(spent.values()):.0f} load={os.getloadavg()[0]:.0f} "
        f"console_mb={console / 1e6:.1f} tests=" + ",".join(f"{n}:{r}:{s}" for n, r, s in tests))
    say(f"STEPS {label} " + " ".join(f"{k}={v[0]}s/{v[1]}" for k, v in sorted(kinds(log).items(), key=lambda x: -x[1][0])))
    for name, value in spent.most_common(26):
        say(f"CPU {label} {value:7.1f} s {name}")
    for line in re.findall(r"UI_FACT app process .*|UI_FACT app load (?:begin|ready) .*", log):
        say(f"APP {label} {line[8:]}")


# MARK: the app's start

def start_of_the_app(args, label: str, dylib: str, products: str, sampled: bool) -> None:
    """Processor seconds of the app until its first own line, and where they go (`sample`)."""
    path = f"/tmp/a263-start-{label}.txt"
    if os.path.exists(path):
        os.remove(path)
    environment = dict(os.environ)
    if dylib:
        environment["SIMCTL_CHILD_DYLD_INSERT_LIBRARIES"] = dylib
    if products:
        environment["SIMCTL_CHILD_DYLD_FRAMEWORK_PATH"] = f"{products}:{products}/PackageFrameworks"
        environment["SIMCTL_CHILD_DYLD_LIBRARY_PATH"] = products
    begun = time.time()
    done = subprocess.run(["xcrun", "simctl", "launch", "--terminate-running-process", args.udid, APP, "-AlbumistUITestUnlocked",
                           "-AlbumistUITestWatchMainLog", path], capture_output=True, text=True, timeout=180, env=environment)
    match = re.search(r": (\d+)", done.stdout)
    if not match:
        say(f"START {label} no process: {(done.stdout + done.stderr)[:200]!r}")
        return
    pid, tree = match[1], f"/tmp/a263-sample-{label}.txt"
    sampler = subprocess.Popen(["sample", pid, "8", "2", "-mayDie", "-file", tree], stdout=subprocess.DEVNULL,
                               stderr=subprocess.DEVNULL) if sampled else None
    first, spent = None, 0.0
    while time.time() - begun < 60:
        now = run(["ps", "-o", "time=", "-p", pid], 20)[1].strip()
        spent = seconds(now) if re.match(r"^[\d:.\-]+$", now) else spent
        text = open(path, errors="replace").read() if os.path.exists(path) else ""
        reached = re.search(r"^@ \d+ ([\d.]+) ([\d.]+)", text, re.M)
        if reached and first is None:
            first = (float(reached[2]) - float(reached[1]), spent)
        ready = re.search(r"^~ [\d.]+ (\S+) .*", text, re.M)
        if first and (ready or time.time() - begun > 25):
            break
        time.sleep(0.1)
    lines = [l for l in (open(path, errors="replace").read().splitlines() if os.path.exists(path) else []) if l[:1] in "@~"]
    say(f"START {label} first_code_after={first[0] if first else -1:.1f}s cpu_then={first[1] if first else -1:.1f}s "
        f"load={os.getloadavg()[0]:.0f} | " + " | ".join(lines[:4])[:300])
    if label.startswith("today"):
        status, regions = run(["vmmap", "-interleaved", pid], 60)
        shown = [l for l in regions.splitlines() if re.search(r"shared cache|UIKitCore|SwiftUICore|libswiftCore", l)]
        for line in shown[:8]:
            say(f"MAP {line[:190]}")
        say(f"MAP lines={len(regions.splitlines())} status={status}")
    if sampler:
        sampler.wait(60)
        if os.path.exists(tree):
            text = open(tree, errors="replace").read()
            head, _, tail = text.partition("Sort by top of stack")
            for line in head.splitlines()[:170]:
                say(f"TREE {label} {line[:210]}")
            for line in tail.splitlines()[:45]:
                say(f"TOP {label} {line[:170]}")
    run(["xcrun", "simctl", "terminate", args.udid, APP], 40)


# MARK: the simulator's own services

NOISY = re.compile(r"chronod|apsd|poster|healthd|assistantd|siri|news|weather|stocks|sleep|tips|shortcut|homed|amsengagement|"
                   r"suggest|proactive|duetexpert|parsec|searchd|spotlight|passd|gamed|remindd|calaccess|dataaccess|exchangesync|"
                   r"triald|biomesyncd|intelligence|knowledge|STExtraction|screentime|familycircle|itunescloud|cloudd$|bird$|"
                   r"mobileasset|softwareupdate|podcast|voicemail|wallet|fitness|journal|findmy|sharingd|contextstore", re.I)
NEEDED = re.compile(r"photo|asset(s)?d|tccd|springboard|backboard|testmanager|location|geod|storekit|accessibility|runningboard|"
                    r"frontboard|cfprefsd|containermanager|installd|lsd$|nsurlsession|mediaserver|logd|diagnosticd|launchservices", re.I)


def quiet(args) -> None:
    spawn = ["xcrun", "simctl", "spawn", args.udid, "launchctl"]
    begun = time.time()
    status, listed = run(spawn + ["list"], 120)
    jobs = [l.split("\t") for l in listed.splitlines() if l.count("\t") == 2]
    running = [(pid, label) for pid, _, label in jobs if pid.strip().isdigit()]
    say(f"JOBS status={status} seconds={time.time() - begun:.0f} listed={len(jobs)} running={len(running)}")
    noisy = [(p, l) for p, l in running if NOISY.search(l) and not (NEEDED.search(l) and not re.search("mobileasset", l))]
    ways = collections.Counter()
    for index, (pid, label) in enumerate(noisy):
        for way in (["bootout", f"system/{label}"], ["bootout", f"user/foreground/{label}"], ["remove", label]):
            code, out = run(spawn + way, 40)
            if index < 2:
                say(f"JOB_WAY {' '.join(way)[:80]} exit {code} {' '.join(out.split())[:120]}")
            if code == 0:
                ways[way[0] + " " + way[1].split("/")[0].replace(label, "")] += 1
                break
        else:
            ways["none"] += 1
    status, listed = run(spawn + ["list"], 120)
    left = [l.split("\t")[2] for l in listed.splitlines() if l.count("\t") == 2 and l.split("\t")[0].strip().isdigit()]
    still = [l for _, l in noisy if l in left]
    say(f"QUIET tried={len(noisy)} ways={dict(ways)} still_running={len(still)} seconds={time.time() - begun:.0f}")
    say("QUIET_LABELS " + " ".join(l for _, l in noisy)[:1500])
    if still:
        say("QUIET_STILL " + " ".join(still)[:800])


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--udid", required=True)
    parser.add_argument("--xctestrun", required=True)
    parser.add_argument("--only", required=True)
    parser.add_argument("--out", default="build")
    parser.add_argument("--order", default="today nostream lean today lean quiet lean today2 chaos chaos")
    args = parser.parse_args()
    import ui_tests as ui
    os.makedirs(args.out, exist_ok=True)
    ui.MTC_DYLIB = ui.mtc_dylib(args.udid)
    source = os.path.abspath(args.xctestrun)
    products = glob.glob(os.path.join(os.path.dirname(source), "Debug-iphonesimulator"))[0]
    lean = variant(source, "lean", film=False, checker=False, lines=False, reports=False)
    counts = collections.Counter()
    run(["xcrun", "simctl", "install", args.udid, os.path.join(products, "Albumist.app")], 180)
    for step in args.order.split():
        counts[step] += 1
        label = f"{step}{counts[step]}"
        try:
            if step == "quiet":
                quiet(args)
            elif step == "chaos":
                theirs = argparse.Namespace(**{**vars(args), "only": CHAOS_TESTS})
                one_pass(ui, theirs, label, chaotic(source, counts[step]), stream=True)
                console = ui.CONSOLES[-1] if ui.CONSOLES else ""
                for line in re.findall(r"A263_CHAOS .*", console if isinstance(console, str) else console.decode(errors="replace"))[-3:]:
                    say(line[5:])
            elif step == "profile":
                start_of_the_app(args, "today", ui.MTC_DYLIB, products, sampled=False)
                start_of_the_app(args, "today-sampled", ui.MTC_DYLIB, products, sampled=True)
                start_of_the_app(args, "without-checker", "", products, sampled=False)
                start_of_the_app(args, "plain", "", "", sampled=False)
                start_of_the_app(args, "plain-sampled", "", "", sampled=True)
            else:
                one_pass(ui, args, label, lean if step == "lean" else source, stream=step.startswith("today"))
        except Exception as error:  # noqa: BLE001 - a probe: the next step still says something
            say(f"ERROR {label} {type(error).__name__}: {str(error)[:300]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
