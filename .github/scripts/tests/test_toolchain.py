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
    """`xcode --runtime` (A147, E30-215): the runtime of a new Xcode, before GitHub's image brings it. Image 20261216.0451 had
    Xcode 27.3 and the runtimes 27.0 to 27.2 (its README)."""

    # What xcodebuild said on the Macs of runs 52419067954, 52419525810 and 52528543012 (29.12.2026), its progress over one line.
    REAL = ("Downloading iOS 27.3 Simulator (24C64) (arm64): 1.0% (89.9 MB of 8.99 GB) \r"
            "Downloading iOS 27.3 Simulator (24C64) (arm64): 99.0% (8.9 GB of 8.99 GB) \r"
            "Downloading iOS 27.3 Simulator (24C64) (arm64): Installing...            \r"
            "Downloading iOS 27.3 Simulator (24C64) (arm64): Done.        \n"
            "iOS 27.3 (24C64) - FBC79DBF-9EAD-4C71-90A8-D86DD7A7BE78\n")

    PIN = {"identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-3", "version": "27.3", "build": "24C64"}
    TOOLS = {"runtime": PIN, "simulators": {"default": {"name": "iPhone 17e"}, "pro": {"name": "iPhone 18 Pro"},
                                            "small": {"name": "Albumist SE", "create": "SE-3"}}}
    KINDS = {"devicetypes": [{"name": "iPhone 17e", "identifier": "T17e"}, {"name": "iPhone 18 Pro", "identifier": "T18"}]}

    def fetch(self, runtimes, devices=(), status=0, slow=False, kinds=None, create=0, later=(), downloads=None):
        """(reason or None, the commands run) of fetch_runtime on a Mac with these runtimes and devices. `later`: the devices at each
        further look, as CoreSimulator makes them by itself; the last one stays. `downloads`: one status per try, None for one that
        hangs. What it printed is self.said, its summary self.summary."""
        import contextlib
        import io
        import json
        import subprocess
        import tempfile
        from unittest import mock
        ran, tries = [], list(downloads or [None if slow else status] * 9)
        answers = {"runtimes": {"runtimes": [{"identifier": i} for i in runtimes]}, "devicetypes": kinds or self.KINDS}
        looks, self.slept = [devices, *later], []

        def run(command, **options):
            ran.append(command)
            if command[:3] == ["xcrun", "simctl", "list"]:
                self.assertEqual(options.get("timeout"), toolchain.SIMCTL_SECONDS)
            if command[:4] == ["xcrun", "simctl", "list", "devices"]:
                names = looks.pop(0) if len(looks) > 1 else looks[0]
                return subprocess.CompletedProcess(command, 0, json.dumps({"devices": {self.PIN["identifier"]: [device(n, n) for n in names]}}), "")
            if command[:3] == ["xcrun", "simctl", "list"]:
                return subprocess.CompletedProcess(command, 0, json.dumps(answers[command[3]]), "")
            if command[:3] == ["xcrun", "simctl", "create"]:
                return subprocess.CompletedProcess(command, create, "UDID", "Invalid runtime" if create else "")
            self.assertEqual(options.get("timeout"), toolchain.FETCH_SECONDS)  # without it a server that hangs holds the Mac
            now = tries.pop(0)
            if now is None:
                raise subprocess.TimeoutExpired(command, options["timeout"])
            return subprocess.CompletedProcess(command, now, "" if now else self.REAL, "No space left on device" if now else "")

        out = io.StringIO()
        with tempfile.TemporaryDirectory() as folder:
            summary = os.path.join(folder, "summary")
            with mock.patch.object(toolchain.subprocess, "run", run), mock.patch.object(toolchain.time, "sleep", self.slept.append), \
                    mock.patch.dict(os.environ, {"GITHUB_STEP_SUMMARY": summary}), contextlib.redirect_stdout(out):
                reason = toolchain.fetch_runtime(self.TOOLS)
            self.said = out.getvalue()
            self.summary = open(summary, encoding="utf-8").read() if os.path.exists(summary) else ""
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

    def test_a_good_download_shows_what_xcode_said_and_counts_nothing(self):
        self.assertIsNone(self.fetch([], ["iPhone 17e", "iPhone 18 Pro"])[0])
        self.assertIn("Simulator (24C64) (arm64): Done.\niOS 27.3 (24C64) - FBC79DBF", self.said)
        self.assertRegex(self.said, r"\nRUNTIME_FETCH iOS 27\.3 status 0 seconds \d+\n")
        self.assertNotIn("CI_INFRA_RETRY", self.said + self.summary)

    def test_a_second_try_is_counted_and_there_is_no_third(self):
        for first, why in ((70, "ended with 70: No space left on device"), (None, "took more than 7 minutes")):
            line = f"CI_INFRA_RETRY runtime: attempt 1 of 2 failed (xcodebuild -downloadPlatform iOS -buildVersion 27.3 {why})"
            with self.subTest(first=first, second="works"):
                reason, ran = self.fetch([], ["iPhone 17e", "iPhone 18 Pro"], downloads=[first, 0])
                self.assertIsNone(reason)
                self.assertEqual([c[0] for c in ran], ["xcodebuild"] * 2)
                self.assertIn(f"\n{line}\n::warning title=iOS runtime download::{line}\n", "\n" + self.said)
                self.assertEqual(self.summary, f"- {line}\n")
            with self.subTest(first=first, second="fails too"):
                reason, ran = self.fetch([], downloads=[first, 70, 0])
                self.assertIn("could not be downloaded, tried 2 times", reason)
                self.assertIn("No space left on device", reason)
                self.assertEqual([c[0] for c in ran], ["xcodebuild"] * 2)
                self.assertEqual(self.said.count("::warning title=iOS runtime download::"), 1)

    def test_an_unusable_simulator_names_its_reason(self):
        self.assertIn("Invalid runtime", self.fetch([], create=1)[0])
        with self.assertRaisesRegex(ValueError, "iPhone 18 Pro"):
            self.fetch([], kinds={"devicetypes": self.KINDS["devicetypes"][:1]})

    def test_a_job_whose_download_failed_is_red_and_says_so(self):
        # The whole call, as a job makes it: never green without the pinned runtime, and no advice to change a pin.
        for reason, listed, status, says in (
                ("the image has no iOS-27-3 and it could not be downloaded, tried 2 times: x", [], 1, "re-run the failed jobs"),
                (None, [], 1, "is not installed"),
                (None, [dict(self.PIN, buildversion="24C60", isAvailable=True)], 1, "pinned is 27.3 (24C64)"),
                (None, [dict(self.PIN, buildversion="24C64", isAvailable=False)], 1, "not available"),
                (None, [dict(self.PIN, buildversion="24C64", isAvailable=True)], 0, "iOS simulator runtime")):
            with self.subTest(reason=reason, listed=listed):
                self.assertEqual(self.main(reason, listed), status)
                self.assertIn(says, self.said)
                self.assertEqual("Update .github/toolchain.json" in self.said, status == 1 and reason is None)

    def test_the_red_first_proof_would_be_red_again(self):
        # Run 52419067954 (29.12.2026): Apple delivered 24C64, the file named 24C69. Its line, word for word.
        self.assertEqual(self.main(None, [dict(self.PIN, buildversion="24C64", isAvailable=True)], build="24C69"), 1)
        self.assertIn("::runtime com.apple.CoreSimulator.SimRuntime.iOS-27-3 is 27.3 (24C64), pinned is 27.3 (24C69). "
                      "Update .github/toolchain.json on purpose.\n", self.said)

    def test_a_simctl_that_hangs_is_red_with_its_reason(self):
        import subprocess
        from unittest import mock

        def hangs(command, **options):
            raise subprocess.TimeoutExpired(command, options["timeout"])
        with mock.patch.object(toolchain.subprocess, "run", hangs), self.assertRaisesRegex(ValueError, "runtimes -j` did not answer within 120 s"):
            toolchain.simctl("runtimes")

    def main(self, reason, listed, build=PIN["build"]):
        import contextlib
        import io
        import json
        import subprocess
        from unittest import mock
        tools = {"xcode": {"app": "/", "version": "27.3", "build": "27C47"}, **self.TOOLS,
                 "runtime": dict(self.PIN, build=build)}

        def run(command, **options):
            said = "Xcode 27.3\nBuild version 27C47\n" if command[0] == "xcodebuild" else json.dumps({"runtimes": listed})
            return subprocess.CompletedProcess(command, 0, said, "")

        out = io.StringIO()
        with mock.patch.object(toolchain.subprocess, "run", run), mock.patch.object(toolchain, "pins", lambda: tools), \
                mock.patch.object(toolchain, "fetch_runtime", lambda pins: reason), contextlib.redirect_stdout(out):
            status = toolchain.main(["xcode", "--runtime"])
        self.said = out.getvalue()
        return status

    def test_every_mac_job_that_builds_or_tests_the_app_sees_to_the_runtime(self):
        # Without it Xcode neither tests on it nor compiles the asset catalogs. The other two: the core package alone (CodeQL) and the
        # capability job, which ran once and never starts again (linux-upload.yml).
        folder = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "workflows")
        without = []
        for name in sorted(os.listdir(folder)):
            with open(os.path.join(folder, name), encoding="utf-8") as f:
                text = f.read()
            self.assertNotIn("downloadPlatform", text, name)  # only toolchain.py, which counts and limits it
            without += [name] * len([line for line in text.splitlines() if line.rstrip().endswith("toolchain.py xcode")])
        self.assertEqual(without, ["codeql.yml", "linux-upload.yml"])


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
