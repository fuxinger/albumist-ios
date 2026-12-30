"""Unit tests for .github/scripts/check_strings.py: the keys the app's unit tests look up stay in
the catalog (second review of P3-09: three Mac tests still built their expected text from the
removed keys "von %lld Fotos", "%lld Orte" and "%lld Fotos von zu Hause").

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import contextlib
import io
import json
import os
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import check_strings  # noqa: E402

REPO = os.path.abspath(os.path.join(HERE, "..", "..", ".."))

CATALOG = {"strings": {
    "von %lld %@ Fotos": {},
    "%lld %@ Orte": {},
    "Gleich fertig": {},
    "Abbrechen": {},
}}


def found(test_source):
    with tempfile.TemporaryDirectory() as root:
        os.makedirs(f"{root}/App/AlbumistTests")
        with open(f"{root}/App/AlbumistTests/SomeTests.swift", "w") as f:
            f.write(test_source)
        return check_strings.missing_in_tests(root, set(CATALOG["strings"]))


class TestKeysTests(unittest.TestCase):
    def test_a_removed_key_is_found_with_its_line(self):
        src = 'import Testing\n#expect(x == String(localized: "von \\(1) Fotos"))\n'
        self.assertEqual(found(src), [("App/AlbumistTests/SomeTests.swift:2", "von # Fotos")])

    def test_the_count_pair_finds_its_key(self):
        src = ('#expect(x == String(localized: "von \\(1) \\(1.formatted()) Fotos"))\n'
               '#expect(y == String(localized: "\\(38) \\(38.formatted()) Orte"))\n')
        self.assertEqual(found(src), [])

    def test_a_text_and_a_lookup_by_key_are_checked(self):
        src = ('let a = Text("Gleich fertig")\nlet b = Text("Bald fertig")\n'
               'bundle.localizedString(forKey: "Abbrechen", value: nil, table: nil)\n'
               'bundle.localizedString(forKey: "Abbruch", value: nil, table: nil)\n')
        self.assertEqual(found(src), [("App/AlbumistTests/SomeTests.swift:2", "Bald fertig"),
                                      ("App/AlbumistTests/SomeTests.swift:4", "Abbruch")])

    def test_test_data_and_defaults_keys_are_not_texts(self):
        src = ('let page = recognizedText("Rechnung Nr. 4711")\n'
               'defaults.data(forKey: "purchases.ledger")\n'
               'let n = String(localized: "\\(count)")\n')
        self.assertEqual(found(src), [])


def found_in_app(app_source):
    with tempfile.TemporaryDirectory() as root:
        os.makedirs(f"{root}/App/Albumist")
        with open(f"{root}/App/Albumist/SomeView.swift", "w") as f:
            f.write(app_source)
        return check_strings.missing_in_app(root, {check_strings.norm(k) for k in CATALOG["strings"]})


class MultiLineLiteralTests(unittest.TestCase):
    """A text too long for one line of code (SwiftLint's line_length) is a multi-line literal whose
    lines end in a backslash: it is the same key, and it is checked like any other."""

    def test_a_continued_literal_is_the_key_of_its_joined_lines(self):
        src = ('let a = Text("""\n'
               '    Gleich \\\n'
               '    fertig\n'
               '    """)\n'
               'let b = String(localized: """\n'
               '        von \\(n) \\(n.formatted()) \\\n'
               '        Fotos\n'
               '        """)\n')
        self.assertEqual(found_in_app(src), {})

    def test_a_continued_literal_missing_from_the_catalog_is_found(self):
        src = 'let a = Text("""\n    Bald \\\n    fertig, \"wirklich\"\n    """)\n'
        self.assertEqual(found_in_app(src), {'Bald fertig, "wirklich"': "SomeView.swift"})

    def test_a_line_break_in_a_literal_stays_in_its_key(self):
        src = 'let a = Text("""\n    Gleich\n    fertig\n    """)\n'
        self.assertEqual(found_in_app(src), {"Gleich\\nfertig": "SomeView.swift"})

    def test_the_lines_after_a_literal_keep_their_numbers(self):
        src = ('#expect(a == String(localized: """\n'
               '    Gleich \\\n'
               '    fertig\n'
               '    """))\n'
               '#expect(b == String(localized: "Bald fertig"))\n')
        self.assertEqual(found(src), [("App/AlbumistTests/SomeTests.swift:5", "Bald fertig")])


