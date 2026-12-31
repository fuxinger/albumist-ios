"""conductor.py: the clock that starts the night runs on time (A72 step 2, BEFUNDE Z29, Z43)."""
import datetime as dt
import json
import os
import re
import sys
import unittest
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
import conductor  # noqa: E402

UTC = dt.timezone.utc


class AskedGitHub(BaseException):
    """Not an Exception: the clock survives every Exception, so a test that forgot a fake would stay green or hang."""


def ask_github(request, *args, **kwargs):
    raise AskedGitHub(getattr(request, "full_url", request))


def setUpModule():
    """No test here asks GitHub, also where GH_TOKEN and GITHUB_REPOSITORY are set."""
    env = {"GH_TOKEN": "none", "GITHUB_REPOSITORY": "nobody/nothing"}
    # The five Mac places are free unless a test says so (PlacesTests, test_mac_places.py).
    for patch in (mock.patch.object(conductor.urllib.request, "urlopen", ask_github), mock.patch.dict(os.environ, env),
                  mock.patch.object(conductor.mac_places, "taken", lambda get, need=1, me=None: "")):
        patch.start()
        unittest.addModuleCleanup(patch.stop)


def t(text):
    return conductor.parse_time(text)


def no_testflight(now):
    """Z128: no TestFlight run beside the night (conductor.testflight_beside would ask GitHub)."""
    return conductor.Twin()


def main_moved(slot, moment):
    """E30-121: main got a commit since the last night run (conductor.main_unchanged would ask GitHub)."""
    return ""


class FakeGitHub:
    """Runs per workflow; a dispatch adds a run by github-actions[bot] at the clock's time."""

    def __init__(self, clock, runs=None, fail=()):
        self.clock, self.runs, self.fail = clock, {k: list(v) for k, v in (runs or {}).items()}, list(fail)
        self.started, self.next_id = [], 1000

    def reader(self, created_after):
        def runs_of(workflow):
            return [r for r in self.runs.get(workflow, []) if t(r["created_at"]) >= created_after]
        return runs_of

    def start(self, slot):
        if self.fail and self.fail[0] == slot.workflow:
            self.fail.pop(0)
            raise conductor.ApiError("POST dispatches: HTTP Error 502")
        now = self.clock.now
        self.started.append((slot.workflow, conductor.iso(now), dict(slot.inputs)))
        self.next_id += 1
        run = {"id": self.next_id, "event": "workflow_dispatch", "head_branch": "main",
               "created_at": conductor.iso(now + dt.timedelta(seconds=2)), "actor": {"login": conductor.BOT}}
        self.runs.setdefault(slot.workflow, []).append(run)


class FakeClock:
    def __init__(self, start):
        self.now, self.slept = t(start), []

    def __call__(self):
        return self.now

    def sleep(self, seconds):
        self.slept.append(seconds)
        self.now += dt.timedelta(seconds=seconds)


def hop(start, since=None, runs=None, fail=(), reader=None, hop_minutes=300):
    clock = FakeClock(start)
    github = FakeGitHub(clock, runs, fail)
    said = []
    old_say = conductor.say
    conductor.say = said.append
    try:
        checked, problems = conductor.run_clock(t(since) if since else None, clock=clock, sleep=clock.sleep,
                                                start=github.start, reader=reader or github.reader, hop_minutes=hop_minutes,
                                                waiting=lambda now: (-1, ""), flights=no_testflight, still=main_moved)
    finally:
        conductor.say = old_say
    return checked, problems, github, clock, said


class TimetableTests(unittest.TestCase):
    def test_the_times_of_the_old_cron_lines(self):
        table = {(s.workflow, s.time, s.days) for s in conductor.TIMETABLE}
        self.assertEqual(table, {("code-checks.yml", "23:30", conductor.DAILY), ("ui-stress.yml", "00:40", (6,)),
                                 ("ui-stress.yml", "00:40", (0, 1, 2, 3, 4, 5)), ("nightly.yml", "01:00", conductor.DAILY),
                                 ("sanitize.yml", "01:10", conductor.DAILY),
                                 ("codeql.yml", "01:30", conductor.DAILY), ("ui.yml", "02:10", conductor.DAILY),
                                 ("daily-build.yml", "03:30", conductor.DAILY), ("kennzahl.yml", "07:00", (0, 1, 2, 4, 5, 6)),
                                 ("kennzahl.yml", "07:00", (3,))})
        # The numbers (BAU-LISTE B2 #9): Thursday the week of the KPI, the other days the morning's day; Linux, never
        # held back or cancelled for a pull request.
        numbers = {s.days: (dict(s.inputs), s.yields) for s in conductor.TIMETABLE if s.workflow == "kennzahl.yml"}
        self.assertEqual(numbers, {(0, 1, 2, 4, 5, 6): ({"days": "1"}, False), (3,): ({"days": "7"}, False)})
        self.assertEqual(dict(next(s for s in conductor.TIMETABLE if s.workflow == "ui.yml").inputs), {"night": "true"})

    def test_occurrences_cross_midnight_and_know_sunday(self):
        # Saturday 5.12.2026 22:00 to Sunday 6.12. 04:00 UTC.
        found = [(s.workflow, conductor.iso(m), dict(s.inputs).get("photos"))
                 for s, m in conductor.occurrences(t("2026-12-05T22:00:00Z"), t("2026-12-06T04:00:00Z"))]
        self.assertEqual(found, [("code-checks.yml", "2026-12-05T23:30:00Z", None),
                                 ("ui-stress.yml", "2026-12-06T00:40:00Z", "50000"),
                                 ("nightly.yml", "2026-12-06T01:00:00Z", None),
                                 ("sanitize.yml", "2026-12-06T01:10:00Z", None),
                                 ("codeql.yml", "2026-12-06T01:30:00Z", None),
                                 ("ui.yml", "2026-12-06T02:10:00Z", None),
                                 ("daily-build.yml", "2026-12-06T03:30:00Z", None)])
        monday = [dict(s.inputs).get("photos") for s, m in conductor.occurrences(t("2026-12-07T00:00:00Z"), t("2026-12-07T01:00:00Z"))
                  if s.workflow == "ui-stress.yml"]
        self.assertEqual(monday, ["10000"])

    def test_next_slot(self):
        self.assertEqual(conductor.iso(conductor.next_slot(t("2026-12-01T18:40:00Z"))), "2026-12-01T23:30:00Z")
        self.assertEqual(conductor.iso(conductor.next_slot(t("2026-12-02T01:00:00Z"))), "2026-12-02T01:10:00Z")


class WhatCountsTests(unittest.TestCase):
    def test_real_runs_of_the_ui_night(self):
        # Real API answer (ui.yml on main, 1.12.2026): scheduled runs count, a run by hand does not.
        with open(os.path.join(HERE, "fixtures", "a72", "ui-runs-main.json"), encoding="utf-8") as f:
            runs = json.load(f)["workflow_runs"]
        self.assertEqual([conductor.counts(r) for r in runs], [True, True, True, False])
        # The night of 30.11. (02:10) was started at 11:27 by GitHub's schedule: done, late.
        self.assertEqual(conductor.ran(runs, t("2026-11-30T02:10:00Z"))["id"], 46409471005)
        self.assertIsNone(conductor.ran(runs, t("2026-12-01T02:10:00Z")))

    def test_who_started_it(self):
        bot = {"event": "workflow_dispatch", "head_branch": "main", "actor": {"login": conductor.BOT}}
        self.assertTrue(conductor.counts(bot))
        self.assertFalse(conductor.counts(dict(bot, actor={"login": "fuxinger"})))
        self.assertFalse(conductor.counts(dict(bot, head_branch="claude/x")))
        self.assertFalse(conductor.counts(dict(bot, event="push")))


