#!/usr/bin/env python3
"""A Mac we have is not given back (A186, Fuchs 23.12.2026, 04:30: "Wir müssen du mac Logik von Github durschauen").

Measured (1,005 requests since 1.12.2026, sortly-review/bau-strecke/mac-warten-2026-12-23.md): GitHub looks for a free Mac at
once, after 5 and after 10 minutes, and drops the job after 15. In run 51229408459 the UI build got its Mac at 03:13 UTC in
the third attempt, gave it back at 03:17, and both groups then waited in vain. So in a pull request's run with the small gate
(ui-groups.json "keep_mac": true; ui_evidence.py plan, output keep) two Macs are asked for at once (ui.yml, jobs mac-1 and
mac-2, one when a single group runs), and each does whatever is still to do: whoever comes first builds, then both test one
group after the other. One Mac is enough for everything. As long as a Mac is missing it is asked for again, between
GitHub's looks for the older requests (ROUNDS, `more`; A248, attempt 1 only); after that ui-requeue.yml restarts the run, as every other.

Never the same work twice: a Mac takes a piece of work by uploading the artifact ui-take-<work>-attempt-<n>. GitHub keeps an
artifact's name once per run and refuses the second upload, so exactly one Mac has it, also when both ask in the same second.

The result of a group is a job of its own as before, with its fingerprints in the name (ui.yml, job kept, on Linux): its step
"Run UI tests" prints what the Mac's tests printed and ends as they ended (`replay`), so ui_evidence.py reads a green, a red
or a red covered by .github/ui-report-only.json there like in any other group's job. A red stays red:
  - a group with a finished result is never tested again in this run, whatever is restarted (`ask`);
  - of two results the red one counts, also one that was cut off after a test had failed (`results`);
  - tests that began and left nothing here (the Mac was lost) are read from the Mac's own log, and without that log they
    are red, as for any group (`results`, LOST; ui_evidence.py, red_in_log).

A Mac with nothing left to test builds the app's unsigned archive (A221 c, E30-170; `archive`, unsigned_archive.py), so that a
build needs no second Mac: Linux signs and uploads it (testflight.yml, release-linux). No verdict waits for it: the job that reads
the results asks for no Mac, it waits by itself until every group has left one or no Mac can bring one any more (`settled`), and
is red when one is missing, so that "Re-run failed jobs" and ui-requeue.yml start it again with the Macs.

  mac_keep.py ask build|1|2      on the Mac: outputs go (whether there is work to take: the build, or a first or second
                                 group) and that group (group, entry)
  mac_keep.py left               on the Mac, at its end: red when a group is open that nobody could take
  mac_keep.py more               on Linux: waits until its job's time in ROUNDS; outputs first and second: true for a Mac to ask for again
  mac_keep.py products           on the Mac: waits for the build of the other Mac
  mac_keep.py sim [--early]      on the Mac: a fresh simulator for the group in $ENTRY; --early only starts it
  mac_keep.py archive            on the Mac, at its end: outputs go (whether it builds the archive), app and commit
  mac_keep.py settled            on Linux: waits until the groups have left their results
  mac_keep.py results DIR        on Linux: outputs matrix and count, the plan's entries whose tests ran; red when a group of the
                                 plan has no finished result
  mac_keep.py replay GROUP --artifact NAME   on Linux: the step "Run UI tests"

Environment: GH_TOKEN, GITHUB_REPOSITORY, GITHUB_RUN_ID, GITHUB_RUN_ATTEMPT, GITHUB_JOB, PLAN_MATRIX, GITHUB_OUTPUT.
"""
import argparse
import datetime
import json
import os
import re
import shutil
import subprocess
import sys
import time
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ui_evidence  # noqa: E402
import wait_build  # noqa: E402

# ui.yml's jobs that hold a Mac, by id, and their names as the API lists them (test_mac_keep.py checks them).
MACS = {f"mac-{n}{job}": f"UI Mac {n}{words}" for job, words in (
    ("", ""), ("-again", " (asked for once more)"), ("-third", " (asked for a third time)"), ("-fourth", " (asked for a fourth time)"))
    for n in (1, 2)}
