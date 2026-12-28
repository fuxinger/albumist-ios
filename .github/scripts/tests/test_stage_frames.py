"""The check of the way from the start page's photo into the album and back (stage_frames.py, mac-proof.yml, probe `stage`; A204).

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import os
import re
import sys
import unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
import stage_frames  # noqa: E402

SIZE = 36 * 78


def picture(grey):
    return bytes([int(grey)] * SIZE)


def line(number, shown, time=0.0):
    return f"{time:.4f} {'-' if number is None else f'{number:.3f}'} {shown.hex()}"


def whole(start, back=None):
    """A way as it should be: the page (120), the album (60), and the page again."""
    lines = [line(start + 0.5, picture(120)) for _ in range(6)]
    lines += [line(start + 1 + i / 30, picture(max(120 - 4 * i, 60))) for i in range(40)]
    back = back or [min(60 + 3 * i, 120) for i in range(40)]
    return lines + [line(start + 5 + i / 30, picture(grey)) for i, grey in enumerate(back)] + [OVER]


# The strip stands at 0 once a way is over.
OVER = line(0, picture(120))


ONE = {"early": -95}


class StageFramesTests(unittest.TestCase):

    def test_a_whole_way_passes(self):
        lines = [x for start in stage_frames.WAYS.values() for x in whole(start)]
        self.assertEqual(stage_frames.check(lines), [])

    def test_a_layer_that_shows_itself_once_more_fails(self):
        grey = [min(60 + 4 * i, 120) for i in range(40)]
        grey[25] = 100
        self.assertIn("went away again", stage_frames.check(whole(-95, grey), ONE)[0])

    def test_nothing_to_read_is_a_failure(self):
        self.assertEqual(len(stage_frames.check([])), 4)
        self.assertEqual(len(stage_frames.check(["", "nonsense", "1 2"], ONE)), 1)
        lines = whole(-95)
        # The strip cannot be read in every fifth picture, or the pictures themselves are gone.
        blind = [line(None, picture(100)) if i % 5 == 2 else x for i, x in enumerate(lines)]
        self.assertIn("cannot be read", stage_frames.check(blind, ONE)[0])
        self.assertIn("no picture", stage_frames.check([" ".join(x.split()[:2]) for x in lines], ONE)[0])
        self.assertIn("no picture", stage_frames.check([x.rsplit(" ", 1)[0] + " zz" for x in lines], ONE)[0])

    def test_a_part_that_is_missing_fails(self):
        lines = whole(-95)
        self.assertIn("too few", stage_frames.check(lines[:50] + [OVER], ONE)[0])
        self.assertIn("too few", stage_frames.check(lines[6:], ONE)[0])
        self.assertTrue(stage_frames.check(whole(-95), {"early": -95, "late": -85}))

    def test_a_recording_that_ends_too_early_fails(self):
        # The Mac stopped reading in the middle of the way back (run 51472150502): what it had read looked whole.
        self.assertIn("ends before", stage_frames.check(whole(-95)[:-1], ONE)[0])
        self.assertEqual(stage_frames.check(whole(-95), ONE), [])

    def test_black_flashes_and_another_end_fail(self):
        black = [60] * 3 + [0] * 2 + [min(60 + 4 * i, 120) for i in range(35)]
        self.assertTrue(any("black" in x for x in stage_frames.check(whole(-95, black), ONE)))
        flash = [60] * 6 + [100] + [60] * 6 + [min(60 + 4 * i, 120) for i in range(27)]
        self.assertTrue(any("flashes" in x for x in stage_frames.check(whole(-95, flash), ONE)))
        other = [min(60 + 3 * i, 110) for i in range(40)]
        self.assertTrue(any("as it was" in x for x in stage_frames.check(whole(-95, other), ONE)))
        late = [60] * 39 + [120]
        self.assertTrue(any("come to rest" in x for x in stage_frames.check(whole(-95, late), ONE)))

    def test_the_probe_writes_what_the_check_reads(self):
        with open(os.path.join(ROOT, ".github/film-box/FilmBoxStageWay.swift"), encoding="utf-8") as f:
            probe = f.read()
        for name, start in stage_frames.WAYS.items():
            self.assertRegex(probe, rf'"{name}", from: {start}\b')
        with open(os.path.join(ROOT, ".github/workflows/mac-proof.yml"), encoding="utf-8") as f:
            flow = f.read()
        step = flow[flow.index("Compare the pictures of the way back"):]
        self.assertTrue(re.search(r"einzelbilder\" station\.mov > frames\.txt\n +python3 \.github/scripts/stage_frames\.py frames\.txt", step))
        # Before the recording leaves its place.
        self.assertIn("rm -f station.mov", step)


if __name__ == "__main__":
    unittest.main()
