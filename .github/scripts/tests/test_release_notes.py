"""The notes file handed to gh release create, including its final newline."""
import contextlib
import io
import os
from pathlib import Path
import subprocess
import sys
import unittest
from unittest.mock import mock_open, patch

SCRIPTS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SCRIPTS))
import release_notes  # noqa: E402

ENV = dict(GITHUB_REPOSITORY="example/app", GITHUB_SHA="a" * 40, GITHUB_SERVER_URL="https://github.com")
LINK = f"https://github.com/example/app/blob/{'a' * 40}/docs/CHANGELOG.md"


class ReleaseNotesTests(unittest.TestCase):
    def test_release_file_fits(self):
        def run(*args):
            return subprocess.check_output([sys.executable, str(SCRIPTS / "release_notes.py"), *args],
                                           cwd=SCRIPTS.parents[1], env={**os.environ, **ENV}, text=True)

        body = run("notes", run("version").strip())
        self.assertLessEqual(len(body), 125000)
        if "Auszug" in body.splitlines()[0]:
            self.assertIn(LINK, body)

    def notes(self, body):
        source = f"## 1.0.0\n{body}\n## 0.9.0\n### Alt\n- Ältere Version\n"
        with patch("builtins.open", mock_open(read_data=source)), patch.dict(os.environ, ENV), contextlib.redirect_stdout(io.StringIO()) as out:
            release_notes.notes("1.0.0")
        return out.getvalue()

    def test_limit_includes_footer_and_newline(self):
        footer = "\n\nVollständige Liste: docs/CHANGELOG.md\n"
        body = "ß" * (125000 - len(footer) - len("## Neu\n- "))
        self.assertEqual(self.notes("### Neu\n- " + body), "## Neu\n- " + body + footer)
        long = self.notes("### Neu\n- " + body + "x")
        self.assertLessEqual(len(long), 125000)
        self.assertIn(LINK, long)
        self.assertNotIn("ß", long)

    def test_excerpt_keeps_whole_entries(self):
        first = "- Neu\n  mit Fortsetzung"
        body = self.notes(f"### Hinzugefügt\n{first}\n- " + "x" * 125000 + "\n### Korrigiert\n- Repariert")
        self.assertLessEqual(len(body), 125000)
        self.assertIn(first, body)
        self.assertIn("- Repariert", body)
        self.assertNotIn("Ältere Version", body)
        self.assertIn(LINK, body)

    def test_excerpt_has_every_entry_that_fits_but_the_owners_own(self):
        own = "- 30.12. Nur in Fuchs' eigenen Builds: ein Versuch\n  auf zwei Zeilen"
        few = "\n".join(f"- Punkt {n}" for n in range(9))
        body = self.notes(f"### Hinzugefügt\n{own}\n{few}\n- " + "x" * 125000 + f"\n### Nur dort\n{own}\n### Korrigiert\n- Repariert")
        self.assertIn(f"\n\n## Hinzugefügt\n{few}\n\n## Korrigiert\n- Repariert\n", body)
        for left_out in ("Fuchs", "zwei Zeilen", "Nur dort"):
            self.assertNotIn(left_out, body)
