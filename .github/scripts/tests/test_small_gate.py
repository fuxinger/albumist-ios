"""A184 (E30-123, Fuchs 23.12.2026: "Ja"): while only the owner tests, main and his own build need the Linux checks, the UI
build and the UI groups flow-full and undo; everything else runs once a night on main and holds nothing. A build for testers
or the App Store needs everything as before. One switch: "merge_gate" in .github/ui-groups.json.

The two questions of its second check, each with a red and a green case: can a build for testers pass with the small gate, and
does a red, a cancel or a missing Mac in the required part still stop everything?"""
import contextlib
import io
import itertools
import json
import os
import re
import subprocess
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
import changes  # noqa: E402
import conductor  # noqa: E402
import earlier_attempts  # noqa: E402
import owner_gate  # noqa: E402
import testflight_notes  # noqa: E402
import test_owner_gate as tog  # noqa: E402
import test_ui_evidence as tue  # noqa: E402
import test_workflows as tw  # noqa: E402
import ui_evidence  # noqa: E402
import ui_groups  # noqa: E402
from test_ui_groups import FLOW, GROUPS, repo  # noqa: E402

setUpModule, tearDownModule = tog.setUpModule, tog.tearDownModule
SWITCH = ".github__ui-groups.json"


def switched(value="small", marked=("full", "small"), **more):
    """The test tree with "merge_gate": `value` (None: without the key) and the groups `marked` in the small gate."""
    groups = [dict(g, small=True) if g["group"] in marked else dict(g) for g in GROUPS["groups"]]
    groups = [dict(g, **more.get(g["group"], {})) for g in groups]
    return repo(**{SWITCH: json.dumps({**({"merge_gate": value} if value is not None else {}), "groups": groups})})


SMALL, FULL = switched(), switched("full")
CORE = ui_groups.CORE_GROUP
KEYS = {**tue.FPS, **tue.STRESS, CORE: tog.CORE_KEY}
VERIFIER = tue.FakeVerifier({"a" * 40: (tue.APP, KEYS), "b" * 40: (tue.APP, KEYS)})


def run(groups, core=None, run_id=9, **changed):
    """A UI run: `groups` green except those in `changed` (group -> conclusion; "boot": no result), core-macos ending `core`."""
    jobs = []
    for i, group in enumerate(groups):
        end = changed.get(group, "success")
        jobs.append(tue.job(group, end, "failure" if end == "failure" else "success", job_id=run_id * 100 + i))
    if core:
        jobs.append(tue.core_job(core, tests=tog.CORE_KEY, job_id=run_id * 100 + 50,
                                 failed=None if core != "failure" else ui_evidence.CORE_TEST_STEPS[0]))
    return tue.run(run_id, "b" * 40, jobs, event="pull_request")


class SwitchTests(unittest.TestCase):
    def test_the_command_reads_the_switch_alone(self):
        # testflight.yml asks before anything else: a test file that cannot be read must not change its answer.
        class OnlyTheSwitch(ui_groups.DictTree):
            def read(self, path):
                if path != ui_groups.GROUPS_FILE:
                    raise ValueError(f"{path} unreadable")
                return super().read(path)
        for value, marked, says in (("small", ("full", "small"), "full small"), ("full", ("full", "small"), ""), ("small", (), "")):
            with self.subTest(value=value, marked=marked), mock.patch.object(
                    ui_groups, "GitTree", lambda commit: OnlyTheSwitch(switched(value, marked).contents)):
                with contextlib.redirect_stdout(io.StringIO()) as out:
                    self.assertEqual(ui_groups.main(["small-gate"]), 0)
                self.assertEqual(out.getvalue().strip(), says)

    def test_only_the_exact_word_is_the_small_gate(self):
        self.assertTrue(ui_groups.Groups(SMALL).small)
        for value in (None, "", "full", "Small", "small ", True, 1, ["small"], {"small": 1}):
            with self.subTest(value=value):
                self.assertFalse(ui_groups.Groups(switched(value)).small)
        # A gate without a test is none: no group marked, or only one that pull requests leave out.
        self.assertFalse(ui_groups.Groups(switched(marked=())).small)
        self.assertFalse(ui_groups.Groups(switched(marked=("full",), full={"pull_requests": False})).small)
        self.assertFalse(ui_groups.Groups(switched(marked=(), full={"small": "true"})).small)

    def test_the_switch_changes_no_fingerprint(self):
        # So switching back before a build for testers runs only what has no green, and the greens of the night count.
        for tree in (SMALL, FULL, switched(None, ())):
            self.assertEqual(ui_groups.Groups(tree).fingerprints(), tue.FPS)
            self.assertEqual(ui_groups.app_fingerprint(tree), tue.APP)
            self.assertEqual(ui_groups.core_fingerprint(tree), tog.CORE_KEY)

    def test_which_run_has_what(self):
        small, full = ui_groups.Groups(SMALL), ui_groups.Groups(FULL)
        on = lambda groups: [n for n in groups.names() if groups.on_pull_requests(n)]  # noqa: E731
        self.assertEqual((on(small), small.night_names()), (["full", "small"], tue.NAMES))
        self.assertEqual((on(full), full.night_names()), (tue.NAMES, []))
        # core-macos: a pull request's run or the night, never neither; a run by hand always.
        for groups in (small, full):
            self.assertNotEqual(groups.core_here(pr=True), groups.core_here(night=True))
            self.assertTrue(groups.core_here())
        self.assertFalse(small.core_here(pr=True))

    def test_the_real_groups_run_somewhere_every_night(self):
        with open(os.path.join(ROOT, ".github", "ui-groups.json"), encoding="utf-8") as f:
            real = json.load(f)
        self.assertIn(real["merge_gate"], ("small", "full"))
        tree = repo(**{SWITCH: json.dumps(dict(real, merge_gate="small"))})
        groups = ui_groups.Groups.__new__(ui_groups.Groups)
        groups.groups, groups.merge_gate = real["groups"], ui_groups.merge_gate(tree)
        groups.group = lambda name: next(g for g in real["groups"] if g["group"] == name)
        self.assertEqual(groups.small_names(), ["flow-full", "undo"])
        # slow-tests: nightly.yml's speed job runs exactly its tests (test_speed.py).
        self.assertEqual(set(groups.names()) - set(groups.night_names()), {"slow-tests"})