class KindOfAnInterpolationTests(unittest.TestCase):
    """"9 von 195" stood in the English passport (Mac run 51079186577): the catalog had "%@ von %@", the source looked up
    "%lld von %lld". Through `main`, as the step "App rules and strings" runs it: its words and its exit code."""

    KEYS = ["%@ von %@", "Seite %lld von %lld: %@", "%lld Reisen", "%lld %@ Fotos", "%@ und %@", "%@ %%"]

    def run_on(self, app="", tests=""):
        with tempfile.TemporaryDirectory() as root:
            for folder, source in (("Albumist", app), ("AlbumistTests", tests)):
                os.makedirs(f"{root}/App/{folder}")
                with open(f"{root}/App/{folder}/Some.swift", "w") as f:
                    f.write(source)
            os.makedirs(os.path.dirname(f"{root}/{check_strings.CATALOG}"))
            english = {"localizations": {"en": {"stringUnit": {"state": "translated", "value": "x"}}}}
            with open(f"{root}/{check_strings.CATALOG}", "w") as f:
                json.dump({"strings": {key: english for key in self.KEYS}}, f)
            os.makedirs(f"{root}/.github")
            with open(f"{root}/{check_strings.LONG_NOTES}", "w") as f:
                json.dump({"limit": 100, "exceptions": []}, f)
            said = io.StringIO()
            with contextlib.redirect_stdout(said):
                code = check_strings.main(root)
        return code, [line for line in said.getvalue().splitlines() if line.startswith("WRONG_KIND")]

    def test_the_wrong_kind_is_red_with_its_line_and_both_keys(self):
        code, said = self.run_on('\n\nText("\\(shown.stateCount) von \\(codes.count)")\n')
        self.assertEqual(code, 1)
        self.assertEqual(len(said), 1)
        self.assertIn("App/Albumist/Some.swift:3 | looks up „%lld von %lld“, the catalog has „%@ von %@“", said[0])

    def test_what_was_wrong_in_the_passport_is_red(self):
        for source in ('String(localized: "\\(shown.continents.count) von \\(7)")',
                       # Two numbers whose kind only their declaration shows, in another file (PassportPager, a392af5).
                       'Text("\\(position) von \\(last)")',
                       'String(localized: "\\(x.formatted()) von \\(last)")',
                       # Text where the catalog counts.
                       'Text("\\(trips.count.formatted()) Reisen")',
                       # One expression, two kinds: the count was formatted already.
                       'Text("\\(shown) \\(shown) Fotos")',
                       'Text("\\(photos.count) %")'):
            self.assertEqual((self.run_on(source)[0], len(self.run_on(tests=source)[1])), (1, 1), source)

    def test_the_right_kinds_and_unknown_ones_pass(self):
        source = ('let dayCount: Text\nlet photoCount = Text("\\(trips.count) Reisen")\n'
                  'Text("\\(shown.stateCount.formatted()) von \\(codes.count.formatted())")\n'
                  'Text("Seite \\(position) von \\(pages.count): \\(title(page(at: position)))")\n'
                  'Text("\\(shown) \\(shown.formatted()) Fotos")\n'
                  'Text("\\(share, format: .number) %")\n'
                  # Called a count, but text in this file (TripWorkshopView).
                  'Text("\\(dayCount) und \\(photoCount)")\n')
        self.assertEqual(self.run_on(source, tests=source), (0, []))


# The footer under "Datenschutz" as Fuchs saw it on his iPhone (I-01, main a7d14272, 2.12.2026).
OLD_PRIVACY_FOOTER = (
    '            } header: {\n'
    '                Text("Datenschutz")\n'
    '            } footer: {\n'
    '                Text("Die Analyse läuft immer auf deinem Gerät. Für Ortsnamen schickt iOS einzelne Aufnahmeorte, '
    'etwa einen pro Gegend (nur Koordinaten und die Sprache der Ortsnamen), an Apples Kartendienst, nie ein Foto.")\n'
    '            }\n')
# The same footer now (I-01): one line, the sentence behind "Mehr erfahren".
NEW_PRIVACY_FOOTER = (
    '            } footer: {\n'
    '                // One line, the whole sentence behind "Mehr erfahren".\n'
    '                LearnMore(short: Text("Kein Foto wird hochgeladen."),\n'
    '                          full: Text("Die Analyse läuft immer auf deinem Gerät. Für Ortsnamen schickt iOS einzelne '
    'Aufnahmeorte, etwa einen pro Gegend (nur Koordinaten und die Sprache der Ortsnamen), an Apples Kartendienst, nie ein Foto."),\n'
    '                          title: Text("Datenschutz"))\n'
    '            }\n')
