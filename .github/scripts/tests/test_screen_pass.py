"""screen_pass.py against the real output of the German pass of two Mac runs (A71, BEFUNDE Z26):
every new check line is tested on Linux against saved Mac output, the green and the red case.
The fixtures are excerpts: the lines the step printed to the job log (jobs 141946701130 and
141763536653), without the time stamps, the PREVIEW_JPEG lines, 8 "[IPC] Passing along Model
Catalog error" lines (red) and the step's own "SCREEN_PASS de" line (green); none of those match a
rule. The pass that ran nothing and the missing file are written by hand.

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import os
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import screen_pass  # noqa: E402

FIXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "screen_pass")
WORKFLOWS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "workflows")


def fixture(name):
    with open(os.path.join(FIXTURES, name), encoding="utf-8") as f:
        return f.read()


class ScreenPassTests(unittest.TestCase):
    def test_the_green_pass_of_run_46443587120_is_green(self):
        # The inline grep counted 0 cases here and failed the job; all 95 screens were drawn.
        self.assertEqual(screen_pass.counts(fixture("green-run-46443587120.txt")), (1, 95, 1))
        status, out = screen_pass.verdict(fixture("green-run-46443587120.txt"), 0)
        self.assertEqual(status, 0)
        self.assertEqual(out, ["SCREEN_PASS de: language lines 1, screens 95, test case lines 1"])

    def test_the_red_pass_of_run_46393720937_stays_red(self):
        text = fixture("red-run-46393720937.txt")
        # Its failed test and the run line: two case lines, and xcodebuild said 65.
        self.assertEqual(screen_pass.counts(text), (1, 95, 2))
        self.assertEqual(screen_pass.verdict(text, 65)[0], 65)

    def test_a_pass_that_ran_nothing_is_red(self):
        nothing = "** TEST EXECUTE SUCCEEDED **\n✔ Test run with 0 tests in 0 suites passed after 0.001 seconds.\n"
        status, out = screen_pass.verdict(nothing, 0)
        self.assertEqual(status, 1)
        self.assertIn("the German pass ran no screen (language 0, screens 0, cases 0)", out[1])
        # Screens without the language line (the run came up in English) are red too.
        no_language = "\n".join(line for line in fixture("green-run-46443587120.txt").splitlines()
                                if not line.startswith("SCREEN_LANGUAGE"))
        self.assertEqual(screen_pass.verdict(no_language, 0)[0], 1)

    def test_swift_testing_lines_of_one_test_count_as_cases(self):
        # Real lines of job 141946701130 (run 46443587120), time stamps left out; the red one starts
        # with a zero-width space, as Swift Testing writes it.
        self.assertEqual(screen_pass.counts("✔ Test aWrittenLineIsReadBack() passed after 0.004 seconds.")[2], 1)
        self.assertEqual(screen_pass.counts("\u200b✘ Test mainScreens(_:) with 5 test cases failed after 346.348 seconds "
                                            "with 3 issues.")[2], 1)
        self.assertEqual(screen_pass.counts("✔ Test run with 103 tests in 12 suites passed after 25.381 seconds.")[2], 1)
        # An issue line is no case line (red fixture, line 42).
        self.assertEqual(screen_pass.counts("✘ Test mainScreens(_:) recorded an issue with 1 argument")[2], 0)

    def test_missing_output_is_red(self):
        self.assertEqual(screen_pass.main(["/nonexistent/screen-images-de.txt", "--status", "0"]), 1)


class EnglishStepTests(unittest.TestCase):
    """Z45 (2.12.2026): the English app test step of core-macos (ci.yml, ui.yml) prints the SCREEN_ lines of the picture
    tests after its big grep, on a budget of their own; before, a red picture test showed only "recorded an issue ...
    ScreenImageTests.swift:123" (PR #68, run 46729447483). Its grep lines run here against the same real outputs as
    above, as the step's build log; the step's exit status stays xcodebuild's."""

    def step(self, workflow):
        with open(os.path.join(WORKFLOWS, workflow), encoding="utf-8") as f:
            text = f.read()
        start = text.index("TEST_RUNNER_ALBUMIST_SCREEN_LANGUAGE=en xcodebuild test")
        block = text[text.rindex("run: |", 0, start):text.index("exit $status", start) + len("exit $status")]
        return [line.strip() for line in block.splitlines()]

    def run_greps(self, workflow, log, status):
        greps = [line for line in self.step(workflow) if line.startswith("grep -E ")]
        with tempfile.TemporaryDirectory() as folder:
            os.mkdir(os.path.join(folder, "App"))
            if log is not None:
                with open(os.path.join(folder, "build-log.txt"), "w", encoding="utf-8") as f:
                    f.write(log)
            # As GitHub runs the step after xcodebuild: errexit off, the status kept, the greps, its exit.
            script = "\n".join(["set +e", f"status={status}", *greps, "exit $status"])
            return subprocess.run(["bash", "-eo", "pipefail", "-c", script], cwd=os.path.join(folder, "App"),
                                   capture_output=True, text=True, timeout=60)

    def test_the_screen_lines_come_after_the_saved_status(self):
        for workflow in ("ci.yml", "ui.yml"):
            with self.subTest(workflow=workflow):
                lines = self.step(workflow)
                status = lines.index("status=$?")
                self.assertLess(lines.index("set +e"), status)
                screen = [i for i, line in enumerate(lines) if line.startswith('grep -E "SCREEN_"')]
                self.assertEqual(len(screen), 1)
                self.assertTrue(status < screen[0] < lines.index("exit $status"))

    def test_the_real_red_finding_shows_and_the_status_stays(self):
        for workflow in ("ci.yml", "ui.yml"):
            for name, status in (("green-run-46443587120.txt", 0), ("red-run-46393720937.txt", 65)):
                with self.subTest(workflow=workflow, fixture=name):
                    log = fixture(name)
                    done = self.run_greps(workflow, log, status)
                    self.assertEqual(done.returncode, status)
                    screen = [line for line in log.splitlines() if "SCREEN_" in line]
                    printed = done.stdout.splitlines()
                    self.assertEqual(printed[-len(screen):], screen)
        # The red pass's finding: before only its "recorded an issue" line showed, now the text that is cut and where.
        printed = self.run_greps("ci.yml", fixture("red-run-46393720937.txt"), 65).stdout
        self.assertIn("SCREEN_FAIL receipt de-light-375 | text cut on one line 'Das hat Albumist geändert'", printed)

    def test_no_build_log_keeps_the_status(self):
        # xcodebuild wrote nothing (cancelled before it began): the greps fail, the step ends as xcodebuild did.
        for status in (0, 65):
            with self.subTest(status=status):
                done = self.run_greps("ui.yml", None, status)
                self.assertEqual((done.returncode, done.stdout), (status, ""))