FIRST_ASKED = ("mac-1", "mac-2")
TAKE, RESULT, NO_RESULT, STOPPED = "ui-take-", "ui-result-", "ui-noresult-", "ui-stopped-"
PRODUCTS = "ui-products"
BUILD_STEP = "Build for testing"  # ui.yml, on every Mac: left out on one that did not take the build
RUN_STEP = "Run UI tests"  # on the Mac with the place behind it: "Run UI tests (1)"
OUT, STATUS, INFRA = "ui-tests-out.txt", "ui-status", "no-test-result"  # the last: ui_tests.py, with the exit code below
NO_TEST_RESULT = 75  # ui_tests.py: every pass failed on the simulator or XCTest alone
LOST = "lost-"  # with the id of the Mac's job behind it
LOST_LOG = "lost.log"
# The attempt and the Mac a result comes from: two Macs with a result of one group never overwrite each other's.
ATTEMPT = r"-attempt-(\d+)(?:-by-[a-z0-9-]+)?"
BEGINS = "MAC_KEEP begins "  # with the group behind it: the first line of its tests in the Mac's log (ui.yml)
# The build has 30 min (ui.yml); the taker's upload and its XcodeGen come on top.
PRODUCTS_LIMIT, PRODUCTS_POLL = 40 * 60, 20
TAKEN_GRACE = 2 * 60  # how long nobody may have the build before the wait fails
# ui.yml's jobs that ask again, by id: (seconds after the first request, name). GitHub looks for a request at once, after 5 and
# after 10 min and gives up at 15. So every round looks when no other one does (mac_waits.py, A248); while one of these jobs
# runs, another request may still come.
ROUNDS = {"mac-more": (150, "UI Macs (asked for once more after 2.5 minutes)"),
          "mac-more-third": (630, "UI Macs (asked for a third time after 10.5 minutes)"),
          "mac-more-fourth": (780, "UI Macs (asked for a fourth time after 13 minutes)")}
# `settled`: a look at the artifacts is one call, so is one at the jobs; the token's calls of an hour are shared (wait_build.py).
# IDLE: a job that begins after another one is listed some seconds after that one ended. The limit stays below its job's.
SETTLED_POLL, SETTLED_JOBS_EVERY, SETTLED_IDLE, SETTLED_LIMIT = 30, 4, 60, 345 * 60
TAKES_ARCHIVE = "Take the archive"  # ui.yml's step after which a Mac tests nothing more (A221 c)
SIM = "sim.json"  # the simulator this Mac has: {"udid", "key", "used"}


def entries() -> list[dict]:
    """The groups of this run, the plan's matrix entries."""
    return [e for e in json.loads(os.environ["PLAN_MATRIX"])["include"] if e["group"] != "none"]


def attempt() -> int:
    return int(os.environ.get("GITHUB_RUN_ATTEMPT") or 1)


def output(**values) -> None:
    lines = "".join(f"{key}={value}\n" for key, value in values.items())
    print(lines, end="")
    with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as f:
        f.write(lines)


def base(job: dict) -> str:
    return (job.get("name") or "").rsplit(" / ", 1)[-1]


def asked_again(jobs: list[dict]) -> bool:
    """For requeue_no_runner.py: whether these jobs of one attempt hold a later request (all of them together count as one start)."""
    later = [name for job, name in MACS.items() if job not in FIRST_ASKED]
    return any(base(j) in later and j.get("conclusion") != "skipped" for j in jobs)


def artifacts(get=None) -> set[str]:
    """The names of this run's artifacts, of every attempt."""
    get = get or read
    names, page = set(), 1
    while True:
        answer = get(f"actions/runs/{os.environ['GITHUB_RUN_ID']}/artifacts?per_page=100&page={page}")
        names |= {a["name"] for a in answer["artifacts"] if not a.get("expired")}
        if page * 100 >= answer["total_count"]:
            return names
        page += 1


def read(path):
    request = urllib.request.Request(
        f"{os.environ.get('GITHUB_API_URL', 'https://api.github.com')}/repos/{os.environ['GITHUB_REPOSITORY']}/{path}",
        headers={"Accept": "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28",
                 "Authorization": f"Bearer {os.environ['GH_TOKEN']}"})
    with urllib.request.urlopen(request, timeout=wait_build.READ_TIMEOUT) as answer:
        return json.load(answer)


def again(ask_github, tries: int = 5, pause: float = 15, sleep=time.sleep):
    """`ask_github()`, repeated while GitHub does not answer; the last error goes to the caller."""
    for n in range(1, tries + 1):
        try:
            return ask_github()
        except Exception as error:  # noqa: BLE001
            print(f"MAC_KEEP read {n} of {tries} failed: {error}", flush=True)
            if n == tries:
                raise
            sleep(pause)