class ClockTests(unittest.TestCase):
    def test_a_night_on_time(self):
        # Tuesday 1.12. 22:00 UTC, one hop of 5 hours: every night run at its minute, nothing early.
        checked, problems, github, clock, said = hop("2026-12-01T22:00:00Z", since="2026-12-01T21:55:00Z")
        self.assertEqual(problems, 0, said)
        self.assertEqual([(w, when) for w, when, _ in github.started],
                         [("code-checks.yml", "2026-12-01T23:30:00Z"), ("ui-stress.yml", "2026-12-02T00:40:00Z"),
                          ("nightly.yml", "2026-12-02T01:00:00Z"), ("sanitize.yml", "2026-12-02T01:10:00Z"),
                          ("codeql.yml", "2026-12-02T01:30:00Z"), ("ui.yml", "2026-12-02T02:10:00Z")])
        self.assertEqual(github.started[1][2], {"night": "true", "photos": "10000", "minutes": "15"})
        self.assertEqual(github.started[5][2], {"night": "true"})
        # The run ends at its hop's end, not earlier (else the chain would start runs back to back).
        self.assertEqual(conductor.iso(checked), "2026-12-02T03:00:00Z")
        self.assertLessEqual(max(clock.slept), 1800)
        # The next run takes the daily build at 03:30 and the morning's numbers at 07:00 (a Wednesday: one day).
        _, problems, github2, _, _ = hop("2026-12-02T03:01:00Z", since=conductor.iso(checked), runs=github.runs)
        self.assertEqual(problems, 0)
        self.assertEqual(github2.started, [("daily-build.yml", "2026-12-02T03:30:00Z", {}),
                                           ("kennzahl.yml", "2026-12-02T07:00:00Z", {"days": "1"})])

    def test_a_chain_of_days_starts_each_slot_once_on_time(self):
        # Second review R1: five days of real hops (HOP_MINUTES, hand-over a few minutes later).
        runs, since, now, starts, problems = {}, "2026-12-01T19:00:00Z", t("2026-12-01T19:03:00Z"), [], 0
        while now < t("2026-12-06T19:00:00Z"):
            checked, bad, github, _, _ = hop(conductor.iso(now), since=since, runs=runs, hop_minutes=conductor.HOP_MINUTES)
            runs, since, problems = github.runs, conductor.iso(checked), problems + bad
            starts += github.started
            now = checked + dt.timedelta(minutes=4)
        expected = [(s.workflow, conductor.iso(m)) for s, m in conductor.occurrences(t("2026-12-01T19:00:00Z"), t("2026-12-06T19:00:00Z"))]
        self.assertEqual(problems, 0)
        self.assertEqual([(w, when) for w, when, _ in starts], expected)  # each once, at its minute
        sunday = [i for w, when, i in starts if w == "ui-stress.yml" and when.startswith("2026-12-06")]
        self.assertEqual(sunday, [{"night": "true", "photos": "50000", "minutes": "45"}])

    def test_a_gap_is_reported_once_at_any_hop_boundary(self):
        # R1 (3): the daily build never ran on 1.12.; whatever the hop boundaries, exactly one red.
        runs = self.night_done("2026-12-01")
        del runs["daily-build.yml"]
        for first in ("2026-12-01T06:01:00Z", "2026-12-01T09:00:00Z", "2026-12-01T09:28:00Z"):
            with self.subTest(first=first):
                class NoStart(FakeGitHub):
                    def start(self, slot):
                        raise conductor.ApiError("blocked")
                reds, since, now = 0, conductor.iso(t(first) - dt.timedelta(minutes=1)), t(first)
                while now < t("2026-12-02T00:00:00Z"):
                    clock = FakeClock(conductor.iso(now))
                    github = NoStart(clock, runs)
                    said = []
                    old, conductor.say = conductor.say, said.append
                    try:
                        checked, _ = conductor.run_clock(t(since), clock=clock, sleep=clock.sleep, start=github.start,
                                                         reader=github.reader, hop_minutes=conductor.HOP_MINUTES,
                                                         waiting=lambda now: (-1, ""), flights=no_testflight, still=main_moved)
                    finally:
                        conductor.say = old
                    reds += sum("CONDUCTOR_MISSED daily-build.yml" in line for line in said)
                    since, now = conductor.iso(checked), checked + dt.timedelta(minutes=3)
                self.assertEqual(reds, 1)

    def test_a_day_without_slots_holds_the_full_hop(self):
        checked, problems, github, clock, said = hop("2026-12-02T09:00:00Z", since="2026-12-02T08:59:00Z",
                                                     runs=self.night_done("2026-12-02"))
        self.assertEqual((github.started, problems), ([], 0))
        self.assertEqual(conductor.iso(checked), "2026-12-02T14:00:00Z")

    def test_a_second_chain_starts_nothing_twice(self):
        _, _, github, _, _ = hop("2026-12-01T22:00:00Z", since="2026-12-01T21:55:00Z")
        _, problems, github2, _, said = hop("2026-12-01T23:45:00Z", since="2026-12-01T23:40:00Z", runs=github.runs)
        first = {w for w, _, _ in github.started}
        self.assertEqual([w for w, _, _ in github2.started if w in first], [])
        self.assertEqual([w for w, _, _ in github2.started], ["daily-build.yml"])  # its own slot, 03:30
        self.assertEqual(problems, 0)
        self.assertIn("CONDUCTOR_DONE code-checks.yml", "\n".join(said))

    def test_a_late_schedule_of_github_counts(self):
        runs = {"nightly.yml": [{"id": 5, "event": "schedule", "head_branch": "main", "created_at": "2026-12-02T01:03:00Z",
                                 "actor": {"login": "fuxinger"}}]}
        _, _, github, _, _ = hop("2026-12-02T01:05:00Z", since="2026-12-02T01:04:00Z", runs=runs)
        self.assertNotIn("nightly.yml", [w for w, _, _ in github.started])

    def test_a_run_listed_a_little_before_its_slot_counts(self):
        # R1 (4): clock skew between the API and the runner.
        runs = {"nightly.yml": [{"id": 5, "event": "workflow_dispatch", "head_branch": "main", "created_at": "2026-12-02T00:59:59Z",
                                 "actor": {"login": conductor.BOT}}]}
        _, _, github, _, _ = hop("2026-12-02T01:05:00Z", since="2026-12-02T01:04:00Z", runs=runs)
        self.assertNotIn("nightly.yml", [w for w, _, _ in github.started])

    def test_a_broken_chain_catches_up_one_at_a_time_and_only_warns_for_the_past(self):
        # Restarted by a push at 02:29 (no since) after the chain died at 00:00: the slots since
        # 23:30 are still in their windows (3 hours); they start late, one every RETRY_MINUTES (R1 (9)).
        _, problems, github, _, said = hop("2026-12-02T02:29:00Z")
        # The daily build (03:30) and the numbers (07:00) come later in this hop, each at its minute.
        on_time = [(w, when) for w, when, _ in github.started if w in ("daily-build.yml", "kennzahl.yml")]
        self.assertEqual(on_time, [("daily-build.yml", "2026-12-02T03:30:00Z"), ("kennzahl.yml", "2026-12-02T07:00:00Z")])
        late = [(w, when) for w, when, _ in github.started if (w, when) not in on_time]
        self.assertEqual(sorted(w for w, _ in late), ["code-checks.yml", "codeql.yml", "nightly.yml", "sanitize.yml", "ui-stress.yml", "ui.yml"])
        times = [t(when) for _, when in late]
        self.assertTrue(all(b - a >= dt.timedelta(minutes=conductor.RETRY_MINUTES) for a, b in zip(times, times[1:])), late)
        self.assertIn("late=10740s", "\n".join(said))  # code-checks, 23:30 -> 02:29
        # The day before (no runs in the fake) was missed before this chain: a warning, not red (R1 (8)).
        self.assertEqual(problems, 0)
        self.assertIn("::warning::CONDUCTOR_MISSED", "\n".join(said))
        self.assertNotIn("::error::", "\n".join(said))

    def test_a_cancelled_sanitizer_run_is_missed_and_a_cancelled_daily_build_stays_done(self):
        # BEFUNDE Z450: the Thread Sanitizer never gives way, like the daily build; so its run cancelled by hand counted as
        # done, and no build of the owner's looks at it any more (A189): a night without it that nobody heard of. It is not
        # started again either (second review of Z450, M1): a green second run would hide a data race the first had found.
        def cancelled(workflow, times=1):
            runs = self.night_done("2026-12-02", but=(workflow,))
            hour = {"sanitize.yml": "01", "nightly.yml": "01", "daily-build.yml": "03"}[workflow]
            runs[workflow] = [{"id": 70 + i, "event": "workflow_dispatch", "head_branch": "main", "conclusion": "cancelled",
                               "created_at": f"2026-12-02T{hour}:3{i}:00Z", "actor": {"login": conductor.BOT}} for i in range(times)]
            return runs

        def said_of(workflow, now, since):
            actions = conductor.decide(t(now), t(since), FakeGitHub(FakeClock(now), cancelled(workflow)).reader(t("2026-11-29T00:00:00Z")))
            return [(a, detail) for a, slot, moment, detail in actions if slot.workflow == workflow and moment.day == 2]

        self.assertEqual(said_of("sanitize.yml", "2026-12-02T02:00:00Z", "2026-12-02T01:55:00Z"), [])
        self.assertEqual(said_of("sanitize.yml", "2026-12-02T04:12:00Z", "2026-12-02T04:05:00Z"),
                         [("missed", "1 run(s) cancelled, none finished")])
        self.assertEqual(said_of("nightly.yml", "2026-12-02T02:00:00Z", "2026-12-02T01:55:00Z"),
                         [("start", "restart: run 70 was cancelled (1 of 2)")])
        self.assertEqual([a for a, _ in said_of("daily-build.yml", "2026-12-02T04:00:00Z", "2026-12-02T03:55:00Z")], ["done"])
        self.assertEqual({(slot.workflow, slot.cancelled) for slot in conductor.TIMETABLE if slot.cancelled != "restart"},
                         {("daily-build.yml", "done"), ("kennzahl.yml", "done"), ("sanitize.yml", "missed")})
        self.assertTrue(all(slot.cancelled == "restart" for slot in conductor.TIMETABLE if slot.yields))
        # The clock itself: no second start, and red when the window closes.
        _, problems, github, _, said = hop("2026-12-02T04:00:00Z", since="2026-12-02T03:55:00Z", runs=cancelled("sanitize.yml"))
        self.assertNotIn("sanitize.yml", [w for w, _, _ in github.started])
        self.assertEqual(problems, 1)
        self.assertEqual("\n".join(said).count("::error::CONDUCTOR_MISSED sanitize.yml slot=2026-12-02T01:10:00Z: 1 run(s) cancelled"), 1)

    def test_missed_slots_are_red_once_along_the_chain(self):
        runs = self.night_done("2026-12-01")
        del runs["daily-build.yml"]
        # Still inside its window (03:30 to 09:30): started late, not missed.
        _, problems, github, _, _ = hop("2026-12-01T08:00:00Z", since="2026-12-01T07:59:00Z", runs=runs)
        self.assertEqual((problems, [w for w, _, _ in github.started]), (0, ["daily-build.yml"]))
        runs = self.night_done("2026-12-01")
        del runs["daily-build.yml"]
        # Checked last at 06:01 (start failed), now 11:01 at the hop's end: the window closed: red (R1 (3)).
        actions = conductor.decide(t("2026-12-01T11:01:00Z"), t("2026-12-01T06:01:00Z"), FakeGitHub(FakeClock("2026-12-01T11:01:00Z"), runs).reader(
            t("2026-11-29T00:00:00Z")))
        self.assertEqual([(a, s.workflow) for a, s, m, d in actions if a == "missed"], [("missed", "daily-build.yml")])
        # The next hop knows it was reported (since is after the window's end).
        _, problems, _, _, _ = hop("2026-12-01T14:31:00Z", since="2026-12-01T14:31:00Z", runs=runs)
        self.assertEqual(problems, 0)

    def test_a_failed_start_is_red_and_tried_again_soon(self):
        # R1 (5): the last slot of the night is tried again after RETRY_MINUTES, not hours later.
        _, problems, github, _, said = hop("2026-12-02T03:29:00Z", since="2026-12-02T03:28:00Z",
                                           runs=self.night_done("2026-12-02", but=("daily-build.yml",)),
                                           fail=("daily-build.yml",))
        self.assertEqual(problems, 1)
        self.assertIn("::error::CONDUCTOR_ERROR daily-build.yml", "\n".join(said))
        self.assertEqual([(w, when) for w, when, _ in github.started], [("daily-build.yml", "2026-12-02T03:35:00Z")])

    def test_unreadable_runs_start_only_what_came_due(self):
        clock = FakeClock("2026-12-02T01:00:00Z")

        def runs_of(workflow):
            raise conductor.ApiError("GET runs: HTTP Error 502")
        actions = conductor.decide(clock.now, clock.now - dt.timedelta(minutes=1), runs_of)
        self.assertEqual([s.workflow for a, s, m, d in actions if a == "start"], ["nightly.yml"])
        # R1 (4): a second hop that cannot read the list does not start the night again.
        actions = conductor.decide(t("2026-12-02T03:31:00Z"), t("2026-12-02T03:00:00Z"), runs_of)
        self.assertEqual([s.workflow for a, s, m, d in actions if a == "start"], ["daily-build.yml"])
        self.assertTrue({a for a, s, m, d in actions} <= {"start", "unknown"})

    def test_a_crash_while_checking_never_ends_the_hop_early(self):
        # R1 (2): a cut-off connection (http.client) inside a check is a red line, then the clock
        # looks again soon and holds its hop; never runs back to back.
        calls = []

        def reader(_):
            def runs_of(workflow):
                calls.append(workflow)
                if len(calls) < 3:
                    raise ConnectionResetError("reset by peer")
                return []
            return runs_of
        checked, problems, github, _, said = hop("2026-12-02T00:59:00Z", since="2026-12-02T00:58:00Z", reader=reader)
        self.assertGreaterEqual(problems, 1)
        self.assertIn("::error::CONDUCTOR_ERROR check at", "\n".join(said))
        self.assertEqual(conductor.iso(checked), "2026-12-02T05:59:00Z")
        self.assertIn("nightly.yml", [w for w, _, _ in github.started])

    def test_a_window_that_closes_while_the_runs_are_unreadable_is_reported_once(self):
        # B-R4-05 (2.12.2026): the daily build's window (until 09:30) closes while the run list cannot be read; before,
        # since moved past it and its gap was never reported. Now once, as soon as the list answers again (09:45).
        runs = self.night_done("2026-12-01")
        del runs["daily-build.yml"]
        readable = FakeGitHub(FakeClock("2026-12-01T09:20:00Z"), runs).reader

        def reader(created_after):
            if created_after + dt.timedelta(days=2) < t("2026-12-01T09:45:00Z"):
                def runs_of(workflow):
                    raise conductor.ApiError("GET runs: HTTP Error 502")
                return runs_of
            return readable(created_after)
        checked, problems, github, _, said = hop("2026-12-01T09:20:00Z", since="2026-12-01T09:19:00Z", runs=runs,
                                                 reader=reader, hop_minutes=60)
        text = "\n".join(said)
        self.assertIn("CONDUCTOR_UNKNOWN daily-build.yml", text)
        self.assertEqual(text.count("::error::CONDUCTOR_MISSED daily-build.yml slot=2026-12-01T03:30:00Z"), 1)
        self.assertEqual(problems, 1)
        self.assertEqual(github.started, [])
        self.assertEqual(conductor.iso(checked), "2026-12-01T10:20:00Z")

    @staticmethod
    def night_done(day, but=()):
        """Runs for every slot of the night before `day` and of its morning, 23:00 to 08:00 (by the clock, on time)."""
        runs = {}
        start = t(f"{day}T00:00:00Z") - dt.timedelta(hours=1)
        for slot, moment in conductor.occurrences(start, start + dt.timedelta(hours=9)):
            if slot.workflow in but:
                continue
            runs.setdefault(slot.workflow, []).append({"id": 1, "event": "workflow_dispatch", "head_branch": "main",
                                                       "created_at": conductor.iso(moment), "actor": {"login": conductor.BOT}})
        return runs


