"""The measuring of the Mac proof of a film ground of our own (own_world_proof.py, mac-proof.yml, mode filmbox, probe `welt`; A244):
does it see a cross that lies beside its ring, one that is missing, and a planted mistake nobody found?

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import contextlib
import io
import json
import os
import re
import struct
import sys
import tempfile
import unittest
from unittest import mock

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
import own_world_proof as proof  # noqa: E402

WIDTH, HEIGHT, SCALE = 402, 300, 2
MAGENTA, GREEN = (255, 0, 255), (0, 255, 0)
# How a screen with wide colours keeps the same two.
WIDE = ((234, 51, 247), (117, 251, 76))


def picture(crosses, rings, colours=(MAGENTA, GREEN), bits=32, upside=True):
    """A .bmp with crosses and rings at places in points, on ground of the island's colours."""
    width, height, step = WIDTH * SCALE, HEIGHT * SCALE, bits // 8
    stride = (width * bits + 31) // 32 * 4
    rows = [bytearray(b"\x46\x5a\x50\xff"[:step] * width + bytes(stride - width * step)) for _ in range(height)]

    def paint(x, y, wide, high, colour):
        for line in range(round((y - high / 2) * SCALE), round((y + high / 2) * SCALE)):
            for column in range(round((x - wide / 2) * SCALE), round((x + wide / 2) * SCALE)):
                if 0 <= line < height and 0 <= column < width:
                    rows[line][column * step:column * step + 3] = bytes(reversed(colour))

    for x, y in crosses:
        paint(x, y, 13, 3, colours[0])
        paint(x, y, 3, 13, colours[0])
    for x, y in rings:
        for a, b in ((12, 0), (-12, 0), (0, 12), (0, -12)):
            paint(x + a, y + b, 4, 4, colours[1])
    head = b"BM" + struct.pack("<IHHI", 54 + stride * height, 0, 0, 54)
    head += struct.pack("<IiiHHIIiiII", 40, width, height if upside else -height, 1, bits, 0, stride * height, 0, 0, 0, 0)
    return head + b"".join(reversed(rows) if upside else rows)


PLACES = [(60.0, 90.0), (200.5, 120.0), (330.0, 210.5)]


def shot(name, places=PLACES, way=None):
    return {"name": name, "time": 12.5, "width": WIDTH, "spots": [list(p) for p in places], "names": [f"leg 0 {i}" for i in range(len(places))], "way": way}


def moved(places, x, y):
    return [(a + x, b + y) for a, b in places]