LONG = "Albumist " + "sortiert deine Fotos in Alben, " * 6 + "und du siehst vorher alles."
# The card on the overview as Fuchs saw it (I-10, main a7d14272): short lines in a stack that has
# the note's grey, five lines on his iPhone.
OLD_HOME_CARD = (
    '        Card {\n'
    '            Label("Zuhause geändert", systemImage: "house").font(.headline)\n'
    '            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {\n'
    '                if notice.removed > 0 {\n'
    '                    Text("\\(notice.removed) Vorschläge passen nicht mehr und sind weggefallen.")\n'
    '                    if !notice.removedTitles.isEmpty {\n'
    '                        Text(notice.removedTitles.joined(separator: ", "))\n'
    '                    }\n'
    '                }\n'
    '                if notice.added > 0 {\n'
    '                    Text("\\(notice.added) neue Vorschläge.")\n'
    '                }\n'
    '                if notice.held > 0 {\n'
    '                    Text("\\(notice.held) ausgewählte Vorschläge bleiben, wie du sie gewählt hast.")\n'
    '                }\n'
    '                Text("An deinen Alben in Fotos hat sich nichts geändert.")\n'
    '            }\n'
    '            .font(.subheadline).foregroundStyle(.noteText)\n'
    '            .fixedSize(horizontal: false, vertical: true)\n'
    '        }\n')
# The card now (I-10): one short sentence of three, never more than one at once.
NEW_HOME_CARD = (
    '            Group {\n'
    '                switch notice.line {\n'
    '                case .adjusted: Text("Die Vorschläge wurden angepasst, deine Alben nicht.")\n'
    '                case .adjustedKeepingTheChoice: Text("Die Vorschläge wurden angepasst, deine Auswahl und deine Alben nicht.")\n'
    '                case .choiceKept: Text("Deine Auswahl und deine Alben bleiben, wie sie sind.")\n'
    '                }\n'
    '            }\n'
    '            .font(.subheadline).foregroundStyle(.noteText)\n')
SHORT = "Deine Alben bleiben, wie sie sind, und die Vorschläge folgen dir."  # 65 characters


def long_notes(app_source, exceptions=()):
    """The rule on one file of the app, with the repository's limit."""
    with open(f"{REPO}/.github/long-notes.json", encoding="utf-8") as f:
        limit = json.load(f)["limit"]
    with tempfile.TemporaryDirectory() as root:
        os.makedirs(f"{root}/App/Albumist/Views")
        os.makedirs(f"{root}/.github")
        with open(f"{root}/App/Albumist/Views/SomeView.swift", "w") as f:
            f.write(app_source)
        with open(f"{root}/.github/long-notes.json", "w") as f:
            json.dump({"limit": limit, "exceptions": list(exceptions)}, f)
        return check_strings.long_notes(root)


def places(app_source):
    return [(place, length) for place, length, _ in long_notes(app_source)[0]]


