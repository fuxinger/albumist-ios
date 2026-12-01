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


if __name__ == "__main__":
    unittest.main()
