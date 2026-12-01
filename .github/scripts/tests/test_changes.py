"""changes.py: which pull requests keep CI's macOS job off (rebuild stage S7, 30.11.2026)."""
import contextlib
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
os.environ.setdefault("GITHUB_REPOSITORY", "owner/repo")
import changes  # noqa: E402


def git(cwd, *args):
    out = subprocess.run(["git", *args], cwd=cwd, capture_output=True, text=True, check=True)
    return out.stdout.strip()


class PullRequestDocsOnlyTests(unittest.TestCase):
    """With no path filter on pull requests (ci.yml), a pull request whose merge commit changes
    only documentation against its base (the first parent) skips the macOS job, also when no
    tested ancestor is found; anything else goes on to the usual check (fails closed)."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.dir = folder.name
        git(self.dir, "init", "-q", "-b", "main")
        git(self.dir, "config", "user.email", "ci@example.invalid")
        git(self.dir, "config", "user.name", "CI")
        self.write("Sources/Core.swift", "struct Core {}")
        self.write("README.md", "# Albumist")
        git(self.dir, "add", "-A")
        git(self.dir, "commit", "-q", "-m", "base")
        self.base = git(self.dir, "rev-parse", "HEAD")
        cwd = os.getcwd()
        os.chdir(self.dir)
        self.addCleanup(os.chdir, cwd)

    def write(self, path, text):
        full = os.path.join(self.dir, path)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, "w", encoding="utf-8") as f:
            f.write(text)

    def merge_commit(self, files):
        """A branch with these changes and GitHub's merge commit of it (first parent: the base)."""
        git(self.dir, "checkout", "-q", "-b", f"pr-{len(files)}-{abs(hash(tuple(files))) % 1000}", self.base)
        for path, text in files.items():
            self.write(path, text)
        git(self.dir, "add", "-A")
        git(self.dir, "commit", "-q", "-m", "pr")
        branch = git(self.dir, "rev-parse", "HEAD")
        git(self.dir, "checkout", "-q", "--detach", self.base)
        self.write("CHANGELOG.md", "base moved on")  # the base moved on: only the PR's own diff counts
        git(self.dir, "add", "-A")
        git(self.dir, "commit", "-q", "-m", "main moved")
        git(self.dir, "merge", "-q", "--no-ff", "-m", "merge", branch)
        return git(self.dir, "rev-parse", "HEAD")

    def test_documentation_only(self):
        head = self.merge_commit({"README.md": "# new", "docs/TEST_COVERAGE_MAP.txt": "map"})
        self.assertEqual(sorted(changes.pull_request_docs_only(head)), ["README.md", "docs/TEST_COVERAGE_MAP.txt"])

    def test_code_or_no_merge_commit_is_none(self):
        head = self.merge_commit({"README.md": "# new", "Sources/Core.swift": "struct Core { let x = 1 }"})
        self.assertIsNone(changes.pull_request_docs_only(head))
        self.assertIsNone(changes.pull_request_docs_only(self.base))  # no first parent: git fails

    def test_main_writes_code_false_without_asking_the_api(self):
        head = self.merge_commit({"docs/PLAN.md": "plan"})
        event = os.path.join(self.dir, "event.json")
        output = os.path.join(self.dir, "out")
        with open(event, "w", encoding="utf-8") as f:
            json.dump({"pull_request": {"head": {"ref": "pr"}}}, f)
        env = {"GITHUB_EVENT_NAME": "pull_request", "GITHUB_EVENT_PATH": event, "GITHUB_SHA": head,
               "GITHUB_OUTPUT": output}
        with mock.patch.dict(os.environ, env), mock.patch.object(changes, "find_base", side_effect=AssertionError), \
                contextlib.redirect_stdout(io.StringIO()) as log:
            changes.main()
        with open(output, encoding="utf-8") as f:
            found = dict(line.split("=", 1) for line in f.read().splitlines())
        self.assertEqual((found["code"], found["swift"]), ("false", "false"))
        self.assertEqual(found["base"], git(self.dir, "rev-parse", f"{head}^1"))
        self.assertIn("documentation only", log.getvalue())



