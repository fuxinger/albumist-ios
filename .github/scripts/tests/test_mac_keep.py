"""A186 (Fuchs 23.12.2026, 04:30: "Wir müssen du mac Logik von Github durschauen"): the Macs of a pull request's run build
and test one group after the other (mac_keep.py; ui.yml, jobs mac-1, mac-2, mac-results, kept).

What must hold, each with a red and a green case: one Mac is enough; no work is done twice, whoever comes when; a red, a cut
or a lost Mac never ends as a green; every other run starts none of these jobs; the switch gives the old way back."""
import contextlib
import datetime
import io
import itertools
import json
import os
import re
import sys
import tempfile
import unittest
from unittest import mock

try:
    import yaml
except ImportError:
    yaml = None

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
sys.path.insert(0, HERE)
os.environ.setdefault("GITHUB_REPOSITORY", "owner/repo")
import mac_keep  # noqa: E402
import mac_queue  # noqa: E402
import mac_waits  # noqa: E402
import requeue_no_runner  # noqa: E402
import test_requeue_no_runner as trn  # noqa: E402
import test_small_gate as tsg  # noqa: E402
import test_ui_evidence as tue  # noqa: E402
import test_workflows as tw  # noqa: E402
import ui_evidence  # noqa: E402
import ui_groups  # noqa: E402

setUpModule, tearDownModule = tsg.setUpModule, tsg.tearDownModule
FULL = {"group": "full", "title": tue.TITLES["full"], "app": tue.APP[:12], "tests": tue.FPS["full"][:12], "only": "x",
        "budget_min": 40}
SMALL = dict(FULL, group="small", title=tue.TITLES["small"], tests=tue.FPS["small"][:12], reduce_motion=True, budget_min=25)
PASS, FAIL, INFRA = "UI_RESULT full pass\n", tue.FAILED_LOG + "UI_RESULT full fail\n", "UI_RESULT full infra\n"


def keeping(value=True, tree=tsg.SMALL):
    """The test tree with "keep_mac": `value`."""
    return tue.repo(**{tsg.SWITCH: json.dumps(dict(json.loads(tree.read(tsg.SWITCH.replace("__", "/"))), keep_mac=value))})


