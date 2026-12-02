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

    def test_the_apps_own_stat_helper_is_no_file_timestamp(self):
        # Atlas.swift has a SwiftUI helper `stat(value, label)`; only the C call with `&` counts.
        root = self.repo({"App/Albumist/Atlas.swift": "stat(atlas.cityCount, String(localized: \"Orte\"))\n",
                          "App/Albumist/C.swift": "lstat(path, &info)\n"}, {})
        self.assertEqual(len(rule.gaps(root)), 1)
        self.assertIn("C.swift:1", rule.gaps(root)[0])

    def test_the_other_c_calls_on_apples_list_are_found(self):
        for call in ["getattrlistbulk(fd, &list, buf, size, 0)", "fstatat(fd, path, &info, 0)", "fstatfs(fd, &info)"]:
            root = self.repo({"Sources/Core/C.swift": call + "\n"}, {})
            self.assertEqual(len(rule.gaps(root)), 1, call)

    def test_a_link_in_a_string_does_not_hide_the_call_after_it(self):
        root = self.repo({"App/Albumist/L.swift": 'let u = URL(string: "https://example.com")!; let t = ProcessInfo().systemUptime\n'}, {})
        self.assertEqual(len(rule.gaps(root)), 1)

    def test_end_of_line_comments_of_every_kind_do_not_count(self):
        # S-14: "///" and "//x" at the end of a line were read as code.
        for line in ["let a = 1 /// systemUptime\n", "let a = 1 //systemUptime\n", "let a = 1// systemUptime\n"]:
            self.assertEqual(rule.gaps(self.repo({"App/Albumist/C.swift": line}, {})), [], line)

    def test_a_comment_sign_inside_a_string_does_not_cut_the_line(self):
        # S-14: a string holding " // " cut off the call after it.
        code = 'let s = "a // b"; let t = ProcessInfo().systemUptime\n'
        self.assertEqual(len(rule.gaps(self.repo({"App/Albumist/S.swift": code}, {}))), 1)
        escaped = 'let s = "say \\"//\\" here"; let t = ProcessInfo().systemUptime\n'
        self.assertEqual(len(rule.gaps(self.repo({"App/Albumist/E.swift": escaped}, {}))), 1)

    def test_a_stale_category_is_a_gap(self):
        root = self.repo({}, {BOOT: ["35F9.1"]})
        self.assertIn("no longer uses", rule.gaps(root)[0])


if __name__ == "__main__":
    unittest.main()
