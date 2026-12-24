"""Unit tests for periphery_report.py and the Periphery pin (code-checks.yml)."""
from __future__ import annotations

import hashlib
import io
import json
import os
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import periphery_report  # noqa: E402
import toolchain  # noqa: E402
from test_toolchain import XcodeGenTests  # noqa: E402

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))


def finding(name, location, kind="function.method.instance", hints=("unused",)):
    return {"kind": kind, "name": name, "location": location, "hints": list(hints), "ids": ["s:x"],
            "accessibility": "internal", "modifiers": [], "attributes": []}


class ReportTests(unittest.TestCase):
    def run_main(self, status, findings=None, text=None):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "findings.json")
            if findings is not None or text is not None:
                with open(path, "w", encoding="utf-8") as f:
                    f.write(text if text is not None else json.dumps(findings))
            out, err = io.StringIO(), io.StringIO()
            with redirect_stdout(out), redirect_stderr(err):
                code = periphery_report.main(["--status", str(status), path])
            return code, out.getvalue(), err.getvalue()

    def test_findings_do_not_fail(self):
        findings = [finding("old()", "App/Albumist/A.swift:12:10"),
                    finding("count", "Sources/AlbumistCore/B.swift:3:9", "var.instance", ("assignOnlyProperty",)),
                    finding("helper()", "Sources/AlbumistCore/B.swift:40:5")]
        code, out, err = self.run_main(0, findings)
        self.assertEqual(code, 0)
        self.assertIn("3 findings in 2 files", out)
        self.assertIn("| unused | 2 |", out)
        self.assertIn("| assignOnlyProperty | 1 |", out)
        self.assertIn("| Sources/AlbumistCore | 2 |", out)
        self.assertIn("| App/Albumist/A.swift:12 | function.method.instance old() | unused |", out)
        self.assertIn("PERIPHERY findings=3", err)
        # Every finding is in the log, not only the first 40 of the summary.
        self.assertEqual(err.count("PERIPHERY_FINDING "), 3)
        self.assertIn("PERIPHERY_FINDING Sources/AlbumistCore/B.swift:3 | var.instance count | assignOnlyProperty", err)

    def test_no_findings(self):
        code, out, _ = self.run_main(0, [])
        self.assertEqual((code, "No findings." in out), (0, True))

    def test_periphery_that_did_not_scan_fails(self):
        for status in (1, 2, 127):
            code, _, err = self.run_main(status, [])
            self.assertEqual(code, 1, status)
            self.assertIn("did not scan", err)

    def test_unreadable_report_fails(self):
        self.assertEqual(self.run_main(0)[0], 1)
        self.assertEqual(self.run_main(0, text="* Inspecting project...")[0], 1)
        self.assertEqual(self.run_main(0, text="{}")[0], 1)

    def test_long_list_is_cut(self):
        findings = [finding(f"f{n}()", f"Tests/X/A.swift:{n + 1}:1") for n in range(45)]
        self.assertIn("| 5 more (PERIPHERY_FINDING lines in the log, artifact \"periphery\") | | |", periphery_report.summary(findings, listed=40))


# Real findings of the nightly run on main 9e302ad1 (21.12.2026, run 50928186445), as its log prints them.
REAL = """\
App/Albumist/App/Shortcuts.swift:30 | var.static description | unused
App/Albumist/App/Shortcuts.swift:48 | var.static description | unused
App/Albumist/DesignSystem/CardBadge.swift:2 | module AlbumistCore | unused
App/Albumist/DesignSystem/Theme.swift:464 | struct StatusBadge | unused
App/Albumist/Map/World/Film/FilmLight.swift:16 | var.static clearFade | unused
"""


def real_findings(extra=()):
    rows = [line.split(" | ") for line in REAL.splitlines()]
    return [finding(what.split(" ", 1)[1], f"{where}:5", what.split(" ", 1)[0], (hint,)) for where, what, hint in rows] + list(extra)