class Case(unittest.TestCase):
    """A run with the groups `full` and `small`, attempt 1, on the Mac mac-1."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.dir = folder.name
        before = os.getcwd()
        os.chdir(self.dir)
        self.addCleanup(os.chdir, before)
        env = mock.patch.dict(os.environ, {
            "PLAN_MATRIX": json.dumps({"include": [FULL, SMALL]}), "GITHUB_RUN_ATTEMPT": "1", "GITHUB_JOB": "mac-1",
            "GITHUB_RUN_ID": "7", "GITHUB_OUTPUT": os.path.join(self.dir, "out"), "GH_TOKEN": "x"})
        env.start()
        self.addCleanup(env.stop)

    def quiet(self, call, *args, **kw):
        with contextlib.redirect_stdout(io.StringIO()) as out:
            value = call(*args, **kw)
        return value, out.getvalue()


# ---------------------------------------------------------------------------------------------
# Who does what


class Run:
    """A run's artifacts, and Macs that go through the steps of mac-1 (ui.yml): `Mac.steps` yields before every step, so a
    test can let them come and go in any order."""

    def __init__(self, attempt=1, names=()):
        self.names, self.attempt, self.done = set(names), attempt, []

    def take(self, work):
        name = f"{mac_keep.TAKE}{work}-attempt-{self.attempt}"
        if name in self.names:
            return False  # GitHub: "an artifact with this name already exists on the workflow run"
        self.names.add(name)
        return True

    def ask(self, job, what):
        os.environ.update(GITHUB_JOB=job, GITHUB_RUN_ATTEMPT=str(self.attempt))  # setUp puts them back
        return mac_keep.ask(what, set(self.names))

    def mac(self, job, fails=()):
        """The steps of one Mac; `fails`: work whose tests give no result there."""
        first = self.ask(job, "build")
        yield
        builds = first["go"] == "true" and self.take("build")
        yield
        if builds:
            self.done.append((job, "build"))
            yield
            self.names.add(mac_keep.PRODUCTS)
        for place in ("1", "2"):
            asked = self.ask(job, place)
            yield
            if asked["go"] != "true":
                return
            mine = self.take(asked["group"])
            yield
            while mac_keep.PRODUCTS not in self.names:
                yield "waits"
            if mine:
                self.done.append((job, asked["group"]))
                yield
                if asked["group"] not in fails:
                    self.names.add(f"{mac_keep.RESULT}{asked['group']}-attempt-{self.attempt}")
            yield


class AskTests(Case):
    def work(self, run):
        return sorted(work for _, work in run.done)

    def test_one_mac_does_everything(self):
        for job in mac_keep.MACS:
            run = Run()
            for _ in run.mac(job):
                pass
            # The longest group first (budget_min), so a second Mac that comes later still finds the short one.
            self.assertEqual(run.done, [(job, "build"), (job, "full"), (job, "small")])
        with mock.patch.dict(os.environ, {"PLAN_MATRIX": json.dumps({"include": [SMALL, FULL]})}):
            self.assertEqual(Run().ask("mac-1", "1")["group"], "full")
            self.assertEqual(Run(names={"ui-result-full-attempt-1"}).ask("mac-1", "1")["group"], "small")

    def test_the_mac_that_does_not_build_takes_the_long_group_at_once(self):
        # So its simulator boots beside the other Mac's build, and the one that builds takes the short group after it.
        run = Run()
        builds, waits = run.mac("mac-2"), run.mac("mac-1")
        for _ in range(3):
            next(builds)
        self.assertEqual([next(waits) for _ in range(5)][-1], "waits")
        self.assertEqual(run.names, {"ui-take-build-attempt-1", "ui-take-full-attempt-1"})
        list(builds), list(waits)
        self.assertEqual(run.done, [("mac-2", "build"), ("mac-2", "small"), ("mac-1", "full")])

    def test_two_macs_in_every_order_do_everything_once(self):
        # Every way two Macs can share the first ten steps, then each to its end, in both orders.
        for turns in itertools.product((0, 1), repeat=10):
            for last in ((0, 1), (1, 0)):
                run = Run()
                macs = [run.mac("mac-1"), run.mac("mac-2")]
                for turn in turns:
                    next(macs[turn], None)
                for _ in range(2):
                    for turn in last:
                        for state in macs[turn]:
                            if state == "waits":
                                break
                self.assertEqual(self.work(run), ["build", "full", "small"], (turns, last))

    def test_a_mac_that_comes_late_finds_nothing_or_the_rest(self):
        run = Run(names={mac_keep.PRODUCTS, "ui-take-build-attempt-1", "ui-take-full-attempt-1"})
        self.assertEqual(run.ask("mac-2", "build")["go"], "false")
        self.assertEqual(Run(names={"ui-take-build-attempt-1"}).ask("mac-2", "build")["go"], "false")  # while the other builds
        self.assertEqual(Run(names={mac_keep.PRODUCTS}).ask("mac-2", "build")["go"], "false")
        self.assertEqual(run.ask("mac-2", "1")["group"], "small")
        run.names.add("ui-take-small-attempt-1")
        for what in ("build", "1", "2"):
            self.assertEqual(run.ask("mac-2", what), {"go": "false"})

    def test_a_later_attempt_does_only_what_has_no_result(self):
        # A finished group, green or red, is never tested again in this run; its products are this commit's.
        names = {mac_keep.PRODUCTS, "ui-take-build-attempt-1", "ui-take-full-attempt-1", "ui-take-small-attempt-1",
                 "ui-result-full-attempt-1"}
        for left in (set(), {"ui-noresult-small-attempt-1"}, {"ui-stopped-small-attempt-1"}):
            run = Run(2, names | left)
            for _ in run.mac("mac-1"):
                pass
            self.assertEqual(self.work(run), ["small"], left)
        run = Run(2, names | {"ui-result-small-attempt-1"})
        for _ in run.mac("mac-1"):
            pass
        self.assertEqual(run.done, [])
        # Without the products (the first attempt's Mac was lost while it built) the build is taken again.
        self.assertEqual(Run(2, {"ui-take-build-attempt-1"}).ask("mac-1", "build")["go"], "true")

    def test_names_of_groups_that_begin_alike(self):
        self.assertFalse(mac_keep.finished({"ui-result-full-attempt-1"}, "full-attempt"))
        self.assertFalse(mac_keep.finished({"ui-result-full-late-attempt-1"}, "full"))
        self.assertTrue(mac_keep.finished({"ui-result-full-attempt-12"}, "full"))

    def test_the_command_writes_who_asks_and_what_there_is(self):
        with mock.patch.object(mac_keep, "artifacts", lambda: set()):
            self.assertEqual(self.quiet(mac_keep.main, ["ask", "1"])[0], 0)
        with open("take.txt", encoding="utf-8") as f:
            self.assertEqual(f.read(), "mac-1 1\n")
        with open("out", encoding="utf-8") as f:
            out = dict(line.rstrip("\n").split("=", 1) for line in f)
        self.assertEqual((out["go"], out["group"], json.loads(out["entry"])), ("true", "full", FULL))

    def test_every_page_of_the_artifacts_is_read(self):
        pages = {1: [{"name": f"a{i}", "expired": False} for i in range(100)],
                 2: [{"name": "ui-products", "expired": False}, {"name": "old", "expired": True}]}
        asked = []

        def get(path):
            asked.append(path)
            return {"total_count": 102, "artifacts": pages[int(path.rsplit("=", 1)[1])]}
        names = mac_keep.artifacts(get)
        self.assertEqual((len(names), "ui-products" in names, "old" in names), (101, True, False))
        self.assertTrue(asked[0].startswith("actions/runs/7/artifacts?per_page=100&page=1"))

    def test_an_answer_that_does_not_come_fails_the_mac(self):
        calls = []

        def gone():
            calls.append(1)
            raise OSError("no answer")
        with self.assertRaises(OSError):
            self.quiet(mac_keep.again, gone, sleep=lambda s: None)
        self.assertEqual(len(calls), 5)


class LeftOpenTests(Case):
    def test_red_only_for_a_group_nobody_could_take(self):
        for names, code in (({"ui-take-full-attempt-1", "ui-take-small-attempt-1"}, 0), ({"ui-take-full-attempt-1"}, 1), (set(), 1),
                            ({"ui-take-full-attempt-1", "ui-result-small-attempt-1-by-mac-1"}, 0)):
            with mock.patch.object(mac_keep, "artifacts", lambda: names):  # noqa: B023
                answer, out = self.quiet(mac_keep.main, ["left"])
            self.assertEqual((answer, "small" in out), (code, code == 1), names)


class ProductsTests(Case):
    TAKEN = "ui-take-build-attempt-1"

    def wait(self, looks, jobs=()):
        """products() over the artifact names of each look (the last one stays)."""
        looks, now = list(looks), [0.0]

        def names():
            look = looks.pop(0) if len(looks) > 1 else looks[0]
            if isinstance(look, Exception):
                raise look
            return look

        def sleep(seconds):
            now[0] += seconds
        return self.quiet(mac_keep.products, names, lambda: list(jobs), sleep=sleep, clock=lambda: now[0])[0] + (now[0],)

    def test_the_wait(self):
        builds = [{"name": "UI Mac 2", "status": "in_progress"}, {"name": "UI Mac 1", "status": "in_progress"}]
        ended = [{"name": "UI Mac 2", "status": "completed"}, {"name": "UI Mac 1", "status": "in_progress"},
                 {"name": "Core tests (Linux)", "status": "in_progress"}]
        there = {self.TAKEN, mac_keep.PRODUCTS}
        self.assertEqual(self.wait([there])[0], 0)
        self.assertEqual(self.wait([{self.TAKEN}, {self.TAKEN}, OSError("x"), there], builds)[0], 0)
        # The Mac that built has ended red or was lost: at once, not after 40 minutes. This Mac's own job does not count.
        status, line, waited = self.wait([{self.TAKEN}], ended)
        self.assertEqual((status, waited), (1, 0))
        self.assertIn("without its products", line)
        # Two Macs that wait do not take each other for the one that builds (second check of A248): its build is red, or it was lost.
        waits = {"status": "in_progress", "steps": [{"name": "Set up job", "conclusion": "success"}, {"name": mac_keep.BUILD_STEP, "conclusion": "skipped"},
                                                    {"name": "Wait for the UI build", "conclusion": None}]}
        both = [dict(waits, name="UI Mac 1"), dict(waits, name="UI Mac 2 (asked for once more)")]
        for state in ({"status": "completed"}, {"status": "in_progress", "steps": [{"name": mac_keep.BUILD_STEP, "conclusion": "failure"}]}):
            status, line, waited = self.wait([{self.TAKEN}], [*both, dict(state, name="UI Mac 2")])
            self.assertEqual((status, waited), (1, 0), state)
        # The build goes on, is done and its products are on their way, or the Mac has only just come: the wait goes on.
        for conclusion in (None, "success"):
            works = {"name": "UI Mac 2", "status": "in_progress", "steps": [{"name": mac_keep.BUILD_STEP, "conclusion": conclusion}]}
            self.assertEqual(self.wait([{self.TAKEN}, {self.TAKEN}, there], [*both, works])[0], 0)
        self.assertEqual(self.wait([{self.TAKEN}, {self.TAKEN}, there], [*both, {"name": "UI Mac 2", "status": "in_progress"}])[0], 0)
        # Its products came in the same moment as its end.
        self.assertEqual(self.wait([{self.TAKEN}, there], ended)[0], 0)
        # Nobody has the build (both uploads refused): two minutes, never for ever.
        status, line, waited = self.wait([set()], builds)
        self.assertEqual((status, waited), (1, mac_keep.TAKEN_GRACE))
        self.assertEqual(self.wait([set(), set(), {self.TAKEN}, there], builds)[0], 0)
        for looks, jobs in (([{self.TAKEN}], builds), ([OSError("x")], builds)):
            status, _, waited = self.wait(looks, jobs)
            self.assertEqual((status, waited), (1, mac_keep.PRODUCTS_LIMIT))


class MoreTests(Case):
    """A248: as long as a Mac is missing it is asked for again, between GitHub's looks for the older requests."""
    ASKED = "2026-12-28T15:00:00Z"
    START = datetime.datetime(2026, 12, 28, 15, tzinfo=datetime.timezone.utc).timestamp()
    WAITS, WORKS = {"status": "queued", "runner_id": 0}, {"status": "in_progress", "runner_id": 7}
    DONE = {"status": "completed", "conclusion": "success", "runner_id": 7}
    GIVEN_UP = {"status": "completed", "conclusion": "cancelled", "runner_id": 0}  # by GitHub, after 15 min
    SKIPPED = {"status": "completed", "conclusion": "skipped", "runner_id": 0}

    def more(self, *macs, job="mac-more", at=10.0, created=ASKED, **later):
        """(outputs, how long it waited) of the round `job` that began `at` seconds after the first request."""
        listed = [dict(state, name=mac_keep.MACS[name.replace("_", "-")], created_at=created) for name, state in
                  [*zip(("mac-1", "mac-2"), macs), *later.items()]]
        now = [self.START + at]
        waits = []

        def sleep(seconds):
            waits.append(seconds)
            now[0] += seconds

        answer, log = self.quiet(mac_keep.more, lambda: listed + [{"name": "Core tests (Linux)", "status": "queued"}], job, sleep=sleep, now=lambda: now[0])
        self.assertEqual(set(answer), {"first", "second"})
        self.assertEqual(len(waits), 1, log)
        return (answer["first"], answer["second"]), waits[0]

    def test_only_for_a_mac_that_has_not_come(self):
        waits, works, done, skipped = self.WAITS, self.WORKS, self.DONE, self.SKIPPED
        for macs, asks in (((waits, waits), ("true", "true")), ((works, waits), ("false", "true")), ((waits, works), ("true", "false")),
                           ((works, works), ("false", "false")), ((done, waits), ("false", "true")), ((), ("false", "false")),
                           # One group: the second Mac was never asked for, its job is skipped.
                           ((waits, skipped), ("true", "false")), ((works, skipped), ("false", "false")), ((waits,), ("true", "false")),
                           # GitHub gave the first requests up: they have ended, but nobody came.
                           ((self.GIVEN_UP, self.GIVEN_UP), ("true", "true")), ((self.GIVEN_UP, works), ("true", "false"))):
            for job in mac_keep.ROUNDS:
                self.assertEqual(self.more(*macs, job=job)[0], asks, (macs, job))

    def test_a_mac_counts_whichever_request_brought_it(self):
        waits, works = self.WAITS, self.WORKS
        third = lambda *macs, **later: self.more(*macs, job="mac-more-third", **later)[0]  # noqa: E731
        self.assertEqual(third(waits, waits, mac_1_again=works, mac_2_again=waits), ("false", "true"))
        self.assertEqual(third(waits, waits, mac_1_again=works, mac_2_again=works), ("false", "false"))
        # Two Macs for the first place, none for the second: two are here, and each does whatever is still to do.
        self.assertEqual(third(works, waits, mac_1_again=works), ("false", "false"))
        self.assertEqual(third(waits, self.SKIPPED, mac_1_again=works), ("false", "false"))
        self.assertEqual(third(works, waits, mac_1_again=self.SKIPPED, mac_2_again=self.GIVEN_UP), ("false", "true"))

    def test_its_time_counts_from_the_first_request(self):
        for job, (after, _) in mac_keep.ROUNDS.items():
            self.assertEqual(self.more(self.WAITS, job=job, at=40)[1], after - 40)
            self.assertEqual(self.more(self.WAITS, job=job, at=after + 300)[1], 0)  # it waited for Linux itself
            self.assertEqual(self.more(self.WAITS, job=job, at=-900)[1], after)  # a clock that is wrong never makes it longer
            self.assertEqual(self.more(self.WAITS, job=job, created=None)[1], after)

    def test_every_round_looks_when_no_other_request_does(self):
        rounds = [0, *(after / 60 for after, _ in mac_keep.ROUNDS.values())]
        looks = sorted(start + look for start in rounds for look in mac_waits.TRIES)
        self.assertGreaterEqual(min(b - a for a, b in zip(looks, looks[1:])), 0.5)
        self.assertEqual(rounds, [0, mac_waits.CHOSEN.second, *mac_waits.CHOSEN.further], "the plan that was replayed")
        self.assertLess(rounds[-1], mac_waits.GIVE_UP)
        for (after, name), minutes in zip(mac_keep.ROUNDS.values(), ("2.5", "10.5", "13")):
            self.assertIn(f"after {minutes} minutes", name)
            self.assertEqual(after, float(minutes) * 60)


