"""The core tests on Linux in parts (core_parts.py, 23.12.2026, BEFUNDE Z413 and Z509): every test runs in exactly one part, a
part that ran nothing is red, and every gate decides on the parts as it did on the one job that ran them all."""
import contextlib
import datetime as dt
import io
import os
import re
import subprocess
import sys
import tempfile
import time
import unittest
from unittest import mock

import yaml

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import core_parts  # noqa: E402
import earlier_attempts  # noqa: E402
import linux_gate  # noqa: E402
import owner_gate  # noqa: E402
import swift_test_watch  # noqa: E402
import test_linux_gate as tlg  # noqa: E402
import test_owner_gate as tog  # noqa: E402
import test_small_gate as tsg  # noqa: E402
import test_ui_evidence as tue  # noqa: E402
import test_workflows as tw  # noqa: E402

SUM = earlier_attempts.CORE_LINUX_SUM
PART = "Core tests, map (Linux)"
# The runs of the gate's tests belong to "owner/repo"; on GitHub the variable names this repository.
setUpModule, tearDownModule = tog.setUpModule, tog.tearDownModule


def workflow(name):
    return yaml.safe_load(tw.read(os.path.join(tw.ROOT, ".github", "workflows", name)))["jobs"]


class PartsTests(unittest.TestCase):
    @staticmethod
    def runs_in(target, test):
        """The parts that run this test of this target, as `swift test` reads --filter and --skip (a search in the name)."""
        parts = []
        for part, programs in core_parts.PARTS.items():
            for program, more in programs:
                chosen = dict(zip(more, more[1:]))
                name = f"{target}.{test}"
                if (program == target and re.search(chosen.get("--filter", ""), name)
                        and not ("--skip" in chosen and re.search(chosen["--skip"], name))):
                    parts.append(part)
        return parts

    def test_every_test_runs_in_exactly_one_part(self):
        package = tw.read(os.path.join(tw.ROOT, "Package.swift"))
        targets = re.findall(r'testTarget\(\s*name: "(\w+)"', package)
        self.assertEqual(len(targets), package.count(".testTarget("))
        self.assertEqual(sorted(targets), sorted({program for programs in core_parts.PARTS.values() for program, _ in programs}))
        for target in targets:
            suites = tw.HangLimitTests.types(os.path.join(tw.ROOT, "Tests", target))
            self.assertTrue(suites, target)
            for suite in suites | {"ASuiteThatComesLaterTests"}:
                with self.subTest(target=target, suite=suite):
                    self.assertEqual(len([part for part in self.runs_in(target, f"{suite}/test()") if part != "load"]), 1)
            self.assertEqual(len([part for part in self.runs_in(target, "aTestWithoutASuite()") if part != "load"]), 1)

    def test_the_part_of_the_libraries_has_the_suites_it_names(self):
        # A suite renamed later still runs, in the part "engine"; the parts are then no longer of one length.
        engine = tw.HangLimitTests.types(os.path.join(tw.ROOT, "Tests", core_parts.ENGINE))
        self.assertEqual(sorted(set(core_parts.LIBRARIES) - engine), [])
        for suite in engine:
            part = "libraries" if suite in core_parts.LIBRARIES else "engine"
            self.assertEqual([p for p in self.runs_in(core_parts.ENGINE, f"{suite}/test()") if p != "load"], [part])

    def test_the_load_test_runs_every_load_test(self):
        # "swift test --filter LoadTests" went over every program until 23.12.2026; it reads the file's name as well.
        with_load = set()
        for target in os.listdir(os.path.join(tw.ROOT, "Tests")):
            folder = os.path.join(tw.ROOT, "Tests", target)
            for path in os.listdir(folder) if os.path.isdir(folder) else []:
                if core_parts.LOAD_TESTS in path or re.search(r"\w*LoadTests\b", "".join(
                        re.findall(r"(?:struct|extension|enum|class|actor)\s+(\w+)", tw.read(os.path.join(folder, path))))
                        if path.endswith(".swift") else ""):
                    with_load.add(target)
        self.assertEqual({program for program, _ in core_parts.PARTS[core_parts.LOAD]}, with_load)

    def test_load_commands_disable_parallel_testing(self):
        commands = []
        with contextlib.redirect_stdout(io.StringIO()):
            status = core_parts.test("load", lambda command, env: (commands.append(command), (0, 1))[1])
        self.assertEqual(status, 0)
        self.assertTrue(commands)
        self.assertEqual(len(commands), len(core_parts.PARTS["load"]))
        for command in commands:
            with self.subTest(program=command[command.index("--test-product") + 1]):
                self.assertIn("--no-parallel", command)
                self.assertEqual(command[command.index("--filter") + 1], "LoadTests")

    def test_eight_tests_at_once_and_the_load_test_alone(self):
        # Z700: with all 1,309 at once a test's time limit ran while it waited for a thread.
        width = ("--parallel", "--experimental-maximum-parallelization-width", "8")
        for part, programs in core_parts.PARTS.items():
            for program, more in programs:
                with self.subTest(part=part, program=program):
                    if part == core_parts.LOAD:
                        self.assertFalse({"--parallel", width[1]} & set(more))
                    else:
                        self.assertEqual(more[:3], width)
        commands = []
        with contextlib.redirect_stdout(io.StringIO()):
            core_parts.test("map", lambda command, env: (commands.append(command), (0, 1))[1])
        self.assertEqual(commands, [["swift", "test", "--skip-build", "--test-product", "AlbumistMapTests", *width]])
        # The same at night, where the stress test runs next to all others.
        night = {step.get("name", ""): step.get("run", "") for step in workflow("nightly.yml")["core-linux"]["steps"]}
        everything = next(run for name, run in night.items() if name.startswith("All core tests"))
        self.assertIn("swift test " + " ".join(width) + " ", everything)

    def test_the_workflows_run_every_part(self):
        for name, parts in (("ci.yml", list(core_parts.PARTS)), ("ui.yml", [p for p in core_parts.PARTS if p != core_parts.LOAD])):
            with self.subTest(workflow=name):
                jobs = workflow(name)
                job = jobs["core-linux-part"]
                self.assertEqual(job["strategy"], {"fail-fast": False, "matrix": {"part": parts}})
                self.assertEqual(job["env"]["PART"], "${{ matrix.part }}")
                self.assertNotIn("continue-on-error", job)
                for part in parts:
                    self.assertTrue(earlier_attempts.of_core_linux(job["name"].replace("${{ matrix.part }}", part)))
                steps = {step.get("name"): step for step in job["steps"]}
                for step in ("Build the core and its tests", "Build and test"):
                    self.assertFalse({"if", "continue-on-error"} & set(steps[step]), step)
                self.assertIn(f'--log "{core_parts.log("$PART")}"', steps["Build and test"]["run"])
                # The job every gate asks for is red unless all of them are green, and never left out after a red one.
                whole = jobs["core-linux"]
                self.assertEqual(tw.name_of(whole["name"], tw.pr_context()), earlier_attempts.CORE_LINUX)
                self.assertIn("core-linux-part", whole["needs"])
                self.assertTrue(whole["if"].startswith("${{ !cancelled() && "))
                self.assertNotIn("continue-on-error", whole)
                self.assertEqual(whole["steps"][0]["name"], SUM)
                self.assertEqual(whole["steps"][0]["env"], {"PARTS": "${{ needs.core-linux-part.result }}"})
                self.assertFalse({"if", "continue-on-error"} & set(whole["steps"][0]))

    def test_only_the_engine_runs_on_arm(self):
        # T29 (29.12.2026, second check A188): the engine's part ends sooner there; "map" and "load" gain nothing that could be
        # shown, and the load test comes nearer to its time limits. The same machine in both workflows: ui.yml's hard time limits
        # are those CI measured.
        for name in ("ci.yml", "ui.yml"):
            job = workflow(name)["core-linux-part"]
            rule = job["runs-on"].removeprefix("${{ ").removesuffix(" }}")
            machines = {part: tw.gh_expr(rule, {"matrix": {"part": part}}) for part in core_parts.PARTS}
            self.assertEqual({part for part, machine in machines.items() if machine == "ubuntu-24.04-arm"}, {"engine"}, name)
            self.assertEqual(set(machines.values()), {"ubuntu-24.04-arm", "ubuntu-24.04"}, name)

    def test_the_sum_is_green_only_when_all_parts_are(self):
        for name in ("ci.yml", "ui.yml"):
            run = workflow(name)["core-linux"]["steps"][0]["run"]
            for result, code in (("success", 0), ("failure", 1), ("cancelled", 1), ("skipped", 1), ("", 1)):
                with self.subTest(workflow=name, result=result):
                    done = subprocess.run(["bash", "-e", "-c", run], env=dict(os.environ, PARTS=result), capture_output=True, text=True)
                    self.assertEqual(done.returncode, code)
                    self.assertEqual("::error title=Core tests (Linux)::" in done.stdout, code == 1)

    def test_red_and_empty_programs_make_the_part_red_and_the_others_still_run(self):
        ran = []

        def run(answers):
            ran.clear()

            def one(command, env):
                ran.append((command[command.index("--test-product") + 1], env.get("ALBUMIST_LOAD_TEST")))
                return answers.get(ran[-1][0], (0, 7))
            with contextlib.redirect_stdout(io.StringIO()) as out:
                return core_parts.test("core", one), out.getvalue()
        core = [program for program, _ in core_parts.PARTS["core"]]
        self.assertEqual(run({})[0], 0)
        for what, answers, code in (("a red first program", {core[0]: (1, 7)}, 1), ("a crash", {core[1]: (-11, 0)}, -11),
                                    ("no test ran", {core[2]: (0, 0)}, 1), ("two red", {core[0]: (3, 7), core[3]: (1, 7)}, 3)):
            with self.subTest(what=what):
                self.assertEqual(run(answers)[0], code)
                self.assertEqual([program for program, _ in ran], core)
        self.assertIn(f"::error title=No test ran::{core[2]} in the part core", run({core[2]: (0, 0)})[1])
        self.assertEqual({load for _, load in ran}, {None})
        with contextlib.redirect_stdout(io.StringIO()):
            core_parts.test("load", lambda command, env: (ran.append(env["ALBUMIST_LOAD_TEST"]), (0, 1))[1])
        self.assertEqual(ran[-2:], ["1", "1"])

    def test_a_program_is_read_line_by_line_with_its_status(self):
        # The last lines of real programs (job 158801878013): one that passed, one with known issues.
        script = ("printf '◇ Test run started.\\n✔ Test run with 141 tests in 19 suites passed after 13.709 seconds.\\n"
                  "━ Test run with 1080 tests in 159 suites passed after 494.351 seconds with 5 known issues.\\n'; exit 3")
        with contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertEqual(core_parts.echo(["bash", "-c", script], dict(os.environ)), (3, 1221))
        self.assertIn("passed after 494.351 seconds", out.getvalue())

    def test_a_helper_left_behind_is_no_hang(self):
        # The program ended green; something it started still holds its output open.
        started = time.monotonic()
        with contextlib.redirect_stdout(io.StringIO()), mock.patch.object(core_parts, "REST_SECONDS", 1):
            self.assertEqual(core_parts.echo(["bash", "-c", "echo '✔ Test run with 7 tests passed'; sleep 20 & exit 0"], dict(os.environ)),
                             (0, 7))
        self.assertLess(time.monotonic() - started, 10)

    def test_a_hang_still_says_where_every_thread_stands(self):
        """The watchdog's SIGQUIT goes to every process of the session. Swift's runtime answers it with its backtraces, and they
        reach the log only while core_parts.py, which stands between them since 23.12.2026, lives on."""
        program = ("import signal, sys, time\ndef quit(*_):\n    print('BACKTRACE thread 0', flush=True)\n    sys.exit(3)\n"
                   "signal.signal(signal.SIGQUIT, quit)\nprint('◇ Test hangs() started.', flush=True)\ntime.sleep(60)\n")
        script = (f"import os, sys\nsys.path.insert(0, {os.path.dirname(core_parts.__file__)!r})\nimport core_parts\n"
                  f"sys.exit(core_parts.echo([sys.executable, '-c', {program!r}], dict(os.environ))[0])\n")
        with tempfile.TemporaryDirectory() as folder, contextlib.redirect_stdout(io.StringIO()):
            log = os.path.join(folder, "log.txt")
            with mock.patch.dict(os.environ, GITHUB_STEP_SUMMARY=os.path.join(folder, "summary.md")):
                self.assertEqual(swift_test_watch.main(["--seconds", "2", "--grace", "5", "--log", log, "--", sys.executable, "-c", script]),
                                 124)
            logged = tw.read(log)
        self.assertIn("TEST_HANG hangs() running for", logged)
        self.assertIn("BACKTRACE thread 0", logged)

    def test_the_build_stops_at_the_first_red_program(self):
        for part, answers, code, built in (("load", [0, 0, 0], 0, 3), ("core", [0, 1], 1, 2), ("libraries", [0], 0, 1)):
            commands = []
            self.assertEqual(core_parts.build(part, lambda command: (commands.append(command), answers[len(commands) - 1])[1]), code)
            self.assertEqual(len(commands), built)
        self.assertEqual(commands, [["swift", "build", "--target", "AlbumistEngineTests-test-runner"]])

    def test_the_logs_are_those_of_every_part_of_ci(self):
        with contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertEqual(core_parts.main(["logs", "logs"]), 0)
        self.assertEqual(out.getvalue().split(), [f"logs/core-{part}.log" for part in core_parts.PARTS])
        with contextlib.redirect_stderr(io.StringIO()):
            for wrong in ([], ["test"], ["test", "nothing"], ["build", ""]):
                self.assertEqual(core_parts.main(wrong), 2)


