"""The app of an unsigned archive on its way from the Mac to Linux (unsigned_archive.py; A221 b, E30-156, 24.12.2026)."""
import contextlib
import io
import json
import os
import plistlib
import re
import shlex
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unittest
import unittest.mock

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import unsigned_archive as hand  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
COMMIT = "a" * 40


def write(path, data=b"x", mode=0o644):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(data)
    os.chmod(path, mode)


class HandOverTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = folder.name
        self.archive = os.path.join(self.root, "A.xcarchive")
        self.app = os.path.join(self.archive, "Products", "Applications", "Albumist.app")
        write(os.path.join(self.app, "Albumist"), b"code", 0o755)
        write(os.path.join(self.app, "de.lproj", "Größe.strings"), b"text")
        write(os.path.join(self.app, "empty"), b"")
        write(os.path.join(self.archive, "Info.plist"), plistlib.dumps({"ApplicationProperties": {"Team": ""}}))
        self.symbols = os.path.join(self.root, "Symbols")
        write(os.path.join(self.symbols, "ABC.symbols"), b"names")
        self.out = os.path.join(self.root, "out")
        self.target = os.path.join(self.root, "target")

    def pack(self, symbols=True):
        with contextlib.redirect_stdout(io.StringIO()):
            return hand.pack(self.archive, self.out, COMMIT, self.symbols if symbols else None)

    def unpack(self, name, commit=COMMIT):
        with contextlib.redirect_stdout(io.StringIO()):
            return hand.unpack(self.out, self.target, name, commit)

    def refused(self, name, words):
        with self.assertRaisesRegex(hand.Refused, words):
            self.unpack(name)
        self.assertFalse(os.path.exists(self.target) and os.listdir(self.target))

    def retar(self, *members, keep=True):
        """app.tar once more with other members behind (or instead of) its own."""
        path = os.path.join(self.out, hand.TAR)
        with tarfile.open(path) as tar:
            old = [(m, tar.extractfile(m).read()) for m in tar] if keep else []
        with tarfile.open(path, "w") as tar:
            for info, data in old + list(members):
                tar.addfile(info, io.BytesIO(data))

    def member(self, name, data=b"code", mode=0o755, kind=tarfile.REGTYPE):
        info = tarfile.TarInfo(name)
        info.size, info.mode, info.type = len(data) if kind == tarfile.REGTYPE else 0, mode, kind
        info.linkname = "/etc/passwd" if kind != tarfile.REGTYPE else ""
        return info, data

    def test_every_file_arrives_as_the_mac_wrote_it(self):
        files = self.unpack(self.pack())
        self.assertEqual(sorted(files), ["Payload/Albumist.app/Albumist", "Payload/Albumist.app/de.lproj/Größe.strings",
                                         "Payload/Albumist.app/empty", "Symbols/ABC.symbols"])
        binary = os.path.join(self.target, "Payload", "Albumist.app", "Albumist")
        with open(binary, "rb") as f:
            self.assertEqual(f.read(), b"code")
        self.assertTrue(os.access(binary, os.X_OK))
        self.assertFalse(os.stat(os.path.join(self.target, "Payload/Albumist.app/empty")).st_mode & 0o111)

    def test_without_symbols(self):
        self.assertFalse([path for path in self.unpack(self.pack(symbols=False)) if path.startswith("Symbols")])

    def test_another_list_is_refused(self):
        self.pack()
        self.refused("0" * 64, "SHA-256")

    def test_an_empty_checksum_is_no_checksum_given(self):
        """linux-upload.yml hands on its input as it is; left out by accident it must not switch the check off."""
        self.pack()
        self.refused("", "SHA-256")

    def test_the_app_of_another_commit_is_refused(self):
        with self.assertRaisesRegex(hand.Refused, "built from aaa"):
            self.unpack(self.pack(), commit="b" * 40)
        self.assertFalse(os.path.exists(self.target))

    def test_a_changed_file_is_refused(self):
        name = self.pack()
        self.retar(self.member("Payload/Albumist.app/Albumist", b"evil"), keep=False)
        self.refused(name, "not the file in the list")

    def test_a_file_that_is_missing_extra_or_twice_is_refused(self):
        name = self.pack()
        self.retar(self.member("Payload/Albumist.app/Albumist"), keep=False)
        self.refused(name, "3 files are missing")
        self.pack()
        self.retar(self.member("Payload/Albumist.app/more"))
        self.refused(name, "not in the list")
        self.pack()
        self.retar(self.member("Payload/Albumist.app/Albumist"))
        self.refused(name, "there twice")

    def test_links_and_paths_outside_are_refused(self):
        name = self.pack()
        for path, kind in (("../out", tarfile.REGTYPE), ("/tmp/out", tarfile.REGTYPE), ("Payload/../../out", tarfile.REGTYPE),
                           ("Payload/Albumist.app/Albumist", tarfile.SYMTYPE), ("Payload/Albumist.app/Albumist", tarfile.LNKTYPE)):
            with self.subTest(path=path, kind=kind):
                self.retar(self.member(path, kind=kind), keep=False)
                self.refused(name, "no plain file inside the app")

    def test_a_full_target_is_left_alone(self):
        name = self.pack()
        write(os.path.join(self.target, "mine"))
        with self.assertRaisesRegex(hand.Refused, "not empty"):
            self.unpack(name)
        self.assertEqual(os.listdir(self.target), ["mine"])

    def test_the_mac_hands_out_no_team_no_profile_and_no_link(self):
        cases = {
            "names a Team": lambda: write(os.path.join(self.archive, "Info.plist"),
                                          plistlib.dumps({"ApplicationProperties": {"Team": "ABCDE12345"}})),
            "embedded.mobileprovision": lambda: write(os.path.join(self.app, "embedded.mobileprovision")),
            "PlugIns/AlbumistWidget.appex/embedded.mobileprovision": lambda: write(
                os.path.join(self.app, "PlugIns", "AlbumistWidget.appex", "embedded.mobileprovision")),
            "PlugIns/AlbumistWidget.appex/_CodeSignature": lambda: write(
                os.path.join(self.app, "PlugIns", "AlbumistWidget.appex", "_CodeSignature", "CodeResources")),
            "is a link": lambda: os.symlink("/etc/passwd", os.path.join(self.app, "link")),
        }
        for words, spoil in cases.items():
            with self.subTest(words):
                self.setUp()
                spoil()
                with self.assertRaisesRegex(hand.Refused, words):
                    self.pack()

    def test_the_mac_builds_as_the_upload_does(self):
        # testflight.yml archives without a signature too and signs at the export; only team, commit and number are its own.
        with open(os.path.join(ROOT, ".github", "workflows", "testflight.yml"), encoding="utf-8") as f:
            text = f.read()
        self.assertEqual(text.count("xcodebuild archive \\\n"), 1)
        lines = "xcodebuild archive " + text.split("xcodebuild archive \\\n", 1)[1].split(" > ", 1)[0].replace("\\\n", " ")
        theirs = shlex.split(lines)
        at = theirs.index("-archivePath")
        self.assertEqual(theirs.pop(at + 1), "$ARCHIVE")
        theirs.pop(at)
        own = {"DEVELOPMENT_TEAM", "ALBUMIST_COMMIT", "CURRENT_PROJECT_VERSION", "ALBUMIST_OWN_BUILD"}
        self.assertEqual({word.split("=")[0] for word in theirs} & own, own)
        self.assertEqual([word for word in theirs if word.split("=")[0] not in own], list(hand.ARCHIVE))
        # Both build Fuchs' own app with the big self-test; the Mac also builds for testers, without it (test_owner_build.py).
        self.assertIn("ALBUMIST_OWN_BUILD=$OWN_BUILD", theirs)
        self.assertEqual(hand.OWN_BUILD, ("ALBUMIST_OWN_BUILD=ALBUMIST_OWNER",))
        self.assertEqual(hand.PLACEHOLDERS, ("ALBUMIST_COMMIT=unsigned", "CURRENT_PROJECT_VERSION=1"))
        # linux_upload.py asks for exactly that placeholder before it writes the real commit.
        with open(os.path.join(ROOT, ".github", "scripts", "linux_upload.py"), encoding="utf-8") as f:
            self.assertIn('before.get("AlbumistCommit") != "unsigned"', f.read())

    def test_a_refusal_is_red_on_the_command_line(self):
        self.pack()
        with contextlib.redirect_stdout(io.StringIO()) as out:
            code = hand.main(["unpack", self.out, self.target, "--sha256", "0" * 64, "--commit", COMMIT])
        self.assertEqual(code, 1)
        self.assertIn("::error title=Unsigned archive::", out.getvalue())
        with open(os.path.join(self.out, hand.LIST), encoding="utf-8") as f:
            self.assertEqual(len(json.load(f)["files"]), 4)