class NewUnusedCodeTests(unittest.TestCase):
    """A179: unused code beyond the baseline fails the check; what was known before does not."""

    def run_main(self, findings, baseline=None, text=None):
        with tempfile.TemporaryDirectory() as folder:
            path, known, written = (os.path.join(folder, name) for name in ("findings.json", "baseline.json", "written.json"))
            with open(path, "w", encoding="utf-8") as f:
                json.dump(findings, f)
            if baseline is not None or text is not None:
                with open(known, "w", encoding="utf-8") as f:
                    f.write(text if text is not None else json.dumps({"unused": baseline}))
            out, err = io.StringIO(), io.StringIO()
            with redirect_stdout(out), redirect_stderr(err):
                code = periphery_report.main(["--status", "0", "--baseline", known, "--write-baseline", written, path])
            self.assertEqual(os.path.exists(written), baseline is not None)
            return code, out.getvalue(), err.getvalue(), json.load(open(written, encoding="utf-8")) if baseline is not None else None

    def test_the_known_ones_pass_also_on_other_lines(self):
        known = periphery_report.unused(real_findings())
        self.assertEqual(known["App/Albumist/App/Shortcuts.swift"], {"var.static description": 2})
        moved = [dict(f, location=f["location"].replace(".swift:", ".swift:1")) for f in real_findings()]
        code, out, err, written = self.run_main(moved, known)
        self.assertEqual(code, 0)
        self.assertIn("**0 new** unused", out)
        self.assertNotIn("PERIPHERY_NEW", err)
        self.assertNotIn("PERIPHERY_GONE", err)
        self.assertEqual(written, {"unused": known})

    def test_new_unused_code_fails_and_is_named(self):
        known = periphery_report.unused(real_findings())
        new = [finding("neverCalled(_:)", "Sources/AlbumistCore/B.swift:7:5"),
               finding("description", "App/Albumist/App/Shortcuts.swift:90:5", "var.static")]
        code, out, err, _ = self.run_main(real_findings(new), known)
        self.assertEqual(code, 1)
        self.assertIn("**2 new** unused", out)
        self.assertIn("PERIPHERY_NEW Sources/AlbumistCore/B.swift:7 | function.method.instance neverCalled(_:)", err)
        # A third one of a declaration counted twice is new too.
        self.assertIn("PERIPHERY_NEW App/Albumist/App/Shortcuts.swift:90 | var.static description", err)
        self.assertIn("::error file=Sources/AlbumistCore/B.swift,line=7,title=New unused code::", err)

    def test_other_kinds_of_finding_never_fail(self):
        others = [finding("count", "Sources/AlbumistCore/B.swift:3:9", "var.instance", ("assignOnlyProperty",)),
                  finding("make()", "Sources/AlbumistCore/B.swift:9:9", hints=("redundantPublicAccessibility",))]
        self.assertEqual(self.run_main(real_findings(others), periphery_report.unused(real_findings()))[0], 0)

    def test_what_is_no_dead_code_of_the_app_never_fails(self):
        # The five new findings of the check's first run on a Mac (24.12.2026, run 51527898825): none was dead code.
        rows = [("tap", "App/Albumist/Map/Earth/EarthSurface.swift:145:42", "var.parameter"),
                ("AlbumistWorldMap", "App/AlbumistTests/EarthMapTests.swift:6:1", "module"),
                ("AlbumistMap", "App/Albumist/Views/Start/TravelHeroCard.swift:4:1", "module"),
                ("link", "App/AlbumistTests/FilmProof/EarthMapProofStage.swift:176:30", "var.parameter"),
                ("first", "App/AlbumistTests/DialogOnThePageProbe.swift:20:9", "var.instance"),
                ("tapOpen()", "App/AlbumistUITests/FlowTests.swift:20:9", "function.method.instance"),
                ("pictureForTesting(at:width:height:)", "App/Albumist/Map/World/Film/Book/TravelBookPlayer.swift:90:10", "function.method.instance")]
        code, _, err, written = self.run_main(real_findings(finding(*row) for row in rows), periphery_report.unused(real_findings()))
        self.assertEqual(code, 0, err)
        self.assertNotIn("PERIPHERY_NEW", err)
        self.assertEqual(err.count("PERIPHERY_FINDING "), len(REAL.splitlines()) + len(rows))
        self.assertEqual(written["unused"], periphery_report.unused(real_findings()))

    def test_code_marked_as_made_for_the_tests_never_fails(self):
        source = """\
actor TakeTurns {
    /// How many wait for their turn (for the tests).
    var waitingCount: Int { waiting.count }

    /// How many were turned away; for the
    /// UI tests.
    @MainActor
    var turnedAway = 0
    var plain = 1 // only in tests

    // A new test for this would be good.
    var forgotten = 0
}
"""
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "TakeTurns.swift")
            with open(path, "w", encoding="utf-8") as f:
                f.write(source)
            found = [finding(name, f"{path}:{line}:9", "var.instance")
                     for name, line in (("waitingCount", 3), ("turnedAway", 8), ("plain", 9), ("forgotten", 12))]
            self.assertEqual([f["name"] for f in found if periphery_report.fails(f)], ["forgotten"])
        # A file or line that is not there proves nothing: the finding counts.
        self.assertTrue(all(periphery_report.fails(f) for f in found))

    def test_a_value_used_as_a_binding_never_fails(self):
        # As in SettingsView: Periphery called `statusSheet` unused, though the sheet opens with it.
        source = """\
struct SettingsView: View {
    @State private var statusSheet: LibraryStatusSheet?
    @State private var status = 0
    @Environment(\\.dynamicTypeSize) private var typeSize // no $typeSize anywhere
    var body: some View { List {}.sheet(item: $statusSheet) { _ in EmptyView() } }
}
"""
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "SettingsView.swift")
            with open(path, "w", encoding="utf-8") as f:
                f.write(source)
            found = [finding(name, f"{path}:{line}:24", "var.instance") for name, line in (("statusSheet", 2), ("status", 3), ("typeSize", 4))]
            self.assertEqual([f["name"] for f in found if periphery_report.fails(f)], ["status", "typeSize"])

    def test_removed_code_is_named_and_passes(self):
        code, out, err, written = self.run_main(real_findings()[:3], periphery_report.unused(real_findings()))
        self.assertEqual(code, 0)
        self.assertIn("PERIPHERY_GONE App/Albumist/DesignSystem/Theme.swift | struct StatusBadge", err)
        self.assertIn("2 entries of the baseline are gone", out)
        self.assertNotIn("App/Albumist/DesignSystem/Theme.swift", written["unused"])

    def test_a_baseline_that_cannot_be_read_fails(self):
        for text in (None, "", "[]", "{}", '{"unused": {"A.swift": {"struct A": 0}}}', '{"unused": {"A.swift": 1}}'):
            code, _, err, _ = self.run_main(real_findings(), text=text)
            self.assertEqual(code, 1, text)
            self.assertIn("cannot be read", err, text)

    def test_the_baseline_in_the_repository(self):
        with open(os.path.join(ROOT, ".github", "periphery-baseline.json"), encoding="utf-8") as f:
            known = json.load(f)["unused"]
        self.assertGreater(len(known), 5)
        self.assertTrue(all(count > 0 for names in known.values() for count in names.values()))