class SimulatorTests(Case):
    def sim(self, entry, early=False, pick="U1", erase=0, boots="ok"):
        """One call of sim(): (status, what it ran)."""
        ran = []

        def run(command, **kw):
            ran.append(" ".join(os.path.basename(c) for c in command[1:]))
            done = mock.Mock(returncode=erase if "erase" in command else (0 if pick else 1), stdout=f"{pick}\n")
            return done

        def start(command, **kw):
            ran.append(" ".join(os.path.basename(c) for c in command[1:]))
            if boots is not None:
                with open("sim-ready", "w", encoding="utf-8") as f:
                    f.write(boots)
        with mock.patch.dict(os.environ, {"ENTRY": json.dumps(entry)}):
            status, self.log = self.quiet(mac_keep.sim, early, run=run, start=start, sleep=lambda s: None)
        return status, ran

    def test_fresh_for_every_group(self):
        os.mkdir("build")
        self.assertEqual(self.sim(FULL, early=True), (0, ["ui_tests.py pick --device pro",
                                                          "ui_tests.py boot --udid U1 --ready-file sim-ready"]))
        self.assertTrue(os.path.isdir("build"))
        self.assertEqual(self.sim(FULL), (0, []))  # the one that boots already
        self.assertIn("udid=U1", self.log)
        # The second group: erased and booted anew, without the first group's files.
        status, ran = self.sim(SMALL)
        self.assertEqual((status, ran), (0, ["ui_tests.py pick --device pro", "simctl shutdown all", "simctl erase U1",
                                             "ui_tests.py boot --udid U1 --reduce-motion --ready-file sim-ready"]))
        self.assertFalse(os.path.isdir("build"))
        # Also when the next group wants the same kind of simulator: never one a test has run on.
        self.assertIn("simctl erase U1", self.sim(SMALL)[1])

    def test_the_early_one_does_not_fit(self):
        self.sim(FULL, early=True)
        self.assertIn("simctl erase U1", self.sim(dict(FULL, device="se"))[1])

    def test_red_without_a_simulator(self):
        self.assertEqual(self.sim(FULL, pick="")[0], 1)
        self.assertEqual(self.sim(FULL, boots="failed")[0], 1)
        os.remove("sim.json"), os.remove("sim-ready")
        self.assertEqual(self.sim(FULL, boots=None)[0], 1)
        os.remove("sim.json")
        self.assertEqual(self.sim(FULL)[0], 0)
        os.makedirs("build")
        self.assertEqual(self.sim(SMALL, erase=1)[0], 1)  # never the first group's state for the second
        self.assertFalse(os.path.isdir("build"))  # nor its files, which the next step would upload as the second's


# ---------------------------------------------------------------------------------------------
# What counts


def mac_job(job="mac-1", place=1, begins=True, conclusion="cancelled", job_id=5, **kw):
    step = {"name": f"Run UI tests ({place})", "conclusion": conclusion, "started_at": "t"} if begins else {
        "name": f"Run UI tests ({place})", "conclusion": "skipped", "started_at": "t"}
    return dict({"id": job_id, "name": mac_keep.MACS[job], "steps": [{"name": "Set up job", "conclusion": "success"}, step]}, **kw)


class ResultTests(Case):
    def left(self, name, status=None, text=PASS, group="full"):
        folder = os.path.join("left", name.replace("GROUP", group))
        os.makedirs(folder)
        if name.startswith(mac_keep.TAKE):
            files = {"take.txt": status}
        else:
            files = {mac_keep.OUT: text, **({mac_keep.STATUS: f"{status}\n"} if status is not None else {})}
        for file, content in files.items():
            with open(os.path.join(folder, file), "w", encoding="utf-8") as f:
                f.write(content)

    def results(self, jobs=None, log=None):
        found, self.log = self.quiet(mac_keep.results, "left", lambda number: (jobs or {})[number], lambda job: log)
        return {e["group"]: e["artifact"] for e in found}

    def chosen(self, *left, jobs=None, log="MAC_KEEP begins full\nx\n"):
        """The group full's artifact with `left`: (name, status, text)."""
        import shutil
        shutil.rmtree("left", ignore_errors=True)
        for name, *rest in left:
            self.left(name, *rest)
        return self.results(jobs, log).get("full")

    def test_what_counts(self):
        self.assertIsNone(self.chosen())
        green, red = ("ui-result-full-attempt-1", 0), ("ui-result-full-attempt-1", 1, FAIL)
        take = ("ui-take-full-attempt-1", "mac-1 1\n")
        cut, cut_red = ("ui-stopped-full-attempt-1", None, "x\n"), ("ui-stopped-full-attempt-1", None, tue.FAILED_LOG)
        none, later = ("ui-noresult-full-attempt-1", 75, INFRA), ("ui-result-full-attempt-2", 0)
        self.assertEqual(self.chosen(take, green), green[0])
        self.assertEqual(self.chosen(take, red), red[0])
        self.assertEqual(self.chosen(take, none), none[0])
        self.assertEqual(self.chosen(take, cut), cut[0])
        self.assertEqual(self.chosen(cut, later), later[0])
        self.assertEqual(self.chosen(none, later), later[0])
        # A red always wins, whatever ran after it: never red, then green.
        self.assertEqual(self.chosen(red, later), red[0])
        self.assertIn("::error", self.log)
        self.assertEqual(self.chosen(cut_red, later), cut_red[0])
        self.assertEqual(self.chosen(("ui-result-full-attempt-1",), later), "ui-result-full-attempt-1")  # its time limit
        # Another group's files are not this group's.
        self.assertIsNone(self.chosen(("ui-result-full-late-attempt-1", 0)))

    def test_a_mac_that_left_nothing(self):
        take = ("ui-take-full-attempt-1", "mac-1 1\n")
        lost = lambda **kw: self.chosen(take, jobs={1: [mac_job("mac-2", job_id=4), mac_job(**kw)]})  # noqa: E731
        self.assertEqual(lost(), "lost-5")
        self.assertEqual(lost(conclusion=None), "lost-5")
        # Its tests never began (the simulator did not boot, the Mac was lost before): no result, no job, no red.
        self.assertIsNone(lost(begins=False))
        self.assertIsNone(lost(place=2))
        self.assertIsNone(lost(steps=[]))
        self.assertIn("none (no Mac came", self.log)
        # A later green counts only when the lost tests left no red: a failed test in the Mac's log, or no log at all (A51).
        later = "ui-result-full-attempt-2"
        for log, chosen in (("MAC_KEEP begins full\nx\n", later), (None, "lost-5"), ("", "lost-5"), ("x\n", later),
                            ("MAC_KEEP begins full\n" + tue.FAILED_LOG, "lost-5")):
            self.assertEqual(self.chosen(take, (later, 0), jobs={1: [mac_job()]}, log=log), chosen, log)
        # The owner approved that the Mac's job without a log counts as no result: then the later green stands.
        with mock.patch.object(ui_evidence, "approved_unreadable", lambda: {5}):
            self.assertEqual(self.chosen(take, (later, 0), jobs={1: [mac_job()]}, log=None), later)
            self.assertEqual(self.chosen(take, jobs={1: [mac_job()]}, log=None), "lost-5")
            self.assertEqual(self.chosen(take, (later, 0), jobs={1: [mac_job()]}, log="MAC_KEEP begins full\n" + tue.FAILED_LOG), "lost-5")

    def test_a_log_that_comes_late(self):
        # GitHub often stores a job's log only a while after its end (27.11.2026): asked for again, as for any group's job.
        self.left("ui-take-GROUP-attempt-1", "mac-1 1\n")
        answers, waits = [None, "", "MAC_KEEP begins full\nx\n"], []
        with mock.patch.object(ui_evidence, "ended_lately", lambda job: True), mock.patch.object(ui_evidence.time, "sleep", waits.append), \
                mock.patch.object(ui_evidence, "late_tries_left", [6]), mock.patch.object(ui_evidence, "red_in_log", wraps=ui_evidence.red_in_log) as red:
            self.quiet(mac_keep.results, "left", lambda number: [mac_job()], lambda job: answers.pop(0))
        self.assertEqual((answers, len(waits), red.call_count), ([], 2, 1))

    def test_two_macs_with_one_group_overwrite_nothing(self):
        # Cannot happen while GitHub refuses the second "Take ..."; should it once not, the red of the two counts.
        green, red = ("ui-result-full-attempt-1-by-mac-2-again", 0), ("ui-result-full-attempt-1-by-mac-1", 1, FAIL)
        self.assertEqual(self.chosen(green, red), red[0])
        self.assertEqual(self.chosen(("ui-result-full-attempt-1-by-mac-1", 0), ("ui-result-full-attempt-1-by-mac-2", 1, FAIL)),
                         "ui-result-full-attempt-1-by-mac-2")
        self.assertEqual(self.chosen(green), green[0])
        self.assertTrue(mac_keep.finished({green[0]}, "full"))
        self.assertFalse(mac_keep.finished({"ui-stopped-full-attempt-1-by-mac-1", "ui-noresult-full-attempt-1-by-mac-1"}, "full"))

    def test_the_entries_stay_the_plans(self):
        self.left("ui-result-GROUP-attempt-1", 0)
        self.left("ui-result-GROUP-attempt-1", 1, group="small")
        found, _ = self.quiet(mac_keep.results, "left", None, None)
        self.assertEqual(found, [dict(FULL, artifact="ui-result-full-attempt-1"), dict(SMALL, artifact="ui-result-small-attempt-1")])

    def test_the_command(self):
        for groups in ((), ("full",), ("full", "small")):
            for group in groups:
                os.path.isdir(f"left/ui-result-{group}-attempt-1") or self.left("ui-result-GROUP-attempt-1", 0, group=group)
            if os.path.exists("out"):
                os.remove("out")
            # Red until every group of the plan has a finished result: then a restart of the failed jobs runs it again (A221 c).
            code, said = self.quiet(mac_keep.main, ["results", "left"])
            self.assertEqual((code, "no finished result of" in said), (0, False) if len(groups) == 2 else (1, True))
            with open("out", encoding="utf-8") as f:
                out = dict(line.rstrip("\n").split("=", 1) for line in f)
            self.assertEqual(out["count"], str(len(groups)))
            self.assertEqual([e["group"] for e in json.loads(out["matrix"])["include"]], list(groups) or ["none"])

    def test_the_jobs_of_an_attempt(self):
        whole = mac_keep.jobs_of(3, lambda path: {"total_count": 1, "jobs": [path]})
        self.assertEqual(whole, ["actions/runs/7/attempts/3/jobs?per_page=100"])
        with self.assertRaises(ValueError):
            mac_keep.jobs_of(3, lambda path: {"total_count": 101, "jobs": [path]})


