"""Unit tests for the owner build of testflight.yml (gate owner: the owner's word of 2.12.2026, E30-36) after the second
review of that evening (round 1): owner_gate.py (S1: no red of this app passes; S2: CI, Thread Sanitizer and the
Release smoke test of an earlier TestFlight run of this app; owner_accepts), the owner's words (K1) and the check job's
steps run with bash, the job conditions as a truth table (M1), the tag message, "Was testen" (K4) and daily_build.py
after an owner build (M2). Real runs: fixtures/owner (GitHub's answers for the daily build 55 with its red contrast and
for the owner build 57, which did not see it).

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import contextlib
import io
import itertools
import json
import os
import re
import subprocess
import sys
import tempfile
import types
import unittest
from datetime import datetime, timezone
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import daily_build  # noqa: E402
import owner_gate  # noqa: E402
import testflight_notes  # noqa: E402
import ui_evidence  # noqa: E402
import ui_groups  # noqa: E402
import upload_approval  # noqa: E402
# Their helpers, imported as modules: a test class imported by its name would run a second time in this file.
import test_ui_evidence as tue  # noqa: E402
import test_workflows as tw  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
FIXTURES = os.path.join(HERE, "fixtures", "owner")
TEXT = tw.read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))
yaml = tw.yaml
FLOW = yaml.safe_load(TEXT) if yaml else None
NO_YAML = "PyYAML is missing (it is on the hosted runners)"
EXPR = re.compile(r"\$\{\{(.*?)\}\}", re.S)
BASH = ["bash", "--noprofile", "--norc", "-eo", "pipefail", "-c"]  # GitHub's shell for run: on Linux

# The owner's words (K1). W19 has 19 characters without the spaces and 21 with them: the old check, which counted
# every character, let it through, and 25 spaces too.
W19 = "Sofort hochlade 2.12."
W20 = "Sofort hochladen 2.12."
SPACES = " " * 25
NO_DATE = "Bitte sofort hochladen, die Tests waren gruen"

_ENV = {}


def setUpModule():
    # The runs of test_ui_evidence.py belong to "owner/repo" (see there).
    _ENV["repository"] = os.environ.get("GITHUB_REPOSITORY")
    os.environ["GITHUB_REPOSITORY"] = "owner/repo"


def tearDownModule():
    if _ENV.get("repository") is None:
        os.environ.pop("GITHUB_REPOSITORY", None)
    else:
        os.environ["GITHUB_REPOSITORY"] = _ENV["repository"]


# ---------------------------------------------------------------------------------------------
# GitHub's side, as far as these tests need it


def value(expr, ctx):
    """An expression's value as GitHub writes it into env or a script: nothing for null, true or false, else text."""
    result = tw.gh_expr(expr.strip(), ctx)
    return "" if result is None else str(result).lower() if isinstance(result, bool) else str(result)


def render(text, ctx):
    return EXPR.sub(lambda match: value(match.group(1), ctx), str(text))


def holds(condition, ctx):
    """An if: with or without ${{ }}; the workflow is not cancelled."""
    text = str(condition).strip()
    match = EXPR.fullmatch(text)
    expr = (match.group(1) if match else text).replace("!cancelled()", "true").replace("always()", "true")
    return bool(tw.gh_expr(expr, ctx))


def outputs_of(path):
    """$GITHUB_OUTPUT as the runner reads it: name=value, or name<<DELIMITER, its lines, DELIMITER."""
    with open(path, encoding="utf-8") as f:
        lines = f.read().splitlines()
    found, i = {}, 0
    while i < len(lines):
        line = lines[i]
        equals, here = line.find("="), line.find("<<")
        if equals >= 0 and (here < 0 or equals < here):
            found[line[:equals]] = line[equals + 1:]
        elif here >= 0:
            end = lines.index(line[here + 2:], i + 1)
            found[line[:here]] = "\n".join(lines[i + 1:end])
            i = end
        i += 1
    return found


def step_of(job, name):
    return next(step for step in FLOW["jobs"][job]["steps"] if step.get("name") == name)


def needs_of(spec):
    needs = spec.get("needs") or []
    return [needs] if isinstance(needs, str) else list(needs)


def tag_message(gate, owner_word="", accepted="", ui_gate="", light=""):
    """The message of the tag step's own shell lines (gh is a stand-in: no tag yet, it prints what it would create)."""
    step = next(s for s in FLOW["jobs"]["tag"]["steps"] if "git/tags" in s.get("run", ""))
    stub = 'gh() { case "$*" in *git/ref/tags/*) return 1 ;; *) echo "gh $*" ;; esac; }\n'
    env = {"GATE": gate, "UI_GATE": ui_gate, "OWNER_WORD": owner_word, "ACCEPTED": accepted, "LIGHT": light, "TAG": "build-58",
           "GITHUB_RUN_NUMBER": "58", "GITHUB_SHA": "a" * 40, "GITHUB_RUN_ID": "1", "GITHUB_RUN_ATTEMPT": "1",
           "GITHUB_REPOSITORY": "o/r", "GITHUB_STEP_SUMMARY": os.devnull, "PATH": os.environ["PATH"], "LANG": "C.UTF-8"}
    out = subprocess.run(BASH + [stub + step["run"]], env=env, capture_output=True, text=True, check=True).stdout
    return out.split("Tagged aaaaaaa as build-58: ", 1)[1].strip()


# ---------------------------------------------------------------------------------------------
# Earlier runs (the API faked: test_ui_evidence.fake_api) on the test tree of test_ui_evidence.py (HEAD), whose
# full flow is the group "full"

CORE_KEY = ui_groups.core_fingerprint(tue.HEAD)
SMOKE_KEY = ui_groups.Groups(tue.HEAD).smoke_fingerprint()
LINUX_KEY = ui_groups.linux_core_fingerprint(tue.HEAD)
ALL_KEYS = {**tue.FPS, **tue.STRESS, ui_groups.CORE_GROUP: CORE_KEY, ui_groups.SMOKE_GROUP: SMOKE_KEY, "core-linux": LINUX_KEY}
THIS, SAME_APP, OTHER_APP, UNREADABLE = "a" * 40, "b" * 40, "c" * 40, "9" * 40
VERIFIER = tue.FakeVerifier({THIS: (tue.APP, ALL_KEYS), SAME_APP: (tue.APP, ALL_KEYS), OTHER_APP: ("f" * 64, {})})
# The jobs of CI, Thread Sanitizer and the Release smoke test in a TestFlight run, named as GitHub names them (a called
# workflow's jobs are "<its job in testflight.yml> / <its own job>"; fixtures/owner, run 46916890340), and the jobs of
# them that a TestFlight run skips.
TSAN_PARTS = tuple(f"Thread Sanitizer / Thread Sanitizer, {part} (Linux)" for part in ("whole engine", "all but the engine"))
# Its parts on 22. and 23.12.2026 (BEFUNDE Z402); "core" alone held every test before.
OLD_TSAN_PARTS = tuple(f"Thread Sanitizer / Thread Sanitizer, {part} (Linux)" for part in ("core", "engine", "engine libraries", "engine cases"))
MAC_CI, OLD_MAC_CI = "Tests / iOS build and tests (macOS, TestFlight)", "Tests / iOS build and tests (macOS)"
CHECK_JOBS = ("Tests / App rules and strings", "Tests / Core tests (Linux)", MAC_CI, *TSAN_PARTS, "Release build smoke test (UI)")
NOT_IN_TESTFLIGHT = ("Tests / SwiftLint", "Tests / Changes", OLD_MAC_CI,
                     "Thread Sanitizer / Thread Sanitizer, app unit tests (macOS)")
JOB_IDS = itertools.count(5000)


def expanded_names(job):
    """A job's names as GitHub shows them: one per entry of its matrix's include list when its name uses the matrix
    (sanitize.yml's Linux job since BEFUNDE Z302: "Thread Sanitizer, ${{ matrix.part }} (Linux)")."""
    name = job.get("name") or ""
    entries = ((job.get("strategy") or {}).get("matrix") or {}).get("include") or []
    if "${{ matrix." not in name or not entries:
        return [name]
    return [re.sub(r"\$\{\{ matrix\.(\w+) \}\}", lambda found: str(entry[found.group(1)]), name) for entry in entries]


def tf_job(name, conclusion="success", failed="Run the tests", attempt=1):
    """One job of a TestFlight run. When it did not pass, its step `failed` did not (a cancel or a time limit stops the
    running step: cancelled) and the steps after it were skipped; failed=None: it ended before any step."""
    steps, after = [], False
    if conclusion != "skipped" and failed is not None:
        for name_of_step in ("Set up job", "Run the tests", "Complete job"):
            state = "skipped" if after else "success"
            if conclusion != "success" and name_of_step == failed:
                state, after = ("cancelled" if conclusion in ("cancelled", "timed_out") else "failure"), True
            steps.append({"name": name_of_step, "conclusion": state,
                          "started_at": None if state == "skipped" else "2026-11-19T11:00:00Z"})
    short = name.split(" / ")[-1].split(" ")[0].lower()
    return {"id": next(JOB_IDS), "name": name, "conclusion": conclusion, "status": "completed", "run_attempt": attempt,
            "started_at": "2026-11-19T11:00:00Z", "completed_at": "2026-11-19T11:30:00Z", "steps": steps,
            "html_url": f"https://example/job/{short}"}


def tf_run(run_id=3, sha=THIS, changed=None, extra=(), but=()):
    """A TestFlight run in which CI, Thread Sanitizer and the Release smoke test passed, except the jobs in `changed`
    ({name: conclusion, or (conclusion, the step that did not pass)}) and without the jobs `but`."""
    jobs = []
    for name in CHECK_JOBS + NOT_IN_TESTFLIGHT:
        spec = (changed or {}).get(name, "success" if name in CHECK_JOBS else "skipped")
        conclusion, failed = spec if isinstance(spec, tuple) else (spec, "Run the tests")
        jobs.append(tf_job(name, conclusion, failed))
    jobs = [job for job in jobs if job["name"] not in but] + list(extra)
    return tue.run(run_id, sha, jobs, workflow="testflight.yml")


with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "earlier", "core-linux-newer-push.json"),
          encoding="utf-8") as _file:
    NEWER_PUSH = json.load(_file)


def linux_job(conclusion="success", failed="Build and test", job_id=990, attempt=1):
    """"Core tests (Linux)" of ui.yml; when it did not pass, its step `failed` did not and the later ones were skipped,
    except "Time limits reported", which always runs."""
    steps, after = [], False
    for step in ("Set up job", "Install SQLite headers", "Build the core and its tests", "Build and test", "Time limits reported"):
        red = conclusion != "success" and step == failed or after and failed == "Install SQLite headers" and step == "Time limits reported"
        steps.append({"name": step, "started_at": "2026-11-19T11:00:00Z",
                      "conclusion": "failure" if red else "skipped" if after and step != "Time limits reported" else "success"})
        after = after or red
    return {"id": job_id, "name": "Core tests (Linux)", "conclusion": conclusion, "status": "completed", "run_attempt": attempt,
            "started_at": "2026-11-19T11:00:00Z", "completed_at": "2026-11-19T11:30:00Z", "steps": steps, "runner_id": 5,
            "html_url": "https://example/job/core-linux"}