class EvidenceTests(unittest.TestCase):
    """ui.yml's plan and verdict."""
    read, outputs = tue.CommandTests.read, tue.CommandTests.outputs

    def setUp(self):
        tue.CommandTests.setUp(self)
        # No accepted hang (Z395), whatever .github/hang-gate.json lists today.
        self.hang_gate = os.path.join(os.path.dirname(self.output), "hang-gate.json")
        self.accepts()
        patch = mock.patch.object(ui_evidence, "HANG_GATE_FILE", self.hang_gate)
        patch.start()
        self.addCleanup(patch.stop)

    def accepts(self, *hangs):
        with open(self.hang_gate, "w", encoding="utf-8") as f:
            json.dump({"hangs": {"mode": "fail", "known": list(hangs)}, "main_thread_checker": {"mode": "fail", "known": []}}, f)

    def call(self, function, *args, runs=(), tree=SMALL, **kw):
        for path in (self.output, self.summary):
            if os.path.exists(path):
                os.remove(path)
        with contextlib.redirect_stdout(io.StringIO()) as log:
            code = function(*args, call=tue.fake_api(list(runs)), verifier=VERIFIER, tree=tree, now=tue.NOW, **kw)
        return code, log.getvalue()

    def plan(self, choice="auto", **kw):
        code, log = self.call(ui_evidence.plan, choice, **dict({"late": True}, **kw))
        self.assertEqual(code, 0, log)
        out = self.outputs()
        planned = [e["group"] for key in ("matrix", "late_matrix") for e in json.loads(out.get(key) or '{"include": []}')["include"]]
        return sorted(g for g in planned if g != "none"), out.get("core")  # "none": GitHub wants no empty matrix

    def gate(self, runs, **kw):
        return self.call(ui_evidence.gate, 9, runs=runs, **dict({"core": True}, **kw))

    def test_the_plan(self):
        self.assertEqual(self.plan(pr=True), (["full", "small"], "off"))
        self.assertEqual(self.plan("all", pr=True), (["full", "small"], "off"))
        groups, core = self.plan(night=True)
        self.assertEqual(groups, tue.NAMES)
        self.assertNotEqual(core, "off")
        # The choice of a run by hand cannot make the night smaller.
        self.assertEqual(self.plan("small", night=True)[0], tue.NAMES)
        # By hand: everything, whatever the switch says (the release gate reads such a run, ci_gate.py).
        self.assertEqual(self.plan()[0], tue.NAMES)
        self.assertNotEqual(self.plan()[1], "off")
        # The full gate as before: everything in the pull request's run, core-macos not at night.
        groups, core = self.plan(pr=True, tree=FULL)
        self.assertEqual(groups, tue.NAMES)
        self.assertNotEqual(core, "off")
        large = switched("full", device={"pull_requests": False})
        self.assertEqual(self.plan(night=True, tree=large), (["device"], "off"))
        self.assertEqual(self.plan(pr=True, tree=large)[0], ["full", "other", "small"])

    def test_question_2_green_only_with_both_groups_green(self):
        self.assertEqual(self.gate([run(["full", "small"])], pr=True)[0], 0)
        for group in ("full", "small"):
            others = [g for g in ("full", "small") if g != group]
            for state in ("failure", "cancelled", "boot"):
                with self.subTest(group=group, state=state):
                    self.assertEqual(self.gate([run(["full", "small"], **{group: state})], pr=True)[0], 1)
            with self.subTest(group=group, state="no Mac, no job"):
                self.assertEqual(self.gate([run(others)], pr=True)[0], 1)

    def test_a_red_of_the_night_is_named_and_holds_nothing_here(self):
        night = run(["device", "other"], core="failure", run_id=8, other="failure")
        code, log = self.gate([night, run(["full", "small"])], pr=True)
        self.assertEqual(code, 0, log)
        self.assertRegex(log, r"::warning title=UI other red at night::")
        self.assertIn("other (RED)", self.read(self.summary))
        self.assertIn("device (green)", self.read(self.summary))
        # With the full gate the same red stops the pull request, and so it does with any other word in the switch.
        for value in ("full", "", None):
            with self.subTest(value=value):
                self.assertEqual(self.gate([night, run(["full", "small"])], pr=True, tree=switched(value))[0], 1)

    def test_the_night_is_green_only_with_every_result(self):
        green = dict(core="success")
        self.assertEqual(self.gate([run(tue.NAMES, **green)], night=True)[0], 0)
        for group in tue.NAMES:
            for state in ("failure", "cancelled", "boot"):
                with self.subTest(group=group, state=state):
                    self.assertEqual(self.gate([run(tue.NAMES, **green, **{group: state})], night=True)[0], 1)
        for core in ("failure", "cancelled", None):
            with self.subTest(core=core):
                self.assertEqual(self.gate([run(tue.NAMES, core=core)], night=True)[0], 1)

    def test_core_macos_red_in_one_night_stays_red_in_the_next(self):
        # Second check, M1: the same app and tests run again every night by themselves; that must not clear a red one.
        first, second = run([], core="failure", run_id=8), run(tue.NAMES, core="success")
        code, log = self.gate([first, second], night=True)
        self.assertEqual(code, 1, log)
        self.assertIn("core red", self.read(self.output))
        self.assertEqual(self.gate([second], night=True)[0], 0)
        # Other core tests or another app: another key, so the red no longer counts.
        for other in (dict(tests="f" * 12), dict(app="e" * 12)):
            with self.subTest(**other):
                old = tue.run(8, "a" * 40, [tue.core_job("failure", **{**dict(tests=tog.CORE_KEY), **other}, job_id=850,
                                                         failed=ui_evidence.CORE_TEST_STEPS[0])])
                self.assertEqual(self.gate([old, second], night=True)[0], 0)
        # The plan of that night says so and runs it again.
        with contextlib.redirect_stdout(io.StringIO()) as log:
            ui_evidence.plan("auto", late=True, night=True, call=tue.fake_api([first]), verifier=VERIFIER, tree=SMALL, now=tue.NOW)
        self.assertRegex(log.getvalue(), r"UI_PLAN core: runs: red .* it stays red until the app or the test changes")
        # In a pull request with the full gate this run's own job decides, as before.
        self.assertEqual(self.gate([first, second], pr=True, tree=FULL)[0], 0)

    def test_a_night_without_the_simulator_runtime_leaves_no_red(self):
        # E30-215 (second check, M1): Apple's servers do not answer, core-macos ends in "Select pinned Xcode" and no test ran.
        # That night has no result; the next one, all green, decides alone, and a build for testers too.
        def night(*failed):
            job = tue.core_job("failure", tests=tog.CORE_KEY, job_id=850)
            job["steps"].insert(1, {"name": "Select pinned Xcode", "conclusion": "success", "started_at": "2026-11-19T11:00:00Z"})
            for step in job["steps"]:
                if step["name"] in failed:
                    step["conclusion"] = "failure"
            return tue.run(8, "b" * 40, [job], event="pull_request")
        for failed, status in ((("Select pinned Xcode",), 0), (("Select pinned Xcode", "Build and test app"), 1), (("Build and test app",), 1)):
            with self.subTest(failed=failed):
                code, log = self.gate([night(*failed), run(tue.NAMES, core="success")], night=True)
                self.assertEqual(code, status, log)
                code, log = self.gate([night(*failed), run(tue.NAMES)], tree=SMALL, core=False, testers=True)
                self.assertEqual("core" in log and "red for this app and this test code" in log, status == 1, log)
        # It is no green one either: without another result of core-macos the night's verdict stays red.
        self.assertEqual(self.gate([night("Select pinned Xcode"), run(tue.NAMES)], night=True)[0], 1)

    def test_core_macos_red_at_night_is_named_and_stops_a_build_for_testers(self):
        night = run(["device", "other"], core="failure", run_id=8)
        for kw in (dict(pr=True), dict(core=False, only="full small")):  # a pull request, the owner's build
            with self.subTest(**kw):
                code, log = self.gate([night, run(["full", "small"])], **kw)
                self.assertEqual(code, 0, log)
                self.assertRegex(log, r"::warning title=UI core red at night::")
                self.assertIn("core (RED)", self.read(self.summary))
                self.assertIn("core (RED)", self.read(self.output))
        green = run(tue.NAMES)
        for tree in (SMALL, FULL):
            with self.subTest(tree=tree is SMALL):
                code, log = self.gate([night, green], tree=tree, core=False, testers=True)
                self.assertEqual(code, 1, log)
                self.assertIn("core red", self.read(self.output))
                # Without a red nothing more is asked: the app's tests run in CI's Mac job of that build.
                self.assertEqual(self.gate([green], tree=tree, core=False, testers=True)[0], 0)
        # The full gate of a pull request names nothing beside it.
        self.assertNotIn("not checked", self.gate([run(tue.NAMES, core="success")], pr=True, tree=FULL)[1])

    def test_a_changed_test_of_a_night_group_is_built(self):
        # Second check, M2: no group of the small gate runs for it, so only the build shows that it does not compile.
        changed = {path: text for path, text in SMALL.contents.items()}
        path = next(p for p in sorted(changed) if p.startswith(ui_groups.UI_DIR))
        changed[path] += "\n// changed\n"
        base = ui_groups.DictTree(changed)
        greens = [run(["full", "small"])]

        def built(tree=SMALL, runs=greens, **kw):
            code, log = self.call(ui_evidence.plan, "auto", runs=runs, tree=tree, **dict(dict(late=True, pr=True, base=base), **kw))
            self.assertEqual(code, 0, log)
            return self.outputs().get("count"), self.outputs().get("build_only")
        self.assertEqual(built(), ("0", "true"))
        self.assertEqual(built(base=SMALL), ("0", None))  # no test changed
        self.assertEqual(built(runs=()), ("2", None))  # its groups run, and with them the build
        self.assertEqual(built(tree=FULL, runs=[run(tue.NAMES, core="success")]), ("0", None))  # a changed test always runs there

        class Unreadable:
            def files(self):
                raise ValueError("no commit")
        self.assertEqual(built(base=Unreadable()), ("0", "true"))

    def test_the_app_tests_are_compiled_before_main(self):
        """BEFUNDE Z507 (23.12.2026): two lines of App/AlbumistTests that did not compile reached main, since the small
        gate runs these tests only at night. Now the UI build compiles them whenever they, the app or ui.yml changed."""
        greens = [run(["full", "small"])]
        swift, app, script = "App/AlbumistTests/AlikeTests.swift", "App/Albumist/Alike.swift", ".github/scripts/other.py"

        def plan(*changed, tree=SMALL, runs=(), base=None, **kw):
            before = dict(tree.contents)
            for path in changed:
                before[path] = before.get(path, "") + "\n// before\n"
            code, log = self.call(ui_evidence.plan, "auto", runs=runs, tree=tree,
                                  **dict(dict(late=True, pr=True, base=base or ui_groups.DictTree(before)), **kw))
            self.assertEqual(code, 0, log)
            out = self.outputs()
            return out.get("count"), out.get("build_only"), out.get("app_tests")
        for path in (swift, app, ui_evidence.UI_WORKFLOW):
            with self.subTest(changed=path):
                self.assertEqual(plan(path), ("2", None, "true"))
        self.assertEqual(plan(), ("2", None, None))
        self.assertEqual(plan("docs/A.md", script, "Tests/AlbumistCoreTests/ATests.swift"), ("2", None, None))
        # Every group is green for this app already: a changed test still gets its build, a changed app alone does not, or each
        # note added after the full run would cost another Mac. Its green run compiled the tests; one that main brought in
        # since shows only at night (docs/TESTFLIGHT.md).
        self.assertEqual(plan(swift, runs=greens), ("0", "true", "true"))
        self.assertEqual(plan(app, runs=greens), ("0", None, None))
        # The full gate, the night and a run by hand build and run them in core-macos.
        self.assertIsNone(plan(swift, tree=FULL)[2])
        self.assertIsNone(plan(swift, pr=False)[2])

        class Unreadable:
            def files(self):
                raise ValueError("no commit")
        self.assertEqual(plan(base=Unreadable())[2], "true")

    def test_an_accepted_hang_stops_only_a_build_for_testers(self):
        """Z395: every group is green, one because .github/hang-gate.json accepts a hang. Red for testers and the App Store,
        named in the log and the summary; the owner's build and a pull request are not held up."""
        everything = run(tue.NAMES)
        self.accepts({"stack": "MainTabs.init", "up_to_ms": 15000, "why": "Z395, first build of the home screen"})
        code, log = self.gate([everything], core=False, testers=True)
        self.assertEqual(code, 1, log)
        self.assertRegex(log, r"::error title=UI hangs accepted before a build for testers::\.github/hang-gate\.json .*Z395, first build")
        self.assertIn("Accepted hangs (.github/hang-gate.json)", self.read(self.summary))
        self.assertIn("**Not green**", self.read(self.summary))
        self.assertEqual(self.gate([everything], core=False)[0], 0)
        self.assertEqual(self.gate([everything], pr=True)[0], 0)
        self.accepts({"stack": "MainTabs.init", "up_to_ms": 15000, "why": "Z395", "testers_ok": "Fuchs 2.1.2027: „Ja, so an die Tester“"})
        self.assertEqual(self.gate([everything], core=False, testers=True)[0], 0)
        # An entry of .github/ui-report-only.json alone stops it too (K6).
        listed = [{"test": "DeviceUITests/test01_Hot", "finding": "Z1", "since": "2026-11-20"}]
        with mock.patch.object(ui_evidence, "report_only_entries", return_value=listed):
            code, log = self.gate([everything], core=False, testers=True)
        self.assertEqual(code, 1, log)
        self.assertIn("::error title=UI report only before a build for testers::", log)

    def test_question_1_the_testers_gate_does_not_know_the_switch(self):
        everything = run(tue.NAMES)
        for tree in (SMALL, FULL):
            self.assertEqual(self.gate([everything], tree=tree, core=False, testers=True)[0], 0)
            for group in tue.NAMES:
                for changed in ({group: "failure"}, {group: "cancelled"}, {group: "boot"}):
                    with self.subTest(tree=tree is SMALL, **changed):
                        self.assertEqual(self.gate([run(tue.NAMES, **changed)], tree=tree, core=False, testers=True)[0], 1)
            self.assertEqual(self.gate([run(["full", "small"])], tree=tree, core=False, testers=True)[0], 1)
            # Nor without a green stress pass.
            self.assertEqual(self.gate([everything], tree=tree, core=False, testers=True, stress="10000-15")[0], 1)
        # And the night's or a pull request's verdict cannot be asked for in its name.
        for extra in (["--night"], ["--pr"], ["--groups", "full"]):
            with contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(ui_evidence.main(["gate", "--testers", *extra]), 1, extra)


