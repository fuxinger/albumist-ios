"""Unit tests for .github/scripts/ui_evidence.py (which UI groups run, and the upload gate); the
GitHub API and git are faked.

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import contextlib
import io
import json
import os
import re
import subprocess
import sys
import tempfile
import unittest
from unittest import mock
from datetime import datetime, timedelta, timezone

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import earlier_attempts  # noqa: E402
import ui_evidence  # noqa: E402
import ui_groups  # noqa: E402
from test_ui_groups import DEVICE, FLOW, repo  # noqa: E402

# A day within a week of the report-only entries' date 2026-11-29 (owner's decision of 1.12.2026).
WITHIN_WEEK = datetime(2026, 11, 30, 12, tzinfo=timezone.utc)

# The fixtures belong to "owner/repo". On GitHub, GITHUB_REPOSITORY is the real repository, and
# setdefault kept it, so every run of another repository looked like a fork (CI 44229902956).
_REPOSITORY = {}


def setUpModule():
    _REPOSITORY["before"] = os.environ.get("GITHUB_REPOSITORY")
    os.environ["GITHUB_REPOSITORY"] = "owner/repo"


def tearDownModule():
    if _REPOSITORY.get("before") is None:
        os.environ.pop("GITHUB_REPOSITORY", None)
    else:
        os.environ["GITHUB_REPOSITORY"] = _REPOSITORY["before"]
os.environ.setdefault("GH_TOKEN", "unused")

HEAD = repo()
APP = ui_groups.app_fingerprint(HEAD)
FPS = ui_groups.Groups(HEAD).fingerprints()
NAMES = ["device", "full", "other", "small"]
TITLES = {"device": "device conditions", "full": "full flow", "other": "other flows", "small": "small iPhone"}
# A test-only commit after HEAD: a longer wait in FlowUITests.swift (groups full, other, small).
TEST_ONLY = repo(**{"App__AlbumistUITests__FlowUITests.swift":
                    FLOW.replace("func test2_Other() throws {}", "func test2_Other() throws { sleep(20) }")})
TEST_ONLY_FPS = ui_groups.Groups(TEST_ONLY).fingerprints()
# A commit after HEAD that only changes comments and indentation in the same file: not a fix.
COMMENT_ONLY = repo(**{"App__AlbumistUITests__FlowUITests.swift":
                       FLOW.replace("    func test2_Other", "    // waits 20 s, measured in run 1\n  func test2_Other")})
COMMENT_ONLY_FPS = ui_groups.Groups(COMMENT_ONLY).fingerprints()
# The same app where the device group reads the quick switch (ALBUMIST_UI_QUICK, test02 skips).
QUICK_DEVICE = DEVICE.replace("func test02_Cold() {", 'func test02_Cold() {\n        if env["ALBUMIST_UI_QUICK"] == "1" { return }')
QUICK = repo(**{"App__AlbumistUITests__DeviceUITests.swift": QUICK_DEVICE})
QUICK_FULL, QUICK_FAST = ui_groups.Groups(QUICK).fingerprints(), ui_groups.Groups(QUICK).fingerprints(quick=True)
NOW = datetime(2026, 11, 20, tzinfo=timezone.utc)
FAILED_LOG = "Test Case '-[AlbumistUITests.DeviceUITests test01_Hot]' failed (3.0 seconds).\n"
FIXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures")


def proof_log(job_id):
    """The lines of a real job's log that show which tests failed in it (fixtures/report_only: its error lines and
    XCTest's "Test Case ... failed" lines, also as UI_LIVE), for REPORT_ONLY_PROOF."""
    with open(os.path.join(FIXTURES, "report_only", f"{job_id}.txt"), encoding="utf-8") as f:
        return f.read()


def name(group, app=APP, tests=None, prefix=""):
    tests = tests or FPS[group]
    return f"{prefix}UI {TITLES[group]} [{group} app {app[:12]} tests {tests[:12]}]"


def job(group, conclusion="success", step="success", job_id=None, end="2026-11-19T12:00:00Z", **kw):
    steps = [{"name": "Set up job", "conclusion": "success"}, {"name": "Wait for the simulator", "conclusion": "success"},
             {"name": "Run UI tests", "conclusion": step, "started_at": "2026-11-19T11:00:00Z"}]
    if conclusion == "boot":
        conclusion = "failure"
        steps[1]["conclusion"], steps[2] = "failure", {"name": "Run UI tests", "conclusion": "skipped"}
    return {"id": job_id or hash((group, end, conclusion)) % 10**9, "name": name(group, **kw), "conclusion": conclusion,
            "started_at": "2026-11-19T11:00:00Z", "completed_at": end, "steps": steps, "run_attempt": 1,
            "html_url": f"https://example/job/{group}"}


def run(run_id, sha, jobs, event="workflow_dispatch", workflow="ui.yml", repo_name="owner/repo",
        created="2026-11-19T10:00:00Z", merge=None):
    """A run; a pull request run tests `merge` (its run-name ends "[merge <sha>]"), by default `sha`."""
    title = f"[merge {merge or sha}] A pull request" if event == "pull_request" and merge != "" else "A title"
    return ({"id": run_id, "run_number": run_id, "head_sha": sha, "event": event, "path": f".github/workflows/{workflow}",
             "created_at": created, "display_title": title, "status": "completed", "run_attempt": 1,
             "head_repository": {"full_name": repo_name}}, jobs)


class FakeVerifier:
    """sha -> (app, group fingerprints[, quick fingerprints]) as git would compute them."""

    def __init__(self, commits, changed=None):
        self.commits, self.changed = commits, changed or {}

    def app(self, sha):
        return self.commits.get(sha, (None, {}))[0]

    def may_have(self, app, shas):
        return set(shas)

    def matches(self, entry):
        app, *fps = self.commits.get(entry["sha"], (None, {}))
        keys = {f.get(entry["group"], "")[:12] for f in fps} - {""}
        return bool(app) and app[:12] == entry["app"] and entry["tests"] in keys

    def changed_since(self, sha):
        return self.changed.get(sha)

    def linux_core(self, sha):
        return self.commits.get(sha, (None, {}))[1].get("core-linux")

    def test_keys(self, sha, core=False):
        _, *fps = self.commits.get(sha, (None, {}))
        return {v[:12] for f in fps for v in f.values() if core or v != f.get(ui_groups.CORE_GROUP)}


VERIFIER = FakeVerifier({"a" * 40: (APP, FPS), "b" * 40: (APP, TEST_ONLY_FPS), "c" * 40: ("f" * 64, {}),
                         "k" * 40: (APP, COMMENT_ONLY_FPS),
                         "q" * 40: (APP, QUICK_FULL, QUICK_FAST)})


def fake_api(runs, annotations=None, fail=False, per_page=None, logs=None):
    """The REST API over `runs`. logs: job id -> log text, or an exception to raise; a job not
    in it has a log with a failed test case."""
    calls = []

    def call(path, **params):
        calls.append(path)
        if fail:
            raise ui_evidence.ApiError("down")
        match = re.fullmatch(r"actions/workflows/(\S+)/runs", path)
        if match:
            low, high = params.get("created", "..~").split("..")
            listed = [r for r, _ in runs if r["path"].endswith("/" + match.group(1)) and low <= r["created_at"] <= high
                      and params.get("event") in (None, r["event"]) and params.get("branch") in (None, r.get("head_branch"))
                      and params.get("head_sha") in (None, r["head_sha"])]
            listed.sort(key=lambda r: r["created_at"], reverse=True)
            size = per_page or params.get("per_page", 100)
            page = params.get("page", 1)
            return {"total_count": len(listed), "workflow_runs": listed[(page - 1) * size:page * size]}
        match = re.fullmatch(r"actions/jobs/(\d+)/logs", path)
        if match:
            text = (logs or {}).get(int(match.group(1)), FAILED_LOG)
            if isinstance(text, Exception):
                raise text
            return text
        match = re.fullmatch(r"actions/runs/(\d+)/jobs", path)
        if match:
            jobs = next(j for r, j in runs if r["id"] == int(match.group(1)))
            return {"total_count": len(jobs), "jobs": jobs}
        match = re.fullmatch(r"actions/runs/(\d+)", path)
        if match:
            return next(r for r, _ in runs if r["id"] == int(match.group(1)))
        if path.startswith("check-runs/"):
            return (annotations or {}).get(path, [])
        raise AssertionError(path)
    call.calls = calls
    return call


class ClassifyTests(unittest.TestCase):
    def test_results(self):
        self.assertEqual(ui_evidence.classify(job("device")), "green")
        self.assertEqual(ui_evidence.classify(job("device", "failure", "failure")), "red")
        # A timeout stops the running test step: red, like earlier_attempts.py.
        self.assertEqual(ui_evidence.classify(job("device", "failure", "cancelled")), "red")
        # Cancelled while the tests ran (a run cancelled by hand, a lost runner): red as well.
        self.assertEqual(ui_evidence.classify(job("device", "cancelled", "cancelled")), "red")
        self.assertEqual(ui_evidence.classify(job("device", "timed_out", "cancelled")), "red")
        # No test ran: a simulator that did not boot, a run cancelled before the step, a job that
        # still runs, or "No test result (...)" (ui_tests.py exit 75, step green).
        self.assertEqual(ui_evidence.classify(job("device", "boot")), "none")
        before = job("device", "cancelled", "cancelled")
        before["steps"][2] = {"name": "Run UI tests", "conclusion": "skipped"}
        self.assertEqual(ui_evidence.classify(before), "none")
        never = job("device", "cancelled")
        del never["steps"][2]
        self.assertEqual(ui_evidence.classify(never), "none")
        self.assertEqual(ui_evidence.classify(dict(job("device"), status="in_progress", conclusion=None)), "none")
        lost = job("device", "failure")
        lost["steps"].append({"name": "No test result (simulator or XCTest failed in every pass)", "conclusion": "failure"})
        self.assertEqual(ui_evidence.classify(lost), "none")

    def test_no_mac_is_no_result(self):
        from test_ui_replace import LOST_74, PR74, Z28, job_by_id, load
        lost = job_by_id(load(Z28, PR74), next(iter(LOST_74.values())))
        self.assertEqual(ui_evidence.results([run(7, "a" * 40, [lost])], logs=lambda _: self.fail("no Mac"))[0]["result"], "none")

    def test_a_simulator_that_never_booted_is_no_result(self):
        runs = [run(7, "a" * 40, [job("device", "boot")])]
        self.assertEqual(ui_evidence.results(runs, logs=lambda _: self.fail("no tests"))[0]["result"], "none")

    def test_cancel_before_the_first_test_is_no_result(self):
        runs = [run(7, "a" * 40, [job("device", "cancelled", "cancelled")])]
        log = "UI_PASS device first: -only-testing:AlbumistUITests/DeviceUITests\n##[error]The operation was canceled.\n"
        self.assertEqual(ui_evidence.results(runs, logs=lambda _: log)[0]["result"], "none")

    def test_job_names_from_ui_yml_are_found(self):
        with open(os.path.join(ui_groups.ROOT, ".github", "workflows", "ui.yml"), encoding="utf-8") as f:
            workflow = f.read()
        template = re.search(r"\n    name: (UI \$\{\{ matrix.title \}\} .*)\n", workflow).group(1)
        rendered = (template.replace("${{ matrix.title }}", "device conditions").replace("${{ matrix.group }}", "device")
                    .replace("${{ matrix.app }}", "0123456789ab").replace("${{ matrix.tests }}", "ba9876543210"))
        for prefix in ("", "UI flow / "):  # on its own, and called by testflight.yml
            match = ui_evidence.JOB_NAME.search(prefix + rendered)
            self.assertEqual(match.groups(), ("device", "0123456789ab", "ba9876543210"))
        self.assertIsNone(ui_evidence.JOB_NAME.search("UI summary (retries and flaky tests)"))

    def test_carried_over_jobs_count_once(self):
        green = job("device", job_id=1)
        again = dict(green, id=2, run_attempt=2)
        self.assertEqual(len(ui_evidence.results([run(5, "a" * 40, [green, again])])), 1)


class DecideTests(unittest.TestCase):
    def decide(self, group, runs, fps=FPS):
        return ui_evidence.decide(group, APP, fps[group], ui_evidence.results(runs), VERIFIER)

    def test_green_from_another_run_is_evidence(self):
        d = self.decide("device", [run(1, "a" * 40, [job("device")])])
        self.assertEqual(d["state"], "green")
        self.assertEqual(d["evidence"]["run_id"], 1)

    def test_a_red_rerun_to_green_without_a_fix_stays_red(self):
        runs = [run(1, "a" * 40, [job("other", "failure", "failure", end="2026-11-19T10:00:00Z")]),
                run(2, "a" * 40, [job("other", end="2026-11-19T12:00:00Z")])]
        d = self.decide("other", runs)
        self.assertEqual(d["state"], "red")
        self.assertEqual([e["run_id"] for e in d["reds"]], [1])

    def test_a_fixed_test_has_a_new_key_and_its_old_red_is_only_listed(self):
        runs = [run(1, "a" * 40, [job("other", "failure", "failure")]),
                run(2, "b" * 40, [job("other", tests=TEST_ONLY_FPS["other"])])]
        d = self.decide("other", runs, TEST_ONLY_FPS)
        self.assertEqual(d["state"], "green")
        self.assertEqual([e["run_id"] for e in d["older_reds"]], [1])

    def test_a_comment_change_is_no_fix_and_the_red_stays(self):
        # Prüfer B G5-04: a red (flaky) test must not get out of its lock by a comment edit in its
        # test file and one green run. The comment commit has the same key, so its green does not count.
        self.assertEqual(COMMENT_ONLY_FPS, FPS)
        runs = [run(1, "a" * 40, [job("other", "failure", "failure", end="2026-11-19T10:00:00Z")]),
                run(2, "k" * 40, [job("other", tests=COMMENT_ONLY_FPS["other"], end="2026-11-19T12:00:00Z")])]
        d = self.decide("other", runs, COMMENT_ONLY_FPS)
        self.assertEqual(d["state"], "red")
        self.assertEqual([e["run_id"] for e in d["reds"]], [1])
        self.assertEqual(d["older_reds"], [])

    def test_greens_that_do_not_match_their_commit_or_other_apps_do_not_count(self):
        # The name claims this app, but git says commit c has another app.
        self.assertEqual(self.decide("device", [run(1, "c" * 40, [job("device")])])["state"], "missing")
        self.assertEqual(len(self.decide("device", [run(1, "c" * 40, [job("device")])])["unverified"]), 1)
        self.assertEqual(self.decide("device", [run(1, "a" * 40, [job("device", app="e" * 64)])])["state"], "missing")
        # No test ran: no result.
        self.assertEqual(self.decide("device", [run(1, "a" * 40, [job("device", "boot")])])["state"], "missing")


class HistoryTests(unittest.TestCase):
    def test_forks_and_other_apps_are_left_out_and_the_current_run_is_read(self):
        runs = [run(1, "a" * 40, [job("device")]),
                run(2, "c" * 40, [job("device")]),                      # another app: its jobs are not even read
                run(3, "d" * 40, [job("full")], event="pull_request", repo_name="fork/repo"),
                run(4, "e" * 40, [job("small")], event="pull_request", merge="a" * 40),  # tests merge commit a
                run(5, "e" * 40, [job("small")], event="pull_request", merge="c" * 40),  # merge with another app
                run(6, "e" * 40, [job("small")], event="pull_request", merge=""),        # older run: merge unknown
                run(7, "9" * 40, [job("small")]),                       # commit unknown to git (rebased away)
                run(8, "a" * 40, [job("full")], created="2026-11-17T23:00:00Z"),  # before any fingerprint
                run(9, "c" * 40, [job("other")], workflow="testflight.yml")]  # the current run: always
        call = fake_api(runs)
        history = ui_evidence.fetch_history(APP, 9, VERIFIER, call=call, now=NOW)
        self.assertEqual(sorted(r["id"] for r, _ in history), [1, 4, 6, 7, 9])
        self.assertNotIn("actions/runs/2/jobs", call.calls)
        self.assertNotIn("actions/runs/5/jobs", call.calls)
        # A pull request's results are those of the merge commit it tested.
        entries = ui_evidence.results(history)
        self.assertEqual({e["run_id"]: e["sha"] for e in entries}[4], "a" * 40)

    def test_every_page_and_every_range_is_read(self):
        runs = [run(i, "a" * 40, [job("device", job_id=i)], created=f"2026-11-19T{i:02d}:00:00Z") for i in range(1, 8)]
        call = fake_api(runs, per_page=3)
        history = ui_evidence.fetch_history(APP, None, VERIFIER, call=call, now=NOW)
        self.assertEqual(sorted(r["id"] for r, _ in history), list(range(1, 8)))
        self.assertEqual(call.calls.count("actions/workflows/ui.yml/runs"), 3)
        # More runs than the API lists for one filter: the range is split, nothing is left out.
        saved = ui_evidence.MAX_LISTED
        ui_evidence.MAX_LISTED = 2
        self.addCleanup(setattr, ui_evidence, "MAX_LISTED", saved)
        call = fake_api(runs, per_page=3)
        history = ui_evidence.fetch_history(APP, None, VERIFIER, call=call, now=NOW)
        self.assertEqual(sorted(r["id"] for r, _ in history), list(range(1, 8)))
        # Only within one second it cannot be split.
        same = [run(i, "a" * 40, [], created="2026-11-19T01:00:00Z") for i in range(1, 4)]
        with self.assertRaisesRegex(ui_evidence.CoverageError, "within one second"):
            ui_evidence.fetch_history(APP, None, VERIFIER, call=fake_api(same), now=NOW)

    def test_runs_with_only_older_test_code_are_read_while_calls_are_left(self):
        older = FakeVerifier(dict(VERIFIER.commits, **{"o" * 40: (APP, {g: "0" * 64 for g in NAMES})}))
        runs = [run(i, "o" * 40, [job("device", tests="0" * 64, job_id=i)], created=f"2026-11-19T0{i}:00:00Z")
                for i in range(1, 5)]
        runs.append(run(9, "a" * 40, [job("device", job_id=9)]))
        keys = ui_evidence.keys(ui_groups.Groups(HEAD))
        info = {}
        history = ui_evidence.fetch_history(APP, None, older, call=fake_api(runs), now=NOW, keys=keys, info=info)
        self.assertEqual(len(history), 5)
        self.assertEqual(info["older_skipped"], 0)
        saved = ui_evidence.MAX_CALLS
        # Three listings (ui.yml, testflight.yml, ui-stress.yml), run 9, one older run.
        ui_evidence.MAX_CALLS = ui_evidence.RESERVED_CALLS + 5
        self.addCleanup(setattr, ui_evidence, "MAX_CALLS", saved)
        history = ui_evidence.fetch_history(APP, None, older, call=fake_api(runs), now=NOW, keys=keys, info=info)
        self.assertEqual(sorted(r["id"] for r, _ in history), [4, 9])
        self.assertEqual(info["older_skipped"], 3)

    def test_a_run_whose_test_code_cannot_be_read_is_never_passed_over(self):
        """Its reds may be this content's: read like the run of an unknown commit, also when the calls run out."""
        unread = FakeVerifier(dict(VERIFIER.commits, **{"o" * 40: (APP, {g: "0" * 64 for g in NAMES}), "u" * 40: (APP, {}, {})}))
        runs = [run(i, "o" * 40, [job("device", tests="0" * 64, job_id=i)], created=f"2026-11-19T0{i}:00:00Z") for i in range(2, 5)]
        runs += [run(1, "u" * 40, [job("device", job_id=1)], created="2026-11-19T01:00:00Z"), run(9, "a" * 40, [job("device", job_id=9)])]
        keys, info, saved = ui_evidence.keys(ui_groups.Groups(HEAD)), {}, ui_evidence.MAX_CALLS
        # Three listings, runs 9 and 1; no call is left for the runs with older test code.
        ui_evidence.MAX_CALLS = ui_evidence.RESERVED_CALLS + 5
        self.addCleanup(setattr, ui_evidence, "MAX_CALLS", saved)
        history = ui_evidence.fetch_history(APP, None, unread, call=fake_api(runs), now=NOW, keys=keys, info=info)
        self.assertEqual(sorted(r["id"] for r, _ in history), [1, 9])
        self.assertEqual(info["older_skipped"], 3)

    def test_the_call_budget(self):
        runs = [run(i, "a" * 40, [job("device", job_id=i)]) for i in range(1, 6)]
        call = ui_evidence.counted(fake_api(runs), limit=3)
        with self.assertRaisesRegex(ui_evidence.CoverageError, "more than 3 API calls"):
            ui_evidence.fetch_history(APP, None, VERIFIER, call=call, now=NOW)


