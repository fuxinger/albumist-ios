"""The keychain proof (keychain_proof.py, mac-proof.yml, mode keychain; A173, 22.12.2026): the memory of Albumist's own albums
must outlive the app. The verdict says so only when every item is there with its own bytes and the app was surely deleted."""
import json
import os
import sys
import tempfile
import unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
import keychain_proof  # noqa: E402

FILLED = keychain_proof.fields("KEYCHAIN_PROOF fill items=500 bytes=2600 ok=500 ms=938 over=50 over_ms=190 removed=1")
READ = "KEYCHAIN_PROOF read answered=1 listed={n} whole={n} list_ms=80 read_ms=92 file={own} default={own}"


def line(n=keychain_proof.ITEMS, own=0):
    return keychain_proof.fields(READ.format(n=n, own=own))


class Verdict(unittest.TestCase):
    def test_every_item_outlived_the_app(self):
        self.assertEqual(keychain_proof.verdict(FILLED, line(own=1), line(own=0)), [])

    def test_anything_missing_or_unclear_is_a_failure(self):
        good = line(own=1)
        for name, before, after in [
            ("nothing left", good, line(n=0)), ("one item lost", good, line(n=keychain_proof.ITEMS - 1)),
            ("no answer after", good, {}), ("no answer before", {}, line()),
            ("never written", line(n=0, own=1), line(n=0)), ("the app was not deleted", good, line(own=1)),
            ("the mark was never made", line(own=0), line()), ("other bytes", good, {**line(), "whole": "499"}),
        ]:
            with self.subTest(name):
                self.assertNotEqual(keychain_proof.verdict(FILLED, before, after), [])
        for name, filled in [("no answer to fill", {}), ("one refused", {**FILLED, "ok": "499"}), ("not written over", {**FILLED, "over": "49"}),
                             ("not removed", {**FILLED, "removed": "0"})]:
            with self.subTest(name):
                self.assertNotEqual(keychain_proof.verdict(filled, good, line()), [])

    def test_the_app_prints_the_fields_the_verdict_reads(self):
        with open(os.path.join(ROOT, keychain_proof.SOURCES[0]), encoding="utf-8") as f:
            source = f.read()
        for word in (" ok=", "over=", "removed=", "listed=", "whole=", "file=", "default="):
            with self.subTest(word):
                self.assertIn(word, source)


class Box(unittest.TestCase):
    def test_the_box_is_signed_and_is_never_part_of_the_app(self):
        with tempfile.TemporaryDirectory() as folder:
            keychain_proof.make(folder)
            # The app's own keychain calls are in it, not a copy of them that could go another way.
            for name in ("KeychainProof.swift", "AlbumMemoryItems.swift"):
                self.assertTrue(os.path.exists(os.path.join(folder, name)), name)
            with open(os.path.join(folder, "project.yml"), encoding="utf-8") as f:
                target = json.load(f)["targets"]["KeychainProof"]
        settings = target["settings"]["base"]
        self.assertEqual((settings["CODE_SIGNING_ALLOWED"], settings["CODE_SIGN_IDENTITY"]), (True, "-"))
        self.assertIn("keychain-access-groups", target["entitlements"]["properties"])
        self.assertNotEqual(settings["PRODUCT_BUNDLE_IDENTIFIER"], "app.albumist.ios")
        with open(os.path.join(ROOT, "App", "project.yml"), encoding="utf-8") as f:
            self.assertNotIn("keychain-proof", f.read())

    def test_the_job_runs_only_in_its_mode_and_never_builds_unsigned(self):
        import yaml
        with open(os.path.join(ROOT, ".github", "workflows", "mac-proof.yml"), encoding="utf-8") as f:
            jobs = yaml.safe_load(f)["jobs"]
        job = jobs["keychain"]
        self.assertEqual(job["if"], "${{ !cancelled() && inputs.mode == 'keychain' }}")
        self.assertNotIn("permissions", job)
        self.assertNotIn("CODE_SIGNING_ALLOWED=NO", json.dumps(job))
        self.assertIn("inputs.mode != 'keychain'", jobs["proof"]["if"])


if __name__ == "__main__":
    unittest.main()
