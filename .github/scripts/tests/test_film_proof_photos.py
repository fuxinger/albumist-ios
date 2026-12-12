"""The free photos of the trip film's probes (App/AlbumistTests/FilmProof, listed with their licences in FOTOS.md) carry
nothing but the image: the JFIF header without a preview, the tables, the frame and the scan. No EXIF, GPS or XMP
(APP1), no ICC profile (APP2), no C2PA or JUMBF (APP11, which a drive that signs files adds), no IPTC (APP13), no other
APPn, no comment (COM), and nothing after the end of the image. The repository is public, and FOTOS.md promises it:
in the review of #120 (K1, 12.12.2026) 12 of the 22 photos carried a C2PA block and one a comment "AppleMark".

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import os
import unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
FOLDER = os.path.join(ROOT, "App", "AlbumistTests", "FilmProof")
IMAGES = (".jpg", ".jpeg", ".png", ".heic", ".heif", ".gif", ".webp", ".tif", ".tiff", ".avif", ".bmp")
JPEG = (".jpg", ".jpeg")
# The image itself: the tables (DHT, DQT, DAC), the restart interval (DRI), the frame (SOF0-SOF15 without DHT, JPG and
# DAC), the scan (SOS) and its end (EOI). Restart markers (RST0-RST7) stand in the scan's data.
IMAGE = {0xC4: "DHT", 0xDB: "DQT", 0xCC: "DAC", 0xDD: "DRI", 0xDA: "SOS", 0xD9: "EOI",
         **{m: f"SOF{m - 0xC0}" for m in range(0xC0, 0xD0) if m not in (0xC4, 0xC8, 0xCC)}}
RESTART = range(0xD0, 0xD8)
# What an APPn holds, by the start of its data (for the message).
KINDS = ((0xE1, b"Exif\x00", "EXIF, perhaps with GPS"), (0xE1, b"http://ns.adobe.com/xap/1.0/", "XMP"),
         (0xE2, b"ICC_PROFILE", "ICC profile"), (0xEB, b"JP", "JUMBF, C2PA"), (0xED, b"Photoshop 3.0", "IPTC"),
         (0xEE, b"Adobe", "Adobe"), (0xE0, b"JFXX", "JFIF preview"))
JFIF = b"JFIF\x00"


def segments(data: bytes) -> tuple[list[tuple[int, bytes]], bytes]:
    """(marker, data) of each segment from SOI to EOI, in order, the scans' data left out, and the bytes after EOI.
    ValueError when it is no JPEG or ends before EOI."""
    if data[:2] != b"\xff\xd8":
        raise ValueError("it does not start with SOI")
    found, i = [(0xD8, b"")], 2
    while True:
        if i + 1 >= len(data):
            raise ValueError("it ends before EOI")
        if data[i] != 0xFF:
            raise ValueError(f"no marker at byte {i}")
        marker = data[i + 1]
        if marker == 0xFF:  # a fill byte
            i += 1
            continue
        if marker == 0xD9:
            found.append((marker, b""))
            return found, data[i + 2:]
        if marker in RESTART or marker == 0x01:
            found.append((marker, b""))
            i += 2
            continue
        length = int.from_bytes(data[i + 2:i + 4], "big")
        if length < 2 or i + 2 + length > len(data):
            raise ValueError(f"the segment at byte {i} runs past the end of the file")
        found.append((marker, data[i + 4:i + 2 + length]))
        i += 2 + length
        if marker != 0xDA:
            continue
        # The scan's data, up to the next marker: FF 00 is a data byte, FF D0-D7 a restart marker, FF FF a fill byte.
        while True:
            i = data.find(b"\xff", i)
            if i < 0 or i + 1 >= len(data):
                raise ValueError("the scan ends before EOI")
            following = data[i + 1]
            if following == 0x00 or following in RESTART:
                i += 2
            elif following == 0xFF:
                i += 1
            else:
                break


def _kind(marker: int, payload: bytes) -> str:
    return next((kind for m, start, kind in KINDS if m == marker and payload.startswith(start)), "")


def not_the_image(data: bytes) -> list[str]:
    """What the file holds beyond the image (empty when nothing)."""
    try:
        found, trailing = segments(data)
    except ValueError as error:
        return [f"no JPEG that can be read: {error}"]
    problems = []
    for n, (marker, payload) in enumerate(found):
        if n == 0 or marker in IMAGE or marker in RESTART:
            continue
        if marker == 0xE0 and n == 1 and payload.startswith(JFIF):
            # JFIF, version, units, density (12 bytes), then the preview's width and height and its pixels.
            if len(payload) < 14:
                problems.append(f"APP0 JFIF cut short ({len(payload)} bytes)")
            elif len(payload) != 14 or payload[12:14] != b"\x00\x00":
                problems.append(f"APP0 JFIF with {len(payload) - 14} bytes of preview ({payload[12]}x{payload[13]} pixels)")
            continue
        kind = _kind(marker, payload)
        if 0xE0 <= marker <= 0xEF:
            problems.append(f"APP{marker - 0xE0}" + (f" ({kind})" if kind else f" ({payload[:12]!r})"))
        elif marker == 0xFE:
            problems.append(f"COM ({payload[:40]!r})")
        else:
            problems.append(f"marker FF{marker:02X}")
    if found[1][0] != 0xE0 or not found[1][1].startswith(JFIF):
        problems.append("no JFIF header right after SOI")
    if trailing:
        problems.append(f"{len(trailing)} bytes after the end of the image (EOI)")
    return problems


def photos() -> list[str]:
    return sorted(name for name in os.listdir(FOLDER) if name.lower().endswith(IMAGES))


def segment(marker: int, payload: bytes) -> bytes:
    return bytes([0xFF, marker]) + (len(payload) + 2).to_bytes(2, "big") + payload


class ProbePhotosTests(unittest.TestCase):
    def test_every_probe_photo_is_only_the_image(self):
        names = photos()
        self.assertTrue(names, f"no photo in {FOLDER}")
        for name in names:
            with self.subTest(photo=name):
                self.assertTrue(name.lower().endswith(JPEG), f"{name}: only JPEG is checked here; save it as JPEG "
                                "without metadata, or add a check for its kind to this file")
                with open(os.path.join(FOLDER, name), "rb") as f:
                    problems = not_the_image(f.read())
                self.assertEqual(problems, [], f"{name} holds more than the image: {problems}. Save it again "
                                 "without them (cut the segments, the image stays as it is), never through the project "
                                 "drive (it adds a C2PA block)")

    def test_red_cases_are_found(self):
        # A real photo of the folder, then each kind of metadata put into it where cameras, apps and drives put it.
        with open(os.path.join(FOLDER, photos()[0]), "rb") as f:
            clean = f.read()
        self.assertEqual(not_the_image(clean), [])
        head = 2 + 2 + int.from_bytes(clean[4:6], "big")  # SOI and APP0 JFIF
        exif = b"Exif\x00\x00MM\x00*\x00\x00\x00\x08\x00\x01\x88%\x00\x04\x00\x00\x00\x01\x00\x00\x00\x1a"
        cases = {
            "APP11 (JUMBF, C2PA)": segment(0xEB, b"JP\x02\x11\x00\x00\x00\x01jumbc2pa"),
            "COM (b'AppleMark\\n')": segment(0xFE, b"AppleMark\n"),
            "APP1 (EXIF, perhaps with GPS)": segment(0xE1, exif),
            "APP1 (XMP)": segment(0xE1, b"http://ns.adobe.com/xap/1.0/\x00<x:xmpmeta/>"),
            "APP2 (ICC profile)": segment(0xE2, b"ICC_PROFILE\x00\x01\x01"),
            "APP13 (IPTC)": segment(0xED, b"Photoshop 3.0\x008BIM"),
            "APP14 (Adobe)": segment(0xEE, b"Adobe\x00d\x00\x00\x00\x00\x01"),
            "APP0 (JFIF preview)": segment(0xE0, b"JFXX\x00\x10"),
            "APP15 (b'unknown')": segment(0xEF, b"unknown"),
        }
        for problem, extra in cases.items():
            with self.subTest(problem=problem):
                self.assertEqual(not_the_image(clean[:head] + extra + clean[head:]), [problem])
        # Behind the scan, before EOI; and after EOI.
        self.assertEqual(not_the_image(clean[:-2] + segment(0xFE, b"late") + clean[-2:]), ["COM (b'late')"])
        self.assertEqual(not_the_image(clean + b"trailer"), ["7 bytes after the end of the image (EOI)"])
        # A JFIF header with a preview of 1x1 pixels (the preview could show what a crop took out).
        preview = clean[:2] + segment(0xE0, clean[6:6 + 12] + b"\x01\x01" + b"\x80\x80\x80") + clean[head:]
        self.assertEqual(not_the_image(preview), ["APP0 JFIF with 3 bytes of preview (1x1 pixels)"])
        self.assertEqual(not_the_image(clean[:2] + segment(0xE0, clean[6:6 + 12]) + clean[head:]),
                         ["APP0 JFIF cut short (12 bytes)"])
        # No JFIF header first: EXIF instead of it.
        self.assertEqual(not_the_image(clean[:2] + segment(0xE1, exif) + clean[head:]),
                         ["APP1 (EXIF, perhaps with GPS)", "no JFIF header right after SOI"])
        # What is no JPEG, or one cut short.
        for data, problem in ((b"\x89PNG\r\n\x1a\n", "it does not start with SOI"),
                              (clean[:len(clean) // 2], "the scan ends before EOI"),
                              (clean[:head + 3], "runs past the end of the file")):
            with self.subTest(problem=problem):
                found = not_the_image(data)
                self.assertEqual(len(found), 1)
                self.assertTrue(found[0].startswith("no JPEG that can be read: ") and problem in found[0], found)
        # Green: a restart marker and a fill byte in the scan's data are part of the image.
        scan = clean.index(b"\xff\xda")
        start = scan + 2 + int.from_bytes(clean[scan + 2:scan + 4], "big")
        self.assertEqual(not_the_image(clean[:start + 10] + b"\xff\xd3" + clean[start + 10:]), [])
        self.assertEqual(not_the_image(clean[:-2] + b"\xff" + clean[-2:]), [])


if __name__ == "__main__":
    unittest.main()
