"""The invented photos of the Mac proof `landen` (A272, .github/film-box/landen/land.py): Apple's note on how the phone was held must lie in them as an
iPhone writes it. Pillow writes it as numbers; with those the app found no tilt in any photo, and only a Mac said so, after 19 minutes (run
52802214528, 30.12.2026). Whether Apple's own reader takes it, Properties.swift asks on the Mac before anything is built.
"""
import base64
import os
import re
import struct
import sys
import types
import unittest

LANDEN = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "film-box", "landen"))
sys.path.insert(0, LANDEN)
import note  # noqa: E402

HELD = (-0.99, 0.02, 0.11)
# What Pillow 13.0.0 wrote for a photo with a lens, a size and this note: the picture's start and its Exif part.
PILLOW = base64.b64decode("""
/9j/4QCiRXhpZgAATU0AKgAAAAgAAgEPAAIAAAAGAAAAJodpAAQAAAABAAAALAAAAABBcHBsZQAABJJ8AAEAAAA4AAAAYqACAAMAAAABAEAAAKADAAMAAAAB
ADAAAKQFAAMAAAABABoAAAAAAABBcHBsZSBpT1MAAAFNTQABAAgACgAAAAMAAAAgAAAAAP/+fUgAAYagAAAH0AABhqAAACr4AAGGoA==
""")


def written(data):
    """Apple's note as the file has it: (its type, its bytes)."""
    start = data.index(b"Exif\0\0") + 6

    def entries(at):
        for index in range(struct.unpack_from(">H", data, start + at)[0]):
            yield struct.unpack_from(">HHII", data, start + at + 2 + 12 * index)

    camera = next(value for tag, _, _, value in entries(struct.unpack_from(">I", data, start + 4)[0]) if tag == 0x8769)
    kind, count, value = next((kind, count, value) for tag, kind, count, value in entries(camera) if tag == 0x927C)
    return kind, data[start + value:start + value + count]


def held(text):
    """What a note says about how the phone was held."""
    for index in range(struct.unpack_from(">H", text, 14)[0]):
        tag, kind, count, value = struct.unpack_from(">HHII", text, 16 + 12 * index)
        if (tag, kind, count) == (8, 10, 3):
            numbers = struct.unpack_from(">6i", text, value)
            return tuple(numbers[i] / numbers[i + 1] for i in (0, 2, 4))
    return None


class LandenTests(unittest.TestCase):

    def setUp(self):
        self.picture = types.SimpleNamespace(save=lambda file, kind, exif, **how: file.write(PILLOW))
        self.exif = types.SimpleNamespace(get_ifd=lambda tag: {0x927C: written(PILLOW)[1]})

    def test_apples_note_lies_in_a_photo_as_bytes(self):
        self.assertEqual(written(PILLOW)[0], 1, "Pillow writes it right by now: then `jpeg` is no longer needed")
        kind, text = written(note.jpeg(self.picture, self.exif))
        self.assertEqual(kind, 7)
        self.assertEqual(held(text), HELD)
        # Nothing else in the file changes.
        self.assertEqual(sum(a != b for a, b in zip(note.jpeg(self.picture, self.exif), PILLOW)), 1)
        # The wrong way, kept for the question to Apple's reader, stays wrong.
        self.assertEqual(written(note.jpeg(self.picture, self.exif, right=False))[0], 1)

    def test_a_note_it_does_not_find_stops_it(self):
        self.picture.save = lambda file, kind, exif, **how: file.write(PILLOW.replace(b"\x92\x7c\x00\x01", b"\x92\x7c\x00\x02"))
        with self.assertRaises(SystemExit):
            note.jpeg(self.picture, self.exif)

    def test_the_note_says_how_the_phone_was_held(self):
        for version in (None, 14):
            with self.subTest(version=version):
                text = note.apple(HELD, version)
                self.assertTrue(text.startswith(b"Apple iOS\0\0\x01MM"))
                self.assertEqual(held(text), HELD)

    def test_every_photo_is_written_that_way(self):
        with open(os.path.join(LANDEN, "land.py"), encoding="utf-8") as file:
            source = file.read()
        self.assertEqual(source.count("file.write(jpeg("), 2)
        self.assertEqual(re.findall(r"\.save\([^\n]*", source), ['.save(os.path.join(folder, f"h{number}.webp"), lossless=True)'])


if __name__ == "__main__":
    unittest.main()
