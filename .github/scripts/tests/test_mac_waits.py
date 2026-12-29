"""mac_waits.py: how GitHub hands out its free Macs and which plan for the Macs of a run gains the most, tested only on
recorded times (fixtures/mac_waits.json: every request of 13.11.-23.12.2026; Fuchs 23.12.2026, 04:45: "Dan kann man einen
Test drauf bauen. Natürlich nur mit den Ergebnissen", 04:51: "Aber dafür braucht er alle möglichen Daten oder
Wahrscheinlichkeiten"). No test asks GitHub for anything."""
import json
import math
import os
import random
import re
import sys
import unittest
from dataclasses import replace
from datetime import date

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
import mac_waits as waits  # noqa: E402

RECORDING = os.path.join(HERE, "fixtures", "mac_waits.json")
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))


def job(name="UI build", made="10:00:00", start=None, end=None, runner="", conclusion=None, label=waits.LABEL):
    clock = lambda t: f"2026-12-22T{t}Z" if t else None  # noqa: E731
    return {"name": name, "labels": [label], "created_at": clock(made), "started_at": clock(start or made), "completed_at": clock(end),
            "runner_name": runner, "conclusion": conclusion}


class RequestsTests(unittest.TestCase):
    """From GitHub's job list to requests."""

    def found(self, *jobs):
        return [(round(r.wait, 1), r.got) for r, _ in waits.requests([(1, j) for j in jobs])]

    def test_a_mac_after_five_minutes_and_a_lost_request(self):
        self.assertEqual(self.found(job(start="10:05:00", end="10:09:00", runner="Mac 1", conclusion="success")), [(5.0, True)])
        self.assertEqual(self.found(job(end="10:15:01", conclusion="cancelled")), [(15.0, False)])

    def test_a_job_carried_over_by_a_re_run_counts_once(self):
        first = job(start="10:00:04", end="10:05:00", runner="Mac 1", conclusion="success")
        self.assertEqual(self.found(first, dict(first, created_at="2026-12-22T10:40:00Z")), [(0.1, True)])

    def test_what_says_nothing_about_github_is_left_out(self):
        self.assertEqual(self.found(job(end="10:07:00", conclusion="cancelled")), [], "a newer push stopped it")
        self.assertEqual(self.found(job(start="10:01:00", end="10:09:00", runner="Linux 1", label="ubuntu-24.04")), [])
        self.assertEqual(self.found(job()), [], "still waiting")

    def test_a_wait_while_we_hold_all_five_macs_is_our_own(self):
        held = [job(f"part {n}", "09:00:00", "09:00:05", "10:20:00", f"Mac {n}", "success") for n in range(5)]
        late = job("late", "10:00:00", "10:21:00", "10:40:00", "Mac 9", "success")
        self.assertEqual(len(self.found(*held, late)), 5)
        self.assertEqual(len(self.found(*held[:4], late)), 5, "with four held the wait is GitHub's")

    def test_a_request_knows_our_other_macs_and_waiting_requests(self):
        works = job("works", "09:00:00", "09:00:05", "10:20:00", "Mac 1", "success")
        waiting = job("waits", "09:58:00", "10:03:00", "10:20:00", "Mac 2", "success")
        jobs = [(1, j) for j in (works, waiting, job(start="10:00:05", end="10:04:00", runner="Mac 3"))]
        found = {name: (r.held, r.beside) for r, name in waits.requests(jobs)}
        self.assertEqual(found, {"works": (0, False), "waits": (1, False), "UI build": (1, True)})