class ArchiveTests(Case):
    """Whether a Mac builds the app's archive after its tests (A221 c, E30-170)."""

    APP = "a" * 64 + "-" + "1" * 12
    DONE = {"ui-result-full-attempt-1", "ui-result-small-attempt-1"}

    def asked(self, names, other="completed", kept=(), job="mac-1"):
        jobs = [{"name": "UI Mac 1", "status": "in_progress" if job == "mac-1" else other},
                {"name": "UI Mac 2", "status": other if job == "mac-1" else "in_progress"}, {"name": "UI plan", "status": "in_progress"}]
        with mock.patch.dict(os.environ, {"GITHUB_JOB": job}), mock.patch("archive_source.key", lambda: self.APP), \
                mock.patch("subprocess.run", lambda *a, **k: mock.Mock(stdout="c" * 40 + "\n")):
            out, self.said = self.quiet(mac_keep.archive, set(names), lambda: jobs, lambda name: name in kept)
        self.assertEqual(out, {"go": "true", "key": self.APP, "commit": "c" * 40} if out["go"] == "true" else {"go": "false"})
        return out["go"] == "true"

    def test_the_mac_with_nothing_left_to_test_builds_it(self):
        for job in mac_keep.MACS:
            self.assertTrue(self.asked(self.DONE, job=job))
            # The other Mac still tests the last group: this one is free, and its archive is there earlier.
            self.assertTrue(self.asked({"ui-result-full-attempt-1", "ui-take-small-attempt-1"}, other="in_progress", job=job))
        # A result of an earlier attempt counts too (a restart of the red group alone).
        with mock.patch.dict(os.environ, {"GITHUB_RUN_ATTEMPT": "2"}):
            self.assertTrue(self.asked({"ui-result-full-attempt-1", "ui-result-small-attempt-2"}))

    def test_nothing_that_is_still_to_test_waits_for_it(self):
        self.assertFalse(self.asked({"ui-result-full-attempt-1"}))
        self.assertIn("a group is still open", self.said)
        # Taken, but nobody works on it any more: the run is restarted, and this Mac must not hold that.
        self.assertFalse(self.asked({"ui-result-full-attempt-1", "ui-take-small-attempt-1"}))
        self.assertIn("no result of small", self.said)

    def test_the_last_mac_can_take_over_an_abandoned_archive(self):
        names = self.DONE | {"archive-begun-" + self.APP}
        owner = {"name": "UI Mac 2", "run_attempt": 1, "status": "completed", "steps": [
            {"name": "Take the archive", "conclusion": "success"}, {"name": "Upload the archive", "conclusion": "failure"}]}
        for number in (1, 2):
            me = {"name": "UI Mac 1", "run_attempt": number, "status": "in_progress"}
            with self.subTest(attempt=number), mock.patch.dict(os.environ, GITHUB_RUN_ATTEMPT=str(number)), \
                    mock.patch("archive_source.key", return_value=self.APP), mock.patch("subprocess.run", return_value=mock.Mock(stdout="c" * 40)):
                def ask(*jobs, kept=False):
                    return self.quiet(mac_keep.archive, names, lambda: list(jobs), lambda _: kept)[0]

                self.assertEqual(ask(owner, me), {"go": "true", "key": self.APP, "commit": "c" * 40, "resume": "true"})
                self.assertEqual(ask(owner, me, kept=True), {"go": "false"})
                self.assertEqual(ask(dict(owner, status="in_progress"), me), {"go": "false"})
                self.assertEqual(ask(owner, me, dict(me, name="UI Mac 1 (asked for once more)")), {"go": "false"})
                self.assertEqual(ask(me), {"go": "false"})
                self.assertEqual(ask(owner), {"go": "false"})

    def test_one_archive_of_an_app_is_enough(self):
        for name in ("archive-begun-", "unsigned-app-"):
            self.assertFalse(self.asked(self.DONE | {name + self.APP}))
            self.assertIn("another Mac of this run", self.said)
            self.assertTrue(self.asked(self.DONE | {name + "b" * 64}))
            self.assertTrue(self.asked(self.DONE | {name + "a" * 64 + "-" + "2" * 12}))  # the same app, built by other scripts
        self.assertFalse(self.asked(self.DONE, kept={"unsigned-app-" + self.APP}))
        self.assertIn("there is one of this app", self.said)
        # One that another run only began: not there yet, and it may never come.
        self.assertTrue(self.asked(self.DONE, kept={"archive-begun-" + self.APP}))

    def test_the_command_asks_github_for_an_archive_that_is_kept(self):
        """Without an answer this step is red and nothing is built (continue-on-error in ui.yml)."""
        seen = []
        with mock.patch.object(mac_keep, "artifacts", lambda: self.DONE), mock.patch.object(mac_keep, "jobs_of", lambda n: []), \
                mock.patch("archive_source.key", lambda: self.APP), mock.patch("archive_source.kept", lambda name, get: seen.append(name) or []), \
                mock.patch("subprocess.run", lambda *a, **k: mock.Mock(stdout="c" * 40 + "\n")):
            self.assertEqual(self.quiet(mac_keep.main, ["archive"])[0], 0)
        self.assertEqual(seen, ["unsigned-app-" + self.APP])
        with open("out", encoding="utf-8") as f:
            self.assertEqual(f.read(), f"go=true\nkey={self.APP}\ncommit={'c' * 40}\n")


class SettledTests(Case):
    """The job that sums the groups waits for their results, not for the Macs (A221 c): one may still build the archive."""

    def wait(self, names, jobs):
        """`names`, `jobs`: what GitHub says at a time (seconds): lists of (from, answer); an exception is raised."""
        now = [0.0]

        def at(steps):
            answer = [value for begins, value in steps if begins <= now[0]][-1]
            if isinstance(answer, Exception):
                raise answer
            return answer
        asked = []

        def read_jobs():
            asked.append(now[0])
            return at(jobs)

        def sleep(seconds):
            now[0] += seconds
        line, _ = self.quiet(mac_keep.settled, lambda: set(at(names)), read_jobs, sleep=sleep, clock=lambda: now[0])
        self.jobs_asked = asked
        return line, now[0]

    BUSY = [{"name": "UI Mac 1", "status": "in_progress"}, {"name": "UI Mac 2", "status": "queued"},
            *({"name": name, "status": "completed"} for _, name in mac_keep.ROUNDS.values())]
    ENDED = [dict(job, status="completed") for job in BUSY]
    BOTH = {"ui-result-full-attempt-1", "ui-result-small-attempt-1"}

    def test_the_moment_the_last_result_is_there(self):
        line, waited = self.wait([(0, set()), (1500, {"ui-result-full-attempt-1"}), (2400, self.BOTH)], [(0, self.BUSY)])
        self.assertEqual((line, waited), ("every group has left its result after 40 min", 2400))
        # A group without a result, or one stopped by its limit, brings nothing more in this attempt either.
        for name in (mac_keep.NO_RESULT, mac_keep.STOPPED):
            self.assertEqual(self.wait([(0, {"ui-result-full-attempt-1", f"{name}small-attempt-1-by-mac-2"})], [(0, self.BUSY)])[1], 0)
            # One of an earlier attempt says nothing about this one.
            with mock.patch.dict(os.environ, {"GITHUB_RUN_ATTEMPT": "2"}):
                self.assertIn("no Mac is left", self.wait([(0, {"ui-result-full-attempt-1", f"{name}small-attempt-1-by-mac-2"})], [(0, self.ENDED)])[0])

    def test_no_mac_can_bring_one_any_more(self):
        line, waited = self.wait([(0, {"ui-result-full-attempt-1"})], [(0, self.BUSY), (600, self.ENDED)])
        self.assertIn("no Mac is left for small", line)
        self.assertLessEqual(waited, 600 + mac_keep.SETTLED_POLL * mac_keep.SETTLED_JOBS_EVERY + mac_keep.SETTLED_IDLE + mac_keep.SETTLED_POLL)
        # The second request may still make its two jobs: the first Macs ended without one, that job has not.
        for _, name in mac_keep.ROUNDS.values():
            waiting = [dict(job, status="queued" if job["name"] == name else "completed") for job in self.BUSY]
            self.assertGreater(self.wait([(0, set()), (3000, self.BOTH)], [(0, waiting)])[1], 2900, name)
        # The Macs of that request are jobs inside its job (they carry its name in front): they count as well.
        for name in mac_keep.MACS.values():
            again = self.ENDED + [{"name": f"UI flow / {name}", "status": "in_progress"}]
            self.assertGreater(self.wait([(0, set()), (3000, self.BOTH)], [(0, again)])[1], 2900, name)

    def test_a_mac_that_builds_the_archive_is_not_waited_for(self):
        """The other Mac was lost in its group: the verdict says so now, not once the archive is there."""
        archives = [{"name": "UI Mac 1", "status": "in_progress", "steps": [
            {"name": "Run UI tests (1)", "conclusion": "success"}, {"name": mac_keep.TAKES_ARCHIVE, "conclusion": "success"}]}, *self.ENDED[1:]]
        line, waited = self.wait([(0, {"ui-result-full-attempt-1"})], [(0, self.BUSY), (600, archives)])
        self.assertIn("no Mac is left for small", line)
        self.assertLess(waited, 900)
        # One that has not begun with it, or found that another Mac has it, still counts.
        for conclusion in (None, "skipped"):
            archives[0]["steps"][1]["conclusion"] = conclusion
            self.assertEqual(self.wait([(0, set()), (1800, self.BOTH)], [(0, archives)])[1], 1800)

    def test_the_second_request_comes_between_two_looks(self):
        """Every job listed has ended, and a moment later the next one is there: one look never decides."""
        later = self.ENDED + [{"name": "UI Mac 1", "status": "queued"}]
        self.assertEqual(self.wait([(0, set()), (1200, self.BOTH)], [(0, self.ENDED), (30, later)])[1], 1200)

    def test_github_does_not_answer_or_never_ends(self):
        self.assertEqual(self.wait([(0, OSError("503")), (900, self.BOTH)], [(0, self.BUSY)])[1], 900)
        self.assertEqual(self.wait([(0, set()), (900, self.BOTH)], [(0, OSError("503"))])[1], 900)
        self.assertEqual(self.wait([(0, set()), (900, self.BOTH)], [(0, [])])[1], 900)
        line, waited = self.wait([(0, set())], [(0, self.BUSY)])
        self.assertEqual((line, waited), ("time limit after 345 min", mac_keep.SETTLED_LIMIT))

    def test_it_asks_seldom(self):
        """Two questions a minute for the names, one every two minutes for the jobs: GitHub allows 1,000 an hour for a repository."""
        _, waited = self.wait([(0, set()), (3600, self.BOTH)], [(0, self.BUSY)])
        self.assertEqual((waited, len(self.jobs_asked)), (3600, 30))

    def test_a_group_without_a_result_is_red_whatever_the_wait_said(self):
        with mock.patch.object(mac_keep, "settled", lambda *a, **k: "time limit after 345 min"):
            self.assertEqual(self.quiet(mac_keep.main, ["settled"])[0], 0)
        os.makedirs("left/ui-result-full-attempt-1")
        self.assertEqual(mac_keep.missing_results("left"), ["small"])
        os.makedirs("left/ui-result-small-attempt-2")
        self.assertEqual(mac_keep.missing_results("left"), [])
        self.assertEqual(mac_keep.missing_results("nowhere"), ["full", "small"])