def ui_run(run_id=1, groups=tuple(tue.NAMES), core="success", sha=THIS, linux="success"):
    """A UI run with every group in `groups` green and core-macos ending `core`, "Core tests (Linux)" `linux` (None: no
    such job)."""
    jobs = [tue.job(group, job_id=run_id * 100 + i) for i, group in enumerate(groups)]
    if core:
        failed = None if core == "success" else ui_evidence.CORE_TEST_STEPS[0]
        jobs.append(tue.core_job(core, tests=CORE_KEY, job_id=run_id * 100 + 50, failed=failed))
    return tue.run(run_id, sha, jobs + ([linux_job(linux, job_id=run_id * 100 + 60)] if linux else []))


def stress_run(run_id=2, conclusion="success"):
    return tue.run(run_id, THIS, [tue.stress_job(conclusion, conclusion, job_id=run_id * 100, end="2026-11-19T13:00:00Z")],
                   workflow="ui-stress.yml")


def smoke_job(job_id=950):
    """A red smoke test of a draft for this app and its smoke test code."""
    return dict(tue.job("full", "failure", "failure", job_id=job_id, end="2026-11-19T13:00:00Z"),
                name=f"UI smoke test [smoke app {tue.APP[:12]} tests {SMOKE_KEY[:12]}]")


# The real runs (fixtures/owner): their keys are those of commit 459c024f (app 87a0f9f964b7). They go on the test tree:
# flow-full as full, contrast as small, the stress pass as itself; any other key in them is an error of the fixture.
REAL_APP = "87a0f9f964b7"
REAL_KEYS = {("flow-full", "99b67379e53d"): ("full", tue.FPS["full"]),
             ("contrast", "654a3f520c6d"): ("small", tue.FPS["small"]),
             ("stress-10000-15", "68688f130a79"): ("stress-10000-15", tue.STRESS["stress-10000-15"])}
KEY = re.compile(r"\[(\S+) app ([0-9a-f]{12}) tests ([0-9a-f]{12})\]")


def real_run(name):
    with open(os.path.join(FIXTURES, name), encoding="utf-8") as f:
        data = json.load(f)

    def put(match):
        group, app, tests = match.groups()
        assert app == REAL_APP, match.group(0)
        new, key = REAL_KEYS[(group, tests)]
        return f"[{new} app {tue.APP[:12]} tests {key[:12]}]"
    return data["run"], [dict(job, name=KEY.sub(put, job["name"])) for job in data["jobs"]]


