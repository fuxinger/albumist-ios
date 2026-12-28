"""Unit tests for .github/scripts/night_hint.py: a pull request says which UI groups of the night open a screen it changes.

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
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
import night_hint  # noqa: E402
import ui_groups  # noqa: E402

UI = "App/AlbumistUITests/"
GROUPS = {"merge_gate": "small", "groups": [
    {"group": "flow-full", "only": "FlowUITests", "small": True},
    {"group": "flow-other", "skip": "FlowUITests AuditUITests"},
    {"group": "contrast", "only": "AuditUITests"},
]}
FILES = {
    ui_groups.GROUPS_FILE: json.dumps(GROUPS),
    UI + "FlowUITests.swift": 'final class FlowUITests: XCTestCase {\n func test1() { tap("result.receipt"); World.leave() } }',
    UI + "WorldUITests.swift": 'final class WorldUITests: XCTestCase {\n func test2() { globe() }\n func shot() {} }',
    # No test of its own: a further file of the class, and flow-full names `shot` and `globe` nowhere.
    UI + "WorldUITests+Globe.swift": 'extension WorldUITests {\n func globe() { tap("world.sheet.page") } }',
    UI + "AuditUITests.swift": 'final class AuditUITests: XCTestCase {\n func test6() { tap("world.sheet.title"); World.leave() } }',
    UI + "Screens.swift": 'enum World { static func leave() { tap("world.close"); facts(hasPrefix("startPage.")) } }',
}


def diff(*lines):
    return "\n".join(["--- a/App/Albumist/EarthSheet.swift", "+++ b/App/Albumist/EarthSheet.swift", "@@ -1,9 +1,9 @@", *lines])


class IdentifierTests(unittest.TestCase):
    def test_what_is_changed_and_what_stands_beside_it(self):
        found = night_hint.changed_identifiers(diff(
            '-            .accessibilityIdentifier("receipt.undo")', '+            .accessibilityIdentifier("result.undo")',
            '             .accessibilityIdentifier("startPage.all.\\(area)")'))
        self.assertEqual(found, {"receipt.undo", "result.undo", "startPage.all."})

    def test_symbols_files_and_words_are_none(self):
        found = night_hint.changed_identifiers(diff(
            '+ Label("Teilen", systemImage: "square.and.arrow.up")', '+ Image(systemName: isOpen ? "chevron.down" : "chevron.right")',
            '+ load("kyoto.jpg")', '+ log("com.apple.photos")', '+ Text("Fertig. Alles da.")'))
        self.assertEqual(found, set())

    def test_a_beginning_counts_but_not_a_whole_screen(self):
        self.assertTrue(night_hint.same("suggestion.card.create", "suggestion.card."))
        self.assertTrue(night_hint.same("startPage.all.", "startPage.all.trips"))
        self.assertFalse(night_hint.same("startPage.hero", "startPage."))
        self.assertFalse(night_hint.same("startPage.hero", "startPage.hero.play"))


class TouchedTests(unittest.TestCase):
    def touched(self, *names, files=FILES):
        return night_hint.touched(ui_groups.DictTree(files), set(names))

    def test_the_groups_of_the_night_that_open_the_screen(self):
        self.assertEqual(self.touched("world.sheet.page", "world.sheet.title"), {
            "flow-other": {"world.sheet.page": ["WorldUITests+Globe.swift"]},
            "contrast": {"world.sheet.title": ["AuditUITests.swift"]}})

    def test_none_for_what_the_pull_request_tests_itself(self):
        self.assertEqual(self.touched("result.receipt", "world.close"), {})

    def test_none_for_what_no_test_uses_and_without_a_change(self):
        self.assertEqual(self.touched("world.compass"), {})
        self.assertEqual(self.touched(), {})

    def test_none_while_the_full_gate_holds(self):
        full = dict(FILES, **{ui_groups.GROUPS_FILE: json.dumps(dict(GROUPS, merge_gate="full"))})
        self.assertEqual(self.touched("world.sheet.page", files=full), {})


class ReportTests(unittest.TestCase):
    def test_the_lines_and_the_summary(self):
        lines = []
        text = night_hint.report({"contrast": {f"world.a{chr(97 + n)}": ["A.swift", "B.swift"] for n in range(10)}}, lines.append)
        self.assertIn("NIGHT_HINT contrast: world.aa, world.ab", lines[0])
        self.assertIn("and 2 more (used in A.swift, B.swift)", lines[0])
        self.assertTrue(lines[1].startswith("::notice "))
        self.assertIn("- `contrast`: world.aa", text)

    def test_no_hint_says_so_and_adds_no_summary(self):
        lines = []
        self.assertEqual(night_hint.report({}, lines.append), "")
        self.assertEqual(len(lines), 1)
        self.assertNotIn("::notice", lines[0])


class MainTests(unittest.TestCase):
    """On a small git repository, as ci.yml runs it; never red."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = tmp.name
        self.git("init", "-q", "-b", "main")
        self.git("config", "user.email", "t@example.com")
        self.git("config", "user.name", "t")
        for path, text in FILES.items():
            self.write(path, text)
        self.write("App/Albumist/EarthSheet.swift", 'Text("Ganze Reise")\n.accessibilityIdentifier("world.sheet.page")\n')
        self.base = self.commit()

    def git(self, *args):
        return subprocess.run(["git", *args], cwd=self.root, check=True, capture_output=True, text=True).stdout.strip()

    def write(self, path, text):
        full = os.path.join(self.root, path)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, "w", encoding="utf-8") as f:
            f.write(text)

    def commit(self):
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "c")
        return self.git("rev-parse", "HEAD")

    def run_main(self, base):
        out, summary, before = io.StringIO(), os.path.join(self.root, "summary.md"), os.getcwd()
        os.chdir(self.root)
        try:
            with mock.patch.dict(os.environ, {"GITHUB_STEP_SUMMARY": summary, "GITHUB_EVENT_NAME": "workflow_dispatch"}), \
                    mock.patch.object(night_hint, "GitTree", lambda commit: ui_groups.GitTree(commit, self.root)), \
                    contextlib.redirect_stdout(out):
                status = night_hint.main(["--base", base])
        finally:
            os.chdir(before)
        if not os.path.exists(summary):
            return status, out.getvalue(), ""
        with open(summary, encoding="utf-8") as f:
            return status, out.getvalue(), f.read()

    def test_a_changed_word_names_the_group_that_taps_its_button(self):
        self.write("App/Albumist/EarthSheet.swift", 'Text("Zur Reise")\n.accessibilityIdentifier("world.sheet.page")\n')
        self.commit()
        status, out, summary = self.run_main(self.base)
        self.assertEqual(status, 0)
        self.assertIn("NIGHT_HINT flow-other: world.sheet.page (used in WorldUITests+Globe.swift)", out)
        self.assertIn("`flow-other`", summary)

    def test_a_change_of_a_rule_or_no_change_says_nothing_more(self):
        self.write("Sources/AlbumistCore/TravelHero.swift", 'let a = "world.sheet.page"')
        self.commit()
        status, out, summary = self.run_main(self.base)
        self.assertEqual((status, summary), (0, ""))
        self.assertIn("NIGHT_HINT no UI group", out)

    def test_an_unknown_commit_or_an_unreadable_groups_file_is_no_red(self):
        self.assertEqual(self.run_main("0" * 39 + "1")[0], 0)
        self.write("App/Albumist/EarthSheet.swift", '.accessibilityIdentifier("world.trip")\n')
        self.write(ui_groups.GROUPS_FILE, "{")
        self.commit()
        status, out, _ = self.run_main(self.base)
        self.assertEqual(status, 0)
        self.assertIn("NIGHT_HINT not worked out", out)

    def test_by_hand_there_is_no_change(self):
        status, out, _ = self.run_main("auto")
        self.assertEqual(status, 0)
        self.assertIn("no change to look at", out)


if __name__ == "__main__":
    unittest.main()