class MainTestedByPullRequestTests(unittest.TestCase):
    """A75 (1.12.2026): after a merge, CI's macOS job does not test again on main what the merged
    pull request's full UI run passed: only when that run's merge commit has exactly the tree of
    the commit on main and its verdict checked the Mac jobs (not a documentation-only run). Anything
    else, or any failure, goes on to the usual check, which counts such a commit as tested."""

    def setUp(self):
        # The fake API's repository: on GitHub's runners GITHUB_REPOSITORY is the real one, and changes.REPO
        # was read from it at import (PR #63: these tests were red in CI only).
        repo = mock.patch.object(changes, "REPO", "owner/repo")
        repo.start()
        self.addCleanup(repo.stop)
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.dir = folder.name
        git(self.dir, "init", "-q", "-b", "main")
        git(self.dir, "config", "user.email", "ci@example.invalid")
        git(self.dir, "config", "user.name", "CI")
        self.commit({"Sources/Core.swift": "struct Core {}"})
        self.base = git(self.dir, "rev-parse", "HEAD")
        git(self.dir, "checkout", "-q", "-b", "pr")
        self.commit({"Sources/Core.swift": "struct Core { let x = 1 }"})
        self.head = git(self.dir, "rev-parse", "HEAD")
        git(self.dir, "checkout", "-q", "--detach", self.base)
        git(self.dir, "merge", "-q", "--no-ff", "-m", "merge", self.head)
        self.merge = git(self.dir, "rev-parse", "HEAD")  # what the pull request's UI run tested
        tree = git(self.dir, "rev-parse", f"{self.merge}^{{tree}}")
        self.squash = git(self.dir, "commit-tree", tree, "-p", self.base, "-m", "squash")  # main, same content
        git(self.dir, "checkout", "-q", "--detach", self.base)
        self.commit({"Sources/Other.swift": "struct Other {}"})  # main moved before the merge
        self.squash_moved = git(self.dir, "commit-tree", git(self.dir, "rev-parse", "HEAD^{tree}"), "-p", self.base,
                                "-m", "squash after main moved")
        self.trees = {sha: git(self.dir, "rev-parse", f"{sha}^{{tree}}") for sha in (self.merge, self.squash)}
        cwd = os.getcwd()
        os.chdir(self.dir)
        self.addCleanup(os.chdir, cwd)

    def commit(self, files):
        for path, text in files.items():
            full = os.path.join(self.dir, path)
            os.makedirs(os.path.dirname(full), exist_ok=True)
            with open(full, "w", encoding="utf-8") as f:
                f.write(text)
        git(self.dir, "add", "-A")
        git(self.dir, "commit", "-q", "-m", "change")

    MAC = {"macOS core tests with hard time limits": "success", "Documentation only (no Mac job)": "skipped",
           "Core tests (Linux) green": "success", "UI groups green for this app and test code": "success"}
    DOCS = {"macOS core tests with hard time limits": "skipped", "Documentation only (no Mac job)": "success",
            "Core tests (Linux) green": "success", "UI groups green for this app and test code": "skipped"}

    def api(self, verdict="UI verdict (full)", conclusion="success", merged=True, base="main", fork=False,
            run_fork=False, title=None, steps=None):
        calls = []

        def call(path, **params):
            calls.append((path, params))
            if path.startswith("commits/"):
                return [{"number": 61, "merged_at": "2026-12-01T01:00:00Z" if merged else None, "base": {"ref": base},
                         "head": {"sha": self.head, "repo": {"full_name": "fork/repo" if fork else "owner/repo"}}}]
            if path == "actions/workflows/ui.yml/runs":
                self.assertEqual((params["event"], params["head_sha"]), ("pull_request", self.head))
                return {"workflow_runs": [{"id": 5, "html_url": "https://example/run/5",
                                           "display_title": title or f"[merge {self.merge}] A pull request",
                                           "head_repository": {"full_name": "fork/repo" if run_fork else "owner/repo"}}]}
            if path == "actions/runs/5/jobs":
                run_steps = [{"name": name, "conclusion": end} for name, end in (self.MAC if steps is None else steps).items()]
                return {"jobs": [{"name": "UI verdict (smoke)", "conclusion": "success", "steps": []},
                                 {"name": verdict, "conclusion": conclusion, "steps": run_steps}]}
            if path.startswith("git/commits/"):
                return {"tree": {"sha": self.trees[path.split("/")[-1]]}}
            raise AssertionError(path)
        call.calls = calls
        return call

    def check_tested(self, head, **kw):
        with mock.patch.object(changes, "api", self.api(**kw)):
            return changes.pull_request_tested(head)

    def test_the_same_tree_passed_before_the_merge(self):
        number, run = self.check_tested(self.squash)
        self.assertEqual((number, run["id"]), (61, 5))

    def test_a_merge_that_changes_ci_yml_runs_the_job(self):
        """Zweitprüfung A75, k5: the full UI run tested the content, not a new version of CI's job."""
        git(self.dir, "checkout", "-q", "--detach", self.base)
        self.commit({".github/workflows/ci.yml": "name: CI\n"})
        changed = git(self.dir, "rev-parse", "HEAD")
        self.assertTrue(changes.changes_ci(changed))
        self.assertFalse(changes.changes_ci(self.squash))
        self.assertTrue(changes.changes_ci(self.base))  # no parent: git cannot tell, the job runs
        fake = self.api()
        with mock.patch.object(changes, "api", fake), mock.patch.object(changes, "changes_ci", return_value=True), \
                contextlib.redirect_stdout(io.StringIO()) as log:
            self.assertIsNone(changes.pull_request_tested(self.squash))
        self.assertEqual(fake.calls, [])
        self.assertIn("changes .github/workflows/ci.yml", log.getvalue())

    def newer_run(self, jobs):
        """The fake API with a newer run (6) of the same head before run 5, its jobs `jobs`."""
        older = self.api()

        def call(path, **params):
            if path == "actions/workflows/ui.yml/runs":
                runs = older(path, **params)["workflow_runs"]
                return {"workflow_runs": [dict(runs[0], id=6, html_url="https://example/run/6")] + runs}
            if path == "actions/runs/6/jobs":
                return {"jobs": jobs}
            return older(path, **params)
        return call

    def test_the_newest_full_verdict_of_the_head_decides(self):
        """Zweitprüfung A75, k6: a red full run after a green one of the same head is never passed
        over; a newer run without a full verdict (smoke, skipped, cancelled) says nothing."""
        steps = [{"name": name, "conclusion": end} for name, end in self.MAC.items()]
        cases = {"red": ([{"name": "UI verdict (full)", "conclusion": "failure", "steps": steps}], None),
                 "smoke only": ([{"name": "UI verdict (smoke)", "conclusion": "success", "steps": []}], 5),
                 "cancelled": ([{"name": "UI verdict (full)", "conclusion": "cancelled", "steps": []}], 5),
                 "documentation only": ([{"name": "UI verdict (full)", "conclusion": "success",
                                          "steps": [{"name": n, "conclusion": e} for n, e in self.DOCS.items()]}], None)}
        for why, (jobs, expected) in cases.items():
            with self.subTest(why=why), mock.patch.object(changes, "api", self.newer_run(jobs)):
                found = changes.pull_request_tested(self.squash)
                self.assertEqual(found and found[1]["id"], expected)

    def test_anything_else_is_not(self):
        self.assertIsNone(self.check_tested(self.squash_moved))  # main moved: another tree
        no_core = dict(self.MAC, **{"macOS core tests with hard time limits": "failure"})
        cases = {"verdict red": {"conclusion": "failure"}, "only the smoke verdict": {"verdict": "UI verdict (quick)"},
                 "not merged": {"merged": False}, "into another branch": {"base": "release"},
                 "from a fork": {"fork": True}, "a fork's run": {"run_fork": True}, "no merge commit named": {"title": "A PR"},
                 "documentation only: no Mac job ran": {"steps": self.DOCS}, "a Mac step not green": {"steps": no_core},
                 "no steps listed": {"steps": {}}}
        for why, kw in cases.items():
            with self.subTest(why=why):
                self.assertIsNone(self.check_tested(self.squash, **kw))

    def run_main(self, head, event="push", ref="refs/heads/main", api=None, base=None, workflow="ci.yml"):
        output = os.path.join(self.dir, "out")
        if os.path.exists(output):
            os.remove(output)
        env = {"GITHUB_EVENT_NAME": event, "GITHUB_EVENT_PATH": "", "GITHUB_SHA": head, "GITHUB_OUTPUT": output,
               "GITHUB_REF": ref, "GITHUB_REF_NAME": ref.rsplit("/", 1)[-1]}
        with mock.patch.dict(os.environ, env), mock.patch.object(changes, "api", api or self.api()), \
                mock.patch.object(changes, "WORKFLOW", workflow), \
                mock.patch.object(changes, "find_base", return_value=base) as find, \
                contextlib.redirect_stdout(io.StringIO()) as log:
            changes.main()
        with open(output, encoding="utf-8") as f:
            return dict(line.split("=", 1) for line in f.read().splitlines()), log.getvalue(), find

    def test_main_skips_the_mac_job_for_the_tested_tree(self):
        found, log, find = self.run_main(self.squash)
        self.assertEqual(found["code"], "false")
        self.assertIn("pull request #61 passed its full UI run 5", log)
        self.assertIn("::notice title=Tested before the merge::", log)
        find.assert_not_called()

    def test_otherwise_the_usual_check_decides(self):
        for why, head, kw in (("main moved", self.squash_moved, {}), ("a branch", self.squash, {"ref": "refs/heads/x"}),
                              ("another workflow's job", self.squash, {"workflow": "ui.yml"})):
            with self.subTest(why=why):
                found, _, find = self.run_main(head, **kw)
                self.assertEqual(found["code"], "true")
                find.assert_called_once()

        def down(path, **params):
            raise changes.urllib.error.URLError("down")
        found, log, find = self.run_main(self.squash, api=down)
        self.assertEqual(found["code"], "true")
        self.assertIn("CHANGES pull request run not readable", log)
        find.assert_called_once()

    def ci_run(self, sha, ios="skipped", event="push", branch="main"):
        return {"id": 7, "head_sha": sha, "event": event, "head_branch": branch}, \
            {"jobs": [{"name": "Changes / What changed", "conclusion": "success"},
                      {"name": "iOS build and tests (macOS)", "conclusion": ios}]}

    def check_tested_job(self, run, jobs, workflow="ci.yml", **kw):
        pull_api = self.api(**kw)

        def call(path, **params):
            return jobs if path == "actions/runs/7/jobs" else pull_api(path, **params)
        with mock.patch.object(changes, "api", call), mock.patch.object(changes, "WORKFLOW", workflow), \
                contextlib.redirect_stdout(io.StringIO()):
            return changes.tested_job(run)

    def test_a_skipped_main_commit_counts_as_tested_when_its_tree_passed(self):
        """So a documentation-only merge after it is compared with it (code=false), not with the
        last commit on which the macOS job itself ran."""
        self.assertTrue(self.check_tested_job(*self.ci_run(self.squash, ios="success"), steps=self.DOCS))
        self.assertTrue(self.check_tested_job(*self.ci_run(self.squash)))

    def test_otherwise_a_skipped_job_is_not_a_tested_commit(self):
        def down(path, **params):
            raise changes.urllib.error.URLError("down")
        cases = {"another tree on main": (self.ci_run(self.squash_moved), {}),
                 "documentation-only pull request run": (self.ci_run(self.squash), {"steps": self.DOCS}),
                 "job red": (self.ci_run(self.squash, ios="failure"), {}),
                 "job cancelled": (self.ci_run(self.squash, ios="cancelled"), {}),
                 "a pull request's run": (self.ci_run(self.squash, event="pull_request", branch="x"), {}),
                 "a branch": (self.ci_run(self.squash, branch="x"), {}),
                 "another workflow": (self.ci_run(self.squash), {"workflow": "ui.yml"})}
        for why, ((run, jobs), kw) in cases.items():
            with self.subTest(why=why):
                self.assertFalse(self.check_tested_job(run, jobs, **kw))
        run, jobs = self.ci_run(self.squash)
        with mock.patch.object(changes, "api", lambda path, **p: jobs if path.endswith("/jobs") else down(path)), \
                contextlib.redirect_stdout(io.StringIO()) as log:
            self.assertFalse(changes.tested_job(run))
        self.assertIn("not counted as tested", log.getvalue())