class FilesTestCase(unittest.TestCase):
    """$GITHUB_OUTPUT and $GITHUB_STEP_SUMMARY in a folder of their own, and an empty report-only list (the real one
    changes with the findings)."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.output, self.summary = os.path.join(folder.name, "out"), os.path.join(folder.name, "summary")
        empty = os.path.join(folder.name, "ui-report-only.json")
        with open(empty, "w", encoding="utf-8") as f:
            json.dump({"entries": []}, f)
        for patcher in (mock.patch.dict(os.environ, {"GITHUB_OUTPUT": self.output, "GITHUB_STEP_SUMMARY": self.summary}),
                        mock.patch.object(ui_evidence, "REPORT_ONLY_FILE", empty)):
            patcher.start()
            self.addCleanup(patcher.stop)

    def read(self, path):
        if not os.path.exists(path):
            return ""
        with open(path, encoding="utf-8") as f:
            return f.read()

    def outputs(self):
        return outputs_of(self.output) if os.path.exists(self.output) else {}

    def fresh(self):
        for path in (self.output, self.summary):
            if os.path.exists(path):
                os.remove(path)


# ---------------------------------------------------------------------------------------------
# K1: the owner's words


class WordsTests(FilesTestCase):
    def words(self, gate, word="", accepts=""):
        self.fresh()
        with contextlib.redirect_stdout(io.StringIO()) as log:
            code = owner_gate.words({"GATE": gate, "OWNER_WORD": word, "OWNER_ACCEPTS": accepts})
        return code, log.getvalue(), self.outputs()

    def test_the_words_of_these_tests(self):
        self.assertEqual([len("".join(w.split())) for w in (W19, W20, SPACES)], [19, 20, 0])
        self.assertGreaterEqual(min(len(W19), len(SPACES)), owner_gate.WORDS_MIN)

    def test_the_owner_build_needs_his_words(self):
        for word, problem in ((W20, ""), ("  " + W20 + " ", ""), ("", "fewer than 20"), (W19, "fewer than 20"),
                              (SPACES, "fewer than 20"), ("   " + W19 + "   ", "fewer than 20"), (NO_DATE, "no date"),
                              (W20 + "\n::error::injected", "control character"),
                              (W20.replace(" ", "\t"), "control character")):
            with self.subTest(word=word):
                code, log, out = self.words("owner", word)
                if not problem:
                    self.assertEqual((code, out), (0, {"words": W20}), log)
                    self.assertTrue(log.startswith("::notice title=Owner's words::checked"), log)
                    self.assertIn(f"### The owner's words (owner build, no new test in this run): {W20}\n",
                                  self.read(self.summary))
                else:
                    self.assertEqual((code, out), (1, {}), log)
                    self.assertTrue(log.startswith("::error title=Owner's words::the words in owner_word do not hold: "))
                    self.assertIn(problem, log)
                    self.assertEqual(log.count("\n"), 1, log)  # one line: a line break in them starts no command

    def test_dates(self):
        for text, date in (("am 2.12.", True), ("am 2.12.2026", True), ("am 02.12.26", True), ("2026-12-02", True),
                           ("am 29.2.", True), ("am 2.12 um", False), ("am 31.2.", False), ("Version 1.2.3", False),
                           ("2026-13-02", False), ("12.2026", False), ("um 10.30 Uhr", False)):
            with self.subTest(text=text):
                self.assertEqual(owner_gate.has_date(text), date)

    def test_the_fast_gate(self):
        # Without words its path check applies (the next step); with words they must hold, and the run says so.
        self.assertEqual(self.words("fast", ""), (0, "", {}))
        code, log, out = self.words("fast", W20)
        self.assertEqual((code, out), (0, {"words": W20}))
        self.assertEqual(log, f"::warning title=Fast gate by the owner's word::path check not applied: {W20}\n")
        self.assertIn(f"### Fast gate by the owner's word (path check not applied): {W20}\n", self.read(self.summary))
        for word in (W19, SPACES, NO_DATE):
            with self.subTest(word=word):
                self.assertEqual(self.words("fast", word)[0], 1)

    def test_the_other_gates_and_owner_accepts(self):
        for gate in ("big", "small"):
            code, log, out = self.words(gate, W20)
            self.assertEqual((code, out), (0, {}))
            self.assertTrue(log.startswith("::notice title=Owner's words::owner_word is for the gate fast or owner"))
        for gate in ("big", "small", "fast", ""):
            with self.subTest(gate=gate):
                code, log, _ = self.words(gate, W20, "contrast")
                self.assertEqual(code, 1)
                self.assertIn("::error title=Owner accepts::owner_accepts is for the gate owner only", log)
        # With the gate owner, what its words name is judged by the gate (GateTests).
        self.assertEqual(self.words("owner", W20, "contrast ci")[0], 0)
        self.assertEqual(owner_gate.accepts_of(" device, ci;tsan  ci "), ["device", "ci", "tsan"])


@unittest.skipIf(yaml is None, NO_YAML)
class CheckJobTests(unittest.TestCase):
    """The check job's steps from "Choose the gate" on, run with bash as GitHub runs them: env from their expressions,
    their if:, outputs through $GITHUB_OUTPUT, the next steps skipped after a red one. owner_gate.py runs for real;
    fast_gate.py check (it needs the build tags) is a stand-in that says it ran."""

    STEPS = ("Choose the gate", "The owner's words checked", "Fast gate allowed for these changes")
    FAST_GATE = 'python3() { echo "FAST_GATE_CHECK $*"; }\n'

    def check(self, gate, word="", accepts=""):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        job = FLOW["jobs"]["check"]
        names = [step.get("name") for step in job["steps"]]
        # The job's last steps, in this order. The two after them have no output that opens anything: whether the archive is there
        # (Z807, test_archive_early.py) can only stop the build, and the last one (A189) asks what a small light build may leave out.
        self.assertEqual(names[names.index(self.STEPS[0]):], [*self.STEPS, "Upload archive there or on its way", "Core tests of this app before"])
        ctx = {"inputs": {"gate": gate, "ui_groups": "", "owner_word": word, "owner_accepts": accepts},
               "steps": {}, "github": {"ref": "refs/heads/main", "run_number": 58}, "vars": {}}
        results, failed = {}, False
        for n, name in enumerate(self.STEPS):
            step = job["steps"][names.index(name)]
            if failed or ("if" in step and not holds(step["if"], ctx)):
                results[name] = ("skipped", "")
                continue
            output = os.path.join(folder.name, f"output-{n}")
            open(output, "w").close()
            env = {key: render(text, ctx) for key, text in (step.get("env") or {}).items()}
            env.update(PATH=os.environ["PATH"], LANG="C.UTF-8", GITHUB_OUTPUT=output,
                       GITHUB_STEP_SUMMARY=os.path.join(folder.name, "summary"))
            script = (self.FAST_GATE if "fast_gate.py" in step["run"] else "") + render(step["run"], ctx)
            proc = subprocess.run(BASH + [script], cwd=ROOT, env=env, capture_output=True, text=True)
            results[name] = ("success" if proc.returncode == 0 else "failure", proc.stdout + proc.stderr)
            failed = failed or proc.returncode != 0
            if step.get("id"):
                ctx["steps"][step["id"]] = {"outputs": outputs_of(output)}
        outputs = {key: render(text, ctx) for key, text in job["outputs"].items()}
        return results, outputs, "failure" if failed else "success"

    def test_the_gate_owner(self):
        # (words, Choose the gate, the words step). The words step stops what the old check let through, and with it
        # the job: then neither the UI gate nor the upload runs (M1, OwnerConditionTests). Its outputs say gate=owner
        # all the same, as GitHub keeps the outputs of a failed job.
        for word, choose, words in (("", "failure", "skipped"), (W19, "success", "failure"), (W20, "success", "success"),
                                    (SPACES, "success", "failure"), (NO_DATE, "success", "failure")):
            with self.subTest(word=word):
                results, outputs, job = self.check("owner", word)
                self.assertEqual([results[step][0] for step in self.STEPS], [choose, words, "skipped"], results)
                self.assertEqual(job, "success" if words == "success" else "failure")
                self.assertEqual(outputs["owner_word"], W20 if words == "success" else "")
                self.assertEqual(outputs["gate"], "owner" if choose == "success" else "")

    def test_the_gate_fast(self):
        # Without words fast_gate.py checks the paths; with words that hold it yields and says so; with words that do
        # not hold the job fails before it.
        for word, words, fast in (("", "success", "path check"), (W19, "failure", "skipped"),
                                  (W20, "success", "yields"), (SPACES, "failure", "skipped"),
                                  (NO_DATE, "failure", "skipped")):
            with self.subTest(word=word):
                results, outputs, job = self.check("fast", word)
                self.assertEqual(results["Choose the gate"][0], "success")
                self.assertEqual(results["The owner's words checked"][0], words, results)
                state, log = results["Fast gate allowed for these changes"]
                self.assertEqual(state, "skipped" if fast == "skipped" else "success", results)
                self.assertEqual("FAST_GATE_CHECK .github/scripts/fast_gate.py check" in log, fast == "path check", log)
                self.assertEqual("Path check not applied: the owner's words" in log, fast == "yields", log)
                self.assertEqual(job, "failure" if fast == "skipped" else "success")
                self.assertEqual(outputs["owner_word"], W20 if fast == "yields" else "")

    def test_the_gates_big_and_small(self):
        for gate in ("big", "small"):
            with self.subTest(gate=gate):
                results, outputs, job = self.check(gate, W20)
                self.assertEqual((job, outputs["owner_word"], outputs["gate"]), ("success", "", gate))
                results, outputs, job = self.check(gate, "", "contrast")
                self.assertEqual(results["The owner's words checked"][0], "failure")
                self.assertEqual(job, "failure")

    def test_the_words_are_never_code(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        marker = os.path.join(folder.name, "ran")
        word = f"Sofort $(touch {marker}) `touch {marker}` ${{HOME}} 2.12.2026"
        results, outputs, job = self.check("owner", word)
        self.assertEqual((job, outputs["owner_word"]), ("success", word), results)
        self.assertIn(f"on the owner's word: {word}): no new test", tag_message("owner", outputs["owner_word"]))
        self.assertFalse(os.path.exists(marker))


# ---------------------------------------------------------------------------------------------
# S1 and S2: the gate


class GateTests(FilesTestCase):
    """owner_gate.py gate on earlier runs: each of its lines green and red."""

    def gate(self, runs, accepts="", fail=False):
        self.fresh()
        call = tue.fake_api(runs, fail=fail)
        with contextlib.redirect_stdout(io.StringIO()) as log:
            code = owner_gate.gate(None, accepts, must="full", stress="10000-15", call=call, verifier=VERIFIER,
                                   tree=tue.HEAD, now=tue.NOW)
        self.calls = call.calls
        return code, log.getvalue()

    def green(self):
        return [ui_run(), stress_run(), tf_run()]

    def test_everything_green(self):
        code, log = self.gate(self.green())
        self.assertEqual(code, 0, log)
        self.assertNotIn("::error", log)
        self.assertNotIn("::warning", log)
        self.assertEqual(self.outputs(), {
            "text": "UI groups (owner build, no new test in this run; must be green: full, stress pass 10000-15): "
                    "device reused from run 1 (aaaaaaa); full reused from run 1 (aaaaaaa); other reused from run 1 "
                    "(aaaaaaa); small reused from run 1 (aaaaaaa); stress-10000-15 reused from run 2 (aaaaaaa); "
                    "core-macos green in run 1; core-linux green in run 1; ci green in run 3 (aaaaaaa); tsan green in run 3 (aaaaaaa); "
                    "release-smoke green in run 3 (aaaaaaa)",
            "accepted": ""})
        summary = self.read(self.summary)
        self.assertTrue(summary.splitlines()[0].endswith("stress pass 10000-15): green"), summary)
        for word, job in (("ci", "Tests"), ("tsan", "Thread Sanitizer"), ("release-smoke", "Release build smoke test (UI)")):
            self.assertIn(f"| {word} ({job}) | green | [run 3]", summary)

    def test_a_red_group_of_this_app_blocks_unless_the_owner_accepts_it(self):
        # S1: build 57 took flow-full and the stress pass and passed a red contrast without a word (RealRunsTests).
        red = tue.run(4, THIS, [tue.job("device", "failure", "failure", job_id=901, end="2026-11-19T13:00:00Z")])
        code, log = self.gate(self.green() + [red])
        self.assertEqual(code, 1)
        self.assertIn("::error title=UI device::red for this app and this test code in https://example/job/device. A red "
                      "test is never passed silently: fix it, or the owner names device in owner_accepts\n", log)
        self.assertTrue(self.read(self.summary).splitlines()[0].endswith("NOT green"))
        code, log = self.gate(self.green() + [red], "device")
        self.assertEqual(code, 0, log)
        self.assertEqual(self.outputs()["accepted"], "device")
        self.assertIn("::warning title=Accepted on the owner's word%3A device::red for this app and this test code in "
                      "https://example/job/device; owner_accepts, not green\n", log)
        self.assertIn("stress pass 10000-15): accepted on the owner's word, not green: device (red); full reused",
                      self.outputs()["text"])
        self.assertIn("- device (red for this app and this test code in https://example/job/device)", self.read(self.summary))

    def test_a_red_with_other_test_code_does_not_block(self):
        # decide_mode: only a red under this tree's key of the group counts.
        older = tue.run(4, SAME_APP, [tue.job("other", "failure", "failure", job_id=902, tests=tue.TEST_ONLY_FPS["other"])])
        self.assertNotEqual(tue.TEST_ONLY_FPS["other"], tue.FPS["other"])
        code, log = self.gate(self.green() + [older])
        self.assertEqual(code, 0, log)

    def test_missing_groups_are_named_and_do_not_block(self):
        runs = [ui_run(groups=("full",)), stress_run(), tf_run()]
        code, log = self.gate(runs)
        self.assertEqual(code, 0, log)
        self.assertIn("::notice title=Owner gate::no result for this app and their test code (not checked, they do not "
                      "block an owner build): device other small\n", log)
        self.assertIn("No result for this app and their test code (not checked; they do not block an owner build): "
                      "device, other, small.", self.read(self.summary))
        self.assertTrue(self.outputs()["text"].endswith("; no result: device other small"))
        # Nothing red there: naming one of them accepts nothing (a typo?).
        code, log = self.gate(runs, "device")
        self.assertEqual(code, 1)
        self.assertIn("::error title=Owner accepts::owner_accepts names device, but for this app it is neither red nor "
                      "missing a needed green: nothing to accept (a typo?)", log)

    def test_the_full_flow_and_the_stress_pass_are_never_accepted(self):
        red_full = tue.run(4, THIS, [tue.job("full", "failure", "failure", job_id=903, end="2026-11-19T13:00:00Z")])
        code, log = self.gate(self.green() + [red_full])
        self.assertEqual(code, 1)
        self.assertIn("::error title=UI full::red for this app and this test code in https://example/job/full: the owner "
                      "build stands on its green, which no word can replace", log)
        code, log = self.gate([ui_run(groups=("device", "other", "small")), stress_run(), tf_run()])
        self.assertEqual(code, 1)
        self.assertIn("::error title=UI full::no green full result for this app and this test code", log)
        code, log = self.gate([ui_run(), tf_run()])
        self.assertEqual(code, 1)
        self.assertIn("::error title=UI stress-10000-15::no green full result for this app and this test code", log)
        red_stress = tue.run(5, THIS, [tue.stress_job("failure", "failure", job_id=905, end="2026-11-19T14:00:00Z")],
                             workflow="ui-stress.yml")
        code, log = self.gate(self.green() + [red_stress])
        self.assertEqual(code, 1)
        self.assertIn("::error title=UI stress-10000-15::red for this app and this test code", log)
        for words, problem in (("full", "full cannot be accepted: the owner build stands on its green for this app"),
                               ("stress", "stress: the stress pass cannot be accepted"),
                               ("stress-10000-15", "stress-10000-15: the stress pass cannot be accepted"),
                               ("smoke", "smoke: a red smoke test cannot be accepted: it runs the full flow"),
                               ("devise", "'devise' is no word owner_accepts knows (a typo?); it knows: device other "
                                          "small core-macos core-linux ci tsan release-smoke")):
            with self.subTest(words=words):
                code, log = self.gate(self.green() + [red_full], words)
                self.assertEqual(code, 1)
                self.assertIn(f"::error title=Owner accepts::{problem}", log)
                self.assertEqual(self.calls, [])  # refused before any result is read

    def test_a_red_smoke_test_of_this_app_blocks(self):
        code, log = self.gate(self.green() + [tue.run(6, THIS, [smoke_job()])])
        self.assertEqual(code, 1)
        self.assertIn("::error title=UI smoke test::red for this app and its smoke test code in", log)

    def test_core_macos(self):
        runs = [ui_run(core=None), tue.run(7, THIS, [tue.core_job("failure", tests=CORE_KEY, job_id=907,
                                                                  failed=ui_evidence.CORE_TEST_STEPS[0])]),
                stress_run(), tf_run()]
        code, log = self.gate(runs)
        self.assertEqual(code, 1)
        self.assertIn(f"::error title={ui_groups.CORE_JOB}::red for this app and its core test code in "
                      "https://example/job/core: fix it, or the owner names core-macos in owner_accepts", log)
        code, log = self.gate(runs, "core-macos")
        self.assertEqual(code, 0, log)
        self.assertEqual(self.outputs()["accepted"], "core-macos")
        self.assertIn("accepted on the owner's word, not green: core-macos (red)", self.outputs()["text"])
        # No result: named, not blocking, and nothing to accept.
        code, log = self.gate([ui_run(core=None), stress_run(), tf_run()])
        self.assertEqual(code, 0, log)
        self.assertTrue(self.outputs()["text"].endswith("; no result: core-macos"))
        self.assertEqual(self.gate([ui_run(core=None), stress_run(), tf_run()], "core-macos")[0], 1)

    def test_an_old_red_of_core_macos_blocks_until_its_key_now_is_green(self):
        # A176 (22.12.2026): the core tests left core-macos and its key, so a red from before stands under another key
        # (run 51105347887: core tests a83350ce55fe, the same app). It is not "no result".
        old = tue.run(7, THIS, [tue.core_job("failure", tests="a83350ce55fe" + "0" * 52, job_id=907, old_core_tests=True,
                                             failed="Core tests (macOS), hard limits")])
        runs = [ui_run(core=None), old, stress_run(), tf_run()]
        code, log = self.gate(runs)
        self.assertEqual(code, 1)
        self.assertIn(f"::error title={ui_groups.CORE_JOB}::red for this app with older test code in https://example/job/core, "
                      "and not green since for its test code now", log)
        code, log = self.gate(runs, "core-macos")
        self.assertEqual((code, self.outputs()["accepted"]), (0, "core-macos"), log)
        self.assertIn("core-macos (red with older test code)", self.outputs()["text"])
        code, log = self.gate([ui_run()] + runs[1:])  # green for its test code now: fixed
        self.assertEqual(code, 0, log)

    def test_a_red_of_the_core_tests_on_linux_blocks_unless_accepted(self):
        # Second review of A176, S1: the core tests' only place before the merge. Its job has no key in its name.
        for sha, doubt in ((THIS, ""), (SAME_APP, ""), (UNREADABLE, ", commit not readable here (may be this app)")):
            with self.subTest(sha=sha):
                runs = self.green() + [tue.run(7, sha, [linux_job("failure", job_id=907)])]
                code, log = self.gate(runs)
                self.assertEqual(code, 1, log)
                self.assertIn("::error title=Owner gate%3A Core tests (Linux)::red in a UI run of this app: Core tests (Linux): failure "
                              f"in Build and test (run 7, {sha[:7]}{doubt}; https://example/job/core-linux). A red test is never "
                              "passed silently: fix it, or the owner names core-linux in owner_accepts\n", log)
                self.assertIn("| core-linux (Core tests (Linux) of the UI runs) | RED | [run 1]", self.read(self.summary))
                code, log = self.gate(runs, "core-linux")
                self.assertEqual((code, self.outputs()["accepted"]), (0, "core-linux"), log)
        # Stopped by its time limit, and red in attempt 1 under a green attempt 2: red as well.
        for jobs in ([dict(linux_job("failure"), conclusion="cancelled")], [linux_job("failure"), dict(linux_job(attempt=2, job_id=991), completed_at="2026-11-19T13:00:00Z")]):
            self.assertEqual(self.gate(self.green() + [tue.run(7, THIS, jobs)])[0], 1)

    def test_a_red_on_linux_that_says_nothing_about_this_app_does_not_block(self):
        cases = {
            "another app": tue.run(7, OTHER_APP, [linux_job("failure")]),
            "a missing download": tue.run(7, THIS, [linux_job("failure", failed="Install SQLite headers")]),
            "no runner": tue.run(7, THIS, [dict(linux_job("cancelled"), steps=[], runner_id=0)]),
            "skipped": tue.run(7, THIS, [dict(linux_job("skipped"), steps=[])]),
            # Round 2 (B): a newer push stopped it in its build, GitHub's own answer (job 157977809907).
            "a newer push": tue.run(7, THIS, [NEWER_PUSH]),
        }
        for what, run in cases.items():
            with self.subTest(what=what):
                code, log = self.gate(self.green() + [run])
                self.assertEqual(code, 0, log)
        # Never tested in a UI run: named, as a missing group is (CI's own core tests are required anyway: the word ci).
        code, log = self.gate([ui_run(linux=None), stress_run(), tf_run()])
        self.assertEqual(code, 0, log)
        self.assertTrue(self.outputs()["text"].endswith("; no result: core-linux"), self.outputs()["text"])

    def test_a_red_with_other_core_tests_blocks_only_without_a_green_since(self):
        verifier = tue.FakeVerifier(dict(VERIFIER.commits, **{"d" * 40: (tue.APP, dict(ALL_KEYS, **{"core-linux": "0" * 64}))}))
        with mock.patch.dict(globals(), {"VERIFIER": verifier}):
            code, log = self.gate(self.green() + [tue.run(7, "d" * 40, [linux_job("failure")])])
        self.assertEqual(code, 0, log)
        self.assertIn("with other core tests: Core tests (Linux): failure in Build and test (run 7, ddddddd", self.read(self.summary))
        # No green for the core tests now: it blocks, as an older red of core-macos does (round 2, D).
        runs = [ui_run(linux=None), stress_run(), tf_run(), tue.run(7, "d" * 40, [linux_job("failure")])]
        with mock.patch.dict(globals(), {"VERIFIER": verifier}):
            code, log = self.gate(runs)
            self.assertEqual(code, 1, log)
            self.assertIn("::error title=Owner gate%3A Core tests (Linux)::red in a UI run of this app with other core tests: ", log)
            code, log = self.gate(runs, "core-linux")
        self.assertEqual(code, 0, log)
        self.assertIn("core-linux (red with other core tests)", self.outputs()["text"])

    def test_a_red_of_ci_tsan_or_the_release_smoke_test_blocks_unless_accepted(self):
        # S2: a TestFlight run of this app with a red outside the machinery.
        for word, job, title in (("ci", "Tests / Core tests (Linux)", "Tests"),
                                 ("tsan", TSAN_PARTS[1], "Thread Sanitizer"),
                                 ("release-smoke", "Release build smoke test (UI)", "Release build smoke test (UI)")):
            with self.subTest(word=word):
                runs = self.green() + [tf_run(4, changed={job: "failure"})]
                code, log = self.gate(runs)
                self.assertEqual(code, 1)
                self.assertIn(f"::error title=Owner gate%3A {title}::red in a TestFlight run of this app: {job}: failure "
                              f"in Run the tests (run 4, aaaaaaa; https://example/job/", log)
                self.assertIn(f"unless the owner names {word} in owner_accepts\n", log)
                self.assertIn(f"| {word} ({title}) | RED | [run 3]", self.read(self.summary))
                code, log = self.gate(runs, word)
                self.assertEqual(code, 0, log)
                self.assertEqual(self.outputs()["accepted"], word)
                self.assertIn(f"accepted on the owner's word, not green: {word} (red)", self.outputs()["text"])

    def test_a_red_stays_red_after_a_rerun_and_a_stopped_test_is_red(self):
        core = "Tests / Core tests (Linux)"
        rerun = tf_jobs_with(core, "failure") + [tf_job(core, attempt=2)]
        for runs, why in (([tue.run(4, THIS, rerun, workflow="testflight.yml")], "failure in Run the tests"),
                          ([tf_run(4, changed={core: ("timed_out", "Run the tests")})], "timed_out in Run the tests"),
                          ([tf_run(4, changed={core: ("cancelled", "Run the tests")})], "cancelled in Run the tests")):
            with self.subTest(why=why):
                code, log = self.gate(self.green() + runs)
                self.assertEqual(code, 1)
                self.assertIn(f"red in a TestFlight run of this app: {core}: {why} (run 4", log)

    def test_the_machinery_and_a_job_that_never_started_are_no_red(self):
        core = "Tests / Core tests (Linux)"
        for changed in ({core: ("failure", "Set up job")}, {core: ("cancelled", None)}):
            with self.subTest(changed=changed):
                code, log = self.gate(self.green() + [tf_run(4, changed=changed)])
                self.assertEqual(code, 0, log)
                # Nor are they a green: without run 3 nothing stands for CI.
                code, log = self.gate([ui_run(), stress_run(), tf_run(4, changed=changed)])
                self.assertEqual(code, 1)
                self.assertIn("::error title=Owner gate%3A Tests::no green in a TestFlight run whose commit has this app. "
                              "Needed for an owner build, unless the owner names ci in owner_accepts", log)

    def test_every_part_of_the_thread_sanitizer_must_be_green(self):
        # BEFUNDE Z302, Z402 and Z444: sanitize.yml runs its tests in jobs beside each other. Each is named since E30-121
        # (23.12.2026, the audit's BUG-3): before, a run without one of them counted as green when the others were.
        missing = "::error title=Owner gate%3A Thread Sanitizer::no green in a TestFlight run whose commit has this app"
        for part in TSAN_PARTS:
            with self.subTest(part=part):
                code, log = self.gate(self.green() + [tf_run(4, changed={part: "failure"})])
                self.assertEqual(code, 1)
                self.assertIn("::error title=Owner gate%3A Thread Sanitizer::red in a TestFlight run of this app: "
                              f"{part}: failure in Run the tests (run 4", log)
                # Stopped before its tests (a runner lost), left out or not there: no red, but no green either.
                for run in (tf_run(changed={part: ("cancelled", None)}), tf_run(changed={part: "skipped"}), tf_run(but=(part,))):
                    code, log = self.gate([ui_run(), stress_run(), run])
                    self.assertEqual(code, 1)
                    self.assertIn(missing, log)
        # A run from before Z444: its "engine" was only a part of the engine. On the safe side no green, also when all four are;
        # a red one still blocks.
        old = tf_run(but=TSAN_PARTS, extra=[tf_job(part) for part in OLD_TSAN_PARTS])
        code, log = self.gate([ui_run(), stress_run(), old])
        self.assertEqual(code, 1)
        self.assertIn(missing, log)
        self.assertEqual(self.gate([ui_run(), stress_run(), old], accepts="tsan")[0], 0)
        old = tf_run(4, but=TSAN_PARTS, extra=[tf_job(OLD_TSAN_PARTS[3], "failure")])
        code, log = self.gate(self.green() + [old])
        self.assertEqual(code, 1)
        self.assertIn(f"red in a TestFlight run of this app: {OLD_TSAN_PARTS[3]}: failure in Run the tests (run 4", log)

    def test_the_mac_job_of_ci_under_its_name_in_a_testflight_run_and_the_one_before(self):
        # Since E30-121 (23.12.2026) the Mac job of a TestFlight run has a name of its own; the plain one is left out there.
        self.assertEqual(self.gate(self.green())[0], 0)
        old = tf_run(changed={OLD_MAC_CI: "success"}, but=(MAC_CI,))
        code, log = self.gate([ui_run(), stress_run(), old])
        self.assertEqual(code, 0, log)
        missing = "::error title=Owner gate%3A Tests::no green in a TestFlight run whose commit has this app"
        for name, run in (("neither", tf_run(but=(MAC_CI,))), ("stopped", tf_run(changed={MAC_CI: ("cancelled", None)}))):
            with self.subTest(name=name):
                code, log = self.gate([ui_run(), stress_run(), run])
                self.assertEqual(code, 1)
                self.assertIn(missing, log)
        # The Mac job runs beside the Linux tests: its green never stands for theirs, nor for the app rules.
        for other in ("Tests / Core tests (Linux)", "Tests / App rules and strings"):
            for change in ("failure", ("cancelled", None), ("skipped", None), "missing"):
                with self.subTest(job=other, change=change):
                    run = (tf_run(but=(other,)) if change == "missing" else
                           tf_run(changed={other: change, MAC_CI: "success"}))
                    self.assertEqual(self.gate([ui_run(), stress_run(), run])[0], 1)
        code, log = self.gate(self.green() + [tf_run(4, changed={MAC_CI: "failure"})])
        self.assertEqual(code, 1)
        self.assertIn(f"::error title=Owner gate%3A Tests::red in a TestFlight run of this app: {MAC_CI}: failure", log)

    def test_only_this_app_counts_and_in_doubt_a_green_does_not(self):
        core = "Tests / Core tests (Linux)"
        # Another app's run: its green does not stand for this app, its red does not block it.
        code, log = self.gate([ui_run(), stress_run(), tf_run(3, OTHER_APP)])
        self.assertEqual(code, 1)
        for word, title in (("ci", "Tests"), ("tsan", "Thread Sanitizer"), ("release-smoke", "Release build smoke test (UI)")):
            self.assertIn(f"::error title=Owner gate%3A {title}::no green in a TestFlight run whose commit has this app", log)
        code, log = self.gate([ui_run(), stress_run(), tf_run(3, OTHER_APP)], "ci tsan release-smoke")
        self.assertEqual(code, 0, log)
        self.assertIn("accepted on the owner's word, not green: ci (no green), tsan (no green), release-smoke (no green)",
                      self.outputs()["text"])
        self.assertEqual(self.gate(self.green() + [tf_run(4, OTHER_APP, changed={core: "failure"})])[0], 0)
        # A commit git cannot read may be this app: its green does not count, its red does.
        self.assertEqual(self.gate([ui_run(), stress_run(), tf_run(3, UNREADABLE)])[0], 1)
        code, log = self.gate(self.green() + [tf_run(4, UNREADABLE, changed={core: "failure"})])
        self.assertEqual(code, 1)
        self.assertIn("commit not readable here (may be this app)", log)
        # Another commit with this app counts like this one.
        self.assertEqual(self.gate([ui_run(), stress_run(), tf_run(3, SAME_APP)])[0], 0)

    def test_an_owner_run_is_neither_green_nor_red(self):
        # Run 57 as GitHub lists it: its test jobs skipped under their own names (fixtures/owner).
        owner_run = tue.run(5, THIS, [tf_job(name, "skipped") for name in ("Tests", "Thread Sanitizer",
                                                                           "Release build smoke test (UI)")],
                            workflow="testflight.yml")
        self.assertEqual(self.gate(self.green() + [owner_run])[0], 0)
        code, log = self.gate([ui_run(), stress_run(), owner_run])
        self.assertEqual(code, 1)
        self.assertIn("::error title=Owner gate%3A Release build smoke test (UI)::no green", log)

    def test_every_testflight_run_of_this_app_is_read(self):
        runs = [tf_run(5), tf_run(6, OTHER_APP), tf_run(7, UNREADABLE),
                tue.run(8, THIS, tf_jobs_with(), workflow="testflight.yml", repo_name="fork/repo"), ui_run(9)]
        call = tue.fake_api(runs)
        found = owner_gate.testflight_history(tue.APP, VERIFIER, call, tue.NOW, {5})
        self.assertEqual([run["id"] for run, _ in found], [7])
        for skipped in (5, 6, 8, 9):
            self.assertNotIn(f"actions/runs/{skipped}/jobs", call.calls)
        # First one git call for all their commits (BEFUNDE Z449): what it leaves out is not read one by one.
        asked = []
        with mock.patch.object(VERIFIER, "may_have", side_effect=lambda app, shas: set(shas) - {OTHER_APP}, create=True) as may, \
                mock.patch.object(VERIFIER, "app", side_effect=lambda sha: asked.append(sha)):
            found = owner_gate.testflight_history(tue.APP, VERIFIER, tue.fake_api(runs), tue.NOW, {5})
        may.assert_called_once_with(tue.APP, {OTHER_APP, UNREADABLE})
        self.assertEqual(([run["id"] for run, _ in found], asked), ([7], [UNREADABLE]))

    def test_an_api_that_does_not_answer_blocks(self):
        code, log = self.gate(self.green(), fail=True)
        self.assertEqual(code, 1)
        self.assertIn("::error title=Owner gate::", log)
        self.assertEqual(self.outputs(), {})


def tf_jobs_with(name=None, conclusion="success"):
    return tf_run(0, changed={name: conclusion} if name else None)[1]


class RealRunsTests(FilesTestCase):
    """Build 57 (2.12.2026, 18:19, gate owner) took flow-full and the stress pass of the daily build 55 (run
    46916890340) and did not see that run's red contrast (second review S1). GitHub's answers for both runs, their keys
    put on the test tree (real_run): the gate stops at the red contrast now, and passes on the owner's word for it."""

    NOW = datetime(2026, 12, 2, 18, 30, tzinfo=timezone.utc)

    def setUp(self):
        super().setUp()
        self.daily, self.daily_jobs = real_run("testflight-46916890340.json")
        # On 2.12. one job of the Thread Sanitizer held every test; its parts since then (Z302, Z402, Z444) as it ended.
        core = next(job for job in self.daily_jobs if job["name"] == OLD_TSAN_PARTS[0])
        core["name"] = TSAN_PARTS[0]
        self.daily_jobs += [dict(core, id=core["id"] + n, name=name) for n, name in enumerate(TSAN_PARTS[1:], 1)]
        self.owner, self.owner_jobs = real_run("testflight-46938410115.json")
        os.environ["GITHUB_REPOSITORY"] = self.daily["head_repository"]["full_name"]  # restored after the test
        with open(os.path.join(FIXTURES, "contrast-143646550677.txt"), encoding="utf-8") as f:
            self.logs = {143646550677: f.read().replace("UI_RESULT contrast fail", "UI_RESULT small fail")}
        self.verifier = tue.FakeVerifier({self.daily["head_sha"]: (tue.APP, ALL_KEYS),
                                          self.owner["head_sha"]: (tue.APP, ALL_KEYS)})

    def gate(self, accepts="", runs=None, verifier=None):
        """The gate in run 57 (the current run) after runs 55 and 57, or after `runs` (then no current run)."""
        current = None if runs else self.owner["id"]
        runs = runs or [(self.daily, self.daily_jobs), (self.owner, self.owner_jobs)]
        if os.path.exists(self.output):
            os.remove(self.output)
        with contextlib.redirect_stdout(io.StringIO()) as log:
            code = owner_gate.gate(current, accepts, must="full", stress="10000-15",
                                   call=tue.fake_api(runs, logs=self.logs), verifier=verifier or self.verifier,
                                   tree=tue.HEAD, now=self.NOW)
        return code, log.getvalue()

    def test_the_fixtures(self):
        # The UI group jobs of run 55 with keys, as GitHub named them.
        with open(os.path.join(FIXTURES, "testflight-46916890340.json"), encoding="utf-8") as f:
            keyed = sorted(KEY.search(job["name"]).group(0) for job in json.load(f)["jobs"] if KEY.search(job["name"]))
        self.assertEqual(keyed, ["[contrast app 87a0f9f964b7 tests 654a3f520c6d]",
                                 "[flow-full app 87a0f9f964b7 tests 99b67379e53d]",
                                 "[stress-10000-15 app 87a0f9f964b7 tests 68688f130a79]"])
        contrast = next(job for job in self.daily_jobs if job["id"] == 143646550677)
        self.assertEqual((contrast["conclusion"], [s["name"] for s in contrast["steps"] if s["conclusion"] == "failure"]),
                         ("failure", ["Run UI tests"]))
        self.assertTrue(daily_build.is_owner_run(self.owner))

    def test_build_57_stops_at_the_red_contrast_now(self):
        code, log = self.gate()
        self.assertEqual(code, 1)
        contrast = next(job for job in self.daily_jobs if job["id"] == 143646550677)
        self.assertIn(f"::error title=UI small::red for this app and this test code in {contrast['html_url']}. A red test "
                      "is never passed silently: fix it, or the owner names small in owner_accepts", log)
        text = self.outputs()["text"]
        for part in ("full reused from run 46916890340 (3812939)", "stress-10000-15 reused from run 46916890340 (3812939)",
                     "ci green in run 46916890340 (3812939)", "tsan green in run 46916890340 (3812939)",
                     "release-smoke green in run 46916890340 (3812939)", "; no result: device other core-macos"):
            self.assertIn(part, text)

    def test_with_the_owners_word_for_the_contrast(self):
        code, log = self.gate("small")
        self.assertEqual(code, 0, log)
        self.assertEqual(self.outputs()["accepted"], "small")
        self.assertTrue(self.outputs()["text"].startswith(
            "UI groups (owner build, no new test in this run; must be green: full, stress pass 10000-15): accepted on "
            "the owner's word, not green: small (red); full reused from run 46916890340 (3812939)"), self.outputs())

    def test_a_release_smoke_test_stopped_in_its_build_is_a_red(self):
        """GitHub's answers for TestFlight run 46436899782 (daily build 51, 30.11.2026, fixtures/requeue): its Release
        smoke test was cancelled in its step "Build for testing (Release)" ("The operation was canceled."), CI and
        Thread Sanitizer were green. Taken as a run of this app (its repository put on the test one): a stopped step
        did not pass (earlier_attempts.failed_steps), so it blocks, unless the owner names release-smoke."""
        with open(os.path.join(HERE, "fixtures", "requeue", "c-testflight-daily-46436899782-1.json"), encoding="utf-8") as f:
            answers = json.load(f)["answers"]
        run = dict(answers["actions/runs/46436899782"], head_repository={"full_name": "owner/repo"})
        jobs = answers["actions/runs/46436899782/attempts/1/jobs"]["jobs"]
        core = next(job for job in jobs if job["name"] == OLD_TSAN_PARTS[0])  # one job held every test then
        core["name"] = TSAN_PARTS[0]
        jobs += [dict(core, id=core["id"] + n, name=name) for n, name in enumerate(TSAN_PARTS[1:], 1)]
        os.environ["GITHUB_REPOSITORY"] = "owner/repo"
        verifier = tue.FakeVerifier({THIS: (tue.APP, ALL_KEYS), run["head_sha"]: (tue.APP, ALL_KEYS)})
        runs = [ui_run(), stress_run(), (run, jobs)]
        code, log = self.gate(runs=runs, verifier=verifier)
        self.assertEqual(code, 1)
        self.assertIn("::error title=Owner gate%3A Release build smoke test (UI)::red in a TestFlight run of this app: "
                      "Release build smoke test (UI): cancelled in Build for testing (Release) (run 46436899782, a9f2dde; ",
                      log)
        code, log = self.gate("release-smoke", runs=runs, verifier=verifier)
        self.assertEqual(code, 0, log)
        text = self.outputs()["text"]
        self.assertIn("accepted on the owner's word, not green: release-smoke (red)", text)
        self.assertIn("ci green in run 46436899782 (a9f2dde); tsan green in run 46436899782 (a9f2dde)", text)


