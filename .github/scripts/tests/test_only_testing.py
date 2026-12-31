"""Every test a Mac proof names exists (only_testing.py; second review of #283, 28.12.2026, M1)."""
import contextlib
import io
import os
import re
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))

import only_testing  # noqa: E402

APP = os.path.join(ROOT, "App")
# What the Mac proof 52326233310 ran: 35 tests in four suites, each of them with a line of its own in the log.
PROOF = ("AlbumistTests/OwnerCheckTests AlbumistTests/OwnerScreensTests/everyPageOpens() AlbumistTests/PurchaseStoreKitTests "
         "AlbumistTests/HomeTextTests").split()


class OnlyTestingTests(unittest.TestCase):
    def test_what_exists(self):
        self.assertEqual(only_testing.in_vain(PROOF, APP), [])
        # An argument in the brackets, an extension's test, a test of XCTest without brackets, a UI test.
        with open(os.path.join(APP, "AlbumistTests", "FilmSprintBAppTests.swift"), encoding="utf-8") as f:
            xctest = re.search(r"func (test\w+)", f.read()).group(1)
        self.assertEqual(only_testing.in_vain(["AlbumistTests/ScreenImageTests/mainScreens(_:)", "AlbumistTests/ScreenImageTests",
                                               f"AlbumistTests/FilmSprintBAppTests/{xctest}"], APP), [])

    def test_a_name_in_vain_is_named_although_the_others_exist(self):
        for wrong in ("AlbumistTests/PurchaseStoreKitTest", "AlbumistTests/OwnerScreensTests/everyPageOpen()", "AlbumistTests/OwnerScreensTests/everyPageOpens", "AlbumistTest/HomeTextTests",
                      "HomeTextTests", "AlbumistTests", "AlbumistTests/", "AlbumistTests/HomeTextTests/everyPageOpens()"):
            with self.subTest(wrong=wrong):
                self.assertEqual(only_testing.in_vain([*PROOF, wrong], APP), [wrong])

    def test_a_real_test_cannot_hide_a_helper_or_a_wrong_signature(self):
        suite = "AlbumistTests/ScreenImageTests/"
        good = suite + "theRunDrawsInItsOwnLanguage()"
        wrong = [suite + "checkSkipInReach(_:)", suite + "mainScreens()", suite + "mainScreens(variant:)",
                 "AlbumistTests/FilmSprintBAppTests/makeColorImage", "AlbumistTests/VisionTaxonomyTests/authorizationMapping()"]
        code, said = self.run_main(" ".join([good, *wrong]))
        self.assertEqual(code, 1)
        self.assertEqual(said.count("::error"), len(wrong))
        self.assertNotIn(good, said)
        for bad in wrong:
            self.assertIn(bad + " is not in this commit", said)

    def test_external_argument_labels_of_tests_in_extensions(self):
        suite = "AlbumistTests/EarthModelTests/"
        good = [suite + "aSmallZoomKeepsTheTrip(by:)", suite + "theTappedPlaceStaysInSight(width:height:top:bottom:card:)",
                "AlbumistTests/TimeJourneyTests/itLandsOnACardThatIsSeen(_:_:)", "AlbumistUITests/AlbumistFlowUITests/test1_FullFlow"]
        bad = [suite + "aSmallZoomKeepsTheTrip(zoom:)", suite + "theTappedPlaceStaysInSight(height:width:top:bottom:card:)"]
        self.assertEqual(only_testing.in_vain(good + bad, APP), bad)

    def test_a_comment_is_no_test(self):
        self.assertEqual(only_testing.sources(os.path.join(HERE, "nothing here")), [])
        self.assertFalse(any(re.search(r"^\s*//", text, re.M) for text in only_testing.sources(os.path.join(APP, "AlbumistTests"))))

    def run_main(self, names):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = only_testing.main([names, "--app", APP])
        return code, out.getvalue()

    def test_the_exit_status(self):
        self.assertEqual(self.run_main(" ".join(PROOF)), (0, ""))
        code, said = self.run_main(" ".join([*PROOF, "AlbumistTests/PurchaseStoreKitTest"]))
        self.assertEqual((code, said.count("::error")), (1, 1))
        self.assertIn("PurchaseStoreKitTest is not in this commit", said)
        self.assertEqual(self.run_main("  ")[0], 1)

    def test_the_proof_asks_before_it_builds(self):
        with open(os.path.join(ROOT, ".github", "workflows", "mac-proof.yml"), encoding="utf-8") as f:
            text = f.read()
        job = text.split("\n  proof:\n", 1)[1].split("\n  ui-proof:\n", 1)[0]
        asks = 'python3 .github/scripts/only_testing.py "$ONLY_TESTING"\n'
        self.assertEqual(job.count(asks), 1)
        self.assertLess(job.index(asks), job.index("toolchain.py xcode --runtime"))
        # The default of the workflow exists too: a push to claude/mac-proof-** has no inputs.
        default = re.search(r"ONLY_TESTING: \$\{\{ inputs\.only_testing \|\| '([^']+)' \}\}", text).group(1)
        self.assertEqual(only_testing.in_vain([default], APP), [])


if __name__ == "__main__":
    unittest.main()
