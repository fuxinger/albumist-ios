"""Unit tests for .github/scripts/hidden_switches.py: a hidden switch only for the owner (E30-42, 4.12.2026: the new trip
film behind the settings' row "Version") stops every build for testers and the App Store (testflight.yml, gate big) in
the job "Upload setup", before any Mac, and never the owner's own builds (gates small, fast and owner). Green and red
cases on the real files of the app, with the workflow's own step lines in a repository made of them, and the repository
as it stands: the list is valid and fits the code, so a renamed mark is no silent gap.

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import contextlib
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import earlier_attempts  # noqa: E402
import hidden_switches as hs  # noqa: E402
# Its helpers, imported as a module: a test class imported by its name would run a second time in this file.
import test_workflows as tw  # noqa: E402

ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
WORKFLOW = os.path.join(ROOT, ".github", "workflows", "testflight.yml")
yaml = tw.yaml
NO_YAML = "PyYAML is missing (it is on the hosted runners)"
FLOW = yaml.safe_load(tw.read(WORKFLOW)) if yaml else None
STEP = "No hidden switch in a build for testers"
GATES = ("big", "small", "fast", "owner")
BASH = ["bash", "--noprofile", "--norc", "-eo", "pipefail", "-c"]  # GitHub's shell for run: on Linux
EXPR = re.compile(r"\$\{\{(.*?)\}\}", re.S)
# The film switch of E30-42 as the app held it until E30-94 (Fuchs 18.12.2026: „Neuer Film wird Standard“) took it out:
# the settings with the version row, the hidden section and the store, frozen in FIXTURE with its entry of the list, so the
# gate's cases below keep a real switch to judge. The app's other switches (E30-84, E30-86) are judged as they stand.
SETTINGS = "App/Albumist/Views/SettingsView.swift"
SECTION = "App/Albumist/Views/FilmSwitchSection.swift"
STORE = "App/Albumist/Model/FilmSwitchStore.swift"
SCRIPTS = (".github/scripts/hidden_switches.py", ".github/scripts/earlier_attempts.py")
FILM = "Reisefilm (Test)"
UNLOCK = "Vollversion (Test)"
FIXTURE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "film-switch")


def real(path):
    """A file of the repository as it stands (None when there is none)."""
    full = os.path.join(ROOT, path)
    return tw.read(full) if os.path.isfile(full) else None


def app_mentions(*words, root=ROOT):
    """Whether any Swift file of the app (App/Albumist under `root`) still holds one of these words. A switch counts as out
    of the app only when none does, wherever its files went (Fable 17.12.2026, M1: one moved file was enough before)."""
    for folder, _, names in os.walk(os.path.join(root, "App", "Albumist")):
        for name in names:
            if name.endswith(".swift") and any(word in tw.read(os.path.join(folder, name)) for word in words):
                return True
    return False


UNLOCK_WORDS = ("TestUnlock", "testUnlock")


def the_list(switches=None, only=None):
    """The real list, or one with these switches (raw entries); `only`: the real list with the entry of that name alone."""
    if switches is None:
        text = real(hs.LIST)
        if only is None:
            return text
        data = json.loads(text)
        data["switches"] = [entry for entry in data["switches"] if entry["name"] == only]
        return json.dumps(data, ensure_ascii=False, indent=2)
    return json.dumps({"_comment": "test", "switches": switches}, ensure_ascii=False, indent=2)


def film_entry(**changes):
    entry = {"name": "Reisefilm (Test)", "decision": "E30-42", "date": "2026-12-04",
             "what": "Settings, row „Version“ held for 3 s: the section „Reisefilm (Test)“ appears.",
             "remove": "Remove it once Fuchs has decided on the new film.",
             "marks": {SETTINGS: [".modifier(FilmSwitchHold())", "FilmSwitchSection()"],
                       SECTION: ["Section(\"Reisefilm (Test)\")"], STORE: ["final class FilmSwitchStore"]}}
    entry.update(changes)
    return entry


def without_switch(settings):
    """The real settings with the switch taken out: the lines that hold its marks."""
    return "".join(line for line in settings.splitlines(keepends=True)
                   if "FilmSwitchHold()" not in line and "FilmSwitchSection()" not in line)


def renamed(text):
    """A rename of the hidden gesture's modifier in the code (FilmSwitchHold to FilmSwitchPress)."""
    return text.replace("FilmSwitchHold", "FilmSwitchPress")