# ---------------------------------------------------------------------------------------------
# M1: the job conditions


@unittest.skipIf(yaml is None, NO_YAML)
class OwnerConditionTests(unittest.TestCase):
    TEST_JOBS = ("tests", "tsan", "release-smoke", "ui", "stress", "ui-fast")

    def simulate(self, check, ready="true", gate="owner", ran=None, way="mac"):
        """{job: result} of one run as GitHub decides it: the job check ended `check` with the outputs ready and gate
        (a job's outputs are there also when a later step of it failed); a job runs when its if: holds and, without a
        status function in it, only when every job it needs succeeded (GitHub's implicit success()); a job that runs
        ends as `ran` says (default success). `way`: as testflight.yml's input (A221 c); "auto" with an archive for Linux."""
        jobs, ran = FLOW["jobs"], ran or {}
        results = {"check": {"result": check, "outputs": {"ready": ready, "gate": gate}}}
        todo = [job for job in jobs if job != "check"]
        while todo:
            job = next(j for j in todo if all(n in results for n in needs_of(jobs[j])))
            todo.remove(job)
            needs = needs_of(jobs[job])
            condition = str(jobs[job].get("if", "true"))
            status = re.search(r"always\(\)|cancelled\(\)", condition)
            ctx = {"needs": {n: results[n] for n in needs}, "github": {"ref": "refs/heads/main"}, "inputs": {"way": way}}
            runs = bool(status or all(results[n]["result"] == "success" for n in needs)) and holds(condition, ctx)
            results[job] = {"result": ran.get(job, "success") if runs else "skipped", "outputs": {}}
            if runs and job in ("release", "release-linux"):
                results[job]["outputs"] = {"attempt": "1"}
        return {job: result["result"] for job, result in results.items()}

    def test_only_known_status_functions(self):
        conditions = " ".join(str(spec.get("if", "")) for spec in FLOW["jobs"].values())
        self.assertEqual(set(re.findall(r"[a-z]+\(\)", conditions)), {"always()", "cancelled()"})

    def test_the_owner_rows(self):
        # The upload exactly when the job check and the UI gate succeeded; no test job runs.
        for check, ready, gate in itertools.product(("success", "failure", "cancelled"), ("true", "false"),
                                                    ("success", "failure")):
            with self.subTest(check=check, ready=ready, ui_gate=gate):
                results = self.simulate(check, ready, ran={"ui-gate": gate})
                self.assertEqual([results[job] for job in self.TEST_JOBS], ["skipped"] * len(self.TEST_JOBS))
                self.assertEqual(results["ui-gate"] != "skipped", check == "success" and ready == "true")
                self.assertEqual(results["release"] == "success", check == "success" and results["ui-gate"] == "success")
                self.assertEqual(results["tag"] == "success", results["release"] == "success")
                self.assertEqual(results["apple"], results["tag"])
                linux = self.simulate(check, ready, ran={"ui-gate": gate}, way="auto")
                self.assertEqual((linux["release-linux"], linux["release"], linux["tag"], linux["apple"]),
                                 (results["release"], "skipped", results["tag"], results["apple"]))

    def test_a_red_check_job_stops_the_owner_build(self):
        # The words step failed after "Choose the gate" had written gate=owner (CheckJobTests): before M1 the UI gate
        # and the upload ran then.
        for job in ("ui-gate", "release"):
            ctx = {"needs": {"check": {"result": "failure", "outputs": {"ready": "true", "gate": "owner"}},
                             "ui-gate": {"result": "success"}, "release-linux": {"result": "skipped"}}}
            self.assertFalse(holds(FLOW["jobs"][job]["if"], ctx), job)
            ctx["needs"]["check"]["result"] = "success"
            self.assertTrue(holds(FLOW["jobs"][job]["if"], ctx), job)

    def test_the_other_gates_do_not_read_the_check_result(self):
        # M1 changes the owner branch only: for big, small and fast a green and a red job check give the same.
        conditions = [FLOW["jobs"][job]["if"] for job in ("ui-gate", "release")]
        three, two = ("success", "failure", "skipped"), ("success", "failure")
        for gate in ("big", "small", "fast"):
            for results in itertools.product(two, three, three, two, two, two, two):
                needs = {job: {"result": result} for job, result in
                         zip(("tests", "ui", "ui-fast", "stress", "tsan", "release-smoke", "ui-gate"), results)}
                needs["release-linux"] = {"result": "skipped"}
                seen = set()
                for check in two:
                    needs["check"] = {"result": check, "outputs": {"ready": "true", "gate": gate}}
                    seen.add(tuple(holds(condition, {"needs": needs}) for condition in conditions))
                self.assertEqual(len(seen), 1, (gate, results))
        # A whole run of each: the upload after a green check job, nothing after a red one.
        for gate in ("big", "small", "fast"):
            with self.subTest(gate=gate):
                green = self.simulate("success", gate=gate)
                self.assertEqual((green["ui-gate"], green["release"], green["tag"]), ("success",) * 3)
                self.assertEqual(green["ui-fast"] == "skipped", gate != "fast")
                self.assertEqual(green["ui"] == "skipped", gate == "fast")
                red = self.simulate("failure", gate=gate)
                self.assertEqual({result for job, result in red.items() if job != "check"}, {"skipped"})

    def test_the_stress_pass_runs_beside_ci_and_the_upload_needs_both(self):
        # A166 (22.12.2026): the stress pass no longer waits for CI. A red or cancelled CI does not skip it any more, and
        # nothing is judged or uploaded then; nor with a green CI and a stress pass that is red or cancelled (no Mac, its
        # time limit).
        for gate in ("big", "small"):
            for tests, stress in itertools.product(("success", "failure", "cancelled"), repeat=2):
                with self.subTest(gate=gate, tests=tests, stress=stress):
                    results = self.simulate("success", gate=gate, ran={"tests": tests, "stress": stress})
                    self.assertEqual(results["stress"], stress)  # it ran, whatever CI says
                    self.assertEqual(results["ui"] == "skipped", tests != "success")  # the UI flow still waits for CI
                    uploads = tests == stress == "success"
                    self.assertEqual([results[job] == "success" for job in ("ui-gate", "release", "tag")], [uploads] * 3)
                    if not uploads:
                        self.assertEqual([results[job] for job in ("ui-gate", "release", "tag")], ["skipped"] * 3)
        # A setup that is not ready, or not on main (the job check is skipped there), starts no Mac for it.
        for check, ready in (("success", "false"), ("skipped", ""), ("cancelled", "true")):
            for gate in ("big", "small", "fast", "owner"):
                self.assertEqual(self.simulate(check, ready, gate=gate)["stress"], "skipped", (check, ready, gate))
        self.assertEqual(self.simulate("success", gate="fast")["stress"], "skipped")


