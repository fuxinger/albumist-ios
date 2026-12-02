"""conductor.py: the clock that starts the night runs on time (A72 step 2, BEFUNDE Z29, Z43)."""
import datetime as dt
import json
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
import conductor  # noqa: E402

UTC = dt.timezone.utc


def t(text):
    return conductor.parse_time(text)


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
                                                start=github.start, reader=reader or github.reader, hop_minutes=hop_minutes)
    finally:
        conductor.say = old_say
    return checked, problems, github, clock, said


class TimetableTests(unittest.TestCase):
    def test_the_times_of_the_old_cron_lines(self):
        table = {(s.workflow, s.time, s.days) for s in conductor.TIMETABLE}
        self.assertEqual(table, {("code-checks.yml", "23:30", conductor.DAILY), ("ui-stress.yml", "00:40", (6,)),
                                 ("ui-stress.yml", "00:40", (0, 1, 2, 3, 4, 5)), ("nightly.yml", "01:00", conductor.DAILY),
                                 ("codeql.yml", "01:30", conductor.DAILY), ("ui.yml", "02:10", conductor.DAILY),
                                 ("daily-build.yml", "03:30", conductor.DAILY)})
        self.assertEqual(dict(next(s for s in conductor.TIMETABLE if s.workflow == "ui.yml").inputs), {"night": "true"})

    def test_occurrences_cross_midnight_and_know_sunday(self):
        # Saturday 5.12.2026 22:00 to Sunday 6.12. 04:00 UTC.
        found = [(s.workflow, conductor.iso(m), dict(s.inputs).get("photos"))
                 for s, m in conductor.occurrences(t("2026-12-05T22:00:00Z"), t("2026-12-06T04:00:00Z"))]
        self.assertEqual(found, [("code-checks.yml", "2026-12-05T23:30:00Z", None),
                                 ("ui-stress.yml", "2026-12-06T00:40:00Z", "50000"),
                                 ("nightly.yml", "2026-12-06T01:00:00Z", None),
                                 ("codeql.yml", "2026-12-06T01:30:00Z", None),
                                 ("ui.yml", "2026-12-06T02:10:00Z", None),
                                 ("daily-build.yml", "2026-12-06T03:30:00Z", None)])
        monday = [dict(s.inputs).get("photos") for s, m in conductor.occurrences(t("2026-12-07T00:00:00Z"), t("2026-12-07T01:00:00Z"))
                  if s.workflow == "ui-stress.yml"]
        self.assertEqual(monday, ["10000"])

    def test_next_slot(self):
        self.assertEqual(conductor.iso(conductor.next_slot(t("2026-12-01T18:40:00Z"))), "2026-12-01T23:30:00Z")
        self.assertEqual(conductor.iso(conductor.next_slot(t("2026-12-02T01:00:00Z"))), "2026-12-02T01:30:00Z")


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
                          ("nightly.yml", "2026-12-02T01:00:00Z"), ("codeql.yml", "2026-12-02T01:30:00Z"),
                          ("ui.yml", "2026-12-02T02:10:00Z")])
        self.assertEqual(github.started[1][2], {"night": "true", "photos": "10000", "minutes": "15"})
        self.assertEqual(github.started[4][2], {"night": "true"})
        # The run ends at its hop's end, not earlier (else the chain would start runs back to back).
        self.assertEqual(conductor.iso(checked), "2026-12-02T03:00:00Z")
        self.assertLessEqual(max(clock.slept), 1800)
        # The next run takes the daily build at 03:30.
        _, problems, github2, _, _ = hop("2026-12-02T03:01:00Z", since=conductor.iso(checked), runs=github.runs)
        self.assertEqual(problems, 0)
        self.assertEqual([(w, when) for w, when, _ in github2.started], [("daily-build.yml", "2026-12-02T03:30:00Z")])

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
                                                         reader=github.reader, hop_minutes=conductor.HOP_MINUTES)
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
        late = [(w, when) for w, when, _ in github.started if w != "daily-build.yml"]
        self.assertEqual(sorted(w for w, _ in late), ["code-checks.yml", "codeql.yml", "nightly.yml", "ui-stress.yml", "ui.yml"])
        times = [t(when) for _, when in late]
        self.assertTrue(all(b - a >= dt.timedelta(minutes=conductor.RETRY_MINUTES) for a, b in zip(times, times[1:])), late)
        self.assertIn("late=10740s", "\n".join(said))  # code-checks, 23:30 -> 02:29
        # The day before (no runs in the fake) was missed before this chain: a warning, not red (R1 (8)).
        self.assertEqual(problems, 0)
        self.assertIn("::warning::CONDUCTOR_MISSED", "\n".join(said))
        self.assertNotIn("::error::", "\n".join(said))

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
        """Runs for every slot of the night before `day` (by the clock, on time)."""
        runs = {}
        start = t(f"{day}T00:00:00Z") - dt.timedelta(hours=1)
        for slot, moment in conductor.occurrences(start, start + dt.timedelta(hours=5)):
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


class CommandTests(unittest.TestCase):
    def test_writes_since_for_the_next_run(self):
        out = os.path.join(os.environ.get("TMPDIR", "/tmp"), f"conductor-out-{os.getpid()}")
        old = (conductor.run_clock, os.environ.get("GITHUB_OUTPUT"))
        seen = {}

        def fake(since):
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


if __name__ == "__main__":
    unittest.main()