class PrefetchTests(unittest.TestCase):
    """Verifier.prefetch (C, 2.12.2026): the commits of the runs the gate reads come in as few
    `git fetch` calls as possible; the verdict of full UI run 46848285102 fetched 285 merge
    commits one by one (175 s of its 3 min)."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = folder.name
        self.origin = os.path.join(self.root, "origin.git")
        work = os.path.join(self.root, "work")
        self.git(self.root, "init", "--quiet", "--bare", "-b", "main", self.origin)
        # Like GitHub: a commit is fetched by its id alone, also one no branch names.
        self.git(self.origin, "config", "uploadpack.allowAnySHA1InWant", "true")
        self.git(self.root, "init", "--quiet", "-b", "main", work)
        self.commit(work, "base")
        self.git(work, "remote", "add", "origin", self.origin)
        self.git(work, "push", "--quiet", "origin", "main")
        # Merge commits of pull request runs: under refs/pull/, which a clone does not fetch.
        self.merges = []
        for n in (1, 2, 3):
            self.commit(work, f"merge {n}")
            sha = self.git(work, "rev-parse", "HEAD")
            self.git(work, "push", "--quiet", "origin", f"HEAD:refs/pull/{n}/merge")
            self.merges.append(sha)
        self.clone = os.path.join(self.root, "clone")
        # --no-local: a local clone would copy every object, also those no branch names.
        self.git(self.root, "clone", "--quiet", "--no-local", "--no-tags", self.origin, self.clone)
        self.base = self.git(self.clone, "rev-parse", "HEAD")

    @staticmethod
    def git(cwd, *args):
        import subprocess
        out = subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@example.invalid", *args], cwd=cwd,
                             capture_output=True, text=True)
        if out.returncode != 0:
            raise AssertionError(f"git {' '.join(args)}: {out.stderr}")
        return out.stdout.strip()

    def commit(self, work, text):
        with open(os.path.join(work, "App.swift"), "w", encoding="utf-8") as f:
            f.write(text)
        self.git(work, "add", "App.swift")
        self.git(work, "commit", "--quiet", "-m", text)

    def counting(self):
        import subprocess
        real = subprocess.run
        calls = []

        def run(command, *args, **kwargs):
            calls.append(list(command))
            return real(command, *args, **kwargs)
        return calls, run

    def test_the_key_of_the_linux_core_tests_changes_with_them_alone(self):
        # Second review of A176, round 2 (C): were a document part of it, a red would turn into one "with other core tests".
        work = os.path.join(self.root, "work")

        def key(path, text):
            os.makedirs(os.path.dirname(os.path.join(work, path)), exist_ok=True)
            with open(os.path.join(work, path), "w", encoding="utf-8") as f:
                f.write(text)
            self.git(work, "add", path)
            self.git(work, "commit", "--quiet", "-m", path)
            sha = self.git(work, "rev-parse", "HEAD")
            self.git(work, "push", "--quiet", "origin", "HEAD:refs/heads/main")
            self.git(self.clone, "fetch", "--quiet", "origin", "main")
            verifier = ui_evidence.Verifier(cwd=self.clone)
            self.assertEqual(verifier.linux_core(sha), ui_groups.linux_core_fingerprint(ui_groups.GitTree(sha, self.clone)))
            return verifier.linux_core(sha)
        first = key("Tests/AlbumistCoreTests/A.swift", "// one")
        self.assertRegex(first, "^[0-9a-f]{12,}$")
        for path in ("docs/PRIVACY.md", "Sources/AlbumistCore/A.swift", "App/AlbumistTests/A.swift"):
            self.assertEqual(key(path, "text"), first, path)
        self.assertNotEqual(key("Tests/AlbumistCoreTests/A.swift", "// two"), first)
        self.assertEqual(key("Tests/AlbumistCoreTests/A.swift", "// one"), first)
        self.assertIsNone(ui_evidence.Verifier(cwd=self.clone).linux_core("d" * 40))

    def test_only_commits_with_these_sources_can_have_this_app(self):
        # A189: one git call for all commits instead of a fingerprint for each (70 ms, 636 commits on 23.12.2026).
        work, shas = os.path.join(self.root, "work"), []
        for path, text in (("Sources/A.swift", "// one"), ("docs/A.md", "text"), ("App/B.swift", "// app"), ("Sources/A.swift", "// two"),
                           ("Sources/A.swift", "// one")):
            os.makedirs(os.path.dirname(os.path.join(work, path)), exist_ok=True)
            with open(os.path.join(work, path), "w", encoding="utf-8") as f:
                f.write(text)
            self.git(work, "add", path)
            self.git(work, "commit", "--quiet", "-m", path)
            shas.append(self.git(work, "rev-parse", "HEAD"))
        first, docs, app, other, back = shas
        verifier, unknown = ui_evidence.Verifier(cwd=work), "d" * 40
        before = self.git(work, "rev-parse", f"{first}~1")  # no folder Sources: git cannot tell, so it stays in
        self.assertEqual(verifier.with_these_sources([*shas, before, unknown, None, "no commit"]), {first, docs, app, back, before, unknown})
        self.assertEqual({sha for sha in shas if verifier.app(sha) == verifier.app(back)}, {app, back} - {other})
        self.assertEqual(verifier.with_these_sources(shas, head=other), {other})
        self.assertEqual(verifier.with_these_sources(shas, head=unknown), set(shas))  # nothing to compare with: all of them
        self.assertEqual(verifier.with_these_sources([]), set())
        # Z449: asked with the app's fingerprint. HEAD is `back`; any other app cannot be compared with it, so nothing is left out.
        self.assertEqual(verifier.may_have(verifier.app(back), [*shas, unknown, "no commit"]), {first, docs, app, back, unknown, "no commit"})
        self.assertEqual(verifier.may_have(verifier.app(other), [*shas, unknown]), {*shas, unknown})
        with tempfile.TemporaryDirectory() as empty:
            self.git(empty, "init", "--quiet")  # no HEAD to compare with
            self.assertEqual(ui_evidence.Verifier(cwd=empty).may_have(verifier.app(back), shas), set(shas))
        for path in ("Sources/A.swift", "Sources/AlbumistCore/Resources/A.md", "Sources/Tests/docs/A.txt"):
            self.assertTrue(ui_groups.is_app(path), path)

    def test_no_file_under_sources_has_a_mode_of_its_own(self):
        # Second review of Z449, M2: a commit that changes only a file's mode under Sources has the same app and another
        # folder id, so its reds would be passed over. In 2,404 commits there was none; if one is ever needed here, the
        # comparison of the folders (Verifier.with_these_sources) has to go first.
        listed = subprocess.run(["git", "ls-tree", "-r", "HEAD", "Sources"], cwd=ui_groups.ROOT, capture_output=True, text=True, check=True)
        modes = {line.split()[0] for line in listed.stdout.splitlines()}
        self.assertEqual(modes, {"100644"})

    def test_missing_commits_come_in_one_fetch_and_are_not_asked_for_again(self):
        verifier = ui_evidence.Verifier(cwd=self.clone)
        calls, run = self.counting()
        with mock.patch.object(ui_evidence.subprocess, "run", side_effect=run):
            self.assertEqual(verifier.prefetch(self.merges + [self.base, None, "not a commit"]), 3)
            fetches = [c for c in calls if c[:2] == ["git", "fetch"]]
            self.assertEqual(len(fetches), 1)
            self.assertEqual(sorted(fetches[0][5:]), sorted(self.merges))
            calls.clear()
            for sha in self.merges + [self.base]:
                self.assertTrue(verifier._have(sha))
            self.assertEqual(calls, [])
            self.assertEqual(verifier.prefetch(self.merges), 0)
        for sha in self.merges:
            self.assertIsNotNone(verifier.app(sha))

    def light_clone(self):
        """A checkout as the plan's (ui.yml, `filter`): whole history without the larger files that are not checked out."""
        for key in ("uploadpack.allowFilter", "uploadpack.allowAnySHA1InWant"):
            self.git(self.origin, "config", key, "true")
        light = os.path.join(self.root, "light")
        self.git(self.root, "clone", "--quiet", "--no-local", "--no-tags", "--filter=blob:limit=4",
                 "file://" + self.origin, light)
        return light

    def test_a_light_checkout_asks_what_it_has_without_fetching_and_finds_the_same(self):
        """BEFUNDE Z364, 22.12.2026: in a partial clone git fetches every object it is only asked about, one call each;
        the first plan with such a checkout took minutes instead of 20 seconds."""
        full = ui_evidence.Verifier(cwd=self.clone)
        full.prefetch(self.merges)
        light = self.light_clone()
        trace = os.path.join(self.root, "trace")
        verifier = ui_evidence.Verifier(cwd=light)
        with mock.patch.dict(os.environ, {"GIT_TRACE": trace}):
            self.assertEqual(verifier._missing(self.merges), self.merges)
            # A tree git does not have is an error at once, not a fetch.
            with self.assertRaisesRegex(ValueError, "no commit"):
                ui_groups.GitTree(self.merges[0], cwd=light)
        with open(trace, encoding="utf-8") as f:
            self.assertNotIn("fetch", f.read())
        self.assertEqual(verifier.prefetch(self.merges), 3)
        self.assertEqual([verifier.app(sha) for sha in self.merges], [full.app(sha) for sha in self.merges])
        # A commit that no batch asked for: git's own fetch (negotiationAlgorithm) never comes before the one that is made.
        alone = os.path.join(self.root, "alone")
        with mock.patch.dict(os.environ, {"GIT_TRACE": alone}):
            self.assertTrue(ui_evidence.Verifier(cwd=light)._have("d" * 40))
        with open(alone, encoding="utf-8") as f:
            text = f.read()
        self.assertIn("built-in: git fetch --quiet --no-tags origin " + "d" * 40, text)
        self.assertNotIn("negotiationAlgorithm", text)

    def test_a_file_the_light_checkout_cannot_get_is_an_error_not_a_missing_file(self):
        light = self.light_clone()
        self.git(light, "fetch", "--quiet", "--no-tags", "origin", self.merges[0])
        tree = ui_evidence.ui_groups.GitTree(self.merges[0], cwd=light)
        self.assertIsNone(tree.read("no-such-file"))
        self.git(light, "remote", "set-url", "origin", "file:///nowhere")
        with self.assertRaisesRegex(ValueError, "App.swift of .* unreadable"):
            tree.read("App.swift")

    def test_a_commit_the_remote_no_longer_has_is_found_alone_and_never_fetched_again(self):
        gone = "d" * 40
        verifier = ui_evidence.Verifier(cwd=self.clone)
        calls, run = self.counting()
        with mock.patch.object(ui_evidence.subprocess, "run", side_effect=run):
            self.assertEqual(verifier.prefetch(self.merges + [gone]), 4)
            self.assertEqual(verifier.gone, {gone})
            self.assertEqual(verifier.present, set(self.merges))
            calls.clear()
            self.assertIsNone(verifier.app(gone))
            self.assertFalse(any(c[:2] == ["git", "fetch"] for c in calls))
        for sha in self.merges:
            self.assertIsNotNone(verifier.app(sha))

    def test_the_same_fingerprints_as_one_fetch_each(self):
        alone = ui_evidence.Verifier(cwd=self.clone)
        expected = {sha: alone.app(sha) for sha in self.merges}
        fresh = os.path.join(self.root, "fresh")
        self.git(self.root, "clone", "--quiet", "--no-local", "--no-tags", self.origin, fresh)
        batched = ui_evidence.Verifier(cwd=fresh)
        batched.prefetch(self.merges)
        self.assertEqual({sha: batched.app(sha) for sha in self.merges}, expected)
        self.assertTrue(all(expected.values()))

    def fetches(self, calls):
        return [c for c in calls if c[:2] == ["git", "fetch"]]

    def test_several_batches_and_a_gone_commit_in_one_of_them(self):
        gone = "d" * 40
        verifier = ui_evidence.Verifier(cwd=self.clone)
        calls, run = self.counting()
        with mock.patch.object(ui_evidence.Verifier, "PREFETCH_CHUNK", 2), \
                mock.patch.object(ui_evidence.subprocess, "run", side_effect=run):
            self.assertEqual(verifier.prefetch(self.merges + [gone]), 4)
            fetches = self.fetches(calls)
            # Two batches of two (sorted); the one with the gone commit fails and is split in two.
            first = sorted(self.merges + [gone]).index(gone) < 2
            self.assertEqual([len(f) - 5 for f in fetches], [2, 1, 1, 2] if first else [2, 2, 1, 1])
            self.assertEqual((verifier.gone, verifier.present), ({gone}, set(self.merges)))
            calls.clear()
            self.assertEqual([verifier._have(sha) for sha in self.merges + [gone]], [True] * 4)
            self.assertEqual(calls, [])

    def test_a_remote_that_refuses_everything_is_split_no_further_after_the_limit(self):
        # Review K1 (2.12.2026): halving down to every single commit took 2N-1 calls for N; after
        # PREFETCH_GONE_LIMIT refused commits a batch is tried once more, not split, and what it
        # holds is left to _have, one fetch each as before.
        self.git(self.clone, "remote", "set-url", "origin", os.path.join(self.root, "nowhere.git"))
        unknown = [f"{n:x}" * 40 for n in range(1, 11)]
        verifier = ui_evidence.Verifier(cwd=self.clone)
        calls, run = self.counting()
        with mock.patch.object(ui_evidence.Verifier, "PREFETCH_GONE_LIMIT", 3), \
                mock.patch.object(ui_evidence.subprocess, "run", side_effect=run):
            self.assertEqual(verifier.prefetch(unknown), 10)
            # 10, 5, 2, 1, 1, 3, 1: three commits found alone; then the 2 and the 5 left once each.
            self.assertEqual([len(f) - 5 for f in self.fetches(calls)], [10, 5, 2, 1, 1, 3, 1, 2, 5])
            self.assertEqual((verifier.fetches, len(verifier.gone), verifier.present), (9, 3, set()))
            calls.clear()
            self.assertEqual([verifier.app(sha) for sha in unknown], [None] * 10)
            self.assertEqual(len(self.fetches(calls)), 7)

    def test_after_the_limit_later_batches_still_come_in_one_fetch(self):
        # Review round 2 (R2-K1): with the limit reached, a later batch without a gone commit is
        # still fetched whole. Both gone ids sort before every real commit id.
        gone = ["0" * 40, "0" * 39 + "1"]
        verifier = ui_evidence.Verifier(cwd=self.clone)
        calls, run = self.counting()
        with mock.patch.object(ui_evidence.Verifier, "PREFETCH_GONE_LIMIT", 1), \
                mock.patch.object(ui_evidence.Verifier, "PREFETCH_CHUNK", 2), \
                mock.patch.object(ui_evidence.subprocess, "run", side_effect=run):
            self.assertEqual(verifier.prefetch(self.merges + gone), 5)
            self.assertEqual([len(f) - 5 for f in self.fetches(calls)], [2, 1, 1, 2, 1])
            self.assertEqual((verifier.gone, verifier.present), (set(gone), set(self.merges)))

    def test_fetch_history_says_what_prefetch_did(self):
        class Prefetching(FakeVerifier):
            fetches, gone = 2, {"d" * 40}

            def prefetch(self, shas):
                return 3

        runs = [run(1, "a" * 40, [job("device")]), run(9, "c" * 40, [job("other")], workflow="testflight.yml")]
        with contextlib.redirect_stdout(io.StringIO()) as out:
            ui_evidence.fetch_history(APP, 9, Prefetching(VERIFIER.commits), call=fake_api(runs), now=NOW)
        self.assertRegex(out.getvalue(), r"^UI_PREFETCH 3 commit\(s\) of earlier runs missing here: 2 git fetch, "
                                         r"1 no longer on the remote, \d+\.\d s\n$")

    def test_fetch_history_reads_the_fingerprints_of_runs_with_these_sources_alone(self):
        # Z449: the history is the same with and without `may_have`; without it every commit's fingerprint was read.
        work, shas = os.path.join(self.root, "sources"), {}
        self.git(self.root, "init", "--quiet", work)
        for name, path, text in (("old", "Sources/A.swift", "// old"), ("mine", "Sources/A.swift", "// now"), ("docs", "docs/A.md", "text"),
                                 ("app", "App/Albumist/B.swift", "// app"), ("back", "App/Albumist/B.swift", "// now"), ("head", "docs/A.md", "more")):
            os.makedirs(os.path.dirname(os.path.join(work, path)), exist_ok=True)
            with open(os.path.join(work, path), "w", encoding="utf-8") as f:
                f.write(text)
            self.git(work, "add", path)
            self.git(work, "-c", "user.name=t", "-c", "user.email=t@example.invalid", "commit", "--quiet", "-m", name)
            shas[name] = self.git(work, "rev-parse", "HEAD")
        runs = [run(i, sha, [job("device")]) for i, sha in enumerate([*shas.values(), "d" * 40], 1)]
        runs.append(run(9, shas["old"], [job("other")], workflow="testflight.yml"))  # the current run: always read
        app = ui_evidence.Verifier(cwd=work).app(shas["head"])
        self.assertEqual(app, ui_evidence.Verifier(cwd=work).app(shas["back"]))
        found = {}
        for with_filter in (True, False):
            verifier = ui_evidence.Verifier(cwd=work)
            if not with_filter:
                verifier.may_have = lambda app, shas: set(shas)
            with mock.patch.object(ui_groups, "app_fingerprint", side_effect=ui_groups.app_fingerprint) as read, \
                    contextlib.redirect_stdout(io.StringIO()) as out:
                history = ui_evidence.fetch_history(app, 9, verifier, call=fake_api(runs), now=NOW)
            self.assertEqual("UI_SOURCES 1 of 7 commits have other sources than this app: not read\n" in out.getvalue(), with_filter)
            found[with_filter] = ([r["id"] for r, _ in history], read.call_count)
        self.assertEqual(sorted(found[True][0]), [5, 6, 7, 9])  # the two of this app, the unknown commit, the current run
        self.assertEqual(found[True][0], found[False][0])
        self.assertEqual((found[True][1], found[False][1]), (5, 6))  # all but the one with other sources
        # An app that is not HEAD's: nothing is left out unread.
        other = ui_evidence.Verifier(cwd=work).app(shas["old"])
        with contextlib.redirect_stdout(io.StringIO()):
            history = ui_evidence.fetch_history(other, 9, ui_evidence.Verifier(cwd=work), call=fake_api(runs), now=NOW)
        self.assertEqual(sorted(r["id"] for r, _ in history), [1, 7, 9])

    def test_a_check_that_fails_leaves_every_commit_to_have(self):
        import subprocess
        real = subprocess.run
        calls = []

        def run(command, *args, **kwargs):
            calls.append(list(command))
            if "--batch-check" in command:
                return subprocess.CompletedProcess(command, 128, "", "fatal: broken")
            return real(command, *args, **kwargs)

        verifier = ui_evidence.Verifier(cwd=self.clone)
        with mock.patch.object(ui_evidence.subprocess, "run", side_effect=run):
            # Every commit counts as missing, the one fetch brings them all; none counts as present.
            self.assertEqual(verifier.prefetch(self.merges + [self.base]), 4)
            self.assertEqual(len(self.fetches(calls)), 1)
            self.assertEqual(verifier.present, set())
            calls.clear()
            got = {sha: verifier.app(sha) for sha in self.merges}
            self.assertEqual(self.fetches(calls), [])
        self.assertEqual(got, {sha: ui_evidence.Verifier(cwd=self.clone).app(sha) for sha in self.merges})
        self.assertTrue(all(got.values()))

    def test_fetch_history_prefetches_the_tested_commits_of_the_runs_it_lists(self):
        asked = []

        class Prefetching(FakeVerifier):
            def prefetch(self, shas):
                asked.append(sorted(s for s in shas if s))
                return 0

        runs = [run(1, "a" * 40, [job("device")]),
                run(4, "e" * 40, [job("small")], event="pull_request", merge="b" * 40),
                run(6, "e" * 40, [job("small")], event="pull_request", merge=""),
                run(9, "c" * 40, [job("other")], workflow="testflight.yml")]
        ui_evidence.fetch_history(APP, 9, Prefetching(VERIFIER.commits), call=fake_api(runs), now=NOW)
        self.assertEqual(asked, [["a" * 40, "b" * 40]])