def film_switch():
    """The film switch as the app held it (FIXTURE): its list with its entry alone, and its three files, as {path: text}."""
    files = {hs.LIST: tw.read(os.path.join(FIXTURE, "hidden-switches.json"))}
    for path in (SETTINGS, SECTION, STORE):
        files[path] = tw.read(os.path.join(FIXTURE, os.path.basename(path) + ".txt"))
    return files


def app_as_it_stands(only=FILM):
    """The list and the files it names, as {path: text}. The judge's cases below were written on the film switch alone: by
    default the film switch as the app held it (`film_switch`, since E30-94 a frozen copy), so another switch in the app
    (E30-84, E30-86) changes none of them; `only=None` keeps every entry of the real list with the real files
    (`test_every_switch_in_the_app_is_named`)."""
    if only == FILM:
        return film_switch()
    files = {hs.LIST: the_list(only=only)}
    for switch in hs.load(files[hs.LIST])[0]:
        files.update({path: real(path) for path in switch.files()})
    return files


def app_without_switch():
    files = app_as_it_stands()
    files.update({SETTINGS: without_switch(files[SETTINGS]), SECTION: None, STORE: None})
    return files


def dict_reader(files):
    def read(paths):
        return {path: files.get(path) for path in paths}
    return read


def run_check(gate, read):
    with tempfile.TemporaryDirectory() as folder:
        summary = os.path.join(folder, "summary.md")
        with contextlib.redirect_stdout(io.StringIO()) as out:
            code = hs.check(gate, read, summary=summary)
        return code, out.getvalue(), tw.read(summary)


def notes(out, kind):
    return [line for line in out.splitlines() if line.startswith(f"::{kind} title={hs.TITLE}::")]


class ListTests(unittest.TestCase):
    def test_the_list_as_it_stands_is_valid(self):
        switches, problems = hs.load(the_list())
        self.assertEqual(problems, [])
        for switch in switches:
            with self.subTest(switch=switch.name):
                self.assertTrue(switch.marks)
                self.assertTrue(all(hs._is_path(file) for file in switch.files()))

    def test_a_broken_list_says_what_is_wrong(self):
        cases = [
            (None, "is missing (with no switch it holds \"switches\": [])"),
            ("{", "is no JSON"),
            ("[]", "has no list \"switches\""),
            ('{"switches": {}}', "has no list \"switches\""),
            (the_list(["x"]), "entry 1 is no object"),
            (the_list([film_entry(name="")]), "entry 1: 'name' must be a text"),
            (the_list([film_entry(decision=None)]), "entry 1 „Reisefilm (Test)“: 'decision' must be a text"),
            (the_list([film_entry(date="4.12.2026")]), "date '4.12.2026' is no day written YYYY-MM-DD"),
            (the_list([film_entry(date="2026-02-30")]), "date '2026-02-30' is no day"),
            (the_list([film_entry(date="2026-12-04\n")]), "is no day"),
            (the_list([film_entry(what=" ")]), "'what' must be a text"),
            (the_list([film_entry(marks={})]), "'marks' must name at least one file"),
            (the_list([film_entry(marks=[SETTINGS])]), "'marks' must name at least one file"),
            (the_list([film_entry(marks={SETTINGS: []})]), f"the marks of {SETTINGS} must be a list of texts"),
            (the_list([film_entry(marks={SETTINGS: [""]})]), f"the marks of {SETTINGS} must be a list of texts"),
            (the_list([film_entry(marks={SETTINGS: "FilmSwitchSection()"})]), "must be a list of texts"),
            (the_list([film_entry(marks={"/App/x.swift": ["x"]})]), "'/App/x.swift' is no file of the repository"),
            (the_list([film_entry(marks={"App/../x.swift": ["x"]})]), "is no file of the repository"),
            (the_list([film_entry(mark={SETTINGS: ["x"]})]), "unknown field 'mark'"),
            (the_list([film_entry(), film_entry()]), "entry 2: the name „Reisefilm (Test)“ is listed twice"),
        ]
        for text, problem in cases:
            with self.subTest(problem=problem):
                switches, problems = hs.load(text)
                self.assertTrue(any(problem in p for p in problems), problems)
        self.assertEqual(hs.load(the_list([])), ([], []))