STAMP = "2026-12-23T03:38:52.1234567Z "


class ReplayTests(Case):
    """The step "Run UI tests" of the job kept, read by ui_evidence.py as any group's job."""

    def replay(self, artifact, status=None, text=PASS, logs=None, infra=None):
        os.makedirs("build", exist_ok=True)
        for name, content in ((mac_keep.OUT, text), (mac_keep.STATUS, status), (mac_keep.INFRA, infra)):
            path = os.path.join("build", name)
            if content is None:
                if os.path.exists(path):
                    os.remove(path)
                continue
            with open(path, "w", encoding="utf-8") as f:
                f.write(f"{content}")
        if artifact.startswith(mac_keep.LOST):
            self.quiet(mac_keep.fetch_lost, artifact, logs=logs)
        return self.quiet(mac_keep.replay, "full", artifact)

    def verdict(self, artifact, status=None, text=PASS, logs=None, infra=None):
        """What ui_evidence.py makes of the job: its step red or green, the log its output, and the step after it, which
        fails when the file no-test-result is there (ui.yml)."""
        code, out = self.replay(artifact, status, text, logs, infra)
        no_result = code == 0 and os.path.exists("build/no-test-result")
        job = tue.job("full", "success" if code == 0 and not no_result else "failure", "success" if code == 0 else "failure",
                      job_id=1)
        if no_result:
            job["steps"].append({"name": "No test result (simulator or XCTest failed in every pass)", "conclusion": "failure"})
        log = "".join(STAMP + line + "\n" for line in out.splitlines())
        found = ui_evidence.results([tue.run(1, "a" * 40, [job])], logs=lambda _: log)
        return found[0]["result"]

    def test_a_result_as_the_mac_had_it(self):
        self.assertEqual(self.verdict("ui-result-full-attempt-1", 0), "green")
        self.assertEqual(self.verdict("ui-result-full-attempt-1", 1, FAIL), "red")
        self.assertEqual(self.verdict("ui-noresult-full-attempt-1", 75, INFRA, infra="boot"), "none")
        self.assertEqual(self.replay("ui-noresult-full-attempt-1", 75, INFRA, infra="boot")[0], 0)
        self.assertEqual(self.verdict("ui-noresult-full-attempt-1", 75, INFRA), "none")  # that file got lost: never green
        # A job of its own that ended with an error of its own and no failed test: no result either.
        code, out = self.replay("ui-result-full-attempt-1", 2, "Traceback\n")
        self.assertEqual(code, 2)

    def test_never_green_without_the_word(self):
        for status, text in ((0, ""), (0, "x\n"), (0, "UI_RESULT small pass\n"), (0, FAIL), (0, INFRA), (None, PASS), ("", PASS),
                             ("x", PASS), (256, PASS), (1, PASS), (75, PASS), (75, INFRA)):
            for artifact in ("ui-result-full-attempt-1", "ui-stopped-full-attempt-1", "ui-noresult-full-attempt-1"):
                with self.subTest(status=status, text=text, artifact=artifact):
                    self.assertNotEqual(self.replay(artifact, status, text)[0], 0)
                    self.assertNotEqual(self.verdict(artifact, status, text), "green")

    def test_cut_off(self):
        # Cancelled in the middle (a newer push): no result, or red when a test had failed before. Its time limit: red.
        self.assertEqual(self.verdict("ui-stopped-full-attempt-1", None, "Test Case started\n"), "none")
        self.assertEqual(self.verdict("ui-stopped-full-attempt-1", None, ""), "none")
        self.assertEqual(self.verdict("ui-stopped-full-attempt-1", None, tue.FAILED_LOG), "red")
        self.assertEqual(self.verdict("ui-result-full-attempt-1", None, "Test Case started\n"), "red")

    def test_a_lost_mac(self):
        def log(*groups, end="##[error]The runner has received a shutdown signal.\n"):
            lines = "##[group]Run echo \"MAC_KEEP begins $GROUP\"\n"
            for group, text in groups:
                lines += f"MAC_KEEP begins {group}\n::stop-commands::x\n{text}"
            return lambda job: self.assertEqual(job, "5") or "".join(STAMP + line + "\n" for line in (lines + end).splitlines())
        self.assertEqual(self.verdict("lost-5", logs=log(("full", "Test Case started\n"))), "none")
        self.assertEqual(self.verdict("lost-5", logs=log(("full", FAIL))), "red")
        self.assertEqual(self.verdict("lost-5", logs=log(("full", tue.FAILED_LOG))), "red")
        self.assertEqual(self.verdict("lost-5", logs=log(("full", "x\nUI_RESULT full fail\n"))), "red")  # a hang: no failed case
        # Its tests were green and only the uploads were lost: not green, it runs again.
        self.assertEqual(self.verdict("lost-5", logs=log(("full", PASS))), "none")
        # The other group's red before it is not this group's.
        self.assertEqual(self.verdict("lost-5", logs=log(("small", tue.FAILED_LOG), ("full", "x\n"))), "none")
        # Lost in the first second of the step: the log ends before the tests began. No result, as for any group.
        self.assertEqual(self.verdict("lost-5", logs=log(("small", PASS))), "none")
        # No log: red (A51), until the owner approves that the Mac's job counts as no result, before or after this job ran.
        for logs in (lambda job: None, lambda job: ""):
            self.assertEqual(self.verdict("lost-5", logs=logs), "red")
            for approved, result in (({5}, "none"), ({1}, "none"), ({6}, "red")):
                with mock.patch.object(ui_evidence, "approved_unreadable", lambda: approved):  # noqa: B023
                    self.assertEqual(self.verdict("lost-5", logs=logs), result, approved)
        code, out = self.replay("lost-5", logs=lambda job: None)
        self.assertEqual((code, out.splitlines()[-3:-1]), (1, ["UI_RESULT full fail", "MAC_LOG_GONE job 5"]))  # older branches read the first
        for approved, state in ((set(), ("red", "gone")), ({5}, ("none", "gone, approved as no result"))):
            with mock.patch.object(ui_evidence, "approved_unreadable", lambda: approved):  # noqa: B023
                job = tue.job("full", "failure", "failure", job_id=1)
                found = ui_evidence.results([tue.run(1, "a" * 40, [job])], logs=lambda _: out)[0]
                self.assertEqual((found["result"], found["log"]), state)

    def test_a_lost_macs_log_that_cannot_be_read_is_no_result(self):
        """GitHub does not answer: this step is red, and "Run UI tests" behind it is skipped instead of red without a word."""
        def silent(job):
            raise ui_evidence.ApiError("502")
        waits = []
        with mock.patch.object(mac_keep.again, "__defaults__", (5, 15, waits.append)), contextlib.redirect_stdout(io.StringIO()), \
                self.assertRaises(ui_evidence.ApiError):
            mac_keep.fetch_lost("lost-5", logs=silent)
        self.assertEqual(waits, [15] * 4)
        self.assertFalse(os.path.exists(os.path.join("build", mac_keep.LOST_LOG)))

    def test_the_output_is_there_word_for_word(self):
        text = "UI_FLAKY_RETRY full test01_Hot\nUI_LIVE x\n" + PASS
        self.assertEqual(self.replay("ui-result-full-attempt-1", 0, text), (0, text))


# ---------------------------------------------------------------------------------------------
# The plan, the workflow, the other scripts