def split(jobs):
    """The jobs of a run as GitHub lists them since 23.12.2026: the tests in a part, and the job of the old name, which only
    says whether all parts are green. While a part runs the sum is not there yet; a cancelled run ends it without a step."""
    listed = []
    for job in jobs:
        before, name, _ = (job.get("name") or "").partition(earlier_attempts.CORE_LINUX)
        if not name or before not in ("", "Tests / ") or job.get("conclusion") == "skipped":
            listed.append(job)
            continue
        steps, held = job.get("steps") or [], [s for s in job.get("steps") or [] if s["name"].startswith(owner_gate.LIMITS_HELD)]
        listed.append(dict(job, name=before + PART, id=job["id"] * 10, steps=[s for s in steps if s not in held]))
        if job.get("conclusion"):
            stopped = job["conclusion"] == "cancelled" and not any(s.get("conclusion") == "failure" for s in steps)
            green = job["conclusion"] == "success"
            listed.append(dict(job, steps=[] if stopped else [{"name": SUM, "conclusion": "success" if green else "failure"}] + held,
                               conclusion="cancelled" if stopped else "success" if green else "failure"))
    return listed


class InParts:
    """The same tests of a gate over the same runs, their core tests in parts: every decision stays what it was."""

    def setUp(self):
        super().setUp()
        whole = tue.fake_api

        def in_parts(runs, **more):
            api = whole(runs, **more)

            def call(path, **params):
                answer = api(path, **params)
                if not re.fullmatch(r"actions/runs/\d+/jobs", path):
                    return answer
                jobs = split(answer["jobs"])
                return {"total_count": len(jobs), "jobs": jobs}
            call.calls = api.calls
            return call
        patch = mock.patch.object(tue, "fake_api", in_parts)
        patch.start()
        self.addCleanup(patch.stop)

    def gate(self, *args, **more):
        *first, log = super().gate(*args, **more)
        return (*first, log.replace(PART, earlier_attempts.CORE_LINUX))