class JudgeTests(unittest.TestCase):
    """The decision for each gate, on the real files of the app (as the repository holds them, with the switch taken
    out, with a mark renamed) and on broken lists."""

    def test_the_switch_in_the_app_stops_only_a_build_for_testers(self):
        read = dict_reader(app_as_it_stands())
        for gate in GATES + ("", "medium"):
            with self.subTest(gate=gate):
                code, out, summary = run_check(gate, read)
                owner = gate in ("small", "fast", "owner")
                self.assertEqual(code, 0 if owner else 1, out)
                self.assertEqual(len(notes(out, "notice" if owner else "error")), 1, out)
                self.assertEqual(notes(out, "warning"), [], out)
                self.assertIn("| Reisefilm (Test) | E30-42 (2026-12-04) | yes | 5 of 5 |", summary)
                self.assertIn(f"HIDDEN_SWITCHES gate {gate or '(none)'}: {'allowed' if owner else 'refused'}", out)
        code, out, summary = run_check("big", read)
        error = notes(out, "error")[0]
        # What, why, what to do.
        for words in ("No build for testers and the App Store (gate big) while the app holds the hidden switch "
                      "„Reisefilm (Test)“ (E30-42, 2026-12-04): Settings, row „Version“ held 3 s",
                      "It is only for the owner (E30-42: testers never see it), and App Review Guideline 2.3.1 allows "
                      "no hidden features.",
                      "To do: Remove it once Fuchs has decided on the new film",
                      "Once it is out of the app, this check passes by itself.",
                      "Until then a build for the owner takes the gate small, fast or owner (internal testers only).",
                      f"Found: {SETTINGS}: .modifier(FilmSwitchHold()); {SETTINGS}: FilmSwitchSection();"):
            self.assertIn(words, error)
        self.assertIn("**Refused**", summary)
        code, out, _ = run_check("small", read)
        self.assertIn("This build holds the hidden switch „Reisefilm (Test)“ (E30-42, 2026-12-04), only for the owner: "
                      "the gate small builds for him alone", notes(out, "notice")[0])

    def test_the_unlock_check_skips_only_without_it_in_the_app(self):
        # Red case of Fable's M1 (17.12.2026): the entry deleted and the store only moved to another folder (the app still
        # builds and asks it) must not let the check above skip; it skips only once no app file names the switch.
        with tempfile.TemporaryDirectory() as root:
            moved = os.path.join(root, "App", "Albumist", "Platform")
            os.makedirs(moved)
            with open(os.path.join(moved, "TestUnlockStore.swift"), "w", encoding="utf-8") as out:
                out.write("final class TestUnlockStore {}\n")
            self.assertTrue(app_mentions(*UNLOCK_WORDS, root=root))
            os.remove(os.path.join(moved, "TestUnlockStore.swift"))
            with open(os.path.join(moved, "Purchases.swift"), "w", encoding="utf-8") as out:
                out.write("let purchases = Purchases()\n")
            self.assertFalse(app_mentions(*UNLOCK_WORDS, root=root))
        self.assertTrue(app_mentions(*UNLOCK_WORDS), "the app as it stands holds the switch")

    def test_every_switch_in_the_app_is_named(self):
        # The real list with every entry (today the test unlock of E30-86 alone): the gate big refuses with one error per switch,
        # the owner's gates go on with one notice each; the test unlock's error says what it is and what to do.
        if not app_mentions(*UNLOCK_WORDS):
            self.skipTest("the test unlock of E30-86 is out of the app")
        files = app_as_it_stands(only=None)
        names = [switch.name for switch in hs.load(files[hs.LIST])[0]]
        # Deleting its entry instead of the switch turns this red (as the film's in RepositoryTests).
        self.assertIn(UNLOCK, names)
        read = dict_reader(files)
        for gate in GATES:
            with self.subTest(gate=gate):
                code, out, summary = run_check(gate, read)
                owner = gate in hs.OWNER_GATES
                self.assertEqual(code, 0 if owner else 1, out)
                self.assertEqual(len(notes(out, "notice" if owner else "error")), len(names), out)
                self.assertIn("| Vollversion (Test) | E30-86 (2026-12-17) | yes | 5 of 5 |", summary)
        code, out, _ = run_check("big", read)
        error, = [note for note in notes(out, "error") if f"holds the hidden switch „{UNLOCK}“ (E30-86" in note]
        for words in ("No build for testers and the App Store (gate big) while the app holds the hidden switch "
                      "„Vollversion (Test)“ (E30-86, 2026-12-17): Settings, section „Kauf (Test)“, on from the start",
                      "To do: Remove it once a purchase works in Fuchs' builds",
                      "Found: App/Albumist/Views/SettingsView.swift: TestUnlockSection();"):
            self.assertIn(words, error)

    def test_a_switch_taken_out_of_the_app_passes_by_itself(self):
        # The real settings without its two lines, the section and the store deleted; the list as it is.
        read = dict_reader(app_without_switch())
        self.assertIn('LabeledContent("Version", value: AppInfo.version)', app_without_switch()[SETTINGS])
        for gate in GATES:
            with self.subTest(gate=gate):
                code, out, summary = run_check(gate, read)
                self.assertEqual(code, 0, out)
                self.assertEqual(notes(out, "error"), [], out)
                warning, = notes(out, "warning")
                self.assertIn("The hidden switch „Reisefilm (Test)“ (E30-42, 2026-12-04) is no longer in the app: none "
                              "of its 5 marks is found. Delete its entry from .github/hidden-switches.json", warning)
                self.assertIn("| Reisefilm (Test) | E30-42 (2026-12-04) | no (removed) | 0 of 5 |", summary)
        # Its entry deleted too: nothing to say.
        files = app_without_switch()
        files[hs.LIST] = the_list([])
        code, out, summary = run_check("big", dict_reader(files))
        self.assertEqual((code, notes(out, "warning")), (0, []))
        self.assertIn("No hidden switch is listed.", summary)

    def test_a_renamed_mark_is_no_silent_gap(self):
        # The gesture's modifier renamed in the code, its entry not: the switch counts as in the app.
        files = app_as_it_stands()
        files.update({SETTINGS: renamed(files[SETTINGS]), SECTION: renamed(files[SECTION])})
        for gate in GATES:
            with self.subTest(gate=gate):
                code, out, summary = run_check(gate, dict_reader(files))
                self.assertEqual(code, 1 if gate == "big" else 0, out)
                note, = notes(out, "error" if gate == "big" else "warning")
                self.assertIn("The hidden switch „Reisefilm (Test)“ (E30-42, 2026-12-04) is still partly in the app, "
                              "but 1 of its 5 marks in .github/hidden-switches.json are not found any more: "
                              f"{SETTINGS}: .modifier(FilmSwitchHold()).", note)
                self.assertIn("If the switch was renamed or moved, update its marks in the list", note)
                self.assertIn("| Reisefilm (Test) | E30-42 (2026-12-04) | partly (counts as yes) | 4 of 5 |", summary)
        # A file of the switch deleted while the rest stays: the same.
        files = app_as_it_stands()
        files[STORE] = None
        code, out, _ = run_check("big", dict_reader(files))
        self.assertEqual(code, 1)
        self.assertIn(f"not found any more: {STORE}: final class FilmSwitchStore.", notes(out, "error")[0])

    def test_a_missing_or_broken_list_stops_only_the_gate_big(self):
        for text in (None, "{", the_list([film_entry(date="morgen")])):
            files = app_as_it_stands()
            files[hs.LIST] = text
            for gate in GATES:
                with self.subTest(text=text, gate=gate):
                    code, out, summary = run_check(gate, dict_reader(files))
                    self.assertEqual(code, 1 if gate == "big" else 0, out)
                    note, = notes(out, "error" if gate == "big" else "warning")
                    self.assertIn(".github/hidden-switches.json" if text is None or text == "{" else "morgen", note)
                    if gate == "big":
                        self.assertIn("whether the app holds a hidden switch only for the owner cannot be told", note)
                        self.assertIn("start a new run", note)
                    else:
                        self.assertIn("the gate big refuses every build until the list is fixed", note)
                    self.assertIn("The list cannot be used:", summary)

    def test_git_that_cannot_read_stops_only_the_gate_big(self):
        def broken(paths):
            raise RuntimeError("git cat-file blob 1234: fatal: could not fetch 1234 from promisor remote")
        for gate in GATES:
            with self.subTest(gate=gate):
                code, out, _ = run_check(gate, broken)
                self.assertEqual(code, 1 if gate == "big" else 0, out)
                self.assertIn("git could not read .github/hidden-switches.json or a file it names (git cat-file blob",
                              out)

    def test_annotations_stay_one_line(self):
        # The runner reads %, CR and LF as escapes (earlier_attempts.command): a mark with them stays one annotation.
        files = app_as_it_stands()
        files[hs.LIST] = the_list([film_entry(marks={SETTINGS: ["100% \"Version\"\nnext"]})])
        files[SETTINGS] = "100% \"Version\"\nnext"
        code, out, _ = run_check("big", dict_reader(files))
        self.assertEqual(code, 1)
        error, = notes(out, "error")
        self.assertIn('100%25 "Version"%0Anext', error)