class RealRunsTests(unittest.TestCase):
    """The A75 skip on real answers of GitHub's API (fixtures/a75, cut to the fields changes.py
    reads; rule of 30.11.2026, Z26: tested on real output, both ways). main after PR #57 has the
    tree of the merge commit its full UI run passed; main after PR #49 has not (main moved)."""

    FIXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "a75")

    def load(self, name):
        with open(os.path.join(self.FIXTURES, name), encoding="utf-8") as f:
            return json.load(f)

    def replay(self, name):
        case = self.load(name)

        def call(path, **params):
            return case["answers"][path + (f"?{changes.urllib.parse.urlencode(params)}" if params else "")]
        # The API's part; whether a merge changed ci.yml is git's (test_a_merge_that_changes_ci_yml_runs_the_job),
        # and a test checkout may lack these commits.
        with mock.patch.object(changes, "api", call), mock.patch.object(changes, "tree_of", return_value=case["tree"]), \
                mock.patch.object(changes, "REPO", "fuxinger/albumist-ios"), \
                mock.patch.object(changes, "changes_ci", return_value=False):  # the fixtures' repository (public)
            return changes.pull_request_tested(case["head"])

    def test_main_after_pr_57_was_tested_by_its_full_run(self):
        number, run = self.replay("main-pr57-same-tree.json")
        self.assertEqual((number, run["id"]), (57, 46540643115))

    def test_main_after_pr_49_was_not(self):
        self.assertIsNone(self.replay("main-pr49-main-moved.json"))

    def test_only_a_full_verdict_that_checked_the_macs_counts(self):
        jobs = self.load("verdicts.json")["jobs"]
        found = {name: changes.mac_verdict([job]) for name, job in jobs.items()}
        self.assertEqual(found, {"full_with_mac_46540643115": True, "full_documentation_only_46550852159": False,
                                 "smoke_documentation_only_46550836245": False})


if __name__ == "__main__":
    unittest.main()
