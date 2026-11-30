"""screen_pass.py against the real output of the German pass of two Mac runs (A71, BEFUNDE Z26):
every new check line is tested on Linux against saved Mac output, the green and the red case.
The fixtures are excerpts: the lines the step printed to the job log (jobs 141946701130 and
141763536653), without the time stamps, the PREVIEW_JPEG lines, 8 "[IPC] Passing along Model
Catalog error" lines (red) and the step's own "SCREEN_PASS de" line (green); none of those match a
rule. The pass that ran nothing and the missing file are written by hand.

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import screen_pass  # noqa: E402

FIXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "screen_pass")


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


if __name__ == "__main__":
    unittest.main()