# ---------------------------------------------------------------------------------------------
# The tag, "Was testen" (K4) and the wiring


@unittest.skipIf(yaml is None, NO_YAML)
class TagAndNotesTests(unittest.TestCase):
    def test_the_owner_build_names_his_words_and_what_he_accepted(self):
        plain = tag_message("owner", W20)
        self.assertIn(daily_build.OWNER_TAG, plain)  # how daily_build.py knows an owner build (M2)
        self.assertIn(f"owner build (internal only, on the owner's word: {W20}): no new test in this run;", plain)
        self.assertTrue(plain.endswith("CI, Thread Sanitizer and the Release smoke test in an earlier TestFlight run of "
                                       "it, nothing of it red"), plain)
        self.assertTrue(tag_message("owner", W20, "small ci").endswith(
            "nothing of it red, except what he accepted although not green: small ci"))
        # The real tag of build 57 (before the words were in it) says so too.
        with open(os.path.join(FIXTURES, "tag-build-57.json"), encoding="utf-8") as f:
            self.assertIn(daily_build.OWNER_TAG, json.load(f)["message"])

    def test_the_fast_gate_names_his_words_when_its_path_check_yielded(self):
        base = tag_message("fast")
        self.assertTrue(base.endswith("no stress pass, no other UI group"), base)
        self.assertEqual(tag_message("fast", W20), f"{base}; path check not applied on the owner's word: {W20}")

    def test_the_other_gates_are_as_before(self):
        self.assertTrue(tag_message("small", W20, "x").endswith("the UI groups of the small gate and the stress pass green"))
        self.assertTrue(tag_message("big", W20, "x").endswith(": CI, UI flow and stress pass green"))

    def run_step(self, job, name, env):
        step = step_of(job, name)
        script = "python3() { printf '%s|' \"$@\"; echo; }\n" + render(step["run"], {"github": {"run_number": 58}})
        return subprocess.run(BASH + [script], env=dict(env, PATH=os.environ["PATH"]), capture_output=True, text=True,
                              check=True).stdout

    def test_the_ui_gate_step_runs_owner_gate_for_the_owner_build_only(self):
        name = "UI groups green for this app and test code"
        self.assertEqual(step_of("ui-gate", name)["env"]["OWNER_ACCEPTS"], "${{ inputs.owner_accepts }}")
        env = {"GATE_GROUPS": "", "UI_RESULT": "skipped", "UI_FAST_RESULT": "skipped"}
        self.assertEqual(self.run_step("ui-gate", name, dict(env, GATE="owner")).strip(),
                         ".github/scripts/owner_gate.py|gate|--groups|flow-full|--stress|10000-15|")
        for gate in ("big", "small", "fast"):
            out = self.run_step("ui-gate", name, dict(env, GATE=gate, UI_RESULT="success", UI_FAST_RESULT="success"))
            self.assertTrue(out.startswith(".github/scripts/ui_evidence.py|gate|"), out)

    def test_was_testen_gets_the_gate_and_what_he_accepted(self):
        name = 'Set "Was testen" for this build'
        self.assertEqual(step_of("apple", name)["env"]["ACCEPTED"], "${{ needs.ui-gate.outputs.accepted }}")
        for gate, accepted in (("owner", "small ci"), ("small", ""), ("big", "")):
            out = self.run_step("apple", name, {"GATE": gate, "ACCEPTED": accepted, "GITHUB_SHA": "a" * 40})
            self.assertIn(f"|--build|58|--sha|{'a' * 40}|", out)
            self.assertTrue(out.strip().endswith(f"|--gate|{gate}|--accepted|{accepted}|"), out)