class WeatherTests(unittest.TestCase):
    """The model against the real waits."""

    @classmethod
    def setUpClass(cls):
        cls.rows, cls.starts, cls.weather = waits.load(RECORDING)
        cls.scarce = waits.scarce_days(cls.rows)

    def test_every_look_of_github_is_one_observation(self):
        def looks(wait, got, **more):
            return [(round(x.at), x.found, x.kind) for x in waits.observations([waits.Request(1000, wait, got, 1, **more)])]
        first, later, beside = waits.FIRST, waits.LATER, waits.BESIDE
        self.assertEqual(looks(0.1, True), [(1000, True, first)])
        self.assertEqual(looks(5.1, True, beside=True), [(1000, False, beside), (1005, True, later)])
        self.assertEqual(looks(10.2, True), [(1000, False, first), (1005, False, later), (1010, True, later)])
        self.assertEqual(looks(15.0, False), [(1000, False, first), (1005, False, later), (1010, False, later)])
        self.assertEqual(looks(0.1, True, held=waits.MANY), [(1000, True, first + waits.KINDS // 2)])

    def test_github_looks_at_once_after_five_and_after_ten_minutes(self):
        """The ground of the whole model. A new recording that fails here means GitHub hands out its Macs another way."""
        got = [r.wait for r in self.rows if r.got]
        at_looks = sum(any(after <= w < after + 1 for after in waits.TRIES) for w in got)
        self.assertGreater(at_looks / len(got), 0.8)
        for after in waits.TRIES[1:]:
            here = sum(after <= w < after + 1 for w in got)
            between = max(sum(m <= w < m + 1 for w in got) for m in (after - 2, after - 1, after + 2, after + 3))
            self.assertGreater(here, 1.5 * between, f"minute {after} is no peak any more")
        lost = [r.wait for r in self.rows if not r.got]
        self.assertGreater(len(lost), 50)
        self.assertGreater(sum(abs(w - waits.GIVE_UP) < 0.2 for w in lost) / len(lost), 0.95)

    def test_the_model_foretells_the_real_waits_it_did_not_see(self):
        """Every third request of the scarce days judged without its own run: found at once, found by the second look after
        a miss, by the third after two, and none at all. The model without phases failed the middle two by 20 points."""
        real, foretold = {n: [] for n in range(4)}, {n: [] for n in range(4)}
        for r in [r for r in self.rows if waits.day_of(r.at) in self.scarce][::3]:
            missed = [waits.Look(r.at + after, False, waits.kind(after, r.held, r.beside), 0) for after in waits.TRIES]
            left = [1.0] + [self.weather.chance_of(missed[:n], r.run) for n in (1, 2, 3)]
            looks = [r.got and r.wait < after + 1 for after in waits.TRIES]
            for n in range(3):
                if not any(looks[:n]):
                    real[n].append(looks[n])
                    foretold[n].append(1 - left[n + 1] / left[n])
            real[3].append(not looks[2])
            foretold[3].append(left[3])
        for n, title in enumerate(("at once", "second look", "third look", "none by the third look")):
            with self.subTest(title):
                self.assertGreater(len(real[n]), 80)
                self.assertAlmostEqual(sum(foretold[n]) / len(foretold[n]), sum(real[n]) / len(real[n]), delta=0.12)

    def test_the_replay_waits_as_we_really_did(self):
        """The drawn phases asked for a Mac at the minutes of the real requests: as many found one at once, as many none."""
        rows = [r for r in self.rows if waits.day_of(r.at) in self.scarce and r.held < waits.MANY]
        at_once = none = 0
        for number in range(10):
            chance, rng = self.weather.chance(number, 1), random.Random(number)
            for r in rows:
                looks = [rng.random() < chance(r.at + after, waits.kind(after, 0, r.beside)) for after in waits.TRIES]
                at_once += looks[0]
                none += not any(looks)
        self.assertAlmostEqual(at_once / 10 / len(rows), sum(r.got and r.wait < 1 for r in rows) / len(rows), delta=0.05)
        self.assertAlmostEqual(none / 10 / len(rows), sum(not (r.got and r.wait < 11) for r in rows) / len(rows), delta=0.08)

    def test_the_phases_last_for_hours_and_differ(self):
        plenty, tight, scarce = (row[waits.FIRST] for row in self.weather.phases.find)
        self.assertGreater(plenty, 0.95)
        self.assertGreater(plenty - tight, 0.15)
        self.assertGreater(tight - scarce, 0.3)
        for n, row in enumerate(self.weather.phases.stay):
            self.assertAlmostEqual(sum(row), 1, places=3)
            self.assertGreater(1 / (1 - row[n]), 90, "minutes a phase lasts")

    def test_learning_finds_the_phases_behind_made_up_looks(self):
        rng, looks, phase = random.Random(5), [], 0
        for minute in range(6000):
            if rng.random() < 0.004:
                phase = 1 - phase
            if minute % 4 == 0:
                looks.append(waits.Look(minute, rng.random() < (0.95, 0.2)[phase], waits.FIRST, minute))
        start = waits.Phases([[0.99, 0.01], [0.01, 0.99]], [[0.7] * waits.KINDS, [0.4] * waits.KINDS])
        found = waits.learn(looks, start, rounds=12)
        self.assertAlmostEqual(found.find[0][waits.FIRST], 0.95, delta=0.05)
        self.assertAlmostEqual(found.find[1][waits.FIRST], 0.2, delta=0.07)
        likely = [waits.Weather(looks, p) for p in (start, found)]
        before, after = (w.forward(w.found)[1] for w in likely)
        self.assertGreater(after, before)

    def test_the_stored_model_is_the_one_learned_from_the_recording(self):
        """One more round of learning changes nothing: whoever adds times without learning anew sees it here."""
        again = waits.learn(self.weather.looks, self.weather.phases, rounds=1)
        for old, new in zip(self.weather.phases.find, again.find):
            for kind in (waits.FIRST, waits.LATER, waits.BESIDE):
                self.assertAlmostEqual(old[kind], new[kind], delta=0.02)

    def test_the_chance_of_looks_is_a_chance(self):
        looks = [waits.Look(self.starts[-1], found, waits.FIRST, -1) for found in (True, False)]
        self.assertAlmostEqual(sum(self.weather.chance_of([x], -1) for x in looks), 1, places=6)
        self.assertFalse(math.isnan(self.weather.forward(self.weather.found)[1]))

    def test_the_scarce_days_are_the_ones_we_felt(self):
        self.assertLessEqual({date(2026, 12, n) for n in (14, 16, 17, 21, 22, 23)}, self.scarce)
        self.assertFalse({date(2026, 12, n) for n in (5, 6, 12, 13, 18, 19, 20)} & self.scarce)


class PlanTests(unittest.TestCase):
    """The plans with a chance written by hand: every number can be checked with a pencil."""
    ALONE = waits.BUILD + waits.FLOW_FULL + waits.UNDO

    def play(self, plan, chance):
        return waits.play(0.0, plan, chance, random.Random(1))

    def looks(self, *found):
        """The first looks of GitHub find a Mac as `found` says, every later one none."""
        answers = iter(found)
        return lambda t, sort: 1.0 if next(answers, False) else 0.0

    def test_with_a_mac_at_every_look(self):
        for plan in waits.candidates():
            with self.subTest(plan.name):
                result = self.play(plan, lambda t, sort: 1.0)
                others = 2 if plan.others is None else plan.others
                builder_takes_the_long_one = others == 1 and not plan.pool
                self.assertAlmostEqual(result.minutes, self.ALONE if not others else
                                       waits.BUILD * builder_takes_the_long_one + waits.FLOW_FULL)
                self.assertEqual(result.requests, 1 + others)

    def test_a_mac_for_the_build_and_then_none(self):
        """23.12.2026, 04:13: the build had its Mac at once and gave it back at 04:18; both parts found none until 04:39
        (run 51229408459). A Mac that is kept does it all, without another one."""
        self.assertAlmostEqual(self.play(waits.Plan(keep=True), self.looks(True)).minutes, self.ALONE)
        self.assertGreaterEqual(self.play(waits.TODAY, self.looks(True)).minutes, waits.MAX_WAIT)

    def test_a_kept_mac_takes_the_long_part_and_the_short_one_keeps_its_own(self):
        # Looks: the build found; flow-full 6 without one (two requests); undo found at once.
        result = self.play(waits.Plan(keep=True), self.looks(True, *[False] * 3 * 39, True))
        self.assertAlmostEqual(result.minutes, waits.BUILD + waits.FLOW_FULL)

    def test_the_one_other_mac_takes_what_is_left(self):
        """CHOSEN. Look by look: the build found at once, the other Mac at once, after five minutes, never."""
        plan = replace(waits.CHOSEN, second=None)
        self.assertAlmostEqual(self.play(plan, self.looks(True, True)).minutes, waits.FLOW_FULL)
        later = self.play(plan, self.looks(True, False, True))
        self.assertAlmostEqual(later.minutes, waits.BUILD + waits.FLOW_FULL, msg="the long part started where the app was built")
        self.assertEqual(later.requests, 2)
        self.assertAlmostEqual(self.play(plan, self.looks(True)).minutes, self.ALONE)

    def test_a_slow_day_makes_a_run_longer(self):
        slow = waits.play(0.0, waits.Plan(keep=True, others=0), lambda t, sort: 1.0, random.Random(1), (2, 1, 1.5))
        self.assertAlmostEqual(slow.minutes, 2 * waits.BUILD + waits.FLOW_FULL + 1.5 * waits.UNDO)

    def test_no_part_runs_twice_and_none_is_left_out(self):
        """However the Macs come, a kept Mac is never slower than one Mac alone from the build on, never faster than the longest part."""
        rng = random.Random(7)
        for _ in range(300):
            plan = rng.choice([p for p in waits.candidates() if p.keep])
            build, _ = waits.ask(0.0, plan.second, waits.AGAIN_BUILD, lambda t, sort: 1.0, rng)
            result = waits.play(0.0, plan, lambda t, sort: 1.0 if t == build else 0.3, rng)
            self.assertGreaterEqual(result.minutes, waits.FLOW_FULL - 1e-9)
            self.assertLessEqual(result.minutes, self.ALONE + 1e-9)

    def test_the_second_request_brings_its_own_looks(self):
        only_at = lambda minute: lambda t, sort: 1.0 if t == minute else 0.0  # noqa: E731
        self.assertEqual(waits.ask(0, 6, 0.5, only_at(11), random.Random(1)), (11, (0, 6)))
        self.assertEqual(waits.ask(0, 6, 0.5, only_at(5), random.Random(1)), (5, (0,)), "found before it was needed")
        self.assertGreaterEqual(waits.ask(0, None, 0.5, only_at(11), random.Random(1))[0], waits.MAX_WAIT)

    def test_no_mac_at_all_ends_the_replay(self):
        for plan in waits.candidates():
            with self.subTest(plan.name):
                self.assertGreaterEqual(self.play(plan, lambda t, sort: 0.0).minutes, waits.MAX_WAIT)


class ChosenPlanTests(unittest.TestCase):
    """The plan ui.yml builds (A186, since A248 with its requests spread over the time), at the starts of real runs, against
    every other plan. Whoever changes CHOSEN, a duration or the recording sees here first what it does, before anything is
    built."""

    @classmethod
    def setUpClass(cls):
        cls.rows, starts, cls.weather = waits.load(RECORDING)
        scarce = waits.scarce_days(cls.rows)
        cls.hard = [s for s in starts if waits.day_of(s) in scarce]
        cls.easy = [s for s in starts if waits.day_of(s) not in scarce]

    def test_it_is_the_best_plan_we_may_use(self):
        """The search over all plans. Red here means: with these times another plan is better; look at `mac_waits.py best`
        and decide anew. Two plans a dice throw apart both pass."""
        ranked = waits.best(self.hard, self.weather)
        self.assertGreater(len(ranked), 30)
        self.assertIn(waits.CHOSEN, [s.plan for s in ranked], "it asks GitHub for more than it may")
        chosen, lean = next(s for s in ranked if s.plan == waits.CHOSEN), waits.lean(ranked)
        self.assertLess(chosen.tenth, ranked[0].tenth + waits.NEAR + 1, f"faster now: {ranked[0]}")
        self.assertLess(chosen.requests, lean.requests + 0.15, f"asks less now: {lean}")

    def test_it_saves_ten_minutes_on_scarce_days_whatever_the_dice(self):
        self.assertGreater(len(self.hard), 200)
        for seed in range(1, 6):
            with self.subTest(seed=seed):
                chosen, today, before = (waits.score(p, self.hard, self.weather, seed=seed) for p in (waits.CHOSEN, waits.TODAY, waits.BEFORE))
                self.assertLess(chosen.tenth, today.tenth - 10)
                self.assertLess(chosen.tenth, before.tenth - 1)
                self.assertLess(chosen.requests, before.requests + 0.4, "what A248 costs")
                self.assertLess(chosen.middle, today.middle - 3)
                self.assertLess(chosen.requests, today.requests - 0.6, "and it asks GitHub less, not more")

    def test_it_costs_nothing_on_good_days(self):
        self.assertGreater(len(self.easy), 80)
        chosen, today = (waits.score(p, self.easy, self.weather) for p in (waits.CHOSEN, waits.TODAY))
        self.assertLess(chosen.tenth, today.tenth + 1)
        self.assertLess(chosen.requests, today.requests - 0.7)

    def test_a_plan_that_asks_github_too_often_is_never_the_best(self):
        """GitHub's terms forbid a load out of proportion, and a closed account would stop every build."""
        self.assertGreaterEqual(waits.CLOSEST, 2)
        self.assertLessEqual(waits.MORE, 0.1)
        ranked = [s.plan for s in waits.best(self.hard, self.weather, [waits.Plan(keep=True, second=s) for s in (1, 2, 2.5, 6)])]
        self.assertEqual(ranked, [waits.Plan(keep=True, second=6)], "left out: a second request after 1 min, and one that is made in every other run")

    def test_requests_too_close_together_or_after_the_end_are_left_out(self):
        plans = [waits.replace(waits.BEFORE, second=s, further=f) for s, f in ((2.5, (10.5, 13)), (2.5, (4,)), (6, (7,)), (2.5, (15,)))]
        self.assertEqual([s.plan for s in waits.best(self.hard, self.weather, plans)], plans[:1])

    def test_further_requests_bring_their_own_looks(self):
        """No Mac but at 10.5 minutes: only the request made then finds it, and only the requests made until then count."""
        chance = lambda t, sort: 1 if t == 10.5 else 0  # noqa: E731
        mac, made = waits.ask(0, 2.5, 1, chance, random.Random(1), (10.5, 13))
        self.assertEqual((mac, made), (10.5, (0, 2.5, 10.5)))
        # Without them the part waits for the next start of the run.
        self.assertGreater(waits.ask(0, 2.5, 1, chance, random.Random(1))[0], 15)

    def test_the_same_dice_give_the_same_result(self):
        first, second = (waits.replay(waits.CHOSEN, self.hard[:50], self.weather) for _ in range(2))
        self.assertEqual(first, second)


class ReportTests(unittest.TestCase):
    def test_the_line_of_a_day_says_how_often_it_was_tried(self):
        lost, got = job(end="10:15:01", conclusion="cancelled"), job(made="10:16:00", start="10:16:05", end="10:20:00", runner="Mac 1", conclusion="success")
        other = job("UI full flow", "10:20:00", "10:25:02", "10:50:00", "Mac 2", "success")
        lines = waits.day_lines(waits.requests([(1, lost), (1, got), (1, other)]), date(2026, 12, 22))
        self.assertEqual(lines, ["22.12. Macs: 3 Anfragen, sofort 33 %, gar keiner 33 %, Wartezeit (Median) 5 min",
                                 "       2 Teile: beim 1. Versuch 1, beim 2. Versuch 1, noch nicht oder nie 0"])

    def test_the_film_is_counted_apart(self):
        film = job(f"{waits.FILM} (film box)", start="10:00:05", end="10:12:00", runner="Mac 1", conclusion="success")
        self.assertEqual(waits.day_lines(waits.requests([(1, film)]), date(2026, 12, 22))[2:], ["       davon Film: 1 Anfragen, sofort 1, gar keiner 0"])

    def test_the_table_names_every_plan(self):
        text = "\n".join(waits.table(*waits.load(RECORDING)))
        for plan in waits.PLANS:
            self.assertEqual(text.count(f"| {plan.name} |"), 2)

    def test_an_answer_that_is_missing_is_an_error_not_a_quiet_gap(self):
        def call(path):
            raise RuntimeError("GitHub did not answer")
        with self.assertRaises(RuntimeError):
            waits.read(date(2026, 12, 22), date(2026, 12, 22), call=call, repo="o/r")

    def test_reading_follows_pages_and_attempts(self):
        def call(path):
            if "/jobs" in path:
                return {"jobs": [dict(job(), name=path.split("/runs/")[1].split("?")[0])]}
            page = int(re.search(r"page=(\d+)&created", path)[1])
            return {"workflow_runs": [{"id": page * 1000 + n, "run_attempt": 2 if n == 0 else 1} for n in range(100 if page == 1 else 1)]
                    if "ui.yml" in path else []}
        found = waits.read(date(2026, 12, 22), date(2026, 12, 22), call=call, repo="o/r")
        self.assertEqual(len(found), 103)
        self.assertIn((1000, "1000/attempts/2/jobs"), [(run, j["name"]) for run, j in found])


class PlaceTests(unittest.TestCase):
    def test_the_recording_holds_only_times(self):
        with open(RECORDING, encoding="utf-8") as f:
            data = json.load(f)
        self.assertEqual(set(data), {"from", "stay", "find", "starts", "requests"})
        self.assertTrue(all(isinstance(x, (int, float)) for row in data["requests"] for x in row))
        self.assertLess(max(row[3] for row in data["requests"]), len(data["requests"]), "numbers of the file, no run ids")

    def test_it_is_no_gate(self):
        folder = os.path.join(ROOT, ".github", "workflows")
        for name in os.listdir(folder):
            with open(os.path.join(folder, name), encoding="utf-8") as f:
                self.assertNotIn("mac_waits.py", f.read(), name)


if __name__ == "__main__":
    unittest.main()
