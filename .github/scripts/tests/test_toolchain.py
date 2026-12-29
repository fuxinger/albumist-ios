"""Unit tests for the pinned toolchain (.github/toolchain.json, toolchain.py, pick_simulator.py).

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import pick_simulator  # noqa: E402
import toolchain  # noqa: E402

PINS = pick_simulator.pins()
RUNTIME = PINS["runtime"]["identifier"]


def device(name, udid, available=True, kind=None):
    d = {"name": name, "udid": udid, "isAvailable": available}
    if kind:
        d["deviceTypeIdentifier"] = kind
    return d


class PinFileTests(unittest.TestCase):
    def test_pins_are_complete_and_never_a_beta(self):
        xcode = PINS["xcode"]
        self.assertTrue(xcode["app"].startswith("/Applications/Xcode_"))
        self.assertNotIn("beta", xcode["app"].lower())
        self.assertRegex(xcode["build"], r"^\d+[A-Z]\d+$", "a release build number has no trailing letter")
        self.assertRegex(RUNTIME, r"^com\.apple\.CoreSimulator\.SimRuntime\.iOS-\d+-\d+$")
        self.assertEqual(set(PINS["simulators"]), {"default", "pro", "small"})
        self.assertIn("create", PINS["simulators"]["small"])

    def test_no_workflow_picks_the_newest_xcode(self):
        folder = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "workflows")
        for name in os.listdir(folder):
            text = open(os.path.join(folder, name), encoding="utf-8").read()
            with self.subTest(workflow=name):
                self.assertNotIn("sort -V", text)
                if "runs-on: xcode-27" in text:
                    self.assertIn("toolchain.py xcode", text)


class SameToolchainTests(unittest.TestCase):
    """Linux, the project file and the Mac name the same toolchain (Aktualität 4.12.2026): Xcode 27.2 brought Swift
    6.4, but the Linux jobs still built with swift:6.2-noble and App/project.yml named Xcode 26.0, because nothing tied
    them to the pinned Xcode. Changing .github/toolchain.json now fails here until both follow."""

    ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")

    def test_linux_jobs_use_the_swift_of_the_pinned_xcode(self):
        import re
        swift = PINS["xcode"]["swift"]
        self.assertRegex(swift, r"^\d+\.\d+$", "major.minor, as the image tag swift:<it>-noble")
        folder = os.path.join(self.ROOT, ".github", "workflows")
        seen = 0
        for name in sorted(os.listdir(folder)):
            with open(os.path.join(folder, name), encoding="utf-8") as f:
                text = f.read()
            for image in re.findall(r"\bswift:([0-9][0-9A-Za-z.-]*[0-9A-Za-z])", text):
                seen += 1
                with self.subTest(workflow=name, image=image):
                    self.assertEqual(image, f"{swift}-noble")
        self.assertGreaterEqual(seen, 5, "ci.yml (2), nightly.yml, ui.yml and sanitize.yml use the image")

    def test_project_file_names_the_pinned_xcode(self):
        import re
        with open(os.path.join(self.ROOT, "App", "project.yml"), encoding="utf-8") as f:
            text = f.read()
        found = re.findall(r'^\s*xcodeVersion:\s*"?([0-9.]+)"?\s*$', text, re.M)
        self.assertEqual(found, [PINS["xcode"]["version"]])


class PickTests(unittest.TestCase):
    def test_picks_the_pinned_simulator_on_the_pinned_runtime(self):
        devices = {
            RUNTIME: [device("iPhone 17", "A"), device(PINS["simulators"]["pro"]["name"], "B"),
                      device(PINS["simulators"]["default"]["name"], "C")],
            RUNTIME + "-iPhone19-4": [device(PINS["simulators"]["pro"]["name"], "D")],
            "com.apple.CoreSimulator.SimRuntime.iOS-99-0": [device(PINS["simulators"]["pro"]["name"], "E")],
        }
        self.assertEqual(pick_simulator.pick(devices, "pro", PINS)[0], "B")
        self.assertEqual(pick_simulator.pick(devices, "default", PINS)[0], "C")

    def test_no_fallback_to_another_runtime_or_iphone(self):
        devices = {"com.apple.CoreSimulator.SimRuntime.iOS-99-0": [device(PINS["simulators"]["pro"]["name"], "E")],
                   RUNTIME: [device("iPhone 17", "A"), device(PINS["simulators"]["pro"]["name"], "B", available=False)]}
        with self.assertRaises(SystemExit) as caught:
            pick_simulator.pick(devices, "pro", PINS)
        self.assertIn("iPhone 17", str(caught.exception))
        with self.assertRaises(SystemExit):
            pick_simulator.pick({}, "default", PINS)

    def test_two_with_the_pinned_name_fail(self):
        name = PINS["simulators"]["pro"]["name"]
        with self.assertRaises(SystemExit):
            pick_simulator.pick({RUNTIME: [device(name, "A"), device(name, "B")]}, "pro", PINS)

    def test_a_pinned_device_type_must_match(self):
        pins = {"runtime": PINS["runtime"], "simulators": {"pro": {"name": "iPhone X", "type": "T1"}}}
        self.assertEqual(pick_simulator.pick({RUNTIME: [device("iPhone X", "A", kind="T2"), device("iPhone X", "B", kind="T1")]},
                                             "pro", pins)[0], "B")


class XcodeTests(unittest.TestCase):
    PIN = {"app": "/Applications/Xcode_27.2.app", "version": "27.2", "build": "27B52"}

    def test_pinned_version_passes(self):
        self.assertIsNone(toolchain.xcode_problem("Xcode 27.2\nBuild version 27B52\n", self.PIN))

    def test_other_version_or_build_fails(self):
        self.assertIn("27C5020n", toolchain.xcode_problem("Xcode 27.3\nBuild version 27C5020n\n", self.PIN))
        self.assertIsNotNone(toolchain.xcode_problem("Xcode 27.2\nBuild version 27B53\n", self.PIN))
        self.assertIsNotNone(toolchain.xcode_problem("xcode-select: error: tool 'xcodebuild' requires Xcode", self.PIN))


class RuntimeTests(unittest.TestCase):
    PIN = {"identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-2", "version": "27.2", "build": "24B8117"}

    def runtime(self, **changes):
        r = {"identifier": self.PIN["identifier"], "version": "27.2", "buildversion": "24B8117", "isAvailable": True}
        r.update(changes)
        return {"runtimes": [r]}

    def test_pinned_runtime_passes(self):
        self.assertIsNone(toolchain.runtime_problem(self.runtime(), self.PIN))

    def test_missing_unavailable_or_other_build_fails(self):
        self.assertIn("not installed", toolchain.runtime_problem({"runtimes": []}, self.PIN))
        self.assertIn("not available", toolchain.runtime_problem(self.runtime(isAvailable=False), self.PIN))
        self.assertIsNotNone(toolchain.runtime_problem(self.runtime(buildversion="24B9000"), self.PIN))


class FetchRuntimeTests(unittest.TestCase):
    """`xcode --runtime --fetch` (A147): the runtime of a new Xcode, before GitHub's image brings it. Image 20261216.0451 had
    Xcode 27.3 and the runtimes 27.0 to 27.2 (its README)."""

    PIN = {"identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-3", "version": "27.3", "build": "24C64"}
    TOOLS = {"runtime": PIN, "simulators": {"default": {"name": "iPhone 17e"}, "pro": {"name": "iPhone 18 Pro"},
                                            "small": {"name": "Albumist SE", "create": "SE-3"}}}
    KINDS = {"devicetypes": [{"name": "iPhone 17e", "identifier": "T17e"}, {"name": "iPhone 18 Pro", "identifier": "T18"}]}

    def fetch(self, runtimes, devices=(), status=0, slow=False, kinds=None, create=0, later=()):
        """(reason or None, the commands run) of fetch_runtime on a Mac with these runtimes and devices. `later`: the devices at each
        further look, as CoreSimulator makes them by itself; the last one stays."""
        import contextlib
        import io
        import json
        import subprocess
        from unittest import mock
        ran = []
        answers = {"runtimes": {"runtimes": [{"identifier": i} for i in runtimes]}, "devicetypes": kinds or self.KINDS}
        looks, self.slept = [devices, *later], []

        def run(command, **options):
            ran.append(command)
            if command[:4] == ["xcrun", "simctl", "list", "devices"]:
                names = looks.pop(0) if len(looks) > 1 else looks[0]
                return subprocess.CompletedProcess(command, 0, json.dumps({"devices": {self.PIN["identifier"]: [device(n, n) for n in names]}}), "")
            if command[:3] == ["xcrun", "simctl", "list"]:
                return subprocess.CompletedProcess(command, 0, json.dumps(answers[command[3]]), "")
            if command[:3] == ["xcrun", "simctl", "create"]:
                return subprocess.CompletedProcess(command, create, "UDID", "Invalid runtime" if create else "")
            if slow:
                raise subprocess.TimeoutExpired(command, options["timeout"])
            return subprocess.CompletedProcess(command, status, "Downloading: 1%\rDownloading: 99%\n", "No space left" if status else "")

        with mock.patch.object(toolchain.subprocess, "run", run), mock.patch.object(toolchain.time, "sleep", self.slept.append), \
                contextlib.redirect_stdout(io.StringIO()):
            reason = toolchain.fetch_runtime(self.TOOLS)
        return reason, [c for c in ran if c[2] != "list"]

    def test_an_image_with_the_runtime_downloads_nothing(self):
        self.assertEqual(self.fetch([self.PIN["identifier"]], ["iPhone 17e", "iPhone 18 Pro"]), (None, []))

    def test_a_missing_runtime_is_downloaded_and_gets_the_pinned_simulators(self):
        reason, ran = self.fetch(["com.apple.CoreSimulator.SimRuntime.iOS-27-2"], ["iPhone 18 Pro"])
        self.assertIsNone(reason)
        self.assertEqual(ran, [["xcodebuild", "-downloadPlatform", "iOS", "-buildVersion", "27.3"],
                               ["xcrun", "simctl", "create", "iPhone 17e", "T17e", self.PIN["identifier"]]])

    def test_a_simulator_that_xcode_makes_a_moment_later_is_not_made_twice(self):
        # Run 52528543012: the 17e was there, the Pro came just after the look, and one made here stood beside it.
        reason, ran = self.fetch([], [], later=[["iPhone 17e"], ["iPhone 17e", "iPhone 18 Pro"]])
        self.assertIsNone(reason)
        self.assertEqual([c[0] for c in ran], ["xcodebuild"])
        self.assertEqual(self.slept, [5, 5])

    def test_what_never_comes_is_made_after_a_minute(self):
        reason, ran = self.fetch([], [], later=[["iPhone 17e"]])
        self.assertIsNone(reason)
        self.assertEqual(ran[1:], [["xcrun", "simctl", "create", "iPhone 18 Pro", "T18", self.PIN["identifier"]]])
        self.assertEqual(sum(self.slept), toolchain.SIMULATOR_SECONDS)

    def test_a_failed_slow_or_unusable_download_names_its_reason(self):
        self.assertIn("No space left", self.fetch([], status=70)[0])
        self.assertIn("25 minutes", self.fetch([], slow=True)[0])
        self.assertIn("Invalid runtime", self.fetch([], create=1)[0])
        with self.assertRaisesRegex(ValueError, "iPhone 18 Pro"):
            self.fetch([], kinds={"devicetypes": self.KINDS["devicetypes"][:1]})

    def test_only_the_mac_proof_ever_downloads(self):
        # Several gigabytes on every Mac of a run: the jobs that gate a merge or an upload wait for the image instead.
        folder = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "workflows")
        for name in sorted(os.listdir(folder)):
            with open(os.path.join(folder, name), encoding="utf-8") as f:
                text = f.read()
            with self.subTest(workflow=name):
                self.assertEqual("--fetch" in text or "downloadPlatform" in text, name == "mac-proof.yml")


class XcodeGenTests(unittest.TestCase):
    """The pinned XcodeGen: downloaded, checked against its sha256, unpacked."""

    @staticmethod
    def archive(members):
        import io
        import zipfile
        data = io.BytesIO()
        with zipfile.ZipFile(data, "w") as z:
            for name, text in members.items():
                z.writestr(name, text)
        return data.getvalue()

    def test_pinned_in_the_toolchain_file(self):
        pin = pick_simulator.pins()["xcodegen"]
        self.assertRegex(pin["sha256"], r"^[0-9a-f]{64}$")
        self.assertIn(f"/download/{pin['version']}/", pin["url"])

    def test_install_checks_the_checksum(self):
        import hashlib
        import tempfile
        data = self.archive({"xcodegen/bin/xcodegen": "#!/bin/sh\necho 2.46.0\n",
                             "xcodegen/share/xcodegen/SettingPresets/base.yml": "x"})
        pin = {"version": "2.46.0", "url": "https://example/x.zip", "sha256": hashlib.sha256(data).hexdigest()}
        with tempfile.TemporaryDirectory() as dest:
            folder = toolchain.install_xcodegen(pin, dest, fetch=lambda url: data)
            self.assertTrue(os.access(os.path.join(folder, "xcodegen"), os.X_OK))
            self.assertTrue(os.path.isdir(os.path.join(dest, "xcodegen", "share", "xcodegen", "SettingPresets")))
        with tempfile.TemporaryDirectory() as dest, self.assertRaisesRegex(ValueError, "sha256"):
            toolchain.install_xcodegen(dict(pin, sha256="0" * 64), dest, fetch=lambda url: data)
        bad = self.archive({"../evil": "x"})
        with tempfile.TemporaryDirectory() as dest, self.assertRaisesRegex(ValueError, "unexpected path"):
            toolchain.install_xcodegen(dict(pin, sha256=hashlib.sha256(bad).hexdigest()), dest, fetch=lambda url: bad)


class SwiftLintTests(unittest.TestCase):
    """The pinned SwiftLint (.github/lint-tools.json): checked like XcodeGen, kept out of the app
    fingerprint."""

    def test_pinned_in_its_own_file(self):
        pin = toolchain.lint_pins()["swiftlint"]
        self.assertRegex(pin["sha256"], r"^[0-9a-f]{64}$")
        self.assertIn(f"/download/{pin['version']}/", pin["url"])
        self.assertTrue(pin["url"].startswith("https://github.com/realm/SwiftLint/releases/download/"))
        self.assertEqual(pin["binary"], "swiftlint-static")
        self.assertNotIn("swiftlint", PINS)

    def test_not_in_the_app_fingerprint(self):
        import ui_groups
        for path in (".github/lint-tools.json", ".github/swiftlint.yml"):
            self.assertTrue(path.startswith(ui_groups.NOT_APP_PREFIXES), path)
            self.assertNotIn(path, ui_groups.APP_EXCEPTIONS)

    def test_install_checks_the_checksum_and_the_binary(self):
        import hashlib
        import tempfile
        data = XcodeGenTests.archive({"swiftlint-static": "#!/bin/sh\necho 0.65.1\n", "LICENSE": "MIT"})
        pin = {"version": "0.65.1", "url": "https://example/s.zip", "sha256": hashlib.sha256(data).hexdigest(),
               "binary": "swiftlint-static"}
        with tempfile.TemporaryDirectory() as dest:
            folder = toolchain.install_swiftlint(pin, dest, fetch=lambda url: data)
            self.assertTrue(os.access(os.path.join(folder, "swiftlint-static"), os.X_OK))
        with tempfile.TemporaryDirectory() as dest, self.assertRaisesRegex(ValueError, "SwiftLint 0.65.1 download has sha256"):
            toolchain.install_swiftlint(dict(pin, sha256="0" * 64), dest, fetch=lambda url: data)
        with tempfile.TemporaryDirectory() as dest, self.assertRaisesRegex(ValueError, "has no swiftlint"):
            toolchain.install_swiftlint(dict(pin, binary="swiftlint"), dest, fetch=lambda url: data)

    def test_version_check_and_path(self):
        import hashlib
        import tempfile
        from unittest import mock
        for said, expected in (("0.65.1", 0), ("0.64.0", 1)):
            data = XcodeGenTests.archive({"swiftlint-static": f"#!/bin/sh\necho {said}\n"})
            pin = {"version": "0.65.1", "url": "u", "sha256": hashlib.sha256(data).hexdigest(), "binary": "swiftlint-static"}
            with tempfile.TemporaryDirectory() as dest:
                path_file = os.path.join(dest, "path")
                with mock.patch.dict(os.environ, {"GITHUB_PATH": path_file}):
                    status = toolchain.install_and_check(
                        pin, lambda p, d: toolchain.install_swiftlint(p, d, fetch=lambda url: data),
                        os.path.join(dest, "swiftlint"), "swiftlint-static", "SwiftLint")
                self.assertEqual(status, expected, said)
                self.assertEqual(os.path.exists(path_file), expected == 0, said)


if __name__ == "__main__":
    unittest.main()
