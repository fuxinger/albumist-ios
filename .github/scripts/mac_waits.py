#!/usr/bin/env python3
"""How GitHub hands out its free Macs, measured on our own requests, and what a plan for the Macs of a run would have
gained: a replay of recorded times, without asking for a single Mac (A186, A187; Fuchs 23.12.2026, 04:30: "Wir müssen du
mac Logik von Github durschauen", 04:45: "Dan kann man einen Test drauf bauen. Natürlich nur mit den Ergebnissen").

What the requests since 13.11.2026 show (docs/TESTFLIGHT.md, "Wie GitHub die Macs vergibt"): GitHub looks for a Mac at
once, 5 and 10 minutes after the request (TRIES) and cancels the job at 15 (GIVE_UP). Nothing keeps a place between
those looks, and a later request often gets a Mac before an older one.

  mac_waits.py replay [recording]      the plans (PLANS) replayed at the starts of real runs, as a table
  mac_waits.py best [recording]        every plan that asks GitHub for no more than today, the fastest first; * = the best (`lean`)
  mac_waits.py day [days back]         one line a day for the morning report: at once, never, wait, tries until it worked
  mac_waits.py record <from> <to> <file> [recording]   reads the runs of those days, adds them to a recording (JSON, `load`)
                                       and learns the model anew

`day` and `record` only read (gh api, GH_TOKEN). Nothing here starts, cancels or repeats a run, and no workflow uses the
result: it is a report and the ground for a decision, never a gate.

The model (`Weather`): Macs come in phases, as weather does. A hidden phase holds for hours (plenty: every look finds a Mac;
tight; scarce: one look in four), and in each phase a look finds a Mac with a chance of its own, a lower one while we hold
three Macs or more ourselves. The chances and how long the phases last are learned from every recorded look (`learn`,
Baum-Welch on whole minutes); hour, weekday and month need no number of their own, the looks around a minute tell its phase.
A plan is replayed under phases drawn from what the recording leaves possible (`Weather.draw`), the same ones for every plan.
A first model without phases took a look after a miss for as good as a fresh one (45 % instead of the real 24 %) and made
every plan look better than it is. test_mac_waits.py checks this one against the real waits it did not see.
"""
from __future__ import annotations

import concurrent.futures
import json
import math
import os
import random
import subprocess
import sys
import time
from collections import Counter, defaultdict
from dataclasses import dataclass, replace
from datetime import date, datetime, timedelta
from zoneinfo import ZoneInfo

BERLIN = ZoneInfo("Europe/Berlin")
RECORDING = os.path.join(os.path.dirname(os.path.abspath(__file__)), "tests", "fixtures", "mac_waits.json")
LABEL = "xcode-27"
WORKFLOWS = ("ui.yml", "ci.yml", "ui-stress.yml", "mac-proof.yml", "testflight.yml")
OWN_MACS = 5  # GitHub's limit for Macs at once in a free account: a wait while we hold them all is our own
TRIES = (0, 5, 10)  # minutes after the request at which GitHub looks for a Mac
GIVE_UP = 15  # it cancels the job then ("The job was not acquired by Runner of type hosted ...")
MANY = 3  # from this many Macs of our own on, a look is counted apart
SCARCE = 0.75  # a day on which fewer looks at once than this found a Mac is a scarce one
SEED = 23122026
MAX_WAIT = 600

# Minutes on a Mac of the small gate's parts (A184), whole jobs with setup and simulator, and the time from GitHub's
# cancel to the next request: a group at once (ui_replace.py), the build only after its run ended (requeue_no_runner.py).
BUILD, FLOW_FULL, UNDO = 3.7, 28.0, 15.6
AGAIN_GROUP, AGAIN_BUILD = 0.5, 3.0
SPREAD = 0.13  # of these minutes from run to run: eight of ten lie within 17 % (UI build and flow-full, 10.-22.12.2026)
FILM = "Film recording"  # the film's own job (mac-proof.yml), counted apart: Fuchs 23.12.2026, 04:57


@dataclass(frozen=True)
class Request:
    """One request for a Mac: the minute it was made (since 1970), the minutes it waited, whether it got one, how many Macs
    we held then and whether an older request of ours was still waiting."""
    at: float
    wait: float
    got: bool
    run: int
    held: int = 0
    beside: bool = False


# ---------------------------------------------------------------------------------------------
# From GitHub's jobs to requests