class WasTestenTests(unittest.TestCase):
    def notes(self, body="Hallo"):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        path = os.path.join(folder.name, "notes.md")
        with open(path, "w", encoding="utf-8") as f:
            f.write(f"<!-- testflight:start -->\n{body}\n<!-- testflight:end -->\n")
        return path

    def test_the_owner_build_has_its_own_line_and_names_what_he_accepted(self):
        path, sha = self.notes(), "459c024f05ce3a78028bb7041102d250dad8e306"
        head = "Hallo\n\nBuild 57 · 459c024\n" + testflight_notes.OWNER_GATE
        self.assertEqual(testflight_notes.render(path, 57, sha, "owner"), head)
        self.assertEqual(testflight_notes.render(path, 57, sha, "owner", "small ci"),
                         head + "\nAuf dein Wort angenommen, obwohl nicht grün: small, ci")
        self.assertIn("nur intern", testflight_notes.OWNER_GATE)
        # Only an owner build has that line.
        self.assertEqual(testflight_notes.render(path, 58, sha, "fast", "small"),
                         "Hallo\n\nBuild 58 · 459c024\n" + testflight_notes.FAST_GATE)
        long = testflight_notes.render(self.notes("x" * 5000), 57, sha, "owner", "small ci tsan")
        self.assertLessEqual(len(long), testflight_notes.LIMIT)
        self.assertTrue(long.endswith("\nAuf dein Wort angenommen, obwohl nicht grün: small, ci, tsan"))

    def test_the_command(self):
        script = os.path.join(ROOT, ".github", "scripts", "testflight_notes.py")
        run = subprocess.run([sys.executable, script, "text", "--notes", self.notes(), "--build", "57", "--sha", "a" * 40,
                              "--gate", "owner", "--accepted", "contrast"], capture_output=True, text=True, check=True)
        self.assertEqual(run.stdout.strip().splitlines()[-2:],
                         [testflight_notes.OWNER_GATE, "Auf dein Wort angenommen, obwohl nicht grün: contrast"])