class PinTests(unittest.TestCase):
    def test_pinned_in_the_lint_file(self):
        pin = toolchain.lint_pins()["periphery"]
        self.assertRegex(pin["sha256"], r"^[0-9a-f]{64}$")
        self.assertTrue(pin["url"].startswith(f"https://github.com/peripheryapp/periphery/releases/download/{pin['version']}/"))
        self.assertEqual(pin["binary"], "periphery")

    def test_install_checks_the_checksum(self):
        data = XcodeGenTests.archive({"periphery": "#!/bin/sh\necho 3.8.0\n", "libIndexStore.dylib": "x"})
        pin = {"version": "3.8.0", "url": "u", "sha256": hashlib.sha256(data).hexdigest(), "binary": "periphery"}
        with tempfile.TemporaryDirectory() as dest:
            folder = toolchain.install_periphery(pin, dest, fetch=lambda url: data)
            self.assertTrue(os.access(os.path.join(folder, "periphery"), os.X_OK))
            self.assertTrue(os.path.isfile(os.path.join(folder, "libIndexStore.dylib")))
        with tempfile.TemporaryDirectory() as dest, self.assertRaisesRegex(ValueError, "Periphery 3.8.0 download has sha256"):
            toolchain.install_periphery(dict(pin, sha256="0" * 64), dest, fetch=lambda url: data)


class WorkflowTests(unittest.TestCase):
    def test_wiring(self):
        with open(os.path.join(ROOT, ".github", "workflows", "code-checks.yml"), encoding="utf-8") as f:
            text = f.read()
        self.assertIn("toolchain.py periphery", text)
        self.assertIn("--skip-build", text)
        self.assertIn("COMPILER_INDEX_STORE_ENABLE=YES", text)
        self.assertNotIn("actions/cache", text)
        self.assertNotIn("continue-on-error", text)
        self.assertNotIn("mac-queue", text)
        self.assertIn("persist-credentials: false", text)
        # The report goes to the log too, and its exit status is not lost in the pipe (macOS
        # runs "bash -e" without pipefail).
        self.assertIn("| tee -a \"$GITHUB_STEP_SUMMARY\"", text)
        self.assertIn("set -o pipefail", text)
        self.assertIn("--baseline .github/periphery-baseline.json", text)


if __name__ == "__main__":
    unittest.main()