class PlanTests(unittest.TestCase):
    """Which run keeps its Macs."""
    setUp, read, outputs = tue.CommandTests.setUp, tue.CommandTests.read, tue.CommandTests.outputs
    call = tsg.EvidenceTests.call

    def keep(self, tree, choice="auto", **kw):
        code, log = self.call(ui_evidence.plan, choice, tree=tree, **dict({"late": True}, **kw))
        self.assertEqual(code, 0, log)
        out = self.outputs()
        self.assertEqual(out.get("keep") == "true", "UI_PLAN keeps its Macs" in log)
        return out.get("keep"), sorted(e["group"] for e in json.loads(out["matrix"])["include"])

    def test_only_a_pull_request_with_the_small_gate_and_the_switch(self):
        on = keeping()
        self.assertEqual(self.keep(on, pr=True), ("true", ["full", "small"]))
        self.assertEqual(self.keep(on, "all", pr=True), ("true", ["full", "small"]))
        for value in (False, None, "true", 1, "on", {}):
            self.assertEqual(self.keep(keeping(value), pr=True), (None, ["full", "small"]), value)
        self.assertEqual(self.keep(tsg.SMALL, pr=True)[0], None)
        # The full gate, the night, a run by hand, TestFlight: every group its own Mac, as before.
        self.assertEqual(self.keep(keeping(tree=tsg.FULL), pr=True)[0], None)
        self.assertEqual(self.keep(on, night=True)[0], None)
        self.assertEqual(self.keep(on)[0], None)
        self.assertEqual(self.keep(on, "full"), (None, ["full"]))
        # The full gate with only two groups left to run: they may be of any length, so as before too.
        self.assertEqual(self.keep(keeping(tree=tsg.FULL), pr=True, runs=[tsg.run(("device", "other"), run_id=8)]),
                         (None, ["full", "small"]))

    def test_one_group_or_none(self):
        done = lambda *groups: [tsg.run(groups, run_id=8)]  # noqa: E731
        self.assertEqual(self.keep(keeping(), pr=True, runs=done("small")), ("true", ["full"]))
        self.assertEqual(self.keep(keeping(), pr=True, runs=done("small", "full"))[0], None)

    def test_at_most_as_many_groups_as_a_mac_has_places(self):
        groups = ui_groups.Groups(keeping())
        self.assertEqual([groups.keeps(["g"] * n) for n in range(4)], [False, True, True, False])
        self.assertEqual(ui_groups.KEPT_GROUPS, 2)

    def test_the_switch_changes_no_fingerprint_and_is_readable_here(self):
        self.assertEqual(ui_groups.Groups(keeping()).fingerprints(), tue.FPS)
        self.assertEqual(ui_groups.app_fingerprint(keeping()), tue.APP)
        with open(os.path.join(ROOT, ".github", "ui-groups.json"), encoding="utf-8") as f:
            self.assertIn(json.load(f)["keep_mac"], (True, False))
        self.assertFalse(ui_groups.keep_mac(tue.repo(**{tsg.SWITCH: "{"})))


MACS = tuple(mac_keep.MACS)
ARCHIVE_STEPS = ("Archive for the upload (whether this Mac builds it)", "Take the archive", "XcodeGen for the archive",
                 "Archive for the upload (unsigned, no team)", "Upload the archive")
OLD_WAY = ("build", "build-started", "ui")


