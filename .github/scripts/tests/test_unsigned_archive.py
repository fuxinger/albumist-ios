"""The app of an unsigned archive on its way from the Mac to Linux (unsigned_archive.py; A221 b, E30-156, 24.12.2026)."""
import contextlib
import io
import json
import os
import plistlib
import re
import sys
import tarfile
import tempfile
import unittest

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
        def command(name):
            with open(os.path.join(ROOT, ".github", "workflows", name), encoding="utf-8") as f:
                text = f.read()
            lines = text.split("xcodebuild archive \\\n", 1)[1].split(" > ", 1)[0].split("\\\n")
            return [line.strip() for line in lines if not re.search(r"DEVELOPMENT_TEAM|ALBUMIST_COMMIT|CURRENT_PROJECT_VERSION|-archivePath", line)]
        self.assertEqual(command("mac-proof.yml"), command("testflight.yml"))
        self.assertEqual(len(command("mac-proof.yml")), 7)

    def test_a_refusal_is_red_on_the_command_line(self):
        self.pack()
        with contextlib.redirect_stdout(io.StringIO()) as out:
            code = hand.main(["unpack", self.out, self.target, "--sha256", "0" * 64, "--commit", COMMIT])
        self.assertEqual(code, 1)
        self.assertIn("::error title=Unsigned archive::", out.getvalue())
        with open(os.path.join(self.out, hand.LIST), encoding="utf-8") as f:
            self.assertEqual(len(json.load(f)["files"]), 4)


if __name__ == "__main__":
    unittest.main()