class OwnWorldProofTests(unittest.TestCase):

    def judged(self, *others, still=PLACES, count=25, planted=(1.8, 2.4)):
        good = proof.Picture(picture(still, PLACES))
        shots = [(f"still-{n:03d}", shot("still"), good) for n in range(count)]
        if planted is not None:
            rings = moved(PLACES, *planted)
            shots.append(("fehler-100", shot("fehler", rings), proof.Picture(picture(PLACES, rings))))
        return proof.judge(shots + list(others))

    def test_crosses_in_their_rings_are_right_in_every_kind_of_picture(self):
        for colours in ((MAGENTA, GREEN), WIDE):
            for bits in (24, 32):
                for upside in (True, False):
                    with self.subTest(colours=colours, bits=bits, upside=upside):
                        offs = proof.spots(proof.Picture(picture(PLACES, PLACES, colours, bits, upside)), shot("still"))
                        self.assertLess(max(offs), 0.3)
        lines, right = self.judged()
        self.assertTrue(right, lines)
        self.assertRegex(lines[-1], r"^STANDING places=75 middle=0\.\d+ most=0\.\d+ points, limit 1\.0; planted mistake of 3 measured as (3\.\d+|2\.9\d*)")

    def test_a_cross_beside_its_ring_is_wrong(self):
        lines, right = self.judged(still=moved(PLACES[:1], 1.5, 0) + PLACES[1:])
        self.assertFalse(right)
        self.assertRegex(lines[0], r"TOO FAR leg 0 0 1\.\d+$")

    def test_a_cross_or_a_ring_that_is_not_there_is_wrong(self):
        self.assertFalse(self.judged(still=PLACES[:2])[1])
        self.assertIn("MISSING leg 0 2", self.judged(still=PLACES[:2])[0][0])
        empty = proof.Picture(picture([], PLACES))
        self.assertFalse(self.judged(("weit-200", shot("weit"), empty))[1])
        half = proof.Picture(picture(PLACES, PLACES[1:]))
        self.assertFalse(self.judged(("weit-200", shot("weit"), half))[1])

    def test_measuring_that_does_not_find_the_planted_mistake_is_worth_nothing(self):
        for planted in (None, (0, 0), (0.5, 0.5), (4, 3)):
            with self.subTest(planted=planted):
                lines, right = self.judged(planted=planted)
                self.assertFalse(right)
                self.assertTrue(any("planted mistake was not found" in line for line in lines))

    def test_too_few_places_prove_nothing(self):
        lines, right = self.judged(count=10)
        self.assertFalse(right)
        self.assertIn("only 30 places measured, too few", lines)

    def test_the_running_film_tells_the_delay(self):
        # The place goes 120 points a second to the right; the page is 50 ms behind.
        way = [[12.5 + n / 60, 50 + 2 * n, 100 + n] for n in range(90)]
        ring, cross = way[40], way[37]
        late = proof.Picture(picture([cross[1:]], [ring[1:]]))
        apart, delay = proof.running(late, shot("lauf", [], way))
        self.assertAlmostEqual(apart, 6.7, delta=0.3)
        self.assertAlmostEqual(delay, 50, delta=1)
        lines, right = self.judged(("lauf-300", shot("lauf", [], way), late))
        self.assertTrue(right)
        self.assertRegex(lines[-1], r"^RUNNING pictures=1 apart middle=6\.\d most=6\.\d points, delay middle=50 ms")
        gone = proof.Picture(picture([], [ring[1:]]))
        lines, right = self.judged(("lauf-300", shot("lauf", [], way), gone))
        self.assertTrue(right and any("left the picture" in line for line in lines))

    def test_a_folder_of_pictures(self):
        with tempfile.TemporaryDirectory() as folder, contextlib.redirect_stdout(io.StringIO()) as out:
            def put(name, data, words):
                with open(os.path.join(folder, name + ".json"), "w", encoding="utf-8") as f:
                    json.dump(words, f)
                if data:
                    with open(os.path.join(folder, name + ".bmp"), "wb") as f:
                        f.write(data)

            good, rings = picture(PLACES, PLACES), moved(PLACES, 1.8, 2.4)
            for n in range(22):
                put(f"still-{n:03d}", good, shot("still"))
            put("fehler-050", picture(PLACES, rings), shot("fehler", rings))
            put("film-060", None, shot("film", []))
            self.assertTrue(proof.measure(folder), out.getvalue())
            self.assertIn("OWN_WORLD_PROOF verdict=right", out.getvalue())
            # A picture the Mac could not take, or only half of it.
            put("still-030", good[:9_000], shot("still"))
            self.assertFalse(proof.measure(folder))
            os.remove(os.path.join(folder, "still-030.bmp"))
            self.assertFalse(proof.measure(folder))
            self.assertIn("still-030 has no picture", out.getvalue())

    def test_what_the_probe_asks_for(self):
        with tempfile.TemporaryDirectory() as folder, mock.patch.object(proof.subprocess, "run") as run, contextlib.redirect_stdout(io.StringIO()):
            proof.answer("WELT_SHOT still-007", "SIM", folder)
            self.assertEqual(run.call_args.args[0][:5], ["xcrun", "simctl", "io", "SIM", "screenshot"])
            self.assertTrue(os.path.exists(os.path.join(folder, "still-007.done")))
            proof.answer("WELT_KILL", "SIM", folder)
            self.assertEqual(run.call_args.args[0], ["pkill", "-f", "com.apple.WebKit.WebContent"])
            for line in ("FILM_WELT WELT_SHOT still-008", "WELT_SHOT ../still-9", "WELT_KILL9"):
                run.reset_mock()
                proof.answer(line, "SIM", folder)
                run.assert_not_called()

    def test_probe_and_script_speak_the_same_words(self):
        with open(os.path.join(ROOT, ".github", "film-box", "FilmBoxWelt.swift"), encoding="utf-8") as f:
            probe = f.read()
        for word in ("WELT_SHOT ", "WELT_KILL", '"FILM_BOX_FOLDER"', '".done"', '".json"'):
            self.assertIn(word, probe)
        kinds = set(re.findall(r'name\("([a-z]+)"\)|"(still|weit)", ', probe))
        self.assertEqual({a or b for a, b in kinds}, {"still", "weit", "fehler", "lauf"})
        self.assertIn("index == count / 2", probe)
        self.assertEqual(proof.PLANTED, (1.8 ** 2 + 2.4 ** 2) ** 0.5)
        self.assertIn("$0.at.x + 1.8, y: $0.at.y + 2.4", probe)
        fields = set(re.findall(r"^        var (\w+): ", probe.split("struct Shot", 1)[1].split("\n    }", 1)[0], re.M))
        self.assertEqual(fields, {"name", "time", "width", "spots", "names", "way"})


if __name__ == "__main__":
    unittest.main()