@unittest.skipIf(yaml is None, "needs PyYAML")
class WorkflowTests(unittest.TestCase):
    """ui.yml."""

    @classmethod
    def setUpClass(cls):
        cls.text = tw.read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))
        cls.jobs = yaml.safe_load(cls.text)["jobs"]
        cls.steps = {job: {s.get("name") or s["uses"].split("@")[0]: s for s in cls.jobs[job]["steps"]} for job in cls.jobs}

    def starts(self, job, needs, cancelled=False, attempt=1, switch=None, ctx=None):
        expr = str(self.jobs[job]["if"]).replace("${{", "").replace("}}", "").strip()
        for function, value in (("!cancelled()", "false" if cancelled else "true"), ("always()", "true"),
                                ("fromJSON(needs.plan.outputs.matrix).include[0].group", "first_group")):
            expr = expr.replace(function, value)
        self.assertIsNone(re.search(r"\w\(", expr), expr)
        ctx = ctx or tw.pr_context()
        github = dict(ctx["github"], run_attempt=attempt)
        return bool(tw.gh_expr(expr, dict(ctx, github=github, needs=needs, first_group="full", vars={"UI_REPLACE_LOST": switch})))

    @staticmethod
    def plan(keep="true", count="2", docs="", result="success"):
        return {"plan": {"result": result, "outputs": {"keep": keep, "count": count, "docs_only": docs, "late_count": "0"}}}

    def test_a_run_goes_one_way_or_the_other(self):
        for keep, new in (("true", True), (None, False), ("", False), ("false", False)):
            needs = self.plan(keep)
            for job in ("mac-1", "mac-2", "mac-results"):
                self.assertEqual(self.starts(job, needs), new, (job, keep))
            for job in ("build", "build-started"):
                self.assertEqual(self.starts(job, needs), not new, (job, keep))
        skipped = dict(self.plan(), **{job: {"result": "skipped", "outputs": {}} for job in (*OLD_WAY, "ui-late", "ui-watch")})
        for job in ("ui", "ui-late", "ui-watch", "ui-replace"):
            self.assertFalse(self.starts(job, skipped), job)
        for job in ("mac-1", "mac-2", "mac-results"):
            for needs in (self.plan(docs="true"), self.plan(result="failure")):
                self.assertFalse(self.starts(job, needs), job)
        self.assertFalse(self.starts("mac-1", self.plan(), cancelled=True))
        # One group: one Mac.
        self.assertTrue(self.starts("mac-1", self.plan(count="1")))
        self.assertFalse(self.starts("mac-2", self.plan(count="1")))

    def test_the_later_requests(self):
        rounds = list(mac_keep.ROUNDS)
        self.assertEqual(sorted(job for job in mac_keep.MACS if job not in mac_keep.FIRST_ASKED),
                         sorted(f"mac-{n}-{word}" for n in (1, 2) for word in ("again", "third", "fourth")))
        for word, asks in zip(("again", "third", "fourth"), rounds):
            for job, mine, other in ((f"mac-1-{word}", "first", "second"), (f"mac-2-{word}", "second", "first")):
                ask = lambda more, others="false", **kw: self.starts(  # noqa: E731
                    job, dict(self.plan(), **{asks: {"result": "success", "outputs": {mine: more, other: others}}}), **kw)  # noqa: B023
                self.assertTrue(ask("true"))
                for more in ("false", "", None):
                    self.assertFalse(ask(more, others="true"), more)
                # Once in a run; not after a cancelled run; the switch of Z28 stops it too.
                self.assertFalse(ask("true", attempt=2))
                self.assertFalse(ask("true", cancelled=True))
                self.assertFalse(ask("true", switch="off"))
                self.assertEqual(self.jobs[job]["needs"], ["plan", asks])
        self.assertTrue(self.starts("mac-more", self.plan()))
        for kw in ({"attempt": 2}, {"cancelled": True}):
            self.assertFalse(self.starts("mac-more", self.plan(), **kw))
        for needs in (self.plan(keep=None), self.plan(docs="true"), self.plan(result="failure")):
            self.assertFalse(self.starts("mac-more", needs))
        # A round goes on only while the one before it found a Mac missing: no place on Linux for a run that has its Macs.
        for before, job in zip(rounds, rounds[1:]):
            self.assertEqual(self.jobs[job]["needs"], ["plan", before])
            for first, second, goes in (("true", "false", True), ("false", "true", True), ("true", "true", True), ("false", "false", False),
                                        ("", "", False), (None, None, False)):
                needs = dict(self.plan(), **{before: {"result": "success", "outputs": {"first": first, "second": second}}})
                self.assertEqual(self.starts(job, needs), goes, (job, first, second))
                for kw in ({"attempt": 2}, {"cancelled": True}, {"switch": "off"}):
                    self.assertFalse(self.starts(job, needs, **kw))
            self.assertFalse(self.starts(job, dict(self.plan(), **{before: {"result": "skipped", "outputs": {}}})))
        last = 0
        for job, (after, name) in mac_keep.ROUNDS.items():
            self.assertEqual(self.jobs[job]["name"], name)
            self.assertEqual(self.jobs[job]["outputs"], {
                "first": "${{ steps.more.outputs.first }}", "second": "${{ steps.more.outputs.second }}"})
            self.assertEqual(self.jobs[job]["steps"], self.jobs["mac-more"]["steps"])
            self.assertGreater(self.jobs[job]["timeout-minutes"] * 60, after - last + 5 * 60)
            last = after

    def test_the_results(self):
        needs = {"mac-results": {"result": "success", "outputs": {"count": "1"}}}
        self.assertTrue(self.starts("kept", needs, cancelled=True))  # a red found before a cancel stays
        for outputs, result in (({"count": "0"}, "success"), ({"count": ""}, "success"), ({"count": "0"}, "failure"), ({"count": ""}, "failure"),
                                ({"count": "1"}, "cancelled"), ({}, "skipped")):
            self.assertFalse(self.starts("kept", {"mac-results": {"result": result, "outputs": outputs}}))
        # A221 c: red because another group has no result; the one that is there counts all the same.
        self.assertTrue(self.starts("kept", {"mac-results": {"result": "failure", "outputs": {"count": "1"}}}))
        # It asks for no Mac: one that builds the archive after its tests would hold the verdict. It waits by itself (settled).
        self.assertEqual(self.jobs["mac-results"]["needs"], ["plan"])
        names = list(self.steps["mac-results"])
        self.assertEqual(names[1:], ["Results of every group there", "Download the results", "Which groups have one"])
        self.assertGreater(self.jobs["mac-results"]["timeout-minutes"], mac_keep.SETTLED_LIMIT / 60 + 10)
        self.assertGreaterEqual(mac_keep.SETTLED_LIMIT / 60, self.jobs["mac-1"]["timeout-minutes"])
        self.assertIn(mac_keep.TAKES_ARCHIVE, self.steps["mac-1"])
        self.assertIn(mac_keep.BUILD_STEP, self.steps["mac-1"])
        for name, begins in (("Take the archive", "archive-begun-"), ("Upload the archive", "unsigned-app-")):
            self.assertEqual(self.steps["mac-1"][name]["with"]["name"], begins + "${{ steps.ask_archive.outputs.key }}")
        for name in ARCHIVE_STEPS:  # nothing about the archive colours the run
            self.assertTrue(self.steps["mac-1"][name]["continue-on-error"])
        self.assertEqual(self.jobs["kept"]["name"], self.jobs["ui"]["name"])
        self.assertEqual(self.jobs["kept"]["strategy"], {"fail-fast": False, "matrix": "${{ fromJSON(needs.mac-results.outputs.matrix) }}"})
        for job in ("verdict", "summary"):
            self.assertIn("kept", self.jobs[job]["needs"])
            self.assertFalse(set(MACS) & set(self.jobs[job]["needs"]), "a Mac nobody needed holds no verdict")
        self.assertTrue(self.starts("summary", {"kept": {"result": "success"}, **{
            job: {"result": "skipped"} for job in ("ui", "ui-late", "ui-replace")}}))
        for job in ("mac-results", "kept", *mac_keep.ROUNDS):
            self.assertEqual(self.jobs[job]["runs-on"], "ubuntu-24.04")

    def test_a_forks_pull_request_goes_the_old_way(self):
        # As before A186: one request for each part, no second one (ui-watch leaves forks out too).
        expr = self.jobs["plan"]["outputs"]["keep"].replace("${{", "").replace("}}", "").strip()
        for fork, keep in ((False, "true"), (True, "")):
            ctx = tw.pr_context()
            ctx["github"]["event"]["pull_request"]["head"] = {"repo": {"fork": fork}}
            self.assertEqual(tw.gh_expr(expr, dict(ctx, steps={"plan": {"outputs": {"keep": "true"}}})), keep)

    def test_an_abandoned_archive_reuses_the_existing_start_marker(self):
        steps = self.steps["mac-1"]
        for go, resume, taken, upload, build in (("true", "true", "skipped", False, True), ("true", "", "success", True, True),
                                                ("true", "", "failure", True, False), ("false", "", "skipped", False, False)):
            ctx = {"steps": {"ask_archive": {"outcome": "success", "outputs": {"go": go, "resume": resume}},
                             "take_archive": {"outcome": taken}}}
            for step, expected in (("Take the archive", upload), ("XcodeGen for the archive", build)):
                expr = steps[step]["if"].replace("${{", "").replace("}}", "").strip()
                self.assertEqual(tw.gh_expr(expr, ctx), expected, (go, resume, taken, step))

    def test_the_token_is_there_only_where_github_is_asked(self):
        self.assertNotIn("GH_TOKEN", self.jobs["mac-1"]["env"])
        asks = {name for name, step in self.steps["mac-1"].items() if "GH_TOKEN" in step.get("env", {})}
        self.assertEqual(asks, {name for name, step in self.steps["mac-1"].items()
                                if re.search(r"mac_keep\.py (ask|products|left|archive)", step.get("run", ""))})
        self.assertEqual(len(asks), 6)

    def test_the_macs_are_alike(self):
        for job, name in mac_keep.MACS.items():
            here = self.jobs[job]
            self.assertEqual((here["name"], here["runs-on"]), (name, self.jobs["ui"]["runs-on"]))
            self.assertEqual((here["steps"], here["env"]), (self.jobs["mac-1"]["steps"], self.jobs["mac-1"]["env"]))
            self.assertEqual(here["permissions"], {"contents": "read", "actions": "read"})
            self.assertEqual(here["timeout-minutes"], 30 + 2 * ui_evidence.GROUP_TIMEOUT_MINUTES + 15)
        for job in ("mac-results", "kept", *mac_keep.ROUNDS):
            self.assertEqual(self.jobs[job]["permissions"], {"contents": "read", "actions": "read"})
        self.assertEqual(mac_keep.MACS.keys(), {job for job in self.jobs if job.startswith("mac-")} - {"mac-results", *mac_keep.ROUNDS})

    def test_a_group_runs_as_in_its_own_job(self):
        own = [line for line in self.steps["ui"]["Run UI tests"]["run"].splitlines() if not line.startswith("#")]
        end = own.index("status=${PIPESTATUS[0]}")
        for n in (1, 2):
            step = self.steps["mac-1"][f"Run UI tests ({n})"]
            lines = step["run"].splitlines()
            self.assertEqual(lines[:2], [f'echo "{mac_keep.BEGINS}$GROUP"', 'echo "::stop-commands::$STOP"'])
            self.assertEqual(lines[2:2 + end + 1], own[:end + 1])
            self.assertEqual(lines[end + 3:end + 6], ['echo "::$STOP::"', f'echo "$status" > build/{mac_keep.STATUS}',
                                                      'echo "status=$status" >> "$GITHUB_OUTPUT"'])
            self.assertEqual(step["timeout-minutes"], ui_evidence.GROUP_TIMEOUT_MINUTES)
            # The same settings of the group, from the plan's entry.
            mine, theirs = dict(step["env"]), dict(self.jobs["ui"]["env"], **self.steps["ui"]["Run UI tests"].get("env", {}))
            # The device: mac_keep.py sim. Quick: never a pull request's run (the job's env).
            for key in ("UDID", "XCTESTRUN", "STOP", "GROUP", "DEVICE", "TEST_RUNNER_ALBUMIST_UI_QUICK"):
                mine.pop(key, None), theirs.pop(key, None)
            self.assertEqual({k: v.replace(f"fromJSON(steps.ask_{n}.outputs.entry || '{{}}').", "matrix.") for k, v in mine.items()},
                             theirs)
            self.assertEqual(self.steps["mac-1"][f"Upload the result ({n})"]["with"],
                             self.steps["mac-1"][f"Upload the result, second try ({n})"]["with"])
        self.assertIn(mac_keep.OUT, "\n".join(own))

    def test_the_two_places_are_alike(self):
        names = [s.get("name") or "" for s in self.jobs["mac-1"]["steps"]]
        take, first, second = (names.index(n) for n in ("The first group this Mac tests", "Simulator for the first group",
                                                        "The second group this Mac tests"))
        steps = self.jobs["mac-1"]["steps"]
        # The first group is taken before the wait for the products, the second one asked for only when there was a first.
        self.assertEqual(names[take + 2:first], ["Start the simulator of the first group", "Wait for the UI build", "Download build products",
                                                 "Unpack build products", "Built tests present"])
        self.assertNotIn("if", steps[take])
        for step in steps[take + 3:take + 5]:  # the Mac that built has the products
            self.assertEqual(step["if"], "${{ steps.ask_1.outputs.go == 'true' && steps.take_build.outcome != 'success' }}")
        self.assertEqual(steps[second]["if"], "${{ steps.ask_1.outputs.go == 'true' }}")
        length = 2 + second - first
        one = json.dumps(steps[take:take + 2] + steps[first:second])
        two = json.dumps([{k: v for k, v in steps[second].items() if k != "if"}, *steps[second + 1:second + length]])
        for old, new in (("first group", "second group"), ("_1", "_2"), ("(1)", "(2)"), ("ask 1", "ask 2"), ("run_id }}-1", "run_id }}-2")):
            one = one.replace(old, new)
        self.assertEqual(one, two)
        self.assertEqual(names[second + length:], ["No group left that nobody took", "No test result (simulator or XCTest failed in every pass)",
                                                           "Upload Kurzbefund (only when red)", *ARCHIVE_STEPS])

    def test_the_build_is_the_same(self):
        own, here = self.steps["build"], self.steps["mac-1"]
        self.assertEqual(here["Build for testing"]["run"], own["Build for testing"]["run"] + 'cd "$GITHUB_WORKSPACE" && rm -rf build/dd\n')
        for name in ("Install XcodeGen", "Deprecated APIs (A81, report only)"):
            self.assertEqual(here[name]["run"], own[name]["run"])
        self.assertEqual(here["Upload build products"]["with"], own["Upload build products"]["with"])
        self.assertEqual(here["Upload build products"]["with"]["name"], mac_keep.PRODUCTS)
        self.assertEqual(self.steps["ui"]["Unpack build products"]["run"].replace("products-download/", ""),
                         here["Unpack build products"]["run"])
        self.assertEqual(self.steps["ui"]["Built tests present"]["run"], here["Built tests present"]["run"])

    def test_nobody_takes_the_same_twice(self):
        # GitHub refuses the second artifact of a name only without overwrite; the Mac then goes on (continue-on-error).
        for name, work in (("Take the build", "build"), ("Take the first group", "${{ steps.ask_1.outputs.group }}"),
                           ("Take the second group", "${{ steps.ask_2.outputs.group }}")):
            step = self.steps["mac-1"][name]
            self.assertEqual(step["with"]["name"], f"{mac_keep.TAKE}{work}-attempt-${{{{ github.run_attempt }}}}")
            self.assertNotIn("overwrite", step["with"])
            self.assertEqual((step["continue-on-error"], step["with"]["path"]), (True, "take.txt"))
            self.assertEqual(step["with"]["if-no-files-found"], "error")  # else an upload of nothing would count as taken
        # What a group left is uploaded only when its own tests ran.
        for n in (1, 2):
            for name in ("Upload the result", "Job summary", "Upload video of the sorting show", "Upload results"):
                self.assertTrue(self.steps["mac-1"][f"{name} ({n})"]["if"].startswith(
                    f"${{{{ always() && steps.run_{n}.outcome != '' && steps.run_{n}.outcome != 'skipped'"), (name, n))
        for name, step in self.steps["mac-1"].items():
            outcome = {"Install XcodeGen": "take_build", "Build for testing": "take_build", "Upload build products": "take_build",
                       "Simulator for the first group": "take_1", "Run UI tests (1)": "take_1", "Simulator for the second group": "take_2",
                       "Run UI tests (2)": "take_2"}.get(name)
            if outcome:
                self.assertEqual(step["if"], f"${{{{ steps.{outcome}.outcome == 'success' }}}}", name)

    def test_the_name_of_a_result(self):
        for n in (1, 2):
            expr = self.steps["mac-1"][f"Upload the result ({n})"]["with"]["name"].split("}}")[0].replace("${{", "")
            expr = expr.replace("hashFiles('build/ui-status')", "status").replace("hashFiles('build/no-test-result')", "infra")
            kind = lambda status, infra, outcome: tw.gh_expr(expr, {  # noqa: E731
                "status": status, "infra": infra, "steps": {f"run_{n}": {"outcome": outcome}}}) + "-"  # noqa: B023
            self.assertEqual(kind("h", "", "success"), mac_keep.RESULT)
            self.assertEqual(kind("h", "h", "success"), mac_keep.NO_RESULT)
            self.assertEqual(kind("", "", "cancelled"), mac_keep.STOPPED)
            self.assertEqual(kind("", "", "failure"), mac_keep.RESULT)  # its time limit: red (replay)
        pattern = self.steps["mac-results"]["Download the results"]["with"]["pattern"]
        self.assertEqual(pattern, "ui-{take,result,noresult,stopped}-*")

    def test_the_result_is_read_like_any_groups(self):
        steps = self.steps["kept"]
        self.assertIn("mac_keep.py replay", steps[ui_evidence.TEST_STEP]["run"])
        record = "Keep the retry record for the run summary"
        for name in ("No test result (simulator or XCTest failed in every pass)", "Upload test output", record, f"{record} (second try)"):
            if name != record:
                self.assertEqual(steps[name], self.steps["ui"][name], name)
        self.assertEqual({k: v for k, v in steps[record].items() if k != "if"}, {k: v for k, v in self.steps["ui"][record].items() if k != "if"})
        # The retry record counts once: not again when this job repeats the result of an earlier attempt.
        expr = steps[record]["if"].replace("${{ always() && contains(matrix.artifact, ", "").replace(") }}", "")
        self.assertEqual(expr, "format('-attempt-{0}-', github.run_attempt)")
        for n in (1, 2):
            self.assertTrue(self.steps["mac-1"][f"Upload the result ({n})"]["with"]["name"].endswith(
                f"-${{{{ steps.ask_{n}.outputs.group }}}}-attempt-${{{{ github.run_attempt }}}}-by-${{{{ github.job }}}}"))
        self.assertEqual(steps["Download the Mac's result"]["if"], "${{ !startsWith(matrix.artifact, '" + mac_keep.LOST + "') }}")
        lost = steps["Download the lost Mac's log"]
        self.assertEqual(lost["if"], "${{ startsWith(matrix.artifact, '" + mac_keep.LOST + "') }}")
        self.assertIn("mac_keep.py fetch-lost", lost["run"])
        self.assertNotIn("continue-on-error", lost)
        self.assertNotIn("if", steps[ui_evidence.TEST_STEP])  # so it is skipped after a red download
        self.assertTrue(ui_evidence.earlier_attempts.is_machinery("Download the lost Mac's log"))