class LongNotesTests(unittest.TestCase):
    """Fuchs' iPhone, 2.12.2026 (I-01, I-02, I-10): hints "zu lang und unverständlich". A footer or
    note is one or two lines; the rest goes behind "Mehr erfahren" (decision 8A, `LearnMore`)."""

    def test_the_footer_fuchs_saw_is_found(self):
        problems, stale = long_notes(OLD_PRIVACY_FOOTER)
        self.assertEqual([(place, length) for place, length, _ in problems], [("App/Albumist/Views/SomeView.swift:4", 199)])
        self.assertTrue(problems[0][2].startswith("Die Analyse läuft immer"))
        self.assertEqual(stale, [])

    def test_the_footer_now_passes_its_sentence_stands_behind_mehr_erfahren(self):
        self.assertEqual(long_notes(NEW_PRIVACY_FOOTER), ([], []))

    def test_a_long_short_text_of_learn_more_is_found(self):
        src = f'LearnMore(short: Text("{LONG}"), full: Text("{LONG}"), title: Text("Hilfe"))\n'
        self.assertEqual([place for place, _, _ in long_notes(src)[0]], ["App/Albumist/Views/SomeView.swift:1"])

    def test_a_long_text_in_the_note_look_is_found(self):
        for style in ('.font(.footnote)', '.foregroundStyle(.noteText)', '.font(.caption)', '.foregroundStyle(.secondary)'):
            src = f'VStack {{\n    Text("{LONG}")\n        // the grey of notes\n        {style}\n}}\n'
            self.assertEqual([place for place, _, _ in long_notes(src)[0]], ["App/Albumist/Views/SomeView.swift:2"], style)

    def test_a_long_text_of_a_page_or_a_dialog_is_no_note(self):
        src = (f'Text("{LONG}")\n    .font(.body)\n'
               f'.confirmationDialog("Frage", isPresented: $x) {{ }} message: {{ Text("{LONG}") }}\n')
        self.assertEqual(long_notes(src), ([], []))

    def test_a_short_footer_and_a_text_with_its_count_in_it_pass(self):
        src = ('} footer: {\n    Text("Ein Foto gilt als sortiert, wenn es in einem dieser Bereiche in einem Album liegt.")\n}\n'
               '} footer: {\n    Text("\\(n) \\(n.formatted()) Fotos sind teilweise sortiert.")\n}\n')
        self.assertEqual(long_notes(src), ([], []))

    def test_the_card_fuchs_saw_is_found_its_lines_added_up(self):
        # 52 + 18 + 58 + 50 characters (each count one), the names of the suggestions not counted:
        # they are worked out in code.
        self.assertEqual(places(OLD_HOME_CARD), [("App/Albumist/Views/SomeView.swift:5", 178)])

    def test_the_card_now_passes_only_one_of_its_sentences_shows(self):
        self.assertEqual(long_notes(NEW_HOME_CARD), ([], []))

    def test_a_note_styled_by_the_group_around_it_is_found(self):
        src = (f'Group {{\n    switch x {{\n    case .a: Text("{LONG}")\n    default: Text("Kurz.")\n    }}\n}}\n'
               '.font(.subheadline).foregroundStyle(.noteText)\n')
        self.assertEqual(places(src), [("App/Albumist/Views/SomeView.swift:3", len(LONG))])

    def test_of_an_if_only_the_longest_branch_counts_two_ifs_add_up(self):
        either = (f'VStack {{\n    if a {{\n        Text("{SHORT}")\n    }} else if b {{\n        Text("{SHORT}")\n'
                  f'    }} else {{\n        Text("{SHORT}")\n    }}\n}}\n.foregroundStyle(.noteText)\n')
        self.assertEqual(long_notes(either), ([], []))
        both = f'VStack {{\n    if a {{ Text("{SHORT}") }}\n    if b {{ Text("{SHORT}") }}\n}}.font(.footnote)\n'
        self.assertEqual(places(both), [("App/Albumist/Views/SomeView.swift:2", 2 * len(SHORT))])

    def test_every_note_look_and_a_short_text_on_its_own_line_are_found(self):
        for style in ('.font(.footnote.weight(.semibold))', '.font(.caption2)', '.foregroundStyle(Theme.noteText)'):
            self.assertEqual(places(f'Text("{LONG}")\n    {style}\n'), [("App/Albumist/Views/SomeView.swift:1", len(LONG))], style)
        own_line = f'LearnMore(\n    short:\n        Text("{LONG}"),\n    full: Text("Mehr."), title: Text("Hilfe"))\n'
        self.assertEqual(places(own_line), [("App/Albumist/Views/SomeView.swift:3", len(LONG))])
        key = f'}} footer: {{\n    Text(LocalizedStringKey("{LONG}"))\n}}\n'
        self.assertEqual(places(key), [("App/Albumist/Views/SomeView.swift:2", len(LONG))])

    def test_what_a_note_does_not_show_is_not_counted(self):
        # The sheet behind "Mehr erfahren", also with "full:" on a line of its own, and its title.
        footer = (f'}} footer: {{\n    LearnMore(short: Text("Kurz."),\n              full:\n                  Text("{LONG}"),\n'
                  f'              title: Text("{LONG}"))\n}}\n')
        self.assertEqual(long_notes(footer), ([], []))
        # What VoiceOver says.
        spoken = f'VStack {{\n    Text("Kurz.").accessibilityLabel(Text("{LONG}"))\n}}.foregroundStyle(.noteText)\n'
        self.assertEqual(long_notes(spoken), ([], []))
        # A text of the page with a note after it on the same line, or in a sheet it opens.
        same_line = f'Text("{LONG}"); Text("Kurz.").font(.footnote)\n'
        self.assertEqual(long_notes(same_line), ([], []))
        in_a_sheet = f'Text("{LONG}")\n    .sheet(isPresented: $x) {{ Text("Kurz.").font(.footnote) }}\n'
        self.assertEqual(long_notes(in_a_sheet), ([], []))

    def test_a_listed_exception_passes_and_one_without_its_note_is_stale(self):
        listed = {"file": "App/Albumist/Views/SomeView.swift", "starts": "Die Analyse läuft immer", "reason": "Bestand"}
        self.assertEqual(long_notes(OLD_PRIVACY_FOOTER, [listed]), ([], []))
        # Shortened (or moved behind "Mehr erfahren"): the exception has to leave the list.
        self.assertEqual(long_notes(NEW_PRIVACY_FOOTER, [listed]), ([], [listed]))
        elsewhere = dict(listed, file="App/Albumist/Views/OtherView.swift")
        problems, stale = long_notes(OLD_PRIVACY_FOOTER, [elsewhere])
        self.assertEqual(len(problems), 1)
        self.assertEqual(stale, [elsewhere])