def git(folder, *args):
    return subprocess.run(["git", "-c", "commit.gpgsign=false", "-c", "user.name=Test", "-c", "user.email=t@example.com",
                           *args], cwd=folder, capture_output=True, text=True, check=True).stdout


class Repository:
    """A git repository in a temporary folder with real files of this one: the scripts, the list and the app's files."""

    def __init__(self, test, files):
        self.folder = tempfile.mkdtemp()
        test.addCleanup(shutil.rmtree, self.folder)
        git(self.folder, "init", "-q", "-b", "main")
        for path in SCRIPTS:
            self.put(path, real(path))
        self.commit(files)

    def put(self, path, text):
        full = os.path.join(self.folder, path)
        if text is None:
            if os.path.exists(full):
                os.remove(full)
            return
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, "w", encoding="utf-8") as f:
            f.write(text)

    def commit(self, files):
        for path, text in files.items():
            self.put(path, text)
        git(self.folder, "add", "-A")
        git(self.folder, "commit", "-q", "--allow-empty", "-m", "state")


class GitReaderTests(unittest.TestCase):
    def test_it_reads_the_commit_not_the_working_tree(self):
        repo = Repository(self, {hs.LIST: the_list(), SETTINGS: "struct SettingsView {}\n"})
        repo.put(SETTINGS, "changed, not committed\n")
        read = hs.reader("HEAD", repo.folder)
        self.assertEqual(read([SETTINGS, SECTION]), {SETTINGS: "struct SettingsView {}\n", SECTION: None})
        # Paths count from the top of the repository, also when git runs in a folder below it.
        below = hs.reader("HEAD", os.path.join(repo.folder, "App", "Albumist"))
        self.assertEqual(below([SETTINGS, hs.LIST]), {SETTINGS: "struct SettingsView {}\n", hs.LIST: the_list()})
        self.assertEqual(hs.reader(None, repo.folder)([SETTINGS])[SETTINGS], "changed, not committed\n")
        with self.assertRaisesRegex(ValueError, "App/Albumist/Views is no file"):
            read(["App/Albumist/Views"])
        with self.assertRaisesRegex(ValueError, "App/Albumist/Views is no file"):
            hs.reader(None, repo.folder)(["App/Albumist/Views"])
        with self.assertRaisesRegex(RuntimeError, "git ls-tree"):
            hs.reader("no-such-commit", repo.folder)([SETTINGS])

    def test_the_command_line_in_a_folder_below_the_top(self):
        # The commit and the working tree alike: paths count from the top, so the switch is found from App/Albumist too.
        repo = Repository(self, app_as_it_stands())
        script = os.path.join(repo.folder, SCRIPTS[0])
        env = dict(os.environ, GITHUB_STEP_SUMMARY="")  # never the summary of the job that runs these tests
        for args in ([], ["--commit", "HEAD"], ["--worktree"]):
            for gate, code in (("big", 1), ("small", 0)):
                with self.subTest(args=args, gate=gate):
                    proc = subprocess.run([sys.executable, script, "check", "--gate", gate, *args], env=env,
                                          cwd=os.path.join(repo.folder, "App", "Albumist"), capture_output=True, text=True)
                    self.assertEqual(proc.returncode, code, proc.stdout + proc.stderr)
                    self.assertIn(f"HIDDEN_SWITCHES gate {gate}: {'refused' if code else 'allowed'}", proc.stdout)
                    self.assertIn("the hidden switch „Reisefilm (Test)“ (E30-42, 2026-12-04)", proc.stdout)