class ApiTests(unittest.TestCase):
    def test_a_start_is_never_sent_twice(self):
        # R2 K3: a POST whose answer was cut off may have arrived; it is not sent again.
        import http.client
        calls = []

        def urlopen(request, timeout):
            calls.append(request.get_method())
            raise http.client.RemoteDisconnected("cut off")
        old = (conductor.urllib.request.urlopen, conductor.time.sleep, dict(os.environ))
        conductor.urllib.request.urlopen, conductor.time.sleep = urlopen, lambda s: None
        os.environ.update(GITHUB_REPOSITORY="o/r", GH_TOKEN="x")
        try:
            with self.assertRaises(conductor.ApiError):
                conductor.api("actions/workflows/ui.yml/dispatches", method="POST", body={"ref": "main"})
            self.assertEqual(calls, ["POST"])
            with self.assertRaises(conductor.ApiError):
                conductor.api("actions/workflows/ui.yml/runs")
            self.assertEqual(calls.count("GET"), 4)
        finally:
            conductor.urllib.request.urlopen, conductor.time.sleep = old[0], old[1]
            os.environ.clear()
            os.environ.update(old[2])


class JobsWithoutAMacTests(unittest.TestCase):
    """While it sleeps the clock looks for night runs that got no Mac (requeue_no_runner.sweep; E30-113, 22.12.2026)."""

    def rest(self, seconds, took=0.0):
        now, naps, looks = [0.0], [], []

        def look():
            looks.append(now[0])
            now[0] += took
        conductor.rest_and_look(look, nap=naps.append, clock=lambda: now[0])(seconds)
        return looks, naps

    def test_it_looks_every_five_minutes_and_never_makes_a_slot_late(self):
        self.assertEqual(self.rest(1800), ([0.0], [300]))  # a long sleep is cut: the clock sleeps on until its slot
        self.assertEqual(self.rest(300, took=40.0), ([0.0], [260.0]))  # while a night run runs: the look is part of the rest
        self.assertEqual(self.rest(300, took=400.0), ([0.0], [0.0]))
        # The slowest look: its last question just before its minute is over, three tries of 60 s with 15 s between.
        self.assertGreaterEqual(conductor.LOOK_NEEDS, conductor.requeue_no_runner.SWEEP_SECONDS + 3 * 60 + 15)
        self.assertLess(conductor.LOOK_NEEDS, conductor.RETRY_MINUTES * 60)
        self.assertEqual(self.rest(269), ([], [269.0]))  # soon a slot: no look
        self.assertEqual(self.rest(1), ([], [1.0]))

    def test_the_night_runs_start_as_before(self):
        # A whole night with the look: the same starts at the same times as without it.
        def night(looks=None):
            clock = FakeClock("2026-12-22T01:00:00Z")
            github = FakeGitHub(clock, None, ())
            sleep = clock.sleep if looks is None else conductor.rest_and_look(
                lambda: (looks.append(clock.now), clock.sleep(20)), nap=clock.sleep, clock=lambda: clock.now.timestamp())
            old, conductor.say = conductor.say, lambda text: None
            try:
                conductor.run_clock(t("2026-12-22T00:55:00Z"), clock=clock, sleep=sleep, start=github.start, reader=github.reader,
                                    hop_minutes=300, waiting=lambda now: (-1, ""), flights=no_testflight, still=main_moved)
            finally:
                conductor.say = old
            return github.started
        looks = []
        self.assertEqual(night(looks), night())
        self.assertGreater(len(looks), 40)
        gaps = [(b - a).total_seconds() for a, b in zip(looks, looks[1:])]
        self.assertLessEqual(max(gaps), 420)

    def test_a_night_restarted_during_a_long_rest_gives_way(self):
        import test_requeue_no_runner as guard

        for lost_reply in (False, True):
            with self.subTest(lost_reply=lost_reply):
                clock = FakeClock("2026-12-22T03:30:00Z")
                api = guard.Api(guard.NIGHT)
                run = dict(api.run, actor={"login": conductor.BOT})
                api.answers["actions/runs"] = {"total_count": 1, "workflow_runs": [run]}
                runs = ClockTests.night_done("2026-12-22", but=("daily-build.yml", "kennzahl.yml"))
                runs["ui.yml"] = [run]
                github = NightGitHub(clock, runs, length=105)
                seen, sent, checks = {}, [], []

                def send(path):
                    sent.append(path)
                    run.update(run_attempt=2, status="in_progress", conclusion=None)
                    api.answers["actions/runs"] = {"total_count": 0, "workflow_runs": []}
                    if lost_reply:
                        raise conductor.ui_evidence.ApiError("lost reply")

                def look():
                    return conductor.requeue_no_runner.sweep(seen, call=api, now=clock.now, env={"GITHUB_REPOSITORY": guard.REPO},
                                                             restart=lambda env, get: conductor.requeue_no_runner.main(env, get, send))

                def waiting(now):
                    checks.append(now)
                    return (200, "a pull request") if now < t("2026-12-22T03:40:00Z") else (-1, "")

                rest = conductor.rest_and_look(look, nap=clock.sleep, clock=lambda: clock.now.timestamp())
                with mock.patch.object(conductor, "say"), mock.patch("builtins.print"):
                    _, problems = conductor.run_clock(t("2026-12-22T03:29:00Z"), clock=clock, sleep=rest, start=github.start,
                                                      reader=github.reader, waiting=waiting, cancel=lambda r: conductor.cancel_run(r, github.get),
                                                      judge=lambda r: (False, "no result"), flights=no_testflight, still=main_moved)
                self.assertEqual(sent, ["actions/runs/50956806863/rerun-failed-jobs"])
                self.assertEqual(checks[:1], [t("2026-12-22T03:35:00Z")])
                self.assertEqual(github.posted, [50956806863])
                self.assertEqual(problems, 0)

    def test_the_clock_uses_it_and_may_read_what_it_needs(self):
        rows, calls = [], []
        with mock.patch.object(conductor, "run_clock", lambda since, sleep: (sleep(300), (since, 0))[1]), \
                mock.patch.object(conductor.time, "sleep", rows.append), \
                mock.patch.object(conductor.requeue_no_runner, "sweep", calls.append), \
                mock.patch.dict(os.environ, {"GITHUB_OUTPUT": os.devnull}):
            conductor.main(["run", "--since", "2026-12-01T22:00:00Z"])
        self.assertEqual((len(rows), calls), (1, [{}]))
        with open(os.path.join(HERE, "..", "..", "workflows", "conductor.yml"), encoding="utf-8") as f:
            rights = re.search(r"\n    permissions:\n((?:      .*\n)+)", f.read()).group(1)
        self.assertEqual(sorted(line.strip() for line in rights.splitlines()),
                         ["actions: write", "checks: read", "contents: read", "pull-requests: read"])


class CommandTests(unittest.TestCase):
    def test_writes_since_for_the_next_run(self):
        out = os.path.join(os.environ.get("TMPDIR", "/tmp"), f"conductor-out-{os.getpid()}")
        old = (conductor.run_clock, os.environ.get("GITHUB_OUTPUT"))
        seen = {}

        def fake(since, sleep):
            seen["since"] = since
            return t("2026-12-02T03:00:00Z"), 0
        conductor.run_clock, os.environ["GITHUB_OUTPUT"] = fake, out
        try:
            self.assertEqual(conductor.main(["run", "--since", "2026-12-01T22:00:00Z"]), 0)
            self.assertEqual(conductor.main(["run", "--since", ""]), 0)
            with open(out, encoding="utf-8") as f:
                self.assertEqual(f.read(), "since=2026-12-02T03:00:00Z\n" * 2)
        finally:
            conductor.run_clock = old[0]
            if old[1] is None:
                os.environ.pop("GITHUB_OUTPUT", None)
            else:
                os.environ["GITHUB_OUTPUT"] = old[1]
            if os.path.exists(out):
                os.remove(out)
        self.assertIsNone(seen["since"])


FIXTURES = os.path.join(HERE, "fixtures")
# E30-22: the night of 2.12.2026 as GitHub listed it (cut): all five night runs cancelled; jobs of ui.yml and nightly.yml.
with open(os.path.join(FIXTURES, "e30-22", "night-2026-12-02.json"), encoding="utf-8") as _f:
    NIGHT = json.load(_f)


def fixture_log(name):
    """A cut job log: the acceptance logs of Ü3 (fixtures/ue3, as test_ui_evidence reads them) or fixtures/e30-22."""
    for folder in ("ue3", "e30-22"):
        path = os.path.join(FIXTURES, folder, f"{name}.txt")
        if os.path.exists(path):
            with open(path, encoding="utf-8") as f:
                return f.read()
    raise FileNotFoundError(name)


class NightGitHub(FakeGitHub):
    """Runs with a status: a start makes a running run of the clock that ends green after `length`; get() serves
    GET actions/runs/{id} and POST actions/runs/{id}/cancel for conductor.cancel_run, as GitHub does."""

    def __init__(self, clock, runs=None, length=60):
        super().__init__(clock, runs)
        self.posted, self.length = [], dt.timedelta(minutes=length)

    def start(self, slot):
        super().start(slot)
        run = self.runs[slot.workflow][-1]
        run.update(path=f".github/workflows/{slot.workflow}", status="in_progress", conclusion=None,
                   updated_at=run["created_at"])

    def reader(self, created_after):
        for runs in self.runs.values():
            for run in runs:
                if run.get("status") == "in_progress" and t(run["created_at"]) + self.length <= self.clock.now:
                    run.update(status="completed", conclusion="success", updated_at=conductor.iso(self.clock.now))
        return super().reader(created_after)

    def get(self, path, method="GET", **params):
        run = next(r for runs in self.runs.values() for r in runs if r["id"] == int(path.split("/")[2]))
        if method == "POST":
            self.posted.append(run["id"])
            run.update(status="completed", conclusion="cancelled", updated_at=conductor.iso(self.clock.now))
            return {}
        return dict(run)


def night_hop(start, since, waiting, judge=None, runs=None, hop_minutes=300):
    clock = FakeClock(start)
    github = NightGitHub(clock, runs)
    said, judged = [], []

    def fake_judge(run):
        judged.append(run["id"])
        return judge(run) if judge else (False, "no result: the cancel came before a verdict")
    old_say, conductor.say = conductor.say, said.append
    try:
        checked, problems = conductor.run_clock(
            t(since), clock=clock, sleep=clock.sleep, start=github.start, reader=github.reader, hop_minutes=hop_minutes,
            waiting=lambda now: (conductor.PR_WAIT_SECONDS, waiting(now, github)) if waiting(now, github) else (-1, ""),
            cancel=lambda run: conductor.cancel_run(run, get=github.get),
            judge=fake_judge, flights=no_testflight, still=main_moved)
    finally:
        conductor.say = old_say
    return problems, github, said, judged


