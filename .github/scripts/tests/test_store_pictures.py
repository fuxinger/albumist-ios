"""The App Store pictures' tools (A83): tools/store_photos.py (free photos, licence on record) and
tools/store_frames.py (sentence and frame). Green and red cases, no network, no browser."""
import hashlib
import json
import os
import re
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools"))
import store_frames  # noqa: E402
import store_photos  # noqa: E402

try:
    import PIL  # noqa: F401
    HAVE_PIL = True
except ImportError:   # CI's job "CI scripts" has no Pillow; store-frames.yml runs these tests with it
    HAVE_PIL = False


def meta(**values):
    return {"extmetadata": {key: {"value": value} for key, value in values.items()}}


class LicenceTests(unittest.TestCase):
    def test_cc0_and_public_domain_are_taken(self):
        self.assertEqual(store_photos.licence_of(meta(License="cc0", LicenseShortName="CC0"))["licence"], "CC0")
        taken = store_photos.licence_of(meta(License="pd", LicenseShortName="Public domain", GPSLatitude="64.1", GPSLongitude="-21.9"))
        self.assertEqual((taken["licence"], taken["lat"], taken["lon"]), ("Public domain", 64.1, -21.9))

    def test_other_licences_and_restrictions_are_not(self):
        self.assertIsNone(store_photos.licence_of(meta(License="cc-by-sa-4.0", LicenseShortName="CC BY-SA 4.0")))
        self.assertIsNone(store_photos.licence_of(meta(License="cc-by-4.0", LicenseShortName="CC BY 4.0")))
        self.assertIsNone(store_photos.licence_of(meta()))
        # Personality rights or a trademark on a free photo: not taken either.
        self.assertIsNone(store_photos.licence_of(meta(License="cc0", LicenseShortName="CC0", Restrictions="personality")))
        self.assertIsNone(store_photos.licence_of(meta(License="cc0", LicenseShortName="CC0", Restrictions="trademarked")))


class CheckTests(unittest.TestCase):
    def folder(self, files: dict, licences: list) -> Path:
        directory = Path(tempfile.mkdtemp())
        for name, data in files.items():
            (directory / name).write_bytes(data)
        (directory / "LICENSES.json").write_text(json.dumps(licences))
        return directory

    @staticmethod
    def entry(name, data, licence="CC0"):
        return {"file": name, "licence": licence, "sha256": hashlib.sha256(data).hexdigest(),
                "source": f"https://commons.wikimedia.org/wiki/File:{name}"}

    def test_green(self):
        self.assertEqual(store_photos.check(self.folder({"a-01.jpg": b"a"}, [self.entry("a-01.jpg", b"a")])), [])

    def test_red(self):
        cases = {
            "no licence entry": ({"a-01.jpg": b"a", "a-02.jpg": b"b"}, [self.entry("a-01.jpg", b"a")]),
            "differs from the one": ({"a-01.jpg": b"changed"}, [self.entry("a-01.jpg", b"a")]),
            "is not CC0": ({"a-01.jpg": b"a"}, [self.entry("a-01.jpg", b"a", "CC BY-SA 4.0")]),
            "file is missing": ({}, [self.entry("a-01.jpg", b"a")]),
            "listed twice": ({"a-01.jpg": b"a"}, [self.entry("a-01.jpg", b"a"), self.entry("a-01.jpg", b"a")]),
        }
        for problem, (files, licences) in cases.items():
            with self.subTest(problem):
                found = store_photos.check(self.folder(files, licences))
                self.assertTrue(any(problem in line for line in found), found)

    def test_the_repository_photos_are_listed(self):
        # The list itself is a normal Git file (the photos are in LFS): every entry is free.
        licences = json.loads((ROOT / "design/store-photos/photos/LICENSES.json").read_text())
        self.assertGreaterEqual(len(licences), 140)
        for entry in licences:
            self.assertIn(entry["licence"].lower(), store_photos.ALLOWED, entry["file"])


class FrameTests(unittest.TestCase):
    def test_sentences_are_the_plans(self):
        plan = (ROOT / "docs/launch/SCREENSHOTS_VIDEO_PLAN.md").read_text()
        rows = {m.group(1): (m.group(2).strip(), m.group(3).strip())
                for m in re.finditer(r"^\| (\d) \| ([^|]+) \| ([^|]+) \|", plan, re.M)}
        sentences = json.loads(store_frames.SENTENCES.read_text())["motifs"]
        self.assertEqual(sorted(sentences), sorted(rows))
        for motif, (de, en) in rows.items():
            with self.subTest(motif=motif):
                self.assertEqual(sentences[motif]["de"].replace("\n", " "), de)
                self.assertEqual(sentences[motif]["en"].replace("\n", " "), en)

    def test_names(self):
        for name in ["1-suggestions-de-1206x2622.png", "7-analysis-running-en-1320x2868.png", "3-x-de-1206x2622.jpg"]:
            self.assertIsNotNone(store_frames.NAME.match(name), name)
        for name in ["suggestions-de.png", "1-suggestions-fr-1206x2622.png", "1-suggestions-de-1206x2622.gif"]:
            self.assertIsNone(store_frames.NAME.match(name), name)

    @unittest.skipUnless(HAVE_PIL, "Pillow: run by store-frames.yml before it frames")
    def test_the_screen_of_a_bezel_is_its_transparent_middle(self):
        from PIL import Image, ImageDraw
        bezel = Image.new("RGBA", (200, 400), (0, 0, 0, 0))
        draw = ImageDraw.Draw(bezel)
        draw.rounded_rectangle((10, 10, 189, 389), radius=30, fill=(20, 20, 20, 255))
        draw.rectangle((20, 22, 179, 377), fill=(0, 0, 0, 0))
        path = Path(tempfile.mkdtemp()) / "bezel.png"
        bezel.save(path)
        self.assertEqual(store_frames.screen_hole(path), (20, 22, 180, 378))
        # A picture without a transparent middle is no bezel.
        Image.new("RGBA", (50, 50), (0, 0, 0, 255)).save(path)
        with self.assertRaises(SystemExit):
            store_frames.screen_hole(path)

    def test_the_page_says_the_sentence_and_fits_it(self):
        shot = Path(tempfile.mkdtemp()) / "1-suggestions-de-1206x2622.png"
        shot.write_bytes(b"\x89PNG")
        page = store_frames.page(shot, "7", "de", 1206, 2622, None, None)
        self.assertIn("Auf deinem iPhone\nanalysiert.\nNie hochgeladen.", page)
        self.assertIn("Kein Konto · Keine Werbung · Kein Tracking", page)
        self.assertIn("dataset.fitted", page)
        dark = store_frames.page(shot, "3", "en", 1206, 2622, None, None)
        self.assertIn("background:#000000", dark)
        self.assertIn("background:#ffffff", store_frames.page(shot, "1", "en", 1206, 2622, None, None))


if __name__ == "__main__":
    unittest.main()