@unittest.skipIf(yaml is None, NO_YAML)
class WorkflowTests(unittest.TestCase):
    def step(self):
        return next(step for step in FLOW["jobs"]["check"]["steps"] if step.get("name") == STEP)

    def run_step(self, folder, gate):
        """The step's own lines, with bash as GitHub runs them, its env from its expressions (inputs.gate as given)."""
        step = self.step()
        ctx = {"inputs": {"gate": gate}}
        env = {key: EXPR.sub(lambda m: str(tw.gh_expr(m.group(1).strip(), ctx) or ""), str(text))
               for key, text in step["env"].items()}
        summary = os.path.join(folder, ".summary.md")
        env.update(PATH=os.environ["PATH"], LANG="C.UTF-8", GITHUB_STEP_SUMMARY=summary)
        proc = subprocess.run(BASH + [step["run"]], cwd=folder, env=env, capture_output=True, text=True)
        text = tw.read(summary) if os.path.exists(summary) else ""
        if os.path.exists(summary):
            os.remove(summary)
        return proc.returncode, proc.stdout + proc.stderr, text

    def test_the_step_in_the_job_check_before_the_gate_is_chosen(self):
        names = [step.get("name") for step in FLOW["jobs"]["check"]["steps"]]
        self.assertLess(names.index("Not uploaded by this run yet"), names.index(STEP))
        self.assertEqual(names.index(STEP) + 1, names.index("Choose the gate"))
        step = self.step()
        # Every gate runs it; a red here fails the job: no if, never continue-on-error.
        self.assertEqual(set(step), {"name", "env", "run"})
        self.assertEqual(step["env"], {"GATE": "${{ inputs.gate || 'big' }}"})
        self.assertEqual(step["run"].strip(), 'python3 .github/scripts/hidden_switches.py check --gate "$GATE"')
        # The same gate as "Choose the gate" reads.
        chosen = next(s for s in FLOW["jobs"]["check"]["steps"] if s.get("name") == "Choose the gate")
        self.assertEqual(chosen["env"]["GATE"], step["env"]["GATE"])
        # A refusal is no machinery: a re-run of the run never uploads after it (earlier_attempts.py).
        self.assertFalse(earlier_attempts.is_machinery(STEP))

    def test_the_step_for_accepted_reds_stands_beside_it(self):
        """Second check of Z395 (M1, M2): what the lists accept without the owner's release stops the gate big in the first
        job, before any Mac, for the same gate and as hard as a hidden switch (test_ui_evidence.py: what the command says)."""
        name = "No accepted red in a build for testers"
        steps = FLOW["jobs"]["check"]["steps"]
        names = [step.get("name") for step in steps]
        self.assertEqual(names.index(name) + 1, names.index(STEP))
        step = steps[names.index(name)]
        self.assertEqual(step, {"name": name, "env": self.step()["env"],
                                "run": 'python3 .github/scripts/ui_evidence.py testers-lists --gate "$GATE"'})
        self.assertFalse(earlier_attempts.is_machinery(name))

    def test_a_red_step_here_starts_no_mac(self):
        """The run as GitHub decides it after this step failed in the job check: every job skipped (a job runs only
        when its if: holds and, without a status function in it, every job it needs succeeded)."""
        jobs = FLOW["jobs"]
        self.assertEqual(jobs["check"]["runs-on"], "ubuntu-24.04")
        for gate in GATES:
            with self.subTest(gate=gate):
                results = {"check": {"result": "failure", "outputs": {"ready": "true", "gate": gate}}}
                todo = [job for job in jobs if job != "check"]
                while todo:
                    job = next(j for j in todo if all(n in results for n in self.needs(jobs[j])))
                    todo.remove(job)
                    needs = self.needs(jobs[job])
                    condition = str(jobs[job].get("if", "true"))
                    status = re.search(r"always\(\)|cancelled\(\)", condition)
                    expr = EXPR.fullmatch(condition.strip())
                    expr = (expr.group(1) if expr else condition).replace("!cancelled()", "true").replace("always()", "true")
                    ctx = {"needs": {n: results[n] for n in needs}, "github": {"ref": "refs/heads/main"}}
                    runs = bool(status or all(results[n]["result"] == "success" for n in needs)) and bool(tw.gh_expr(expr, ctx))
                    results[job] = {"result": "success" if runs else "skipped", "outputs": {}}
                self.assertEqual({job: r["result"] for job, r in results.items() if r["result"] != "skipped"},
                                 {"check": "failure"})

    @staticmethod
    def needs(spec):
        needs = spec.get("needs") or []
        return [needs] if isinstance(needs, str) else list(needs)

    def test_the_gates_only_for_the_owner_are_those_kept_to_internal_testers(self):
        # The export step's own shell lines for each gate, plutil a stand-in that prints its call (as test_fast_gate.py).
        upload = next(s for s in FLOW["jobs"]["release"]["steps"] if s.get("name") == "Upload to TestFlight")
        lines = upload["run"].split("set +e\n", 1)[0]
        options = FLOW.get("on", FLOW.get(True))["workflow_dispatch"]["inputs"]["gate"]["options"]
        self.assertEqual(sorted(options), sorted(GATES))
        internal = set()
        for gate in options:
            out = subprocess.run(BASH + ["plutil() { echo \"plutil $*\"; }\n" + lines],
                                 env={"GATE": gate, "EXPORT_OPTIONS": "x.plist", "TEAM_ID": "T", "PATH": os.environ["PATH"]},
                                 capture_output=True, text=True, check=True).stdout
            if "plutil -insert testFlightInternalTestingOnly -bool YES x.plist" in out:
                internal.add(gate)
        self.assertEqual(internal, set(hs.OWNER_GATES))

    def test_every_file_the_list_names_is_checked_out_in_the_job_check(self):
        checkout = FLOW["jobs"]["check"]["steps"][0]
        self.assertTrue(checkout["uses"].startswith("actions/checkout@"))
        self.assertNotIn("sparse-checkout-cone-mode", checkout["with"])  # cone mode: folders and the files above them
        folders = checkout["with"]["sparse-checkout"].split()
        self.assertEqual(folders, [".github/scripts", "App/Albumist"])
        # The list sits right in .github, a parent of .github/scripts: cone mode checks it out.
        self.assertTrue(any(folder.startswith(os.path.dirname(hs.LIST) + "/") for folder in folders))
        for switch in hs.load(the_list())[0]:
            for path in switch.files():
                with self.subTest(path=path):
                    self.assertTrue(any(path.startswith(folder + "/") for folder in folders),
                                    f"{path} is not checked out in the job check: add its folder to its sparse-checkout")

    def test_the_workflows_own_lines_on_a_repository_of_the_real_files(self):
        """Red: the app as it stands. Green: the switch taken out (the list as it is). Red again: a mark renamed. And no
        list at all. The real scripts and files, committed in a fresh repository; the step's own lines run in it."""
        repo = Repository(self, app_as_it_stands())
        for gate in GATES + ("",):
            with self.subTest(state="as it stands", gate=gate):
                code, log, summary = self.run_step(repo.folder, gate)
                owner = gate in hs.OWNER_GATES
                self.assertEqual(code, 0 if owner else 1, log)
                self.assertEqual(len(notes(log, "notice" if owner else "error")), 1, log)
                self.assertIn(f"Gate {gate or 'big'}: a build", summary)
        code, log, _ = self.run_step(repo.folder, "big")
        self.assertIn("No build for testers and the App Store (gate big) while the app holds the hidden switch "
                      "„Reisefilm (Test)“ (E30-42, 2026-12-04)", log)
        repo.commit(app_without_switch())
        for gate in GATES:
            with self.subTest(state="switch taken out", gate=gate):
                code, log, _ = self.run_step(repo.folder, gate)
                self.assertEqual(code, 0, log)
                self.assertEqual(len(notes(log, "warning")), 1, log)
        files = app_as_it_stands()
        files.update({SETTINGS: renamed(files[SETTINGS]), SECTION: renamed(files[SECTION])})
        repo.commit(files)
        for gate in GATES:
            with self.subTest(state="mark renamed", gate=gate):
                code, log, _ = self.run_step(repo.folder, gate)
                self.assertEqual(code, 1 if gate == "big" else 0, log)
                self.assertIn("are not found any more", log)
        repo.commit({hs.LIST: None})
        for gate in GATES:
            with self.subTest(state="no list", gate=gate):
                code, log, _ = self.run_step(repo.folder, gate)
                self.assertEqual(code, 1 if gate == "big" else 0, log)
                self.assertIn(".github/hidden-switches.json is missing", log)