def finished(names: set[str], group: str) -> bool:
    """Whether the group has a finished result, green or red, in any attempt: it is never tested again in this run."""
    return any(re.fullmatch(re.escape(RESULT + group) + ATTEMPT, n) for n in names)


def open_groups(names: set[str], number: int) -> list[dict]:
    """The plan's entries nobody has finished or taken in this attempt, the longest first: so the Mac that comes first does
    the long one, and one that comes later still finds the short one."""
    return sorted((e for e in entries() if not finished(names, e["group"])
                   and f"{TAKE}{e['group']}-attempt-{number}" not in names), key=lambda e: -float(e.get("budget_min") or 0))


def ask(what: str, names: set[str]) -> dict:
    """The outputs of `ask`: whether there is work to take, and which."""
    left = open_groups(names, attempt())
    if not left:
        return {"go": "false"}
    if what == "build":  # the products of an earlier attempt are this commit's: one run, one commit
        return {"go": "false" if names & {PRODUCTS, f"{TAKE}build-attempt-{attempt()}"} else "true"}
    return {"go": "true", "group": left[0]["group"], "entry": json.dumps(left[0], separators=(",", ":"))}


def took_archive(job: dict) -> bool:
    return any(step.get("name") == TAKES_ARCHIVE and step.get("conclusion") == "success" for step in job.get("steps") or [])


def can_resume_archive(jobs: list[dict]) -> bool:
    """Only the last active Mac can inherit a marker. Its previous owner must have ended, even across attempts."""
    macs = [j for j in jobs if base(j) in MACS.values()]
    active = [j for j in macs if j.get("status") not in ("completed", "queued", "waiting")]
    if len(active) != 1 or base(active[0]) != MACS[os.environ["GITHUB_JOB"]]:
        return False
    if active[0].get("status") != "in_progress" or active[0].get("run_attempt") != attempt():
        return False
    return any(j.get("status") == "completed" and took_archive(j) for j in macs)


def archive(names: set[str], jobs, there) -> dict:
    """The outputs of `archive`: whether this Mac builds the app's archive now. Not while a group is open, when one has ended
    without a result (the run is restarted: nothing may hold it), when another Mac of this run has the archive, or when there is one
    of this app already. `jobs`: all attempts of this run; `there`: whether an artifact of that name is kept (archive_source.py)."""
    import archive_source  # it reads this module

    key = archive_source.key()
    commit = subprocess.run(["git", "rev-parse", "HEAD"], stdout=subprocess.PIPE, text=True, check=True).stdout.strip()
    missing = [e["group"] for e in entries() if not finished(names, e["group"])]
    others = [j for j in jobs() if base(j) in MACS.values() and base(j) != MACS[os.environ["GITHUB_JOB"]]] if missing else []
    if open_groups(names, attempt()):
        why = "a group is still open"
    elif missing and not any(j.get("status") == "in_progress" for j in others):
        why = f"no result of {' '.join(missing)}"
    elif archive_source.ARCHIVE + key in names:
        why = "another Mac of this run has it"
    elif archive_source.BEGUN + key in names and (missing or not can_resume_archive(jobs())):
        why = "another Mac of this run has it"
    elif there(archive_source.ARCHIVE + key):
        why = "there is one of this app"
    elif archive_source.BEGUN + key in names:
        return {"go": "true", "key": key, "commit": commit, "resume": "true"}
    else:
        return {"go": "true", "key": key, "commit": commit}
    print(f"MAC_KEEP no archive here: {why}", flush=True)
    return {"go": "false"}


def left_a_result(names: set[str], group: str) -> bool:
    """Whether nobody brings another result of the group in this attempt: it is finished, or its tests ended without one."""
    return finished(names, group) or any(
        n.startswith(f"{kind}{group}-attempt-{attempt()}-by-") for n in names for kind in (NO_RESULT, STOPPED))


def still_tests(job: dict) -> bool:
    """Whether a Mac, or the job that asks for one, can still bring a result: not once it has begun with the archive, its last work."""
    return job.get("status") != "completed" and not took_archive(job)