@unittest.skipIf(yaml is None, tog.NO_YAML)
class TestFlightTests(unittest.TestCase):
    """testflight.yml evaluated from its own expressions and shell lines, with every gate and both positions of the switch."""

    GATES = ("big", "small", "fast", "owner")
    TESTS = ("tests", "ui", "ui-fast", "stress", "tsan", "release-smoke")

    def outputs(self, gate, groups, code=0):
        """The outputs of the job check; `groups`: what ui_groups.py small-gate prints, `code` its exit code."""
        with tempfile.TemporaryDirectory() as folder:
            output = os.path.join(folder, "out")
            open(output, "w").close()
            step = next(s for s in tog.FLOW["jobs"]["check"]["steps"] if s.get("name") == "Choose the gate")
            ctx = {"inputs": {"gate": gate, "ui_groups": "", "owner_word": tog.W20}, "steps": {},
                   "github": {"ref": "refs/heads/main", "run_number": 58}, "vars": {}}
            env = {key: tog.render(text, ctx) for key, text in (step.get("env") or {}).items()}
            env.update(PATH=os.environ["PATH"], GITHUB_OUTPUT=output, GITHUB_STEP_SUMMARY=os.path.join(folder, "summary"))
            stub = f'python3() {{ [ "$*" = ".github/scripts/ui_groups.py small-gate" ] || exit 9; echo "{groups}"; return {code}; }}\n'
            subprocess.run(tog.BASH + [stub + step["run"]], cwd=ROOT, env=env, check=True, capture_output=True)
            ctx["steps"][step["id"]] = {"outputs": tog.outputs_of(output)}
        named = {key: tog.render(text, ctx) for key, text in tog.FLOW["jobs"]["check"]["outputs"].items()}
        return dict(named, ready="true")

    def simulate(self, outputs, **ended):
        """Every job's result: `ended` (job -> result) for those that run, else success; the conditions decide. The upload here is
        the Mac's (A221 c: the input way "mac"); test_upload_mac.py has the Linux way."""
        needs = {"check": {"result": "success", "outputs": outputs}, "release-linux": {"result": "skipped", "outputs": {}}}
        for job in (*self.TESTS, "ui-gate", "release"):
            spec = tog.FLOW["jobs"][job]
            rule = str(spec.get("if", ""))
            starts = not rule or tog.holds(rule, {"needs": needs})
            if "!cancelled()" not in rule and "always()" not in rule:
                starts = starts and all(needs[n]["result"] == "success" for n in tog.needs_of(spec))
            needs[job] = {"result": ended.get(job.replace("-", "_"), "success") if starts else "skipped"}
        return {job: need["result"] for job, need in needs.items() if job != "release-linux"}

    def mac_job(self, outputs):
        """Whether CI's Mac job runs in this TestFlight run (testflight.yml hands `mac`, ci.yml decides)."""
        mac = tw.gh_expr(tog.EXPR.fullmatch(str(tog.FLOW["jobs"]["tests"]["with"]["mac"]).strip()).group(1).strip(),
                         {"needs": {"check": {"outputs": outputs}}})
        self.assertIsInstance(mac, bool)
        ci = yaml.safe_load(tw.read(os.path.join(ROOT, ".github", "workflows", "ci.yml")))
        inputs = {"release": True, "mac": mac}
        return tog.holds(ci["jobs"]["ios-release"]["if"], {"inputs": inputs, "needs": {"lint": {"result": "success"}}})

    def test_question_1_only_the_owners_builds_are_light(self):
        for gate, groups in itertools.product(self.GATES, ("flow-full undo", "")):
            with self.subTest(gate=gate, groups=groups):
                out = self.outputs(gate, groups)
                light = bool(groups) and gate in ("small", "owner")
                self.assertEqual(out["light"], "true" if light else "")
                self.assertEqual(self.mac_job(out), not light)
                ran = {job for job, result in self.simulate(out).items() if result != "skipped"}
                self.assertIn("release", ran)
                if gate == "big":
                    self.assertEqual(ran, {"check", "tests", "ui", "stress", "tsan", "release-smoke", "ui-gate", "release"})
                    self.assertEqual((out["ui_groups"], out["gate_groups"]), ("auto", ""))
                if gate == "small":
                    self.assertEqual({"stress", "release-smoke"} <= ran, not light)
                    self.assertEqual(out["gate_groups"], groups or "flow-full undo contrast")
                    self.assertEqual(out["ui_groups"], "auto " + out["gate_groups"])
        # The groups cannot be read: the full gate, and it is said.
        self.assertEqual(self.outputs("small", "", code=1)["light"], "")

    def test_question_1_a_tester_build_needs_every_job_whatever_the_switch_says(self):
        for groups in ("flow-full undo", ""):
            out = self.outputs("big", groups)
            self.assertEqual(self.simulate(out)["release"], "success")
            for job in (*self.TESTS, "ui-gate"):
                if job == "ui-fast":
                    continue
                for result in ("failure", "cancelled", "skipped"):
                    if (job, result) == ("ui", "failure"):
                        continue  # judged by the UI gate, which runs then (Build53GateTests)
                    with self.subTest(groups=groups, job=job, result=result):
                        self.assertNotEqual(self.simulate(out, **{job.replace("-", "_"): result})["release"], "success")
        # Its gate asks for all groups and the stress pass; a build that is not big can reach internal testers only.
        # Also when a mistake handed it the small gate's groups.
        lines = self.gate_lines("big", "true")
        self.assertIn("|gate|--stress|10000-15|--testers|", lines)
        self.assertNotIn("--groups", lines)

    def test_question_2_the_owners_light_build(self):
        out = self.outputs("small", "flow-full undo")
        green = self.simulate(out)
        self.assertEqual({job: green[job] for job in ("tests", "ui", "stress", "tsan", "release-smoke", "ui-gate", "release")},
                         {"tests": "success", "ui": "success", "stress": "skipped", "tsan": "skipped",
                          "release-smoke": "skipped", "ui-gate": "success", "release": "success"})
        for job in ("tests", "ui", "ui-gate"):
            for result in ("failure", "cancelled", "skipped"):
                if (job, result) == ("ui", "failure"):
                    continue
                with self.subTest(job=job, result=result):
                    self.assertNotEqual(self.simulate(out, **{job.replace("-", "_"): result})["release"], "success")
        # A stress pass, Release smoke test or (A189) Thread Sanitizer that is skipped counts only in a light build; red or
        # cancelled never.
        for job, field in (("stress", "ui-gate"), ("stress", "release"), ("release-smoke", "release"), ("tsan", "release")):
            rule = tog.FLOW["jobs"][field]["if"]
            for light, result in itertools.product(("true", "", "false"), ("success", "failure", "cancelled", "skipped")):
                with self.subTest(job=job, asks=field, light=light, result=result):
                    needs = {j: {"result": "success"} for j in (*self.TESTS, "ui-gate")}
                    needs.update({"ui-fast": {"result": "skipped"}, job: {"result": result}, "release-linux": {"result": "skipped"},
                                  "check": {"result": "success", "outputs": dict(out, light=light)}})
                    self.assertEqual(tog.holds(rule, {"needs": needs}),
                                     result == "success" or (result == "skipped" and light == "true"))

    def test_the_core_tests_are_left_out_only_when_they_were_green_before(self):
        # A189 (E30-125): only the owner's light build, and only with the run the job check named; and the small gate alone asks.
        handed = tog.EXPR.fullmatch(str(tog.FLOW["jobs"]["tests"]["with"]["core"]).strip()).group(1).strip()
        for gate, groups, found in itertools.product(self.GATES, ("flow-full undo", ""), ("", "51244936801")):
            with self.subTest(gate=gate, groups=groups, found=found):
                out = dict(self.outputs(gate, groups), core_green=found)
                core = tw.gh_expr(handed, {"needs": {"check": {"outputs": out}}})
                self.assertIs(core, not (out["light"] == "true" and found != ""))
                step = tog.step_of("check", "Core tests of this app before")
                self.assertEqual(tog.holds(step["if"], {"steps": {"gate": {"outputs": out}}}), gate == "small" and bool(groups))
        step = tog.step_of("check", "Core tests of this app before")
        self.assertEqual((step["id"], step["run"], step["continue-on-error"]),
                         ("core", "python3 .github/scripts/owner_gate.py linux", True))
        self.assertEqual(tog.FLOW["jobs"]["check"]["outputs"]["core_green"], "${{ steps.core.outputs.core_green }}")
        # Inside the job's own limit, with room for the steps before it.
        self.assertLessEqual(step["timeout-minutes"] + 5, tog.FLOW["jobs"]["check"]["timeout-minutes"])

    def test_the_night_runs_what_his_build_leaves_out(self):
        nightly = yaml.safe_load(tw.read(os.path.join(ROOT, ".github", "workflows", "nightly.yml")))["jobs"]
        self.assertEqual((nightly["tsan"]["uses"], nightly["tsan"]["if"]),
                         ("./.github/workflows/sanitize.yml", "${{ !inputs.only_speed && !inputs.only_core }}"))
        self.assertIn("core-linux", nightly)

    def gate_lines(self, gate, light):
        """What both gate steps ask (the same words in the job ui-gate and right before the upload)."""
        asked = set()
        for job, name in (("ui-gate", "UI groups green for this app and test code"),
                          ("release", "UI gate again right before the upload")):
            env = {"PATH": os.environ["PATH"], "GATE": gate, "GATE_GROUPS": "flow-full undo", "LIGHT": light,
                   "UI_RESULT": "success", "UI_FAST_RESULT": "skipped"}
            stub = "python3() { printf '|%s' \"$@\"; echo '|'; }\n"
            asked.add(subprocess.run(tog.BASH + [stub + tog.step_of(job, name)["run"]], env=env, capture_output=True, text=True,
                                     check=True).stdout.strip())
        self.assertEqual(len(asked), 1)
        return asked.pop()

    def test_the_gate_steps_ask_for_the_stress_pass_unless_light(self):
        self.assertIn("|--groups|flow-full undo|", self.gate_lines("small", "true"))
        self.assertNotIn("--stress", self.gate_lines("small", "true"))
        self.assertIn("|--stress|10000-15|", self.gate_lines("small", ""))

    def test_the_tag_and_the_notes_say_it(self):
        for gate in ("small", "owner"):
            self.assertIn("A184", self.tag(gate, "true"))
            self.assertNotIn("stress pass green", self.tag(gate, "true"))
            self.assertIn("stress pass", self.tag(gate, ""))
        # daily_build.py still knows an owner build by its words.
        self.assertIn("owner build (internal only, on the owner's word", self.tag("owner", "true"))
        notes = os.path.join(ROOT, "docs", "TESTFLIGHT_NOTES.md")
        full, light = (testflight_notes.render(notes, "58", "a" * 40, "owner", "", light) for light in (False, True))
        self.assertIn(testflight_notes.OWNER_GATE_LIGHT, light)
        self.assertNotIn(testflight_notes.OWNER_GATE_LIGHT, full)
        self.assertEqual(testflight_notes.render(notes, "58", "a" * 40, "big", "", True),
                         testflight_notes.render(notes, "58", "a" * 40, "big", "", False))

    def tag(self, gate, light):
        return tog.tag_message(gate, tog.W20, light=light)

    def test_the_nightly_run_has_the_release_smoke_test(self):
        # Word for word the steps of testflight.yml's job, which a light build leaves out.
        nightly = yaml.safe_load(tw.read(os.path.join(ROOT, ".github", "workflows", "nightly.yml")))["jobs"]["release-smoke"]
        flight = tog.FLOW["jobs"]["release-smoke"]
        for field in ("steps", "name", "runs-on", "timeout-minutes"):
            self.assertEqual(nightly[field], flight[field], field)
        self.assertEqual(nightly["if"], "${{ !inputs.only_tsan && !inputs.only_speed && !inputs.only_core }}")  # so in the conductor's run
        self.assertNotIn("continue-on-error", nightly)