class RedFromTheLogTests(unittest.TestCase):
    """A job stopped in "Run UI tests" is red only when its log shows a test result."""

    def entries(self, logs, **changes):
        runs = [run(1, "a" * 40, [dict(job("device", "cancelled", "cancelled", job_id=11), **changes)])]
        return ui_evidence.results(runs, logs=ui_evidence.log_reader(fake_api(runs, logs=logs)))[0]["result"]

    def test_quality_error_before_cancel_blocks_a_later_green(self):
        with open(os.path.join(FIXTURES, "hang_gate", "red-gate-proof-48641979696.txt"), encoding="utf-8") as f:
            proof = f.read().split("UI_RESULT proof fail")[0].replace(" proof ", " device ")
        runs = [run(1, "a" * 40, [job("device", "cancelled", "cancelled", job_id=11)]),
                run(9, "a" * 40, [job("device", end="2026-11-19T13:00:00Z")])]
        stamp = "2026-11-19T11:58:10.0000000Z "
        for error in (proof.split("UI_MTC_STATE")[0], stamp + proof.splitlines()[-1],
                      stamp + "##[error]SwiftUI navigation warning in the UI run (a link leads nowhere)",
                      "::error::SwiftUI navigation warning in the UI run (a link leads nowhere)",
                      stamp + "##[error]1 report(s) of UI work off the main thread (UI_MTC lines)"):
            with self.subTest(error=error[-80:]):
                entries = ui_evidence.results(runs, logs=lambda _: error + "\n##[error]The operation was canceled.\n")
                self.assertEqual(ui_evidence.decide("device", APP, FPS["device"], entries, VERIFIER)["state"], "red")
        for line in ("echo UI_QUALITY_GATE device red", "UI_QUALITY_GATE contrast red",
                     "UI_HANG_GATE device mode report, counts from 10000 ms: 1 new, 0 known",
                     "##[error]The first pass did not end before the job's deadline; no test was running, stopped."):
            self.assertEqual(self.entries({11: stamp + line}), "none", line)

    def test_the_last_result_line_of_this_group_decides(self):
        stamp = "2026-11-19T02:01:06.8217400Z "
        self.assertEqual(self.entries({11: stamp + "UI_RESULT device fail\n"}), "red")
        self.assertEqual(self.entries({11: stamp + "UI_RESULT device infra\n" + FAILED_LOG}), "none")
        # Another group's line, a line that only quotes one, or an earlier line do not decide.
        self.assertEqual(self.entries({11: stamp + "UI_RESULT contrast fail\n"}), "none")
        self.assertEqual(self.entries({11: stamp + "echo UI_RESULT device fail\n"}), "none")
        self.assertEqual(self.entries({11: stamp + "UI_RESULT device fail\n" + stamp + "UI_RESULT device pass\n"}),
                         "none")
        # An assertion echoed while its test (continueAfterFailure) still ran, then a cancel: red.
        self.assertEqual(self.entries({11: stamp + "UI_LIVE /x.swift:3: error: -[AlbumistUITests.DeviceUITests test01_Hot] : "
                                           "XCTAssertTrue failed\n" + stamp + "##[error]The operation was canceled.\n"}),
                         "red")
        # A failure echoed while the pass ran (UI_LIVE), then a cancel: red.
        self.assertEqual(self.entries({11: stamp + "UI_LIVE " + FAILED_LOG + stamp + "##[error]The operation was canceled.\n"}),
                         "red")

    def test_a_job_stopped_by_its_time_limit_is_red(self):
        cancelled = "##[error]The operation was canceled.\n"
        self.assertEqual(self.entries({11: cancelled}, started_at="2026-11-19T09:00:00Z",
                                      completed_at="2026-11-19T11:30:00Z"), "red")
        self.assertEqual(self.entries({11: cancelled}, started_at="2026-11-19T09:00:00Z",
                                      completed_at="2026-11-19T10:00:00Z"), "none")
        # Any conclusion but success after the full limit.
        self.assertEqual(self.entries({11: cancelled}, conclusion="failure", started_at="2026-11-19T09:00:00Z",
                                      completed_at="2026-11-19T11:30:00Z"), "red")

    def test_logs(self):
        self.assertEqual(self.entries({}), "red")  # a failed test case
        self.assertEqual(self.entries({11: "UI_VERDICT device first: fail (a test failed)\n"}), "red")
        self.assertEqual(self.entries({11: "UI_RESULT device fail\n"}), "red")
        # Cancelled while a test ran, no result in the log: no result.
        cancelled = "Test Case '-[AlbumistUITests.DeviceUITests test01_Hot]' started.\n##[error]The operation was canceled.\n"
        self.assertEqual(self.entries({11: cancelled}), "none")
        # ui_tests.py's own result line decides: a testmanagerd crash in every pass shows a
        # failed test case but is no result.
        self.assertEqual(self.entries({11: FAILED_LOG + "UI_RESULT device infra\n"}), "none")
        self.assertEqual(self.entries({11: "UI_RESULT device fail\n"}), "red")
        # A log GitHub no longer has (HTTP 404 or 410): red, as its result cannot be checked.
        self.assertEqual(self.entries({11: ui_evidence.LogGone("HTTP Error 410: Gone")}), "red")

    def test_a_log_the_api_did_not_answer_for_is_no_verdict(self):
        # Review P5-08 (d): a log read that failed three times (HTTP 502, a timeout) made a job
        # that was cancelled with nothing failed red, and the gate said "red for this app and this
        # test code ... fix it" though no test had failed and the next call would have read it.
        with self.assertRaises(ui_evidence.ApiError):
            self.entries({11: ui_evidence.ApiError("GitHub API: actions/jobs/11/logs: HTTP Error 502: Bad Gateway")})
        # The same for a job that failed in "Run UI tests": its log tells a test result from a
        # runner that crashed before the tests.
        runs = [run(1, "a" * 40, [job("device", "failure", "failure", job_id=11)])]
        call = fake_api(runs, logs={11: ui_evidence.ApiError("HTTP Error 502: Bad Gateway")})
        with self.assertRaises(ui_evidence.ApiError):
            ui_evidence.results(runs, logs=ui_evidence.log_reader(call))

    def test_the_api_tells_a_gone_log_from_no_answer(self):
        import urllib.error
        from unittest import mock

        def answer(code):
            def urlopen(request, timeout):
                raise urllib.error.HTTPError(request.full_url, code, "x", {}, None)
            return urlopen
        with mock.patch.object(ui_evidence.urllib.request, "urlopen", answer(410)), \
                mock.patch.object(ui_evidence.time, "sleep", lambda s: None):
            with self.assertRaises(ui_evidence.LogGone):
                ui_evidence.api("actions/jobs/11/logs")
            # Not a log: gone, but no LogGone.
            with self.assertRaises(ui_evidence.ApiError) as raised:
                ui_evidence.api("actions/runs/11")
            self.assertNotIsInstance(raised.exception, ui_evidence.LogGone)
        with mock.patch.object(ui_evidence.urllib.request, "urlopen", answer(502)), \
                mock.patch.object(ui_evidence.time, "sleep", lambda s: None):
            with self.assertRaises(ui_evidence.ApiError) as raised:
                ui_evidence.api("actions/jobs/11/logs")
            self.assertNotIsInstance(raised.exception, ui_evidence.LogGone)

    def test_a_red_from_a_gone_log_says_so(self):
        runs = [run(1, "a" * 40, [dict(job("device", "cancelled", "cancelled", job_id=11))])]
        entry = ui_evidence.results(runs, logs=ui_evidence.log_reader(fake_api(runs, logs={11: ui_evidence.LogGone("410")})))[0]
        self.assertEqual((entry["result"], entry["log"]), ("red", "gone"))
        self.assertIn("log gone", ui_evidence.where(entry))

    def test_a_late_log_is_asked_for_again(self):
        """Run 45938312628: the log of a job cancelled two minutes before was not there yet."""
        now = ui_evidence.datetime.now(ui_evidence.timezone.utc)
        ended = (now - ui_evidence.timedelta(minutes=2)).strftime("%Y-%m-%dT%H:%M:%SZ")
        started = (now - ui_evidence.timedelta(minutes=20)).strftime("%Y-%m-%dT%H:%M:%SZ")
        runs = [run(1, "a" * 40, [dict(job("device", "cancelled", "cancelled", job_id=11), started_at=started, completed_at=ended)])]
        ui_evidence.late_tries_left[0] = ui_evidence.LOG_LATE_TRIES
        answers = [None, None, "UI_PASS device first\nThe operation was canceled.\n"]
        waits = []
        with mock.patch.object(ui_evidence.time, "sleep", waits.append):
            entry = ui_evidence.results(runs, logs=lambda job_id: answers.pop(0))[0]
        self.assertEqual((entry["result"], entry["log"]), ("none", ""))
        self.assertEqual(waits, [ui_evidence.LOG_LATE_WAIT] * 2)

    def test_an_old_missing_log_is_not_waited_for_and_stays_red(self):
        runs = [run(1, "a" * 40, [dict(job("device", "cancelled", "cancelled", job_id=11), started_at="2026-11-20T02:30:00Z",
                                        completed_at="2026-11-20T03:00:00Z")])]
        with mock.patch.object(ui_evidence.time, "sleep", lambda s: self.fail("waited for an old log")):
            entry = ui_evidence.results(runs, logs=lambda job_id: None)[0]
        self.assertEqual((entry["result"], entry["log"]), ("red", "gone"))

    def test_a_log_still_missing_after_the_waits_stays_red(self):
        now = ui_evidence.datetime.now(ui_evidence.timezone.utc)
        ended = (now - ui_evidence.timedelta(minutes=1)).strftime("%Y-%m-%dT%H:%M:%SZ")
        started = (now - ui_evidence.timedelta(minutes=20)).strftime("%Y-%m-%dT%H:%M:%SZ")
        runs = [run(1, "a" * 40, [dict(job("device", "cancelled", "cancelled", job_id=11), started_at=started, completed_at=ended)])]
        ui_evidence.late_tries_left[0] = ui_evidence.LOG_LATE_TRIES
        waits = []
        with mock.patch.object(ui_evidence.time, "sleep", waits.append):
            entry = ui_evidence.results(runs, logs=lambda job_id: None)[0]
            # The tries are spent: a second late job is not waited for.
            again = ui_evidence.results(runs, logs=lambda job_id: None)[0]
        self.assertEqual(again["result"], "red")
        self.assertEqual((entry["result"], entry["log"]), ("red", "gone"))
        self.assertEqual(len(waits), ui_evidence.LOG_LATE_TRIES)

    def test_a_job_of_this_run_without_a_log_is_read_from_the_output_it_kept(self):
        """Z13, 29.11.: GitHub stored no log for accessibility job 141173061519, though the job
        kept its records. The output of ui_tests.py the job kept (ui-out-<group>-attempt-<n>)
        stands in for the log, only for a job of this run."""
        with tempfile.TemporaryDirectory() as folder:
            def keep(group, attempt, text):
                os.makedirs(os.path.join(folder, f"ui-out-{group}-attempt-{attempt}"))
                with open(os.path.join(folder, f"ui-out-{group}-attempt-{attempt}", "ui-tests-out.txt"), "w") as f:
                    f.write(text)
            keep("small", 1, "UI_PASS small first\nUI_RESULT small fail\n")
            keep("device", 2, "UI_PASS device first\nThe operation was canceled.\n")
            red = dict(job("small", "cancelled", "cancelled", job_id=21), run_id=7, run_attempt=1)
            stopped = dict(job("device", "cancelled", "cancelled", job_id=22), run_id=7, run_attempt=2)
            earlier = dict(job("small", "cancelled", "cancelled", job_id=23), run_id=6, run_attempt=1)
            env = {"UI_KEPT_LOGS": folder, "GITHUB_RUN_ID": "7"}
            with mock.patch.dict(os.environ, env), mock.patch.object(ui_evidence.time, "sleep", lambda s: None):
                entries = ui_evidence.results([run(7, "a" * 40, [red, stopped]), run(6, "a" * 40, [earlier])],
                                              logs=lambda job_id: None)
            found = {e["job_id"]: (e["result"], e["log"]) for e in entries}
            # A red result in the kept output stays red, now with its evidence.
            self.assertEqual(found[21], ("red", "kept by the job (GitHub has no log)"))
            # Stopped without a result: no result, the group runs again (never green).
            self.assertEqual(found[22], ("none", "kept by the job (GitHub has no log)"))
            # A job of another run is not read from this run's files: red as before.
            self.assertEqual(found[23], ("red", "gone"))
            # Without the folder (or another attempt's file) nothing changes.
            self.assertIsNone(ui_evidence.kept_log(dict(red, run_attempt=3), "small", folder=folder, run_id="7"))
            self.assertIsNone(ui_evidence.kept_log(red, "small", folder="", run_id="7"))

    def test_a_failure_twice_at_the_same_place_is_reported_only_when_listed(self):
        """Owner's rule 29.11.2026 (Fuchs, decision card 20:49 UTC): a test that hangs or fails
        twice at the same place without an app fault is listed in ui-report-only.json; a job whose
        every failure is listed counts as reported (green for the gate, warned), anything else red."""
        entry = {"test": "AccessibilityUITests/test2_EnglishMainScreens",
                 "failure": "en plan lower: 1 accessibility finding(s): contrast audit hung after its one retry", "finding": "A28",
                 "evidence": "jobs 141323131322, 141398073012", "jobs": [141323131322, 141398073012],
                 "since": "2026-11-29 App/Bau"}
        hang = ("x/AccessibilityUITests.swift:591: error: -[AlbumistUITests.AccessibilityUITests "
                "test2_EnglishMainScreens] : failed - en plan lower: 1 accessibility finding(s): contrast audit "
                "hung after its one retry\nTest Case '-[AlbumistUITests.AccessibilityUITests test2_EnglishMainScreens]' "
                "failed (1526.907 seconds).\nUI_RESULT small fail\n")
        other = ("<unknown>:0: error: -[AlbumistUITests.AccessibilityUITests test3_LargestTextDarkModeReduceMotion] : "
                 "Failed to launch app\nTest Case '-[AlbumistUITests.AccessibilityUITests "
                 "test3_LargestTextDarkModeReduceMotion]' failed (996.4 seconds).\n")
        second = ("x: error: -[AlbumistUITests.AccessibilityUITests test2_EnglishMainScreens] : failed - en plan: "
                  "the large title is cut off\n")
        self.assertEqual(ui_evidence.reported_only(hang, [entry]), [entry])
        # Another failed test, or a second failure of the same test that is not listed: red.
        self.assertEqual(ui_evidence.reported_only(hang + other, [entry]), [])
        self.assertEqual(ui_evidence.reported_only(second + hang, [entry]), [])
        # A failed test without any error line (a crash) and a log without failed tests: red.
        self.assertEqual(ui_evidence.reported_only("Test Case '-[A.AccessibilityUITests test2_EnglishMainScreens]' "
                                                   "failed (1 seconds).\n", [entry]), [])
        self.assertEqual(ui_evidence.reported_only("UI_RESULT small fail\n", [entry]), [])
        # The same failure text in another test is not covered.
        moved = hang.replace("test2_EnglishMainScreens", "test4_Landscape")
        self.assertEqual(ui_evidence.reported_only(moved, [entry]), [])
        # Second review b0d4ec71: anything else that ui_tests.py counts as real stays red next to a
        # listed failure (a test that never ended, a restart, a crash, a crash report, a build
        # failure, an accessibility finding that no entry names, an issue, the time allowance).
        a11y = "A11Y_FAIL en plan lower | audit | contrast audit hung after its one retry\n"
        for extra in ("Test Case '-[AlbumistUITests.AccessibilityUITests test4_Landscape]' started.\n"
                      "UI_HANG pass first: AccessibilityUITests.test4_Landscape still running at the job's deadline\n",
                      "Test Case '-[AlbumistUITests.AccessibilityUITests test4_Landscape]' started.\n",
                      "Restarting after unexpected exit, crash, or test timeout in AccessibilityUITests.test4_Landscape()\n",
                      "Fatal error: Unexpectedly found nil while unwrapping an Optional value\n",
                      "UI_CRASH_REPORT first build/Albumist-2026-11-29-062637.ips\n",
                      "2026-11-29T12:00:00.0000000Z Test crashed with signal segv.\n",
                      "** TEST BUILD FAILED **\n", "A11Y_FAIL settings dark | contrast | 2.1 : 1\n", a11y,
                      "Test recorded an issue\n", "exceeded execution time allowance of 10 minutes\n"):
            self.assertEqual(ui_evidence.reported_only(hang + extra, [entry]), [], extra)
        # The accessibility line the listed failure writes itself passes when the entry names it,
        # also with GitHub's time stamps in front.
        named = dict(entry, a11y_fail=["en plan lower | audit | contrast audit hung after its one retry"])
        stamped = "".join("2026-11-29T12:42:21.1885200Z " + line + "\n" for line in (a11y + hang).splitlines())
        self.assertEqual(ui_evidence.reported_only(stamped, [named]), [named])
        self.assertEqual(ui_evidence.reported_only(stamped + "A11Y_FAIL settings | contrast | 2.1\n", [named]), [])
        # Second review round 2 (06781a01): a line that ui_tests.py counts as real is allowed only as a
        # line of a listed test, never elsewhere (another failed test in the new form, a build
        # error, a compiler error, a failed test of another target).
        for extra in ("Test case 'AlbumistUITests.MapUITests/test1()' failed on 'Clone 1' (3 s)\n",
                      "xcodebuild: error: Failed to build workspace Albumist\n",
                      "/x/Foo.swift:3:1: error: cannot find 'x' in scope\n",
                      "Test Case '-[OtherTests.X test1]' failed (1 s).\n",
                      "Test Case '-[AlbumistUITests.AccessibilityUITests test2_EnglishMainScreens]' started.\n" * 2):
            self.assertEqual(ui_evidence.reported_only(hang + extra, [entry]), [], extra)
        # The summary lines of the listed failure pass.
        summary = ("Test Suite 'AccessibilityUITests' failed at 2026-11-29 12:47:42.114.\n"
                   "\t Executed 1 test, with 1 failure (0 unexpected) in 1526.9 (1527.0) seconds\n")
        self.assertEqual(ui_evidence.reported_only(hang + summary, [entry]), [entry])
        # Only XCTest's own words may come before the listed text ("failed - ", "Failed to launch
        # <...> "), nothing else and nothing after it; a test of another target is not covered.
        assertion = hang.replace("failed - en plan", "XCTAssertEqual failed - layout broken - en plan")
        self.assertEqual(ui_evidence.reported_only(assertion, [entry]), [])
        self.assertEqual(ui_evidence.reported_only(hang.replace("its one retry", "its one retry, and more"), [entry]), [])
        self.assertEqual(ui_evidence.reported_only(hang.replace("AlbumistUITests.", "OtherUITests."), [entry]), [])
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "ui-report-only.json")
            with open(path, "w") as f:
                json.dump({"entries": [entry]}, f)
            jobs = [run(1, "a" * 40, [dict(job("small", "failure", "failure", job_id=31))]),
                    run(2, "a" * 40, [dict(job("small", "failure", "failure", job_id=32))])]
            # Both jobs the entry names failed in its test (REPORT_ONLY_PROOF): their logs show it as this one does.
            logs = {31: hang, 32: hang + other, **dict.fromkeys(entry["jobs"], hang)}
            with mock.patch.object(ui_evidence, "REPORT_ONLY_FILE", path), \
                    mock.patch.object(ui_evidence.time, "sleep", lambda s: None):
                found = {e["job_id"]: e for e in ui_evidence.results(jobs, logs=logs.get, now=WITHIN_WEEK)}
            self.assertEqual(found[31]["result"], "reported")
            self.assertIn("A28", found[31]["log"])
            self.assertEqual(found[32]["result"], "red")
            # The verdict's table names it (second review b0d4ec71: it said only "green").
            shown = {"group": "small", "app": "a", "tests": "t", "state": "green", "evidence": found[31],
                     "unverified": [], "reds": [], "older_reds": []}
            self.assertIn("REPORTED ONLY (reported only: AccessibilityUITests/test2", ui_evidence.table([shown]))
            # A vague entry is refused, so it cannot turn real reds into reports.
            with open(path, "w") as f:
                json.dump({"entries": [dict(entry, failure="hung")]}, f)
            with self.assertRaises(ValueError):
                ui_evidence.report_only_entries(path)
            for vague in (dict(entry, failure="hung" + " " * 30), dict(entry, jobs=[141323131322, 141323131322]), dict(entry, jobs="141323131322 141398073012"),
                          dict(entry, test="AccessibilityUITests/"), dict(entry, a11y_fail="audit hung")):
                with open(path, "w") as f:
                    json.dump({"entries": [vague]}, f)
                with self.assertRaises(ValueError, msg=vague):
                    ui_evidence.report_only_entries(path)
        # The list in the repository is valid (and may be empty).
        ui_evidence.report_only_entries()

    def test_a_report_only_entry_holds_seven_days_unless_the_owner_extends_it(self):
        """Owner's decision of 1.12.2026 (E30-15, point 13): an entry holds 7 calendar days counting
        its date; then the same red is red again. Only the owner extends it (extended_until with his
        words), and an entry without a date, or an extension without his words, is refused."""
        entry = {"test": "AccessibilityUITests/test2_EnglishMainScreens",
                 "failure": "en plan lower: 1 accessibility finding(s): contrast audit hung after its one retry",
                 "finding": "A28", "evidence": "jobs 141323131322, 141398073012",
                 "jobs": [141323131322, 141398073012], "since": "2026-11-29 App/Bau"}
        hang = ("x/AccessibilityUITests.swift:591: error: -[AlbumistUITests.AccessibilityUITests "
                "test2_EnglishMainScreens] : failed - en plan lower: 1 accessibility finding(s): contrast audit "
                "hung after its one retry\nTest Case '-[AlbumistUITests.AccessibilityUITests test2_EnglishMainScreens]' "
                "failed (1526.907 seconds).\nUI_RESULT small fail\n")
        utc = timezone.utc
        last_day = datetime(2026, 12, 5, 23, 59, tzinfo=utc)  # 7 days counting 29.11. (Zweitprüfung A75, k1)
        day_after = datetime(2026, 12, 6, 0, 1, tzinfo=utc)
        self.assertEqual(str(ui_evidence.report_only_until(entry)), "2026-12-05")
        # A date in the future (a mistyped year) holds nothing, so it cannot lift the limit.
        future = dict(entry, since="2027-11-29 App/Bau")
        self.assertEqual(ui_evidence.report_only_split([future], last_day), ([], [future]))
        self.assertEqual(ui_evidence.report_only_split([entry], datetime(2026, 11, 28, 23, 59, tzinfo=utc)), ([], [entry]))
        self.assertEqual(ui_evidence.report_only_split([entry], last_day), ([entry], []))
        self.assertEqual(ui_evidence.report_only_split([entry], day_after), ([], [entry]))
        extended = dict(entry, extended_until="2026-12-10", extended_by="Fuchs 6.12.2026: „Ok, noch bis 10.12.“")
        self.assertEqual(ui_evidence.report_only_split([extended], datetime(2026, 12, 10, 12, tzinfo=utc)),
                         ([extended], []))
        self.assertEqual(ui_evidence.report_only_split([extended], datetime(2026, 12, 11, 0, 1, tzinfo=utc)),
                         ([], [extended]))
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "ui-report-only.json")
            with open(path, "w") as f:
                json.dump({"entries": [entry]}, f)
            jobs = [run(1, "a" * 40, [dict(job("small", "failure", "failure", job_id=31))])]
            with mock.patch.object(ui_evidence, "REPORT_ONLY_FILE", path), \
                    mock.patch.object(ui_evidence.time, "sleep", lambda s: None):
                # Green case: on the last day the listed failure is still reported only.
                proof = dict.fromkeys(entry["jobs"], hang)  # both jobs failed in its test (REPORT_ONLY_PROOF)
                self.assertEqual(ui_evidence.results(jobs, logs={31: hang, **proof}.get, now=last_day)[0]["result"], "reported")
                # Red case: a day later the same log is red again (the test is hard).
                self.assertEqual(ui_evidence.results(jobs, logs={31: hang, **proof}.get, now=day_after)[0]["result"], "red")
                warnings, errors = ui_evidence.report_only_notes(day_after)
                self.assertEqual(errors, [])
                self.assertEqual(len(warnings), 1)
                self.assertIn("expired after 2026-12-05", warnings[0])
                self.assertEqual(ui_evidence.report_only_notes(last_day), ([], []))
            # Refused: no date first, a date that does not exist, an extension without the owner's
            # words or not after since, a release for testers without words.
            for vague in (dict(entry, since="29.11. App/Bau"), dict(entry, since="2026-02-30 App/Bau"),
                          dict(entry, extended_until="2026-12-10"),
                          dict(entry, extended_until="2026-11-28", extended_by="Fuchs 6.12.2026: „Ok, verlängern“"),
                          dict(entry, extended_by="Fuchs 6.12.2026: „Ok, verlängern“"),
                          dict(entry, testers_ok="ok"), dict(entry, testers_ok="Fuchs hat zugestimmt, siehe Chat")):
                with open(path, "w") as f:
                    json.dump({"entries": [vague]}, f)
                with self.assertRaises(ValueError, msg=vague):
                    ui_evidence.report_only_entries(path)

    def test_a_build_for_testers_needs_an_empty_report_only_list(self):
        """Owner's decision of 1.12.2026 (E30-15, point 13): the big gate of TestFlight (a build for
        testers or the App Store, gate --testers) is red while .github/ui-report-only.json lists an
        entry without the owner's release (testers_ok), even when every group is green; the daily
        and the fast build (only for the owner) are not held up by it."""
        entry = {"test": "AccessibilityUITests/test2_EnglishMainScreens",
                 "failure": "en plan lower: 1 accessibility finding(s): contrast audit hung after its one retry",
                 "finding": "A28", "evidence": "jobs 141323131322, 141398073012",
                 "jobs": [141323131322, 141398073012], "since": "2026-11-29 App/Bau"}
        released = dict(entry, testers_ok="Fuchs 2.12.2026: „Ja, der Build darf so an die Tester“")
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "ui-report-only.json")
            with mock.patch.object(ui_evidence, "REPORT_ONLY_FILE", path):
                for listed, testers, blocked in (([], True, False), ([entry], True, True), ([released], True, False),
                                                 ([entry], False, False), ([entry, released], True, True)):
                    with self.subTest(listed=len(listed), testers=testers):
                        with open(path, "w") as f:
                            json.dump({"entries": listed}, f)
                        errors = ui_evidence.report_only_notes(WITHIN_WEEK, testers)[1]
                        self.assertEqual(bool(errors), blocked)
        # The command line: --testers only for the big gate, never with the smoke test alone, a
        # quick run, a pull request's verdict, chosen groups or the stress pass alone.
        for extra in (["--smoke-only"], ["--quick"], ["--pr"], ["--groups", "flow-full"], ["--stress-only", "--stress", "10000-15"]):
            with contextlib.redirect_stdout(io.StringIO()) as out:
                self.assertEqual(ui_evidence.main(["gate", "--testers"] + extra), 1, extra)
            self.assertIn("--testers is the big gate", out.getvalue())

    def test_a_build_for_testers_needs_an_empty_list_of_accepted_hangs(self):
        """Z395 (22.12.2026): what .github/hang-gate.json accepts turned a group green; a build for testers or the App
        Store needs his release of every entry there too, and stops when the file does not say what is accepted."""
        hang = {"stack": "SwiftUICore SwiftUI.LazyState.init", "up_to_ms": 15000, "why": "Z395, first build of the home screen"}
        report = {"api": "-[UIView init]", "why": "Z999, a deliberate report"}
        words = {"testers_ok": "Fuchs 2.1.2027: „Ja, der Build darf so an die Tester“"}

        def file(hangs=(), reports=()):
            return {"hangs": {"mode": "fail", "known": list(hangs)}, "main_thread_checker": {"mode": "fail", "known": list(reports)}}
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "hang-gate.json")
            # His words need their date (second check of Z395, M3), as in owner_gate.py.
            undated = [{**hang, "testers_ok": text} for text in ("noch nicht freigegeben, Frage offen", "Fuchs hat zugestimmt, siehe Chat")]
            for content, named in (
                    (file(undated), ["no date in them", "no date in them"]),
                    # In the mode "report", or without one, no finding is red: everything is accepted (K1).
                    ({**file(), "main_thread_checker": {"mode": "report", "known": []}}, ["main_thread_checker.mode is 'report'"]),
                    ({**file(), "hangs": {"known": []}}, ["hangs.mode is None"]),
                    (file(), []), (file([{**hang, **words}], [{**report, **words}]), []),
                    (file([hang]), ["Z395, first build"]), (file(reports=[report]), ["Z999"]),
                    (file([hang, {**hang, **words}], [report]), ["Z395, first build", "Z999"]),
                    (file([{**hang, "testers_ok": "ok"}]), ["Z395, first build"]), (file([{**hang, "testers_ok": None}]), ["Z395, first build"]),
                    (file([{"stack": "x"}]), ["an entry without a reason"]),
                    # Not to be read as "nothing accepted".
                    ({}, ["could not be read"]), ([], ["could not be read"]), ({"hangs": {"known": []}}, ["could not be read"]),
                    ({**file(), "hangs": {"known": {}}}, ["could not be read"]), (file(["Z395"]), ["could not be read"]),
                    ({**file(), "main_thread_checker": None}, ["could not be read"])):
                with self.subTest(content=content):
                    with open(path, "w", encoding="utf-8") as f:
                        json.dump(content, f)
                    notes = ui_evidence.hang_gate_notes(path)
                    self.assertEqual(len(notes), len(named), notes)
                    for note, text in zip(notes, named):
                        self.assertIn(text, note)
                        self.assertIn("a build for testers or the App Store", note)
                        # Never like an error that a job without a runner explains (requeue_no_runner.py, K3).
                        self.assertTrue(note.startswith(".github/hang-gate.json"), note)
            with open(path, "w") as f:
                f.write("{")
            self.assertEqual(len(ui_evidence.hang_gate_notes(path)), 1)
            self.assertEqual(len(ui_evidence.hang_gate_notes(os.path.join(folder, "gone.json"))), 1)
        # The file of this repository can be read, whatever it lists.
        self.assertFalse([n for n in ui_evidence.hang_gate_notes() if "could not be read" in n or ".mode is" in n])

    def test_the_first_job_of_a_build_for_testers_stops_for_what_the_lists_accept(self):
        """Second check of Z395 (M1, M2): the lists stand in the commit, so the gate big ends before any Mac, and so does a
        gate unknown here; the owner's builds go on. The step stands in testflight.yml's first job, before the gate is chosen."""
        entry = {"test": "AccessibilityUITests/test2_EnglishMainScreens", "failure": "one exact text of at least 20 characters",
                 "finding": "A28", "evidence": "two jobs", "jobs": [1, 2], "since": "2026-12-20"}
        hang = {"stack": "MainTabs.init", "up_to_ms": 15000, "why": "Z395, first build of the home screen"}
        words = {"testers_ok": "Fuchs 2.1.2027: „Ja, der Build darf so an die Tester“"}
        with tempfile.TemporaryDirectory() as folder:
            lists, gate = os.path.join(folder, "ui-report-only.json"), os.path.join(folder, "hang-gate.json")
            for entries, hangs, titles in (([], [], []), ([{**entry, **words}], [{**hang, **words}], []),
                                           ([entry], [], ["UI report only before a build for testers"]),
                                           ([], [hang], ["UI hangs accepted before a build for testers"]),
                                           ([entry], [hang], ["UI report only before a build for testers",
                                                              "UI hangs accepted before a build for testers"]),
                                           ("no list", [], ["UI report only before a build for testers"])):
                with open(lists, "w", encoding="utf-8") as f:
                    json.dump({"entries": entries}, f)
                with open(gate, "w", encoding="utf-8") as f:
                    json.dump({"hangs": {"mode": "fail", "known": hangs}, "main_thread_checker": {"mode": "fail", "known": []}}, f)
                for name in ("big", "", "Big", "small", "fast", "owner"):
                    with self.subTest(titles=titles, gate=name), mock.patch.object(ui_evidence, "REPORT_ONLY_FILE", lists), \
                            mock.patch.object(ui_evidence, "HANG_GATE_FILE", gate), contextlib.redirect_stdout(io.StringIO()) as out:
                        code = ui_evidence.main(["testers-lists", "--gate", name])
                    held = [] if name in ("small", "fast", "owner") else titles
                    self.assertEqual(code, 1 if held else 0, out.getvalue())
                    self.assertEqual(re.findall(r"^::error title=([^:]*)::", out.getvalue(), re.M), held)

    def test_only_an_approved_job_without_a_log_is_no_result(self):
        """Coordinator 27.11.: device job 140302168847 of run 45936196002, cancelled by a newer
        push, GitHub never stored its log. Listed, it counts as no result (never green); any other
        job without a log stays red."""
        self.assertIn(140302168847, ui_evidence.approved_unreadable())
        listed = [run(1, "a" * 40, [dict(job("device", "cancelled", "cancelled", job_id=140302168847))])]
        other = [run(2, "a" * 40, [dict(job("device", "cancelled", "cancelled", job_id=140302168848))])]
        with mock.patch.object(ui_evidence.time, "sleep", lambda s: None):
            entry = ui_evidence.results(listed, logs=lambda job_id: None)[0]
            self.assertEqual((entry["result"], entry["log"]), ("none", "gone, approved as no result"))
            self.assertEqual(ui_evidence.results(other, logs=lambda job_id: None)[0]["result"], "red")
            # A listed job whose log is there is read as any other.
            red_log = "UI_RESULT device fail\n"
            self.assertEqual(ui_evidence.results(listed, logs=lambda job_id: red_log)[0]["result"], "red")

    def test_every_approved_entry_says_why_and_who(self):
        with open(ui_evidence.UNREADABLE_FILE, encoding="utf-8") as file:
            jobs = json.load(file)["jobs"]
        for job_id, entry in jobs.items():
            self.assertTrue(job_id.isdigit(), job_id)
            for key in ("group", "run", "why", "approved"):
                self.assertTrue(entry.get(key), f"{job_id}: {key} missing")


class QuickTests(unittest.TestCase):
    """A quick run (pull requests) may take a full green; a full check never takes a quick one; a
    red in either mode blocks both."""

    def decide(self, runs, quick):
        groups = ui_groups.Groups(QUICK)
        return ui_evidence.decide_mode("device", APP, groups, ui_evidence.results(runs), VERIFIER, quick)

    def test_modes(self):
        quick_green = [run(1, "q" * 40, [job("device", tests=QUICK_FAST["device"])])]
        full_green = [run(2, "q" * 40, [job("device", tests=QUICK_FULL["device"])])]
        self.assertNotEqual(QUICK_FAST["device"], QUICK_FULL["device"])
        self.assertEqual(self.decide(quick_green, quick=True)["state"], "green")
        self.assertEqual(self.decide(quick_green, quick=False)["state"], "missing")
        self.assertEqual(self.decide(full_green, quick=True)["state"], "green")
        self.assertEqual(self.decide(full_green, quick=False)["state"], "green")
        quick_red = [run(3, "q" * 40, [job("device", "failure", "failure", tests=QUICK_FAST["device"])])]
        full_red = [run(4, "q" * 40, [job("device", "failure", "failure", tests=QUICK_FULL["device"])])]
        for red in (quick_red, full_red):
            for quick in (True, False):
                with self.subTest(red=red[0][0]["id"], quick=quick):
                    found = self.decide(red + quick_green + full_green, quick=quick)
                    self.assertEqual(found["state"], "red")
                    self.assertEqual(found["older_reds"], [])


class CommandTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.output, self.summary = os.path.join(folder.name, "out"), os.path.join(folder.name, "summary")
        saved = {k: os.environ.get(k) for k in ("GITHUB_OUTPUT", "GITHUB_STEP_SUMMARY")}
        os.environ.update(GITHUB_OUTPUT=self.output, GITHUB_STEP_SUMMARY=self.summary)
        self.addCleanup(lambda: [os.environ.pop(k, None) if v is None else os.environ.__setitem__(k, v)
                                 for k, v in saved.items()])

    def read(self, path):
        if not os.path.exists(path):
            return ""
        with open(path, encoding="utf-8") as f:
            return f.read()

    def outputs(self):
        return dict(line.split("=", 1) for line in self.read(self.output).splitlines())

    def plan(self, choice, runs, tree=TEST_ONLY, fail=False, verifier=VERIFIER, quick=False):
        with contextlib.redirect_stdout(io.StringIO()) as log:
            code = ui_evidence.plan(choice, call=fake_api(runs, fail=fail), verifier=verifier, tree=tree,
                                    quick=quick, now=NOW)
        return code, log.getvalue()

    def gate(self, runs, tree=TEST_ONLY, run_id=9, annotations=None, verifier=VERIFIER, quick=False):
        with contextlib.redirect_stdout(io.StringIO()) as log:
            code = ui_evidence.gate(run_id, call=fake_api(runs, annotations), verifier=verifier, tree=tree,
                                    quick=quick, now=NOW)
        return code, log.getvalue()

    def test_a_failed_test_blocks_during_the_upload(self):
        with open(os.path.join(Build53Tests.FIXTURES, "testflight-46803029597.json"), encoding="utf-8") as f:
            steps = next(j["steps"] for j in json.load(f)["jobs"] if j["id"] == Build53Tests.FLOW_FULL_JOB)
        at = next(i for i, step in enumerate(steps) if step["name"] == "Upload results")
        active = dict(job("full", tests=TEST_ONLY_FPS["full"], job_id=700), status="in_progress", conclusion=None,
                      completed_at=None, steps=steps[:at] + [dict(steps[at], status="in_progress", conclusion=None)])
        green = run(9, "b" * 40, [job(g, tests=TEST_ONLY_FPS[g]) for g in NAMES])
        with mock.patch.object(ui_evidence, "late_log", side_effect=AssertionError("no log until the job ends")):
            code, log = self.gate([run(8, "b" * 40, [active]), green])
        self.assertEqual(code, 1)
        self.assertIn("UI full::", log)
        active["name"] = name("full", tests=FPS["full"])
        self.assertEqual(self.gate([run(8, "a" * 40, [active]), green])[0], 0)

    def test_a_kept_mac_cannot_clear_the_gate_during_either_upload(self):
        green = run(9, "b" * 40, [job(g, tests=TEST_ONLY_FPS[g]) for g in NAMES])
        for n in (1, 2):
            for upload in ("Upload the result", "Upload video of the sorting show"):
                with self.subTest(n=n, upload=upload):
                    steps = [{"name": f"Run UI tests ({n})", "status": "completed", "conclusion": "success"},
                             {"name": f"{upload} ({n})", "status": "in_progress", "conclusion": None},
                             {"name": f"Upload results ({n})", "status": "queued", "conclusion": None}]
                    mac = {"id": 700, "name": "UI Mac 2", "status": "in_progress", "steps": steps}
                    runs = [run(8, "b" * 40, [mac]), green]
                    self.assertEqual(self.gate(runs)[0], 1)
                    steps[-1].update(status="completed", conclusion="skipped")
                    self.assertEqual(self.gate(runs)[0], 0)

    def test_a_mac_lost_after_the_test_still_needs_its_result(self):
        mac = {"id": 700, "name": "UI Mac 2", "status": "completed", "conclusion": "cancelled", "steps": [
            {"name": "Run UI tests (1)", "status": "completed", "conclusion": "success"},
            {"name": "Upload the result (1)", "status": "completed", "conclusion": "cancelled"}]}
        green = run(9, "b" * 40, [job(g, tests=TEST_ONLY_FPS[g]) for g in NAMES])
        history = [run(8, "b" * 40, [mac]), green]
        self.assertEqual(self.gate(history)[0], 1)
        mac["steps"].clear()
        self.assertEqual(self.gate(history)[0], 0)

    def test_an_old_group_cannot_settle_a_new_mac_upload(self):
        old = dict(job("small", tests=TEST_ONLY_FPS["small"]), status="completed", run_attempt=1)
        mac = {"id": 700, "name": "UI Mac 2", "status": "in_progress", "run_attempt": 2, "steps": [
            {"name": "Run UI tests (1)", "status": "completed", "conclusion": "success"},
            {"name": "Upload the result (1)", "status": "in_progress", "conclusion": None}]}
        green = run(9, "b" * 40, [job(g, tests=TEST_ONLY_FPS[g]) for g in NAMES])
        history = [run(8, "b" * 40, [old, mac]), green]
        self.assertEqual(self.gate(history)[0], 1)
        mac["steps"].append({"name": "Upload results (1)", "status": "completed", "conclusion": "success"})
        self.assertEqual(self.gate(history)[0], 1)

        history[0][1].append(dict(old, id=703, run_attempt=2))
        self.assertEqual(self.gate(history)[0], 1)
        mac["steps"][-1]["conclusion"] = "skipped"
        self.assertEqual(self.gate(history)[0], 0)

    def test_a_failed_collection_cannot_hide_a_mac_failure_from_its_own_run(self):
        mac = {"id": 700, "name": "UI Mac 2", "status": "completed", "steps": [
            {"name": "Upload results (1)", "status": "completed", "conclusion": "success"}]}
        collect = {"id": 701, "name": "UI results of the Macs", "status": "completed", "conclusion": "failure",
                   "steps": [{"name": "Download the results", "status": "completed", "conclusion": "failure"}]}
        green = run(8, "b" * 40, [job(g, tests=TEST_ONLY_FPS[g]) for g in NAMES])
        for status in ("completed", "in_progress"):
            with self.subTest(status=status):
                self.assertEqual(self.gate([green, run(9, "b" * 40, [dict(mac, status=status), collect])])[0], 1)

    def test_a_mac_lost_during_a_test_holds_every_verdict(self):
        # Run 52896811600 (31.12.2026): GitHub ended the job "failure" and left its step "Run UI tests (1)" in progress for good.
        with open(os.path.join(os.path.dirname(__file__), "fixtures", "lost_mac", "52896811600.json"), encoding="utf-8") as f:
            mac, collect = json.load(f)
        step = next(s for s in mac["steps"] if s["name"] == "Run UI tests (1)")
        self.assertEqual((mac["status"], mac["conclusion"], step["status"], step["conclusion"]), ("completed", "failure", "in_progress", None))
        green = run(9, "b" * 40, [job(g, tests=TEST_ONLY_FPS[g]) for g in NAMES])
        for state in ({"status": "in_progress", "conclusion": None}, {"status": "completed", "conclusion": "failure"}):
            for current in (9, 8):
                with self.subTest(collecting=state["status"], current=current):
                    code, log = self.gate([run(8, "b" * 40, [mac, dict(collect, **state)]), green], run_id=current)
                    self.assertEqual(code, 1, log)
                    self.assertIn("UI red not settled", log)
        # The group's own job shows what the Mac's log says: then that decides.
        for failed, expected in ((("failure", "failure"), 1), ((), 0)):
            shown = dict(job("small", *failed, job_id=701, tests=TEST_ONLY_FPS["small"]), status="completed")
            code, log = self.gate([run(8, "b" * 40, [mac, collect, shown]), green])
            self.assertEqual(code, expected, log)
            self.assertNotIn("UI red not settled", log)
        # Its log could not be read: that step is red, the tests' step did not run, and nothing is settled.
        unread = dict(job("small", "failure", "skipped", job_id=702, tests=TEST_ONLY_FPS["small"]), status="completed")
        unread["steps"].insert(1, {"name": "Download the lost Mac's log", "status": "completed", "conclusion": "failure"})
        for current in (9, 8):
            code, log = self.gate([run(8, "b" * 40, [mac, collect, unread]), green], run_id=current)
            self.assertEqual(code, 1, log)
            self.assertIn("UI red not settled", log)
            self.assertIn("Re-run failed jobs", log)

    def test_a_lost_mac_holds_only_the_gates_that_ask_for_its_group(self):
        with open(os.path.join(os.path.dirname(__file__), "fixtures", "lost_mac", "52896811600.json"), encoding="utf-8") as f:
            mac, collect = json.load(f)
        green = run(9, "b" * 40, [job(g, tests=TEST_ONLY_FPS[g]) for g in NAMES])
        for shared, only, held in (("full", "full", True), ("other", "full", False), ("other", "", True)):
            with self.subTest(shared=shared, only=only):
                # The other run has the test code of this one group in common with the gate's commit.
                keys = {g: TEST_ONLY_FPS[g] if g == shared else f"{n}" * 64 for n, g in enumerate(NAMES)}
                verifier = FakeVerifier({**VERIFIER.commits, "e" * 40: (APP, keys)})
                with contextlib.redirect_stdout(io.StringIO()) as log:
                    code = ui_evidence.gate(9, call=fake_api([run(8, "e" * 40, [mac, collect]), green]), verifier=verifier,
                                            tree=TEST_ONLY, now=NOW, only=only)
                self.assertEqual((code, "UI red not settled" in log.getvalue()), (int(held), held), log.getvalue())

    def test_a_restart_of_all_jobs_runs_the_group_whose_mac_was_lost(self):
        with open(os.path.join(os.path.dirname(__file__), "fixtures", "lost_mac", "52896811600.json"), encoding="utf-8") as f:
            mac, collect = json.load(f)
        green = run(9, "b" * 40, [job(g, tests=TEST_ONLY_FPS[g]) for g in NAMES])
        unread = dict(job("small", "failure", "skipped", job_id=702, tests=TEST_ONLY_FPS["small"]), status="completed")
        rest = [dict(job(g, tests=TEST_ONLY_FPS[g], job_id=703 + n), status="completed") for n, g in enumerate(NAMES) if g != "small"]
        for jobs, runs in (([mac, collect, unread, *rest], "small"), ([mac, collect], " ".join(NAMES))):
            history = [run(8, "b" * 40, jobs), green]
            for here, expected in (("8", runs), ("10", "nothing")):
                with self.subTest(runs=runs, here=here), mock.patch.dict(os.environ, {"GITHUB_RUN_ID": here}):
                    code, log = self.plan("auto", history)
                    self.assertEqual(code, 0, log)
                    self.assertIn(f"UI_PLAN runs: {expected} (", log)
            # Its job of the new attempt settles it, for both runs.
            again = [dict(job(g, tests=TEST_ONLY_FPS[g], job_id=720 + n, end="2026-11-19T13:00:00Z"), status="completed", run_attempt=2)
                     for n, g in enumerate(NAMES) if g in runs.split()]
            for current in (8, 9):
                self.assertEqual(self.gate([run(8, "b" * 40, jobs + again), green], run_id=current)[0], 0)

    def test_a_failed_download_cannot_hide_a_mac_failure(self):
        mac = {"id": 700, "name": "UI Mac 1", "status": "completed", "conclusion": "success", "steps": [
            {"name": "Run UI tests (1)", "status": "completed", "conclusion": "success"},
            {"name": "Upload results (1)", "status": "completed", "conclusion": "success"}]}
        lost = dict(job("full", "failure", "skipped", job_id=701, tests=TEST_ONLY_FPS["full"]), status="completed")
        lost["steps"][1] = {"name": "Download the Mac's result", "status": "completed", "conclusion": "failure"}
        other = dict(job("small", tests=TEST_ONLY_FPS["small"]), status="completed")
        green = run(9, "b" * 40, [job(g, tests=TEST_ONLY_FPS[g]) for g in NAMES])
        history = [run(8, "b" * 40, [mac, other, lost]), green]
        for current in (9, 8):
            with self.subTest(current=current):
                code, log = self.gate(history, run_id=current)
                self.assertEqual(code, 1)
                self.assertIn("UI red not settled", log)
        # A replay of this very group in the same run settles the transfer. Now its own red blocks.
        replay = dict(job("full", "failure", "failure", job_id=702, tests=TEST_ONLY_FPS["full"],
                          end="2026-11-19T13:00:00Z"), status="completed", run_attempt=2)
        history[0][1].append(replay)
        code, log = self.gate(history)
        self.assertEqual(code, 1)
        self.assertNotIn("UI red not settled", log)
        self.assertIn("UI full::red for this app", log)

    def test_a_red_on_a_mac_that_still_tests_holds_the_gate(self):
        # A186, second check M1: another run of this content; its Mac ended a group red and tests the next one. The red shows
        # under the group's name only at that run's end, and a green verdict in between would not know it.
        def mac(ended):
            return {"id": 700, "name": "UI Mac 1", "status": "in_progress", "conclusion": None, "run_attempt": 1, "steps": [
                {"name": "Run UI tests (1)", "status": "completed", "conclusion": "success"},
                {"name": "Upload results (1)", "status": "completed", "conclusion": ended}]}
        green = [run(9, "b" * 40, [job(g, tests=TEST_ONLY_FPS[g]) for g in NAMES])]
        self.assertEqual(self.gate(green + [run(8, "b" * 40, [mac("skipped")])])[0], 0)
        code, log = self.gate(green + [run(8, "b" * 40, [mac("success")])])
        self.assertEqual(code, 1)
        self.assertIn("::error title=UI red not settled::", log)
        self.assertIn("NOT green", self.read(self.summary))
        # Its groups' jobs are there: they decide, green or red.
        says = [dict(job("small", *how, tests=TEST_ONLY_FPS["small"], job_id=701), status="completed")
                for how in ((), ("failure", "failure"))]
        self.assertEqual([self.gate(green + [run(8, "b" * 40, [mac("success"), said])])[0] for said in says], [0, 1])

    # Last night: a full UI run on commit a, then a test-only commit b (FlowUITests.swift).
    NIGHT = [run(1, "a" * 40, [job(g) for g in NAMES], event="pull_request")]

    def test_a_test_only_commit_runs_only_the_groups_of_the_changed_file(self):
        code, log = self.plan("auto", self.NIGHT)
        self.assertEqual(code, 0)
        matrix = json.loads(self.outputs()["matrix"])
        self.assertEqual([e["group"] for e in matrix["include"]], ["full", "other", "small"])
        self.assertEqual(self.outputs()["count"], "3")
        self.assertEqual(matrix["include"][0]["tests"], TEST_ONLY_FPS["full"][:12])
        self.assertIn("UI_PLAN reuse device: green in [run 1", log)
        self.assertIn("Not run again: device", self.read(self.summary))

    def test_plan_names_the_groups_already_red_for_this_key(self):
        # Tempo plan 20.11. (8b71209): a group red for this app and test code makes the verdict
        # red whatever this run shows; the plan says so at once for ui.yml's "UI known red".
        red = self.NIGHT + [run(8, "b" * 40, [job("other", "failure", "failure", tests=TEST_ONLY_FPS["other"],
                                                    end="2026-11-19T13:00:00Z")])]
        code, log = self.plan("auto", red)
        self.assertEqual(code, 0)
        self.assertEqual(self.outputs()["known_red"], "other")
        self.assertTrue(self.outputs()["known_red_text"].startswith("other red in "), self.outputs())
        # The red group still runs (its result is shown, its green does not count).
        self.assertIn("other", [e["group"] for e in json.loads(self.outputs()["matrix"])["include"]])
        os.remove(self.output)
        self.plan("auto", self.NIGHT)
        self.assertEqual(self.outputs()["known_red"], "")
        os.remove(self.output)
        # No reading of earlier results (a choice by name, or the API down): nothing is known.
        self.plan("all", red)
        self.assertEqual(self.outputs()["known_red"], "")
        os.remove(self.output)
        self.plan("auto", red, fail=True)
        self.assertEqual(self.outputs()["known_red"], "")

    def test_plan_choices(self):
        self.assertEqual(self.plan("all", self.NIGHT)[0], 0)
        self.assertEqual(self.outputs()["count"], "4")
        os.remove(self.output)
        self.assertEqual(self.plan("small device", [])[0], 0)
        self.assertEqual([e["group"] for e in json.loads(self.outputs()["matrix"])["include"]], ["device", "small"])
        os.remove(self.output)
        self.assertEqual(self.plan("auto", self.NIGHT, tree=HEAD)[0], 0)
        self.assertEqual(self.outputs()["count"], "0")
        self.assertEqual([e["group"] for e in json.loads(self.outputs()["matrix"])["include"]], ["none"])
        for wrong in ("everything", "device auto", "auto all", "all device", "auto auto device", "auto nothing"):
            with self.subTest(choice=wrong):
                self.assertEqual(self.plan(wrong, [])[0], 1)

    def test_auto_with_names_runs_only_those_without_a_green(self):
        # E30-33 (1), P1 (Fuchs 2.12.2026): the daily build's small gate plans "auto flow-full contrast" and takes over
        # a green of exactly this app and test code instead of a second sample. NIGHT: device green for TEST_ONLY's
        # keys, small not (its test code changed).
        code, log = self.plan("auto device small", self.NIGHT)
        self.assertEqual(code, 0)
        self.assertEqual([e["group"] for e in json.loads(self.outputs()["matrix"])["include"]], ["small"])
        self.assertEqual(self.outputs()["count"], "1")
        self.assertIn("UI_PLAN reuse device: green in [run 1", log)
        self.assertIn("UI_PLAN runs: small (choice: auto device small, full)", log)
        summary = self.read(self.summary)
        self.assertIn("Not run again: device", summary)
        self.assertIn("Not chosen: full, other.", summary)
        # A name given twice is one choice: the summary still names the groups not chosen (second check P1, K5).
        os.remove(self.output)
        os.remove(self.summary)
        self.assertEqual(self.plan("auto device device small small", self.NIGHT)[0], 0)
        self.assertEqual([e["group"] for e in json.loads(self.outputs()["matrix"])["include"]], ["small"])
        self.assertIn("Not chosen: full, other.", self.read(self.summary))
        # Every named group green: nothing runs (the placeholder), and the gate takes the earlier green.
        os.remove(self.output)
        self.assertEqual(self.plan("auto device", self.NIGHT)[0], 0)
        self.assertEqual(self.outputs()["count"], "0")
        self.assertEqual([e["group"] for e in json.loads(self.outputs()["matrix"])["include"]], ["none"])
        # A red for the key keeps the group running (and known), as with auto alone.
        os.remove(self.output)
        red = self.NIGHT + [run(8, "b" * 40, [job("device", "failure", "failure", tests=TEST_ONLY_FPS["device"],
                                                     end="2026-11-19T13:00:00Z")])]
        self.plan("auto device", red)
        self.assertEqual(self.outputs()["count"], "1")
        self.assertEqual(self.outputs()["known_red"], "device")
        # Earlier results not readable: the named groups run, not every group.
        os.remove(self.output)
        code, log = self.plan("auto device small", self.NIGHT, fail=True)
        self.assertEqual(code, 0)
        self.assertEqual([e["group"] for e in json.loads(self.outputs()["matrix"])["include"]], ["device", "small"])
        self.assertIn("every named group runs", self.read(self.summary))

    def test_a_draft_runs_only_the_smoke_test(self):
        # Stage 1 (26.11.2026): a draft pull request runs the two smoke tests, quick, one Mac,
        # and reads no earlier result.
        smoke = repo(**{"App__AlbumistUITests__AlbumistFlowUITests.swift":
                        "import XCTest\nfinal class AlbumistFlowUITests: XCTestCase {\n"
                        "    func test1_FullFlow() throws {}\n    func test1c_UndoFromHistory() throws {}\n}\n"})
        with contextlib.redirect_stdout(io.StringIO()) as log:
            code = ui_evidence.plan("auto", call=fake_api([], fail=True), verifier=VERIFIER, tree=smoke, smoke=True)
        self.assertEqual(code, 0, log.getvalue())
        matrix = json.loads(self.outputs()["matrix"])
        self.assertEqual(len(matrix["include"]), 1)
        self.assertEqual(self.outputs()["late_count"], "0")
        entry = matrix["include"][0]
        self.assertEqual((entry["group"], entry["quick"], entry["device"]), ("smoke", True, "pro"))
        self.assertEqual(entry["only"], "AlbumistFlowUITests/test1_FullFlow AlbumistFlowUITests/test1c_UndoFromHistory")
        self.assertEqual(entry["app"], ui_groups.app_fingerprint(smoke)[:12])
        # Its own test key, never a group's: its result is no evidence for a group.
        smoke_fp = ui_groups.Groups(smoke).smoke_fingerprint()
        self.assertEqual(entry["tests"], smoke_fp[:12])
        self.assertNotIn(smoke_fp[:12], [fp[:12] for q in (False, True)
                                         for fp in ui_groups.Groups(smoke).fingerprints(q).values()])
        self.assertEqual((self.outputs()["count"], self.outputs()["known_red"]), ("1", ""))
        self.assertIn("ready for review", self.read(self.summary))
        smoke_job = job("device", tests=smoke_fp)
        smoke_job["name"] = f"UI smoke test, full flow and undo (quick) [smoke app {APP[:12]} tests {smoke_fp[:12]}]"
        entries = ui_evidence.results([run(5, "a" * 40, [smoke_job])])
        self.assertEqual([e["group"] for e in entries], ["smoke"])
        for quick in (True, False):
            found = ui_evidence.decide_mode("device", APP, ui_groups.Groups(HEAD), entries, VERIFIER, quick)
            self.assertEqual(found["state"], "missing")

    def test_a_red_smoke_test_blocks_the_verdicts_of_this_content(self):
        # Second review 26.11.: marking a draft ready must not re-run a red smoke test to green.
        groups = ui_groups.Groups(TEST_ONLY)
        key = groups.smoke_fingerprint()
        red_job = job("device", "failure", "failure", tests=key, end="2026-11-19T13:00:00Z")
        red_job["name"] = f"UI smoke test, full flow and undo (quick) [smoke app {APP[:12]} tests {key[:12]}]"
        green_here = [job(g, tests=TEST_ONLY_FPS[g], job_id=200 + i) for i, g in enumerate(NAMES)]
        runs = [run(8, "b" * 40, [red_job], event="pull_request"), run(9, "b" * 40, green_here)]
        self.assertEqual(self.gate(runs)[0], 1)
        self.assertIn("smoke", self.read(self.summary))
        # The plan says so at once ("UI known red").
        code, _ = self.plan("auto", runs)
        self.assertEqual((code, self.outputs()["known_red"]), (0, "smoke"))
        # A green smoke test changes nothing: the groups decide.
        os.remove(self.output)
        green_smoke = dict(red_job, conclusion="success", steps=job("device")["steps"])
        self.assertEqual(self.gate([run(8, "b" * 40, [green_smoke], event="pull_request"), run(9, "b" * 40, green_here)])[0], 0)
        # Changed smoke test code (another key) no longer blocks.
        other = dict(red_job, name=red_job["name"].replace(key[:12], "f" * 12))
        self.assertEqual(self.gate([run(8, "b" * 40, [other], event="pull_request"), run(9, "b" * 40, green_here)])[0], 0)

    def test_the_fast_gate_checks_only_the_smoke_test(self):
        # testflight.yml gate fast (26.11.2026): the smoke test of this app and smoke test code
        # green, from this run; no group and no stress pass needed; a red one blocks.
        groups = ui_groups.Groups(TEST_ONLY)
        key = groups.smoke_fingerprint()[:12]
        smoke_job = job("device", tests=key, job_id=300)
        smoke_job["name"] = f"UI flow / UI smoke test, full flow and undo (quick) [smoke app {APP[:12]} tests {key}]"

        verifier = FakeVerifier(dict(VERIFIER.commits, **{"b" * 40: (APP, TEST_ONLY_FPS, {"smoke": key})}))

        def smoke_gate(runs):
            with contextlib.redirect_stdout(io.StringIO()) as log:
                code = ui_evidence.gate(9, call=fake_api(runs), verifier=verifier, tree=TEST_ONLY, now=NOW,
                                        smoke_only=True)
            return code, log.getvalue()

        self.assertEqual(smoke_gate([run(9, "b" * 40, [smoke_job], workflow="testflight.yml")])[0], 0)
        self.assertIn("smoke test only (fast gate)", self.read(self.summary))
        # Without a smoke result (the groups alone are no smoke test) it is not green.
        groups_only = [run(9, "b" * 40, [job(g, tests=TEST_ONLY_FPS[g], job_id=310 + i) for i, g in enumerate(NAMES)],
                           workflow="testflight.yml")]
        self.assertEqual(smoke_gate(groups_only)[0], 1)
        red = dict(smoke_job, id=301, conclusion="failure", completed_at="2026-11-19T13:00:00Z",
                   steps=job("device", "failure", "failure")["steps"])
        self.assertEqual(smoke_gate([run(8, "b" * 40, [red], event="pull_request"),
                                     run(9, "b" * 40, [smoke_job], workflow="testflight.yml")])[0], 1)
        # Never mixed with groups or a stress pass.
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(ui_evidence.main(["gate", "--smoke-only", "--stress", "10000-15"]), 1)

    def test_a_smoke_test_that_was_renamed_stops_the_plan(self):
        with contextlib.redirect_stdout(io.StringIO()) as log:
            code = ui_evidence.plan("auto", tree=HEAD, smoke=True)
        self.assertEqual(code, 1)
        self.assertIn("AlbumistFlowUITests/test1_FullFlow", log.getvalue())

    def test_plan_runs_everything_when_the_api_does_not_answer(self):
        code, log = self.plan("auto", self.NIGHT, fail=True)
        self.assertEqual(code, 0)
        self.assertEqual(self.outputs()["count"], "4")
        self.assertIn("every group runs", log)

    def test_gate_takes_this_run_and_reused_results(self):
        here = [job(g, tests=TEST_ONLY_FPS[g], job_id=100 + i) for i, g in enumerate(["full", "other", "small"])]
        runs = self.NIGHT + [run(9, "b" * 40, here, workflow="testflight.yml")]
        flaky = {"check-runs/%d/annotations" % self.NIGHT[0][1][0]["id"]:
                 [{"title": "UI device flaky", "message": "1 test(s) passed only on the repeat: test04"}]}
        code, log = self.gate(runs, annotations=flaky)
        self.assertEqual(code, 0, log)
        text = self.outputs()["text"]
        self.assertTrue(text.startswith("UI groups (full): device reused from run 1 (aaaaaaa); full here"), text)
        self.assertIn("::warning title=Flaky in a reused UI group::device (run 1)", log)
        self.assertIn("passed only on a repeat", self.read(self.summary))

    def test_gate_refuses_a_missing_group_and_a_rerun_red(self):
        code, log = self.gate([run(9, "b" * 40, [job("full", tests=TEST_ONLY_FPS["full"])], workflow="testflight.yml")])
        self.assertEqual(code, 1)
        self.assertIn("::error title=UI device::no green full result", log)
        red_then_green = self.NIGHT + [
            run(8, "b" * 40, [job("other", "failure", "failure", tests=TEST_ONLY_FPS["other"], end="2026-11-19T13:00:00Z")]),
            run(9, "b" * 40, [job(g, tests=TEST_ONLY_FPS[g], end="2026-11-19T15:00:00Z") for g in ["full", "other", "small"]],
                workflow="testflight.yml")]
        code, log = self.gate(red_then_green)
        self.assertEqual(code, 1)
        self.assertIn("::error title=UI other::red for this app and this test code", log)
        self.assertIn("**Not green** (no upload, no release)", self.read(self.summary))

    def test_a_skipped_or_missing_group_is_never_green(self):
        # G5-08 (review of 18.11.2026): a group job that GitHub skipped, a job whose "Run UI tests"
        # step was skipped, and a group without any job are never green: the gate blocks and the
        # plan runs them. (A group whose tests all skipped themselves fails in ui_tests.py.)
        here = [job(g, tests=TEST_ONLY_FPS[g], job_id=500 + i) for i, g in enumerate(["full", "other"])]
        skipped = dict(job("small", tests=TEST_ONLY_FPS["small"], job_id=510), conclusion="skipped", steps=[])
        step_skipped = job("device", tests=TEST_ONLY_FPS["device"], job_id=511)
        step_skipped["steps"][2] = {"name": "Run UI tests", "conclusion": "skipped"}
        runs = [run(9, "b" * 40, here + [skipped, step_skipped], workflow="testflight.yml")]
        code, log = self.gate(runs)
        self.assertEqual(code, 1)
        for g in ("device", "small"):
            self.assertIn(f"::error title=UI {g}::no green full result", log)
        self.assertIn("device missing; full here; other here; small missing", self.outputs()["text"])
        os.remove(self.output)
        self.assertEqual(self.gate([run(9, "b" * 40, here, workflow="testflight.yml")])[0], 1)
        os.remove(self.output)
        self.plan("auto", runs)
        self.assertEqual([e["group"] for e in json.loads(self.outputs()["matrix"])["include"]], ["device", "small"])

    def test_a_late_group_that_never_started_keeps_the_verdict_red(self):
        """E30-121 (23.12.2026): contrast (here "small") starts in ui-late once the UI build has ended. The verdict asks
        for every group of .github/ui-groups.json, whatever the plan or GitHub did with its job: only a green of its own
        counts. The names are those GitHub lists for a job it skipped or gave no Mac (runs 51209013622, 46866312711)."""
        others = [job(g, tests=TEST_ONLY_FPS[g], job_id=600 + i) for i, g in enumerate(["device", "full", "other"])]
        green = job("small", tests=TEST_ONLY_FPS["small"], job_id=610)
        no_mac = dict(green, conclusion="cancelled", steps=[], runner_id=0, completed_at="2026-11-19T11:15:00Z")
        cases = {
            "not listed at all": [],
            "skipped, its name never filled in": [dict(green, conclusion="skipped", steps=[], name=(
                "UI ${{ matrix.title }} [${{ matrix.group }} app ${{ matrix.app }} tests ${{ matrix.tests }}]"))],
            "skipped, the placeholder's name": [dict(green, conclusion="skipped", steps=[],
                                                     name="UI none [none app 000000000000 tests 000000000000]")],
            "GitHub gave it no Mac": [no_mac],
            "no Mac, and its replacement neither": [no_mac, dict(no_mac, id=611)],
            "stopped before its tests": [dict(job("small", "cancelled", "skipped", tests=TEST_ONLY_FPS["small"], job_id=612))],
            "stopped in its tests": [dict(job("small", "cancelled", "cancelled", tests=TEST_ONLY_FPS["small"], job_id=613))],
            "red": [job("small", "failure", "failure", tests=TEST_ONLY_FPS["small"], job_id=614)],
            "waiting for a Mac": [dict(green, conclusion=None, steps=[], completed_at=None, status="queued")],
        }
        for name, late in cases.items():
            with self.subTest(case=name):
                code, log = self.gate([run(9, "b" * 40, others + late)])
                self.assertEqual(code, 1, log)
                self.assertIn("::error title=UI small::", log)
                os.remove(self.output)
        for name, late in {"green": [green], "no Mac, then replaced and green": [no_mac, green | {"id": 615}]}.items():
            with self.subTest(case=name):
                code, log = self.gate([run(9, "b" * 40, others + late)])
                self.assertEqual(code, 0, log)
                os.remove(self.output)

    def gate_only(self, runs, only):
        with contextlib.redirect_stdout(io.StringIO()) as log:
            code = ui_evidence.gate(9, call=fake_api(runs), verifier=VERIFIER, tree=TEST_ONLY, now=NOW, only=only)
        return code, log.getvalue()

    def test_the_small_gate_checks_its_groups_by_the_same_rules_and_names_the_others(self):
        # The daily build (testflight.yml, gate small; decision 10 of 18.11.2026): only the named
        # groups must be green for this app and their test code, and a red of theirs still blocks.
        here = [job("full", tests=TEST_ONLY_FPS["full"], job_id=400)]
        code, log = self.gate_only([run(9, "b" * 40, here, workflow="testflight.yml")], "full")
        self.assertEqual(code, 0, log)
        self.assertEqual(self.outputs()["text"], "UI groups (full, only full): full here; not checked: device other small")
        self.assertIn("(full, only full): green", self.read(self.summary))
        self.assertIn("Not checked by this gate: device, other, small.", self.read(self.summary))
        os.remove(self.output)
        red_other = [run(8, "b" * 40, [job("other", "failure", "failure", tests=TEST_ONLY_FPS["other"], job_id=401)]),
                     run(9, "b" * 40, here, workflow="testflight.yml")]
        self.assertEqual(self.gate_only(red_other, "full")[0], 0)
        code, log = self.gate_only(red_other, "full other")
        self.assertEqual(code, 1)
        self.assertIn("::error title=UI other::red for this app and this test code", log)
        code, log = self.gate_only(red_other, "full flow")
        self.assertEqual(code, 1)
        self.assertIn("unknown group(s) flow", log)
        # Without --groups every group counts, as before.
        self.assertEqual(self.gate([run(9, "b" * 40, here, workflow="testflight.yml")])[0], 1)

    def test_the_shortest_group_follows_the_build_when_the_run_needs_every_mac(self):
        # E30-121 (23.12.2026): core-macos, the UI build and four groups would be six Macs, and GitHub gave contrast (the
        # shortest; "after_build", here "small") one before the longest group in 4 of 6 full runs. So with four groups,
        # a pull request's full run, it goes to ui-late, which starts on the build's Mac.
        from unittest import mock
        self.assertEqual(ui_evidence.MAC_GROUPS, 4)
        with mock.patch.object(ui_groups.Groups, "after_build", lambda self, name: name == "small"):
            with contextlib.redirect_stdout(io.StringIO()) as log:
                code = ui_evidence.plan("all", call=fake_api([]), verifier=VERIFIER, tree=TEST_ONLY, now=NOW, late=True)
            self.assertEqual(code, 0, log.getvalue())
            out = self.outputs()
            self.assertEqual([e["group"] for e in json.loads(out["matrix"])["include"]], ["device", "full", "other"])
            self.assertEqual([e["group"] for e in json.loads(out["late_matrix"])["include"]], ["small"])
            # count is every group that runs (the build runs for the late one too).
            self.assertEqual((out["count"], out["late_count"]), ("4", "1"))
            self.assertIn("UI_PLAN after the UI build (ui-late): small", log.getvalue())
            self.assertIn("After the UI build, on the Mac it frees: small", self.read(self.summary))
            # Three groups fit beside core-macos and the build: none waits.
            os.remove(self.output)
            with contextlib.redirect_stdout(io.StringIO()) as log:
                ui_evidence.plan("other small device", call=fake_api([]), verifier=VERIFIER, tree=TEST_ONLY, now=NOW,
                                 late=True)
            out = self.outputs()
            self.assertEqual([e["group"] for e in json.loads(out["matrix"])["include"]], ["device", "other", "small"])
            self.assertEqual(json.loads(out["late_matrix"])["include"][0]["group"], "none")
            self.assertEqual((out["count"], out["late_count"]), ("3", "0"))
            self.assertNotIn("ui-late", log.getvalue())
            # A74: the last run of #53 (46487845723) planned contrast only, and contrast waited 39 min with one Mac at work.
            os.remove(self.output)
            with contextlib.redirect_stdout(io.StringIO()):
                ui_evidence.plan("small", call=fake_api([]), verifier=VERIFIER, tree=TEST_ONLY, now=NOW, late=True)
            self.assertEqual((self.outputs()["count"], self.outputs()["late_count"]), ("1", "0"))
            # Without core-macos (TestFlight, quick, night): an ordinary group of the matrix.
            os.remove(self.output)
            self.plan("all", [])
            out = self.outputs()
            self.assertIn("small", [e["group"] for e in json.loads(out["matrix"])["include"]])
            self.assertEqual(json.loads(out["late_matrix"])["include"][0]["group"], "none")
            self.assertEqual(out["late_count"], "0")

    def test_only_late_groups_leave_the_placeholder(self):
        # The main matrix then holds the placeholder, so ui.yml skips the job ui (an empty matrix is an error in GitHub).
        from unittest import mock
        with mock.patch.object(ui_groups.Groups, "after_build", lambda self, name: name == "small"), \
                mock.patch.object(ui_evidence, "MAC_GROUPS", 1):
            with contextlib.redirect_stdout(io.StringIO()):
                ui_evidence.plan("small", call=fake_api([]), verifier=VERIFIER, tree=TEST_ONLY, now=NOW, late=True)
            out = self.outputs()
            self.assertEqual([e["group"] for e in json.loads(out["matrix"])["include"]], ["none"])
            self.assertEqual((out["count"], out["late_count"]), ("1", "1"))

    def test_a_pull_request_leaves_out_the_groups_that_run_only_before_uploads(self):
        # 27.11. (speed first): large-library has "pull_requests": false. Here "small" plays it.
        from unittest import mock
        with mock.patch.object(ui_groups.Groups, "on_pull_requests", lambda self, name: name != "small"):
            with contextlib.redirect_stdout(io.StringIO()) as log:
                code = ui_evidence.plan("auto", call=fake_api(self.NIGHT), verifier=VERIFIER, tree=TEST_ONLY, now=NOW, pr=True)
            self.assertEqual(code, 0, log.getvalue())
            self.assertEqual([e["group"] for e in json.loads(self.outputs()["matrix"])["include"]], ["full", "other"])
            self.assertIn("UI_PLAN not in a pull request's run: small", log.getvalue())
            self.assertIn("Not in a pull request's run: small", self.read(self.summary))
            # Also "all" and a choice by name leave it out of a pull request's run.
            for choice in ("all", "small full"):
                os.remove(self.output)
                with contextlib.redirect_stdout(io.StringIO()):
                    ui_evidence.plan(choice, call=fake_api([]), verifier=VERIFIER, tree=TEST_ONLY, now=NOW, pr=True)
                self.assertNotIn("small", [e["group"] for e in json.loads(self.outputs()["matrix"])["include"]], choice)
            # Without --pr (TestFlight, the night, by hand) it runs as every group.
            os.remove(self.output)
            self.plan("auto", self.NIGHT)
            self.assertIn("small", [e["group"] for e in json.loads(self.outputs()["matrix"])["include"]])
            # The verdict of a pull request does not check it; every other gate does.
            here = [job(g, tests=TEST_ONLY_FPS[g], job_id=600 + i) for i, g in enumerate(["full", "other"])]
            runs = self.NIGHT + [run(9, "b" * 40, here)]
            os.remove(self.output)
            with contextlib.redirect_stdout(io.StringIO()) as log:
                code = ui_evidence.gate(9, call=fake_api(runs), verifier=VERIFIER, tree=TEST_ONLY, now=NOW, pr=True)
            self.assertEqual(code, 0, log.getvalue())
            self.assertIn("not checked: small", self.outputs()["text"])
            os.remove(self.output)
            code, log = self.gate(runs)
            self.assertEqual(code, 1)
            self.assertIn("::error title=UI small::no green full result", log)
            # A red of it still blocks every gate that checks it (the pull request's does not).
            red = runs + [run(10, "b" * 40, [job("small", "failure", "failure", tests=TEST_ONLY_FPS["small"], job_id=620)])]
            os.remove(self.output)
            self.assertEqual(self.gate(red)[0], 1)

    def test_history_that_cannot_be_read_runs_everything_and_fails_the_gate(self):
        saved = ui_evidence.MAX_CALLS
        ui_evidence.MAX_CALLS = 1
        self.addCleanup(setattr, ui_evidence, "MAX_CALLS", saved)
        code, log = self.plan("auto", self.NIGHT)
        self.assertEqual((code, self.outputs()["count"]), (0, "4"))
        self.assertIn("more than 1 API calls", log)
        os.remove(self.output)
        here = [job(g, tests=TEST_ONLY_FPS[g], job_id=100 + i) for i, g in enumerate(NAMES)]
        code, log = self.gate([run(9, "b" * 40, here, workflow="testflight.yml")])
        self.assertEqual(code, 1)
        self.assertIn("::error title=UI gate::", log)

    def test_gate_full_does_not_take_quick_greens(self):
        quick = [run(9, "q" * 40, [job(g, tests=QUICK_FAST[g], job_id=200 + i) for i, g in enumerate(NAMES)])]
        self.assertEqual(self.gate(quick, tree=QUICK, quick=True)[0], 0)
        code, log = self.gate(quick, tree=QUICK)
        self.assertEqual(code, 1)
        # Every group: a quick fingerprint differs from the full one also where no file reads the switch.
        for g in NAMES:
            self.assertIn(f"::error title=UI {g}::no green full result", log)

    def test_a_red_cleared_only_by_a_shared_file_is_flagged(self):
        # Red for this app with older test code (another key); since then only the shared runner
        # changed (the fake verifier's diff), none of the device group's own test files.
        red = [run(1, "a" * 40, [job("device", "failure", "failure", tests="0" * 64, end="2026-11-19T10:00:00Z")])]
        verifier = FakeVerifier(VERIFIER.commits, changed={"a" * 40: [".github/scripts/ui_tests.py"]})
        here = [job(g, tests=TEST_ONLY_FPS[g], job_id=300 + i) for i, g in enumerate(NAMES)]
        code, log = self.gate(red + [run(9, "b" * 40, here, workflow="testflight.yml")], verifier=verifier)
        self.assertEqual(code, 0, log)
        self.assertIn("::warning title=UI red cleared by a shared change::device: red for this app in run 1", log)
        own = FakeVerifier(VERIFIER.commits, changed={"a" * 40: ["App/AlbumistUITests/DeviceUITests.swift"]})
        self.assertNotIn("red cleared", self.gate(red + [run(9, "b" * 40, here, workflow="testflight.yml")],
                                                   verifier=own)[1])

    def test_the_gate_names_why_a_red_has_no_log(self):
        # Review P5-08 (d): a red from a log GitHub deleted stays until the app or the test
        # changes; the gate says that this is the reason, not a failed test it could show.
        cancelled = [run(1, "b" * 40, [job("device", "cancelled", "cancelled", tests=TEST_ONLY_FPS["device"], job_id=77)])]
        here = [job(g, tests=TEST_ONLY_FPS[g], job_id=100 + i) for i, g in enumerate(NAMES)]
        runs = cancelled + [run(9, "b" * 40, here, workflow="testflight.yml")]
        with contextlib.redirect_stdout(io.StringIO()) as log:
            code = ui_evidence.gate(9, call=fake_api(runs, logs={77: ui_evidence.LogGone("HTTP Error 410: Gone")}),
                                    verifier=VERIFIER, tree=TEST_ONLY, now=NOW)
        self.assertEqual(code, 1)
        self.assertIn("::error title=UI device::red for this app and this test code", log.getvalue())
        self.assertIn("GitHub has no log of it", log.getvalue())
        self.assertIn("log gone", self.read(self.summary))
        # The API did not answer for the log: no verdict, and the gate says to run it again.
        with contextlib.redirect_stdout(io.StringIO()) as log:
            code = ui_evidence.gate(9, call=fake_api(runs, logs={77: ui_evidence.ApiError("HTTP Error 502")}),
                                    verifier=VERIFIER, tree=TEST_ONLY, now=NOW)
        self.assertEqual(code, 1)
        self.assertNotIn("::error title=UI device::red", log.getvalue())
        self.assertIn("re-run this job when the API answers", log.getvalue())

    def test_the_call_budget_is_named_as_the_reason(self):
        # Review P5-08 (d): beyond MAX_CALLS the gate has no verdict, and "re-run this job when
        # the API answers" sent the reader to a re-run that ends the same way.
        saved = ui_evidence.MAX_CALLS
        ui_evidence.MAX_CALLS = 1
        self.addCleanup(setattr, ui_evidence, "MAX_CALLS", saved)
        here = [job(g, tests=TEST_ONLY_FPS[g], job_id=100 + i) for i, g in enumerate(NAMES)]
        code, log = self.gate([run(9, "b" * 40, here, workflow="testflight.yml")])
        self.assertEqual(code, 1)
        self.assertNotIn("re-run this job when the API answers", log)
        self.assertIn("MAX_CALLS", log)
        self.assertIn("a re-run ends the same way", log)

    def test_gate_fails_closed_without_the_api(self):
        with contextlib.redirect_stdout(io.StringIO()) as log:
            code = ui_evidence.gate(9, call=fake_api([], fail=True), verifier=VERIFIER, tree=TEST_ONLY, now=NOW)
        self.assertEqual(code, 1)
        self.assertIn("re-run this job", log.getvalue())

    def test_with_a_red_ui_flow_the_gate_says_when_only_a_new_run_helps(self):
        # Second review of Build 53, round 2, N3: after a red reported only in this run, earlier_attempts.py
        # holds a re-run of the gate, so "re-run this job" alone sent the reader to a dead end.
        with contextlib.redirect_stdout(io.StringIO()) as log:
            code = ui_evidence.gate(9, call=fake_api([], fail=True), verifier=VERIFIER, tree=TEST_ONLY, now=NOW,
                                    ui_red="UI flow")
        self.assertEqual(code, 1)
        self.assertIn("re-run this job when the API answers; after a red reported only in this run start a new run "
                      "instead", log.getvalue())
        with contextlib.redirect_stdout(io.StringIO()) as log:
            ui_evidence.gate(9, call=fake_api([], fail=True), verifier=VERIFIER, tree=TEST_ONLY, now=NOW)
        self.assertNotIn("start a new run instead", log.getvalue())