def settled(read_names, read_jobs, sleep=time.sleep, clock=time.monotonic) -> str:
    """Waits until every group of the plan has left its result, or no Mac of this attempt can bring one any more; returns why it
    went. An answer that does not come is asked for again: only the limit ends that wait."""
    start, idle, looks = clock(), None, 0
    while True:
        waited = clock() - start
        try:
            names = read_names()
            waits = [e["group"] for e in entries() if not left_a_result(names, e["group"])]
            if not waits:
                return f"every group has left its result after {waited / 60:.0f} min"
            if idle is not None or looks % SETTLED_JOBS_EVERY == 0:
                listed = [j for j in read_jobs() if base(j) in (*MACS.values(), *(name for _, name in ROUNDS.values()))]
                if not listed or any(map(still_tests, listed)):
                    idle = None
                elif idle is None:
                    idle = waited
                elif waited - idle >= SETTLED_IDLE:
                    return f"no Mac is left for {' '.join(waits)} after {waited / 60:.0f} min"
            looks += 1
        except Exception as error:  # noqa: BLE001
            print(f"MAC_KEEP unreadable ({error})", flush=True)
        if waited >= SETTLED_LIMIT:
            return f"time limit after {waited / 60:.0f} min"
        sleep(SETTLED_POLL)


def missing_results(folder: str) -> list[str]:
    """The groups of the plan without a finished result among the artifacts in `folder`."""
    names = set(os.listdir(folder)) if os.path.isdir(folder) else set()
    return [e["group"] for e in entries() if not finished(names, e["group"])]


def left_open(names: set[str]) -> int:
    """After a Mac's second place: every group is finished or somebody has taken it, else GitHub's artifact service refused
    the taking. Then this Mac is red, so that "Re-run failed jobs" asks for it again."""
    left = [e["group"] for e in open_groups(names, attempt())]
    if left:
        print(f"::error title=UI Mac::nobody could take {' '.join(left)} (the artifact service refused it): no test ran; "
              "\"Re-run failed jobs\" is allowed")
    return 1 if left else 0


def has_come(job: dict) -> bool:
    """Whether this request got its Mac. One GitHub gave up after 15 min has ended too, but without a runner."""
    return job.get("status") == "in_progress" or job.get("status") == "completed" and bool(job.get("runner_id"))


def more(read_jobs, job: str, sleep=time.sleep, now=time.time) -> dict:
    """The outputs of `more` for the round `job`: which Macs to ask for once more, as many as have not come, whatever request
    brought the others. Its time counts from the first request, so a round that waited for Linux itself loses nothing."""
    after, _ = ROUNDS[job]
    asked = next((j.get("created_at") for j in read_jobs() if base(j) == MACS["mac-1"]), None)
    waits = after - (now() - datetime.datetime.fromisoformat(asked.replace("Z", "+00:00")).timestamp()) if asked else after
    sleep(min(after, max(0, waits)))
    jobs = [j for j in read_jobs() if base(j) in MACS.values() and j.get("conclusion") != "skipped"]
    came = {base(j) for j in jobs if has_come(j)}
    asked_for = [n for n in FIRST_ASKED if any(base(j) == MACS[n] for j in jobs)]  # one group: only the first
    without = [n for n in asked_for if not any(name.startswith(MACS[n]) for name in came)]
    again_for = without[:max(0, len(asked_for) - len(came))]
    print(f"MAC_KEEP {after} s after the first request: {len(came)} of {len(asked_for)} Macs there, "
          f"asks again for {' and '.join(MACS[n] for n in again_for) or 'none'}", flush=True)
    return {key: "true" if n in again_for else "false" for n, key in zip(FIRST_ASKED, ("first", "second"))}


def may_build(job: dict) -> bool:
    """Whether this Mac can still bring the products: it works, and its build was neither left out (another Mac took it) nor red.
    Two Macs that waited took each other for the one that builds, for 40 minutes after a red build (second check of A248)."""
    return job.get("status") == "in_progress" and not any(
        step.get("name") == BUILD_STEP and step.get("conclusion") not in (None, "success") for step in job.get("steps") or [])