@unittest.skipIf(yaml is None, NO_YAML)
class WiringTests(unittest.TestCase):
    def test_the_inputs(self):
        inputs = FLOW[True]["workflow_dispatch"]["inputs"]  # YAML 1.1 reads the key on as true
        self.assertTrue(" ".join(inputs["owner_word"]["description"].split()).startswith(
            "With the gate fast or owner: "))  # K2
        accepts = inputs["owner_accepts"]
        self.assertEqual((accepts["type"], accepts["default"]), ("string", ""))
        for word in [word for word, _, _ in owner_gate.CHECKS] + [owner_gate.CORE_WORD, "flow-full"]:
            self.assertIn(word, accepts["description"])
        # Read through env only, never written into a script (K1). OWNER_ACCEPTS four times: the job check, the UI
        # gate and the same gate again right before the upload (Z128), from Linux and from a Mac (A221 c).
        code = [tw.strip_comment(line).strip() for line in TEXT.splitlines()]
        lines = [line for line in code if "inputs.owner_word" in line or "inputs.owner_accepts" in line]
        self.assertEqual(lines, ["OWNER_WORD: ${{ inputs.owner_word }}"] * 2 + ["OWNER_ACCEPTS: ${{ inputs.owner_accepts }}"] * 4)

    def test_the_outputs_that_carry_them(self):
        jobs = FLOW["jobs"]
        self.assertEqual(jobs["check"]["outputs"]["owner_word"], "${{ steps.words.outputs.words }}")
        self.assertEqual(jobs["ui-gate"]["outputs"]["accepted"], "${{ steps.gate.outputs.accepted }}")
        self.assertEqual(step_of("check", "The owner's words checked")["run"].strip(), "python3 .github/scripts/owner_gate.py words")
        tag = next(step for step in jobs["tag"]["steps"] if "git/tags" in step.get("run", ""))
        self.assertEqual((tag["env"]["OWNER_WORD"], tag["env"]["ACCEPTED"]),
                         ("${{ needs.check.outputs.owner_word }}", "${{ needs.ui-gate.outputs.accepted }}"))
        self.assertLessEqual({"check", "ui-gate"}, set(needs_of(jobs["tag"])))
        self.assertIn("ui-gate", needs_of(jobs["release"]))

    def test_the_jobs_owner_gate_reads(self):
        self.assertEqual([word for word, _, _ in owner_gate.CHECKS], ["ci", "tsan", "release-smoke"])
        names = {spec.get("name"): spec for spec in FLOW["jobs"].values()}
        for word, name, required in owner_gate.CHECKS:
            with self.subTest(word=word):
                if required:
                    called = yaml.safe_load(tw.read(os.path.join(ROOT, names[name]["uses"])))
                    # Of a tuple the first name is the job's in a TestFlight run now, the others are from before.
                    now = {n if isinstance(n, str) else n[0] for n in required}
                    self.assertLessEqual(now, {n for job in called["jobs"].values() for n in expanded_names(job)})
                    if word == "tsan":  # every part of the Linux job, so a new one is named here too
                        self.assertEqual(now, set(expanded_names(called["jobs"]["linux"])))
                else:
                    self.assertNotIn("uses", names[name])
        # GitHub's own lists: run 55 has each of them green under these names, run 57 (owner build) skipped them.
        daily = {job["name"]: job["conclusion"] for job in real_run("testflight-46916890340.json")[1]}
        owner = {job["name"]: job["conclusion"] for job in real_run("testflight-46938410115.json")[1]}
        # (Then the Mac job had only its old name and the Thread Sanitizer one part.)
        for name, then in (("Tests", ("App rules and strings", "Core tests (Linux)", "iOS build and tests (macOS)")),
                           ("Thread Sanitizer", ("Thread Sanitizer, core (Linux)",)), ("Release build smoke test (UI)", ())):
            for job in [f"{name} / {r}" for r in then] or [name]:
                self.assertEqual(daily[job], "success", job)
            self.assertEqual(owner[name], "skipped")

    def test_owner_gate_is_no_part_of_the_ui_harness(self):
        # A change to it leaves every UI group's green standing (ui_groups.harness_files: what ui.yml and ui-stress.yml
        # reach); daily_build.py and testflight_notes.py neither.
        files = {}
        for folder, _, names in os.walk(os.path.join(ROOT, ".github")):
            for name in names:
                path = os.path.relpath(os.path.join(folder, name), ROOT).replace(os.sep, "/")
                try:
                    with open(os.path.join(ROOT, path), encoding="utf-8") as f:
                        files[path] = f.read()
                except UnicodeDecodeError:
                    files[path] = ""
        harness = ui_groups.harness_files(ui_groups.DictTree(files))
        self.assertIn(ui_groups.HARNESS_RUNNER, harness)
        self.assertIn(".github/scripts/ui_evidence.py", harness)
        for path in (".github/scripts/owner_gate.py", ".github/scripts/daily_build.py", ".github/scripts/testflight_notes.py"):
            self.assertIn(path, files)
            self.assertNotIn(path, harness)

    def test_main_reads_owner_accepts_and_the_run_from_the_environment(self):
        seen = {}

        def gate(run_id, accepts, must, stress, light):
            seen.update(run_id=run_id, accepts=accepts, must=must, stress=stress, light=light)
            return 0
        with mock.patch.object(owner_gate, "gate", gate), \
                mock.patch.dict(os.environ, {"OWNER_ACCEPTS": "contrast ci", "GITHUB_RUN_ID": "46938410115"}):
            self.assertEqual(owner_gate.main(["gate", "--groups", "flow-full", "--stress", "10000-15"]), 0)
            self.assertEqual(seen, {"run_id": 46938410115, "accepts": "contrast ci", "must": "flow-full", "stress": "10000-15",
                                    "light": False})
            self.assertEqual(owner_gate.main(["gate", "--groups", "flow-full", "--stress", "10000-15", "--light"]), 0)
        self.assertTrue(seen["light"])


# ---------------------------------------------------------------------------------------------
# M2: daily_build.py after an owner build