class SmallGateInParts(InParts, tsg.OwnerGateTests):
    def before(self, *args, **more):
        *first, log = super().before(*args, **more)
        return (*first, log.replace(PART, earlier_attempts.CORE_LINUX))


class OtherRunsInParts(tlg.OtherRunsTests):
    def look(self, others, *args, **more):
        if more.get("ci"):
            more["ci"] = {run: split(jobs) for run, jobs in more["ci"].items()}
        status, text = super().look({run: split(jobs) for run, jobs in others.items()}, *args, **more)
        return status, text


class OwnerGateInParts(InParts, tog.GateTests):
    def read(self, path):
        return super().read(path).replace(PART, earlier_attempts.CORE_LINUX)


class GreenOnlyFromTheSumTests(unittest.TestCase):
    """Before an upload: some parts green, one without a runner or still to come. split() above makes one part of a job; here the
    parts end differently (second check, 23.12.2026, M1)."""

    @staticmethod
    def job(number, name, conclusion, *steps):
        return {"id": number, "name": name, "conclusion": conclusion, "started_at": f"2026-12-23T22:0{number}:00Z",
                "completed_at": "2026-12-23T22:09:00Z", "steps": [{"name": step, "conclusion": conclusion} for step in steps]}

    def jobs(self, whole):
        listed = [self.job(1, PART, "success", "Build and test"), self.job(2, "Core tests, engine (Linux)", "failure")]
        return listed + ([self.job(3, earlier_attempts.CORE_LINUX, whole, SUM)] if whole else [])

    def test_a_green_part_alone_is_no_green(self):
        run = {"id": 5, "path": ".github/workflows/" + owner_gate.UI_FLOW, "head_sha": "a" * 40, "created_at": "2026-12-23T22:00:00Z"}
        verifier = mock.Mock(app=lambda sha: "app", linux_core=lambda sha: "tests")
        with mock.patch.object(owner_gate.ui_evidence, "tested_sha", lambda run: run["head_sha"]):
            for whole, state, greens in (("failure", "missing", set()), (None, "missing", set()), ("success", "green", {5})):
                found = owner_gate.linux_core_state([(run, self.jobs(whole))], "app", "tests", verifier)
                self.assertEqual((found["state"], found["greens"]), (state, greens), whole)

    def test_parts_without_their_sum_are_still_to_come(self):
        sha, held = "a" * 40, {"name": owner_gate.LIMITS_HELD + "b" * 40, "conclusion": "success"}
        ui = {"id": 5, "head_sha": sha, "head_branch": "claude/x"}
        ci = {"id": 6, "head_sha": sha, "event": "pull_request", "status": "in_progress", "head_repository": {"full_name": "owner/repo"},
              "created_at": "2026-12-23T22:00:00Z"}
        older = dict(ci, id=7, status="completed", created_at="2026-12-23T21:00:00Z")
        parts = [self.job(n, f"Core tests, {part} (Linux)", "success", "Build and test") for n, part in enumerate(core_parts.PARTS, 1)]
        whole = dict(self.job(9, earlier_attempts.CORE_LINUX, "success", SUM))
        whole["steps"] = whole["steps"] + [held]
        for newer, found in ((parts, None), (parts + [whole], 6)):
            listed = {6: newer, 7: parts + [whole]}
            with mock.patch.multiple(owner_gate.ui_evidence, tested_sha=lambda run: "b" * 40, list_runs=lambda *a, **k: [ci, older],
                                     job_list=lambda call, run: listed[run["id"]]), mock.patch.object(owner_gate, "hard_run", lambda jobs: True):
                run = owner_gate.load_in_pull_request(None, [(ui, [])], {"greens": {5}}, lambda commit: True,
                                                      dt.datetime(2026, 12, 23, 23, tzinfo=dt.timezone.utc))
            self.assertEqual(run and run["id"], found)