def minute(text: str) -> float:
    return datetime.fromisoformat(text.replace("Z", "+00:00")).timestamp() / 60


def requests(jobs: list[tuple[int, dict]]) -> list[tuple[Request, str]]:
    """The requests for a Mac in `jobs` ((run id, job of the API) of every attempt) with the job's name. A job that a
    re-run carried over is listed again with its old start: counted once. A job that ended without a Mac before
    GIVE_UP was stopped by us (a newer push), which says nothing about GitHub: left out, as is a wait during which we
    held OWN_MACS ourselves."""
    seen, rows, held = set(), [], []
    for run, job in jobs:
        if LABEL not in (job.get("labels") or []):
            continue
        made = minute(job["created_at"])
        if job.get("runner_name"):
            start = minute(job["started_at"])
            key = (job["name"], job["started_at"], job["runner_name"])
            if key in seen or start < made - 0.02:
                continue
            seen.add(key)
            held.append((start, minute(job["completed_at"]) if job.get("completed_at") else float("inf")))
            rows.append((Request(made, max(0.0, start - made), True, run), job["name"]))
        elif job.get("conclusion") == "cancelled" and job.get("completed_at"):
            wait = minute(job["completed_at"]) - made
            if GIVE_UP - 1 <= wait <= GIVE_UP + 2:
                rows.append((Request(made, wait, False, run), job["name"]))
    waits = sorted((r.at, r.at + r.wait) for r, _ in rows)
    return [(replace(r, held=holding(r.at, held), beside=holding(r.at, waits) > 0), name) for r, name in rows if not all_held(r, held)]


def holding(t: float, held: list[tuple[float, float]]) -> int:
    return sum(1 for s, e in held if s < t - 0.05 and e > t + 0.05)


def all_held(request: Request, held: list[tuple[float, float]]) -> bool:
    """Whether we held OWN_MACS at some moment of the wait. Only a start can raise the number held."""
    end = request.at + request.wait
    looks = [request.at] + [s for s, _ in held if request.at < s < end]
    return any(sum(1 for s, e in held if s <= t < e) >= OWN_MACS for t in looks)


# ---------------------------------------------------------------------------------------------
# The phases


FIRST, LATER, BESIDE, KINDS = 0, 1, 2, 6


@dataclass(frozen=True)
class Look:
    """One look of GitHub: its minute, whether it found a Mac, its kind (FIRST of a request, LATER, or first BESIDE an older
    request of ours that still waits; three more while we held MANY Macs), the run."""
    at: float
    found: bool
    kind: int
    run: int