class YieldTests(unittest.TestCase):
    """E30-22 with E30-31 (1) (Fuchs 2.12.2026): night runs give way to pull requests; a red before the cancel stays."""

    def test_only_the_clocks_own_night_runs_may_be_cancelled(self):
        runs = {conductor.workflow_of(r): r for r in NIGHT["night_runs"]}
        # The five night runs of 2.12.2026 were the clock's own; the daily build is never cancelled (TestFlight goes on).
        self.assertEqual({w for w, r in runs.items() if conductor.own(r)},
                         {"code-checks.yml", "ui-stress.yml", "nightly.yml", "codeql.yml", "ui.yml"})
        ui = runs["ui.yml"]
        for other in ({"event": "pull_request", "head_branch": "a-branch"}, {"actor": {"login": "someone"}},
                      {"event": "schedule"}, {"head_branch": "a-branch"}, {"path": ".github/workflows/testflight.yml"},
                      {"path": ".github/workflows/daily-build.yml"}, {"path": ".github/workflows/conductor.yml"}):
            self.assertFalse(conductor.own(dict(ui, **other)), other)

    def test_a_cancelled_night_run_is_not_done_a_cancelled_daily_build_is(self):
        runs = {conductor.workflow_of(r): [r] for r in NIGHT["night_runs"]}
        runs["daily-build.yml"] = [dict(runs["daily-build.yml"][0], conclusion="cancelled")]
        actions = {(a, s.workflow) for a, s, m, d in conductor.decide(t("2026-12-02T03:40:00Z"), t("2026-12-02T03:35:00Z"),
                                                                     lambda workflow: runs.get(workflow, []))}
        self.assertIn(("start", "ui.yml"), actions)  # 02:10 + 180 min: still in its window, so it starts again
        self.assertIn(("done", "daily-build.yml"), actions)

    def test_a_cancel_reads_the_run_again_and_cancels_nothing_else(self):
        ui = dict(next(r for r in NIGHT["night_runs"] if r["path"].endswith("/ui.yml")), status="in_progress",
                  conclusion=None)
        for fresh, posted in ((ui, True), (dict(ui, status="completed", conclusion="success"), False),
                              (dict(ui, event="pull_request"), False), (dict(ui, actor={"login": "someone"}), False)):
            calls = []

            def get(path, method="GET", **params):
                calls.append((method, path))
                return fresh if method == "GET" else {}
            self.assertEqual(conductor.cancel_run(ui, get=get), posted)
            self.assertEqual(calls[0], ("GET", f"actions/runs/{ui['id']}"))
            self.assertEqual(("POST", f"actions/runs/{ui['id']}/cancel") in calls, posted)

    @staticmethod
    def judge(run_id, jobs, logs):
        def get(path, **params):
            assert path == f"actions/runs/{run_id}/jobs", path
            return {"jobs": jobs}
        return conductor.red_before_cancel({"id": run_id, "updated_at": ""}, get=get, log_of=lambda job_id: logs[job_id])

    def test_the_red_of_the_night_of_2_12_stays_red(self):
        # E30-31 (1): ui.yml run 46792965880 was cancelled at 02:52 while large-library ran; its log (job 143161634032)
        # had shown a red sweep since 02:31. The clock had counted the run as done (CONDUCTOR_DONE).
        red, why = self.judge(46792965880, NIGHT["jobs"]["46792965880"], {143161634032: fixture_log("143161634032")})
        self.assertTrue(red)
        self.assertIn("143161634032", why)

    def test_the_acceptance_logs(self):
        for job_id, red in ((143161634032, True), (142024654336, True), (141964601547, True), (142475965033, False),
                            (142051210038, False)):
            job = NIGHT["acceptance_jobs"][str(job_id)]
            self.assertEqual(self.judge(1, [job], {job_id: fixture_log(str(job_id))})[0], red, job_id)

    def test_cancelled_core_tests_are_red_only_with_a_red_test(self):
        # nightly.yml run 46783598100, cancelled at 01:14 in the core tests (logs cut; the two Thread Sanitizer logs
        # were not kept: here only their cancel line). Test names that hold "failed" are no red.
        cancel = "2026-12-02T01:14:26.5650200Z ##[error]The operation was canceled.\n"
        logs = {143127822602: fixture_log("143127822602"), 143127823014: fixture_log("143127823014"),
                143127822986: cancel, 143127823080: cancel}
        self.assertEqual(self.judge(46783598100, NIGHT["jobs"]["46783598100"], logs),
                         (False, "no result: the cancel came before a verdict"))
        logs[143127822602] = fixture_log("142997642477")  # the red core tests of job 142997642477 (1.12.2026)
        self.assertTrue(self.judge(46783598100, NIGHT["jobs"]["46783598100"], logs)[0])

    def test_a_red_the_kurzbefund_quotes_after_the_cancel_is_no_red_of_the_log(self):
        # Second review M3 (9.12.2026): the Kurzbefund step runs after the cancel (failure() || cancelled()) and quotes
        # the job's own files; in nightly.yml's macOS job the core tests write only into build/core.log. Here the real
        # red of nightly run 47958745539 (8.12., labels later) in a Kurzbefund after the real cancel of 2.12., as GitHub's
        # log shows it (kurzbefund.write; the shape of the real log of job 148333595181, test_kurzbefund.WithoutTests).
        found = conductor.kurzbefund.job_finding("Clean build, stress, load and app tests (macOS)",
                                                 [os.path.join(FIXTURES, "kurzbefund", "nightly-macos-47958745539.txt")],
                                                 "cancelled", None, None)
        lines, stamp = conductor.kurzbefund.markdown(found), "2026-12-02T01:14:41.0000000Z "
        shown = "\n".join([stamp + "KURZBEFUND_BEGIN"] + [stamp + line for line in lines]
                          + [stamp + "KURZBEFUND_END", stamp + "##[error]" + lines[0]] + lines[1:]) + "\n"
        self.assertTrue(conductor.SWIFT_RED.search(shown))  # it quotes the red test lines
        cancel = "2026-12-02T01:14:26.5650200Z ##[error]The operation was canceled.\n"
        logs = {143127822602: fixture_log("143127822602"), 143127823014: fixture_log("143127823014") + shown,
                143127822986: cancel, 143127823080: cancel}
        self.assertEqual(self.judge(46783598100, NIGHT["jobs"]["46783598100"], logs),
                         (False, "no result: the cancel came before a verdict"))
        # A red the log itself showed before the cancel stays red, with a Kurzbefund after it or not.
        logs[143127822602] = fixture_log("142997642477") + shown
        self.assertTrue(self.judge(46783598100, NIGHT["jobs"]["46783598100"], logs)[0])

    def test_a_part_of_the_core_tests_without_a_runner_is_no_red_of_a_cancelled_night(self):
        # Z413 (23.12.2026): the sum of the parts is red before the cancel, but no test was; a red part still is one.
        def jobs(steps):
            part = {"id": 1, "name": "Core tests, map (Linux)", "conclusion": "failure" if steps else "cancelled", "steps": steps,
                    "completed_at": "2026-12-23T02:19:00Z"}
            whole = {"id": 2, "name": "Core tests (Linux)", "conclusion": "failure", "completed_at": "2026-12-23T02:20:00Z",
                     "steps": [{"name": "Every part of the core tests green", "conclusion": "failure", "number": 2}]}
            stopped = {"id": 3, "name": "UI build", "conclusion": "cancelled", "completed_at": "2026-12-23T02:30:00Z", "steps": []}
            return [part, whole, stopped]
        self.assertEqual(self.judge(5, jobs([]), {}), (False, "no result: the cancel came before a verdict"))
        red = self.judge(5, jobs([{"name": "Build and test", "conclusion": "failure", "number": 5}]), {})
        self.assertEqual(red, (True, "job 'Core tests, map (Linux)' failed before the cancel"))

    def test_a_failure_before_the_cancel_is_red_one_after_it_is_not(self):
        jobs, logs = NIGHT["jobs"]["46792965880"], {143161634032: "2026-12-02T02:51:55Z UI_PASS large-library first: x\n"}
        self.assertFalse(self.judge(46792965880, jobs, logs)[0])
        # Core tests (Linux) ended at 02:19, before the cancel (02:52:49): red. UI summary ended at 02:53:39, after it.
        early = [dict(j, conclusion="failure") if j["name"] == "Core tests (Linux)" else j for j in jobs]
        self.assertTrue(self.judge(46792965880, early, logs)[0])
        late = [dict(j, conclusion="failure") if j["name"].startswith("UI summary") else j for j in jobs]
        self.assertFalse(self.judge(46792965880, late, logs)[0])
        self.assertTrue(self.judge(46792965880, jobs, {143161634032: None})[0])  # a log that is gone stays red

    def test_the_night_of_2_12_is_not_done_and_its_red_is_reported(self):
        # The first run of the clock after the merge (no since) reads the real night of 2.12.2026: five night runs
        # cancelled, counted as done until now. Before this chain, so warnings; the large-library red is among them.
        logs = {143161634032: fixture_log("143161634032"), 143127822602: fixture_log("143127822602"),
                143127823014: fixture_log("143127823014")}

        def get(path, **params):
            return {"jobs": NIGHT["jobs"].get(path.split("/")[2], [])}
        clock = FakeClock("2026-12-02T20:00:00Z")
        runs = {conductor.workflow_of(r): [r] for r in NIGHT["night_runs"]}
        said = []
        old_say, conductor.say = conductor.say, said.append
        try:
            _, problems = conductor.run_clock(
                None, clock=clock, sleep=clock.sleep, start=FakeGitHub(clock).start,
                reader=lambda after: lambda workflow: runs.get(workflow, []),
                hop_minutes=1, waiting=lambda now: (-1, ""), cancel=lambda run: self.fail("nothing runs"),
                judge=lambda run: conductor.red_before_cancel(run, get=get, log_of=lambda job_id: logs.get(job_id, "")),
                flights=no_testflight, still=main_moved)
        finally:
            conductor.say = old_say
        text = "\n".join(said)
        self.assertEqual(problems, 0)
        self.assertIn("::warning::CONDUCTOR_NIGHT_RED ui.yml run 46792965880 slot=2026-12-02T02:10:00Z", text)
        self.assertIn("::warning::CONDUCTOR_YIELDED nightly.yml run 46783598100", text)
        # The five night slots (none finished), the Thread Sanitizer's and the numbers of 07:00, whose slots came later.
        self.assertEqual(text.count("::warning::CONDUCTOR_MISSED"), 7)
        self.assertIn("::warning::CONDUCTOR_MISSED kennzahl.yml slot=2026-12-02T07:00:00Z", text)
        self.assertIn("CONDUCTOR_DONE daily-build.yml", text)

    def test_a_data_race_before_the_cancel_stays_red(self):
        # Second review of A189, M4: the Thread Sanitizer's own words were no red test, so a race in a cancelled job was lost.
        job = {"id": 7, "name": "Thread Sanitizer / Thread Sanitizer, core (Linux)", "conclusion": "cancelled",
               "completed_at": "2026-12-23T01:40:00Z", "steps": [{"name": "Tests", "number": 3, "conclusion": "cancelled"}]}
        script = "2026-12-23T01:10:00Z ##[group]Run grep -aE \"error:|ThreadSanitizer:\" ../build/tsan-app.log\n"
        race = script + "2026-12-23T01:30:00Z WARNING: ThreadSanitizer: data race (pid=1)\n"
        self.assertEqual(self.judge(5, [job], {7: race}), (True, f"a data race in the log of '{job['name']}' (job 7)"))
        self.assertEqual(self.judge(5, [job], {7: script})[0], False)

    def test_the_thread_sanitizer_at_night_gives_way_to_nothing(self):
        # It needs no Mac, and no build of the owner's runs it any more (A189, E30-125): the night has to.
        slot = next(s for s in conductor.TIMETABLE if s.workflow == "sanitize.yml")
        self.assertEqual((slot.yields, slot.inputs), (False, ()))
        run = dict(next(iter(NIGHT["night_runs"])), path=".github/workflows/sanitize.yml", status="in_progress", conclusion=None)
        self.assertFalse(conductor.own(run))
        self.assertTrue(conductor.own(dict(run, path=".github/workflows/nightly.yml")))
        root = os.path.join(HERE, "..", "..", "..")
        with open(os.path.join(root, ".github", "workflows", "sanitize.yml"), encoding="utf-8") as f:
            sanitize = f.read()
        self.assertEqual(sanitize.count("      linux:\n"), 2)  # started by the clock and called: on unless said otherwise
        self.assertEqual(re.findall(r"      linux:\n        description: .+\n        type: boolean\n        default: (\w+)", sanitize), ["true", "true"])
        self.assertIn("(Linux)\n    if: ${{ inputs.linux }}\n", sanitize)
        with open(os.path.join(root, ".github", "workflows", "nightly.yml"), encoding="utf-8") as f:
            self.assertIn("      mac: ${{ !inputs.only_tsan }}\n      linux: ${{ inputs.only_tsan }}\n", f.read())

    def test_a_night_run_gives_way_and_starts_again_in_a_gap(self):
        runs = ClockTests.night_done("2026-12-03", but=("ui.yml", "daily-build.yml"))
        # A run by hand on main and a pull request's run are never the clock's to cancel.
        runs["ui.yml"] = [{"id": 7, "event": "workflow_dispatch", "head_branch": "main", "path": ".github/workflows/ui.yml",
                           "created_at": "2026-12-03T02:20:00Z", "actor": {"login": "someone"}, "status": "in_progress"}]

        def waiting(now, github):
            return "run 9: UI build waits 200 s for a Mac" if t("2026-12-03T02:40:00Z") <= now < t("2026-12-03T03:00:00Z") else ""
        problems, github, said, judged = night_hop("2026-12-03T02:05:00Z", "2026-12-03T02:04:00Z", waiting, runs=runs)
        text = "\n".join(said)
        ui = [when for w, when, _ in github.started if w == "ui.yml"]
        self.assertEqual(ui, ["2026-12-03T02:10:00Z", "2026-12-03T03:00:00Z"])
        self.assertEqual(github.posted, [1001])
        self.assertEqual(judged, [1001])
        self.assertIn("CONDUCTOR_YIELD ui.yml run 1001 cancelled", text)
        self.assertIn("CONDUCTOR_HOLD ui.yml", text)
        self.assertIn("CONDUCTOR_NO_RESULT ui.yml run 1001", text)
        self.assertIn("CONDUCTOR_DONE ui.yml slot=2026-12-03T02:10:00Z: run 1002", text)
        self.assertIn(("daily-build.yml", "2026-12-03T03:30:00Z"), [(w, when) for w, when, _ in github.started])
        self.assertEqual(problems, 0)

    def test_a_failed_read_before_a_cancel_does_not_count_as_a_request(self):
        for failed in ("GET", "POST"):
            with self.subTest(failed=failed):
                clock = FakeClock("2026-12-03T02:05:00Z")
                github = NightGitHub(clock, ClockTests.night_done("2026-12-03", but=("ui.yml",)))
                calls, said = [], []

                def get(path, method="GET", **params):
                    calls.append((method, clock.now.minute))
                    if method == failed and clock.now.minute == 20:
                        raise conductor.ApiError(f"{method} {path}: HTTP Error 502")
                    return github.get(path, method)

                def reader(after):
                    if failed == "POST" and clock.now >= t("2026-12-03T02:30:00Z"):
                        github.runs["ui.yml"][0].update(status="completed", conclusion="cancelled", updated_at="2026-12-03T02:30:00Z")
                    return github.reader(after)

                def waiting(now):
                    return (200, "a pull request") if 20 <= now.minute < 40 else (-1, "")

                with mock.patch.object(conductor, "say", said.append):
                    _, problems = conductor.run_clock(t("2026-12-03T02:04:00Z"), clock=clock, sleep=clock.sleep, start=github.start,
                                                      reader=reader, hop_minutes=45, waiting=waiting, cancel=lambda r: conductor.cancel_run(r, get),
                                                      judge=lambda r: (False, "no result"), flights=no_testflight, still=main_moved)
                self.assertEqual(calls, [("GET", 20), ("GET", 25), ("POST", 25)] if failed == "GET" else [("GET", 20), ("POST", 20)])
                self.assertEqual("\n".join(said).count("CONDUCTOR_YIELD_FAILED"), 1)
                self.assertEqual("\n".join(said).count("CONDUCTOR_NO_RESULT ui.yml run 1001"), 1)
                self.assertEqual(problems, 0)

    def test_a_slow_cancel_is_looked_at_again_soon(self):
        runs = ClockTests.night_done("2026-12-03", but=("ui.yml", "daily-build.yml"))

        def waiting(now, github):
            return "a pull request" if t("2026-12-03T02:40:00Z") <= now < t("2026-12-03T02:45:00Z") else ""

        def slow_get(path, method="GET", **params):  # GitHub ends the run only at the next look
            run = next(r for rs in github.runs.values() for r in rs if r["id"] == int(path.split("/")[2]))
            if method == "POST":
                github.posted.append(run["id"])
                run["cancel_at"] = github.clock.now + dt.timedelta(minutes=7)
                return {}
            if "cancel_at" in run and github.clock.now >= run["cancel_at"]:
                run.update(status="completed", conclusion="cancelled", updated_at=conductor.iso(run["cancel_at"]))
            return dict(run)
        clock = FakeClock("2026-12-03T02:05:00Z")
        github = NightGitHub(clock, runs)
        plain_reader = github.reader

        def reader(created_after):
            for rs in github.runs.values():
                for r in rs:
                    if "cancel_at" in r and clock.now >= r["cancel_at"]:
                        r.update(status="completed", conclusion="cancelled", updated_at=conductor.iso(r["cancel_at"]))
            return plain_reader(created_after)
        said = []
        old_say, conductor.say = conductor.say, said.append
        try:
            conductor.run_clock(t("2026-12-03T02:04:00Z"), clock=clock, sleep=clock.sleep, start=github.start, reader=reader,
                                hop_minutes=120, cancel=lambda run: conductor.cancel_run(run, get=slow_get),
                                waiting=lambda now: (conductor.PR_WAIT_SECONDS, "a pull request") if waiting(now, github) else (-1, ""),
                                judge=lambda run: (False, "no result"), flights=no_testflight, still=main_moved)
        finally:
            conductor.say = old_say
        self.assertEqual(github.posted, [1001])
        self.assertEqual([when for w, when, _ in github.started if w == "ui.yml"], ["2026-12-03T02:10:00Z", "2026-12-03T02:50:00Z"])
        self.assertIn("CONDUCTOR_NO_RESULT ui.yml run 1001", "\n".join(said))

    def test_a_red_before_the_cancel_stays_red(self):
        runs = ClockTests.night_done("2026-12-03", but=("ui.yml", "daily-build.yml"))

        def waiting(now, github):
            return "a pull request" if t("2026-12-03T02:40:00Z") <= now < t("2026-12-03T03:00:00Z") else ""
        problems, github, said, judged = night_hop("2026-12-03T02:05:00Z", "2026-12-03T02:04:00Z", waiting,
                                                   judge=lambda run: (True, "a red test in the log"), runs=runs)
        self.assertEqual(problems, 1)
        self.assertEqual("\n".join(said).count("::error::CONDUCTOR_NIGHT_RED ui.yml run 1001"), 1)
        self.assertEqual(len([w for w, _, _ in github.started if w == "ui.yml"]), 2)  # not done: it starts again

    def test_an_early_takeover_keeps_the_cancelled_nights_red(self):
        # The previous clock asked for its successor at 00:00 with its planned end, then died early.
        def judge(run):
            return self.judge(run["id"], NIGHT["jobs"]["46792965880"], {143161634032: fixture_log("143161634032")})

        def waiting(now, github):
            return "a pull request" if t("2026-12-02T02:40:00Z") <= now < t("2026-12-02T03:00:00Z") else ""

        for start, cancelled in (("02:05", 1001), ("02:55", 46792965880)):
            with self.subTest(start=start):
                runs = ClockTests.night_done("2026-12-02", but=("ui.yml",))
                if start == "02:55":
                    runs["ui.yml"] = [next(r for r in NIGHT["night_runs"] if r["id"] == cancelled)]
                problems, github, said, judged = night_hop(f"2026-12-02T{start}:00Z", "2026-12-02T04:50:00Z", waiting,
                                                           judge=judge, runs=runs)
                self.assertEqual(github.runs["ui.yml"][-1]["conclusion"], "success")
                self.assertEqual(problems, 1)
                self.assertEqual(judged, [cancelled])
                self.assertEqual("\n".join(said).count(f"::error::CONDUCTOR_NIGHT_RED ui.yml run {cancelled}"), 1)

    def test_no_endless_cancel_and_restart(self):
        runs = ClockTests.night_done("2026-12-03", but=("ui.yml", "daily-build.yml"))

        def waiting(now, github):  # a pull request waits whenever a night run of the clock runs
            busy = any(r.get("status") == "in_progress" and conductor.own(r) for rs in github.runs.values() for r in rs)
            return "a pull request" if busy else ""
        problems, github, said, judged = night_hop("2026-12-03T02:05:00Z", "2026-12-03T02:04:00Z", waiting, runs=runs)
        text = "\n".join(said)
        self.assertEqual(len([w for w, _, _ in github.started if w == "ui.yml"]), 1 + conductor.MAX_RESTARTS)
        self.assertEqual(len(github.posted), 1 + conductor.MAX_RESTARTS)
        self.assertEqual(text.count("::error::CONDUCTOR_MISSED ui.yml slot=2026-12-03T02:10:00Z: 3 run(s) cancelled"), 1)
        self.assertEqual(problems, 1)

    def test_a_pull_request_that_waits_briefly_holds_starts_and_cancels_nothing(self):
        clock = FakeClock("2026-12-03T03:20:00Z")
        github = NightGitHub(clock, ClockTests.night_done("2026-12-03", but=("ui.yml", "daily-build.yml")))
        github.start(next(s for s in conductor.TIMETABLE if s.workflow == "ui.yml"))  # a night run of the clock runs
        old_say, conductor.say = conductor.say, [].append
        try:
            conductor.run_clock(t("2026-12-03T03:19:00Z"), clock=clock, sleep=clock.sleep, start=github.start,
                                reader=github.reader, hop_minutes=60, waiting=lambda now: (60, "a job waits 60 s"),
                                cancel=lambda run: conductor.cancel_run(run, get=github.get), judge=lambda run: (False, ""),
                                flights=no_testflight, still=main_moved)
        finally:
            conductor.say = old_say
        self.assertEqual(github.posted, [])
        self.assertEqual([w for w, _, _ in github.started], ["ui.yml", "daily-build.yml"])  # the daily build is not held

    def test_the_longest_waiting_mac_job_of_a_pull_request(self):
        now = t("2026-12-02T19:40:00Z")

        def get(path, **params):
            if path == "actions/runs":
                return {"workflow_runs": [{"id": 5, "path": ".github/workflows/ui.yml"},
                                          {"id": 6, "path": ".github/workflows/changes.yml"}] if params["status"] == "queued" else []}
            if path == "actions/workflows/testflight.yml/runs":
                return {"workflow_runs": []}
            self.assertEqual(path, "actions/runs/5/jobs")  # a run without a Mac workflow is not read
            return {"jobs": [{"name": "UI build", "status": "queued", "labels": ["xcode-27"], "created_at": "2026-12-02T19:36:00Z"},
                             {"name": "Core tests (Linux)", "status": "queued", "labels": ["ubuntu-24.04"],
                              "created_at": "2026-12-02T19:30:00Z"}]}
        self.assertEqual(conductor.mac_waiting(now, get=get), (240, "run 5: UI build waits 240 s for a Mac"))

    def test_starts_wait_for_the_pull_requests_and_the_daily_build_does_not(self):
        runs = ClockTests.night_done("2026-12-03", but=("ui.yml", "daily-build.yml", "kennzahl.yml"))
        problems, github, said, judged = night_hop("2026-12-03T02:05:00Z", "2026-12-03T02:04:00Z",
                                                   lambda now, github: "a pull request", runs=runs)
        text = "\n".join(said)
        # Neither the daily build nor the numbers (Linux; a Thursday: the week) wait for a pull request.
        self.assertEqual(github.started, [("daily-build.yml", "2026-12-03T03:30:00Z", {}),
                                          ("kennzahl.yml", "2026-12-03T07:00:00Z", {"days": "7"})])
        self.assertEqual(github.posted, [])  # the daily build's run is not the clock's to cancel
        self.assertIn("CONDUCTOR_HOLD ui.yml", text)
        self.assertEqual(text.count("::error::CONDUCTOR_MISSED ui.yml slot=2026-12-03T02:10:00Z: no run in its window"), 1)
        self.assertEqual(problems, 1)