class RepositoryTests(unittest.TestCase):
    """The repository as it stands (the working tree; in CI the commit under test)."""

    def test_the_list_fits_the_code(self):
        # Every mark of every switch is found. A mark renamed or moved, or a switch taken out of the app, turns this red in
        # the pull request that does it: update the marks, or delete the entry of a switch that is gone.
        switches, problems = hs.load(the_list())
        self.assertEqual(problems, [])
        files = hs.reader(None, ROOT)([path for switch in switches for path in switch.files()])
        for finding in hs.scan(switches, files):
            with self.subTest(switch=finding.switch.name):
                self.assertEqual(finding.missing, (), f"marks of „{finding.switch.name}“ not found in {hs.LIST}: "
                                 "update them, or delete the entry if the switch was taken out of the app")

    def test_the_film_switch_stops_the_gate_big_while_it_is_in_the_app(self):
        # E30-42: while the section or the store of the film switch is in the app, the list names it, so the gate big
        # refuses and the owner's gates go on. Deleting its entry instead of the switch turns this red.
        if not any(real(path) for path in (SECTION, STORE)) and "FilmSwitch" not in (real(SETTINGS) or ""):
            self.skipTest("the film switch of E30-42 is out of the app")
        switches = hs.load(the_list())[0]
        self.assertEqual([s.decision for s in switches if s.name == "Reisefilm (Test)"], ["E30-42"])
        read = hs.reader(None, ROOT)
        for gate in GATES:
            with self.subTest(gate=gate):
                code, notes_, _ = hs.judge(gate, read)
                self.assertEqual(code, 0 if gate in hs.OWNER_GATES else 1, notes_)