def products(read_names, read_jobs, limit=PRODUCTS_LIMIT, sleep=time.sleep, clock=time.monotonic) -> tuple[int, str]:
    """Waits for the build products: (exit status, line). Red once the Mac that took the build has ended without them, or
    nobody has it."""
    start, untaken = clock(), None
    while True:
        waited = clock() - start
        try:
            names = read_names()
            if PRODUCTS in names:
                return 0, f"UI_BUILD_WAIT products there after {waited:.0f} s"
            if f"{TAKE}build-attempt-{attempt()}" not in names:
                untaken = waited if untaken is None else untaken
                if waited - untaken >= TAKEN_GRACE:
                    return 1, "UI_BUILD_WAIT red: nobody has the build (the artifact service refused?)"
            else:
                untaken = None
                others = [j for j in read_jobs() if base(j) in MACS.values() and base(j) != MACS[os.environ["GITHUB_JOB"]]]
                if not any(map(may_build, others)) and PRODUCTS not in read_names():
                    return 1, "UI_BUILD_WAIT red: the Mac that took the build has ended, or its build is red, without its products"
        except Exception as error:  # noqa: BLE001 - read again until the limit, then fail closed
            print(f"UI_BUILD_WAIT unreadable ({error})", flush=True)
        if waited >= limit:
            return 1, f"UI_BUILD_WAIT red: no products after {limit // 60} min"
        sleep(PRODUCTS_POLL)


# ---------------------------------------------------------------------------------------------
# The simulator


def ui_tests(*args) -> list[str]:
    return [sys.executable, os.path.join(os.path.dirname(os.path.abspath(__file__)), "ui_tests.py"), *args]


def sim(early: bool, run=subprocess.run, start=subprocess.Popen, sleep=time.sleep) -> int:
    """A simulator as on a fresh Mac for the group in $ENTRY: the one started early if it fits and no test ran on it, else
    erased and booted anew (as ui_tests.py reset does for a repeat)."""
    entry = json.loads(os.environ["ENTRY"])
    key = [entry.get("device") or "pro", entry.get("reduce_motion") in (True, "true")]
    have = None
    if os.path.exists(SIM):
        with open(SIM, encoding="utf-8") as f:
            have = json.load(f)
    if have and have["used"]:
        shutil.rmtree("build", ignore_errors=True)  # the first group's files, kept as its artifacts by now: never the next one's
    if not have or have["used"] or have["key"] != key:
        done = run(ui_tests("pick", "--device", key[0]), stdout=subprocess.PIPE, text=True, check=False)
        udid = done.stdout.strip()
        if done.returncode != 0 or not udid:
            print("::error::no simulator")
            return 1
        if have:
            print("MAC_KEEP simulator erased for the next group", flush=True)
            run(["xcrun", "simctl", "shutdown", "all"], check=False, timeout=180)
            if run(["xcrun", "simctl", "erase", udid], check=False, timeout=300).returncode != 0:
                print("::error::the simulator could not be erased for the next group")
                return 1
        for path in ("sim-ready", "sim-boot.log"):
            if os.path.exists(path):
                os.remove(path)
        flags = ["--reduce-motion"] if key[1] else []
        with open("sim-boot.log", "w", encoding="utf-8") as log:
            start(ui_tests("boot", "--udid", udid, *flags, "--ready-file", "sim-ready"), stdout=log, stderr=log,
                  start_new_session=True)
        have = {"udid": udid, "key": key, "used": False}
    have["used"] = not early
    with open(SIM, "w", encoding="utf-8") as f:
        json.dump(have, f)
    if early:
        return 0
    for _ in range(380):  # as in ui.yml's step "Wait for the simulator"
        if os.path.exists("sim-ready") and os.path.getsize("sim-ready"):
            break
        sleep(5)
    if os.path.exists("sim-boot.log"):
        with open("sim-boot.log", encoding="utf-8", errors="replace") as f:
            print(f.read(), flush=True)
    ready = ""
    if os.path.exists("sim-ready"):
        with open("sim-ready", encoding="utf-8") as f:
            ready = f.read().strip()
    if ready != "ok":
        print("::error::simulator did not boot")
        return 1
    output(udid=have["udid"])
    return 0


# ---------------------------------------------------------------------------------------------
# On Linux


