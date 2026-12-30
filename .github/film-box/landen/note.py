"""How an iPhone writes into a photo's file the way it was held (A272): Apple's own note. Without a package of its own: test_landen.py runs it on Linux."""
import io
import struct


def apple(gravity, version=14):
    """Apple's own note with two entries: 1, the note's version, and 8, the acceleration as the phone was held."""
    entries = [] if version is None else [struct.pack(">HHIi", 1, 9, 1, version)]
    start = 14 + 2 + 12 * (len(entries) + 1) + 4
    entries.append(struct.pack(">HHII", 8, 10, 3, start))
    values = b"".join(struct.pack(">ii", int(round(v * 100000)), 100000) for v in gravity)
    return b"Apple iOS\x00\x00\x01MM" + struct.pack(">H", len(entries)) + b"".join(entries) + struct.pack(">I", 0) + values


def jpeg(picture, exif, right=True, **how):
    """The photo as a file. Apple's note is bytes without a meaning of their own (type 7); Pillow writes them as numbers (type 1), and with those
    Apple's reader did not say how the phone was held (run 52802214528, 30.12.2026)."""
    whole = io.BytesIO()
    picture.save(whole, "JPEG", exif=exif, **how)
    data, note = whole.getvalue(), exif.get_ifd(0x8769).get(0x927C)
    if note is None or not right:
        return data
    entry = struct.pack(">HHI", 0x927C, 1, len(note))
    if data.count(entry) != 1:
        raise SystemExit(f"note.py: Apple's note is there {data.count(entry)} times")
    return data.replace(entry, struct.pack(">HHI", 0x927C, 7, len(note)))