@unittest.skipIf(yaml is None, NO_YAML)
class ExtensionTests(unittest.TestCase):
    """E30-181, E30-203: a program inside the app (an extension) reaches testers with every build, whether it holds anything or not. So each one in
    App/project.yml is a hidden switch of the list, and its own start (@main) is a mark: no build for testers while it is in the app."""

    def extensions(self):
        targets = yaml.safe_load(real("App/project.yml"))["targets"]
        return targets, {name: target for name, target in targets.items()
                         if target["type"] != "application" and not target["type"].startswith("bundle.")}

    def test_every_extension_of_the_project_is_listed_with_its_start(self):
        switches = hs.load(the_list())[0]
        for name, target in self.extensions()[1].items():
            with self.subTest(extension=name):
                self.assertEqual(target["type"], "app-extension")
                folders = ["App/" + source["path"] + "/" for source in target["sources"]]
                self.assertTrue(all(folder.startswith("App/Albumist/") for folder in folders), folders)
                own = [s for s in switches if any(path.startswith(tuple(folders)) for path in s.files())]
                self.assertEqual(len(own), 1, f"{name} needs an entry of its own in {hs.LIST}")
                starts = [line for path, text in own[0].marks if path.startswith(tuple(folders))
                          for line in re.findall(r"@main\s+(.*)", real(path) or "") if text in line]
                self.assertEqual(len(starts), 1, f"the entry of {name} must have the line after @main as a mark")

    def test_no_build_for_testers_while_an_extension_is_in_the_app(self):
        extensions = self.extensions()[1]
        if not extensions:
            self.skipTest("the app has no extension")
        read = hs.reader(None, ROOT)
        folders = tuple("App/" + source["path"] + "/" for target in extensions.values() for source in target["sources"])
        held = [switch for switch in hs.load(the_list())[0] if any(path.startswith(folders) for path in switch.files())]
        self.assertEqual(len(held), len(extensions))
        for switch in held:
            only = {**{path: text for path, text in read(switch.files()).items()}, hs.LIST: the_list(only=switch.name)}
            for gate in GATES + ("", "new"):
                with self.subTest(gate=gate):
                    code, out, _ = run_check(gate, dict_reader(only))
                    self.assertEqual(code, 0 if gate in hs.OWNER_GATES else 1, out)
                    self.assertIn(f"the hidden switch „{switch.name}“ ({switch.decision}, {switch.date})", out)

    def test_the_app_holds_exactly_the_extensions_of_the_project(self):
        """An extension that is only taken out of the list or of the app's dependencies leaves a rest behind: both or neither."""
        targets, extensions = self.extensions()
        held = [d["target"] for d in targets["Albumist"]["dependencies"] if "target" in d]
        self.assertEqual(sorted(held), sorted(extensions))
        # Nor does an entry stay whose program is no longer in the project: its start is a mark with another file than the app's own.
        starts = [path for switch in hs.load(the_list())[0] for path, text in switch.marks
                  if any(text in line for line in re.findall(r"@main\s+(.*)", real(path) or "")) and path != "App/Albumist/App/AlbumistApp.swift"]
        self.assertEqual(len(starts), len(extensions), starts)


if __name__ == "__main__":
    unittest.main()
