"""archive_early.py (Z807, 30.12.2026): a build that can never be uploaded stops in its first job, before any Mac and any test. The case it
was made for is run 52744275565: a green test run of nearly two hours for an app whose archive no Mac had built.
Run: python3 -m unittest discover -s .github/scripts/tests -p test_archive_early.py"""
import contextlib
import io
import os
import sys
import unittest
from unittest import mock

import yaml

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
sys.path.insert(0, HERE)
import archive_early as early  # noqa: E402
import archive_source as source  # noqa: E402
import earlier_attempts  # noqa: E402
import test_archive_source as before  # noqa: E402
import test_workflows as tw  # noqa: E402
from test_archive_source import APP, OTHER, artifact, ui_run  # noqa: E402

WIDGET = "targets:\n  Albumist:\n    type: application\n  AlbumistWidget:\n    type: app-extension\n  AlbumistTests:\n    type: bundle.unit-test\n"
PLAIN = WIDGET.replace("  AlbumistWidget:\n    type: app-extension\n", "")


class EarlyTests(before.Case):
    def why(self, project=WIDGET, linux=True):
        with contextlib.redirect_stdout(io.StringIO()) as out:
            why = early.why_not(project, linux, lambda: APP, self.get, self.commits, before.REPO, self.sleep,
                                lambda: before.NOW + early.dt.timedelta(seconds=self.slept))
        self.said = out.getvalue()
        return why

    def test_an_archive_of_this_app(self):
        self.artifacts = [artifact(source.ARCHIVE + APP)]
        self.assertIsNone(self.why())
        self.assertIn("run 7 built it", self.said)
        self.assertEqual(self.slept, 0)

    def test_a_mac_that_builds_it_now(self):
        self.artifacts, self.runs = [artifact(source.BEGUN + APP, minutes=3)], {7: ui_run(status="in_progress")}
        self.assertIsNone(self.why())
        self.assertIn("a Mac of run 7 builds it now", self.said)
        self.assertEqual(self.slept, 0)

    def test_none_stops_the_build(self):
        """What run 52744275565 met: the archives there are belong to other apps, or to no pull request here."""
        for there, run in (([], ui_run()), ([artifact(source.ARCHIVE + OTHER)], ui_run()),
                           ([artifact(source.ARCHIVE + APP, expired=True)], ui_run()),
                           ([artifact(source.ARCHIVE + APP)], ui_run(event="workflow_dispatch")),
                           ([artifact(source.BEGUN + APP)], ui_run())):  # its run has ended without bringing it
            with self.subTest(there=there, run=run["event"]):
                self.artifacts, self.runs, self.slept = there, {7: run}, 0
                why = self.why()
                self.assertIn("AlbumistWidget", why)
                self.assertIn(f"no Mac has built the archive of exactly this app (key {APP[:12]})", why)
                self.assertEqual(self.slept, (early.ASKED - 1) * early.PAUSE)

    def test_one_that_github_names_a_little_late(self):
        self.artifacts = [artifact(source.ARCHIVE + APP, minutes=-1)]
        self.assertIsNone(self.why())
        self.assertGreater(self.slept, 0)

    def test_the_mac_way_takes_no_extension(self):
        self.artifacts = [artifact(source.ARCHIVE + APP)]
        self.assertIn("is to take the Mac way", self.why(linux=False))
        self.assertEqual(self.asked, [])

    def test_without_an_extension_a_mac_can_build_it(self):
        for linux in (True, False):
            self.assertIsNone(self.why(PLAIN, linux))
        self.assertEqual(self.asked, [])

    def test_the_apps_own_project_is_read(self):
        """Today the app holds the widget; without it this step says nothing any more, and that is right."""
        project = early.ui_groups.GitTree("HEAD").read("App/project.yml")
        self.assertEqual(early.app_right.extensions(project), ["AlbumistWidget"] if "AlbumistWidget:" in project else [])


class CommandTests(unittest.TestCase):
    def run_main(self, why, linux="true"):
        with mock.patch.dict(os.environ, {"GITHUB_REPOSITORY": before.REPO, "GH_TOKEN": "x", "LINUX": linux}), \
                mock.patch.object(early, "why_not", **why) as asked, contextlib.redirect_stdout(io.StringIO()) as said:
            code = early.main()
        return code, said.getvalue(), asked

    def test_red_with_the_reason(self):
        code, said, asked = self.run_main(dict(return_value="Because."))
        self.assertEqual((code, said), (1, "::error title=Archive for the upload::Because.\n"))
        self.assertIs(asked.call_args[0][1], True)
        self.assertIs(self.run_main(dict(return_value=None), linux="false")[2].call_args[0][1], False)

    def test_green(self):
        self.assertEqual(self.run_main(dict(return_value=None))[:2], (0, ""))

    def test_no_answer_lets_the_run_go_on(self):
        code, said, _ = self.run_main(dict(side_effect=OSError("GitHub API: 503")))
        self.assertEqual(code, 0)
        self.assertIn("::warning title=Archive for the upload::not looked for early (OSError: GitHub API: 503)", said)


class WorkflowTests(unittest.TestCase):
    NAME = "Upload archive there or on its way"

    def test_the_step(self):
        jobs = yaml.safe_load(tw.read(os.path.join(tw.ROOT, ".github", "workflows", "testflight.yml")))["jobs"]
        names = [step.get("name") for step in jobs["check"]["steps"]]
        at = names.index(self.NAME)
        self.assertGreater(at, names.index("Choose the gate"))
        self.assertLess(at, names.index("Core tests of this app before"))
        self.assertEqual(jobs["check"]["steps"][at], {
            "name": self.NAME, "if": "${{ steps.gate.outputs.gate != 'big' }}", "run": "python3 .github/scripts/archive_early.py",
            "env": {"GH_TOKEN": "${{ github.token }}", "LINUX": "${{ inputs.way != 'mac' && vars.LINUX_UPLOAD != 'off' }}"}})
        # The same three conditions as the job that uploads from Linux: gate, way and variable.
        self.assertIn("needs.check.outputs.gate != 'big' && inputs.way != 'mac' && vars.LINUX_UPLOAD != 'off'", jobs["release-linux"]["if"])
        # Nothing was tested before it, so "Re-run failed jobs" may upload once the archive is there.
        self.assertTrue(earlier_attempts.is_machinery(self.NAME))

    def test_no_script_of_the_ui_runs_reads_it(self):
        """Else every change to the upload would order the UI groups' Macs again (ui_groups.harness_files)."""
        harness = early.ui_groups.harness_files(early.ui_groups.GitTree("HEAD"))
        self.assertIn(".github/scripts/archive_source.py", harness)
        self.assertNotIn(".github/scripts/archive_early.py", harness)


if __name__ == "__main__":
    unittest.main()
