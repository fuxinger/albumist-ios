"""app_right.py (E30-176): the app's own right into an archive, and switched on at Apple by Xcode's export. The Mac's tools are stand-ins
that do what the real ones do with the files; the first real run is the by-hand job itself (docs/TESTFLIGHT.md)."""
import contextlib
import io
import os
import plistlib
import sys
import tempfile
import unittest
import zipfile
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
sys.path.insert(0, os.path.dirname(HERE))
import app_right as right  # noqa: E402
import linux_upload  # noqa: E402

TEAM = "ABCDE12345"
WANTED = linux_upload.SWITCHED_ON
XCODES = {"application-identifier": f"{TEAM}.{right.BUNDLE}", "beta-reports-active": True}


class Mac:
    """codesign, xcodegen, xcodebuild, ditto and security as far as the script uses them; the signature is a file beside the program."""

    def __init__(self):
        self.calls, self.fail, self.says, self.errors, self.loses = [], None, b"", b"", False
        self.exported = {**XCODES, **WANTED}
        self.profile = {**XCODES, **WANTED}

    @staticmethod
    def write(path, value):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as f:
            plistlib.dump(value, f)

    def run(self, command, cwd=None, capture_output=True, check=False, timeout=None):
        self.calls.append(command)
        assert timeout, "every command has a limit"
        name = "export" if "-exportArchive" in command else command[1] if command[0] == "xcodebuild" else command[0]
        if self.fail == name:
            return mock.Mock(returncode=65, stdout=self.says, stderr=self.errors)
        out = getattr(self, name)(command, cwd) or b""
        return mock.Mock(returncode=0, stdout=out, stderr=b"")

    def xcodegen(self, command, cwd):
        assert os.path.exists(os.path.join(cwd, "project.yml"))

    def archive(self, command, cwd):
        self.write(os.path.join(command[command.index("-archivePath") + 1], "Products", "Applications", "Albumist.app", "Info.plist"), {})

    def codesign(self, command, cwd):
        signature = os.path.join(command[-1], "signature")
        if "--sign" in command:
            with open(command[command.index("--entitlements") + 1], "rb") as f:
                self.write(signature, {} if self.loses else plistlib.load(f))
            return None
        with open(signature, "rb") as f:
            return f.read()

    def export_app(self, folder):
        self.write(os.path.join(folder, "Payload", "Albumist.app", "signature"), self.exported)
        self.write(os.path.join(folder, "Payload", "Albumist.app", "embedded.mobileprovision"), {"Entitlements": self.profile})

    def export(self, command, cwd):
        out = command[command.index("-exportPath") + 1]
        with tempfile.TemporaryDirectory() as folder:
            self.export_app(folder)
            os.makedirs(out)
            with zipfile.ZipFile(os.path.join(out, "Albumist.ipa"), "w") as z:
                for name in ("signature", "embedded.mobileprovision"):
                    z.write(os.path.join(folder, "Payload", "Albumist.app", name), f"Payload/Albumist.app/{name}")

    def ditto(self, command, cwd):
        with zipfile.ZipFile(command[-2]) as z:
            z.extractall(command[-1])

    def security(self, command, cwd):
        with open(command[-1], "rb") as f:
            return f.read()


class RightTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder, self.mac = folder.name, Mac()
        self.enterContext(mock.patch.object(right.subprocess, "run", self.mac.run))
        self.enterContext(mock.patch.dict(os.environ, {"TEAM_ID": TEAM, "KEY_PATH": "/k", "KEY_ID": "K", "ISSUER_ID": "I"}))

    def main(self, *arguments):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = right.main(list(arguments))
        self.assertNotIn(TEAM, out.getvalue())
        return code, out.getvalue()

    def archive(self):
        path = os.path.join(self.folder, "Albumist.xcarchive")
        self.mac.archive(["-archivePath", path], None)
        return path

    def rights(self, asked=WANTED):
        path = os.path.join(self.folder, "asks.entitlements")
        with open(path, "wb") as f:
            plistlib.dump(asked, f)
        return path

    def test_an_app_that_asks_for_nothing_stays_untouched(self):
        code, out = self.main("embed", self.archive(), os.path.join(self.folder, "none"))
        self.assertEqual((code, self.mac.calls), (0, []))
        self.assertIn("asks for no right", out)

    def test_the_archive_names_the_right_and_is_read_again(self):
        code, out = self.main("embed", self.archive(), self.rights())
        self.assertEqual(code, 0, out)
        self.assertIn("com.apple.developer.background-tasks.continued-processing.inference", out)
        self.assertEqual([c[:4] for c in self.mac.calls], [("codesign", "--force", "--sign", "-"), ("codesign", "--display", "--entitlements", "-")])
        self.mac.loses = True
        code, out = self.main("embed", self.archive(), self.rights())
        self.assertEqual(code, 1)
        self.assertIn("::error title=Right of the app::the archive names []", out)

    def test_a_right_that_nobody_allowed_never_gets_into_the_archive(self):
        # Xcode's export would switch it on at Apple by itself.
        for asked in ({**WANTED, "com.apple.developer.healthkit": True}, dict.fromkeys(WANTED, 1)):
            with self.subTest(asked):
                code, out = self.main("embed", self.archive(), self.rights(asked))
                self.assertEqual((code, self.mac.calls), (1, []))
                self.assertIn("which nobody allowed to switch on at Apple", out)

    def test_a_second_program_never_goes_the_mac_way(self):
        """E30-181: Xcode's export would make an identifier and a profile for it by itself, and a build for testers, which only this way
        makes, must not hold the widget of Fuchs' builds. Also an empty one, whatever the app asks for."""
        for name in ("PlugIns/AlbumistWidget.appex", "PlugIns/Other.appex", "Extensions/Other.appex", "Watch/Albumist.app", "AppClips/Clip.APP"):
            for rights in (os.path.join(self.folder, "none"), self.rights()):
                with self.subTest(name, rights=rights):
                    archive = self.archive()
                    inside = os.path.join(right.find_app(archive), name)
                    os.makedirs(inside)
                    code, out = self.main("embed", archive, rights)
                    self.assertEqual((code, self.mac.calls), (1, []))
                    self.assertIn(f"::error title=Right of the app::{name} is in the app: an app with an extension goes up from Linux only", out)
                    os.removedirs(inside)

    def test_no_mac_is_asked_for_an_app_with_an_extension(self):
        """The hand-over from Linux (second check of A213, M3): red at once instead of an archive that `embed` refuses."""
        import yaml
        path = os.path.join(ROOT, "App", "project.yml")
        with open(path, encoding="utf-8") as f:
            text = f.read()
        kinds = {name: target["type"] for name, target in yaml.safe_load(text)["targets"].items()}
        found = right.extensions(text)
        self.assertEqual(found, [name for name, kind in kinds.items() if kind != "application" and not kind.startswith("bundle.")])
        # The widget itself may go the Mac's way once its rights lie in the repository (test_shared_folder.py); any other program never.
        ready = os.path.exists(os.path.join(ROOT, "App", right.WIDGET_RIGHTS))
        code, out = self.main("no-extension", path, "sign")
        self.assertEqual(code, 1 if [name for name in found if name != "AlbumistWidget" or not ready] else 0)
        for kind, red in (("app-extension", 1), ("extensionkit-extension", 1), ("application.on-demand-install-capable", 1), ("bundle.unit-test", 0)):
            with self.subTest(kind):
                other = os.path.join(self.folder, "project.yml")
                with open(other, "w", encoding="utf-8") as f:
                    f.write(f"targets:\n  Albumist:\n    type: application\n    platform: iOS\n  More:\n    type: {kind}\n")
                code, out = self.main("no-extension", other, "sign, keys")
                self.assertEqual(code, red)
                if red:
                    self.assertIn("Linux did not upload this build (sign, keys), and no Mac may: the app holds the extension More.", out)
        self.assertEqual(self.mac.calls, [])

    def test_every_tool_says_why_it_failed(self):
        """Only Xcode writes "error:" before its reasons (second check, M1)."""
        for reason in ("/tmp/Albumist.app: resource fork, Finder information, or similar detritus not allowed",
                       "/tmp/Albumist.app: code object is not signed at all\nIn subcomponent: /tmp/Albumist.app/Small.bundle",
                       "/tmp/Albumist.app: bundle format unrecognized, invalid, or unsuitable"):
            with self.subTest(reason):
                self.mac.fail, self.mac.errors = "codesign", reason.encode()
                code, out = self.main("embed", self.archive(), self.rights())
                self.assertEqual(code, 1)
                self.assertEqual(out, reason + "\n::error title=Right of the app::codesign ended with 65\n")

    def test_a_failed_look_into_the_profile_shows_none_of_it(self):
        small = os.path.join(self.folder, "small")
        self.assertEqual(self.main("archive", small)[0], 0)
        self.mac.fail, self.mac.says, self.mac.errors = "security", b"<key>TeamName</key>\n<string>Erika Muster</string>", b"security: cannot decode"
        code, out = self.main("export", small)
        self.assertEqual((code, out), (1, "security: cannot decode\n::error title=Right of the app::security ended with 65\n"))

    def test_the_upload_step_shows_its_lines_without_names(self):
        log = os.path.join(self.folder, "upload-log.txt")
        with open(log, "wb") as f:
            f.write(b"2026-12-28 Progress 47%: Upload succeeded.\nUploaded Albumist\nnote: Erika\n\xff\n** EXPORT SUCCEEDED **\n"
                    b"error: exportArchive No signing certificate matching 'Apple Distribution: Erika O'Muster (" + TEAM.encode() + b")' found\n"
                    b"error: exportArchive \xe2\x80\x98Erika Muster\xe2\x80\x99 isn't on 'app.albumist.ios', doesn't help\n"
                    b"error: exportArchive Revoke Apple Distribution: Erika Muster first\n")
        code, out = self.main("told", log)
        self.assertEqual((code, out.splitlines()), (0, [
            "2026-12-28 Progress 47%: Upload succeeded.", "Uploaded Albumist", "** EXPORT SUCCEEDED **",
            'error: exportArchive No signing certificate matching "<name>" found',
            "error: exportArchive \"<name>\" isn't on 'app.albumist.ios', doesn't help",
            "error: exportArchive Revoke Apple Distribution: <name>"]))

    def test_switched_on_by_an_export_of_albumists_identifier(self):
        small = os.path.join(self.folder, "small")
        self.assertEqual(self.main("archive", small)[0], 0)
        code, out = self.main("export", small)
        self.assertEqual(code, 0, out)
        self.assertIn("RIGHT switched on for app.albumist.ios", out)
        command = next(c for c in self.mac.calls if "archive" in c)
        # The real archive's own switches, and no key before the export.
        self.assertEqual(command[:len(right.ARCHIVE)], right.ARCHIVE)
        self.assertNotIn("-allowProvisioningUpdates", command)
        with open(os.path.join(small, "ExportOptions.plist"), "rb") as f:
            self.assertEqual(plistlib.load(f), {"method": "app-store-connect", "destination": "export", "signingStyle": "automatic", "teamID": TEAM})
        base = right.project()["targets"]["Albumist"]["settings"]["base"]
        self.assertEqual((base["PRODUCT_BUNDLE_IDENTIFIER"], base["CODE_SIGN_ENTITLEMENTS"]), ("app.albumist.ios", "Small.entitlements"))

    def test_an_export_without_the_right_or_of_another_app_is_red(self):
        for where, value, words in (("exported", XCODES, "the signature of Xcode's export does not give com.apple"),
                                    ("profile", XCODES, "the profile of Xcode's export does not give com.apple"),
                                    ("profile", {**WANTED, "application-identifier": f"{TEAM}.*"}, "the profile is not for app.albumist.ios")):
            with self.subTest(words), tempfile.TemporaryDirectory() as folder:
                self.mac.exported = self.mac.profile = {**XCODES, **WANTED}
                setattr(self.mac, where, value)
                small = os.path.join(folder, "small")
                self.assertEqual(self.main("archive", small)[0], 0)
                code, out = self.main("export", small)
                self.assertEqual(code, 1)
                self.assertIn(words, out)

    def test_what_xcode_says_reaches_the_public_log_without_names(self):
        self.mac.says = (f'2026-12-28 note: something about {TEAM}\n'
                         f'error: exportArchive Team "Erika Muster" ({TEAM}) of erika@muster.example does not have permission\n'
                         'error: exportArchive “Apple Distribution: Erika Muster” is not there\n'
                         'error: exportArchive Provisioning profile "iOS Team Store Provisioning Profile: app.albumist.ios" doesn\'t include the '
                         '"com.apple.developer.x" entitlement.\n** EXPORT FAILED **\n').encode()
        small = os.path.join(self.folder, "small")
        self.assertEqual(self.main("archive", small)[0], 0)
        self.mac.fail = "export"
        code, out = self.main("export", small)
        self.assertEqual(code, 1)
        for private in ("Erika", "muster", "note:"):
            self.assertNotIn(private, out)
        for told in ('Team "<name>" (<team>) of <mail>', 'Provisioning Profile: app.albumist.ios" doesn\'t include the "com.apple.developer.x"',
                     "** EXPORT FAILED **", "::error title=Right of the app::xcodebuild -exportArchive ended with 65"):
            self.assertIn(told, out)

    def test_a_command_that_takes_too_long_is_red_and_names_no_team(self):
        def slow(command, **more):
            raise right.subprocess.TimeoutExpired(command, more["timeout"])
        with mock.patch.object(right.subprocess, "run", slow):
            code, out = self.main("export", self.folder)
        self.assertEqual(code, 1)
        self.assertIn("xcodebuild took too long", out)