class TestFlightTwinTests(unittest.TestCase):
    """Z128 (audit C-FND06-03, 7.12.2026): the night stress pass of 10,000 photos waits for the stress pass of a TestFlight
    run on main's current commit (same key); on 7.12. both ran side by side (Build 65's run 47719549258 from 00:00:31 UTC,
    its pass green at 01:28:19; the clock's 47723915218 from 00:40). Second review M1, K3 (9.12.2026): once that pass is
    green the night pass reuses it without a Mac, so it waits for no pull request and is not cancelled for one."""

    HEAD = "6b3646546a98bddc542591f2c8f9427b814389b4"  # main on 7.12.2026, the commit of Build 65
    BUILD_65 = (47719549258, "TestFlight daily build (small gate, only for the owner)", "2026-12-07T00:00:31Z")
    FAST = (47719425923, "TestFlight fast build (fast gate, internal only)", "2026-12-06T23:59:19Z")  # same commit, no pass
    # Build 65's stress plan and pass as GitHub listed them: (name, created, completed, label).
    PLAN = ("Stress pass / Stress plan (key, reuse)", "2026-12-07T00:45:27Z", "2026-12-07T00:47:11Z", "ubuntu-24.04")
    PASS = ("Stress pass / UI stress 10000 photos [stress-10000-15 app 560071bf70d0 tests 8c60ff288259]",
            "2026-12-07T00:47:11Z", "2026-12-07T01:28:19Z", "xcode-27")
    PR = "run 9: UI build waits 600 s for a Mac"

    def github(self, clock, ends="2026-12-07T01:44:14Z", passed="2026-12-07T01:28:19Z", conclusion="success",
               head=HEAD, branch="main", reused=False, fast=None, more=(), calls=None):
        """GitHub as testflight_beside reads it at the clock's time: Build 65's run until `ends` (None: never), its pass
        ending `passed` (None: never) with `conclusion`, or only its plan (`reused`); the fast build (`fast`: its end);
        `more`: further runs (id, name, created) of the commit, running."""
        def job(spec, end, result):
            name, created, done, label = spec
            if clock.now < t(created):
                return None
            over = end is not None and clock.now >= t(end)
            return {"name": name, "status": "completed" if over else "in_progress", "conclusion": result if over else None,
                    "created_at": created, "completed_at": end if over else None, "labels": [label]}

        def run(spec, end, status_head=head):
            over = end is not None and clock.now >= t(end)
            return {"id": spec[0], "name": spec[1], "created_at": spec[2], "head_branch": branch, "head_sha": status_head,
                    "status": "completed" if over else "in_progress", "conclusion": "success" if over else None}

        def get(path, **params):
            if calls is not None:
                calls.append(path)
            if path == "branches/main":
                return {"commit": {"sha": self.HEAD}}
            if path == "actions/workflows/testflight.yml/runs":
                runs = [run(self.BUILD_65, ends)] + [run(spec, None) for spec in more]
                if fast is not None:
                    runs.append(dict(run(self.FAST, fast), conclusion="failure"))
                return {"workflow_runs": [r for r in runs if clock.now >= t(r["created_at"])]}
            self.assertNotEqual(path, f"actions/runs/{self.FAST[0]}/jobs")  # K3: a fast build runs no pass
            if path == f"actions/runs/{self.BUILD_65[0]}/jobs":
                jobs = [job(self.PLAN, self.PLAN[2], "success")] + ([] if reused else [job(self.PASS, passed, conclusion)])
                return {"jobs": [j for j in jobs if j]}
            return {"jobs": []}
        return get

    def flight(self, clock, **kwargs):
        get = self.github(clock, **kwargs)
        return lambda now: conductor.testflight_beside(now, get=get)

    def night(self, flights_of, day="2026-12-07", but=("ui-stress.yml",), pr=lambda now: "", macs=lambda run: [],
              length=4):
        """One night from 00:39 (a reused pass ends after about 4 minutes: 9.12.2026, run 48198050884); `pr(now)`: a
        pull request's Mac job that waits 600 s; `macs(run)`: the Mac jobs of a night run."""
        clock = FakeClock(f"{day}T00:39:00Z")
        github = NightGitHub(clock, ClockTests.night_done(day, but=but), length=length)
        said = []
        old_say, conductor.say = conductor.say, said.append
        try:
            _, problems = conductor.run_clock(
                t(f"{day}T00:38:00Z"), clock=clock, sleep=clock.sleep, start=github.start, reader=github.reader,
                hop_minutes=300, waiting=lambda now: (600, pr(now)) if pr(now) else (-1, ""),
                cancel=lambda run: conductor.cancel_run(run, get=github.get),
                judge=lambda run: (False, "no result: the cancel came before a verdict"), flights=flights_of(clock),
                macs=macs, still=main_moved)
        finally:
            conductor.say = old_say
        return problems, github, "\n".join(said)

    @staticmethod
    def when(github, workflow="ui-stress.yml"):
        return [at for w, at, _ in github.started if w == workflow]

    def test_the_night_of_7_12_waits_for_build_65_and_starts_once_its_pass_is_green(self):
        problems, github, said = self.night(self.flight)
        self.assertEqual(problems, 0, said)
        # The first look after the pass ended green (01:28:19), 15 minutes before the run itself ended (01:44:14).
        self.assertEqual(github.started, [("ui-stress.yml", "2026-12-07T01:30:00Z", {"night": "true", "photos": "10000",
                                                                                     "minutes": "15"})])
        self.assertEqual(said.count("CONDUCTOR_HOLD ui-stress.yml slot=2026-12-07T00:40:00Z: TestFlight run 47719549258 "
                                    "(in_progress, since 2026-12-07T00:00:31Z) tests 6b36465; its stress pass tests the same "
                                    "app, this one starts after it and reuses a green pass (Z128)"), 1)
        self.assertNotIn("CONDUCTOR_MISSED", said)
        self.assertNotIn("CONDUCTOR_NO_HOLD", said)  # no pull request waited

    def test_a_green_twin_waits_for_no_pull_request_and_is_not_cancelled_for_one(self):
        # M1: a pull request waits all night. Before, the pass held for it after the TestFlight wait until its window
        # closed (CONDUCTOR_MISSED), and a cancel of a pass that reuses frees no Mac (9.12.: 4 minutes, Linux only).
        problems, github, said = self.night(self.flight, pr=lambda now: self.PR, length=10)
        self.assertEqual((problems, self.when(github)), (0, ["2026-12-07T01:30:00Z"]), said)
        green = "TestFlight run 47719549258: its stress pass of 6b36465 ended green at 2026-12-07T01:28:19Z"
        self.assertEqual(said.count(f"CONDUCTOR_NO_HOLD ui-stress.yml slot=2026-12-07T00:40:00Z: {green}; this pass "
                                    f"reuses it without a Mac, so it does not wait for that run ({self.PR}) (Z128)"), 1)
        self.assertEqual(said.count(f"CONDUCTOR_SPARE ui-stress.yml run 1001: {green}; this pass reuses it and holds no "
                                    f"Mac (Z128)"), 1)
        self.assertEqual(github.posted, [])
        self.assertNotIn("CONDUCTOR_MISSED", said)
        self.assertNotIn("CONDUCTOR_HOLD ui-stress.yml slot=2026-12-07T00:40:00Z: a pull request", said)

    def test_a_pass_that_runs_after_all_gives_way_as_any_night_run(self):
        # The plan found no green to reuse (a red of the key since): its Mac job waits, so the cancel frees a Mac.
        queued = [{"name": self.PASS[0], "status": "queued", "labels": ["xcode-27"]}]
        problems, github, said = self.night(self.flight, pr=lambda now: self.PR, macs=lambda run: queued, length=60)
        self.assertEqual(len(self.when(github)), 1 + conductor.MAX_RESTARTS, said)
        self.assertEqual(len(github.posted), 1 + conductor.MAX_RESTARTS)
        self.assertNotIn("CONDUCTOR_SPARE", said)
        self.assertEqual(said.count("::error::CONDUCTOR_MISSED ui-stress.yml slot=2026-12-07T00:40:00Z: 3 run(s) "
                                    "cancelled, none finished"), 1)
        self.assertEqual(problems, 1)

    def test_the_spared_pass_lets_the_next_night_run_give_way(self):
        # Build 65 green at 01:28:19; nightly.yml (01:00) holds a Mac when a pull request starts to wait at 01:32.
        problems, github, said = self.night(self.flight, but=("ui-stress.yml", "nightly.yml"), length=60,
                                            pr=lambda now: self.PR if t("2026-12-07T01:32:00Z") <= now < t("2026-12-07T01:50:00Z")
                                            else "")
        self.assertEqual([(w, at) for w, at, _ in github.started][:2],
                         [("nightly.yml", "2026-12-07T01:00:00Z"), ("ui-stress.yml", "2026-12-07T01:30:00Z")], said)
        self.assertEqual(github.posted, [1001])  # nightly.yml, not the pass that holds no Mac (1002)
        self.assertIn("CONDUCTOR_SPARE ui-stress.yml run 1002", said)
        self.assertIn("CONDUCTOR_YIELD nightly.yml run 1001 cancelled", said)

    def test_a_testflight_run_of_another_commit_or_branch_or_without_a_pass_holds_nothing(self):
        for kind, flights_of in (("commit", lambda clock: self.flight(clock, head="0" * 40)),
                                 ("branch", lambda clock: self.flight(clock, branch="claude/x")),
                                 ("ended", lambda clock: self.flight(clock, ends="2026-12-07T00:30:00Z", passed=None)),
                                 ("fast", lambda clock: self.flight(clock, head="0" * 40, fast=None)),
                                 ("reused", lambda clock: self.flight(clock, reused=True))):
            with self.subTest(kind):
                problems, github, said = self.night(flights_of)
                start = "2026-12-07T00:50:00Z" if kind == "reused" else "2026-12-07T00:40:00Z"  # its plan ended 00:47:11
                self.assertEqual((problems, self.when(github)), (0, [start]), said)
                self.assertEqual(said.count("CONDUCTOR_HOLD"), 1 if kind == "reused" else 0)

    def test_a_red_pass_leaves_nothing_to_wait_for_or_reuse(self):
        problems, github, said = self.night(lambda clock: self.flight(clock, conclusion="failure"),
                                            pr=lambda now: self.PR if now < t("2026-12-07T02:00:00Z") else "")
        # The night pass tests itself: it waits for the pull request like any night run, then starts.
        self.assertEqual((problems, self.when(github)), (0, ["2026-12-07T02:00:00Z"]), said)
        self.assertIn("CONDUCTOR_HOLD ui-stress.yml slot=2026-12-07T00:40:00Z: another run needs the Macs", said)
        self.assertNotIn("CONDUCTOR_NO_HOLD", said)

    def test_the_wait_ends_before_the_window_closes(self):
        # A TestFlight run whose pass does not end: the night pass starts TWIN_MARGIN_MINUTES before its window closes.
        problems, github, said = self.night(lambda clock: self.flight(clock, ends=None, passed=None))
        self.assertEqual(conductor.TWIN_MARGIN_MINUTES, 30)
        self.assertEqual((problems, self.when(github)), (0, ["2026-12-07T03:10:00Z"]), said)
        self.assertNotIn("CONDUCTOR_MISSED", said)
        self.assertEqual(said.count("CONDUCTOR_HOLD"), 1)

    def test_after_the_wait_without_a_green_pass_it_gives_way_as_any_night_run(self):
        # E30-22 stands: past the wait the pass needs a Mac; a pull request that waits until the window closes wins.
        problems, github, said = self.night(lambda clock: self.flight(clock, ends=None, passed=None), pr=lambda now: self.PR)
        self.assertEqual((problems, self.when(github)), (1, []), said)
        self.assertIn("CONDUCTOR_HOLD ui-stress.yml slot=2026-12-07T00:40:00Z: TestFlight run 47719549258", said)
        self.assertIn(f"CONDUCTOR_HOLD ui-stress.yml slot=2026-12-07T00:40:00Z: another run needs the Macs ({self.PR})",
                      said)
        self.assertEqual(said.count("::error::CONDUCTOR_MISSED ui-stress.yml slot=2026-12-07T00:40:00Z: no run in its "
                                    "window"), 1)

    def test_an_unreadable_testflight_list_holds_nothing(self):
        def broken(clock):
            def flights(now):
                raise conductor.ApiError("GET actions/workflows/testflight.yml/runs: HTTP Error 502")
            return flights
        problems, github, said = self.night(broken)
        self.assertEqual((problems, self.when(github)), (0, ["2026-12-07T00:40:00Z"]), said)
        self.assertIn("::warning::CONDUCTOR_TESTFLIGHT_UNREADABLE ui-stress.yml slot=2026-12-07T00:40:00Z: ApiError: "
                      "GET actions/workflows/testflight.yml/runs: HTTP Error 502; it waits for no TestFlight run", said)

    def test_only_the_pass_of_10000_photos_waits(self):
        # Sunday 6.12.: the full pass of 50,000 photos is another key; the nightly run is no stress pass.
        twin = conductor.Twin(running="TestFlight run 1 (in_progress) tests 6b36465")
        problems, github, said = self.night(lambda clock: (lambda now: twin), day="2026-12-06",
                                            but=("ui-stress.yml", "nightly.yml"))
        self.assertEqual((problems, [(w, at) for w, at, _ in github.started]),
                         (0, [("ui-stress.yml", "2026-12-06T00:40:00Z"), ("nightly.yml", "2026-12-06T01:00:00Z")]), said)
        self.assertEqual(github.started[0][2]["photos"], "50000")
        twins = [s for s in conductor.TIMETABLE if s.twin]
        self.assertEqual([(s.workflow, dict(s.inputs)) for s in twins],
                         [("ui-stress.yml", {"night": "true", "photos": "10000", "minutes": "15"})])
        # The same pass as the stress pass of every TestFlight run (job stress of testflight.yml).
        with open(os.path.join(HERE, "..", "..", "workflows", "testflight.yml"), encoding="utf-8") as f:
            stress = f.read().split("\n  stress:\n", 1)[1].split("\n  tsan:\n", 1)[0]
        self.assertIn("photos: '10000'", stress)
        self.assertIn("minutes: '15'", stress)

    def test_the_names_it_reads_are_the_workflows_names(self):
        # K3: which TestFlight runs have no pass (run-name), and how the pass and its plan are named (job names).
        with open(os.path.join(HERE, "..", "..", "workflows", "testflight.yml"), encoding="utf-8") as f:
            flight = f.read()
        with open(os.path.join(HERE, "..", "..", "workflows", "ui-stress.yml"), encoding="utf-8") as f:
            stress = f.read()
        run_name = flight.split("\nrun-name: >-\n", 1)[1].split("\n\n", 1)[0]
        names = dict(re.findall(r"inputs\.gate == '(\w+)' && '([^']+)'", run_name))
        self.assertEqual(set(names), {"small", "fast", "owner"})  # big keeps the workflow's name "TestFlight"
        self.assertEqual([gate for gate, name in names.items() if name.startswith(conductor.NO_STRESS_PASS)],
                         ["fast", "owner"])
        self.assertIn("\nname: TestFlight\n", "\n" + flight)
        self.assertFalse("TestFlight".startswith(conductor.NO_STRESS_PASS))
        job = flight.split("\n  stress:\n", 1)[1].split("\n  tsan:\n", 1)[0]
        self.assertIn("name: Stress pass\n", job)
        # Neither the fast nor the owner gate runs a pass (since A166, 22.12.2026, beside CI, so its own rule says so).
        # Nor the owner's own build while the small gate holds (A184, 23.12.2026: light, the pass runs at night).
        self.assertIn("if: ${{ needs.check.outputs.ready == 'true' && needs.check.outputs.gate != 'fast' && "
                      "needs.check.outputs.gate != 'owner'\n      && needs.check.outputs.light != 'true' }}", job)
        self.assertIn("\n    needs: check\n", job)
        self.assertIn("if: needs.check.outputs.ready == 'true' && needs.check.outputs.gate != 'owner'",
                      flight.split("\n  tests:\n", 1)[1].split("\n  ui:\n", 1)[0])
        self.assertIn("name: Stress plan (key, reuse)\n", stress)
        self.assertIn("name: UI stress ${{ inputs.photos || ", stress)
        self.assertEqual(conductor.TWIN_PLAN, "Stress pass / " + "Stress plan (key, reuse)")
        self.assertIn(f"name: {conductor.TWIN_CALLER}\n", job)
        self.assertTrue(conductor.TWIN_PASS.endswith(f"[{conductor.ui_evidence.stress_group('10000', '15')} "))
        self.assertTrue(self.PASS[0].startswith(conductor.TWIN_PASS))  # Build 65's job, as GitHub named it

    def test_testflight_beside_reads_main_and_the_runs(self):
        clock, calls = FakeClock("2026-12-07T00:40:00Z"), []
        beside = lambda **kwargs: conductor.testflight_beside(clock.now, get=self.github(clock, fast="2026-12-07T00:30:00Z",
                                                                                         calls=calls, **kwargs))
        waits = "TestFlight run 47719549258 (in_progress, since 2026-12-07T00:00:31Z) tests 6b36465"
        green = "TestFlight run 47719549258: its stress pass of 6b36465 ended green at 2026-12-07T01:28:19Z"
        for now, kwargs, twin in (("2026-12-07T00:40:00Z", {}, conductor.Twin(waits)),  # before its plan
                                  ("2026-12-07T01:00:00Z", {}, conductor.Twin(waits)),  # its pass runs
                                  ("2026-12-07T01:28:19Z", {}, conductor.Twin("", green)),
                                  ("2026-12-07T02:00:00Z", {}, conductor.Twin("", green)),  # the run ended
                                  ("2026-12-07T01:30:00Z", {"conclusion": "failure"}, conductor.Twin()),
                                  ("2026-12-07T01:30:00Z", {"conclusion": "cancelled"}, conductor.Twin()),
                                  ("2026-12-07T00:50:00Z", {"reused": True}, conductor.Twin()),  # its plan reused one
                                  ("2026-12-07T00:46:00Z", {"reused": True}, conductor.Twin(waits))):  # plan runs
            with self.subTest(now=now, **kwargs):
                clock.now = t(now)
                self.assertEqual(beside(**kwargs), twin)
        # A newer run of the same commit whose pass runs: the older green pass is reused all the same.
        clock.now = t("2026-12-07T02:00:00Z")
        newer = (47730000001, "TestFlight", "2026-12-07T01:50:00Z")
        self.assertEqual(beside(more=[newer]), conductor.Twin(f"TestFlight run {newer[0]} (in_progress, since "
                                                              f"{newer[2]}) tests 6b36465", green))
        # At most TWIN_RUNS job lists, newest first; the fast build's are never read (K3).
        calls.clear()
        more = [(47730000000 + i, "TestFlight", f"2026-12-07T01:5{i}:00Z") for i in range(1, 5)]
        self.assertEqual(beside(more=more).green, "")
        self.assertEqual([c for c in calls if c.endswith("/jobs")],
                         [f"actions/runs/{run[0]}/jobs" for run in reversed(more)][:conductor.TWIN_RUNS])
        with self.assertRaises(conductor.ApiError):
            conductor.testflight_beside(clock.now, get=lambda path, **params: {"commit": {}})