class MergeContentTests(unittest.TestCase):
    """The full pass before the merge (decision 20.11.2026): its greens stand for the merge only
    when merging into main keeps the app fingerprint and every group's full test fingerprint."""

    def test_differences(self):
        self.assertEqual(ui_evidence.content_differences(HEAD, HEAD), [])
        docs = repo(**{"docs__NOTES.md": "# notes"})
        self.assertEqual(ui_evidence.content_differences(HEAD, docs), [])
        # The fixture lists the stress test in no group by name, so its key follows every group's.
        self.assertEqual(ui_evidence.content_differences(HEAD, TEST_ONLY),
                         [f"the test code of {g}" for g in ("full", "other", "small")] + ["the stress pass's test code"])
        app = repo(**{"App__Albumist__App__AlbumistApp.swift": "@main struct AlbumistApp { let x = 1 }"})
        self.assertEqual(ui_evidence.content_differences(HEAD, app)[0], "the app")

    def git(self, folder, *args):
        import subprocess
        done = subprocess.run(["git", *args], cwd=folder, capture_output=True, text=True)
        self.assertEqual(done.returncode, 0, done.stderr)
        return done.stdout.strip()

    def commit(self, folder, files, message):
        for path, text in files.items():
            os.makedirs(os.path.join(folder, os.path.dirname(path)), exist_ok=True)
            with open(os.path.join(folder, path), "w", encoding="utf-8") as f:
                f.write(text)
        self.git(folder, "add", "-A")
        self.git(folder, "-c", "user.name=t", "-c", "user.email=t@example.com", "commit", "-q", "-m", message)

    def test_merge_into_a_main_that_moved(self):
        with tempfile.TemporaryDirectory() as folder:
            self.git(folder, "init", "-q", "-b", "main")
            self.commit(folder, HEAD.contents, "base")
            self.git(folder, "checkout", "-q", "-b", "branch")
            self.commit(folder, {"App/Albumist/App/Feature.swift": "struct Feature {}"}, "branch work")
            self.git(folder, "checkout", "-q", "main")
            self.commit(folder, {"docs/NOTES.md": "# notes"}, "docs on main")
            self.git(folder, "checkout", "-q", "branch")
            with contextlib.redirect_stdout(io.StringIO()) as log:
                self.assertEqual(ui_evidence.merge_content("main", cwd=folder), 0)
            self.assertIn("UI_MERGE_CONTENT same app and test fingerprints", log.getvalue())
            # main changes the app: the branch's greens no longer stand for the merge.
            self.git(folder, "checkout", "-q", "main")
            self.commit(folder, {"Sources/AlbumistCore/Core.swift": "public struct Core { let y = 2 }"}, "app on main")
            self.git(folder, "checkout", "-q", "branch")
            with contextlib.redirect_stdout(io.StringIO()) as log:
                self.assertEqual(ui_evidence.merge_content("main", cwd=folder), 1)
            self.assertIn("::error title=UI merge content::merging into main changes the app", log.getvalue())
            # A conflict is no merge content at all.
            self.commit(folder, {"Sources/AlbumistCore/Core.swift": "public struct Core { let z = 3 }"}, "conflict")
            with contextlib.redirect_stdout(io.StringIO()) as log:
                self.assertEqual(ui_evidence.merge_content("main", cwd=folder), 1)
            self.assertIn("does not merge cleanly", log.getvalue())
            # git could not do the merge at all (a file it cannot get): red too, but no advice to merge anything.
            blob = subprocess.run(["git", "rev-parse", "main:Sources/AlbumistCore/Core.swift"], cwd=folder, capture_output=True,
                                  text=True, check=True).stdout.strip()
            os.remove(os.path.join(folder, ".git", "objects", blob[:2], blob[2:]))
            with contextlib.redirect_stdout(io.StringIO()) as log:
                self.assertEqual(ui_evidence.merge_content("main", cwd=folder), 1)
            self.assertIn("git could not try the merge into main (code 128", log.getvalue())
            self.assertNotIn("does not merge cleanly", log.getvalue())


STRESS = ui_evidence.stress_keys(ui_groups.Groups(HEAD))
STRESS_VERIFIER = FakeVerifier(dict(VERIFIER.commits, **{"s" * 40: (APP, {**FPS, **STRESS})}))


def stress_job(conclusion="success", step="success", job_id=700, tests=None, end="2026-11-19T12:00:00Z"):
    tests = tests or STRESS["stress-10000-15"]
    return {"id": job_id, "name": f"Stress pass / UI stress 10000 photos [stress-10000-15 app {APP[:12]} tests {tests[:12]}]",
            "conclusion": conclusion, "started_at": "2026-11-19T11:00:00Z", "completed_at": end, "run_attempt": 1,
            "steps": [{"name": "Set up job", "conclusion": "success"},
                      {"name": "Stress run", "conclusion": step, "started_at": "2026-11-19T11:05:00Z"}],
            "html_url": "https://example/job/stress"}


class StressEvidenceTests(unittest.TestCase):
    """The owner's decision of 20.11.2026, 17:20: the stress pass runs once before the merge, and
    TestFlight takes its green by content (app fingerprint and stress test fingerprint)."""

    setUp, read, outputs = CommandTests.setUp, CommandTests.read, CommandTests.outputs

    def test_the_key(self):
        groups = ui_groups.Groups(HEAD)
        small, full = STRESS["stress-10000-15"], STRESS["stress-50000-45"]
        self.assertNotEqual(small, full)
        self.assertEqual(ui_evidence.stress_fingerprint(groups, "10000", "15"), small)
        self.assertNotEqual(ui_evidence.stress_fingerprint(groups, "10000", "16"), small)
        docs = ui_groups.Groups(repo(**{"docs__NOTES.md": "# notes"}))
        self.assertEqual(ui_evidence.stress_keys(docs), STRESS)
        device = ui_groups.Groups(repo(**{"App__AlbumistUITests__DeviceUITests.swift": DEVICE + "\n// x\nfunc more() {}\n"}))
        self.assertNotEqual(ui_evidence.stress_keys(device)["stress-10000-15"], small)
        self.assertTrue(ui_evidence.is_stress("stress-10000-15"))
        self.assertFalse(ui_evidence.is_stress("device"))

    def test_results_read_the_stress_step(self):
        found = ui_evidence.results([run(5, "s" * 40, [stress_job()], workflow="ui-stress.yml")])
        self.assertEqual([(e["group"], e["result"]) for e in found], [("stress-10000-15", "green")])
        red = stress_job("failure", "failure", job_id=701)
        found = ui_evidence.results([run(6, "s" * 40, [red], workflow="ui-stress.yml")],
                                    logs=lambda _: "UI_RESULT stress fail\n")
        self.assertEqual(found[0]["result"], "red")
        found = ui_evidence.results([run(6, "s" * 40, [red], workflow="ui-stress.yml")],
                                    logs=lambda _: "UI_RESULT stress infra\n")
        self.assertEqual(found[0]["result"], "none")

    def stress_gate(self, runs, stress_only=False, only=""):
        with contextlib.redirect_stdout(io.StringIO()) as log:
            code = ui_evidence.gate(None, call=fake_api(runs), verifier=STRESS_VERIFIER, tree=HEAD, now=NOW,
                                    only=only, stress="10000-15", stress_only=stress_only)
        return code, log.getvalue()

    def test_the_gate_takes_a_green_pass_by_content(self):
        groups = run(1, "a" * 40, [job(g) for g in NAMES])
        before = run(2, "s" * 40, [stress_job()], workflow="ui-stress.yml")
        code, log = self.stress_gate([groups, before])
        self.assertEqual(code, 0, log)
        self.assertIn("stress-10000-15 reused from run 2", self.outputs()["text"])
        os.remove(self.output)
        code, log = self.stress_gate([groups])
        self.assertEqual(code, 1)
        self.assertIn("::error title=UI stress-10000-15::no green full result", log)
        os.remove(self.output)
        red = run(3, "s" * 40, [stress_job("failure", "failure", job_id=702, end="2026-11-19T13:00:00Z")],
                  workflow="ui-stress.yml")
        code, log = self.stress_gate([groups, before, red])
        self.assertEqual(code, 1)
        self.assertIn("::error title=UI stress-10000-15::red for this app and this test code", log)
        os.remove(self.output)
        code, log = self.stress_gate([before], stress_only=True)
        self.assertEqual(code, 0, log)
        self.assertEqual(self.outputs()["text"], "UI groups (stress pass 10000-15 only): stress-10000-15 reused from run 2 (sssssss)")

    def plan_stress(self, runs, reuse=True, fail=False):
        with contextlib.redirect_stdout(io.StringIO()) as log:
            code = ui_evidence.stress_plan("10000", "15", reuse, call=fake_api(runs, fail=fail),
                                           verifier=STRESS_VERIFIER, tree=HEAD, now=NOW)
        return code, log.getvalue()

    def test_the_stress_plan(self):
        before = run(2, "s" * 40, [stress_job()], workflow="ui-stress.yml")
        self.assertEqual(self.plan_stress([before])[0], 0)
        out = self.outputs()
        self.assertEqual((out["group"], out["app"], out["tests"], out["run"]),
                         ("stress-10000-15", APP[:12], STRESS["stress-10000-15"][:12], "false"))
        for runs, reuse, fail in (([], True, False), ([before], False, False), ([before], True, True)):
            with self.subTest(runs=len(runs), reuse=reuse, fail=fail):
                os.remove(self.output)
                self.assertEqual(self.plan_stress(runs, reuse, fail)[0], 0)
                self.assertEqual(self.outputs()["run"], "true")
        os.remove(self.output)
        red = run(3, "s" * 40, [stress_job("failure", "failure", job_id=703, end="2026-11-19T13:00:00Z")],
                  workflow="ui-stress.yml")
        code, log = self.plan_stress([before, red])
        self.assertEqual(self.outputs()["run"], "true")
        self.assertIn("red before for this key", log)
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(ui_evidence.stress_plan("10000", "1e3", True, tree=HEAD), 1)


class DocsOnlyCommandTests(unittest.TestCase):
    """ui.yml's step "Documentation only?" (rebuild stage S7, 30.11.2026): docs_only=true only for
    documentation with the same fingerprints; false for anything else and for any error."""

    setUp, read, outputs = CommandTests.setUp, CommandTests.read, CommandTests.outputs

    def run_docs_only(self, head_tree, changed, fail=False):
        trees = {"BASE": HEAD, "HEAD": head_tree}

        def tree(commit, cwd=None):
            if fail:
                raise ValueError("no commit")
            return trees[commit]

        with mock.patch.object(ui_groups, "GitTree", side_effect=tree), \
                mock.patch.object(ui_groups, "changed_files", return_value=changed), \
                contextlib.redirect_stdout(io.StringIO()) as log:
            code = ui_evidence.docs_only("BASE", "HEAD")
        self.assertEqual(code, 0)
        return self.outputs().get("docs_only"), log.getvalue()

    def test_documentation_only_is_true_and_says_so(self):
        found, log = self.run_docs_only(repo(**{"docs__TESTFLIGHT.md": "# changed"}), ["docs/TESTFLIGHT.md"])
        self.assertEqual(found, "true")
        self.assertIn("UI_DOCS_ONLY true", log)
        self.assertIn("Documentation only", self.read(self.summary))

    def test_code_or_an_error_is_false(self):
        found, log = self.run_docs_only(repo(**{"Sources__AlbumistCore__Core.swift": "x"}),
                                        ["Sources/AlbumistCore/Core.swift"])
        self.assertEqual(found, "false")
        self.assertIn("UI_DOCS_ONLY false", log)
        os.remove(self.output)
        found, log = self.run_docs_only(HEAD, ["docs/TESTFLIGHT.md"], fail=True)
        self.assertEqual(found, "false")
        self.assertIn("not readable", log)



# A75 (1.12.2026): the key of core-macos. TEST_ONLY changes a UI test only: the same core key as HEAD.
CORE = ui_groups.core_fingerprint(TEST_ONLY)
CORE_OTHER = ui_groups.core_fingerprint(repo(**{"App__AlbumistTests__UnitTests.swift": "@Test func y() {}"}))
CORE_VERIFIER = FakeVerifier({"a" * 40: (APP, {**FPS, "core": CORE}), "b" * 40: (APP, {**TEST_ONLY_FPS, "core": CORE}),
                              "o" * 40: (APP, {**FPS, "core": CORE_OTHER}), "c" * 40: ("f" * 64, {})})


# The step core-macos ran until A100 1e (2.12.2026); jobs of older runs still have it.
OLD_LOAD_STEP = "Load test, hard limits"
# The two steps core-macos ran until A176 (22.12.2026); jobs of older runs still have them.
OLD_CORE_BUILD, OLD_CORE_STEP = "Build the core and its tests (macOS)", "Core tests (macOS), hard limits"


