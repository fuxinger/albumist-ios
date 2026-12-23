import io
import os
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import timing_report  # noqa: E402

LOG = """\
✔ Test a() passed
TIMING_OVER Pause: 1.2 seconds over 1.0 seconds at AlbumistEngineTests/LoadTests.swift:318
TIMING_OVER Pause: 1.2 seconds over 1.0 seconds at AlbumistEngineTests/LoadTests.swift:318
TIMING_OVER labels later: 11.0 seconds over 10.0 seconds at AlbumistEngineTests/LabelsLaterTests.swift:269
"""


class TimingReportTests(unittest.TestCase):
    def test_counts_each_finding_once_in_order(self):
        self.assertEqual(timing_report.reported([LOG]), [
            "Pause: 1.2 seconds over 1.0 seconds at AlbumistEngineTests/LoadTests.swift:318",
            "labels later: 11.0 seconds over 10.0 seconds at AlbumistEngineTests/LabelsLaterTests.swift:269"])

    def test_warns_and_writes_the_summary_never_fails(self):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "core.log")
            with open(path, "w") as f:
                f.write(LOG)
            out, err = io.StringIO(), io.StringIO()
            with redirect_stdout(out), redirect_stderr(err):
                status = timing_report.main([path, os.path.join(folder, "missing.log")])
        self.assertEqual(status, 0)
        self.assertIn("reported only:** 2", out.getvalue())
        self.assertEqual(err.getvalue().count("::warning title=Time limit exceeded"), 2)

    def test_held_only_when_every_log_is_there_and_no_limit_was_exceeded(self):
        # A190: then the green of a pull request's CI stands for one with hard limits.
        green = "✔ Test a() passed\n"
        for logs, held in (([green, green], "true"), ([green, LOG], "false"), ([LOG, green], "false"), ([green, None], "false"),
                           ([None, None], "false"), ([], "false"), ([green + "x TIMING_OVER\n"], "false")):
            with self.subTest(logs=logs), tempfile.TemporaryDirectory() as folder:
                output, paths = os.path.join(folder, "out"), []
                for number, text in enumerate(logs):
                    paths.append(os.path.join(folder, f"{number}.log"))
                    if text is not None:
                        with open(paths[-1], "w") as f:
                            f.write(text)
                for args, said in ((["--held"] + paths, f"held={held}\n"), (paths, "")):
                    open(output, "w").close()
                    with mock.patch.dict(os.environ, {"GITHUB_OUTPUT": output}), redirect_stdout(io.StringIO()), \
                            redirect_stderr(io.StringIO()):
                        self.assertEqual(timing_report.main(args), 0)
                    with open(output) as f:
                        self.assertEqual(f.read(), said)

    def test_zero_is_said_too(self):
        out = io.StringIO()
        with redirect_stdout(out), redirect_stderr(io.StringIO()):
            timing_report.main([])
        self.assertIn("reported only:** 0", out.getvalue())

    def test_workflows_report_only_on_pull_requests(self):
        root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")
        for name in ("ci.yml", "ui.yml"):
            with open(os.path.join(root, ".github", "workflows", name)) as f:
                text = f.read()
            self.assertIn("ALBUMIST_TIMING: ${{ (!inputs.release && github.event_name == 'pull_request') && 'report' || 'hard' }}",
                          text, name)
            self.assertIn("timing_report.py", text, name)
        with open(os.path.join(root, ".github", "workflows", "ui.yml")) as f:
            ui = f.read()
        # The merge gate holds the limits hard: since A176 (22.12.2026) the core tests on Linux in a full run (until then
        # the same tests on the Mac, core-macos). test_workflows.py HardTimeLimitTests evaluates the setting per run.
        self.assertIn("core-macos:", ui)
        self.assertIn("needs: [plan, build, ui, ui-late, ui-watch, ui-replace, kept, core-macos, core-linux]", ui)
        linux = ui.split("\n  core-linux:", 1)[1].split("\n  core-macos:", 1)[0]
        self.assertIn("&& 'report' || 'hard' }}", linux)
        self.assertIn("python3 .github/scripts/timing_report.py core-linux.log", linux)
        core = ui.split("\n  core-macos:", 1)[1].split("\n  build:", 1)[0]
        self.assertNotIn("swift test", core)
        # A100 1e (Fuchs 2.12.2026, "Nur den Lasttest weglassen"): no load test in the full run; it runs
        # on macOS every night (hard: nightly.yml sets no ALBUMIST_TIMING) and on Linux in every CI run,
        # TestFlight's included (hard there: release).
        self.assertNotIn("LoadTests", core)
        self.assertNotIn("load.log", core)
        with open(os.path.join(root, ".github", "workflows", "nightly.yml")) as f:
            nightly = f.read()
        mac = nightly.split("\n  macos:\n", 1)[1]
        self.assertIn("runs-on: xcode-27", mac.split("\n    steps:", 1)[0])
        self.assertIn('ALBUMIST_LOAD_TEST=1 python3 .github/scripts/swift_test_watch.py --minutes 13 --quiet --log build/load.log -- \\\n'
                      '            swift test --skip-build --no-parallel --filter "LoadTests|JournalLoadTests"', mac)
        with open(os.path.join(root, ".github", "workflows", "ci.yml")) as f:
            ci = f.read()
        linux = ci.split("\n  core-linux:\n", 1)[1].split("\n  ios:\n", 1)[0]
        # Also in TestFlight's run (release), unless the owner's own build found it green before (A189, test_small_gate.py).
        self.assertEqual([line for line in linux.split("\n    steps:", 1)[0].splitlines() if line.startswith("    if:")],
                         ["    if: ${{ !inputs.release || inputs.core }}"])
        self.assertIn("swift test --skip-build --filter LoadTests", linux)
        # Switched on, in a step without a condition of its own: without ALBUMIST_LOAD_TEST=1 LoadTests and
        # JournalLoadTests skip themselves and the step stays green (second review of 1e, K5).
        load = next(s for s in linux.split("\n      - ")[1:] if "--filter LoadTests" in s)
        self.assertIn("ALBUMIST_LOAD_TEST=1 ", load)
        self.assertNotIn("\n        if:", load)
        self.assertNotIn("continue-on-error", load)  # a red load step must stay red (second review of 1e, round 2, K-R2-1)
        for name in ("nightly.yml", "testflight.yml", "ui-stress.yml"):
            with open(os.path.join(root, ".github", "workflows", name)) as f:
                self.assertNotIn("ALBUMIST_TIMING", f.read(), name)


if __name__ == "__main__":
    unittest.main()