def text_of(folder: str, name: str) -> str:
    try:
        with open(os.path.join(folder, name), encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return ""


def jobs_of(number: int, get=read) -> list[dict]:
    """The jobs of attempt `number` of this run; ValueError when they do not fit on one page (the run has some twenty)."""
    answer = get(f"actions/runs/{os.environ['GITHUB_RUN_ID']}/attempts/{number}/jobs?per_page=100")
    if len(answer["jobs"]) < answer["total_count"]:
        raise ValueError(f"{answer['total_count']} jobs")
    return answer["jobs"]


def began_on(jobs: list[dict], taker: str) -> dict | None:
    """The Mac's job on which the tests of the group that `taker` ("<job id> <place>") took began, None when
    they did not."""
    job_id, _, place = taker.strip().partition(" ")
    for job in jobs:
        if base(job) == MACS.get(job_id) and any(
                s.get("name") == f"{RUN_STEP} ({place})" and s.get("started_at") and s.get("conclusion") != "skipped"
                for s in job.get("steps") or []):
            return job
    return None


def results(folder: str, jobs, logs) -> list[dict]:
    """The plan's entries whose tests ran in this run, each with "artifact": the folder of its result in `folder` (every
    artifact of the run in a folder of its name), or LOST and the Mac's job. A red comes first (finished, or cut off after
    a test had failed), then a finished green, then what the newest attempt left. Not listed: a group no Mac came to, or
    whose Mac ended before its tests. Read only for a group that left nothing: `jobs` (attempt -> its jobs) and `logs` (job
    id -> its log, None without one)."""
    names, found = sorted(os.listdir(folder)) if os.path.isdir(folder) else [], []
    for entry in entries():
        left = {}  # attempt -> [(kind, name)]
        for name in names:
            for kind in (TAKE, RESULT, NO_RESULT, STOPPED):
                number = re.fullmatch(re.escape(kind + entry["group"]) + ATTEMPT, name)
                if number:
                    left.setdefault(int(number[1]), []).append((kind, name))
        reds, greens, rest = [], [], []
        for number in sorted(left):
            here = [(kind, name) for kind, name in left[number] if kind != TAKE]
            for kind, name in here:
                path = os.path.join(folder, name)
                if kind == RESULT:
                    (greens if text_of(path, STATUS).strip() == "0" else reds).append(name)
                else:
                    red = kind == STOPPED and ui_evidence.red_in_log(text_of(path, OUT), entry["group"])
                    (reds if red else rest).append(name)
            if not here:
                taker = text_of(os.path.join(folder, left[number][0][1]), "take.txt")
                job = began_on(jobs(number), taker)
                if job:
                    # A log that ended lately may still come (late_log), as for any group's job.
                    text = lost_text(entry["group"], ui_evidence.late_log(logs, job))
                    red = not approved(job["id"]) if text is None else ui_evidence.red_in_log(text, entry["group"])
                    (reds if red else rest).append(f"{LOST}{job['id']}")
        if len(reds + greens) > 1:
            print(f"::error title=UI {entry['group']}::more than one result in this run ({', '.join(reds + greens)}): a red one counts")
        chosen = (reds or greens or rest)[-1:]
        if chosen:
            found.append(dict(entry, artifact=chosen[0]))
        print(f"UI_MAC_RESULT {entry['group']}: {chosen[0] if chosen else 'none (no Mac came, or it ended before the tests)'}")
    return found


def approved(job_id) -> bool:
    """Whether the owner approved that this job without a log counts as no result (.github/ui-evidence-unreadable.json)."""
    return int(job_id) in ui_evidence.approved_unreadable()


def lost_text(group: str, log: str | None) -> str | None:
    """What the Mac's own log says of the group's tests: None without a log, "" when it ends before they began."""
    if not (log or "").strip():
        return None
    begin = max((m.end() for m in re.finditer(rf"^.*{re.escape(BEGINS + group)}\s*$", log, re.M)), default=len(log))
    return re.sub(r"(?m)^\ufeff?\d{4}-\d\d-\d\dT[\d:.]+Z ", "", log[begin:].lstrip("\n"))


def fetch_lost(artifact: str, folder: str = "build", logs=None) -> int:
    """The log of a lost Mac, for replay. A step before "Run UI tests": when GitHub does not answer, this step is red and the
    tests' step does not run, so the result stays open (ui_evidence.unsettled) until "Re-run failed jobs" has read it."""
    log = again(lambda: (logs or ui_evidence.log_reader(ui_evidence.api))(artifact[len(LOST):]))
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, LOST_LOG), "w", encoding="utf-8") as f:
        f.write(log or "")
    return 0


