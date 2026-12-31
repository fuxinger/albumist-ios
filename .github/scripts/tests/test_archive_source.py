"""archive_source.py (A221 c, E30-170, 28.12.2026): which unsigned archive belongs to a build. An archive counts only for exactly the
app the UI gate asks green groups for, from a Mac of a pull request's run of this repository; everything else is "none", and then
the Mac way builds. The run and the artifacts are GitHub's real answers of 27.12.2026, only with the names the archive has."""
import contextlib
import datetime as dt
import io
import os
import subprocess
import sys
import tempfile
import unittest
import urllib.parse
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
import archive_source as source  # noqa: E402

APP, OTHER, RECIPE = "a" * 64 + "-" + "1" * 12, "b" * 64 + "-" + "1" * 12, "a" * 64 + "-" + "2" * 12
MERGE, REPO = "c" * 40, "fuxinger/albumist-ios"
NOW = dt.datetime(2026, 12, 28, 3, 0, tzinfo=dt.timezone.utc)


def artifact(name, run=7, minutes=20, **change):
    """As GET actions/artifacts gives it."""
    made = (NOW - dt.timedelta(minutes=minutes)).strftime("%Y-%m-%dT%H:%M:%SZ")
    return {"id": 8685934731, "name": name, "size_in_bytes": 73700000, "expired": False, "digest": "sha256:" + "d" * 64, "created_at": made,
            "workflow_run": {"id": run, "repository_id": 1, "head_repository_id": 1, "head_branch": "claude/x", "head_sha": "e" * 40}, **change}


def ui_run(**change):
    """As GET actions/runs/<id> gives a full run of a pull request."""
    return {"id": 7, "path": ".github/workflows/ui.yml", "event": "pull_request", "status": "completed", "conclusion": "success",
            "display_title": f"[merge {MERGE}] Titel des Pull Requests",
            "head_repository": {"full_name": REPO}, **change}


class Commits:
    def __init__(self):
        self.keys = {MERGE: APP}

    def key(self, commit):
        return self.keys.get(commit)


class Case(unittest.TestCase):
    def setUp(self):
        self.artifacts, self.runs, self.asked, self.slept = [], {7: ui_run()}, [], 0
        self.commits = Commits()
        self.assertTrue(source.ui_evidence.MERGE.match(ui_run()["display_title"]), "the title of a full run has changed")

    def get(self, path):
        self.asked.append(path)
        if path.startswith("actions/artifacts?"):
            name = dict(urllib.parse.parse_qsl(path.split("?", 1)[1]))["name"]
            now = NOW + dt.timedelta(seconds=self.slept)
            return {"artifacts": [a for a in self.artifacts if a["name"] == name
                                  and dt.datetime.fromisoformat(a["created_at"].replace("Z", "+00:00")) <= now]}
        return self.runs[int(path.removeprefix("actions/runs/"))]

    def sleep(self, seconds):
        self.slept += seconds

    def find(self, wanted=APP):
        with contextlib.redirect_stdout(io.StringIO()) as out:
            found = source.find(wanted, self.get, self.commits, REPO, self.sleep, lambda: NOW + dt.timedelta(seconds=self.slept))
        self.said = out.getvalue()
        return found


class ArchiveTests(Case):
    def test_the_archive_of_this_app(self):
        self.artifacts = [artifact("unsigned-app-" + APP), artifact("archive-begun-" + APP, minutes=32)]
        self.assertEqual(self.find(), {"found": "true", "run": 7, "name": "unsigned-app-" + APP, "commit": MERGE})
        self.assertEqual(self.slept, 0)

    def test_none(self):
        self.assertEqual((self.find(), self.slept), ({"found": "false"}, 0))
        self.artifacts = [artifact("unsigned-app-" + OTHER)]
        self.assertEqual(self.find(), {"found": "false"})

    def test_whatever_is_not_from_a_pull_request_here_does_not_count(self):
        name = "unsigned-app-" + APP
        for run in (ui_run(path=".github/workflows/mac-proof.yml"), ui_run(event="workflow_dispatch"), ui_run(event="push"),
                    ui_run(head_repository={"full_name": "somebody/albumist-ios"}), ui_run(head_repository=None),
                    ui_run(display_title="UI tests"), ui_run(display_title=None)):
            with self.subTest(run=run):
                self.artifacts, self.runs[7] = [artifact(name)], run
                self.assertEqual(self.find(), {"found": "false"})
                self.assertIn("not taken", self.said)
        self.runs[7] = ui_run()
        for change in ({"expired": True}, {"workflow_run": {"id": 7, "repository_id": 1, "head_repository_id": 2}}, {"workflow_run": None},
                       {"workflow_run": {"id": 7}}):
            with self.subTest(change):
                self.artifacts = [artifact(name, **change)]
                self.assertEqual(self.find(), {"found": "false"})

    def test_the_commit_must_hold_exactly_this_app(self):
        """The name alone is a claim; git says what the tested commit holds, and with which scripts its archive was built."""
        self.artifacts = [artifact("unsigned-app-" + APP)]
        for have in (OTHER, RECIPE, None):
            self.commits.keys[MERGE] = have
            self.assertEqual(self.find(), {"found": "false"})
            self.assertIn("not taken", self.said)

    def test_the_newest_one_that_counts(self):
        name = "unsigned-app-" + APP
        self.runs.update({8: ui_run(event="push"), 9: ui_run(display_title=ui_run()["display_title"].replace(MERGE, "f" * 40))})
        self.commits.keys["f" * 40] = APP
        self.artifacts = [artifact(name, 7, 90), artifact(name, 9, 40), artifact(name, 8, 5)]
        self.assertEqual((self.find()["run"], self.find()["commit"]), (9, "f" * 40))


