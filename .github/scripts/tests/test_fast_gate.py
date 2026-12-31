"""Unit tests for .github/scripts/fast_gate.py (which changes may take the fast gate).

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import contextlib
import io
import os
import re
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import fast_gate  # noqa: E402


class RefusedTests(unittest.TestCase):
    def test_views_map_texts_tests_and_documents_may_change(self):
        ok = ["App/Albumist/Views/LibraryView.swift", "App/Albumist/DesignSystem/Colors.swift",
              "App/Albumist/Map/Globe/Globe.swift", "App/Albumist/Resources/Localizable.xcstrings",
              "Sources/AlbumistMap/Route.swift", "Sources/AlbumistWorldMap/Coast.swift",
              "App/AlbumistUITests/FlowUITests.swift", "Tests/AlbumistCoreTests/X.swift",
              "docs/TESTFLIGHT_NOTES.md", "README.md", "website/index.html"]
        self.assertEqual(fast_gate.refused(ok), [])

    def test_analysis_counting_albums_purchases_and_data_are_refused(self):
        # The owner's rule of 26.11.: never through the fast gate.
        risky = ["Sources/AlbumistCore/Analysis/Pass.swift", "Sources/AlbumistCore/Execution/Apply.swift",
                 "Sources/AlbumistCore/Planning/Plan.swift", "Sources/AlbumistEngine/RecountState.swift",
                 "Sources/AlbumistStore/Migrations.swift", "Sources/CSQLite/sqlite3.c",
                 "App/Albumist/Platform/Purchases.swift", "App/Albumist/Platform/PhotoKitLibrary.swift",
                 "App/Albumist/Model/AppModel.swift", "App/StoreKit/Albumist.storekit",
                 "Package.swift", "Package.resolved", "App/project.yml"]
        self.assertEqual(fast_gate.refused(risky), risky)

    def test_it_fails_closed_for_new_places_the_pipeline_and_privacy(self):
        # A folder nobody listed, the gates themselves (also their documents) and the privacy manifest.
        paths = ["Sources/AlbumistNew/Thing.swift", ".github/workflows/testflight.yml",
                 ".github/scripts/fast_gate.py", ".github/rules.md", "App/Albumist/Resources/PrivacyInfo.xcprivacy"]
        self.assertEqual(fast_gate.refused(paths), paths)

    def test_views_that_buy_apply_undo_or_change_albums_are_refused(self):
        # Second review 26.11.: these views call the purchase, the plan, the undo and the album and
        # trip changes; the permission texts are what Apple reviews. Every denied path still exists.
        self.assertEqual(fast_gate.refused(list(fast_gate.DENIED)), list(fast_gate.DENIED))
        root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")
        for path in fast_gate.DENIED:
            with self.subTest(path=path):
                self.assertTrue(os.path.exists(os.path.join(root, path)), f"{path} moved: update DENIED")

    def test_fast_and_daily_builds_are_for_internal_testers_only_in_app_store_connect(self):
        """26.11.2026 (fast gate) and 1.12.2026 (A85, P-01: the daily build of the small gate too):
        App Store Connect keeps both to internal testers, so neither can go to an external group
        or to review by mistake; only a build of the big gate can. The export step's own shell
        lines run here for each gate, with plutil replaced by a stand-in that prints its call."""
        root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")
        with open(os.path.join(root, ".github", "workflows", "testflight.yml"), encoding="utf-8") as f:
            workflow = f.read()
        # The Mac's step; the Linux way writes the same into the app itself (linux_upload.py, write_info; test_linux_upload.py).
        step = workflow.split("\n  release:\n", 1)[1].split("      - name: Upload to TestFlight\n", 1)[1].split("\n      - ", 1)[0]
        lines = step.split("        run: |\n", 1)[1].split("          set +e\n", 1)[0]
        self.assertEqual(workflow.count("testFlightInternalTestingOnly"), 1)
        for gate, internal in (("fast", True), ("small", True), ("owner", True), ("big", False)):
            with self.subTest(gate=gate):
                out = subprocess.run(["bash", "-c", "plutil() { echo \"plutil $*\"; }\n" + lines],
                                     env={"GATE": gate, "EXPORT_OPTIONS": "x.plist", "TEAM_ID": "T", "PATH": os.environ["PATH"]},
                                     capture_output=True, text=True, check=True).stdout
                self.assertEqual("plutil -insert testFlightInternalTestingOnly -bool YES x.plist" in out, internal, out)
                self.assertIn("plutil -insert method -string app-store-connect x.plist", out)
        # The big gate's UI check also wants an empty report-only list (owner's decision 1.12.2026).
        gate = workflow.split("      - name: UI groups green for this app and test code\n", 1)[1].split("\n  release-linux:", 1)[0]
        # "${red[@]}": --ui-red after a red UI flow (Build 53, test_workflows.py, Build53GateTests).
        # The owner build (his word of 2.12.2026, E30-36): owner_gate.py, on the earlier results of this app
        # (test_owner_gate.py).
        self.assertEqual([line.strip() for line in gate.splitlines() if "owner_gate.py gate" in line], [
            'python3 .github/scripts/owner_gate.py gate --groups flow-full --stress 10000-15 ${LIGHT:+--light}'])
        self.assertEqual([line.strip() for line in gate.splitlines() if "ui_evidence.py gate" in line], [
            'python3 .github/scripts/ui_evidence.py gate --smoke-only "${red[@]}"',
            'python3 .github/scripts/ui_evidence.py gate --groups "$GATE_GROUPS" "${stress[@]}" "${red[@]}"',
            'python3 .github/scripts/ui_evidence.py gate --stress 10000-15 --testers "${red[@]}"'])


class CheckTests(unittest.TestCase):
    def git(self, tags, changed):
        def run(*args):
            if args[0] == "tag":
                return "\n".join(tags) + "\n"
            if args[0] == "diff":
                self.diffed = args[-1]
                return "\n".join(changed) + "\n"
            raise AssertionError(args)
        return run

    def check(self, tags, changed):
        summary = tempfile.NamedTemporaryFile("w+", delete=False)
        self.addCleanup(os.remove, summary.name)
        with contextlib.redirect_stdout(io.StringIO()) as out:
            code = fast_gate.check("HEAD", run=self.git(tags, changed), summary=summary.name)
        return code, out.getvalue(), open(summary.name, encoding="utf-8").read()

    def test_compares_with_the_newest_build_tag(self):
        code, out, _ = self.check(["build-9", "build-41", "build-40", "other"], ["App/Albumist/Views/A.swift"])
        self.assertEqual(code, 0)
        self.assertEqual(self.diffed, "build-41..HEAD")
        self.assertIn("allowed", out)

    def test_a_risky_change_is_refused_with_its_paths(self):
        code, out, summary = self.check(["build-41"], ["App/Albumist/Views/A.swift", "Sources/AlbumistStore/Migrations.swift"])
        self.assertEqual(code, 1)
        self.assertIn("Sources/AlbumistStore/Migrations.swift", out)
        self.assertIn("small or the big gate", out)
        self.assertIn("`Sources/AlbumistStore/Migrations.swift`", summary)
        self.assertNotIn("Views/A.swift`", summary)

    def test_undo_selection_blocks_fast(self):
        for view in ("AlbumsView.swift", "Albums/AlbumTiles.swift", "ManagedAlbumsView.swift"):
            path = "App/Albumist/Views/" + view
            with self.subTest(path=path):
                code, _, summary = self.check(["build-137"], [path])
                self.assertEqual(code, 1)
                self.assertIn(f"`{path}`", summary)

    def test_every_view_that_changes_albums_is_denied(self):
        # What these four calls of the model do ends in the user's library (second check of 31.12.2026: four views were missing).
        root = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
        views = os.path.join(root, "App", "Albumist", "Views")
        calls = re.compile(r"\bmodel\.(?:createNow|undoQuickCreate|takeOut|mergePlan)\(")
        found = set()
        for folder, _, names in os.walk(views):
            for name in names:
                path = os.path.join(folder, name)
                if name.endswith(".swift") and calls.search(open(path, encoding="utf-8").read()):
                    found.add(os.path.relpath(path, root))
        self.assertGreaterEqual(len(found), 4)
        self.assertEqual(found - set(fast_gate.DENIED), set())

    def test_no_earlier_build_refuses(self):
        self.assertEqual(self.check([], ["docs/x.md"])[0], 1)


if __name__ == "__main__":
    unittest.main()