class LinuxGateInParts(unittest.TestCase):
    """Check runs of one commit, as GitHub lists them once the core tests run in parts (87828a0b, its two core tests split)."""

    def setUp(self):
        self.runs = [run for run in tlg.runs("87828a0b") if run["name"] != earlier_attempts.CORE_LINUX]
        for run in tlg.only("87828a0b", earlier_attempts.CORE_LINUX):
            self.runs += [dict(run, id=run["id"] + n, name=f"Core tests, {part} (Linux)") for n, part in enumerate(core_parts.PARTS)]
            self.runs.append(dict(run, id=run["id"] + 100))
        self.sums = sorted((run for run in self.runs if run["name"] == earlier_attempts.CORE_LINUX), key=lambda run: run["id"])
        self.parts = [run for run in self.runs if run["name"] == PART]

    def judged(self, changed):
        """The red names with these runs {id: what differs; None: not listed}."""
        listed = [dict(run, **(changed.get(run["id"]) or {})) for run in self.runs if changed.get(run["id"], run) is not None]
        return linux_gate.judge(listed)[0]

    def test_a_red_part_stops_the_macs_at_once(self):
        self.assertEqual((len(self.sums), len(self.parts)), (2, 2))
        self.assertEqual(self.judged({}), [])
        for part, whole in zip(sorted(self.parts, key=lambda run: run["id"]), self.sums):
            red = {part["id"]: {"conclusion": "failure"}}
            self.assertEqual(self.judged(red | {whole["id"]: None}), [PART])  # the other parts still run, no sum yet
            self.assertEqual(self.judged(red | {whole["id"]: {"conclusion": "failure"}}), [PART])

    def test_the_old_sum_does_not_count_while_a_part_runs_again(self):
        part, whole = self.parts[0], next(run for run in self.sums if run["check_suite"] == self.parts[0]["check_suite"])
        old = {whole["id"]: {"conclusion": "failure"}}
        self.assertEqual(self.judged(old | {part["id"]: {"status": "in_progress", "conclusion": None}}), [])
        self.assertEqual(self.judged(old), [])
        # A commit from before the parts has only the job itself.
        with_none = {run["id"]: None for run in self.runs if earlier_attempts.CORE_LINUX_PART.fullmatch(run["name"])}
        self.assertEqual(self.judged(old | with_none), [earlier_attempts.CORE_LINUX])

    def test_only_the_core_tests_means_their_parts_too(self):
        for name, code in ((PART, 1), ("SwiftLint", 0)):
            listed = [dict(run, conclusion="failure") if run["name"] == name else run for run in self.runs]
            with mock.patch.object(linux_gate, "check_runs", lambda sha: listed), contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(linux_gate.main(["--sha", "87828a0b", "--wait", "0", "--core-only"]), code)

    def test_the_names(self):
        for name, core in ((earlier_attempts.CORE_LINUX, True), (PART, True), ("Core tests, ${{ matrix.part }} (Linux)", True),
                           ("Core tests (macOS)", False), ("Stress and load tests (Linux)", False), ("Tests / " + PART, False),
                           (PART + " again", False), ("", False), (None, False)):
            self.assertEqual(earlier_attempts.of_core_linux(name), core, name)


if __name__ == "__main__":
    unittest.main()