# E30-121: GitHub's own answers of 23.12.2026 (cut) for main and its UI night runs, and the jobs of TestFlight run 50925747529.
with open(os.path.join(FIXTURES, "e30-121", "ui-night-main.json"), encoding="utf-8") as _f:
    MAIN = json.load(_f)
with open(os.path.join(FIXTURES, "e30-121", "testflight-50925747529.json"), encoding="utf-8") as _f:
    FLIGHT = json.load(_f)["jobs"]


class UnchangedMainTests(unittest.TestCase):
    """E30-121 (Fuchs 23.12.2026): a night run is left out while main is the commit its last night run ended green on."""

    UI_NIGHT = next(s for s in conductor.TIMETABLE if s.workflow == "ui.yml")

    def github(self, at, runs=None, commits=None):
        """GitHub as it answered at `at`: main's head and the runs ended by then."""
        runs = MAIN["runs"] if runs is None else runs
        commits = [c for c in (commits or MAIN["commits"]) if c["committer"]["date"] <= at]
        self.asked = []

        def get(path, **params):
            self.asked.append(path)
            if path == "branches/main":
                return {"commit": {"sha": commits[0]["sha"]}}
            if path.startswith("git/commits/"):
                return next(c for c in commits if c["sha"] == path.rsplit("/", 1)[1])
            self.assertEqual((path, params["branch"], params["status"]), ("actions/workflows/ui.yml/runs", "main", "completed"))
            since = params["created"].removeprefix(">=")
            return {"workflow_runs": [r for r in runs if since <= r["created_at"] < at]}
        return get

    def why(self, slot, at=None, **kwargs):
        return conductor.main_unchanged(self.UI_NIGHT, t(slot), get=self.github(at or slot, **kwargs))

    def test_the_nights_since_the_18th(self):
        # 21.12.: main had stood at 64edf883 since 19.12., green the night before. The other nights had a new commit.
        self.assertEqual(self.why("2026-12-21T02:10:00Z"),
                         "main was still 64edf88, which run 50568818934 (2026-12-20T02:10:03Z) tested green")
        self.assertEqual([self.why(f"2026-12-{day}T02:10:00Z") for day in (18, 20, 22)], ["", "", ""])
        self.assertIn("run 50207149265", self.why("2026-12-19T02:10:00Z"))  # 962d4df2 again

    def test_a_commit_after_the_slot_is_the_next_nights(self):
        # The clock looks again when the window has closed; main got eight commits on 21.12. from 21:19 on.
        self.assertIn("still 64edf88", self.why("2026-12-21T02:10:00Z", at="2026-12-21T23:59:00Z",
                                                runs=[r for r in MAIN["runs"] if r["created_at"] < "2026-12-21"]))
        self.assertGreaterEqual(sum(p.startswith("git/commits/") for p in self.asked), 8)
        self.assertEqual(self.why("2026-12-21T21:30:00Z", at="2026-12-21T23:59:00Z",
                                  runs=[r for r in MAIN["runs"] if r["created_at"] < "2026-12-21"]), "")

    def test_only_a_green_that_is_the_newest_and_not_older_than_a_week_counts(self):
        night = [r for r in MAIN["runs"] if r["created_at"] < "2026-12-21"]
        green = night[0]
        self.assertEqual((green["conclusion"], green["head_sha"][:8]), ("success", "64edf883"))
        self.assertEqual(self.why("2026-12-21T02:10:00Z", runs=[dict(green, conclusion="failure"), *night[1:]]), "")
        # A red after the green, on the same commit: tested again. A cancelled one says nothing.
        later = dict(green, id=9, created_at="2026-12-20T05:00:00Z")
        self.assertEqual(self.why("2026-12-21T02:10:00Z", runs=[dict(later, conclusion="failure"), *night]), "")
        self.assertTrue(self.why("2026-12-21T02:10:00Z", runs=[dict(later, conclusion="cancelled"), *night]))
        # A run by hand is no night run.
        self.assertEqual(self.why("2026-12-21T02:10:00Z", runs=[dict(green, actor={"login": "someone"})]), "")
        # Main stands still for weeks: six nights are left out, the seventh runs.
        still = [c for c in MAIN["commits"] if c["committer"]["date"] < "2026-12-21"]
        nights = [bool(self.why(f"2026-12-{day}T02:10:00Z", runs=night, commits=still)) for day in range(21, 29)]
        self.assertEqual(nights, [True] * 6 + [False] * 2)
        self.assertEqual(self.why("2026-12-21T02:10:00Z", runs=[]), "")

    def night(self, still, start="2026-12-21T00:55:00Z", since=None, hop_minutes=300, runs=None):
        clock = FakeClock(start)
        github = FakeGitHub(clock, runs)
        said = []
        old_say, conductor.say = conductor.say, said.append
        try:
            _, problems = conductor.run_clock(t(since or start), clock=clock, sleep=clock.sleep, start=github.start,
                                              reader=github.reader, hop_minutes=hop_minutes, waiting=lambda now: (-1, ""), flights=no_testflight,
                                              still=still)
        finally:
            conductor.say = old_say
        return problems, [workflow for workflow, _, _ in github.started], "\n".join(said)

    def test_left_out_is_neither_started_nor_missed(self):
        asked = []

        def still(slot, moment):
            asked.append((slot.workflow, conductor.iso(moment)))
            return "main was still abc" if slot.workflow == "ui.yml" else ""
        problems, started, text = self.night(still, start="2026-12-21T01:55:00Z", hop_minutes=290,
                                             runs=ClockTests.night_done("2026-12-21", but=("ui.yml", "daily-build.yml")))
        self.assertEqual((problems, started), (0, ["daily-build.yml"]))
        self.assertEqual(text.count("CONDUCTOR_UNCHANGED ui.yml slot=2026-12-21T02:10:00Z: main was still abc; left out"), 1)
        self.assertNotIn("CONDUCTOR_MISSED", text)
        self.assertEqual(asked.count(("ui.yml", "2026-12-21T02:10:00Z")), 1)  # asked once a hop
        self.assertNotIn("daily-build.yml", [workflow for workflow, _ in asked])

    def test_the_next_hop_after_the_window_does_not_call_it_missed(self):
        # The window (02:10 + 3 h) closes in the next run of the clock.
        runs = ClockTests.night_done("2026-12-21", but=("ui.yml",))
        problems, _, text = self.night(lambda slot, moment: "main was still abc", start="2026-12-21T05:15:00Z",
                                       since="2026-12-21T05:05:00Z", hop_minutes=30, runs=runs)
        self.assertEqual(problems, 0)
        self.assertNotIn("CONDUCTOR_MISSED", text)
        problems, _, text = self.night(main_moved, start="2026-12-21T05:15:00Z", since="2026-12-21T05:05:00Z", hop_minutes=30,
                                       runs=runs)
        self.assertEqual((problems, text.count("::error::CONDUCTOR_MISSED ui.yml")), (1, 1))

    def test_no_answer_starts_the_night_as_before(self):
        def still(slot, moment):
            raise conductor.ApiError("GET branches/main: HTTP Error 502")
        problems, started, text = self.night(still)
        self.assertEqual(problems, 0)
        self.assertEqual(sorted(started), sorted({s.workflow for s in conductor.TIMETABLE} - {"kennzahl.yml"}))
        self.assertIn("::warning::CONDUCTOR_UNCHANGED_UNREADABLE nightly.yml slot=2026-12-21T01:00:00Z: ApiError", text)

    def test_which_slots_are_left_out(self):
        # The stress pass reuses its green by itself (ui-stress.yml), the daily build looks for something new by itself.
        self.assertEqual([s.workflow for s in conductor.TIMETABLE if s.unchanged],
                         ["code-checks.yml", "nightly.yml", "sanitize.yml", "codeql.yml", "ui.yml"])