def core_job(conclusion="success", tests=None, app=APP, job_id=None, end="2026-11-19T12:00:00Z", failed=None,
             skipped=None, attempt=1, old_load_test=False, old_core_tests=False):
    """A job of core-macos; `failed`: the step that failed (the job then failed), `skipped`: a test
    step skipped by its condition, `old_core_tests`: a job from before A176, with the core tests on the Mac,
    `old_load_test`: one from before A100 1e, with the load test step too."""
    steps = [{"name": "Set up job", "conclusion": "success", "started_at": "2026-11-19T11:00:00Z"},
             {"name": "Fresh simulator (erased and booted)", "conclusion": "success", "started_at": "2026-11-19T11:20:00Z"}]
    names = list(ui_evidence.CORE_TEST_STEPS)
    if old_core_tests or old_load_test:
        after = names.index("App icon compiled") + 1
        names[after:after] = [OLD_CORE_BUILD, OLD_CORE_STEP] + ([OLD_LOAD_STEP] if old_load_test else [])
    steps += [{"name": n, "conclusion": "success", "started_at": "2026-11-19T11:00:00Z"} for n in names]
    for step in steps:
        if step["name"] == failed:
            step["conclusion"] = "failure"
        if step["name"] == skipped:
            step["conclusion"], step["started_at"] = "skipped", None
    tests = tests or CORE
    return {"id": job_id or hash(("core", end, conclusion, failed, attempt)) % 10**9,
            "name": f"{ui_groups.CORE_JOB} [core app {app[:12]} tests {tests[:12]}]", "conclusion": conclusion,
            "status": "completed", "started_at": "2026-11-19T11:00:00Z", "completed_at": end, "steps": steps,
            "run_attempt": attempt, "html_url": "https://example/job/core"}


class CoreReuseTests(CommandTests):
    """A75: core-macos's green stands for a later run with exactly its key (app fingerprint and
    core_fingerprint) and no red for it; otherwise the job runs and its own result decides."""

    GROUPS_GREEN = [job(g, tests=TEST_ONLY_FPS[g]) for g in NAMES]

    def plan_core(self, choice, runs, fail=False):
        with contextlib.redirect_stdout(io.StringIO()) as log:
            code = ui_evidence.plan(choice, call=fake_api(runs, fail=fail), verifier=CORE_VERIFIER, tree=TEST_ONLY,
                                    now=NOW, late=True)
        self.assertEqual(code, 0, log.getvalue())
        return self.outputs(), log.getvalue()

    def gate_core(self, runs, run_id=9):
        with contextlib.redirect_stdout(io.StringIO()) as log:
            code = ui_evidence.gate(run_id, call=fake_api(runs), verifier=CORE_VERIFIER, tree=TEST_ONLY, now=NOW,
                                    core=True)
        return code, log.getvalue()

    def test_classify(self):
        self.assertEqual(ui_evidence.classify_core(core_job()), "green")
        # A100 1e (2.12.2026): core-macos runs no load test any more. A green of an older job that ran it
        # still counts, and a red there stays red (it is a test, no machinery).
        self.assertNotIn(OLD_LOAD_STEP, ui_evidence.CORE_TEST_STEPS)
        self.assertEqual(ui_evidence.classify_core(core_job(old_load_test=True)), "green")
        self.assertEqual(ui_evidence.classify_core(core_job("failure", failed=OLD_LOAD_STEP, old_load_test=True)), "red")
        self.assertEqual(ui_evidence.classify_core(core_job("failure", failed=OLD_LOAD_STEP)), "none")  # no such step
        # A test step its condition skipped tested nothing (no simulator, say): no green.
        self.assertEqual(ui_evidence.classify_core(core_job(skipped="Build and test app")), "none")
        # A176 (22.12.2026): the core tests left the job the same way. An older green still counts, an older red in one of
        # its two steps stays red; a job of today has no such step.
        for step in (OLD_CORE_BUILD, OLD_CORE_STEP):
            with self.subTest(left_with_a176=step):
                self.assertNotIn(step, ui_evidence.CORE_TEST_STEPS)
                self.assertFalse(earlier_attempts.is_machinery(step))
                self.assertEqual(ui_evidence.classify_core(core_job("failure", failed=step, old_core_tests=True)), "red")
                self.assertEqual(ui_evidence.classify_core(core_job("failure", failed=step)), "none")
        self.assertEqual(ui_evidence.classify_core(core_job(old_core_tests=True)), "green")
        self.assertEqual(ui_evidence.classify_core(core_job("failure", failed="Build app and its tests")), "red")
        timed_out = core_job("failure")
        timed_out["steps"][3]["conclusion"] = "cancelled"  # the job's time limit stopped a test step
        self.assertEqual(ui_evidence.classify_core(timed_out), "red")
        # Machinery (earlier_attempts.py): a simulator that did not boot, no runner, a cancel: no result.
        self.assertEqual(ui_evidence.classify_core(core_job("failure", failed="Fresh simulator (erased and booted)")), "none")
        self.assertEqual(ui_evidence.classify_core(dict(core_job("failure"), steps=[])), "none")
        self.assertEqual(ui_evidence.classify_core(dict(core_job(), status="in_progress", conclusion=None)), "none")
        # Red while the job runs on: pictures and a second build follow a red test step for up to 55 minutes.
        for step, state in (("Build and test app", "red"), ("Fresh simulator (erased and booted)", "none")):
            self.assertEqual(ui_evidence.classify_core(dict(core_job("failure", failed=step), status="in_progress", conclusion=None)), state, step)
        # A cancel by a newer push: its running step "cancelled", long before the time limit: no result.
        pushed = core_job("cancelled", end="2026-11-19T11:10:00Z")
        pushed["steps"][-1]["conclusion"] = "cancelled"
        self.assertEqual(ui_evidence.classify_core(pushed), "none")
        # GitHub ends a job its time limit stopped "cancelled", the running step "failure" (S1): red.
        self.assertEqual(ui_evidence.classify_core(core_job("cancelled", failed="Build and test app",
                                                            end="2026-11-19T12:00:00Z")), "red")
        hung = core_job("cancelled", end="2026-11-19T12:05:00Z")  # 65 minutes, whatever step it hung in
        hung["steps"][-1]["conclusion"] = "cancelled"
        self.assertEqual(ui_evidence.classify_core(hung), "red")
        # Since Z185 the limit is 65 minutes, not 50: a cancel after 50 or 60 is a newer push's, no hang.
        for end in ("2026-11-19T11:50:00Z", "2026-11-19T12:00:00Z"):
            pushed_late = core_job("cancelled", end=end)
            pushed_late["steps"][-1]["conclusion"] = "cancelled"
            self.assertEqual(ui_evidence.classify_core(pushed_late), "none", end)
        # A step failed before a cancel: the job is red (its tests failed).
        self.assertEqual(ui_evidence.classify_core(core_job("cancelled", failed=OLD_LOAD_STEP, old_load_test=True,
                                                            end="2026-11-19T11:10:00Z")), "red")
        self.assertEqual(ui_evidence.classify_core(core_job("cancelled", failed=OLD_CORE_STEP, old_core_tests=True,
                                                            end="2026-11-19T11:10:00Z")), "red")

    def test_the_core_green_needs_the_release_build(self):
        # Z185 (13.12.2026): main ebec0db did not build in Release (TestFlight run 49062033169, a name only the Debug
        # build has); core-macos now builds the app as TestFlight's Release smoke test does. Its green needs that step:
        # an older green without it built only Debug, so it is no green any more (the job runs again for its key).
        release = ui_evidence.RELEASE_BUILD_STEP
        self.assertIn(release, ui_evidence.CORE_TEST_STEPS)
        older = core_job()
        older["steps"] = [s for s in older["steps"] if s["name"] != release]
        self.assertEqual(ui_evidence.classify_core(older), "none")
        # Skipped by its condition (no Debug build): no green either.
        self.assertEqual(ui_evidence.classify_core(core_job(skipped=release)), "none")
        # A Release build that failed is red, never machinery (earlier_attempts.py): it blocks the merge and the reuse.
        self.assertFalse(earlier_attempts.is_machinery(release))
        self.assertEqual(ui_evidence.classify_core(core_job("failure", failed=release)), "red")
        # Stopped by its own time limit (timeout-minutes of the step): whether GitHub marks the step "failure" (above)
        # or "cancelled" (here) is not proven on a real job yet; neither is machinery, so red either way.
        stopped = core_job("failure")
        next(s for s in stopped["steps"] if s["name"] == release)["conclusion"] = "cancelled"
        self.assertEqual(ui_evidence.classify_core(stopped), "red")

    def test_an_older_core_job_had_fifty_minutes(self):
        # Jobs of the ui.yml before Z185 ran with timeout-minutes 50 and lack the Release step (GitHub lists every step
        # of a job, also skipped ones). Stopped at 50 minutes, such a job hung: still red under the new limit of 65.
        release = ui_evidence.RELEASE_BUILD_STEP

        def older(end):
            found = core_job("cancelled", end=end)
            found["steps"] = [s for s in found["steps"] if s["name"] != release]
            found["steps"][-1]["conclusion"] = "cancelled"
            return found
        self.assertEqual(ui_evidence.core_time_limit(older("2026-11-19T11:50:00Z")), 50)
        self.assertEqual(ui_evidence.core_time_limit(core_job()), 65)
        self.assertEqual(ui_evidence.classify_core(older("2026-11-19T11:50:00Z")), "red")
        self.assertEqual(ui_evidence.classify_core(older("2026-11-19T11:40:00Z")), "none")  # a newer push's cancel
        # A job without steps (no runner) has no limit to run into (Runde 2, N2): its wait is no hang.
        self.assertEqual(ui_evidence.classify_core(dict(older("2026-11-19T11:55:00Z"), steps=[])), "none")

    def test_a_core_job_says_its_own_limit(self):
        # Since Z590 (28.12.2026) a step of the job names its limit, listed also when it was skipped. A job without it ran under the
        # ui.yml before, with 65 minutes: stopped there it hung. One that says 120 was cancelled by a newer push after 65.
        def cancelled(end, *names):
            found = core_job("cancelled", end=end)
            found["steps"] = [{"name": name, "conclusion": "success"} for name in names] + found["steps"]
            found["steps"][-1]["conclusion"] = "cancelled"
            return found
        now = f"Time limit of {ui_evidence.CORE_TIMEOUT_MINUTES} minutes"
        for end, before, since in (("2026-11-19T12:03:00Z", "none", "none"), ("2026-11-19T12:04:00Z", "red", "none"),
                                   ("2026-11-19T12:05:40Z", "red", "none"), ("2026-11-19T12:50:00Z", "red", "none"),
                                   ("2026-11-19T12:58:00Z", "red", "none"), ("2026-11-19T12:59:00Z", "red", "red"), ("2026-11-19T13:01:00Z", "red", "red")):
            with self.subTest(end=end):
                self.assertEqual(ui_evidence.classify_core(cancelled(end)), before)
                self.assertEqual(ui_evidence.classify_core(cancelled(end, now)), since)
        self.assertEqual(ui_evidence.core_time_limit(cancelled("2026-11-19T12:05:00Z")), 65)
        self.assertEqual(ui_evidence.core_time_limit(cancelled("2026-11-19T12:05:00Z", now)), 120)
        # Stopped at the 115 minutes it ran with (Z590 to E30-215), a job hung, under today's limit too.
        self.assertEqual(ui_evidence.classify_core(cancelled("2026-11-19T12:54:00Z", "Time limit of 115 minutes")), "red")
        # Only the whole name says it, and a step without a name says nothing.
        for other in ("Time limits reported", f"{now} or so", None):
            self.assertEqual(ui_evidence.core_time_limit(cancelled("2026-11-19T12:05:00Z", other)), 65)
        # A green job is green however long it took.
        self.assertEqual(ui_evidence.classify_core(core_job(end="2026-11-19T12:10:00Z")), "green")

    def test_results_name_the_core_job_and_read_no_log(self):
        call = fake_api([])
        red = core_job("failure", failed=OLD_CORE_STEP, old_core_tests=True)
        entries = ui_evidence.results([run(1, "a" * 40, [red])], logs=ui_evidence.log_reader(call))
        self.assertEqual([(e["group"], e["app"], e["tests"], e["result"]) for e in entries],
                         [("core", APP[:12], CORE[:12], "red")])
        self.assertEqual(call.calls, [])

    def test_job_name_from_ui_yml_is_found(self):
        with open(os.path.join(ui_groups.ROOT, ".github", "workflows", "ui.yml"), encoding="utf-8") as f:
            workflow = f.read()
        template = re.search(r"\n    name: (Core and app tests hard .*)\n", workflow).group(1)
        rendered = (template.replace("${{ needs.plan.outputs.core_app }}", "0123456789ab")
                    .replace("${{ needs.plan.outputs.core_tests }}", "ba9876543210"))
        self.assertTrue(rendered.startswith(ui_groups.CORE_JOB + " "))
        self.assertEqual(ui_evidence.JOB_NAME.search(rendered).groups(), ("core", "0123456789ab", "ba9876543210"))

    def test_a_hang_until_the_time_limit_keeps_an_older_green_from_being_reused(self):
        """Zweitprüfung A75, S1: run 1 tested the key green, run 2 with the same key hung in "Build
        and test app" until the job's time limit (GitHub: "cancelled"). Run 3 must run the job."""
        hung = core_job("cancelled", failed="Build and test app", end="2026-11-19T11:50:00Z", job_id=12)
        runs = [run(2, "a" * 40, [hung], event="pull_request"), run(1, "a" * 40, [core_job(job_id=11)], event="pull_request")]
        out, log = self.plan_core("auto", runs)
        self.assertEqual(out["core"], "run", log)
        # Had run 3 taken the older green anyway (no core job of its own), its gate would be red.
        code, log = self.gate_core([run(3, "a" * 40, [], event="pull_request")] + runs, run_id=3)
        self.assertNotEqual(code, 0, log)

    def test_plan_reuses_a_green_for_exactly_this_key(self):
        # A fix of a UI test (commit b after a): the groups of that file run, core-macos does not.
        out, log = self.plan_core("auto", [run(1, "a" * 40, self.GROUPS_GREEN[:1] + [core_job()], event="pull_request")])
        self.assertEqual((out["core"], out["core_app"], out["core_tests"]), ("reuse", APP[:12], CORE[:12]))
        self.assertIn("UI_PLAN core: reuse: green for this app and core test code in [run 1", log)
        self.assertIn(f"{ui_groups.CORE_JOB} [core app {APP[:12]} tests {CORE[:12]}]: reuse", self.read(self.summary))

    def test_plan_runs_it_otherwise(self):
        red = core_job("failure", failed="Build and test app", end="2026-11-19T10:00:00Z")
        old_red = core_job("failure", failed=OLD_CORE_STEP, old_core_tests=True, end="2026-11-19T10:00:00Z")
        old = core_job("failure", failed=OLD_LOAD_STEP, old_load_test=True, end="2026-11-19T10:00:00Z")
        cases = {
            "no result yet": [run(1, "a" * 40, self.GROUPS_GREEN)],
            "red for this key, also before a green": [run(1, "a" * 40, [red]), run(2, "b" * 40, [core_job()])],
            "red in the core tests of a job from before A176": [run(1, "a" * 40, [old_red]), run(2, "b" * 40, [core_job()])],
            "red in the load test of a job from before A100 1e": [run(1, "a" * 40, [old]), run(2, "b" * 40, [core_job()])],
            "green with another core key": [run(1, "o" * 40, [core_job(tests=CORE_OTHER)])],
            "green whose name does not match its commit": [run(1, "o" * 40, [core_job()])],
            "green of another app": [run(1, "c" * 40, [core_job(app="f" * 64)])],
            "no test ran": [run(1, "a" * 40, [core_job(skipped="Screen images in German")])],
        }
        logs = {}
        for why, runs in cases.items():
            with self.subTest(why=why):
                if os.path.exists(self.output):
                    os.remove(self.output)
                out, logs[why] = self.plan_core("auto", runs)
                self.assertEqual(out["core"], "run", logs[why])
                self.assertEqual(out["core_tests"], CORE[:12])
        self.assertIn("UI_PLAN core: runs: red for this key in [run 1", logs["red for this key, also before a green"])
        self.assertIn("UI_PLAN core: runs: no green for this app and core test code yet", logs["no result yet"])
        # Not auto, or the API down: it runs, and the run's own result decides.
        for choice, fail in (("all", False), ("auto", True)):
            with self.subTest(choice=choice, fail=fail):
                os.remove(self.output)
                out, log = self.plan_core(choice, [run(1, "a" * 40, [core_job()])], fail=fail)
                self.assertEqual(out["core"], "run")
                self.assertIn("UI_PLAN core: runs (choice not auto", log)

    def test_no_core_output_without_core_macos(self):
        # A draft, a quick run, the night, TestFlight: ui.yml gives no --late, and core-macos does not run.
        self.plan("auto", [run(1, "a" * 40, [core_job()])])
        self.assertNotIn("core", self.outputs())

    def test_a_reused_core_holds_no_group_back(self):
        from unittest import mock
        with mock.patch.object(ui_groups.Groups, "after_build", lambda self, name: name == "small"), \
                mock.patch.object(ui_evidence, "MAC_GROUPS", 0):
            out, _ = self.plan_core("auto", [run(1, "a" * 40, [core_job()])])
            self.assertEqual((out["core"], out["late_count"]), ("reuse", "0"))
            os.remove(self.output)
            out, _ = self.plan_core("auto", [run(1, "o" * 40, [core_job(tests=CORE_OTHER)])])
            self.assertEqual((out["core"], out["late_count"]), ("run", "1"))

    def test_gate_takes_this_runs_job_when_it_ran_here(self):
        groups = run(1, "b" * 40, [job(g, tests=TEST_ONLY_FPS[g]) for g in NAMES])
        older_green = run(2, "a" * 40, [core_job(end="2026-11-19T09:00:00Z")])
        cases = {
            (0, "green here"): [groups, run(9, "b" * 40, [core_job()])],
            # A red elsewhere for the key only stops a reuse; here the job of this run decides (as before A75).
            (0, "green here, red elsewhere"): [groups, run(3, "a" * 40, [core_job("failure", failed="Build and test app")]),
                                               run(9, "b" * 40, [core_job()])],
            (1, "red here, green elsewhere"): [groups, older_green,
                                               run(9, "b" * 40, [core_job("failure", failed="Build and test app")])],
            # "Re-run failed jobs" after a red test never turns it green (earlier_attempts.py and here).
            (1, "red, then green in attempt 2"): [groups, run(9, "b" * 40, [
                core_job("failure", failed="Build and test app", job_id=91, end="2026-11-19T10:00:00Z"),
                core_job(job_id=92, attempt=2)])],
            # Machinery in attempt 1 (the simulator did not boot), green in attempt 2: green.
            (0, "machinery, then green"): [groups, run(9, "b" * 40, [
                core_job("failure", failed="Fresh simulator (erased and booted)", job_id=93, end="2026-11-19T10:00:00Z"),
                core_job(job_id=94, attempt=2)])],
        }
        for (expected, why), runs in cases.items():
            with self.subTest(why=why):
                code, log = self.gate_core(runs)
                self.assertEqual(code, expected, log)
        code, log = self.gate_core(cases[(1, "red here, green elsewhere")])
        self.assertIn(f"::error title={ui_groups.CORE_JOB}::red for this app and this test code", log)

    def test_gate_checks_a_reused_green_again(self):
        groups = run(1, "b" * 40, [job(g, tests=TEST_ONLY_FPS[g]) for g in NAMES])
        code, log = self.gate_core([groups, run(2, "a" * 40, [core_job()]), run(9, "b" * 40, [])])
        self.assertEqual(code, 0, log)
        self.assertIn(f"::notice title={ui_groups.CORE_JOB} reused::green for this app and test code", log)
        self.assertIn("core reused from run 2", self.outputs()["text"])
        # A red for the key since the plan reused it, or no green at all: not green.
        red = run(3, "a" * 40, [core_job("failure", failed="Build and test app", end="2026-11-19T13:00:00Z")])
        old = run(4, "a" * 40, [core_job("failure", failed=OLD_LOAD_STEP, old_load_test=True, end="2026-11-19T13:00:00Z")])
        for why, runs in {"red since": [groups, run(2, "a" * 40, [core_job()]), red, run(9, "b" * 40, [])],
                          "red since, in the load test of a job from before A100 1e":
                              [groups, run(2, "a" * 40, [core_job()]), old, run(9, "b" * 40, [])],
                          "no green": [groups, run(9, "b" * 40, [])]}.items():
            with self.subTest(why=why):
                self.assertEqual(self.gate_core(runs)[0], 1)
        # Without --core (TestFlight, quick, night, a draft) core-macos is not checked here.
        self.assertEqual(self.gate([groups, run(9, "b" * 40, [])], verifier=CORE_VERIFIER)[0], 0)

    def test_command_line(self):
        for wrong in (["--quick"], ["--smoke-only"], ["--stress", "10000-15", "--stress-only"]):
            with self.subTest(args=wrong):
                with contextlib.redirect_stdout(io.StringIO()) as log:
                    self.assertEqual(ui_evidence.main(["gate", "--core", *wrong]), 1)
                self.assertIn("--core is for a full run with core-macos", log.getvalue())


class CoreJobsOfRealRunsTests(unittest.TestCase):
    """classify_core on real core-macos jobs (fixtures/a75/core-jobs.json: GitHub's answers, cut to
    the fields it reads). Rule of 30.11.2026 (Z26): a new check is tested on real output, green and
    red. A job from before a test step existed, or one that got no Mac, is no result."""

    def test_real_jobs(self):
        with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "a75", "core-jobs.json"),
                  encoding="utf-8") as f:
            jobs = json.load(f)["jobs"]
        # green_46540643115 was green until Z185 (13.12.2026): it has every step but the Release build, which came
        # after it, so it is no result now, as the job before the screen images step. It counts again with that step.
        expected = {"green_46540643115": "none", "green_before_the_screen_images_step_46336722674": "none",
                    "red_test_46341539415": "red", "red_build_46324982847": "red", "no_mac_46443587120_attempt_1": "none"}
        self.assertEqual({name: ui_evidence.classify_core(job) for name, job in jobs.items()}, expected)
        release = ui_evidence.RELEASE_BUILD_STEP
        with_release = dict(jobs["green_46540643115"])
        with_release["steps"] = jobs["green_46540643115"]["steps"] + [
            {"name": release, "conclusion": "success"}]
        self.assertEqual(ui_evidence.classify_core(with_release), "green")

    def time_limit_job(self, name):
        with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "a75", "time-limit-jobs.json"),
                  encoding="utf-8") as f:
            return json.load(f)["jobs"][name]

    def test_a_real_job_that_waited_long_for_a_mac_is_no_result(self):
        """Zweitprüfung A75, Runde 2, N2: no runner for 54.7 minutes, then cancelled; GitHub gives no
        steps and started_at = created_at. The wait is no hang (earlier_attempts.py: machinery)."""
        job = self.time_limit_job("no_mac_142037310657")
        self.assertEqual((job["conclusion"], job["steps"], job["started_at"]), ("cancelled", [], job["created_at"]))
        # Over the job's limit of then (50 minutes; 65 since Z185, 13.12.2026), with no step: no hang.
        self.assertTrue(ui_evidence.ran_out_of_time(job, ui_evidence.core_time_limit(job)))
        self.assertEqual(ui_evidence.classify_core(job), "none")
        waited = dict(core_job("cancelled", end="2026-11-19T12:23:00Z"), steps=[])  # 83 minutes without a Mac
        self.assertEqual(ui_evidence.classify_core(waited), "none")

    def test_a_real_job_its_time_limit_stopped_is_red(self):
        """Zweitprüfung A75, S1: GitHub's own answer for a job that ran into its time limit."""
        job = self.time_limit_job("timed_out_141422545063")
        self.assertEqual(job["conclusion"], "cancelled")
        self.assertTrue(ui_evidence.ran_out_of_time(job, ui_evidence.CORE_TIMEOUT_MINUTES))
        self.assertEqual(ui_evidence.classify_core(job), "red")
        # Without its times (the failed test step alone) it is red as well; a push's cancel is not.
        self.assertEqual(ui_evidence.classify_core({k: v for k, v in job.items() if not k.endswith("_at")}), "red")
        pushed = dict(job, completed_at=job["started_at"],
                      steps=[dict(s, conclusion="cancelled") if s["conclusion"] == "failure" else s for s in job["steps"]])
        self.assertEqual(ui_evidence.classify_core(pushed), "none")


