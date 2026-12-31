"""The measuring of the Mac proof of a film ground of our own (own_world_proof.py, mac-proof.yml, mode filmbox, probe `welt`; A244):
does it see a cross that lies beside its ring, one that is missing, and a planted mistake nobody found?

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import contextlib
import io
import json
import os
import re
import signal
import shutil
import struct
import subprocess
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


def squares(number):
    """The film clock's squares as `FilmClockStrip.show` has them, white or not."""
    value = min(max(round((number + 100) * 1000), 0), (1 << 18) - 1)
    bits = [value >> (17 - n) & 1 == 1 for n in range(18)]
    return [True, False] + bits + [sum(bits) % 2 == 1, True]


def picture(crosses, rings, colours=(MAGENTA, GREEN), bits=32, upside=True, number=None):
    """A .bmp with crosses and rings at places in points, on ground of the island's colours; `number`: in the film clock's squares."""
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
    for at, white in enumerate(squares(number) if number is not None else []):
        paint(33 + 6 * at, 3, 6, 6, (255, 255, 255) if white else (0, 0, 0))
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

    def test_a_recording_that_leaves_out_more_than_a_moment_proves_nothing(self):
        lines, right = self.judged(("still-900", shot("still"), None), ("lauf-901", shot("lauf", [], []), None))
        self.assertTrue(right, lines)
        self.assertEqual(lines[0], "2 of 28 pictures are not in the recording: still-900, lauf-901")
        self.assertFalse(self.judged(*[(f"weit-{n}", shot("weit"), None) for n in range(900, 910)])[1])

    def test_the_squares_are_read_as_the_film_clock_writes_them(self):
        for scale in (2, 3):
            for number in (-100, 0, 1, 1.015, 82.999, 162):
                with self.subTest(scale=scale, number=number):
                    row = bytearray(200 * scale)
                    for at, white in enumerate(squares(number)):
                        # As a recording has black and white, with edges that are neither.
                        for x in range((30 + 6 * at) * scale, (36 + 6 * at) * scale):
                            row[x] = 225 if white else 24
                    self.assertAlmostEqual(proof.number(row, scale), number, places=6)
                    row[(30 + 6 * 9) * scale:(36 + 6 * 9) * scale] = bytes([255 - row[(33 + 6 * 9) * scale]]) * 6 * scale
                    self.assertIsNone(proof.number(row, scale))
        self.assertIsNone(proof.number(bytes(200 * 3), 3))
        self.assertIsNone(proof.number(b"\xff" * 600, 3))
        # The last frame of each picture; none for what stands between them or cannot be read.
        self.assertEqual(proof.last_of_each([None, 0, 1.0, 1.001, None, 1.002, 0, 2.0, 0, 3.001, -100]), {1: 5, 2: 7, 3: 9})

    @unittest.skipUnless(shutil.which("ffmpeg"), "without ffmpeg only where the measuring itself runs (mac-proof.yml, welt-measured)")
    def test_a_recording(self):
        rings = moved(PLACES, 1.8, 2.4)
        asked = [("still", PLACES, PLACES)] * 21 + [("fehler", PLACES, rings), ("film", [], [])]
        with tempfile.TemporaryDirectory() as folder, contextlib.redirect_stdout(io.StringIO()) as out:
            frames = [picture([], [], number=0)]
            for n, (kind, crosses, around) in enumerate(asked, 1):
                with open(os.path.join(folder, f"{kind}-{n:03d}.json"), "w", encoding="utf-8") as f:
                    json.dump(shot(kind, around), f)
                # A moment before its number and right after it the picture is another.
                frames += [picture(moved(crosses, 9, 0), around, number=0)]
                frames += [picture(crosses, around, number=n + beat / 1000) for beat in range(4)]
                frames += [picture(moved(crosses, 0, 9), around, number=0)]

            def record(frames):
                subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "bmp_pipe", "-framerate", "60", "-i", "-", "-c:v", "libx264", "-pix_fmt", "yuv420p",
                                "-crf", "23", os.path.join(folder, proof.RECORDING)], input=b"".join(frames), check=True)

            record(frames)
            self.assertTrue(proof.measure(folder), out.getvalue())
            self.assertIn(f"recording 804x600 frames={len(frames)} unreadable=0 pictures=23", out.getvalue())
            self.assertRegex(out.getvalue(), r"STANDING places=63 middle=0\.\d+ most=0\.[0-3]\d points, limit 1\.0; planted mistake of 3 measured as 3\.[0-4]")
            # The recording ends in the middle of the film, or is no recording.
            record(frames[:60])
            self.assertFalse(proof.measure(folder))
            self.assertIn("12 of 22 pictures are not in the recording", out.getvalue())
            with open(os.path.join(folder, proof.RECORDING), "wb") as f:
                f.write(b"nothing")
            with self.assertRaises(subprocess.CalledProcessError):
                proof.measure(folder)

    def test_a_folder_without_a_picture(self):
        with tempfile.TemporaryDirectory() as folder, contextlib.redirect_stdout(io.StringIO()):
            self.assertFalse(proof.measure(folder))

    def played(self, lines, recorder="echo 'Recording started'; trap 'echo film > \"$file\"; exit 0' INT; while :; do sleep 0.05; done", patience=5):
        """`run` with a simctl that plays these lines: (its verdict, what it said, is the recording there)."""
        with tempfile.TemporaryDirectory() as folder, contextlib.redirect_stdout(io.StringIO()) as out:
            words = os.path.join(folder, "words.txt")
            with open(words, "w", encoding="utf-8") as f:
                f.write("\n".join(lines) + "\n")
            with open(os.path.join(folder, "xcrun"), "w", encoding="utf-8") as f:
                f.write(f'#!/bin/bash\nif [ "$2" = io ]; then for file; do :; done; {recorder}; else cat "{words}"; fi\n')
            os.chmod(os.path.join(folder, "xcrun"), 0o755)
            made = proof.Recording
            with mock.patch.dict(os.environ, PATH=folder + os.pathsep + os.environ["PATH"]), \
                    mock.patch.object(proof, "Recording", lambda *a: made(*a, patience=patience)):
                right = proof.run("SIM", "app", os.path.join(folder, "welt"))
            self.written = os.path.exists(os.path.join(folder, "welt", proof.WRITTEN))
            return right, out.getvalue(), os.path.exists(os.path.join(folder, "welt", proof.RECORDING))

    def test_the_mac_records_what_the_probe_plays(self):
        page = subprocess.Popen(["sleep", "60"])
        self.addCleanup(page.kill)
        good = ["FILM_WELT begins", "WELT_SHOT still-001", "WELT_RECORDED", f"WELT_KILL {page.pid}", "FILM_BOX end failures=0"]
        right, said, kept = self.played(good)
        self.assertTrue(right and kept, said)
        self.assertIn("ended the page's process: yes", said)
        self.assertEqual(page.wait(10), -signal.SIGKILL)
        self.assertIn("recording bytes=5", said)
        self.assertTrue(self.written, "the probe is not told that the recording is written")
        # A recording that takes long to close holds nothing up: the probe wants its page ended soon after.
        slow = "echo 'Recording started'; trap 'sleep 2; echo film > \"$file\"; exit 0' INT; while :; do sleep 0.05; done"
        right, said, kept = self.played(good, slow)
        self.assertTrue(right and kept, said)
        # The page is gone already: said, and no reason to stop.
        self.assertLess(said.index("ended the page's process: no"), said.index("recording bytes=5"))
        # The probe found something, or ended before its last picture: the recording is kept all the same.
        for lines in (good[:-1] + ["FILM_BOX end failures=1"], good[:2]):
            right, said, kept = self.played(lines)
            self.assertFalse(right)
            self.assertTrue(kept)
            self.assertIn("did not end well", said)
        # Apple's map in a public attachment: never.
        right, said, kept = self.played(good[:2] + ["FILM_WELT Apple's map took over"] + good[2:])
        self.assertFalse(right or kept)
        self.assertIn("is not kept", said)

    def test_a_recording_that_does_not_begin_ends_the_run_at_once(self):
        for recorder in ("sleep 30", "echo 'no such device'; exit 1"):
            with self.subTest(recorder=recorder):
                right, said, _ = self.played(["FILM_BOX end failures=0"], "exec " + recorder if "exit" not in recorder else recorder, patience=1)
                self.assertFalse(right)
                self.assertIn("did NOT begin", said)
                self.assertNotIn("FILM_BOX", said)

    def test_probe_and_script_speak_the_same_words(self):
        with open(os.path.join(ROOT, ".github", "film-box", "FilmBoxWelt.swift"), encoding="utf-8") as f:
            probe = f.read()
        for word in ('print("WELT_RECORDED")', 'print("WELT_KILL \\(process)")', '"FILM_BOX_FOLDER"', '".json"', "Apple's map took over", '"FILM_WELT \\(line)"'):
            self.assertIn(word, probe)
        # Nothing with Apple's map behind it is recorded.
        order = [probe.index(f'await part("{name}') for name in ("whole film", "wide", "the page ended", "no page")]
        self.assertTrue(order[1] < probe.index('print("WELT_RECORDED")') < order[2])
        # While the Mac wrote the recording it heard nothing for 150 s: the film that wants its page ended waits for it (run 52369436314).
        self.assertTrue(order[1] < probe.index(f'appendingPathComponent("{proof.WRITTEN}")') < order[2])
        # What the pages leave behind of the app's addresses is read before the first and after each.
        reads = [probe.index(f'await addresses("{when}"') for when in ("before the first page", *(f"after page {n}" for n in range(1, 5)))]
        self.assertTrue(reads[0] < order[0] < reads[1] < order[1] < reads[2] < order[2] < reads[3] < order[3] < reads[4] < probe.index(" nothingGrows()\n"))
        # Both cost run 52302971757 its measuring: the first page took longer than the title card stays on an iPhone, and the film's own markers
        # lay over the crosses of their stops (`placeMarks` shows them again as soon as they are hidden, so they are seen through instead).
        self.assertIn("FilmPlayer.longestLoad = patience", probe)
        self.assertGreaterEqual(float(re.search(r"patience = ([\d.]+)", probe).group(1)), 60)
        self.assertIn("player.map.marks.alpha = 0", probe.split("func inFront(", 1)[1].split("try await measure()", 1)[0])
        # What run 52346474450 showed: Apple's picture on the closing album's page.
        self.assertLess(probe.index("TravelBookLand.drawnForTesting = "), order[0])
        # Since then the film's end has the landscape from above: read by iOS from a file, measured, and seen in the whole film.
        self.assertLess(probe.index("FilmBoxWeltAlbum.check(trip)"), order[0])
        self.assertIn("page: album ? try FilmBoxWeltAlbum.page(trip) : nil", probe)
        self.assertIn("XCTAssertEqual(own.measurement.hasOwnPage, true,", probe)
        # The page ends in the film by its process's number; the Mac, which took up to 176 s for it (run 52378722544), is asked only if that is refused.
        ended = probe.split("func endedPage(", 1)[1]
        steps = [ended.index(step) for step in ("try end(own)", 'until("the page\'s process ends", 20)', 'until("Apple\'s map comes back", 12)',
                                                "kill(process, SIGKILL) == 0", "if !isAllowed { print(")]
        self.assertEqual(steps, sorted(steps))
        with open(os.path.join(ROOT, "App", "AlbumistTests", "FilmProof", "FilmProofSlate.swift"), encoding="utf-8") as f:
            clock = f.read()
        for word in (f"side: CGFloat = {proof.SIDE}", f"left: CGFloat = {proof.LEFT}", f"bits = {proof.BITS}", "[true, false] + data +"):
            self.assertIn(word, clock)
        kinds = set(re.findall(r'name\("([a-z]+)"\)|"(still|weit)", ', probe))
        self.assertEqual({a or b for a, b in kinds}, set(proof.KINDS))
        self.assertIn("index % 12 == 6", probe)
        self.assertEqual(proof.PLANTED, (1.8 ** 2 + 2.4 ** 2) ** 0.5)
        self.assertIn("$0.at.x + 1.8, y: $0.at.y + 2.4", probe)
        fields = set(re.findall(r"^        var (\w+): ", probe.split("struct Shot", 1)[1].split("\n    }", 1)[0], re.M))
        self.assertEqual(fields, {"name", "time", "width", "spots", "names", "way"})


if __name__ == "__main__":
    unittest.main()