@unittest.skipIf(yaml is None, tog.NO_YAML)
class UiWorkflowTests(unittest.TestCase):
    """ui.yml: the build without a group; core-macos starts where the plan does not say off, and the verdict takes a skip only then."""

    def setUp(self):
        self.text = tw.read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))
        self.jobs = yaml.safe_load(self.text)["jobs"]

    def test_the_job(self):
        rule = self.jobs["core-macos"]["if"]
        ready, night = tw.pr_context(), dict(tw.dispatch_context("refs/heads/main"), inputs={"night": True, "quick": True})
        for ctx, core in itertools.product((ready, night), ("run", "", "off", "reuse")):
            needs = {"plan": {"result": "success", "outputs": {"docs_only": "false", "core": core}}}
            self.assertEqual(tog.holds(rule, dict(ctx, needs=needs)), core in ("run", ""), core)

    def test_the_build_step_compiles_the_app_tests(self):
        """The step itself with a made-up xcodebuild: which schemes it builds, and that every red leaves the step red."""
        fake = """#!/bin/bash
        echo "$*" | grep -oE -- "-scheme [A-Za-z]+" >> "$CALLS"
        mkdir -p ../build/dd/Build/Products && touch ../build/dd/Build/Products/App.xctestrun
        case "$*" in *"-scheme $BREAKS "*) echo "x.swift:1:1: error: no such type"; exit 65;; esac
        """.replace("        ", "")
        for job, breaks, asked in itertools.product(("build", "mac-1"), ("", "AlbumistUI", "Albumist"), ("true", "")):
            step = next(s for s in self.jobs[job]["steps"] if s.get("name") == "Build for testing")
            self.assertEqual(step["env"], {"APP_TESTS": "${{ needs.plan.outputs.app_tests }}"})
            with self.subTest(job=job, breaks=breaks, asked=asked), tempfile.TemporaryDirectory() as folder:
                for name, text in (("xcodebuild", fake), ("xcodegen", "#!/bin/bash\n")):
                    path = os.path.join(folder, "bin", name)
                    os.makedirs(os.path.dirname(path), exist_ok=True)
                    with open(path, "w", encoding="utf-8") as out:
                        out.write(text)
                    os.chmod(path, 0o755)
                work = os.path.join(folder, "work")
                os.makedirs(os.path.join(work, "App"))
                calls = os.path.join(folder, "calls")
                env = {"PATH": os.path.join(folder, "bin") + ":" + os.environ["PATH"], "GITHUB_WORKSPACE": work,
                       "APP_TESTS": asked, "BREAKS": breaks, "CALLS": calls}
                done = subprocess.run(tog.BASH + [step["run"]], env=env, capture_output=True, text=True, cwd=work)
                with open(calls, encoding="utf-8") as text:
                    built = text.read().replace("-scheme ", "").split()
                red = breaks == "AlbumistUI" or (breaks == "Albumist" and asked == "true")
                self.assertEqual(done.returncode != 0, red, done.stdout + done.stderr)
                self.assertEqual(built, ["AlbumistUI"] + (["Albumist"] if asked and breaks != "AlbumistUI" else []))
                self.assertEqual("no such type" in done.stdout, red)
                if not red:
                    self.assertTrue(os.path.exists(os.path.join(work, "ui-products.tgz")))
                    self.assertEqual(os.path.exists(os.path.join(work, "build/dd")), job == "build")

    def test_the_build_without_a_group(self):
        rule = self.jobs["build"]["if"]
        for count, only, docs in itertools.product(("0", "2"), ("true", ""), ("true", "false")):
            needs = {"plan": {"result": "success", "outputs": {"docs_only": docs, "count": count, "build_only": only}}}
            with self.subTest(count=count, build_only=only, docs_only=docs):
                self.assertEqual(tog.holds(rule, dict(tw.pr_context(), needs=needs)),
                                 docs == "false" and (count != "0" or only == "true"))
        self.assertIn("build", self.jobs["verdict"]["needs"])
        step = next(s for s in self.jobs["verdict"]["steps"] if s.get("id") == "build_only")
        self.assertEqual(step["if"], "${{ needs.plan.outputs.build_only == 'true' }}")
        for result in ("success", "failure", "cancelled", "skipped", ""):
            env = {"PATH": os.environ["PATH"], "BUILD": result}
            code = subprocess.run(tog.BASH + [step["run"]], env=env, capture_output=True, cwd=ROOT).returncode
            with self.subTest(result=result):
                self.assertEqual(code == 0, result == "success")

    def test_the_verdict_takes_a_skipped_core_macos_only_when_the_plan_says_off(self):
        step = next(s for s in self.jobs["verdict"]["steps"] if s.get("name") == "macOS core tests with hard time limits")
        for result, core in itertools.product(("success", "failure", "cancelled", "skipped"), ("off", "reuse", "run", "")):
            env = {"PATH": os.environ["PATH"], "CORE_MACOS": result, "CORE_PLAN": core, "ATTEMPT": "1"}
            code = subprocess.run(tog.BASH + [step["run"]], env=env, capture_output=True, cwd=ROOT).returncode
            with self.subTest(result=result, plan=core):
                self.assertEqual(code == 0, result == "success" or (result == "skipped" and core in ("off", "reuse")))
        # The gate step after it reads the switch itself (EvidenceTests), at night over all groups.
        gate = next(s for s in self.jobs["verdict"]["steps"] if s.get("name") == "UI groups green for this app and test code")
        self.assertIn("${UI_NIGHT:+--night} ${UI_LATE:+--core}", gate["run"])


class MainAndNightTests(unittest.TestCase):
    def test_no_mac_job_on_main_while_the_small_gate_holds(self):
        # The real switch and the full one, in a repository of their own.
        for value, small in (("small", True), ("full", False), (None, False)):
            with self.subTest(value=value), tempfile.TemporaryDirectory() as folder:
                groups = {"groups": [{"group": "one", "title": "t", "device": "pro", "only": "", "skip": "", "small": True}],
                          **({"merge_gate": value} if value else {})}
                git = lambda *args: subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@t", *args], cwd=folder,  # noqa: E731
                                                   check=True, capture_output=True, text=True).stdout.strip()
                git("init", "-q")
                for path, text in ((".github/ui-groups.json", json.dumps(groups)),
                                   ("App/AlbumistUITests/FlowUITests.swift", FLOW)):
                    os.makedirs(os.path.dirname(os.path.join(folder, path)), exist_ok=True)
                    with open(os.path.join(folder, path), "w", encoding="utf-8") as f:
                        f.write(text)
                git("add", "-A")
                git("commit", "-qm", "x")
                before = os.getcwd()
                os.chdir(folder)
                try:
                    with contextlib.redirect_stdout(io.StringIO()) as log:
                        self.assertEqual(changes.small_gate(git("rev-parse", "HEAD")), small, log.getvalue())
                        self.assertFalse(changes.small_gate("f" * 40))  # not readable: the job runs
                finally:
                    os.chdir(before)

    def test_a_light_build_holds_back_no_stress_pass_of_the_night(self):
        # The conductor lets the night's pass wait for one that a TestFlight run plans; a light build has none.
        self.assertIn("\n  stress:\n", tog.TEXT)
        self.assertIn(f"name: {conductor.TWIN_CALLER}\n", tog.TEXT.split("\n  stress:\n", 1)[1].split("\n    uses:", 1)[0])


LOAD = "Load test (20,000 and 100,000 photos, time and memory limits)"  # ci.yml, job core-linux


class Prefetching(tue.FakeVerifier):
    """The made-up commits for owner_gate.py linux, which fetches them together first (ui_evidence.Verifier.prefetch)."""

    def prefetch(self, shas):
        return len([sha for sha in shas if sha])

    def with_these_sources(self, shas):
        return set(shas)