class Build53Tests(unittest.TestCase):
    """Build 53 (TestFlight daily build, small gate, run 46803029597, 2.12.2026) uploaded nothing: the only failure of
    flow-full was the text of a Z38 entry in .github/ui-report-only.json, but testflight.yml skipped its UI gate, as the
    UI flow had a red job (test_workflows.py, Build53GateTests). fixtures/b53: GitHub's answers for that run, cut to the
    fields read here, and the lines of the flow-full job's log that reported_only and red_in_log read (the whole log has
    4 MB; both functions give the same answer for it). Rule Z26: real output, green and red case."""

    FIXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "b53")
    FLOW_FULL_JOB = 143216838205
    # The entry as it stood in the list (since 2026-12-01, so it held on 2.12.).
    ENTRY = {"test": "AlbumistFlowUITests/test1b_AtlasLibrarySearch",
             "failure": "Failed to swipe left Target Application 'app.albumist.ios': Timed out while evaluating UI query.",
             "jobs": [142408242522, 142475846097], "finding": "Z38 (drittes Mal an derselben Stelle, neuer Text)",
             "evidence": "Lauf 46577810046 Job 142408242522 und Lauf 46598542614 Job 142475846097",
             "since": "2026-12-01 Karte"}
    # When the gate would have run: the stress pass, the last job it waits for, ended at 05:08:57.
    WHEN = datetime(2026, 12, 2, 5, 9, tzinfo=timezone.utc)
    APP = "9ea256c463da"
    TESTS = {"flow-full": "6a4d04085ab1", "contrast": "733ef400ddfb", "stress-10000-15": "da768803d7b6"}

    def setUp(self):
        with open(os.path.join(self.FIXTURES, "testflight-46803029597.json"), encoding="utf-8") as f:
            fixture = json.load(f)
        self.testflight_run, self.jobs = fixture["run"], fixture["jobs"]
        with open(os.path.join(self.FIXTURES, "flow-full-143216838205.txt"), encoding="utf-8") as f:
            self.log = f.read()
        # Both jobs the entry names failed in its test (REPORT_ONLY_PROOF): their real lines (fixtures/report_only).
        self.proof = {job_id: proof_log(job_id) for job_id in self.ENTRY["jobs"]}

    def found(self, entries, log=None, jobs=None, logs=None, runs=()):
        """results() for this run (and `runs`) with `entries` listed; `log`: flow-full's log instead of the real one;
        `logs`: other logs by job id (an exception is raised). The job ids whose log was read: self.reads."""
        listed = {**self.proof, self.FLOW_FULL_JOB: self.log if log is None else log, **(logs or {})}
        self.reads = []

        def read(job_id):
            self.reads.append(job_id)
            if isinstance(listed.get(job_id), Exception):
                raise listed[job_id]
            return listed.get(job_id)
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "ui-report-only.json")
            with open(path, "w") as f:
                json.dump({"entries": entries}, f)
            with mock.patch.object(ui_evidence, "REPORT_ONLY_FILE", path), \
                    mock.patch.object(ui_evidence.time, "sleep", lambda s: None):
                return ui_evidence.results([(self.testflight_run, jobs or self.jobs), *runs], logs=read, now=self.WHEN)

    def decisions(self, found):
        verifier = FakeVerifier({self.testflight_run["head_sha"]: (self.APP, self.TESTS)})
        return {group: ui_evidence.decide(group, self.APP, tests, found, verifier) for group, tests in self.TESTS.items()}

    def test_the_red_that_the_list_covers_counts_as_reported_and_the_small_gate_is_green(self):
        found = self.found([self.ENTRY])
        self.assertEqual({e["group"]: e["result"] for e in found},
                         {"flow-full": "reported", "contrast": "green", "stress-10000-15": "green"})
        self.assertIn("Z38", next(e["log"] for e in found if e["group"] == "flow-full"))
        decided = self.decisions(found)
        self.assertEqual({group: d["state"] for group, d in decided.items()},
                         {"flow-full": "green", "contrast": "green", "stress-10000-15": "green"})
        self.assertEqual(decided["flow-full"]["evidence"]["job_id"], self.FLOW_FULL_JOB)

    def test_without_the_entry_or_with_any_other_failure_the_small_gate_is_red(self):
        crash = self.log.replace("UI_RESULT flow-full fail", "UI_CRASH_REPORT Albumist-2026-12-02.ips\nUI_RESULT flow-full fail")
        other = self.log.replace(
            "Test Case '-[AlbumistUITests.AlbumistFlowUITests test5_InterruptedPlanCanBeLeftAndRetried]' passed",
            "<unknown>:0: error: -[AlbumistUITests.AlbumistFlowUITests test5_InterruptedPlanCanBeLeftAndRetried] : "
            "XCTAssertTrue failed - The plan was not left\nTest Case '-[AlbumistUITests.AlbumistFlowUITests "
            "test5_InterruptedPlanCanBeLeftAndRetried]' failed")
        self.assertNotEqual(other, self.log)
        for entries, log in (([], None), ([self.ENTRY], crash), ([self.ENTRY], other),
                             ([dict(self.ENTRY, since="2026-11-25 Karte")], None)):  # expired on 1.12.
            with self.subTest(entries=len(entries), changed=log is not None):
                found = self.found(entries, log)
                self.assertEqual(next(e["result"] for e in found if e["group"] == "flow-full"), "red")
                self.assertEqual(self.decisions(found)["flow-full"]["state"], "red")

    def flow_full(self, log):
        found = self.found([self.ENTRY], log)
        result = next(e["result"] for e in found if e["group"] == "flow-full")
        self.assertEqual(self.decisions(found)["flow-full"]["state"], "green" if result == "reported" else "red")
        return result

    def test_a_red_that_no_failed_test_shows_stays_red_beside_the_listed_failure(self):
        # A103, reviewer A, Ü1 (2.12.2026): ui_tests.py makes a group red without a failed test for a new finding of the
        # Main Thread Checker or a hang (quality gate, hang-gate.json mode "fail"), for a SwiftUI navigation error, and
        # its report may be cut. Beside the listed Z38 failure each of these counted as reported (small gate green).
        # The lines as ui_tests.py prints them; "::error::" shows as "##[error]" in GitHub's job log.
        before = "2026-12-02T05:00:18.3834840Z UI_RESULT flow-full fail"
        self.assertIn(before, self.log)
        mtc = ("2026-12-02T05:00:12.0000000Z UI_MTC flow-full 1x (new) -[UIView setNeedsLayout] @ Albumist AppModel.apply()\n"
               "2026-12-02T05:00:12.0000001Z ##[error]1 report(s) of UI work off the main thread (UI_MTC lines)\n"
               "2026-12-02T05:00:12.0000002Z UI_QUALITY_GATE flow-full red (hangs 0, Main Thread Checker 1)\n")
        for extra in (mtc, "UI_QUALITY_GATE flow-full red (hangs 1, Main Thread Checker 0)\n",
                      "2026-12-02T05:00:12.0000000Z ##[error]SwiftUI navigation warning in the UI run (a link leads nowhere)\n",
                      "::error::SwiftUI navigation warning in the UI run (a link leads nowhere)\n",
                      "2026-12-02T05:00:11.0500000Z UI_REPORT_CUT first: more than 15000 lines\n"):
            with self.subTest(extra=extra[:60]):
                self.assertEqual(self.flow_full(self.log.replace(before, extra + before)), "red")
        # A workflow's script that only names such a line (GitHub shows it in the job log, in colour) changes nothing,
        # and nor does a quality gate that stayed green.
        for extra in ("2026-12-02T05:00:12.0000000Z \x1b[36;1mgrep -E 'UI_QUALITY_GATE \\S+ red|UI_REPORT_CUT' out.txt\x1b[0m\n",
                      "UI_MTC_STATE flow-full launches with the checker 6, without 0, probe seen\n",
                      "UI_MTC flow-full 2x (known: Apple's own MapKit) -[UIView layoutIfNeeded] @ MapKit\n"):
            with self.subTest(extra=extra[:60]):
                self.assertEqual(self.flow_full(self.log.replace(before, extra + before)), "reported")

    def test_every_reason_of_the_red_pass_must_come_from_the_listed_failure(self):
        # The verdict line of the real pass: four reasons of the failed test lines and the result bundle's text of the
        # listed failure. Any other reason (a failure that only the result bundle shows, an unreadable bundle, a failed
        # test without a message, XCTest losing the app, a crash report) or another red pass keeps the job red.
        verdict = next(line for line in self.log.splitlines() if " UI_VERDICT " in line)
        self.assertTrue(verdict.endswith("; result bundle: " + self.ENTRY["failure"] + ")"))
        for reason in ("result bundle: XCTAssertEqual failed: (\"19\") is not equal to (\"20\")",
                       "result bundle not readable (xcresulttool: no such file)",
                       "result bundle: test5_InterruptedPlanCanBeLeftAndRetried() Failure without a message",
                       "the app was lost at launch (XCTest lost the app)", "crash report Albumist-2026-12-02.ips"):
            with self.subTest(reason=reason):
                self.assertEqual(self.flow_full(self.log.replace(verdict, verdict[:-1] + "; " + reason + ")")), "red")
        issue = self.log.replace(verdict, verdict.replace("failures counted", "failures counted; an issue was recorded"))
        self.assertEqual(self.flow_full(issue), "red")
        cut = self.log.replace(verdict, verdict[:verdict.index(" (")])  # a red verdict without reasons
        self.assertEqual(self.flow_full(cut), "red")
        # A phase without a result beside it (round 1, K3: a "fail" is never repeated, so not "retry: infra" here).
        later = "2026-12-02T05:00:12.0000000Z UI_VERDICT flow-full contrast: infra (contrast phase not started (3 min left))"
        self.assertEqual(self.flow_full(self.log.replace(verdict, verdict + "\n" + later)), "red")
        # A green pass beside it, the bundle text with XCTest's prefix or with blanks at its ends (K2), and a failure
        # text with "; " in it pass.
        green = "2026-12-02T05:00:12.0000000Z UI_VERDICT flow-full contrast: pass"
        self.assertEqual(self.flow_full(self.log.replace(verdict, verdict + "\n" + green)), "reported")
        prefixed = self.log.replace(verdict, verdict.replace("result bundle: ", "result bundle: failed - "))
        self.assertEqual(self.flow_full(prefixed), "reported")
        blanks = self.log.replace(verdict, verdict[:-1] + "  )")
        self.assertEqual(self.flow_full(blanks), "reported")
        semicolon = "Failed to swipe left Target Application 'app.albumist.ios'; Timed out while evaluating UI query."
        with_semicolon = self.log.replace(self.ENTRY["failure"], semicolon)
        found = self.found([dict(self.ENTRY, failure=semicolon)], with_semicolon)
        self.assertEqual(next(e["result"] for e in found if e["group"] == "flow-full"), "reported")

    def test_a_long_failure_is_matched_by_the_parts_the_result_bundle_and_the_live_line_keep(self):
        # ui_tests.py keeps REPORT_ONLY_BUNDLE_CUT characters of a message in the result bundle's reason and LIVE_CUT of
        # the failure's line in its copy at once (UI_LIVE); the pass's report prints the whole line. Second review of
        # Ü1, M4: the test before carried the whole line live, which ui_tests.py never prints, so in a real log a listed
        # text of more than about 230 characters was always red.
        import ui_tests
        cut, live_cut = ui_evidence.REPORT_ONLY_BUNDLE_CUT, ui_tests.LIVE_CUT
        long = self.ENTRY["failure"] + " The query was: " + "Descendants matching type Cell, " * 8
        self.assertGreater(len(long), cut)
        tree = {"testNodes": [{"nodeType": "Test Case", "name": "test1b_AtlasLibrarySearch()", "result": "Failed",
                               "children": [{"nodeType": "Failure Message", "name": long}]}]}
        self.assertEqual(ui_tests.bundle_findings(tree), ["result bundle: " + long[:cut]])
        verdict = next(line for line in self.log.splitlines() if " UI_VERDICT " in line)
        error = "<unknown>:0: error: -[AlbumistUITests.AlbumistFlowUITests test1b_AtlasLibrarySearch] : "
        self.assertGreater(len(error + long), live_cut)
        lines = self.log.replace(verdict, verdict.replace(self.ENTRY["failure"], long[:cut])).splitlines()
        self.assertTrue(lines[0].endswith(" UI_LIVE " + error + self.ENTRY["failure"]), lines[0])
        self.assertTrue(lines[5].endswith("Z " + error + self.ENTRY["failure"]), lines[5])

        def with_lines(live_line, pass_line):
            changed = list(lines)
            changed[0] = lines[0][:lines[0].index(" UI_LIVE ") + 1] + "UI_LIVE " + live_line
            changed[5] = lines[5][:lines[5].index(error)] + pass_line
            found = self.found([dict(self.ENTRY, failure=long)], "\n".join(changed) + "\n")
            return next(e["result"] for e in found if e["group"] == "flow-full")
        # As ui_tests.py prints them: the live line cut, the pass's line whole.
        self.assertEqual(with_lines((error + long)[:live_cut], error + long), "reported")
        # The pass's line differs from the listed text after the cut, or the live line is no cut copy: red.
        self.assertEqual(with_lines((error + long)[:live_cut], error + long[:-5] + "Other"), "red")
        self.assertEqual(with_lines((error + long)[:live_cut - 1], error + long), "red")
        # A cut bundle text that differs from the listed failure: red.
        other = long[:cut - 5] + "Other"
        found = self.found([dict(self.ENTRY, failure=long)], self.log.replace(verdict, verdict.replace(self.ENTRY["failure"], other))
                           .replace(self.ENTRY["failure"] + "\n", long + "\n"))
        self.assertEqual(next(e["result"] for e in found if e["group"] == "flow-full"), "red")

    def test_a_job_stopped_before_its_verdict_gives_no_result(self):
        # Second review of Ü1, S1: Build 53's flow-full as if cancelled at 04:58 (a push to the pull request, by hand) or
        # its runner lost: the Z38 failure had been in the log since 04:50:40 (UI_LIVE), test5 and the three
        # PerformanceUITests never ended, no verdict line, no UI_RESULT. Before, the entry made it "reported", green for
        # the key. Now it is no result: the listed failure counts for nothing and the rest never ran. Without the entry,
        # or with an unlisted failure shown live, it stays red as before.
        live = "\n".join(self.log.splitlines()[:2]) + "\n2026-12-02T04:58:00.0000000Z ##[error]The operation was canceled.\n"
        stopped = [dict(job, conclusion="cancelled", steps=[dict(step, conclusion="cancelled") if step["name"] == "Run UI tests"
                                                            else step for step in job["steps"]])
                   if job["id"] == self.FLOW_FULL_JOB else job for job in self.jobs]
        # A runner lost in the middle of the step: GitHub leaves it started, without a conclusion.
        lost = [dict(job, steps=[dict(step, conclusion=None, started_at="2026-12-02T04:31:02Z") if step["name"] == "Run UI tests"
                                 else step for step in job["steps"]]) if job["id"] == self.FLOW_FULL_JOB else job for job in self.jobs]
        # ui_tests.py itself stopped (a traceback) before its last line.
        traceback = self.log.replace("UI_RESULT flow-full fail", "Traceback (most recent call last):\n  File \"ui_tests.py\"")
        for jobs, log in ((stopped, live), (lost, live), (self.jobs, traceback)):
            with self.subTest(conclusion=next(j["conclusion"] for j in jobs if j["id"] == self.FLOW_FULL_JOB), log=len(log)):
                self.assertEqual(ui_evidence.classify(next(j for j in jobs if j["id"] == self.FLOW_FULL_JOB)), "red")
                found = next(e for e in self.found([self.ENTRY], log, jobs) if e["group"] == "flow-full")
                self.assertEqual((found["result"], found["log"]), ("none", "stopped before its verdict, after listed failures only"))
                self.assertNotEqual(self.decisions(self.found([self.ENTRY], log, jobs))["flow-full"]["state"], "green")
                self.assertEqual(next(e["result"] for e in self.found([], log, jobs) if e["group"] == "flow-full"), "red")
                other = log.replace(self.ENTRY["failure"], "XCTAssertTrue failed - The plan was not left", 1)
                self.assertEqual(next(e["result"] for e in self.found([self.ENTRY], other, jobs) if e["group"] == "flow-full"), "red")

    def test_a_pass_stopped_at_the_jobs_deadline_stays_red(self):
        # Second review of Ü1, M1: ui_tests.py stops a pass at the job's deadline between two tests (or with one hanging)
        # and says so only in an error line; the verdict line then names the real reasons alone. Beside the listed
        # failure that counted as reported, though the tests after the stop never ran. In GitHub's job log and in the
        # output the job keeps (ui-tests-out.txt).
        before = "2026-12-02T05:00:11.0431350Z UI_VERDICT flow-full first: fail"
        self.assertIn(before, self.log)
        for extra in ("2026-12-02T05:00:11.0400000Z ##[error]The first pass did not end before the job's deadline; no test was "
                      "running, stopped.\n",
                      "::error title=UI flow-full::The first pass did not end before the job's deadline; no test was running, "
                      "stopped.\n",
                      "##[error]The retry pass did not end before the job's deadline (AlbumistFlowUITests/test5_Interrupted"
                      "PlanCanBeLeftAndRetried hangs); stopped.\n"):
            with self.subTest(extra=extra[:60]):
                self.assertEqual(self.flow_full(self.log.replace(before, extra + before)), "red")

    def test_reasons_over_several_lines_stay_red(self):
        # Second review of Ü1, M2: XCUITest messages and xcresulttool's output can hold line breaks, and ui_tests.py
        # prints the reasons as they are. A verdict line whose reasons go on in the next line explains nothing.
        verdict = next(line for line in self.log.splitlines() if " UI_VERDICT " in line)
        for reasons in ("result bundle: Failed to swipe left Target Application 'app.albumist.ios':\n    Timed out while "
                        "evaluating UI query.",
                        "result bundle: No matches found for Button (identifier: x)\n    from input {(\n    Button\n)}",
                        "result bundle not readable (xcresulttool: error\nsecond line)"):
            with self.subTest(reasons=reasons[:40]):
                split = verdict[:verdict.index("result bundle: ")] + reasons + ")"
                self.assertEqual(self.flow_full(self.log.replace(verdict, split)), "red")

    def test_an_allowed_repeat_replaces_the_retry_verdict(self):
        # Second review of Ü1, M3: after a simulator failure ui_tests.py repeats the tests that did not pass once
        # (docs/TESTFLIGHT.md, "Erlaubte Wiederholungen"); the repeat's verdict replaces the "retry" of the pass. If the
        # repeat shows only the listed failure, the job is reported; without a repeat, or a repeat after a late launch
        # that is not green (the table: red), it stays red.
        verdict = next(line for line in self.log.splitlines() if " UI_VERDICT " in line)
        stamp = verdict[:verdict.index(" UI_VERDICT ") + 1]
        first = stamp + "UI_VERDICT flow-full first: retry (simulator not booted)\n"
        repeat = self.log.replace(verdict, verdict.replace(" first: fail ", " retry: fail "))
        self.assertEqual(self.flow_full(first + repeat), "reported")
        contrast = self.log.replace(verdict, verdict + "\n" + stamp + "UI_VERDICT flow-full contrast: retry (simulator not booted)\n"
                                    + verdict.replace(" first: fail ", " contrast-retry: fail "))
        self.assertEqual(self.flow_full(contrast), "reported")
        for after in ("UI_VERDICT retry skipped: 3 min left before the job's deadline, too little for an erase and a repeat",
                      "UI_VERDICT retry impossible: the simulator did not come back after the erase",
                      "UI_VERDICT flow-full: every selected test passed, nothing to repeat; the failed pass stays red"):
            with self.subTest(after=after[:40]):
                alone = self.log.replace(verdict, verdict + "\n" + stamp + "UI_VERDICT flow-full contrast: retry (simulator not "
                                         "booted)\n" + stamp + after)
                self.assertEqual(self.flow_full(alone), "red")
        late = first.replace("(simulator not booted)", "(the app launched late (XCTest waited 60 s))")
        counted = repeat.replace(" retry: fail (", " retry: fail (the repeat after a late launch was not green either (counted "
                                                    "as red); ")
        self.assertEqual(self.flow_full(late + counted), "red")

    def test_its_ui_flow_had_no_other_red_job_and_ran_both_groups_of_the_small_gate(self):
        # gate --ui-red (second review round 1, S1) reads the jobs of the run's UI flow: in Build 53 every job besides
        # the two group jobs passed or was skipped (plan, build; known red, summary, verdict and the unused matrix
        # entry skipped), so only flow-full's own red is left, which the list covers.
        call = fake_api([(self.testflight_run, self.jobs)])
        self.assertEqual(ui_evidence.ui_flow_check(self.testflight_run["id"], "UI flow", call),
                         ([], {"flow-full": "failure", "contrast": "success"}))
        # A red UI build in the same run blocks; the stress pass (another called workflow) is not the UI flow.
        built = [dict(j, conclusion="failure") if j["name"] == "UI flow / UI build" else j for j in self.jobs]
        reds, _ = ui_evidence.ui_flow_check(self.testflight_run["id"], "UI flow", fake_api([(self.testflight_run, built)]))
        self.assertEqual(reds, ["UI flow / UI build: failure in this run"])
        stress = [dict(j, conclusion="failure") if j["name"].startswith("Stress pass / ") else j for j in self.jobs]
        self.assertEqual(ui_evidence.ui_flow_check(self.testflight_run["id"], "UI flow",
                                                   fake_api([(self.testflight_run, stress)]))[0], [])
        # The fast gate's smoke test did not run in Build 53 (one skipped job, no jobs of its own): that blocks.
        reds, here = ui_evidence.ui_flow_check(self.testflight_run["id"], "UI smoke test (fast gate)", call)
        self.assertEqual((reds, here), ([f"UI smoke test (fast gate): none of its jobs listed for run {self.testflight_run['id']}"], {}))


    def flow_full_of(self, found):
        return [(e["result"], e["log"]) for e in found if e["group"] == "flow-full"]

    def test_an_empty_log_is_red_like_one_github_no_longer_has(self):
        """B-R1-06 (A103, reviewer A, 2.12.2026): an empty log (blanks, byte order marks) shows no test result; before,
        it was no result and the red left the history. The real greens of the run stay green (they read no log)."""
        for empty in ("", " \n\t", "\ufeff", "\ufeff\n \n"):
            with self.subTest(empty=empty):
                found = self.found([self.ENTRY], empty)
                self.assertEqual({e["group"]: (e["result"], e["log"]) for e in found},
                                 {"flow-full": ("red", "gone"), "contrast": ("green", ""), "stress-10000-15": ("green", "")})
        # The output the job kept is read when GitHub's log is empty; empty as well, it is red too.
        with tempfile.TemporaryDirectory() as kept:
            os.makedirs(os.path.join(kept, "ui-out-flow-full-attempt-1"))
            for text, result in ((self.log, "reported"), ("\ufeff \n", "red")):
                with open(os.path.join(kept, "ui-out-flow-full-attempt-1", "ui-tests-out.txt"), "w", encoding="utf-8") as f:
                    f.write(text)
                with self.subTest(kept=result), mock.patch.dict(os.environ, UI_KEPT_LOGS=kept,
                                                                GITHUB_RUN_ID=str(self.testflight_run["id"])):
                    self.assertEqual(self.flow_full_of(self.found([self.ENTRY], "")),
                                     [("red", "gone")] if result == "red" else
                                     [("reported", "reported only: " + f"{self.ENTRY['test']} ({self.ENTRY['finding']})")])

    def test_an_entry_covers_only_when_both_its_jobs_failed_in_its_test(self):
        """B-R3-05, 2 (A103, reviewer A, 2.12.2026; REPORT_ONLY_PROOF): green, the four Z38 entries of 1.12. and 2.12.
        and the real logs of the jobs they name (fixtures/report_only); red, a job that failed in another test
        (143601819052), and a log that is gone, empty or not readable."""
        for jobs in ([141089581869, 142408242522], [142408242522, 142475846097], [142475846097, 142987434098]):
            for job_id in jobs:
                self.assertEqual(ui_evidence.failed_tests(proof_log(job_id)), {self.ENTRY["test"]})
        other = 143601819052
        self.assertEqual(ui_evidence.failed_tests(proof_log(other)),
                         {"DeviceConditionUITests/test09_PhotoAccessDeniedLimitedAndRevoked"})
        self.assertEqual(self.flow_full_of(self.found([self.ENTRY]))[0][0], "reported")
        for case, entry, logs in (("another test", dict(self.ENTRY, jobs=[142408242522, other]), {other: proof_log(other)}),
                                  ("gone", self.ENTRY, {142475846097: None}), ("empty", self.ENTRY, {142475846097: "\ufeff"}),
                                  ("not readable", self.ENTRY, {142475846097: ui_evidence.ApiError("down")})):
            with self.subTest(case):
                with contextlib.redirect_stdout(io.StringIO()) as out:
                    found = self.found([entry], logs=logs)
                self.assertEqual(self.flow_full_of(found), [("red", "")])
                self.assertIn("::warning title=UI report only not proven::", out.getvalue())

    def test_the_logs_an_entry_names_are_read_once_a_verdict(self):
        again = dict(self.testflight_run, id=self.testflight_run["id"] + 1)
        jobs = [dict(j, id=j["id"] + 10**6, run_id=again["id"]) for j in self.jobs]
        found = self.found([self.ENTRY], logs={self.FLOW_FULL_JOB + 10**6: self.log}, runs=[(again, jobs)])
        self.assertEqual([r for r, _ in self.flow_full_of(found)], ["reported", "reported"])
        self.assertEqual(sorted(self.reads), sorted([self.FLOW_FULL_JOB, self.FLOW_FULL_JOB + 10**6, *self.ENTRY["jobs"]]))