class WorkflowTests(unittest.TestCase):
    def test_the_mac_way_puts_the_rights_into_the_archive_before_the_key_is_there(self):
        import yaml
        with open(os.path.join(ROOT, ".github", "workflows", "testflight.yml"), encoding="utf-8") as f:
            steps = yaml.safe_load(f)["jobs"]["release"]["steps"]
        names = [step.get("name") for step in steps]
        at = names.index("Rights of the app into the archive")
        self.assertEqual(steps[at]["run"], 'python3 .github/scripts/app_right.py embed "$ARCHIVE" App/Signing/Albumist.entitlements '
                                            "App/Signing/AlbumistWidget.entitlements")
        self.assertEqual(steps[at]["if"], steps[at - 1]["if"])
        self.assertNotIn("continue-on-error", steps[at])
        # The address of the inbox goes into the app (owner_build.py stamp): after the signature it would break it.
        self.assertEqual(names[at - 2:at], ["Archive of the tested commit", "Big self-test only in the owner's builds"])
        self.assertLess(at, names.index("App Store Connect key"))

    def test_the_project_the_file_and_the_scripts_mean_the_same_right(self):
        """Renamed in one place only, the app would ship without its right, and nobody would say so (second check, K3)."""
        import yaml
        with open(os.path.join(ROOT, "App", "project.yml"), encoding="utf-8") as f:
            named = yaml.safe_load(f)["targets"]["Albumist"]["settings"]["base"].get("CODE_SIGN_ENTITLEMENTS")
        signing = os.path.join(ROOT, "App", "Signing")
        there = os.listdir(signing) if os.path.isdir(signing) else []
        if named is None and not there:
            return  # the app asks for nothing
        shared = "AlbumistWidget.entitlements" in there  # E30-178: then both programs name the folder, else neither does
        self.assertEqual((named, sorted(there)), ("Signing/Albumist.entitlements", ["Albumist.entitlements"] + ["AlbumistWidget.entitlements"] * shared))
        self.assertTrue(os.path.samefile(os.path.join(ROOT, "App", named), linux_upload.RIGHTS_FILE))
        with open(linux_upload.RIGHTS_FILE, "rb") as f:
            self.assertEqual(plistlib.load(f), linux_upload.MAY_ASK[linux_upload.BUNDLE] if shared else linux_upload.SWITCHED_ON)
        if shared:
            with open(linux_upload.WIDGET_RIGHTS_FILE, "rb") as f:
                self.assertEqual(plistlib.load(f), linux_upload.MAY_ASK[linux_upload.WIDGET])


if __name__ == "__main__":
    unittest.main()