def replay(group: str, artifact: str, folder: str = "build") -> int:
    """The step "Run UI tests" on Linux: prints the Mac's output and ends as its tests did."""
    if artifact.startswith(LOST):
        job_id = artifact[len(LOST):]
        with open(os.path.join(folder, LOST_LOG), encoding="utf-8") as f:
            text = lost_text(group, f.read())
        status = ""
        print("::warning title=UI group lost::the Mac was lost while these tests ran; what its log says of them follows")
        if text is None and approved(job_id):
            text = f"no log of job {job_id}, approved as no result (.github/ui-evidence-unreadable.json)"
        elif text is None:
            # ui_evidence.py knows this line (MAC_LOG_GONE): an approval for the Mac's job lifts this red later too.
            text = (f"no log of these tests: that counts as red until the app or the test changes (A51)\nUI_RESULT {group} fail\n"
                    f"MAC_LOG_GONE job {job_id}")
    else:
        text, status = text_of(folder, OUT), text_of(folder, STATUS).strip()
    sys.stdout.write(text if text.endswith("\n") else text + "\n")
    verdict = [v for g, v in re.findall(r"^UI_RESULT (\S+) (\S+)\s*$", text, re.M) if g == group][-1:]
    if status == str(NO_TEST_RESULT) and os.path.exists(os.path.join(folder, INFRA)):
        return 0  # the step after this one fails the job by that file, as in the jobs of the groups (ui.yml)
    if status == "0" and verdict == ["pass"]:
        return 0
    if artifact.startswith(RESULT) and verdict != ["fail"] and (not status or status == "0"):
        # Finished, but not as a green: the step's time limit (as for a group's own job, a hang), or a green nobody wrote.
        print(f"::error title=UI {group}::ended with {status or 'no status'} and without its UI_RESULT line")
        print(f"UI_RESULT {group} fail")
    print(f"MAC_KEEP the tests on the Mac ended with {status or 'no status: cut off'}", flush=True)
    return int(status) if status.isdigit() and 0 < int(status) < 256 else 1


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("ask").add_argument("what", choices=["build", "1", "2"])
    sub.add_parser("left")
    sub.add_parser("more")
    sub.add_parser("products")
    sub.add_parser("sim").add_argument("--early", action="store_true")
    sub.add_parser("archive")
    sub.add_parser("settled")
    sub.add_parser("results").add_argument("folder")
    sub.add_parser("fetch-lost").add_argument("--artifact", required=True)
    r = sub.add_parser("replay")
    r.add_argument("group")
    r.add_argument("--artifact", required=True)
    args = parser.parse_args(argv)
    if args.command == "ask":
        out = ask(args.what, again(artifacts))
        with open("take.txt", "w", encoding="utf-8") as f:  # who has it, for `results`
            f.write(f"{os.environ['GITHUB_JOB']} {args.what}\n")
        output(**out)
        return 0
    if args.command == "left":
        return left_open(again(artifacts))
    if args.command == "more":
        output(**more(lambda: again(wait_build.attempt_jobs), os.environ["GITHUB_JOB"]))
        return 0
    if args.command == "products":
        status, line = products(artifacts, wait_build.attempt_jobs)
        print(line)
        if status:
            print(f"::error title=UI build::{line}: no test ran here; the Mac that built says why.")
        return status
    if args.command == "sim":
        return sim(args.early)
    if args.command == "archive":
        import archive_source  # it reads this module

        output(**archive(again(artifacts), lambda: ui_evidence.job_list(ui_evidence.api, {"id": os.environ["GITHUB_RUN_ID"]}),
                         lambda name: archive_source.kept(name, lambda path: again(lambda: read(path)))))
        return 0
    if args.command == "settled":
        print(f"MAC_KEEP {settled(artifacts, wait_build.attempt_jobs)}")
        return 0
    if args.command == "results":
        found = results(args.folder, lambda number: again(lambda: jobs_of(number)), ui_evidence.log_reader(ui_evidence.api))
        output(count=len(found), matrix=json.dumps({"include": found or [{"group": "none"}]}, separators=(",", ":")))
        if missing := missing_results(args.folder):
            print(f"::error title=UI Macs::no finished result of {' '.join(missing)}; \"Re-run failed jobs\" is allowed when no test of it was red")
        return 1 if missing else 0
    if args.command == "fetch-lost":
        return fetch_lost(args.artifact)
    return replay(args.group, args.artifact)


if __name__ == "__main__":
    sys.exit(main())