class UnsettledTests(unittest.TestCase):
    """A red on a Mac that still tests its second group, seen by another run's verdict (ui_evidence.py, unsettled)."""

    class Verifier:
        def __init__(self, own):
            self.own = own

        def test_keys(self, sha):
            return self.own

    @staticmethod
    def mac(ended, second="in_progress", conclusion=None):
        steps = [{"name": "Run UI tests (1)", "status": "completed", "conclusion": "success"},
                 {"name": "Upload results (1)", "status": "completed", "conclusion": ended},
                 {"name": "Run UI tests (2)", "status": second, "conclusion": conclusion},
                 {"name": "Upload results (2)", "status": "queued", "conclusion": None}]
        return {"id": 5, "name": "UI Mac 1", "status": "in_progress", "steps": steps}

    def ask(self, *jobs, own=("k",), sha="a" * 40, run_id=8):
        run = {"id": run_id, "event": "push", "head_sha": sha, "html_url": "u"}
        return ui_evidence.unsettled([(run, list(jobs))], 9, {"k"}, self.Verifier(set(own)))

    def test_a_group_that_ended_not_green_holds_the_verdict_until_its_job_says_which(self):
        self.assertEqual(self.ask(self.mac("success")), ["u"])
        self.assertEqual(self.ask(dict(self.mac("success"), name="UI flow / UI Mac 2 (asked for once more)")), ["u"])
        self.assertEqual(self.ask(self.mac("skipped")), [])  # green so far
        self.assertEqual(self.ask(self.mac("skipped", "completed", "cancelled")), ["u"])
        self.assertEqual(self.ask(self.mac("success"), run_id=9), [])  # this run: its verdict waits for its groups anyway
        waits, ended = dict(tue.job("full", None, None), status="in_progress"), dict(tue.job("small", "failure", "failure"), status="completed")
        self.assertEqual(self.ask(self.mac("success"), ended), [])
        self.assertEqual(self.ask(self.mac("success"), ended, waits), ["u"])

    def test_only_for_a_run_with_one_of_these_keys(self):
        self.assertEqual(self.ask(self.mac("success"), own=("other",)), [])
        self.assertEqual(self.ask(self.mac("success"), own=()), ["u"])  # its test code cannot be read
        self.assertEqual(self.ask(self.mac("success"), own=("other",), sha=None), ["u"])

    def test_the_steps_are_those_of_the_workflow(self):
        with open(os.path.join(ROOT, ".github", "workflows", "ui.yml"), encoding="utf-8") as f:
            text = f.read()
        for n in (1, 2):
            self.assertIn(f"      - name: Upload results ({n})\n", text)
            step = text.split(f"      - name: Upload results ({n})\n")[1].split("      - name: ")[0]
            self.assertIn(f"steps.run_{n}.outputs.status != '0' }}}}", step)
            self.assertTrue(ui_evidence.MAC_NOT_GREEN.match(f"Upload results ({n})") and ui_evidence.MAC_TESTS.match(f"Run UI tests ({n})"))
        self.assertFalse(ui_evidence.MAC_NOT_GREEN.match("Upload results") or ui_evidence.UI_MAC.search("UI results of the Macs"))
        for name in mac_keep.MACS.values():
            self.assertTrue(ui_evidence.UI_MAC.search(name))


class OtherScriptsTests(unittest.TestCase):
    LOST = {"conclusion": "cancelled", "status": "completed", "steps": [], "labels": ["xcode-27"], "runner_id": 0}
    WORKS = {"conclusion": None, "status": "in_progress", "steps": [{"name": "x", "started_at": "t"}], "labels": ["xcode-27"]}

    def test_the_queue_waits_for_one_of_the_two(self):
        queued = {"conclusion": None, "status": "queued", "steps": [], "labels": ["xcode-27"]}
        jobs = lambda *kinds: [dict(kind, name=f"UI Mac {n}") for n, kind in enumerate(kinds, 1)]  # noqa: E731
        self.assertEqual(len(mac_queue.queued_macs(jobs(queued, queued))), 2)
        self.assertEqual(mac_queue.queued_macs(jobs(self.WORKS, queued)), [])
        self.assertEqual(mac_queue.queued_macs(jobs(queued, self.WORKS)), [])
        self.assertEqual(len(mac_queue.queued_macs(jobs(self.WORKS, queued) + [dict(queued, name="UI build")])), 1)
        self.assertEqual(mac_queue.length({"name": "UI Mac 2 (asked for once more)"}), (38.0, 54.0))

    def test_a_mac_nobody_needed_restarts_nothing(self):
        # A real run whose contrast job got no Mac, under the name of a kept Mac.
        for name, verdict, restarts in (("UI Mac 2", "success", False), ("UI Mac 2 (asked for once more)", "success", False),
                                        ("UI Mac 1 (asked for a fourth time)", "success", False),
                                        ("UI Mac 2", "failure", True), (trn.CONTRAST, "failure", True), (trn.CONTRAST, "success", True)):
            api = trn.Api(trn.A)
            api.job(trn.CONTRAST)["name"] = name
            api.job(requeue_no_runner.VERDICT)["conclusion"] = verdict
            decision = trn.decide(api)
            self.assertEqual(decision.requeue, restarts, (name, verdict, decision.reason))
            if not restarts:
                self.assertIn("the other Mac of this run did everything", decision.reason)

    def test_a_lost_mac_is_restarted_although_the_job_that_sums_up_is_red_too(self):
        """A221 c: "UI results of the Macs" is red when a group has no result. It only reads what the Macs left."""
        for state, restarts in (("failure", True), ("cancelled", True)):
            api = trn.Api(trn.A)
            api.job(trn.CONTRAST)["name"] = "UI Mac 2"
            verdict = api.job(requeue_no_runner.VERDICT)
            verdict["conclusion"] = "failure"
            api.jobs().append(dict(verdict, id=990, name=requeue_no_runner.MAC_RESULTS, conclusion=state))
            for number in (990, 991):
                api.answers[f"check-runs/{number}/annotations"] = api.answers[f"check-runs/{verdict['id']}/annotations"]
            decision = trn.decide(api)
            self.assertEqual(decision.requeue, restarts, decision.reason)
        # Any other red beside it still blocks.
        api.jobs().append(dict(verdict, id=991, name="Core tests (Linux)", conclusion="failure"))
        self.assertFalse(trn.decide(api).requeue)

    def test_the_second_request_counts_as_a_start(self):
        for job, name in mac_keep.MACS.items():
            self.assertEqual(mac_keep.asked_again([{"name": f"UI flow / {name}", "conclusion": "cancelled"}]), job not in mac_keep.FIRST_ASKED)
        self.assertFalse(mac_keep.asked_again([{"name": "UI Mac 1 (asked for once more)", "conclusion": "skipped"},
                                               {"name": "UI Mac 1", "conclusion": "success"}]))


if __name__ == "__main__":
    unittest.main()