class WaitTests(Case):
    """The pull request is merged while the Mac that tested it still builds the archive."""

    def setUp(self):
        super().setUp()
        self.runs[7] = ui_run(status="in_progress", conclusion=None)

    def test_a_mac_that_builds_it_is_waited_for(self):
        self.artifacts = [artifact("archive-begun-" + APP, minutes=4), artifact("unsigned-app-" + APP, minutes=-8)]
        self.assertEqual(self.find()["found"], "true")
        self.assertEqual(self.slept, 8 * 60)

    def test_the_search_has_its_own_budget_after_a_late_start(self):
        # The Mac began 24 min before this job. Setup, archive and upload end in minute 31, seven minutes from now.
        self.artifacts = [artifact("archive-begun-" + APP, minutes=24), artifact("unsigned-app-" + APP, minutes=-7)]
        self.assertEqual((self.find()["found"], self.slept), ("true", 7 * 60))

    def test_a_second_start_does_not_renew_the_search_budget(self):
        self.runs[8] = ui_run(id=8, status="in_progress", conclusion=None)
        self.artifacts = [artifact("archive-begun-" + APP, minutes=0), artifact("archive-begun-" + APP, run=8, minutes=-27),
                          artifact("unsigned-app-" + APP, run=8, minutes=-31)]
        self.assertEqual((self.find()["found"], self.slept), ("false", 30 * 60))

    def test_one_that_never_brings_it_is_left_behind(self):
        self.artifacts = [artifact("archive-begun-" + APP, minutes=4)]
        self.assertEqual(self.find(), {"found": "false"})
        self.assertEqual(self.slept, source.WAIT_MINUTES * 60)
        # The workflow gives this step a little more than that, else it would end without an answer (test_upload_mac.py).
        self.assertLessEqual(self.slept / 60, source.WAIT_MINUTES)

    def test_an_ended_run_is_not_waited_for(self):
        self.runs[7] = ui_run(conclusion="cancelled")
        self.artifacts = [artifact("archive-begun-" + APP, minutes=4)]
        self.assertEqual((self.find(), self.slept), ({"found": "false"}, 0))

    def test_the_mac_of_another_app_is_not_waited_for(self):
        self.artifacts = [artifact("archive-begun-" + OTHER, minutes=4)]
        self.assertEqual((self.find(), self.slept), ({"found": "false"}, 0))

    def test_an_archive_that_comes_between_the_two_questions(self):
        """Its run ended in the same second: asked in the other order, both answers would have said no."""
        self.artifacts = [artifact("archive-begun-" + APP, minutes=9)]
        real = self.get

        def get(path):
            answer = real(path)
            if path == "actions/runs/7" and answer["status"] == "in_progress":
                self.runs[7] = ui_run()
                self.artifacts.append(artifact("unsigned-app-" + APP, minutes=0))
            return answer
        self.get = get
        self.assertEqual((self.find()["found"], self.slept), ("true", 0))


class CommandTests(unittest.TestCase):
    def run_main(self, *arguments, **patches):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "out")
            env = {"GITHUB_REPOSITORY": REPO, "GITHUB_OUTPUT": path, "GH_TOKEN": "x"}
            with mock.patch.dict(os.environ, env), mock.patch.object(sys, "argv", ["archive_source.py", *arguments]), \
                    mock.patch.multiple(source, **patches), contextlib.redirect_stdout(io.StringIO()) as said:
                code = source.main()
            text = ""
            if os.path.exists(path):
                with open(path, encoding="utf-8") as f:
                    text = f.read()
        return code, text, said.getvalue()

    def test_never_red(self):
        """GitHub does not answer, git does not know the commit: no archive, and the Mac way builds."""
        def lost(*_):
            raise OSError("GitHub API: 503")
        code, out, said = self.run_main("find", key=lambda: APP, find=lost)
        self.assertEqual((code, out), (0, "found=false\n"))
        self.assertIn("::warning title=Unsigned archive::OSError", said)
        self.assertEqual(self.run_main("find", key=lost)[:2], (0, "found=false\n"))

    def test_the_outputs(self):
        found = {"found": "true", "run": 7, "name": "unsigned-app-x", "commit": MERGE}
        code, out, _ = self.run_main("find", key=lambda: APP, find=lambda *_: found)
        self.assertEqual((code, out), (0, f"found=true\nrun=7\nname=unsigned-app-x\ncommit={MERGE}\n"))
        self.assertEqual(self.run_main(key=lambda: APP)[:2], (2, ""))

    def test_the_key_is_the_gates_fingerprint_and_the_recipe(self):
        tree = source.ui_groups.GitTree("HEAD")
        app, recipe = source.key().split("-")
        self.assertEqual(app, source.ui_groups.app_fingerprint(tree))
        commit = subprocess.run(["git", "rev-parse", "HEAD"], cwd=HERE, capture_output=True, text=True, check=True).stdout.strip()
        self.assertEqual(source.Commits().key(commit), source.key())
        self.assertIsNone(source.Commits().key(""))
        # The scripts that build the archive are no part of the app's fingerprint: each one alone changes the recipe.
        for path in source.RECIPE:
            self.assertIn(path, tree.files())
            other = mock.Mock(files=lambda path=path: {**tree.files(), path: "0" * 40})
            self.assertNotEqual(source.recipe(other), recipe)
        self.assertEqual(source.recipe(mock.Mock(files=lambda: {**tree.files(), "README.md": "0" * 40})), recipe)


if __name__ == "__main__":
    unittest.main()