def kind(waited: float, held: int = 0, beside: bool = False) -> int:
    return (LATER if waited >= 1 else BESIDE if beside else FIRST) + (KINDS // 2 if held >= MANY else 0)


def observations(rows: list[Request]) -> list[Look]:
    """Every look GitHub took for these requests."""
    seen = []
    for r in rows:
        for after in TRIES:
            if r.got and r.wait < after + 1:
                break
            seen.append(Look(r.at + after, False, kind(after, r.held, r.beside), r.run))
        if r.got:
            seen.append(Look(r.at + r.wait, True, kind(r.wait, r.held, r.beside), r.run))
    return sorted(seen, key=lambda x: x.at)


def day_of(t: float) -> date:
    return datetime.fromtimestamp(t * 60, BERLIN).date()


@dataclass(frozen=True)
class Phases:
    """stay[a][b]: the chance that phase a is followed by phase b a minute later. find[a][kind]: the chance that a look of
    this kind finds a Mac in phase a."""
    stay: list[list[float]]
    find: list[list[float]]


START = Phases([[0.995 if a == b else 0.0025 for b in range(3)] for a in range(3)], [[p] * KINDS for p in (0.98, 0.6, 0.1)])


class Weather:
    """The phases behind the recorded looks."""

    def __init__(self, looks: list[Look], phases: Phases):
        if not looks:
            raise ValueError("no request with a result: nothing to learn from")
        self.looks, self.phases = looks, phases
        self.zero = int(looks[0].at)
        self.length = int(looks[-1].at) - self.zero + 1
        self.found: list[list[int] | None] = [None] * self.length  # of a minute: [misses, finds] of each kind of look
        for look in looks:
            self.add(self.found, look, 1)
        self.known: dict[int, list[list[int]]] = {}
        self.filtered: list[list[float]] | None = None

    def add(self, found, look: Look, sign: int) -> None:
        i = int(look.at) - self.zero
        if found[i] is None:
            found[i] = [0] * (2 * KINDS)
        found[i][2 * look.kind + look.found] += sign

    def fits(self, counts: list[int]) -> list[float]:
        fit = [1.0] * len(self.phases.find)
        for n, times in enumerate(counts):
            if times:
                fit = [x * (f[n // 2] if n % 2 else 1 - f[n // 2]) ** times for x, f in zip(fit, self.phases.find)]
        return fit

    def forward(self, found, first: int = 0, last: int | None = None) -> tuple[list[list[float]], float]:
        """(for each minute the chance of each phase after all looks up to it, the log of the chance of the looks)."""
        stay, kinds = self.phases.stay, range(len(self.phases.find))
        now, all_now, log = [1 / len(kinds)] * len(kinds), [], 0.0
        for i in range(first, self.length if last is None else last):
            if all_now:
                now = [sum(now[a] * stay[a][b] for a in kinds) for b in kinds]
            counts = found[i]
            if counts:
                now = [x * f for x, f in zip(now, self.fits(counts))]
                total = sum(now)
                log += math.log(total)
                now = [x / total for x in now]
            all_now.append(now)
        return all_now, log

    def chance_of(self, events: list[Look], without: int) -> float:
        """The chance of `events`, which nobody saw, from all looks but those of the run `without` within ten hours."""
        middle = int(events[0].at) - self.zero
        first, last = max(0, middle - 600), min(self.length, middle + 600)
        found = {i: list(c) if (c := self.found[i]) else None for i in range(first, last)}
        for look in self.looks:
            if look.run == without and first <= int(look.at) - self.zero < last:
                self.add(found, look, -1)
        _, before = self.forward(found, first, last)
        for look in events:
            if int(look.at) - self.zero < last:
                self.add(found, look, 1)
        return math.exp(self.forward(found, first, last)[1] - before)

    def draw(self, number: int, seed: int) -> list[int]:
        """The phase of every minute, drawn from all the recording leaves possible (forward filter, backward draw)."""
        key = number * 1_000_003 + seed
        if key not in self.known:
            if self.filtered is None:
                self.filtered = self.forward(self.found)[0]
            rng, stay = random.Random(key), self.phases.stay
            kinds = range(len(self.phases.find))
            phase = rng.choices(kinds, self.filtered[-1])[0]
            drawn = [phase]
            for i in range(self.length - 2, -1, -1):
                now = self.filtered[i]
                weights = [now[a] * stay[a][phase] for a in kinds]
                u = rng.random() * sum(weights)
                phase = 0 if u < weights[0] else next((a for a in kinds if u < sum(weights[:a + 1])), kinds[-1])
                drawn.append(phase)
            self.known[key] = drawn[::-1]
        return self.known[key]

    def chance(self, number: int, seed: int):
        """The chance of a look of a kind at minute t in the drawing `number`. A run of the small gate holds fewer than MANY
        Macs when it asks."""
        drawn, find, zero, end = self.draw(number, seed), self.phases.find, self.zero, self.length - 1
        return lambda t, sort: find[drawn[max(0, min(end, int(t) - zero))]][sort]


def learn(looks: list[Look], phases: Phases = START, rounds: int = 25) -> Phases:
    """Baum-Welch: the phases under which these looks are the most likely (every round makes them likelier)."""
    kinds = range(len(phases.find))
    for _ in range(rounds):
        weather = Weather(looks, phases)
        ahead, _ = weather.forward(weather.found)
        behind = [1.0 for _ in kinds]
        moved = [[0.0 for _ in kinds] for _ in kinds]
        seen = [[0.0] * (2 * KINDS) for _ in kinds]
        for i in range(weather.length - 1, -1, -1):
            counts = weather.found[i]
            if counts:
                here = [ahead[i][a] * behind[a] for a in kinds]
                for a in kinds:
                    for n in range(2 * KINDS):
                        seen[a][n] += here[a] / sum(here) * counts[n]
                behind = [b * f for b, f in zip(behind, weather.fits(counts))]
            if i:
                back = [sum(phases.stay[a][b] * behind[b] for b in kinds) for a in kinds]
                total = sum(ahead[i - 1][a] * back[a] for a in kinds)
                for a in kinds:
                    for b in kinds:
                        moved[a][b] += ahead[i - 1][a] * phases.stay[a][b] * behind[b] / total
                behind = [b / sum(back) for b in back]
        phases = Phases([[m / sum(row) for m in row] for row in moved],
                        [[(s[2 * n + 1] + 0.5) / (s[2 * n] + s[2 * n + 1] + 1) for n in range(KINDS)] for s in seen])
    return phases


# ---------------------------------------------------------------------------------------------
# Plans for the Macs of one run


@dataclass(frozen=True)
class Plan:
    """How a run asks for its Macs.

    keep: a Mac that has finished its part takes the longest part that has none yet instead of being given back.
    pool: a Mac that comes takes the longest part without one, not the part it was asked for (goes with keep).
    others: for how many parts another Mac is asked for, the shortest first (None: for each; fewer only with keep: the Mac
    that builds does the rest; 0: it does everything).
    second: a second request for the same part this many minutes after the first (None: no second one); the first Mac
    works, the other request ends at once. only_build: the second request only for the build, on which all else waits.
    further: after that second one still more requests for a part without a Mac, minutes after the first (A248).
    parts: the minutes of the test parts, longest first."""
    keep: bool = False
    second: float | None = None
    further: tuple[float, ...] = ()
    only_build: bool = False
    pool: bool = False
    others: int | None = None
    parts: tuple[float, ...] = (FLOW_FULL, UNDO)

    @property
    def name(self) -> str:
        if self.others == 0:
            words = ["alles auf einem Mac"]
        else:
            words = ["Mac behalten"] if self.keep else []
            words += ["jeder Mac nimmt den längsten Teil"] if self.pool else []
            words += [f"nur {self.others} weiterer Mac"] if self.others is not None else []
        if self.second is not None:
            words.append(f"zweite Anfrage nach {self.second:g} min" + (" nur für den Bau" if self.only_build else ""))
        if self.further:
            words.append("weitere nach " + " und ".join(f"{m:g}" for m in self.further) + " min")
        if len(self.parts) != 2:
            words.append(f"{len(self.parts)} Teile")
        return ", ".join(words) or "wie heute"


# What a plan may ask of GitHub (its terms forbid a load out of proportion, and a closed account would stop every build): never two
# requests for a part within CLOSEST minutes, none after GitHub gave the first one up, and on scarce days at most MORE requests a run
# more than TODAY's plan, a Mac of its own for each part.
CLOSEST, MORE = 2, 0.1
NEAR = 1  # minutes: plans this close to the fastest count as fast; among them the one that asks GitHub least is the best (A248; before 4)
TODAY = Plan()
BEFORE = Plan(keep=True, pool=True, others=1, second=6)  # A186, until 28.12.2026
CHOSEN = replace(BEFORE, second=2.5, further=(10.5, 13))  # A248: every request looks when no other one does (mac_keep.ROUNDS)
PLANS = (TODAY, Plan(keep=True, others=0), Plan(second=6), Plan(keep=True), Plan(keep=True, second=6), Plan(keep=True, others=1), replace(BEFORE, pool=False),
         BEFORE, CHOSEN)


def candidates() -> list[Plan]:
    """Every plan the search looks at, those that ask for too much included (best() leaves them out)."""
    found = []
    for keep, pool, others in ((False, False, None), (True, False, None), (True, True, None), (True, False, 1), (True, True, 1), (True, False, 0)):
        plan = Plan(keep=keep, pool=pool, others=others)
        found.append(plan)
        found += [replace(plan, second=s, only_build=o) for s in (2, 2.5, 3, 4, 5, 6, 7.5) for o in ((True,) if others == 0 else (False, True))]
    found += [replace(BEFORE, second=s, further=f) for s, f in (
        (2.5, (7.5,)), (2.5, (10.5,)), (2.5, (12,)), (2.5, (10.5, 13)), (2.5, (7.5, 12.5)), (4, (8, 12)), (6, (12,)), (6, (10.5, 13)))]
    return found


@dataclass(frozen=True)
class Result:
    minutes: float
    requests: int


def ask(t: float, second: float | None, again: float, chance, rng, further: tuple[float, ...] = ()) -> tuple[float, tuple[float, ...]]:
    """(minute a part asked for at t gets its Mac, the minutes of the requests made for it until then)."""
    later = () if second is None else (second, *further)
    made, start = [], t
    while t - start < MAX_WAIT:
        looks = [(t + after, kind(after)) for after in TRIES]
        looks += [(t + minutes + after, kind(after, beside=True)) for minutes in later for after in TRIES]
        for when, sort in sorted(looks):
            if rng.random() < chance(when, sort):
                return when, tuple(made + [t + minutes for minutes in (0, *later) if t + minutes <= when])
        made += [t + minutes for minutes in (0, *later)]
        t += GIVE_UP + again + max((0, *later))
    return t, tuple(made)


def play(start: float, plan: Plan, chance, rng, pace: tuple[float, ...] = (1, 1, 1)) -> Result:
    """One run of the small gate asked for at `start`: the build, then the parts, which ask for their Macs as soon as the
    build has one (wait_build.py) and whose first minutes, the simulator's boot, run beside it. `pace`: how much longer than
    usual the build and each part take this time."""
    build, made = ask(start, plan.second, AGAIN_BUILD, chance, rng, plan.further)
    lasts = [minutes * pace[1 + i] for i, minutes in enumerate(plan.parts)]
    waiting = sorted(range(len(lasts)), key=lambda i: -plan.parts[i])
    asked = {i: ask(build, None if plan.only_build else plan.second, AGAIN_GROUP, chance, rng, () if plan.only_build else plan.further)
             for i in (waiting if plan.others is None else waiting[len(waiting) - plan.others:])}
    coming = sorted((mac, i) for i, (mac, _) in asked.items())
    count, end = len(made), build + BUILD * pace[0]
    free = [end] if plan.keep else []
    while waiting:
        if free and (not coming or min(free) <= coming[0][0]):  # a Mac we hold takes the longest part without one
            begin, part = min(free), waiting[0]
            free.remove(begin)
            if not plan.pool:
                coming = [c for c in coming if c[1] != part]
        else:
            begin, own = coming.pop(0)
            part = waiting[0] if plan.pool else own
        waiting.remove(part)
        end = max(end, begin + lasts[part])
        if plan.keep:
            free.append(begin + lasts[part])
        if not plan.pool and part in asked:
            count += sum(1 for m in asked[part][1] if m <= begin)
    if plan.pool:  # requests still open when the last part began are withdrawn
        count += sum(1 for _, minutes in asked.values() for m in minutes if m <= begin)
    return Result(end - start, count)


def replay(plan: Plan, starts: list[float], weather: Weather, times: int = 20, seed: int = SEED) -> list[Result]:
    """`times` runs from each start, each time under another drawing of the phases, the same for every plan."""
    results = []
    for number in range(times):
        chance, rng, days = weather.chance(number, seed), random.Random(seed + number), random.Random(-1 - seed - number)
        for start in starts:
            pace = tuple(max(0.6, days.gauss(1, SPREAD)) for _ in range(1 + len(plan.parts)))
            results.append(play(start, plan, chance, rng, pace))
    return results


@dataclass(frozen=True)
class Score:
    plan: Plan
    tenth: float  # nine of ten runs end within these minutes
    middle: float
    requests: float


def score(plan: Plan, starts: list[float], weather: Weather, times: int = 20, seed: int = SEED) -> Score:
    results = replay(plan, starts, weather, times, seed)
    return Score(plan, share_under([r.minutes for r in results], 0.9), sum(r.minutes for r in results) / len(results),
                 sum(r.requests for r in results) / len(results))


def allowed(found: Score, today: Score) -> bool:
    plan = found.plan
    asked = (0, *(() if plan.second is None else (plan.second, *plan.further)))
    return all(CLOSEST <= b - a for a, b in zip(asked, asked[1:])) and asked[-1] < GIVE_UP and found.requests <= today.requests + MORE


def best(starts: list[float], weather: Weather, plans: list[Plan] | None = None, times: int = 20) -> list[Score]:
    """The allowed plans, the best first: by the minutes nine of ten runs need, then by the mean."""
    today = score(TODAY, starts, weather, times)
    return sorted((s for s in (score(p, starts, weather, times) for p in plans or candidates()) if allowed(s, today)),
                  key=lambda s: (s.tenth, s.middle))


def lean(ranked: list[Score]) -> Score:
    """The best plan: of those within NEAR minutes of the fastest the one with the fewest requests."""
    return min((s for s in ranked if s.tenth <= ranked[0].tenth + NEAR), key=lambda s: (round(s.requests, 1), s.tenth))


def share_under(values: list[float], share: float) -> float:
    """The value `share` of the values stay at or under (nearest rank)."""
    ordered = sorted(values)
    return ordered[max(0, min(len(ordered) - 1, int(share * len(ordered) + 0.999999) - 1))]


# ---------------------------------------------------------------------------------------------
# Recordings


def load(path: str) -> tuple[list[Request], list[float], Weather]:
    """A recording: "requests" ([minute since "from", waited in tenths of a minute, 1 or 0, run number in the file, Macs we
    held, 1 if an older one of ours still waited]), "starts" (the minutes at which runs asked for their build) and the
    learned "stay" and "find" of the phases. Only times: no run id, commit or name."""
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    zero = data["from"]
    rows = [Request(zero + at, wait / 10, bool(got), run, held, bool(beside))
            for at, wait, got, run, held, beside in data["requests"]]
    return rows, [zero + s for s in data["starts"]], Weather(observations(rows), Phases(data["stay"], data["find"]))


def dump(rows: list[Request], starts: list[float], phases: Phases, path: str) -> None:
    zero = int(min([r.at for r in rows] + starts))
    numbers: dict[int, int] = {}
    listed = [[round(r.at - zero, 1), round(r.wait * 10), int(r.got), numbers.setdefault(r.run, len(numbers)), r.held, int(r.beside)]
              for r in sorted(rows, key=lambda r: r.at)]
    with open(path, "w", encoding="utf-8") as f:
        f.write(json.dumps({"from": zero, "stay": [[round(x, 6) for x in row] for row in phases.stay],
                            "find": [[round(x, 4) for x in row] for row in phases.find],
                            "starts": sorted(round(s - zero) for s in starts), "requests": listed}, separators=(",", ":")))
        f.write("\n")


def scarce_days(rows: list[Request]) -> set[date]:
    first = defaultdict(list)
    for r in rows:
        first[day_of(r.at)].append(r.got and r.wait < 1)
    return {d for d, values in first.items() if len(values) >= 15 and sum(values) / len(values) < SCARCE}


# ---------------------------------------------------------------------------------------------
# Reading GitHub and the reports


def gh(path: str, run=subprocess.run, sleep=time.sleep) -> dict:
    """GitHub's answer; a server error is asked again twice, anything else and the third one is an error."""
    for pause in (2, 5, None):
        done = run(["gh", "api", path], capture_output=True, text=True)
        if not done.returncode:
            return json.loads(done.stdout)
        if pause is None or "HTTP 5" not in done.stderr:
            raise RuntimeError(f"GitHub did not answer {path}: {done.stderr.strip()[:200]}")
        sleep(pause)
    raise AssertionError("unreachable")


def read(first: date, last: date, call=gh, repo: str = "") -> list[tuple[int, dict]]:
    """(run id, job) of every attempt of the Mac workflows' runs made from `first` to `last`."""
    repo = repo or os.environ.get("GITHUB_REPOSITORY", "fuxinger/albumist-ios")
    runs: dict[int, dict] = {}

    def listed(ask_for):
        workflow, day = ask_for
        found, page = [], 1
        while True:
            answer = call(f"repos/{repo}/actions/workflows/{workflow}/runs?per_page=100&page={page}&created={day}")["workflow_runs"]
            found += answer
            if len(answer) < 100:
                return found
            page += 1

    days = [(first + timedelta(days=n)).isoformat() for n in range((last - first).days + 1)]
    with concurrent.futures.ThreadPoolExecutor(8) as pool:
        for part in pool.map(listed, [(w, d) for w in WORKFLOWS for d in days]):
            runs.update({run["id"]: run for run in part})
        attempts = [(run["id"], n) for run in runs.values() for n in range(1, (run.get("run_attempt") or 1) + 1)]
        answers = pool.map(lambda a: call(f"repos/{repo}/actions/runs/{a[0]}/attempts/{a[1]}/jobs?per_page=100")["jobs"], attempts)
        return [(run, job) for (run, _), jobs in zip(attempts, answers) for job in jobs]


def asked_builds(jobs: list[tuple[int, dict]]) -> list[float]:
    """The minute each run asked for its UI build."""
    starts: dict[int, float] = {}
    for run, job in jobs:
        if job["name"].split(" / ")[-1] == "UI build" and LABEL in (job.get("labels") or []):
            starts[run] = min(minute(job["created_at"]), starts.get(run, float("inf")))
    return list(starts.values())


def day_lines(named: list[tuple[Request, str]], since: date) -> list[str]:
    """Two lines a day: the requests, and after how many of them each part (a job of a run) had its Mac. A third one on a day
    with film recordings: Fuchs saw that they get their Mac sooner, which 21 requests can not prove yet."""
    days, parts = defaultdict(list), defaultdict(list)
    for r, name in named:
        days[day_of(r.at)].append(r)
        parts[(r.run, name)].append(r)
    worked = defaultdict(list)
    for rows in parts.values():
        rows.sort(key=lambda r: r.at)
        worked[day_of(rows[0].at)].append(next((n for n, r in enumerate(rows, 1) if r.got), None))
    lines = []
    for day in sorted(d for d in days if d >= since):
        rows = days[day]
        waits = sorted(r.wait if r.got else GIVE_UP for r in rows)
        lines.append(f"{day:%d.%m.} Macs: {len(rows)} Anfragen, sofort {sum(r.got and r.wait < 1 for r in rows) / len(rows) * 100:.0f} %, "
                     f"gar keiner {sum(not r.got for r in rows) / len(rows) * 100:.0f} %, Wartezeit (Median) {waits[len(waits) // 2]:.0f} min")
        tries = Counter(worked[day])
        lines.append(f"       {sum(tries.values())} Teile: " + ", ".join(
            [f"beim {n}. Versuch {tries[n]}" for n in sorted(k for k in tries if k)] + [f"noch nicht oder nie {tries[None]}"]))
        film = [r for r, name in named if name.startswith(FILM) and day_of(r.at) == day]
        if film:
            lines.append(f"       davon Film: {len(film)} Anfragen, sofort {sum(r.got and r.wait < 1 for r in film)}, "
                         f"gar keiner {sum(not r.got for r in film)}")
    return lines


def table(rows: list[Request], starts: list[float], weather: Weather) -> list[str]:
    scarce = scarce_days(rows)
    lines = []
    for title, chosen in (("Knappheitstage", [s for s in starts if day_of(s) in scarce]),
                          ("übrige Tage", [s for s in starts if day_of(s) not in scarce])):
        if not chosen:
            continue
        lines += ["", f"{title} ({len(chosen)} echte Startzeiten)", "", "| Plan | Median | 9 von 10 unter | 99 von 100 unter | Anfragen |",
                  "|---|---|---|---|---|"]
        for plan in PLANS:
            results = replay(plan, chosen, weather)
            took = [r.minutes for r in results]
            lines.append(f"| {plan.name} | {share_under(took, .5):.0f} | {share_under(took, .9):.0f} | {share_under(took, .99):.0f} | "
                         f"{sum(r.requests for r in results) / len(results):.1f} |")
    return lines


def main(argv: list[str]) -> int:
    today = datetime.now(BERLIN).date()
    if argv[:1] == ["replay"]:
        print("\n".join(table(*load(argv[1] if len(argv) > 1 else RECORDING))))
    elif argv[:1] == ["best"]:
        rows, starts, weather = load(argv[1] if len(argv) > 1 else RECORDING)
        scarce = scarce_days(rows)
        ranked = best([x for x in starts if day_of(x) in scarce], weather)
        for s in ranked:
            print(("* " if s == lean(ranked) else "  ") + f"9 von 10 unter {s.tenth:.0f} min, Mittel {s.middle:.0f}, {s.requests:.2f} Anfragen: {s.plan.name}")
    elif argv[:1] == ["day"]:
        since = today - timedelta(days=int(argv[1]) if len(argv) > 1 else 1)
        print("\n".join(day_lines(requests(read(since - timedelta(days=1), today)), since)))
    elif argv[:1] == ["record"] and len(argv) in (4, 5):
        jobs = read(date.fromisoformat(argv[1]), date.fromisoformat(argv[2]))
        rows, starts = [r for r, _ in requests(jobs)], asked_builds(jobs)
        if len(argv) == 5:
            old_rows, old_starts, _ = load(argv[4])
            edge = min(r.at for r in rows)  # an old day read again counts once; old run numbers must not meet new ids
            rows += [replace(r, run=-1 - r.run) for r in old_rows if r.at < edge]
            starts += [s for s in old_starts if s < edge]
        dump(rows, starts, learn(observations(rows)), argv[3])
        print(f"{len(rows)} requests, {len(starts)} starts -> {argv[3]}")
    else:
        print(__doc__, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
