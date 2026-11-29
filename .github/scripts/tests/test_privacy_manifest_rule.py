"""Unit tests for .github/scripts/privacy_manifest_rule.py (senior review 29.11.2026, S-01: build 48
used `systemUptime` without the System Boot Time reason; App Store Connect refuses such an upload)."""
import os
import pathlib
import plistlib
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import privacy_manifest_rule as rule  # noqa: E402

REPO = pathlib.Path(HERE).parents[2]
BOOT = "NSPrivacyAccessedAPICategorySystemBootTime"
DEFAULTS = "NSPrivacyAccessedAPICategoryUserDefaults"


class PrivacyManifestRuleTests(unittest.TestCase):
    def repo(self, files, categories):
        root = pathlib.Path(tempfile.mkdtemp())
        for rel, text in files.items():
            (root / rel).parent.mkdir(parents=True, exist_ok=True)
            (root / rel).write_text(text, encoding="utf-8")
        manifest = {"NSPrivacyAccessedAPITypes": [
            {"NSPrivacyAccessedAPIType": c, "NSPrivacyAccessedAPITypeReasons": r} for c, r in categories.items()]}
        (root / rule.MANIFEST).parent.mkdir(parents=True, exist_ok=True)
        with open(root / rule.MANIFEST, "wb") as handle:
            plistlib.dump(manifest, handle)
        return root

    def test_the_app_and_its_manifest_agree(self):
        self.assertEqual(rule.gaps(REPO), [])

    def test_build_48s_gap_is_found(self):
        root = self.repo({"App/Albumist/Views/Clock.swift": "let now = ProcessInfo.processInfo.systemUptime\n"}, {})
        self.assertEqual(len(rule.gaps(root)), 1)
        self.assertIn("Clock.swift:1", rule.gaps(root)[0])

    def test_a_category_without_a_reason_is_a_gap(self):
        root = self.repo({"Sources/Core/Clock.swift": "mach_absolute_time()\n"}, {BOOT: []})
        self.assertEqual(len(rule.gaps(root)), 1)

    def test_a_declared_use_passes(self):
        root = self.repo({"Sources/Core/Store.swift": "UserDefaults.standard.set(1, forKey: k)\n"}, {DEFAULTS: ["CA92.1"]})
        self.assertEqual(rule.gaps(root), [])

    def test_tests_comments_and_photo_dates_do_not_count(self):
        root = self.repo({"Sources/AlbumistTestSupport/Fake.swift": "UserDefaults(suiteName: x)\n",
                          "App/Albumist/Views/Photo.swift": "// systemUptime\nlet d = asset.creationDate\n"}, {})
        self.assertEqual(rule.gaps(root), [])

    def test_file_timestamps_and_disk_space_are_found(self):
        root = self.repo({"App/Albumist/A.swift": "attrs?[.modificationDate]\n",
                          "App/Albumist/B.swift": "values.volumeAvailableCapacityForImportantUsage\n"
                                                  "let k = URLResourceKey.volumeAvailableCapacityForImportantUsageKey\n"}, {})
        text = "\n".join(rule.gaps(root))
        self.assertIn("FileTimestamp", text)
        self.assertIn("DiskSpace", text)

    def test_a_stale_category_is_a_gap(self):
        root = self.repo({}, {BOOT: ["35F9.1"]})
        self.assertIn("no longer uses", rule.gaps(root)[0])


if __name__ == "__main__":
    unittest.main()
