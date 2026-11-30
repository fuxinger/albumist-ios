"""The review notes name the app's buttons and titles exactly as the app shows them.

Senior review 29.11.2026, S-05/S-07: the notes for App Review named controls the app no longer
had ("Alben jetzt anlegen" for "Jetzt anlegen"); a reviewer who cannot find a button rejects the
build (2.1). Every quoted name in docs/launch/APP_REVIEW_NOTES.md ("…" English, „…“ German) is a
key or a value of Localizable.xcstrings; "…" stands for a number. Names of Apple's own screens
and of App Store Connect are listed below.
"""
import json
import pathlib
import re
import unittest

REPO = pathlib.Path(__file__).resolve().parents[3]
NOTES = REPO / "docs/launch/APP_REVIEW_NOTES.md"
CATALOG = REPO / "App/Albumist/Resources/Localizable.xcstrings"
NOT_THE_APPS = {"Zuletzt gelöscht", "Recently Deleted", "Alle Fotos erlauben", "App-Prüfung → Notizen"}


def catalog_texts():
    texts = set()

    def walk(node):
        if isinstance(node, dict):
            for key, value in node.items():
                if key == "value" and isinstance(value, str):
                    texts.add(value)
                else:
                    walk(value)

    for key, entry in json.loads(CATALOG.read_text(encoding="utf-8"))["strings"].items():
        texts.add(key)
        walk(entry)
    return texts


def pattern(name):
    """A quoted name as a pattern: "…" for a number placeholder, any whitespace for a line break."""
    parts = [re.escape(part) for part in re.split(r"\s*…\s*", " ".join(name.split()))]
    return re.compile(r"^" + r"\s*%(?:lld|d|@)\s*".join(parts) + r"$" if len(parts) > 1 else r"^" + parts[0] + r"$")


def quoted_names(text):
    return {" ".join(q.split()) for q in re.findall(r"„([^“]{1,60})“|\"([^\"]{1,60})\"|“([^”]{1,60})”", text) for q in q if q}


class ReviewNotesNamesTests(unittest.TestCase):
    def test_every_name_in_the_review_notes_is_in_the_app(self):
        texts = catalog_texts()
        names = quoted_names(NOTES.read_text(encoding="utf-8"))
        self.assertGreater(len(names), 20)
        missing = [name for name in sorted(names - NOT_THE_APPS) if not any(pattern(name).match(t) for t in texts)]
        self.assertEqual(missing, [])

    def test_a_number_and_a_line_break_are_read_as_such(self):
        self.assertTrue(pattern("Create … Albums for Free").match("Create %lld Albums for Free"))
        self.assertTrue(pattern("Mit Beispielfotos\n   ausprobieren").match("Mit Beispielfotos ausprobieren"))
        self.assertFalse(pattern("Alben jetzt anlegen").match("Jetzt anlegen"))


if __name__ == "__main__":
    unittest.main()