class UiRedGateTests(unittest.TestCase):
    """gate --ui-red (Build 53, 2.12.2026; second review round 1, S1). testflight.yml runs its UI gate after a red UI
    flow too, so that a red the report-only list covers counts as reported. Then only such a red may stand: every other
    job of the flow passed or was skipped, and a group whose job was planned in this run counts only with that job
    (green or reported), never with an older green of the same key (here the full run of the pull request before the
    merge, run 2). The cases of S1 (a simulator that did not boot, no test result, the retry record lost, a red UI
    build) and a job without a runner are red; the same runs without --ui-red show what the review found."""

    TF = 9
    ENTRY = {"test": "AccessibilityUITests/test2_EnglishMainScreens",
             "failure": "en plan lower: 1 accessibility finding(s): contrast audit hung after its one retry", "finding": "A28",
             "evidence": "jobs 141323131322, 141398073012", "jobs": [141323131322, 141398073012], "since": "2026-11-29 App/Bau"}
    LISTED = ("x/AccessibilityUITests.swift:591: error: -[AlbumistUITests.AccessibilityUITests test2_EnglishMainScreens] : "
              "failed - en plan lower: 1 accessibility finding(s): contrast audit hung after its one retry\n"
              "Test Case '-[AlbumistUITests.AccessibilityUITests test2_EnglishMainScreens]' failed (1526.907 seconds).\n"
              "UI_RESULT small fail\n")
    OTHER = ("<unknown>:0: error: -[AlbumistUITests.AccessibilityUITests test3_LargestTextDarkModeReduceMotion] : "
             "Failed to launch app\nTest Case '-[AlbumistUITests.AccessibilityUITests "
             "test3_LargestTextDarkModeReduceMotion]' failed (996.4 seconds).\n")
    # The other jobs of ui.yml as a TestFlight run lists them (fixtures/b53).
    FLOW = {"UI plan (which groups run)": "success", "UI build": "success", "Dependabot: UI by hand": "skipped",
            "UI known red (verdict will be red)": "skipped", "UI summary (retries and flaky tests)": "skipped",
            "UI ${{ matrix.title }} [${{ matrix.group }} app ${{ matrix.app }} tests ${{ matrix.tests }}]": "skipped"}
    # The full run of the pull request before the merge: every group green for exactly this key.
    BEFORE = run(2, "b" * 40, [job(g, tests=TEST_ONLY_FPS[g], job_id=200 + i, end="2026-11-30T09:00:00Z")
                               for i, g in enumerate(NAMES)], event="pull_request", created="2026-11-30T08:00:00Z")

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.output = os.path.join(folder.name, "out")
        listed = os.path.join(folder.name, "ui-report-only.json")
        with open(listed, "w") as f:
            json.dump({"entries": [self.ENTRY]}, f)
        for patch in (mock.patch.dict(os.environ, GITHUB_OUTPUT=self.output, GITHUB_STEP_SUMMARY=os.path.join(folder.name, "s")),
                      mock.patch.object(ui_evidence, "REPORT_ONLY_FILE", listed),
                      mock.patch.object(ui_evidence.time, "sleep", lambda s: None)):
            patch.start()
            self.addCleanup(patch.stop)

    @staticmethod
    def group(group, conclusion="success", step="success", job_id=None, attempt=1, end="2026-11-30T11:00:00Z"):
        """A group job of this run's UI flow (40 minutes long: not stopped by its time limit)."""
        started = (datetime.fromisoformat(end.replace("Z", "+00:00")) - timedelta(minutes=40)).strftime("%Y-%m-%dT%H:%M:%SZ")
        return dict(job(group, conclusion, step, job_id=job_id, end=end, tests=TEST_ONLY_FPS[group], prefix="UI flow / "),
                    run_attempt=attempt, started_at=started)

    def this_run(self, *jobs, flow=None):
        """This TestFlight run: the group jobs given and the other jobs of its UI flow (FLOW, changed by `flow`)."""
        other = dict(self.FLOW, **(flow or {}))
        listed = [{"id": 950 + i, "name": f"UI flow / {n}", "conclusion": c, "status": "completed", "run_attempt": 1,
                   "started_at": "2026-11-30T10:00:00Z", "completed_at": "2026-11-30T10:10:00Z", "steps": [],
                   "html_url": "https://example/job/flow"} for i, (n, c) in enumerate(other.items())]
        return run(self.TF, "b" * 40, list(jobs) + listed, workflow="testflight.yml", created="2026-11-30T10:00:00Z")

    def gate(self, runs, ui_red="UI flow", only="full small", logs=None):
        if os.path.exists(self.output):
            os.remove(self.output)
        with contextlib.redirect_stdout(io.StringIO()) as log:
            logs = {**dict.fromkeys(self.ENTRY["jobs"], self.LISTED), **(logs or {})}  # REPORT_ONLY_PROOF
            code = ui_evidence.gate(self.TF, call=fake_api(runs, logs=logs), verifier=VERIFIER, tree=TEST_ONLY,
                                    now=WITHIN_WEEK, only=only, ui_red=ui_red)
        with open(self.output, encoding="utf-8") as f:
            return code, f.read().strip(), log.getvalue()

    def test_a_red_the_list_covers_is_reported_and_the_tag_text_says_so(self):
        here = self.this_run(self.group("full", job_id=301), self.group("small", "failure", "failure", job_id=302))
        code, text, log = self.gate([self.BEFORE, here], logs={302: self.LISTED})
        self.assertEqual(code, 0, log)
        self.assertIn("full here; small here (red, reported only)", text)
        self.assertIn("UI_REPORT_ONLY small 302", log)
        # The tag's text says it with a green UI flow too (second review round 1, K1: no test read it).
        code, text, _ = self.gate([self.BEFORE, here], ui_red="", logs={302: self.LISTED})
        self.assertEqual(code, 0)
        self.assertIn("small here (red, reported only)", text)
        # Any other failure next to the listed one stays red, also with the green of run 2.
        code, text, _ = self.gate([self.BEFORE, here], logs={302: self.LISTED + self.OTHER})
        self.assertEqual(code, 1)
        self.assertIn("small red", text)

    def test_s1_a_red_the_list_does_not_cover_never_takes_the_older_green(self):
        no_result = self.group("small", "failure", job_id=302)
        no_result["steps"].append({"name": "No test result (simulator or XCTest failed in every pass)", "conclusion": "failure"})
        record = self.group("small", "failure", job_id=302)
        record["steps"].append({"name": "Keep the retry record for the run summary (second try)", "conclusion": "failure"})
        skipped = {g: dict(self.group(g, job_id=301 + i), conclusion="skipped", steps=[]) for i, g in enumerate(("full", "small"))}
        cases = {
            "simulator did not boot": (self.this_run(self.group("full", job_id=301), self.group("small", "boot", job_id=302)),
                                       "small missing"),
            "no test result": (self.this_run(self.group("full", job_id=301), no_result), "small missing"),
            "retry record lost": (self.this_run(self.group("full", job_id=301), record), "small missing"),
            # GitHub ends a job no runner took as cancelled, without steps (fixtures/requeue).
            "no runner": (self.this_run(self.group("full", job_id=301),
                                          dict(self.group("small", "cancelled", job_id=302), steps=[])), "small missing"),
            "UI build red, groups skipped": (self.this_run(skipped["full"], skipped["small"], flow={"UI build": "failure"}),
                                             "UI flow / UI build: failure in this run"),
            "UI build red, no group job": (self.this_run(flow={"UI build": "failure"}), "UI flow / UI build: failure in this run"),
            # No runner for the UI build: cancelled, without steps; its groups skipped (second review of Build 53,
            # round 2, N5: no test held a cancelled job of the flow other than a group's).
            "UI build without a runner": (self.this_run(skipped["full"], skipped["small"], flow={"UI build": "cancelled"}),
                                          "UI flow / UI build: cancelled in this run"),
            "UI plan red": (self.this_run(flow={"UI plan (which groups run)": "failure"}),
                            "UI flow / UI plan (which groups run): failure in this run"),
        }
        for case, (here, why) in cases.items():
            with self.subTest(case):
                code, text, log = self.gate([self.BEFORE, here])
                self.assertEqual(code, 1, f"{case}: {text}")
                self.assertIn(why, text)
                if why == "small missing":
                    self.assertNotIn("small reused", text)
                self.assertIn("::error title=", log)
                # What the review found: without --ui-red the green of run 2 stood in (and the upload ran).
                code, text, _ = self.gate([self.BEFORE, here], ui_red="")
                self.assertEqual(code, 0, case)
                self.assertIn("reused from run 2", text)
        # A group job without a green result says why the older green does not count.
        log = self.gate([self.BEFORE, cases["no runner"][0]])[2]
        self.assertIn("its job in this run ended cancelled without a green result", log)

    def test_a_group_this_run_did_not_plan_may_still_be_reused(self):
        # The plan of the UI flow reused full (green for this key in run 2), only small ran here, red and listed.
        here = self.this_run(self.group("small", "failure", "failure", job_id=302))
        code, text, _ = self.gate([self.BEFORE, here], logs={302: self.LISTED})
        self.assertEqual(code, 0)
        self.assertIn("full reused from run 2 (bbbbbbb); small here (red, reported only)", text)
        # Without that green, full has no result: red.
        self.assertEqual(self.gate([here], logs={302: self.LISTED})[0], 1)

    def test_a_red_of_the_key_anywhere_still_blocks(self):
        red = run(3, "b" * 40, [dict(job("small", "failure", "failure", tests=TEST_ONLY_FPS["small"], job_id=203,
                                         end="2026-11-30T09:30:00Z"), started_at="2026-11-30T09:00:00Z")],
                  event="pull_request", created="2026-11-30T09:00:00Z")
        here = self.this_run(self.group("full", job_id=301), self.group("small", "failure", "failure", job_id=302))
        code, text, _ = self.gate([self.BEFORE, red, here], logs={302: self.LISTED, 203: self.OTHER})
        self.assertEqual(code, 1)
        self.assertIn("small red", text)

    def test_another_group_of_the_flow_counts_only_when_its_job_did_not_pass(self):
        here = [self.group("full", job_id=301), self.group("small", job_id=302)]
        self.assertEqual(self.gate([self.BEFORE, self.this_run(*here, self.group("device", job_id=303))])[0], 0)
        code, text, _ = self.gate([self.BEFORE, self.this_run(*here, self.group("device", "failure", "failure", job_id=303))])
        self.assertEqual(code, 1)
        self.assertIn("UI flow: the job of group device, which this gate does not check, ended failure in this run", text)

    def test_the_latest_attempt_of_a_job_counts(self):
        # Attempt 1: small got no runner; attempt 2 (ui-requeue.yml restarted it): green. The gate of attempt 2 passes.
        lost = dict(self.group("small", "cancelled", job_id=302, end="2026-11-30T10:30:00Z"), steps=[])
        again = self.group("small", job_id=304, attempt=2)
        self.assertEqual(self.gate([self.BEFORE, self.this_run(self.group("full", job_id=301), lost, again)])[0], 0)
        # Red in attempt 1 (a test failed, not listed) stays red, whatever attempt 2 shows.
        failed = self.group("small", "failure", "failure", job_id=302, end="2026-11-30T10:30:00Z")
        code, _, _ = self.gate([self.BEFORE, self.this_run(self.group("full", job_id=301), failed, again)],
                               logs={302: self.OTHER})
        self.assertEqual(code, 1)
        # A job of the flow that passed only in a later attempt passes.
        flow = self.this_run(self.group("full", job_id=301), self.group("small", job_id=302), flow={"UI build": "failure"})
        flow[1].append(dict(next(j for j in flow[1] if j["name"] == "UI flow / UI build"), id=990, conclusion="success",
                            run_attempt=2))
        self.assertEqual(self.gate([self.BEFORE, flow])[0], 0)

    def test_no_job_of_the_flow_listed_blocks(self):
        code, text, _ = self.gate([self.BEFORE, run(self.TF, "b" * 40, [], workflow="testflight.yml",
                                                    created="2026-11-30T10:00:00Z")])
        self.assertEqual(code, 1)
        self.assertIn(f"UI flow: none of its jobs listed for run {self.TF}", text)

    def test_the_fast_gate_with_a_red_smoke_test(self):
        key = ui_groups.Groups(TEST_ONLY).smoke_fingerprint()[:12]
        verifier = FakeVerifier(dict(VERIFIER.commits, **{"b" * 40: (APP, TEST_ONLY_FPS, {"smoke": key})}))
        smoke = dict(job("device", tests=key, job_id=300, end="2026-11-30T09:00:00Z"),
                     name=f"UI smoke test (fast gate) / UI smoke test, full flow and undo (quick) [smoke app {APP[:12]} tests {key}]")
        draft = run(8, "b" * 40, [dict(smoke, name=smoke["name"].replace("UI smoke test (fast gate) / ", ""))],
                    event="pull_request", created="2026-11-30T08:00:00Z")

        def fast(jobs):
            with contextlib.redirect_stdout(io.StringIO()):
                return ui_evidence.gate(self.TF, call=fake_api([draft, run(self.TF, "b" * 40, jobs, workflow="testflight.yml",
                                                                           created="2026-11-30T10:00:00Z")]),
                                        verifier=verifier, tree=TEST_ONLY, now=WITHIN_WEEK, smoke_only=True,
                                        ui_red="UI smoke test (fast gate)")

        build = {"id": 951, "name": "UI smoke test (fast gate) / UI build", "conclusion": "success", "run_attempt": 1,
                 "status": "completed", "steps": [], "completed_at": "2026-11-30T10:10:00Z"}
        # The smoke test of this run did not boot: the green of the pull request's draft run does not stand in.
        self.assertEqual(fast([dict(smoke, id=302, completed_at="2026-11-30T11:00:00Z",
                                    conclusion="failure", steps=job("device", "boot")["steps"]), build]), 1)
        self.assertEqual(fast([dict(smoke, id=302, completed_at="2026-11-30T11:00:00Z"), build]), 0)
        self.assertEqual(fast([dict(smoke, id=302, completed_at="2026-11-30T11:00:00Z"), dict(build, conclusion="failure")]), 1)

    def test_the_fast_gate_counts_a_smoke_test_red_the_list_covers_as_reported(self):
        # Second review of Build 53, round 2, N5: the smoke test is a group the fast gate checks; its red that the
        # list covers is reported only, not "a group this gate does not check" (a false red).
        key = ui_groups.Groups(TEST_ONLY).smoke_fingerprint()[:12]
        verifier = FakeVerifier(dict(VERIFIER.commits, **{"b" * 40: (APP, TEST_ONLY_FPS, {"smoke": key})}))
        smoke = dict(job("device", "failure", "failure", tests=key, job_id=302, end="2026-11-30T11:00:00Z"),
                     started_at="2026-11-30T10:20:00Z",  # 40 minutes: not stopped by its time limit
                     name=f"UI smoke test (fast gate) / UI smoke test, full flow and undo (quick) [smoke app {APP[:12]} tests {key}]")
        build = {"id": 951, "name": "UI smoke test (fast gate) / UI build", "conclusion": "success", "run_attempt": 1,
                 "status": "completed", "steps": [], "completed_at": "2026-11-30T10:10:00Z"}
        here = run(self.TF, "b" * 40, [smoke, build], workflow="testflight.yml", created="2026-11-30T10:00:00Z")
        if os.path.exists(self.output):
            os.remove(self.output)
        with contextlib.redirect_stdout(io.StringIO()) as log:
            logs = {**dict.fromkeys(self.ENTRY["jobs"], self.LISTED), 302: self.LISTED.replace("UI_RESULT small", "UI_RESULT smoke")}
            code = ui_evidence.gate(self.TF, call=fake_api([here], logs=logs),
                                    verifier=verifier, tree=TEST_ONLY, now=WITHIN_WEEK, smoke_only=True,
                                    ui_red="UI smoke test (fast gate)")
        with open(self.output, encoding="utf-8") as f:
            text = f.read()
        self.assertEqual(code, 0, log.getvalue())
        self.assertIn("smoke here (red, reported only)", text)
        self.assertNotIn("which this gate does not check", log.getvalue())

    def test_the_command_line(self):
        for wrong in (["--pr"], ["--quick"], ["--core"], ["--stress-only", "--stress", "10000-15"]):
            with self.subTest(wrong), contextlib.redirect_stdout(io.StringIO()) as log:
                self.assertEqual(ui_evidence.main(["gate", "--ui-red", "UI flow"] + wrong), 1)
            self.assertIn("--ui-red is for TestFlight's gate only", log.getvalue())
        with mock.patch.object(ui_evidence, "gate", return_value=0) as gate, contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(ui_evidence.main(["gate", "--groups", "full small", "--stress", "10000-15", "--ui-red", "UI flow "]), 0)
        self.assertEqual(gate.call_args.kwargs["ui_red"], "UI flow")



    def test_z76_reported_only_when_run_ui_tests_alone_did_not_pass(self):
        """Z76 (second review of Build 53, round 2, N1): the steps of Build 53's flow-full job (fixtures/b53), where only
        "Run UI tests" failed, as the steps of a reported job. Another failed step holds the gate and is named; a step
        that may fail without failing the job (continue-on-error in ui.yml, MAY_FAIL_STEPS) does not."""
        with open(os.path.join(Build53Tests.FIXTURES, "testflight-46803029597.json"), encoding="utf-8") as f:
            steps = next(j for j in json.load(f)["jobs"] if j["id"] == Build53Tests.FLOW_FULL_JOB)["steps"]

        def gate(*failed):
            small = dict(self.group("small", "failure", "failure", job_id=302),
                         steps=[dict(s, conclusion="failure") if s["name"] in failed else s for s in steps])
            return self.gate([self.BEFORE, self.this_run(self.group("full", job_id=301), small)], logs={302: self.LISTED})
        for failed in ((), ("Upload test output", "Upload video of the sorting show", "Keep the retry record for the run summary")):
            code, text, log = gate(*failed)
            self.assertEqual(code, 0, log)
            self.assertIn("small here (red, reported only)", text)
        retry = "Keep the retry record for the run summary"
        for failed, named in (((retry, f"{retry} (second try)"), f"{retry} (second try)"), (("Upload results",), "Upload results")):
            code, _, log = gate(*failed)
            self.assertEqual(code, 1)
            self.assertIn(f"the job of group small in this run, reported only, did not pass {named} either.", log)

    def test_the_steps_that_may_fail_are_those_ui_yml_lets_fail(self):
        import yaml
        with open(os.path.join(ui_groups.ROOT, ".github", "workflows", "ui.yml"), encoding="utf-8") as f:
            jobs = yaml.safe_load(f)["jobs"]
        groups = {n: job["steps"] for n, job in jobs.items() if any(s.get("name") == ui_evidence.TEST_STEP for s in job.get("steps", []))}
        self.assertEqual(set(groups), {"ui", "ui-late", "ui-replace", "kept"})
        for name, steps in groups.items():
            may = {s["name"] for s in steps if s.get("continue-on-error")}
            # kept (A186) only hands on what a Mac left: it has no video and no result bundles.
            self.assertLessEqual(may, ui_evidence.MAY_FAIL_STEPS, name)
            if name != "kept":
                self.assertEqual(may, ui_evidence.MAY_FAIL_STEPS, name)


class ReplacementEvidenceTests(unittest.TestCase):
    """Z28 (E30-30; ui_replace.py): ui.yml's job ui-replace runs a group GitHub gave no Mac once more, in the same run
    and attempt, under the lost job's name. results() keeps both jobs (another start and end); the lost one has no
    result (no step); the replacement's green counts, its red blocks, also against an older green of the same key
    (ERGEBNIS-Z28.md 4.3, KRITIK-Z28.md 1). PR #74's real jobs (fixtures/z28), with replacements derived as in
    test_requeue_no_runner.py (ReplacementRequeueTests)."""

    MERGE = "b8302a2357dfa28e1a69df4bf362bfd44d30b0d5"  # the commit PR #74's run tested (its run-name)
    APP = "c6f6ade6a6e7"
    START = "2026-12-02T11:18:40Z"
    RED_LOG = ("Test Case '-[AlbumistUITests.AccessibilityUITests test6_MainScreensAuditedOnce]' failed (3.0 seconds).\n"
               "UI_RESULT contrast fail\n")

    def setUp(self):
        from test_ui_replace import GREEN_79, LOST_74, PR74, PR79, Z28, job_by_id, jobs_of, load, replacement, run_of
        self.load, self.job_by_id, self.replacement, self.green_79 = load, job_by_id, replacement, GREEN_79
        self.doc, self.healthy = load(Z28, PR74), load(Z28, PR79)
        self.run = run_of(self.doc)
        self.jobs = jobs_of(self.doc)["jobs"]
        self.lost = {group: job_by_id(self.doc, job_id) for group, job_id in LOST_74.items()}
        self.keys = {group: ui_evidence.JOB_NAME.search(job["name"]).group(3) for group, job in self.lost.items()}
        self.verifier = FakeVerifier({self.MERGE: (self.APP + "0" * 52, self.keys)})
        with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "requeue",
                               "d-ui-contrast-red-46456160253-1.json"), encoding="utf-8") as f:
            self.red = json.load(f)

    def decide(self, group, runs):
        return ui_evidence.decide(group, self.APP, self.keys[group], ui_evidence.results(
            runs, logs=lambda job_id: self.RED_LOG, now=datetime(2026, 12, 20, tzinfo=timezone.utc)), self.verifier)

    def green(self, group, job_id):
        return self.replacement(self.lost[group], self.job_by_id(self.healthy, self.green_79[group]), self.START, job_id)

    def red_one(self, group, job_id):
        return self.replacement(self.lost[group], self.job_by_id(self.red, 142040329736), self.START, job_id)

    def test_as_github_answered_the_lost_groups_have_no_result(self):
        self.assertEqual(ui_evidence.tested_sha(self.run), self.MERGE)
        for group in self.lost:
            with self.subTest(group=group):
                self.assertEqual(ui_evidence.classify(self.lost[group]), "none")
                self.assertEqual(self.decide(group, [(self.run, self.jobs)])["state"], "missing")

    def test_a_green_replacement_counts(self):
        jobs = self.jobs + [self.green(group, 143420000001 + n) for n, group in enumerate(self.lost)]
        for n, group in enumerate(self.lost):
            with self.subTest(group=group):
                found = [e for e in ui_evidence.results([(self.run, jobs)]) if e["group"] == group]
                self.assertEqual(sorted(e["result"] for e in found), ["green", "none"])
                decision = self.decide(group, [(self.run, jobs)])
                self.assertEqual(decision["state"], "green")
                self.assertEqual(decision["evidence"]["job_id"], 143420000001 + n)

    def test_a_red_replacement_keeps_the_verdict_red(self):
        jobs = self.jobs + [self.red_one("contrast", 143420000002)]
        decision = self.decide("contrast", [(self.run, jobs)])
        self.assertEqual(decision["state"], "red")
        self.assertEqual([e["job_id"] for e in decision["reds"]], [143420000002])
        # Also against a green of the same app and test key from an earlier run (a red is never re-run to green).
        earlier = dict(self.run, id=46800000000, display_title=f"[merge {self.MERGE}] earlier",
                       created_at="2026-12-02T08:00:00Z")
        older = dict(self.green("contrast", 143300000000), run_id=46800000000, completed_at="2026-12-02T08:40:00Z")
        decision = self.decide("contrast", [(self.run, jobs), (earlier, [older])])
        self.assertEqual(decision["state"], "red")

    def test_the_output_the_replacement_kept_stands_in_for_a_missing_log(self):
        job = self.red_one("contrast", 143420000002)
        with tempfile.TemporaryDirectory() as folder:
            def keep(name, text):
                os.makedirs(os.path.join(folder, name))
                with open(os.path.join(folder, name, "ui-tests-out.txt"), "w", encoding="utf-8") as f:
                    f.write(text)
            read = lambda: ui_evidence.kept_log(job, "contrast", folder=folder, run_id="46866312711")  # noqa: E731
            self.assertIsNone(read())
            keep(f"ui-out-contrast{ui_evidence.REPLACEMENT_SUFFIX}-attempt-1", "UI_PASS contrast first\nUI_RESULT contrast fail\n")
            self.assertEqual(read(), "UI_PASS contrast first\nUI_RESULT contrast fail\n")
            with mock.patch.dict(os.environ, {"UI_KEPT_LOGS": folder, "GITHUB_RUN_ID": "46866312711"}), \
                    mock.patch.object(ui_evidence.time, "sleep", lambda s: None):
                found = [e for e in ui_evidence.results([(self.run, self.jobs + [job])], logs=lambda job_id: None)
                         if e["job_id"] == 143420000002]
            self.assertEqual([(e["result"], e["log"]) for e in found], [("red", "kept by the job (GitHub has no log)")])
            # Both outputs there (a group's own job and a replacement in one attempt, which ui.yml never runs):
            # whose is whose cannot be told, none is read, and a red stays red.
            keep("ui-out-contrast-attempt-1", "UI_PASS contrast first\nUI_RESULT contrast pass\n")
            self.assertIsNone(read())


class ListTests(unittest.TestCase):
    """AP1-NEU-01 (A103, reviewer A, 2.12.2026): a run or job list counts as read only with a whole total_count on its
    first page and at least that many ids at the end, else ApiError (as when the API does not answer). fixtures/lists:
    GitHub's real pages of ui.yml's runs 28.11. to 1.12.; fixtures/b53: the real jobs of Build 53."""

    def setUp(self):
        with open(os.path.join(FIXTURES, "lists", "ui-runs-28-to-30-nov.json"), encoding="utf-8") as f:
            self.pages = json.load(f)["pages"]
        self.runs = [r for p in self.pages for r in p["workflow_runs"]]

    def runs_read(self, page_of):
        def call(path, **params):
            self.assertEqual((path, params["created"]), ("actions/workflows/ui.yml/runs", "2026-11-28T00:00:00Z..2026-12-01T00:00:00Z"))
            return page_of(params["page"])
        start, end = datetime(2026, 11, 28, tzinfo=timezone.utc), datetime(2026, 12, 1, tzinfo=timezone.utc)
        return [r["id"] for r in ui_evidence.list_runs(call, "ui.yml", start, end)]

    def later(self, listed):
        """The real first page, then the pages of `listed` (the runs as they stand when the next pages are read)."""
        return lambda page: (self.pages[0] if page == 1 else
                             {"total_count": len(listed), "workflow_runs": listed[(page - 1) * 100:page * 100]})

    def test_runs(self):
        ids = [r["id"] for r in self.runs]
        self.assertEqual((len(ids), len(set(ids))), (129, 129))
        self.assertEqual(self.runs_read(lambda page: self.pages[page - 1]), ids)
        # A run started while the pages are read moves the second page by one: a run comes twice, none is missed.
        self.assertEqual(self.runs_read(self.later([{"id": 1, "created_at": "2026-11-30T23:59:59Z"}] + self.runs)), ids)
        # A run deleted while they are read: the first run of the second page moves to the first and is missed.
        with self.assertRaisesRegex(ui_evidence.ApiError, "128 of 129 listed"):
            self.runs_read(self.later(self.runs[:50] + self.runs[51:]))
        for total in (None, "129", 129.0, True, -1):
            with self.subTest(total=total), self.assertRaisesRegex(ui_evidence.ApiError, "no total_count"):
                self.runs_read(lambda page: dict(self.pages[page - 1], total_count=total))

    def test_jobs(self):
        with open(os.path.join(FIXTURES, "b53", "testflight-46803029597.json"), encoding="utf-8") as f:
            jobs = json.load(f)["jobs"]
        ids = [j["id"] for j in jobs]

        def read(later, total=True):
            def call(path, **params):
                self.assertEqual((path, params["filter"]), ("actions/runs/46803029597/jobs", "all"))
                listed = jobs if params["page"] == 1 else later
                answer = {"jobs": listed[(params["page"] - 1) * 10:params["page"] * 10]}  # pages of 10: paging is read
                return dict(answer, total_count=len(listed)) if total else answer
            return [j["id"] for j in ui_evidence.job_list(call, {"id": 46803029597})]
        self.assertEqual(read(jobs), ids)
        self.assertEqual(read([dict(jobs[0], id=1)] + jobs), ids)  # a job started meanwhile: one comes twice
        with self.assertRaisesRegex(ui_evidence.ApiError, f"{len(ids) - 1} of {len(ids)} listed"):
            read(jobs[:5] + jobs[6:])
        with self.assertRaisesRegex(ui_evidence.ApiError, "no total_count"):
            read(jobs, total=False)


class Ue3AcceptanceTests(unittest.TestCase):
    """Ü3 (2.12.2026): a cancel during an allowed repeat is no result, a failure before it stays red. fixtures/ue3: the
    lines of five real job logs that red_in_log reads (it gives the same answer for the whole logs)."""

    EXPECTED = {142475965033: ("smoke", False), 143161634032: ("large-library", True), 142024654336: ("device", True),
                141964601547: ("flow-other", True), 142051210038: ("flow-other", False)}

    @staticmethod
    def log(job_id):
        with open(os.path.join(FIXTURES, "ue3", f"{job_id}.txt"), encoding="utf-8") as f:
            return f.read()

    def test_red_in_log(self):
        self.assertEqual({j: ui_evidence.red_in_log(self.log(j), group) for j, (group, _) in self.EXPECTED.items()},
                         {j: red for j, (_, red) in self.EXPECTED.items()})

    def test_the_cancelled_job_as_github_lists_it(self):
        """Job 142051210038 (run 46472044986, fixtures/earlier), cancelled in "Run UI tests" with no failure: no result;
        with an empty log, or none, red (B-R1-06)."""
        with open(os.path.join(FIXTURES, "earlier", "ui-46472044986.json"), encoding="utf-8") as f:
            jobs = json.load(f)["answers"]["actions/runs/46472044986/attempts/1/jobs"]["jobs"]
        cancelled = next(j for j in jobs if j["id"] == 142051210038)
        ui = {"id": 46472044986, "path": ".github/workflows/ui.yml", "event": "push", "head_sha": "c" * 40}
        for text, expected in ((self.log(142051210038), ("none", "")), ("", ("red", "gone")), (None, ("red", "gone"))):
            with self.subTest(text=bool(text)), mock.patch.object(ui_evidence.time, "sleep", lambda s: None):
                found = ui_evidence.results([(ui, [cancelled])], logs={142051210038: text}.get)
                self.assertEqual([(e["result"], e["log"]) for e in found], [expected])


if __name__ == "__main__":
    unittest.main()