class ExpectedTextTests(unittest.TestCase):
    """A text a Mac test expects is one the catalog has (28.12.2026: "Don't set a home", the app says "Don’t")."""
    STRINGS = {"Kein Zuhause festlegen": {"localizations": {"en": {"stringUnit": {"value": "Don’t set a home"}}}},
               "Drei „Orte“": {"localizations": {"de": {"stringUnit": {"value": "Drei Orte"}}, "en": {"stringUnit": {"value": "Three \"places\""}}}}}

    def outdated(self, *expectations):
        with tempfile.TemporaryDirectory() as root:
            os.makedirs(f"{root}/App/AlbumistTests/Sub")
            with open(f"{root}/App/AlbumistTests/Sub/SomeTests.swift", "w") as f:
                f.write("import Testing\n" + "".join(
                    f'#expect(bundle.localizedString(forKey: "{key}", value: nil, table: nil){between}== "{text}")\n'
                    for key, between, text in expectations))
            return check_strings.outdated_in_tests(root, self.STRINGS)

    def test_an_old_text_is_found_with_its_line(self):
        found = self.outdated(("Kein Zuhause festlegen", " ", "Don’t set a home"), ("Kein Zuhause festlegen", " ", "Don't set a home"))
        self.assertEqual(found, [("App/AlbumistTests/Sub/SomeTests.swift:3", "Kein Zuhause festlegen", "Don't set a home",
                                  ["Don’t set a home", "Kein Zuhause festlegen"])])

    def test_a_comparison_on_the_next_line_counts(self):
        self.assertEqual(len(self.outdated(("Kein Zuhause festlegen", "\n        ", "No home"))), 1)

    def test_german_and_quotes(self):
        self.assertEqual(self.outdated(("Kein Zuhause festlegen", " ", "Kein Zuhause festlegen"), ("Drei „Orte“", " ", "Drei Orte"),
                                       ("Drei „Orte“", " ", '\\"'.join(["Three ", "places", ""]))), [])
        self.assertEqual(len(self.outdated(("Drei „Orte“", " ", "Drei „Orte“"))), 1)

    def test_a_missing_key_is_the_other_checks_matter(self):
        self.assertEqual(self.outdated(("Nie da", " ", "Never there")), [])


class RealRepositoryTests(unittest.TestCase):
    def test_every_text_the_app_tests_expect_is_in_the_catalog(self):
        self.assertEqual(check_strings.outdated_in_tests(REPO, check_strings.load(REPO)["strings"]), [])

    def test_every_key_the_app_tests_look_up_is_in_the_catalog(self):
        catalog = check_strings.load(REPO)
        missing = check_strings.missing_in_tests(REPO, set(catalog["strings"]))
        self.assertEqual(missing, [], "\n".join(f"{place} | {key}" for place, key in missing))

    def test_no_footer_or_note_is_longer_than_two_lines_beyond_the_listed_ones(self):
        problems, stale = check_strings.long_notes(REPO)
        self.assertEqual(problems, [])
        self.assertEqual(stale, [])


if __name__ == "__main__":
    unittest.main()