class OwnerGateTests(tog.FilesTestCase):
    """owner_gate.py (his build at once, on his word) with the small gate."""

    def setUp(self):
        super().setUp()
        own = mock.patch.dict(os.environ, {"GITHUB_REPOSITORY": "owner/repo"})  # on GitHub it is the real one
        own.start()
        self.addCleanup(own.stop)

    def gate(self, runs, tree=SMALL, accepts="", must="full", light=True, same=lambda sha: sha == tog.THIS):
        self.fresh()
        with contextlib.redirect_stdout(io.StringIO()) as log:
            code = owner_gate.gate(None, accepts, must=must, stress="10000-15", call=tue.fake_api(runs),
                                   verifier=Prefetching(tog.VERIFIER.commits), tree=tree, now=tue.NOW, light=light, same=same)
        return code, log.getvalue()

    LIGHT_RUN = {tog.MAC_CI: "skipped", "Release build smoke test (UI)": "skipped"}

    def test_an_unsettled_mac_blocks_the_direct_upload(self):
        _, passed = self.full_run(run_id=7)
        runs = [tog.tf_run(run_id=6, changed=self.LIGHT_RUN), tue.run(7, tog.THIS, passed, event="pull_request")]
        # The failure-only upload has finished, but the Mac still tests the second group.
        upload = {"name": "Upload results (1)", "status": "completed", "conclusion": "skipped"}
        mac = {"id": 800, "name": "UI Mac 1", "run_attempt": 1, "status": "in_progress", "conclusion": None, "steps": [
            {"name": "Run UI tests (1)", "status": "completed", "conclusion": "success"}, upload,
            {"name": "Run UI tests (2)", "status": "in_progress", "conclusion": None}]}
        other, jobs = tue.run(8, tog.SAME_APP, [mac], event="pull_request")
        other["status"] = "in_progress"
        runs.append((other, jobs))
        self.assertEqual(self.gate(runs)[0], 0)
        upload["conclusion"] = "success"
        code, log = self.gate(runs)
        self.assertEqual(code, 1, log)
        self.assertIn("::error title=UI red not settled::run 8", log)
        self.assertIn("NOT green", self.read(self.summary))
        self.assertIn("UI red not settled: run 8", self.read(self.summary))
        self.assertIn("UI red not settled: run 8", self.outputs()["text"])
        ci = tog.tf_run(run_id=6, changed=dict(self.LIGHT_RUN, **{"Tests / App rules and strings": "failure"}))
        code, log = self.gate([ci] + runs[1:], accepts="ci")
        self.assertEqual(self.outputs()["accepted"], "ci")
        self.assertEqual(code, 1, log)
        self.assertIn("::error title=UI red not settled::run 8", log)
        # Once the named groups have finished, their own results decide.
        other["status"] = mac["status"] = mac["steps"][-1]["status"] = "completed"
        mac["conclusion"] = mac["steps"][-1]["conclusion"] = "success"
        for state, expected in (("failure", 1), ("success", 0)):
            jobs[1:] = [dict(tue.job("full", state, state, job_id=801), status="completed"),
                        dict(tue.job("small", job_id=802), status="completed")]
            code, log = self.gate(runs)
            self.assertEqual(code, expected, log)
            self.assertNotIn("UI red not settled", log)
            self.assertEqual("::error title=UI full::red" in log, state == "failure")

    def test_a_lost_mac_holds_the_groups_the_build_asks_for(self):
        with open(os.path.join(os.path.dirname(__file__), "fixtures", "lost_mac", "52896811600.json"), encoding="utf-8") as f:
            mac, collect = json.load(f)
        # The light gate asks for full and small; without it every group's red holds the build, also one not named in `must`.
        for shared, light, held in (("full", True, True), ("device", True, False), ("full", False, True), ("device", False, True)):
            with self.subTest(shared=shared, light=light):
                keys = {g: tue.FPS[g] if g == shared else f"{n}" * 64 for n, g in enumerate(tue.NAMES)}
                runs = [tog.ui_run(), tog.stress_run(), tog.tf_run(), tue.run(8, "e" * 40, [mac, collect], event="pull_request")]
                with mock.patch.dict(tog.VERIFIER.commits, {"e" * 40: (tue.APP, keys)}):
                    code, log = self.gate(runs, light=light)
                self.assertEqual("UI red not settled" in log, held, log)
                if held:
                    self.assertEqual(code, 1, log)

    def test_the_small_gates_groups_and_the_linux_checks_are_enough(self):
        runs = [tog.ui_run(groups=("full", "small"), core=None), tog.tf_run(changed=self.LIGHT_RUN)]
        code, log = self.gate(runs)
        self.assertEqual(code, 0, log)
        self.assertEqual(self.gate(runs, tree=FULL)[0], 1)  # with the full gate not
        # Nor in a run whose job check did not find the switch: its tag and notes would say "full".
        self.assertEqual(self.gate(runs, light=False)[0], 1)
        # A red of the night is named and holds nothing.
        night = tue.run(7, tog.THIS, [tue.job("device", "failure", "failure", job_id=701),
                                      tue.core_job("failure", tests=tog.CORE_KEY, job_id=702, failed=ui_evidence.CORE_TEST_STEPS[0])])
        code, log = self.gate(runs + [night, tog.stress_run(6, "failure")])
        self.assertEqual(code, 0, log)
        for word in ("device red at night", "core-macos red at night", "stress-10000-15 red at night"):
            self.assertIn(word, log)
        # So does CI's Mac job or the Release smoke test, red in an earlier run of the big gate.
        big = tog.tf_run(run_id=2, changed={tog.MAC_CI: "failure", "Release build smoke test (UI)": "failure"})
        code, log = self.gate(runs + [big])
        self.assertEqual(code, 0, log)
        for word in ("title=Tests red::", "title=Release build smoke test (UI) red::"):
            self.assertIn(word, log)
        # And, since A189, the Thread Sanitizer: red, stopped by its watchdog or never run.
        for state in ("failure", "cancelled", "skipped"):
            code, log = self.gate([runs[0], tog.tf_run(changed=dict(self.LIGHT_RUN, **{part: state for part in tog.TSAN_PARTS}))])
            self.assertEqual(code, 0, log)
            self.assertEqual("title=Thread Sanitizer red::" in log, state != "skipped", log)
        self.assertNotIn("title=Tests red::", self.gate(runs)[1])

    def test_what_is_required_still_stops_it(self):
        ui, flight = tog.ui_run(groups=("full", "small"), core=None), tog.tf_run(changed=self.LIGHT_RUN)
        for name, runs in {
                "no undo group": [tog.ui_run(groups=("full",), core=None), flight],
                "undo red": [tue.run(1, tog.THIS, [tue.job("full", job_id=11), tue.job("small", "failure", "failure", job_id=12),
                                                   tog.linux_job()]), flight],
                "undo without a Mac": [tue.run(1, tog.THIS, [tue.job("full", job_id=11), tue.job("small", "boot", job_id=12),
                                                             tog.linux_job()]), flight],
                "no TestFlight run": [ui],
                "Linux core tests red": [ui, tog.tf_run(changed=dict(self.LIGHT_RUN, **{"Tests / Core tests (Linux)": "failure"}))],
                "rules red": [ui, tog.tf_run(changed=dict(self.LIGHT_RUN, **{"Tests / App rules and strings": "failure"}))],
                "rules left out": [ui, tog.tf_run(changed=dict(self.LIGHT_RUN, **{"Tests / App rules and strings": "skipped"}))],
                "Linux core tests left out": [ui, tog.tf_run(changed=dict(self.LIGHT_RUN, **{"Tests / Core tests (Linux)": "skipped"}))],
                "Linux core tests of ui.yml red": [tog.ui_run(groups=("full", "small"), core=None, linux="failure"), flight]}.items():
            with self.subTest(name):
                self.assertEqual(self.gate(runs)[0], 1)

    LEFT_OUT = dict(LIGHT_RUN, **{"Tests / Core tests (Linux)": "skipped"})

    @staticmethod
    def full_run(run_id=1, linux="success", verdict="UI verdict (full)", sha=tog.THIS, docs_only="skipped", ended="success", **kw):
        """A UI run with both groups of the small gate, "Core tests (Linux)" ending `linux` and its verdict's job, which
        `ended` so and its step "Documentation only (no Mac job)" `docs_only`."""
        made, jobs = tog.ui_run(run_id, groups=("full", "small"), core=None, linux=linux, sha=sha)
        steps = [{"name": "UI groups", "conclusion": "success"}]
        steps += [{"name": owner_gate.SOFT_STEP, "conclusion": docs_only}] if docs_only else []
        jobs = jobs + ([dict(tog.linux_job(job_id=run_id * 100 + 70), name=verdict, steps=steps, conclusion=ended)] if verdict else [])
        return dict(made, html_url=f"https://example/run/{run_id}", **kw), jobs

    def test_the_core_tests_of_ci_on_main_stand_for_those_of_a_testflight_run(self):
        # A189: a build that left them out can be followed by an owner build of the same app.
        left_out = tog.tf_run(changed=self.LEFT_OUT)
        self.assertEqual(self.gate([self.full_run(), left_out, self.main_ci()])[0], 0)
        # Only their green with the load test on exactly this code: not a UI run's (no load test), none of another state of the
        # files, none that still runs or was stopped.
        for name, runs, same in (("only a UI run", [], True), ("other files", [self.main_ci()], False),
                                 ("running", [self.main_ci(linux=None)], True), ("stopped", [self.main_ci(linux="cancelled")], True)):
            with self.subTest(name):
                self.assertEqual(self.gate([self.full_run(), left_out] + runs, same=lambda sha: same)[0], 1)  # noqa: B023
        # A red of CI on main is one of this app, its load test included; only the owner's word passes it.
        code, log = self.gate([self.full_run(), left_out, self.main_ci(9), self.main_ci(8, "failure", failed=LOAD)])
        self.assertEqual(code, 1, log)
        self.assertIn("red in a UI run of this app or in CI on main: Core tests (Linux): failure in Load test", log)
        self.assertEqual(self.gate([self.full_run(), left_out, self.main_ci(9), self.main_ci(8, "failure")], accepts="core-linux")[0], 0)
        # So is one of a TestFlight run, whatever CI on main says.
        red = tog.tf_run(run_id=4, changed=dict(self.LIGHT_RUN, **{"Tests / Core tests (Linux)": "failure"}))
        self.assertEqual(self.gate([self.full_run(), left_out, self.main_ci(), red])[0], 1)
        # The big gate's owner build needs them in a TestFlight run as before, and reads no CI on main.
        self.assertEqual(self.gate([self.full_run(), left_out, self.main_ci()], tree=FULL)[0], 1)

    @staticmethod
    def main_ci(run_id=8, linux="success", sha=tog.THIS, failed="Build and test", **kw):
        """A run of CI (ci.yml) for a push to main; linux=None: its core tests still run; "cancelled": a newer push stopped
        them (GitHub's own answer)."""
        job = tog.linux_job("success" if failed == LOAD or linux is None else linux, failed, job_id=run_id * 100)
        job["steps"].insert(4, {"name": LOAD, "conclusion": linux if failed == LOAD else "success"})
        job.update(conclusion=linux, status="completed" if linux else "in_progress")
        job = dict(tog.NEWER_PUSH) if linux == "cancelled" else job
        made, jobs = tue.run(run_id, sha, [job], event="push", workflow="ci.yml")
        return dict(made, **{"head_branch": "main", "html_url": f"https://example/run/{run_id}",
                             "status": "completed" if linux else "in_progress", **kw}), jobs

    def before(self, runs, last=False, same=lambda sha: sha in (tog.THIS, tog.SAME_APP), sleep=None, **api):
        """owner_gate.py linux over `runs`: its exit code, what it hands on and its log."""
        self.fresh()
        with tempfile.TemporaryDirectory() as folder:
            output = os.path.join(folder, "out")
            open(output, "w").close()
            with mock.patch.dict(os.environ, {"GITHUB_OUTPUT": output, "GITHUB_STEP_SUMMARY": os.path.join(folder, "summary")}), \
                    contextlib.redirect_stdout(io.StringIO()) as log:
                code = owner_gate.linux_command(call=tue.fake_api(runs, **api), verifier=Prefetching(tog.VERIFIER.commits), tree=SMALL,
                                                now=tue.NOW, same=same, last=last, sleep=sleep or (lambda seconds: self.fail("waits")))
            return code, tw.read(output), log.getvalue()

    @staticmethod
    def flight(linux, sha=tog.THIS):
        """A TestFlight run whose core tests ended `linux`."""
        return tog.tf_run(run_id=6, sha=sha, changed={"Tests / Core tests (Linux)": linux})

    REDS = {
        "UI run": lambda self: self.full_run(run_id=2, linux="failure"),
        "UI run of a draft": lambda self: self.full_run(run_id=2, linux="failure", verdict="UI verdict (smoke)"),
        # Second review, R2: as long as the gate owner reads them, not only for a week.
        "UI run three weeks ago": lambda self: self.full_run(run_id=2, linux="failure", created_at="2026-11-18T10:00:00Z"),
        "UI run whose commit git cannot read": lambda self: self.full_run(run_id=2, linux="failure", sha=tog.UNREADABLE),
        "TestFlight run": lambda self: self.flight("failure"),
        "TestFlight run whose commit git cannot read": lambda self: self.flight("failure", sha=tog.UNREADABLE),
        "CI on main": lambda self: self.main_ci(88, "failure"),
        "load test of CI on main": lambda self: self.main_ci(88, "failure", failed=LOAD),
        "CI on main whose commit git cannot read": lambda self: self.main_ci(88, "failure", sha=tog.UNREADABLE),
        "CI on main two weeks ago": lambda self: self.main_ci(88, "failure", created_at="2026-11-18T09:00:00Z"),
    }

    def test_what_the_job_check_hands_on(self):
        # CI on main passed them with their load test, or an earlier TestFlight run did; the newest counts.
        self.assertEqual(self.before([self.main_ci()])[:2], (0, "core_green=8\n"))
        self.assertEqual(self.before([self.main_ci(sha=tog.SAME_APP)])[:2], (0, "core_green=8\n"))
        self.assertEqual(self.before([self.flight("success")])[:2], (0, "core_green=6\n"))
        self.assertEqual(self.before([self.flight("success"), self.main_ci(created_at="2026-11-19T10:30:00Z")])[1], "core_green=8\n")
        # Right after a merge CI on main still runs them: then those of the full UI run before it (the upload waits for CI).
        running = self.main_ci(linux=None)
        self.assertEqual(self.before([self.full_run(run_id=21), running])[:2], (0, "core_green=21\n"))
        self.assertEqual(self.before([self.full_run(run_id=21, verdict="UI verdict (night)"), running])[1], "core_green=21\n")
        queued = (self.main_ci(status="queued")[0], [])
        self.assertEqual(self.before([self.full_run(run_id=21), queued])[1], "core_green=21\n")
        # Of a pull request the merge commit counts, never its head.
        merged = tue.run(22, tog.OTHER_APP, self.full_run()[1], event="pull_request", merge=tog.THIS)
        self.assertEqual(self.before([(dict(merged[0], html_url="https://example/run/22"), merged[1]), running])[1], "core_green=22\n")
        other_merge = tue.run(23, tog.THIS, self.full_run()[1], event="pull_request", merge=tog.OTHER_APP)
        for name, runs in {
                "no run": [],
                "CI on main still runs, no UI run": [running],
                # R1: a UI run has no load test. Without CI on main running it, it stands for nothing.
                "only a UI run": [self.full_run()],
                "a UI run, CI on main was stopped": [self.full_run(), self.main_ci(linux="cancelled")],
                "a UI run, CI on main left them out": [self.full_run(), self.main_ci(linux="skipped")],
                "a UI run, CI on main tests other files": [self.full_run(), self.main_ci(linux=None, sha=tog.OTHER_APP)],
                "CI on main of another app": [self.main_ci(sha=tog.OTHER_APP)],
                "TestFlight run that left them out": [self.flight("skipped")],
                # CI of a pull request only reports its limits; in a fork its branch may be called main too (R3).
                "CI of another branch": [self.main_ci(head_branch="claude/x")],
                "CI of a pull request from a branch main": [self.main_ci(event="pull_request")],
                "CI of a fork": [self.main_ci(head_repository={"full_name": "fremd/repo"})],
                "another app": [running, self.full_run(sha=tog.OTHER_APP)],
                "another app in the merge commit": [running, other_merge],
                "cancelled": [running, self.full_run(linux="cancelled")],
                "left out": [running, self.full_run(linux=None)],
                "only a smoke run": [running, self.full_run(verdict="UI verdict (smoke)")],
                "a run without its verdict": [running, self.full_run(verdict=None)],
                # Second review, S2: whoever sends a pull request from a fork writes its ui.yml and tests.
                "a fork's": [running, self.full_run(head_repository={"full_name": "fremd/repo"})],
                "a deleted fork's": [running, self.full_run(head_repository=None)],
                # M1: time limits only reported.
                "documentation only": [running, self.full_run(docs_only="success")],
                "a verdict without that step": [running, self.full_run(docs_only=None)],
                "a red verdict": [running, self.full_run(ended="failure")]}.items():
            with self.subTest(name):
                code, handed, log = self.before(runs)
                self.assertEqual((code, handed), (0, ""), log)
                self.assertIn("they run in this run", log)
        # M2: the same app and tests, but another file of the job itself, a script or a document.
        self.assertEqual(self.before([self.main_ci()], same=lambda sha: False)[:2], (0, ""))
        self.assertEqual(self.before([self.full_run(), running], same=lambda sha: False)[:2], (0, ""))
        # GitHub does not answer: they run, and the job is not red.
        code, handed, log = self.before([self.main_ci()], fail=True)
        self.assertEqual((code, handed), (0, ""))
        self.assertIn("::warning title=Core tests::", log)

    def test_a_red_of_them_anywhere_is_never_passed_over(self):
        # Second review of A189, S1.
        for name, red in self.REDS.items():
            for green in (self.main_ci(), self.main_ci(created_at="2026-11-19T12:00:00Z")):
                with self.subTest(name):
                    code, handed, log = self.before([green, red(self)])
                    self.assertEqual((code, handed), (0, ""), log)
                    self.assertIn("::warning title=Core tests red before::", log)
                    self.assertIn("red before: they run in this run", log)
                    code, _, log = self.before([green, red(self)], last=True)
                    self.assertEqual(code, 1, log)
                    self.assertIn("::error title=Core tests red before::", log)
        # What holds nothing: another app's red, a branch's in CI (its app is tested before the merge), a newer push.
        for name, run in {"another app": self.main_ci(88, "failure", sha=tog.OTHER_APP),
                          "another branch": self.main_ci(88, "failure", head_branch="claude/x"),
                          "TestFlight of another app": self.flight("failure", sha=tog.OTHER_APP),
                          "a fork's": self.full_run(run_id=2, linux="failure", head_repository={"full_name": "fremd/repo"}),
                          "a newer push": tue.run(88, tog.THIS, [tog.NEWER_PUSH], event="push", workflow="ci.yml")}.items():
            with self.subTest(name):
                self.assertEqual(self.before([self.main_ci(), run])[:2], (0, "core_green=8\n"))
        # A red with other core tests than these is cleared by their green (linux_core_state's rule).
        older = tue.FakeVerifier(dict(tog.VERIFIER.commits, **{"d" * 40: (tue.APP, dict(tog.ALL_KEYS, **{"core-linux": "0" * 64}))}))
        with mock.patch.object(tog, "VERIFIER", older):
            self.assertEqual(self.before([self.main_ci(), self.main_ci(88, "failure", sha="d" * 40)])[1], "core_green=8\n")

    def test_a_manual_ci_red_on_main_blocks_reuse_and_upload(self):
        push = self.main_ci(10)
        run, _ = self.main_ci(11, "failure", event="workflow_dispatch", created_at="2026-11-19T10:30:00Z")
        part = dict(tog.linux_job("failure", job_id=1101), name="Core tests, engine (Linux)")
        total = dict(tog.linux_job("failure", job_id=1102), steps=[{"name": earlier_attempts.CORE_LINUX_SUM, "conclusion": "failure"}])
        runs = [push, (run, [part, total])]
        setup, last = self.before(runs), self.before(runs, last=True)
        owner = self.gate([self.full_run(), tog.tf_run(changed=self.LEFT_OUT), *runs])
        self.assertEqual((setup[:2], last[0], owner[0]), ((0, ""), 1, 1))
        for log in (setup[2], last[2], owner[1]):
            self.assertIn("Core tests, engine (Linux): failure in Build and test (run 11,", log)

    def test_a_manual_ci_run_is_no_new_source_of_green(self):
        manual = self.main_ci(11, event="workflow_dispatch")
        waiting = self.main_ci(11, linux=None, event="workflow_dispatch")
        for runs in ([manual], [self.full_run(), waiting]):
            self.assertEqual(self.before(runs)[:2], (0, ""))
            self.assertEqual(self.before(runs, last=True)[0], 1)
        self.assertEqual(self.gate([self.full_run(), tog.tf_run(changed=self.LEFT_OUT), manual])[0], 1)

    def test_the_last_look_before_the_upload(self):
        # M3 and R1: the green with the load test must be there, else nothing is uploaded.
        code, handed, log = self.before([self.full_run(), self.main_ci()], last=True)
        self.assertEqual((code, handed), (0, ""), log)
        self.assertIn("::notice title=Core tests::green with the load test on exactly this code in https://example/run/8, no red", log)
        self.assertEqual(self.before([self.flight("success")], last=True)[0], 0)
        for name, runs in {"no answer": [], "only the UI run": [self.full_run()],
                           "stopped by a newer push": [self.full_run(), self.main_ci(linux="cancelled")]}.items():
            with self.subTest(name):
                code, _, log = self.before(runs, last=True)
                self.assertEqual(code, 1)
                self.assertIn("::error title=Core tests::no green of them with the load test on exactly this code", log)
        self.assertEqual(self.before([self.main_ci()], last=True, same=lambda sha: False)[0], 1)
        code, _, log = self.before([self.main_ci()], last=True, fail=True)
        self.assertEqual(code, 1)
        self.assertIn("::error title=Core tests::earlier results not readable", log)

    def test_the_last_look_reports_a_red_part_during_upload(self):
        run, _ = self.main_ci(9, linux=None)
        part = dict(tog.linux_job("failure", job_id=900), name="Core tests, load (Linux)", status="in_progress", conclusion=None, completed_at=None)
        part["steps"].append({"name": "Upload the log for the job core-linux", "status": "in_progress", "conclusion": None})
        code, _, log = self.before([self.main_ci(), (run, [part])], last=True)
        self.assertEqual(code, 1, log)
        self.assertIn("Core tests, load (Linux): failure in Build and test", log)

    def test_the_last_look_waits_for_ci_on_main(self):
        for after, how, expected in ((3, "success", 0), (1, "failure", 1), (2, "cancelled", 1), (99, "success", 1)):
            with self.subTest(after=after, how=how):
                runs, waited = [self.full_run(), self.main_ci(linux=None)], []

                def sleep(seconds):
                    waited.append(seconds)
                    if len(waited) == after:  # noqa: B023
                        runs[1] = self.main_ci(linux=how)  # noqa: B023
                code, _, log = self.before(runs, last=True, sleep=sleep)
                self.assertEqual((code, waited), (expected, [60] * min(after, owner_gate.LOAD_LOOKS)), log)
        # It ends well before the step's own limit, and the step's limit before the job's.
        steps = tw.read(os.path.join(tw.ROOT, ".github", "workflows", "testflight.yml")).split(f"      - name: {self.AGAIN}\n")[1]
        self.assertEqual(int(re.search(r"timeout-minutes: (\d+)", steps).group(1)), owner_gate.LOAD_LOOKS + 4)

    HEAD = "e" * 40  # the head of the pull request just merged; its merge commit has the files of main now

    def merged(self, run_id=22, merge=tog.THIS, head=HEAD, **kw):
        """The full UI run of that pull request."""
        made, jobs = tue.run(run_id, head, self.full_run(**kw)[1], event="pull_request", merge=merge)
        return dict(made, html_url=f"https://example/run/{run_id}", head_branch="claude/x"), jobs

    def pull_request_ci(self, run_id=30, held=tog.THIS, step="success", linux="success", head=HEAD, failed="Build and test", **kw):
        """CI's run of it. `held`: the commit its step "Time limits held on" names (None: a limit was exceeded)."""
        made, jobs = self.main_ci(run_id, linux, sha=head, failed=failed)
        if held and jobs[0].get("steps"):
            jobs = [dict(jobs[0], steps=jobs[0]["steps"] + [{"name": owner_gate.LIMITS_HELD + held, "conclusion": step}])]
        return dict(made, **{"event": "pull_request", "head_branch": "claude/x", **kw}), jobs

    def test_the_pull_request_just_merged_stands_for_ci_on_main(self):
        # A190: Build 108 (23.12.2026) waited 13 of its 31 minutes for the load test of CI on main, which the pull request's CI
        # had passed on the same files an hour before.
        running = self.main_ci(linux=None)
        for runs in ([self.merged(), self.pull_request_ci()], [self.merged(), self.pull_request_ci(), running]):
            self.assertEqual(self.before(runs)[:2], (0, "core_green=30\n"))
            code, _, log = self.before(runs, last=True)  # `before` fails when it waits
            self.assertEqual(code, 0, log)
            self.assertIn("green with the load test on exactly this code in https://example/run/30, no red", log)
        # An owner build after it, too.
        left_out = tog.tf_run(changed=self.LEFT_OUT)
        self.assertEqual(self.gate([self.merged(), left_out, self.pull_request_ci()])[0], 0)
        self.assertEqual(self.gate([self.merged(), left_out, self.pull_request_ci(held=None)])[0], 1)

    def test_what_of_a_pull_request_stands_for_nothing(self):
        running, earlier_red = self.main_ci(linux=None), self.pull_request_ci(31, "", linux="failure")
        earlier_red[1].extend(self.pull_request_ci(32)[1])
        again = self.pull_request_ci(31, step="skipped")
        again[1].extend(self.pull_request_ci(32)[1])
        for name, runs in {
                "a time limit exceeded": [self.merged(), self.pull_request_ci(held=None)],
                "that step left out": [self.merged(), self.pull_request_ci(step="skipped")],
                "another merge commit": [self.merged(), self.pull_request_ci(held=tog.OTHER_APP)],
                "not green": [self.merged(), self.pull_request_ci(linux="cancelled")],
                "still running": [self.merged(), self.pull_request_ci(linux=None)],
                "its load test red": [self.merged(), self.pull_request_ci(linux="failure", failed=LOAD)],
                "red, then green in a second attempt": [self.merged(), earlier_red],
                "red in another run of the same head": [self.merged(), self.pull_request_ci(), self.pull_request_ci(33, linux="failure")],
                "no full UI run": [self.pull_request_ci()],
                "a UI run of other files": [self.merged(merge=tog.OTHER_APP), self.pull_request_ci()],
                "only a smoke run": [self.merged(verdict="UI verdict (smoke)"), self.pull_request_ci()],
                "another head": [self.merged(), self.pull_request_ci(head="f" * 40)],
                "a fork's": [self.merged(), self.pull_request_ci(head_repository={"full_name": "fremd/repo"})],
                "a run by hand": [self.merged(), self.pull_request_ci(event="workflow_dispatch")],
                # Second review of A190, S1: a red or an exceeded limit of the same branch, whatever its head and event.
                "red at the head before, which had no full UI run": [
                    self.merged(), self.pull_request_ci(), self.pull_request_ci(29, linux="failure", failed=LOAD, head="f" * 40)],
                "red at the head before, green in its own full UI run": [
                    self.merged(), self.merged(21, head="f" * 40), self.pull_request_ci(),
                    self.pull_request_ci(29, linux="failure", failed=LOAD, head="f" * 40)],
                "a limit exceeded, then held in a second attempt": [self.merged(), again],
                "a limit exceeded in another run of the head": [self.merged(), self.pull_request_ci(), self.pull_request_ci(33, step="skipped")],
                "red in a run by hand": [
                    self.merged(), self.pull_request_ci(), self.pull_request_ci(33, linux="failure", event="workflow_dispatch")],
                # Round 2, M2: the same head on another branch, or long ago.
                "red at the same head on another branch": [
                    self.merged(), self.pull_request_ci(), self.pull_request_ci(33, linux="failure", failed=LOAD, head_branch="claude/y")],
                "red at the same head by hand on another branch": [self.merged(), self.pull_request_ci(), self.pull_request_ci(
                    33, linux="failure", head_branch="claude/y", event="workflow_dispatch")],
                "red at the same head days ago": [
                    self.merged(), self.pull_request_ci(), self.pull_request_ci(33, linux="failure", created_at="2026-11-15T10:00:00Z")],
                "a second run of the head still running": [self.merged(), self.pull_request_ci(), self.pull_request_ci(33, linux=None)],
                "a second run of the head without a job yet": [
                    self.merged(), self.pull_request_ci(), (dict(self.pull_request_ci(33)[0], status="queued"), [])]}.items():
            with self.subTest(name):
                code, handed, log = self.before(runs)
                self.assertEqual((code, handed), (0, ""), log)
                self.assertEqual(self.before(runs, last=True)[0], 1)
                # With CI on main still running, as before A190: the upload waits for that.
                waited = []
                self.before(runs + [running], last=True, sleep=waited.append)
                self.assertEqual(len(waited), owner_gate.LOAD_LOOKS)
        # Not in the way: a run a newer push stopped, one of before A190, another branch's red, and one that is long ago.
        for other in (self.pull_request_ci(29, linux="cancelled", failed="", head="f" * 40), self.pull_request_ci(29, held=None, head="f" * 40),
                      self.pull_request_ci(29, linux="failure", head="f" * 40, head_branch="claude/y"),
                      self.pull_request_ci(29, linux="failure", head="f" * 40, created_at="2026-11-15T10:00:00Z"),
                      self.pull_request_ci(29, linux=None, head="f" * 40)):
            self.assertEqual(self.before([self.merged(), self.pull_request_ci(), other])[1], "core_green=30\n")
        # Two heads with these files, both passed: the newer run of CI is named.
        both = [self.merged(), self.merged(21, head="f" * 40), self.pull_request_ci(),
                self.pull_request_ci(31, head="f" * 40, created_at="2026-11-19T10:05:00Z")]
        self.assertEqual(self.before(both)[1], "core_green=31\n")
        # A red of these core tests anywhere else is never passed over.
        for name, red in self.REDS.items():
            with self.subTest(name):
                self.assertEqual(self.before([self.merged(), self.pull_request_ci(), red(self)])[1], "")
                # At once: `before` fails when it waits for the CI on main that still runs.
                self.assertEqual(self.before([self.merged(), self.pull_request_ci(), red(self), running], last=True)[0], 1)
        # The full UI run had the same app but other files.
        self.assertEqual(self.before([self.merged(merge=tog.SAME_APP), self.pull_request_ci()], same=lambda sha: sha == tog.THIS)[1], "")

    def test_a_list_of_the_pull_requests_runs_that_is_not_whole_is_no_green(self):
        # Second review of A190, M1: GitHub counts two runs and lists only the green one.
        runs = [self.merged(), self.pull_request_ci()]
        whole = tue.fake_api(runs)

        def call(path, **params):
            answer = whole(path, **params)
            return dict(answer, total_count=2) if params.get("branch") == "claude/x" else answer

        with self.assertRaises(ui_evidence.ApiError):
            owner_gate.load_in_pull_request(call, runs[:1], {"greens": [22]}, lambda sha: True, tue.NOW)
        self.assertEqual(owner_gate.load_in_pull_request(whole, runs[:1], {"greens": [22]}, lambda sha: True, tue.NOW)["id"], 30)
        # Only a whole commit id counts, not a name git would resolve here ("HEAD" has the same files, of course).
        named = [self.merged(), self.pull_request_ci(held="HEAD")]
        self.assertIsNone(owner_gate.load_in_pull_request(tue.fake_api(named), named[:1], {"greens": [22]}, lambda sha: True, tue.NOW))

    def test_the_step_that_says_no_limit_was_exceeded(self):
        steps = tw.job_steps(tw.read(os.path.join(tw.ROOT, ".github", "workflows", "ci.yml")), "core-linux")
        names = [name for name, _, _ in steps]
        at = names.index(owner_gate.LIMITS_HELD + "${{ github.sha }}")
        # No always() or failure(): GitHub then runs it only while every step before it passed.
        self.assertEqual(steps[at][1], "${{ steps.limits.outputs.held == 'true' }}")
        self.assertEqual(names[0], "Every part of the core tests green")  # the load test is one of the parts (core_parts.py)
        self.assertEqual(names[at - 2:at], ["Download the logs of the parts", "Whether all time limits held"])
        self.assertEqual(steps[at - 1][2].strip(),
                         "python3 .github/scripts/owner_gate.py held $(python3 .github/scripts/core_parts.py logs logs)")
        # Red parts: it names what it can read and says held=false. No checkout: no step, not a red one (check of 013fd92c, M1).
        self.assertEqual(steps[at - 1][1], "${{ !cancelled() && steps.scripts.outcome == 'success' }}")
        text = tw.read(os.path.join(tw.ROOT, ".github", "workflows", "ci.yml"))
        self.assertIn(f"        id: limits\n        if: {steps[at - 1][1]}\n        run: python3 .github/scripts/owner_gate.py held", text)
        self.assertRegex(tw.job_blocks(text)["core-linux"], r"- uses: actions/checkout@\w+\n        id: scripts\n        if: \$\{\{ !cancelled\(\) \}\}\n")
        self.assertEqual(text.count("name: " + owner_gate.LIMITS_HELD), 1)

    def test_a_limit_exceeded_in_a_part_that_a_push_stopped_counts(self):
        """#281, 28.12.2026: run 52229036441 was stopped after its load test had exceeded a limit (14.8 of 10 s); its parts and their sum
        were "cancelled", which says nothing, the head held with 9.8 s, and CI on main was red after the merge (52236586392)."""
        def stopped(*steps):
            run, jobs = self.pull_request_ci(29, linux="cancelled", failed="", head="f" * 40)
            return run, [dict(jobs[0], steps=[{"name": "Build and test", "conclusion": "cancelled"}, *steps])]

        running = self.main_ci(linux=None)
        for conclusion, handed in (("skipped", "core_green=30\n"), ("success", ""), ("cancelled", "")):
            with self.subTest(conclusion):
                other = stopped({"name": "Time limits reported", "conclusion": "success"}, {"name": owner_gate.LIMIT_OVER, "conclusion": conclusion})
                self.assertEqual(self.before([self.merged(), self.pull_request_ci(), other])[1], handed)
                if not handed:  # the upload waits for CI on main
                    waited = []
                    self.before([self.merged(), self.pull_request_ci(), other, running], last=True, sleep=waited.append)
                    self.assertEqual(len(waited), owner_gate.LOAD_LOOKS)

    def test_a_step_still_to_come_in_a_run_of_another_head_is_no_exceeded_limit(self):
        # Check of 013fd92c, K2: GitHub lists the steps to come of a running job without a conclusion (run 52264458201).
        for ended, handed in ((None, "core_green=30\n"), ("cancelled", "")):
            with self.subTest(ended):
                run, jobs = self.pull_request_ci(29, linux="cancelled", failed="", head="f" * 40)
                run = dict(run, status="completed" if ended else "in_progress", conclusion=ended)
                steps = [{"name": "Build and test", "conclusion": ended}, {"name": owner_gate.LIMIT_OVER, "conclusion": None}]
                part = dict(jobs[0], conclusion=ended, steps=steps)
                self.assertEqual(self.before([self.merged(), self.pull_request_ci(), (run, [part])])[1], handed)

    def test_a_part_whose_container_did_not_start_is_no_red_core_test(self):
        """Check of 013fd92c, M1: without its container every step of a job fails, also `true`. GitHub's own answers: there "Build and test"
        is skipped, so the step that looks for an exceeded limit is too. With a failure there the owner's build would not go out."""
        text = tw.read(os.path.join(tw.ROOT, ".github", "workflows", "ci.yml"))
        self.assertIn("      - name: Build and test\n        id: tests\n", tw.job_blocks(text)["core-linux-part"])
        with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "earlier", "core-linux-no-python.json"), encoding="utf-8") as f:
            jobs = json.load(f)["jobs"]
        looks = "Whether this part exceeded a time limit"
        for job in jobs:
            with self.subTest(run=job["run_id"]):
                self.assertEqual({s["name"]: s["conclusion"] for s in job["steps"]}["Build and test"], "skipped")
                for conclusion, red in (("skipped", []), ("failure", [looks])):
                    said = dict(job, steps=[*job["steps"], {"name": looks, "conclusion": conclusion}])
                    self.assertEqual(earlier_attempts.red_steps(said), red)

    def test_the_step_that_says_a_limit_was_exceeded(self):
        steps = tw.job_steps(tw.read(os.path.join(tw.ROOT, ".github", "workflows", "ci.yml")), "core-linux-part")
        names = [name for name, _, _ in steps]
        at = names.index(owner_gate.LIMIT_OVER)
        self.assertEqual(names[at - 2:at], ["Time limits reported", "Whether this part exceeded a time limit"])
        self.assertEqual(steps[at][1], "${{ always() && steps.over.outputs.over == 'true' }}")
        self.assertEqual(steps[at - 1][1], "${{ always() && steps.tests.outcome != 'skipped' }}")
        real = ("TIMING_OVER longest still while catching up (device): 14.815099265999999 seconds over 10.0 seconds at "
                "AlbumistEngineTests/LoadTests+CatchUp.swift:38\n")
        for log, over in ((None, ""), ("LOAD_TIMING first-run 8842 ms\n", ""), ("✔ Test passed\n" + real, "over=true\n")):
            with self.subTest(log), tempfile.TemporaryDirectory() as folder:
                if log is not None:
                    with open(os.path.join(folder, "core-load.log"), "w", encoding="utf-8") as f:
                        f.write(log)
                output = os.path.join(folder, "out")
                done = subprocess.run(["bash", "--noprofile", "--norc", "-eo", "pipefail", "-c", steps[at - 1][2]], cwd=folder, check=False,
                                      env={**os.environ, "PART": "load", "GITHUB_OUTPUT": output})
                self.assertEqual(done.returncode, 0)
                said = ""
                if os.path.exists(output):
                    with open(output, encoding="utf-8") as f:
                        said = f.read()
                self.assertEqual(said, over)

    def test_held_only_when_every_log_is_there_and_no_limit_was_exceeded(self):
        # The first text is from a real run (51294771983, 23.12.2026), the second is what TimingLimit.swift prints.
        green = "LOAD_TIMING first-run 8842 ms | second-run 2784 ms\n✔ Test run with 2 tests in 1 suite passed\n"
        over = green + "TIMING_OVER first run of 20,000 photos: 31.0 seconds over 30.0 seconds at LoadTests.swift:88\n"
        for logs, held in (([green, green], True), ([green, over], False), ([over, green], False), ([green, None], False),
                           ([None, green], False), ([green, ""], False), ([None, None], False),
                           ([green, "LOAD_TIMING first-run 8842 ms"], False)):  # cut off: no test passed in it
            with self.subTest(logs=logs), tempfile.TemporaryDirectory() as folder:
                output, paths = os.path.join(folder, "out"), [os.path.join(folder, f"{number}.log") for number in range(len(logs))]
                for path, text in zip(paths, logs):
                    if text is not None:
                        with open(path, "w", encoding="utf-8") as log:
                            log.write(text)
                with mock.patch.dict(os.environ, {"GITHUB_OUTPUT": output}), contextlib.redirect_stdout(io.StringIO()):
                    self.assertEqual(owner_gate.main(["held"] + paths), 0)
                with open(output, encoding="utf-8") as out:
                    self.assertEqual(out.read(), f"held={'true' if held else 'false'}\n")

    def test_an_exceeded_limit_is_named_where_the_merge_looks(self):
        # Z696: the line of CI on #277 (run 52220596006, 28.12.2026). The check was green, the title the line had in the part's job was
        # cut off at its comma, and Build 128 was red with the same limit after the merge.
        green = "LOAD_TIMING first-run 8842 ms | second-run 2784 ms\n✔ Test run with 2 tests in 1 suite passed\n"
        line = ("longest still while catching up (device): 10.2981789 seconds over 10.0 seconds at "
                "AlbumistEngineTests/LoadTests+CatchUp.swift:38")
        for over in (0, 1, 2):
            with self.subTest(over=over), tempfile.TemporaryDirectory() as folder:
                output, summary, log = (os.path.join(folder, name) for name in ("out", "summary", "core-load.log"))
                with open(log, "w", encoding="utf-8") as f:
                    f.write(green + f"TIMING_OVER {line}\n" * over)  # twice in the log: one finding
                said = io.StringIO()
                with mock.patch.dict(os.environ, {"GITHUB_OUTPUT": output, "GITHUB_STEP_SUMMARY": summary}), contextlib.redirect_stdout(said):
                    self.assertEqual(owner_gate.main(["held", log]), 0)
                warnings = [text for text in said.getvalue().splitlines() if text.startswith("::")]
                if not over:
                    self.assertEqual((warnings, os.path.exists(summary)), ([], False))
                    continue
                self.assertEqual(len(warnings), 1)
                title, message = warnings[0].removeprefix("::warning title=").split("::", 1)
                self.assertNotIn(",", title)
                self.assertTrue(title.startswith("Time limit exceeded"))  # zug.sh looks for this
                self.assertTrue(message.startswith(line))
                with open(summary, encoding="utf-8") as f:
                    text = f.read()
                self.assertTrue(text.startswith(f"### ⚠️ {owner_gate.OVER_BEFORE_MERGE}: 1\n"))
                self.assertIn(f"- {line}\n", text)

    AGAIN = "Core tests of this app again right before the upload"

    def test_the_upload_asks_again_only_when_they_did_not_run(self):
        steps = tw.job_steps(tw.read(os.path.join(tw.ROOT, ".github", "workflows", "testflight.yml")), "release")
        names = [name for name, _, _ in steps]
        at = names.index(self.AGAIN)
        self.assertEqual(steps[at][2].strip(), "python3 .github/scripts/owner_gate.py linux --last")
        self.assertEqual(steps[at][1], "${{ steps.still.outputs.mine == 'true' && needs.check.outputs.light == 'true' "
                                       "&& needs.check.outputs.core_green != '' }}")  # A209: the Mac that has the upload
        self.assertEqual(names[at + 1:at + 3], ["UI gate again right before the upload", "App Store Connect key"])
        # Its red stops the job (R3), and it decides from recorded results alone, so a re-run hides none.
        text = tw.read(os.path.join(tw.ROOT, ".github", "workflows", "testflight.yml"))
        step = text.split(f"      - name: {self.AGAIN}\n")[1].split("\n      - ")[0]
        self.assertNotIn("continue-on-error", step)
        self.assertIn(self.AGAIN, earlier_attempts.MACHINERY_STEPS)

    def test_a_build_for_testers_runs_the_thread_sanitizer_on_linux(self):
        # R3: sanitize.yml can leave its Linux part out since A189; only the night's Mac run may.
        text = tw.read(os.path.join(tw.ROOT, ".github", "workflows", "testflight.yml"))
        call = text.split("    uses: ./.github/workflows/sanitize.yml\n")
        self.assertEqual(len(call), 2)
        self.assertEqual(re.match(r"    with:\n((?:      .+\n)*)", call[1]).group(1), "      mac: false\n")

    def test_the_names_are_those_of_the_workflows(self):
        ui, ci = (tw.read(os.path.join(tw.ROOT, ".github", "workflows", name)) for name in ("ui.yml", "ci.yml"))
        self.assertEqual(ui.count(f"      - name: {owner_gate.SOFT_STEP}\n"), 1)
        for text in (ui, ci):
            # In a full UI run; a draft's leaves the job out and calls it something else (Z719).
            self.assertEqual(tw.name_of(tw.job_field(text, "core-linux", "name"), tw.pr_context()), owner_gate.LINUX_JOB)
            part = tw.job_field(text, "core-linux-part", "name").replace("${{ matrix.part }}", "map")
            self.assertTrue(earlier_attempts.of_core_linux(part), part)

    def test_the_same_files_means_the_same_tree(self):
        head = subprocess.run(["git", "rev-parse", "HEAD"], cwd=tw.ROOT, capture_output=True, text=True, check=True).stdout.strip()
        self.assertTrue(owner_gate.same_files(head))
        for sha in ("", tog.UNREADABLE):
            self.assertFalse(owner_gate.same_files(sha), sha)
        tree = subprocess.run(["git", "rev-parse", "HEAD:docs"], cwd=tw.ROOT, capture_output=True, text=True, check=True).stdout.strip()
        self.assertFalse(owner_gate.same_files(tree))

    def test_words_for_what_only_runs_at_night_are_no_typo(self):
        # K2: Build 107 (23.12.2026) had "tsan" in owner_accepts; with the small gate nothing asks for it any more.
        runs = [tog.ui_run(groups=("full", "small"), core=None), tog.tf_run(changed=self.LIGHT_RUN)]
        for word in ("tsan", "release-smoke"):
            code, log = self.gate(runs, accepts=word, light=False)  # a big gate's: its word is used, or an error as before
            self.assertNotIn("runs at night", log)
            code, log = self.gate(runs, accepts=word)
            self.assertEqual(code, 0, log)
            self.assertIn(f"::notice title=Owner accepts::{word} runs at night", log)
        self.assertEqual(self.gate(runs, accepts="ci")[0], 1)


if __name__ == "__main__":
    unittest.main()