class TestFlightWaitsTests(unittest.TestCase):
    """E30-121: night runs give way to a TestFlight run that waits for a Mac."""

    @staticmethod
    def at(moment):
        """The jobs of run 50925747529 as GitHub listed them at `moment` (from its times)."""
        jobs = []
        for job in FLIGHT:
            if job["created_at"] > moment:
                continue
            status = ("completed" if job["completed_at"] <= moment else "in_progress" if job["started_at"] <= moment else "queued")
            jobs.append(dict(job, status=status, conclusion=job["conclusion"] if status == "completed" else None))
        return jobs

    def longest(self, moment, status="in_progress"):
        def get(path, **params):
            if path == "actions/workflows/testflight.yml/runs":
                return {"workflow_runs": [{"id": 50925747529}] if params["status"] == status else []}
            if path == "actions/runs":
                self.assertEqual(params["event"], "pull_request")
                return {"workflow_runs": []}
            self.assertEqual(path, "actions/runs/50925747529/jobs")
            return {"jobs": self.at(moment)}
        return conductor.mac_waiting(t(moment), get=get)

    def test_the_upload_of_the_21st_waited(self):
        waited, which = self.longest("2026-12-22T01:30:00Z")
        self.assertEqual(waited, 8 * 60 + 2)
        self.assertEqual(which, "TestFlight run 50925747529: Archive and upload to TestFlight waits 482 s for a Mac")
        self.assertGreaterEqual(waited, conductor.PR_WAIT_SECONDS)
        # At work, or waiting for its own jobs only: nothing gives way.
        self.assertEqual(self.longest("2026-12-22T01:45:00Z"), (-1, ""))
        self.assertEqual(self.longest("2026-12-22T00:45:00Z"), (-1, ""))

    def test_the_night_run_is_cancelled_and_starts_again(self):
        def waiting(now, github):
            held = "TestFlight run 5: Archive and upload to TestFlight waits 200 s for a Mac"
            return held if t("2026-12-21T02:30:00Z") <= now < t("2026-12-21T02:40:00Z") else ""
        runs = ClockTests.night_done("2026-12-21", but=("ui.yml", "daily-build.yml"))
        problems, github, said, _ = night_hop("2026-12-21T02:05:00Z", "2026-12-21T02:04:00Z", waiting, runs=runs, hop_minutes=170)
        self.assertEqual(problems, 0)
        self.assertEqual(github.posted, [1001])
        self.assertEqual([when for w, when, _ in github.started if w == "ui.yml"][0], "2026-12-21T02:10:00Z")
        self.assertEqual(len([w for w, _, _ in github.started if w == "ui.yml"]), 2)
        self.assertIn("cancelled: TestFlight run 5", "\n".join(said))