class DailyBuildTests(unittest.TestCase):
    """An owner build runs no test: it does not count as tested (condition 4). Its tag still means that the app is in
    TestFlight (condition 3), and the answer says it came by an owner build."""

    def setUp(self):
        self.owner = real_run("testflight-46938410115.json")[0]  # run 57 as GitHub lists it
        self.daily = real_run("testflight-46916890340.json")[0]  # run 55
        self.app = "1" * 64

    def decide(self, runs, tags=None, owner_built=frozenset(), passed=lambda run: True):
        apps = {self.owner["head_sha"]: self.app, self.daily["head_sha"]: self.app}
        return daily_build.decide(self.owner["head_sha"], self.app, runs, tags or {}, ([], [], []), apps.get, passed,
                                  lambda sha: False, owner_built=owner_built, jobs_of=lambda run: [])

    @unittest.skipIf(yaml is None, NO_YAML)
    def test_automatic_order_rechecks_tags_after_a_manual_build(self):
        # The owner build 57 finished while the daily order waited. Even a different commit can have the same app.
        self.assertTrue(self.decide([])[0])
        tags = {"build-57": self.owner["head_sha"]}
        steps = FLOW["jobs"]["check"]["steps"]
        self.assertEqual(FLOW["concurrency"], {"group": "testflight", "cancel-in-progress": False})

        def setup(automatic):
            for step in steps:
                command = step.get("run", "")
                if step.get("name") == "Choose the gate":
                    break
                if "if" in step and not holds(step["if"], {"inputs": {"automatic": automatic}}):
                    continue
                if command.startswith("python3 .github/scripts/daily_build.py "):
                    self.assertEqual(step["env"]["GH_TOKEN"], "${{ github.token }}")
                    self.assertNotIn("continue-on-error", step)
                    self.assertTrue(automatic)
                    if daily_build.main(command.split()[2:]):
                        return 1
                if command.endswith("upload_approval.py not-uploaded") and upload_approval.not_uploaded(lambda _: None):
                    return 1
            return 0

        with mock.patch.object(daily_build, "build_tags", return_value=tags), \
                mock.patch.object(daily_build, "owner_tags", return_value=set()), \
                mock.patch.object(ui_groups, "app_fingerprint", return_value=self.app), \
                mock.patch.object(ui_evidence.Verifier, "app", return_value=self.app) as app, \
                mock.patch.object(daily_build, "runs_of", return_value=[]), \
                mock.patch.dict(os.environ, GITHUB_RUN_NUMBER="58", GITHUB_RUN_ID="10058"), contextlib.redirect_stdout(io.StringIO()) as log:
            self.assertEqual(setup(True), 1, log.getvalue())
            self.assertIn("build-57", log.getvalue())
            self.assertEqual(setup(False), 0)
            app.return_value = "2" * 64
            self.assertEqual(setup(True), 0)
            app.return_value = None
            self.assertEqual(setup(True), 1)
        marker = FLOW[True]["workflow_dispatch"]["inputs"]["automatic"]
        self.assertEqual((marker["type"], marker["default"]), ("boolean", False))

    def automatic_order(self, runs, command="decide", api=None):
        with tempfile.TemporaryDirectory() as folder:
            out = os.path.join(folder, "out")
            files = {"GITHUB_OUTPUT": out, "GITHUB_STEP_SUMMARY": os.devnull, "GITHUB_EVENT_NAME": "workflow_dispatch", "GITHUB_RUN_ID": "10058"}
            with mock.patch.object(daily_build, "build_tags", return_value={}), mock.patch.object(daily_build, "owner_tags", return_value=set()), \
                    mock.patch.object(ui_groups, "app_fingerprint", return_value=self.app), \
                    mock.patch.object(ui_evidence.Verifier, "app", return_value=self.app), \
                    mock.patch.object(daily_build, "docs_only_since", return_value=False), \
                    mock.patch.object(ui_evidence, "api", api or tue.fake_api(runs, per_page=1)), \
                    mock.patch.object(upload_approval, "fetch", return_value={}), mock.patch.object(upload_approval, "fetch_public", return_value=True), \
                    mock.patch.object(upload_approval, "review", return_value=([], [], [])), \
                    mock.patch.dict(os.environ, files), contextlib.redirect_stdout(io.StringIO()) as log:
                code = daily_build.main([command])
            if command == "recheck":
                return code == 0, log.getvalue()
            return tw.read(out) == "start=true\n", log.getvalue()

    def test_upload_without_tag_stops_both_automatic_decisions(self):
        # The real owner upload. Apple accepts, but the tag job fails. Even a change to tests keeps this app.
        owner, jobs = real_run("testflight-46938410115.json")
        upload = next(j for j in jobs if j["name"] == "Archive and upload to TestFlight")
        tag = dict(next(j for j in jobs if j["name"] == "Tag the TestFlight build"), conclusion="failure")
        apple = {"id": 701, "name": "Apple's answer to the build", "conclusion": "success"}
        for run in (owner, self.daily):
            for command in ("decide", "recheck"):
                with self.subTest(gate=run["run_number"], command=command):
                    start, why = self.automatic_order([(dict(run, conclusion="failure"), [upload, tag, apple])], command)
                    self.assertFalse(start, why)
                    self.assertIn(f"build-{run['run_number']}", why)

    def test_the_first_attempt_and_a_lost_reply_do_not_start_another_build(self):
        # A later attempt or a job after the upload may have failed. A handover to a Mac alone sent nothing.
        later = dict(self.owner, id=900, run_number=59, created_at="2026-12-03T00:00:00Z", conclusion="failure")
        failed = dict(self.owner, conclusion="failure")
        gate = {"id": 801, "name": "UI gate", "conclusion": "failure"}
        send = {"name": "Upload sent to Apple", "conclusion": "success"}
        hand = {"name": "Upload handed to a Mac", "conclusion": "success"}
        done = {"name": "Upload to TestFlight", "conclusion": "success"}
        for steps in ([send, done], [dict(send, conclusion="failure")], [send, dict(done, conclusion="cancelled")]):
            job = {"id": 802, "name": "Sign on Linux and upload to TestFlight", "run_attempt": 1, "conclusion": "failure", "runner_id": 7, "steps": steps}
            with self.subTest(steps=steps):
                start, why = self.automatic_order([(later, [gate]), (failed, [job, dict(gate, run_attempt=2)])])
                self.assertFalse(start, why)
                self.assertIn("build-57", why)
        for steps in ([], [dict(send, conclusion=None, started_at="2026-12-03T00:00:00Z")]):
            with self.subTest(steps=steps):
                self.assertFalse(self.automatic_order([(failed, [dict(job, steps=steps)])])[0])
        self.assertTrue(self.automatic_order([(failed, [gate])])[0])
        self.assertTrue(self.automatic_order([(failed, [dict(job, steps=[send, hand])])])[0])
        # Cancelled before a runner came: GitHub gives such a job no runner_id (runs 54, 93, 106) or 0. It sent nothing.
        for runner in (None, 0):
            self.assertTrue(self.automatic_order([(failed, [dict(job, conclusion="cancelled", runner_id=runner, steps=[])])])[0], runner)
        self.assertTrue(daily_build.upload_unclear(dict(job, status="in_progress", conclusion=None, runner_id=None, steps=[])))
        active = dict(later, id=10058, status="in_progress", conclusion=None)
        self.assertTrue(self.automatic_order([(active, [])], "recheck")[0])

    def test_an_order_that_waited_behind_a_red_run_does_not_test_again(self):
        """Started by hand and automatically on one commit: the first ends red, the second one would run the same tests to green."""
        ready, red = {"id": 811, "name": daily_build.CHECK_JOB, "conclusion": "success"}, {"id": 812, "name": "Core tests (Linux)", "conclusion": "failure"}
        head = daily_build.subprocess.run(["git", "rev-parse", "HEAD"], cwd=ROOT, capture_output=True, text=True, check=True).stdout.strip()
        first = dict(self.daily, id=901, head_sha=head, status="completed", conclusion="failure")
        for command in ("decide", "recheck"):
            with self.subTest(command=command):
                start, why = self.automatic_order([(first, [ready, red])], command)
                self.assertFalse(start, why)
                self.assertIn("tested exactly this commit already (failure)", why)
                # It tested nothing: its first job was red, or it was an owner build. Another commit is another matter.
                self.assertTrue(self.automatic_order([(first, [dict(ready, conclusion="failure")])], command)[0])
                self.assertTrue(self.automatic_order([(dict(first, display_title=daily_build.OWNER_RUN), [ready, red])], command)[0])
                self.assertTrue(self.automatic_order([(dict(first, head_sha="c" * 40), [ready, red])], command)[0])
        self.assertTrue(self.automatic_order([(dict(first, id=10058), [ready, red])], "recheck")[0])  # this run itself

    def test_an_unknown_upload_blocks_the_automatic_order(self):
        def incomplete(path, **params):
            if path.endswith("/runs"):
                return {"total_count": 1, "workflow_runs": [self.owner]}
            return {"total_count": 2, "jobs": []}
        for command in ("decide", "recheck"):
            with self.subTest(command=command):
                self.assertFalse(self.automatic_order([], command, incomplete)[0])

    def test_an_owner_run_tested_nothing(self):
        # The review's case: the owner build on exactly this commit ended red in its UI gate; the daily build, which
        # would run CI, TSan, the Release smoke test and the groups, did not start ("tested ... already").
        for conclusion in ("failure", "success"):
            with self.subTest(conclusion=conclusion):
                asked = []
                start, why = self.decide([dict(self.owner, conclusion=conclusion)],
                                         passed=lambda run: asked.append(run["id"]) or True)
                self.assertTrue(start, why)
                self.assertEqual(asked, [])  # never asked whether this run tested
        # A run of another gate on exactly this commit tested it, as before.
        big = dict(self.owner, name="TestFlight", display_title="TestFlight", conclusion="failure")
        start, why = self.decide([big])
        self.assertFalse(start)
        self.assertIn("TestFlight run 57 tested exactly this commit already (failure)", why)

    def test_the_run_names(self):
        self.assertTrue(daily_build.is_owner_run(self.owner))
        self.assertFalse(daily_build.is_owner_run(self.daily))
        if yaml is None:
            self.skipTest(NO_YAML)
        run_name = EXPR.fullmatch(FLOW["run-name"].strip()).group(1)
        for gate in ("big", "small", "fast", "owner"):
            name = tw.gh_expr(run_name, {"inputs": {"gate": gate}}) or "TestFlight"
            self.assertEqual(daily_build.is_owner_run({"display_title": name, "name": name}), gate == "owner", name)

    def test_condition_3_names_an_owner_build(self):
        tags = {"build-57": self.owner["head_sha"]}
        plain = "this app is in TestFlight already: build-57 (459c024) has the same app fingerprint"
        self.assertEqual(self.decide([], tags), (False, plain))
        start, why = self.decide([], tags, owner_built=frozenset({"build-57"}))
        self.assertFalse(start)
        self.assertTrue(why.startswith(plain + "; build-57 is an owner build (uploaded on the owner's word, no new test "
                                               "in its run): whether the small gate runs once for this app is the "
                                               "owner's decision"), why)

    def test_owner_tags_are_read_from_the_tag_messages(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        git = ["git", "-C", folder.name, "-c", "user.name=t", "-c", "user.email=t@example.invalid"]

        def run(*args):
            subprocess.run(git + list(args), check=True, capture_output=True)
        with open(os.path.join(FIXTURES, "tag-build-57.json"), encoding="utf-8") as f:
            real = json.load(f)["message"]  # GitHub's tag of build 57
        now = ("TestFlight build 58 of x (run 1, attempt 1): owner build (internal only, on the owner's word: "
               f"{W20}): no new test in this run; nothing of it red, except what he accepted although not green: small")
        run("init", "-q")
        run("commit", "-q", "--allow-empty", "-m", "about the words " + daily_build.OWNER_TAG)
        run("tag", "build-56")  # lightweight: the message of its commit is no tag message
        run("tag", "-a", "build-57", "-m", real)
        run("tag", "-a", "build-58", "-m", now)  # as the tag step writes it now (TagAndNotesTests)
        run("tag", "-a", "build-59", "-m", "TestFlight build 59 of x: small gate (daily build for the owner, not for "
                                           "testers): CI, the UI groups of the small gate and the stress pass green")
        run("tag", "-a", "owner-57", "-m", real)  # no build tag
        self.assertEqual(daily_build.owner_tags(folder.name), {"build-57", "build-58"})
        self.assertEqual(set(daily_build.build_tags(folder.name)), {"build-56", "build-57", "build-58", "build-59"})

    def test_main_hands_the_owner_tags_to_decide(self):
        seen = {}

        def decide(*args, **kwargs):
            seen.update(kwargs)
            return False, "test"
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        files = {"GITHUB_OUTPUT": os.path.join(folder.name, "out"), "GITHUB_STEP_SUMMARY": os.path.join(folder.name, "s")}
        with mock.patch.object(daily_build, "decide", decide), \
                mock.patch.object(daily_build, "owner_tags", lambda: frozenset({"build-57"})), \
                mock.patch.object(daily_build, "build_tags", lambda: {}), \
                mock.patch.object(daily_build, "runs_of", lambda call: []), \
                mock.patch.object(ui_groups, "app_fingerprint", lambda tree: "1" * 64), \
                mock.patch.object(ui_groups, "GitTree", lambda head: None), \
                mock.patch.object(ui_evidence, "Verifier", lambda: types.SimpleNamespace(app=lambda sha: None)), \
                mock.patch.object(upload_approval, "fetch", lambda: {}), \
                mock.patch.object(upload_approval, "fetch_public", lambda: True), \
                mock.patch.object(upload_approval, "branches_of", lambda environment: []), \
                mock.patch.dict(os.environ, files), contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(daily_build.main(["decide"]), 0)
        self.assertEqual(seen["owner_built"], frozenset({"build-57"}))


if __name__ == "__main__":
    unittest.main()