class BuildTests(unittest.TestCase):
    """`build` (A221 c): the archive on the Mac that has just tested the app, with a stand-in for every program it calls."""

    # The last lines of a real archive (mac-proof.yml, run 51637894518, 24.12.2026) and of a red one (compiler error).
    GREEN = "note: Building targets in dependency order\nwarning: x\n** ARCHIVE SUCCEEDED **\n"
    RED = "/x/A.swift:1:1: error: cannot find 'y' in scope\nThe following build commands failed:\n** ARCHIVE FAILED **\n"

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root, self.ran = folder.name, []
        self.enterContext(unittest.mock.patch.dict(os.environ, {"RUNNER_TEMP": self.root}))
        self.out = os.path.join(self.root, "handover")

    def program(self, archive=0, symbols=0, leaves=True, symbol_data=b"names"):
        def run(command, cwd=None, check=False, **_):
            self.ran.append((command, cwd))
            code, text = 0, ""
            if command[0] == "xcodebuild":
                code, text = archive, self.RED if archive else self.GREEN
                if leaves:
                    at = command[command.index("-archivePath") + 1]
                    write(os.path.join(at, "Products", "Applications", "Albumist.app", "Albumist"), b"code", 0o755)
                    write(os.path.join(at, "Info.plist"), plistlib.dumps({"ApplicationProperties": {}}))
            elif command[:2] == ["xcrun", "symbols"]:
                code = symbols
                if not symbols and symbol_data is not None:
                    write(os.path.join(command[command.index("-symbolsPackageDir") + 1], "ABC.symbols"), symbol_data)
            if check and code:
                raise subprocess.CalledProcessError(code, command)
            return subprocess.CompletedProcess(command, code, stdout=text)
        return run

    def build(self, tell=False, **kinds):
        with contextlib.redirect_stdout(io.StringIO()) as out:
            try:
                hand.build(self.out, COMMIT, tell, run=self.program(**kinds))
                return "", out.getvalue()
            except Exception as error:  # noqa: BLE001 - what main() reports
                return f"{type(error).__name__}: {error}", out.getvalue()

    def test_a_fresh_working_copy_of_the_tested_commit(self):
        error, said = self.build()
        self.assertEqual(error, "")
        tree = os.path.join(self.root, "archive-tree")
        self.assertEqual(self.ran[0], (["git", "worktree", "add", "--quiet", "--detach", tree, COMMIT], None))
        self.assertEqual(self.ran[1], (["xcodegen", "generate", "--quiet"], os.path.join(tree, "App")))
        command, cwd = self.ran[2]
        self.assertEqual((command[:len(hand.ARCHIVE)], cwd), (list(hand.ARCHIVE), os.path.join(tree, "App")))
        self.assertNotRegex(" ".join(command), "DEVELOPMENT_TEAM|allowProvisioningUpdates")
        self.assertIn("** ARCHIVE SUCCEEDED **", said)
        self.assertRegex(said, r"ARCHIVE_READY after \d+\.\d min")
        # Linux takes it for exactly this commit.
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(sorted(hand.unpack(self.out, os.path.join(self.root, "t"), None, COMMIT)),
                             ["Payload/Albumist.app/Albumist", "Symbols/ABC.symbols"])
            with self.assertRaisesRegex(hand.Refused, "built from aaa"):
                hand.unpack(self.out, os.path.join(self.root, "u"), None, "b" * 40)

    def test_a_red_archive_leaves_nothing_to_upload(self):
        error, said = self.build(archive=65)
        self.assertEqual(error, "Refused: xcodebuild archive ended with 65")
        self.assertIn("error: cannot find 'y' in scope", said)
        self.assertFalse(os.path.exists(self.out))

    def test_green_without_an_app_is_red(self):
        self.assertTrue(self.build(leaves=False)[0])
        self.assertFalse(os.path.exists(os.path.join(self.out, hand.LIST)))

    def test_a_failed_symbol_export_is_reported(self):
        error, said = self.build(symbols=1)
        self.assertIn("xcrun symbols failed", error)
        self.assertNotIn("ARCHIVE_READY", said)

    def test_no_reusable_archive_without_symbols(self):
        # ui.yml publishes a successful build for seven days. That name alone prevents another Mac from replacing it.
        for code, data in ((1, None), (0, None), (0, b"")):
            with self.subTest(code=code, data=data):
                error, said = self.build(symbols=code, symbol_data=data)
                self.assertIn("** ARCHIVE SUCCEEDED **", said)
                self.assertNotIn("ARCHIVE_READY", said)
                self.assertIn("Refused:", error)
                self.assertFalse(os.path.exists(self.out))

    def test_only_the_proof_tells_what_is_in_it(self):
        self.build()
        self.assertFalse([command for command, _ in self.ran if "dwarfdump" in command])
        self.ran.clear()
        shutil.rmtree(self.out)
        self.build(tell=True)
        self.assertTrue([command for command, _ in self.ran if "dwarfdump" in command])


if __name__ == "__main__":
    unittest.main()