class PlacesTests(unittest.TestCase):
    """A211 (BEFUNDE Z528): a night run asks for its Macs only when they fit into the account's five."""

    def night(self, room, start="2026-12-24T00:55:00Z", hop_minutes=290, twin=conductor.Twin()):
        clock, said = FakeClock(start), []
        github = FakeGitHub(clock, ClockTests.night_done("2026-12-24", but=("nightly.yml", "codeql.yml", "ui.yml")))
        old_say, conductor.say = conductor.say, said.append
        try:
            _, problems = conductor.run_clock(t(start), clock=clock, sleep=clock.sleep, start=github.start, reader=github.reader,
                                              hop_minutes=hop_minutes, waiting=lambda now: (-1, ""), flights=lambda now: twin, still=main_moved,
                                              room=lambda need: room(need, clock.now))
        finally:
            conductor.say = old_say
        return problems, [(workflow, when) for workflow, when, _ in github.started if workflow != "sanitize.yml"], "\n".join(said)

    def test_it_waits_for_its_places_and_starts_then(self):
        # A build until 02:30 UTC, then two proofs until 03:00: one Mac fits beside them, four do not.
        def room(need, now):
            if now < t("2026-12-24T02:30:00Z"):
                return "testflight.yml run 1: UI build waits for a Mac"
            return "2 of 5 Macs under way" if now < t("2026-12-24T03:00:00Z") and need > 3 else ""
        problems, started, text = self.night(room)
        self.assertEqual(problems, 0)
        self.assertEqual(started, [("codeql.yml", "2026-12-24T02:30:00Z"), ("nightly.yml", "2026-12-24T03:00:00Z"),
                                   ("ui.yml", "2026-12-24T03:05:00Z")])
        self.assertEqual(text.count("CONDUCTOR_HOLD nightly.yml slot=2026-12-24T01:00:00Z: it needs 4 Mac(s); testflight.yml run 1"), 1)

    def test_no_night_is_left_out_over_it(self):
        problems, started, text = self.night(lambda need, now: "5 of 5 Macs under way", hop_minutes=300)
        self.assertEqual(problems, 0)
        self.assertEqual(started, [("nightly.yml", "2026-12-24T03:30:00Z"), ("codeql.yml", "2026-12-24T04:00:00Z"),
                                   ("ui.yml", "2026-12-24T04:40:00Z")])
        self.assertNotIn("CONDUCTOR_MISSED", text)

    def test_no_answer_starts_it_as_before(self):
        def room(need, now):
            raise conductor.ApiError("GET runs: HTTP Error 502")
        problems, started, text = self.night(room)
        self.assertEqual((problems, started[0]), (0, ("nightly.yml", "2026-12-24T01:00:00Z")))
        self.assertIn("CONDUCTOR_PLACES_UNREADABLE", text)


if __name__ == "__main__":
    unittest.main()
