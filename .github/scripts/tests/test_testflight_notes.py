"""Unit tests for the text of .github/scripts/testflight_notes.py (no App Store Connect call).

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import os
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import testflight_notes  # noqa: E402

SHA = "902f10142f3d6abce01921d006ef42dd2250ed70"


class RenderTests(unittest.TestCase):
    def notes(self, body):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        path = os.path.join(folder.name, "notes.md")
        with open(path, "w", encoding="utf-8") as f:
            f.write(f"# Kopf\n\nNicht für Tester.\n\n<!-- testflight:start -->\n{body}\n<!-- testflight:end -->\n\nAlt.\n")
        return path

    def test_only_the_marked_part_as_plain_text_with_build_and_commit(self):
        text = testflight_notes.render(self.notes("## Neu\n\n- **Pause** geht [hier](https://x.example)"), 41, SHA)
        self.assertEqual(text, "Neu\n\n• Pause geht hier (https://x.example)\n\nBuild 41 · 902f101")

    def test_a_long_text_keeps_the_limit_and_the_build_line(self):
        text = testflight_notes.render(self.notes("Danke fürs Testen!\n\n" + "- Punkt\n" * 900), 42, SHA)
        self.assertTrue(text.startswith("Danke fürs Testen!"))
        self.assertTrue(text.endswith("…\n\nBuild 42 · 902f101"))
        self.assertLessEqual(len(text), testflight_notes.LIMIT)

    def test_a_fast_gate_build_says_it_is_internal_only(self):
        # Fast gate (26.11.2026): only for the owner, never for external testers or the App Store.
        text = testflight_notes.render(self.notes("Hallo"), 45, SHA, "fast")
        self.assertEqual(text, "Hallo\n\nBuild 45 · 902f101\n" + testflight_notes.FAST_GATE)
        self.assertIn("nur intern", text)

    def test_a_small_gate_build_says_it_is_only_for_the_owner(self):
        # The daily build (testflight.yml, gate small; decision 10 of 18.11.2026) is for the
        # owner's own iPhone; testers get builds of the big gate, whose text has no such line.
        text = testflight_notes.render(self.notes("Hallo"), 43, SHA, "small")
        self.assertEqual(text, "Hallo\n\nBuild 43 · 902f101\n" + testflight_notes.SMALL_GATE)
        self.assertNotIn("Tor", testflight_notes.render(self.notes("Hallo"), 43, SHA, "big"))
        long = testflight_notes.render(self.notes("- Punkt\n" * 900), 44, SHA, "small")
        self.assertTrue(long.endswith("…\n\nBuild 44 · 902f101\n" + testflight_notes.SMALL_GATE))
        self.assertLessEqual(len(long), testflight_notes.LIMIT)
        script = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "testflight_notes.py")
        run = subprocess.run([sys.executable, script, "text", "--notes", self.notes("Hallo"), "--build", "43",
                              "--sha", SHA, "--gate", "small"], capture_output=True, text=True)
        self.assertEqual(run.stdout.strip().splitlines()[-1], testflight_notes.SMALL_GATE)

    def test_there_is_no_forced_mode(self):
        # The emergency "force" (upload without tests) was removed (the owner's decision 17.11.,
        # G5-02/G6-02); so was the warning text for such a build.
        script = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "testflight_notes.py")
        run = subprocess.run([sys.executable, script, "text", "--notes", self.notes("Hallo"), "--build", "1",
                              "--sha", SHA, "--forced"], capture_output=True, text=True)
        self.assertEqual(run.returncode, 2)
        self.assertIn("unrecognized arguments: --forced", run.stderr)


class RealNotesTests(unittest.TestCase):
    """The notes the next build takes, docs/TESTFLIGHT_NOTES.md, fit whole for every gate: within about 3,900
    characters, as the file's head says, so nothing is cut (Karte 2.12.2026: with the trip film's line, the daily
    build's text came to 4,000 and lost its end, how to share the diagnostics)."""

    def test_the_real_notes_fit_whole_for_every_gate(self):
        root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")
        path = os.path.join(root, "docs", "TESTFLIGHT_NOTES.md")
        for gate in ("big", "small", "fast"):
            text = testflight_notes.render(path, 99999, SHA, gate)
            original = testflight_notes.LIMIT
            testflight_notes.LIMIT = 10**6
            try:
                whole = testflight_notes.render(path, 99999, SHA, gate)
            finally:
                testflight_notes.LIMIT = original
            self.assertEqual(text, whole, f"{gate}: the text was cut")
            self.assertLessEqual(len(text), 3900, f"{gate}: {len(text)} characters")


if __name__ == "__main__":
    unittest.main()
