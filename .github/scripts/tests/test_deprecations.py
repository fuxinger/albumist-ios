"""Unit tests for the A81 watcher of deprecated APIs (.github/scripts/deprecations.py, ui.yml "UI build").

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import contextlib
import io
import json
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import deprecations  # noqa: E402

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")
RUNNER = "/Users/runner/work/albumist-ios/albumist-ios"
# Real Mac output: the deprecation lines of Mac proof 47343442842 (4.12.2026, Xcode 27.2, the app and its unit tests
# built from scratch), as GitHub's job log shows them (time in front, the compiler's snippet lines, its group link).
MAC_PROOF = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "a81", "mac-proof-47343442842.txt")
ESC = "\x1b"


def entry(file, warning, count=1, why="kept on purpose"):
    return {"file": file, "warning": warning, "count": count, "why": why}


def run(argv):
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        status = deprecations.main(argv)
    return status, out.getvalue()


class ParseTests(unittest.TestCase):
    def found(self, *lines):
        return deprecations.warnings("\n".join(lines), RUNNER)

    def test_a_swift_warning_in_colour_with_its_group_counts_once(self):
        link = f"{ESC}]8;;https://docs.swift.org/x{ESC}\\DeprecatedDeclaration{ESC}]8;;{ESC}\\"
        found = self.found(
            f"{RUNNER}/App/Albumist/Map.swift:12:5: {ESC}[1;33mwarning: {ESC}[1;39m'init(x:)' was deprecated in iOS 26.0: "
            f"Use y{ESC}[0;0m [#{link}]",
            "    |             `- warning: 'init(x:)' was deprecated in iOS 26.0: Use y",
            f"2026-12-04T13:00:00.1234567Z {RUNNER}/App/Albumist/Map.swift:12:5: warning: 'init(x:)' was deprecated in "
            "iOS 26.0: Use y",
        )
        self.assertEqual(found, [deprecations.Warning("App/Albumist/Map.swift", 12, "'init(x:)' was deprecated in iOS "
                                                                                    "26.0: Use y")])

    def test_places_inside_and_outside_the_repository(self):
        found = self.found(
            f"{RUNNER}/App/../Sources/AlbumistCore/A.m:3:1: warning: 'f' is deprecated: first deprecated in iOS 16.0 "
            "[-Wdeprecated-declarations]",
            "/Users/runner/Library/Developer/Xcode/DerivedData/A-x/Build/Intermediates.noindex/G.swift:4:2: warning: "
            "'z' was deprecated in iOS 17.0",
            f"{RUNNER}/App/Albumist.xcodeproj: warning: The build setting X is deprecated",
            "ld: warning: -ld_classic is deprecated",
            "warning: 'y' is deprecated",
        )
        self.assertEqual([(w.file, w.line) for w in found], [
            ("", 0), ("(build)/G.swift", 4), ("App/Albumist.xcodeproj", 0), ("Sources/AlbumistCore/A.m", 3), ("ld", 0)])
        self.assertIn("'f' is deprecated: first deprecated in iOS 16.0", [w.message for w in found])

    def test_other_warnings_and_lines_do_not_count(self):
        self.assertEqual(self.found(
            f"{RUNNER}/Tests/X.swift:1:2: warning: variable 'x' was never used",
            "warning: 'albumist-ios': found 32 file(s) which are unhandled",
            f"{RUNNER}/App/Albumist/A.swift:1:2: error: 'q' is deprecated",
            f"{RUNNER}/App/Albumist/A.swift:1:2: note: 'q' was deprecated here",
            "    deprecatedThing()",
            "** TEST BUILD SUCCEEDED **",
        ), [])


class CompareTests(unittest.TestCase):
    W = "'reverseGeocodeLocation' was deprecated in iOS 26.0: Use MKReverseGeocodingRequest"

    def warn(self, line, file="App/Albumist/Places.swift", message=None):
        return deprecations.Warning(file, line, message or self.W)

    def test_known_uses_stay_known_when_their_lines_move(self):
        old, new, fewer = deprecations.compare([self.warn(40), self.warn(90)], [entry("App/Albumist/Places.swift", self.W, 2)])
        self.assertEqual((len(old), new, fewer), (2, [], []))

    def test_one_more_use_in_the_same_file_names_all_of_them(self):
        old, new, _ = deprecations.compare([self.warn(40), self.warn(90)], [entry("App/Albumist/Places.swift", self.W, 1)])
        self.assertEqual((old, [w.line for w in new]), ([], [40, 90]))

    def test_same_warning_in_another_file_is_new(self):
        old, new, _ = deprecations.compare([self.warn(1, file="App/Albumist/Other.swift")],
                                           [entry("App/Albumist/Places.swift", self.W)])
        self.assertEqual((old, len(new)), ([], 1))

    def test_a_listed_use_the_build_no_longer_shows_is_named(self):
        known = [entry("App/Albumist/Places.swift", self.W, 2)]
        _, _, fewer = deprecations.compare([self.warn(40)], known)
        self.assertEqual(fewer, [(known[0], 1)])
        summary = deprecations.summary([self.warn(40)], [self.warn(40)], [], fewer, finished=True)
        self.assertIn("(1 of 2)", summary)
        self.assertIn("take it off the list", summary)


class KnownListTests(unittest.TestCase):
    def load(self, data):
        with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as f:
            json.dump(data, f)
        self.addCleanup(os.unlink, f.name)
        return deprecations.load_known(f.name)

    def test_every_entry_says_why_it_stays(self):
        self.assertEqual(len(self.load({"known": [entry("a", "b")]})), 1)
        for bad in ({"known": [entry("a", "b", why=" ")]}, {"known": [entry("a", "b", count=0)]},
                    {"known": [dict(entry("a", "b"), line=3)]}, {"known": {}}):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                self.load(bad)

    def test_the_repository_list_is_valid(self):
        known = deprecations.load_known(deprecations.KNOWN)
        keys = [(e["file"], e["warning"]) for e in known]
        self.assertEqual(len(keys), len(set(keys)), "one entry per file and warning")

    def test_list_mode_writes_entries_to_fill_in(self):
        with tempfile.TemporaryDirectory() as folder:
            log = os.path.join(folder, "build-log.txt")
            with open(log, "w", encoding="utf-8") as f:
                f.write(f"{RUNNER}/App/Albumist/A.swift:3:1: warning: 'q' was deprecated in iOS 26.0\n"
                        f"{RUNNER}/App/Albumist/A.swift:9:1: warning: 'q' was deprecated in iOS 26.0\n")
            status, out = run([log, "--list", "--root", RUNNER])
        self.assertEqual(status, 0)
        self.assertEqual(json.loads(out), {"known": [entry("App/Albumist/A.swift", "'q' was deprecated in iOS 26.0", 2,
                                                           "")]})


class MainTests(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.mkdtemp()
        self.addCleanup(lambda: __import__("shutil").rmtree(self.folder))
        self.log = os.path.join(self.folder, "build-log.txt")
        self.known = os.path.join(self.folder, "known.json")
        self.summary = os.path.join(self.folder, "summary.md")

    def write(self, lines, known):
        with open(self.log, "w", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")
        with open(self.known, "w", encoding="utf-8") as f:
            json.dump({"known": known}, f)

    def test_a_new_one_is_reported_and_never_fails(self):
        self.write([f"{RUNNER}/App/Albumist/A.swift:3:1: warning: 'q' was deprecated in iOS 26.0: Use r, s",
                    "** TEST BUILD SUCCEEDED **"], [])
        status, out = run([self.log, "--known", self.known, "--summary", self.summary, "--root", RUNNER])
        self.assertEqual(status, 0)
        self.assertIn("DEPRECATED_NEW App/Albumist/A.swift:3 | 'q' was deprecated in iOS 26.0: Use r, s", out)
        self.assertIn("::warning file=App/Albumist/A.swift,line=3,title=Deprecated API (A81%2C new)::'q' was "
                      "deprecated in iOS 26.0: Use r, s", out)
        self.assertIn("DEPRECATED_COUNT 1 known 0 new 1", out)
        with open(self.summary, encoding="utf-8") as f:
            text = f.read()
        self.assertIn("1 warnings about deprecated APIs in 1 files: 0 known", text)
        self.assertNotIn("no finished build", text)

    def test_known_ones_are_lines_only(self):
        message = "'q' was deprecated in iOS 26.0"
        self.write([f"{RUNNER}/App/Albumist/A.swift:3:1: warning: {message}"], [entry("App/Albumist/A.swift", message)])
        status, out = run([self.log, "--known", self.known, "--summary", self.summary, "--root", RUNNER])
        self.assertEqual(status, 0)
        self.assertIn(f"DEPRECATED_KNOWN App/Albumist/A.swift:3 | {message}", out)
        self.assertNotIn("::warning", out)
        with open(self.summary, encoding="utf-8") as f:
            self.assertIn("no finished build", f.read())

    def test_a_missing_log_or_list_never_fails(self):
        status, out = run([os.path.join(self.folder, "none.txt"), "--known", self.known, "--root", RUNNER])
        self.assertEqual(status, 0)
        self.assertIn("::notice title=Deprecated APIs (A81)::no build log", out)
        self.assertIn("::warning title=Deprecated APIs (A81)::known list unreadable", out)
        self.assertIn("DEPRECATED_COUNT 0 known 0 new 0", out)


class RealMacOutputTests(unittest.TestCase):
    """Green and red case against the saved real Mac output (CLAUDE.md, Immer 9; Befund Z26)."""

    def setUp(self):
        with open(MAC_PROOF, encoding="utf-8") as f:
            self.text = f.read()
        self.found = deprecations.warnings(self.text, RUNNER)
        self.listed = json.loads(deprecations.known_list(self.found))["known"]
        self.folder = tempfile.mkdtemp()
        self.addCleanup(lambda: __import__("shutil").rmtree(self.folder))

    def run_main(self, known):
        path = os.path.join(self.folder, "known.json")
        with open(path, "w", encoding="utf-8") as f:
            json.dump({"known": known}, f)
        return run([MAC_PROOF, "--known", path, "--root", RUNNER])

    def test_each_warning_once_in_its_place(self):
        self.assertEqual([(w.file, w.line) for w in self.found], [
            ("(Xcode)/SKTestTransaction.h", 34),
            ("App/Albumist/Platform/SystemServices.swift", 37),
            ("App/Albumist/Platform/SystemServices.swift", 40),
            ("App/AlbumistTests/PurchaseStoreKitTests.swift", 215),
            ("App/AlbumistTests/PurchaseStoreKitTests.swift", 388),
            ("App/AlbumistTests/PurchaseStoreKitTests.swift", 632),
            ("App/AlbumistTests/PurchaseStoreKitTests.swift", 1278)])
        self.assertEqual(self.found[1].message, "'CLGeocoder' was deprecated in iOS 26.0: Use MapKit")
        self.assertFalse([w for w in self.found if "[#" in w.message or "note:" in w.message])

    def test_green_a_build_like_its_list_reports_nothing_new(self):
        status, out = self.run_main([dict(e, why="test") for e in self.listed])
        self.assertEqual(status, 0)
        self.assertIn("DEPRECATED_COUNT 7 known 7 new 0", out)
        self.assertNotIn("::warning", out)

    def test_red_an_unlisted_api_and_one_more_use_are_reported(self):
        known = [dict(e, why="test") for e in self.listed if "CLGeocoder" not in e["warning"]]
        for e in known:
            if "buyProduct" in e["warning"]:
                e["count"] = 3
        status, out = self.run_main(known)
        self.assertEqual(status, 0, "report only")
        self.assertIn("DEPRECATED_COUNT 7 known 2 new 5", out)
        self.assertIn("::warning file=App/Albumist/Platform/SystemServices.swift,line=37,title=Deprecated API (A81%2C "
                      "new)::'CLGeocoder' was deprecated in iOS 26.0: Use MapKit", out)
        self.assertEqual(out.count("::warning file=App/AlbumistTests/PurchaseStoreKitTests.swift"), 4)


class WorkflowTests(unittest.TestCase):
    def test_the_ui_build_reports_and_cannot_fail_on_it(self):
        import yaml
        with open(os.path.join(ROOT, ".github", "workflows", "ui.yml"), encoding="utf-8") as f:
            steps = yaml.safe_load(f)["jobs"]["build"]["steps"]
        names = [s.get("name") for s in steps]
        step = steps[names.index("Deprecated APIs (A81, report only)")]
        self.assertGreater(names.index("Deprecated APIs (A81, report only)"), names.index("Build for testing"))
        self.assertIs(step["continue-on-error"], True)
        self.assertNotIn("if", step, "only after a build that worked")
        self.assertEqual(step["run"], 'python3 .github/scripts/deprecations.py build-log.txt --summary "$GITHUB_STEP_SUMMARY"')


if __name__ == "__main__":
    unittest.main()
