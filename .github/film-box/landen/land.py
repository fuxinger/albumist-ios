"""An invented mountain land and photos of it, for the Mac proof of the landing in a photo (A272, FilmBoxLanden.swift).

Writes a landscape folder as the app gets one (angaben.json, h*.webp, the photos), but every height is a formula: the real maps never lie in this
repository. The photos are drawn from a known place, direction and tilt, and carry in their files what an iPhone writes (place, compass, lens,
Apple's note with the way the phone was held), so the app has to find the direction again. `wrong.jpg` says another place: it must never be found.

    python3 land.py make <folder>
    python3 land.py notes <folder>                 a small photo with the iPhone's note in three ways, for Properties.swift
    python3 land.py pack <folder> <welt.zip>       the one file as the settings take it, with all that lies in the folder
"""
import io
import json
import math
import os
import struct
import sys
import zipfile

import numpy as np
from PIL import Image

LAT, LON, MERIDIAN = 46.0, 8.0, 9
STEP = 0.1                      # metres for each step of the written number
RINGS = (10, 20, 80, 160)       # metres a cell
CELLS = 1024
LENS = 26                       # millimetres as on 35 mm film
PHOTOS = {
    # name: (east, north, direction in the landscape's own north, up, roll as LandingCamera has it, what the file says otherwise)
    "mountains.jpg": (900.0, -1400.0, 62.0, 5.0, 0.0, {}),
    "leaning.jpg": (-2600.0, 700.0, 214.0, 7.0, 3.0, {}),
    "upright.jpg": (1700.0, 2300.0, 318.0, 4.0, -1.5, {"tall": True}),
    "wrong.jpg": (900.0, -1400.0, 62.0, 5.0, 0.0, {"at": (-1500.0, 2600.0)}),
    "against.jpg": (900.0, -1400.0, 62.0, 5.0, 0.0, {"compass": 150.0}),
}


def utm(lat, lon):
    """The same way as LandingFrame.metres."""
    n = 1 / (2 * 298.257223563 - 1)
    a = 6378137 / (1 + n) * (1 + n**2 / 4 + n**4 / 64)
    s = [n / 2 - 2 * n**2 / 3 + 5 * n**3 / 16, 13 * n**2 / 48 - 3 * n**3 / 5, 61 * n**3 / 240]
    p, l, k = math.sin(math.radians(lat)), math.radians(lon - MERIDIAN), 2 * math.sqrt(n) / (1 + n)
    t = math.sinh(math.atanh(p) - k * math.atanh(k * p))
    x, e = math.atan2(t, math.cos(l)), math.atanh(math.sin(l) / math.sqrt(1 + t * t))
    north = x + sum(c * math.sin(2 * (i + 1) * x) * math.cosh(2 * (i + 1) * e) for i, c in enumerate(s))
    east = e + sum(c * math.cos(2 * (i + 1) * x) * math.sinh(2 * (i + 1) * e) for i, c in enumerate(s))
    return 500000 + 0.9996 * a * east, 0.9996 * a * north


ORIGIN = utm(LAT, LON)


def earth(x, y):
    lat, lon = LAT, LON
    for _ in range(6):
        e, n = utm(lat, lon)
        lat += (y - (n - ORIGIN[1])) / 111200
        lon += (x - (e - ORIGIN[0])) / (111200 * math.cos(math.radians(lat)))
    return lat, lon


def north(x, y):
    """By how many degrees the true north lies east of the landscape's own."""
    lat, lon = earth(x, y)
    a, b = utm(lat, lon), utm(lat + 1e-4, lon)
    return math.degrees(math.atan2(b[0] - a[0], b[1] - a[1]))


def noise():
    rng = np.random.default_rng(272)
    waves = []
    for octave in range(9):
        length = 26000 / 1.9**octave
        for _ in range(7):
            way, start = rng.uniform(0, 2 * math.pi, 2)
            waves.append((2 * math.pi / length * math.cos(way), 2 * math.pi / length * math.sin(way), start, 1 / 1.75**octave))
    return waves


WAVES = noise()


def height(x, y):
    """Ridges: the sum of folded waves, a valley floor below."""
    x, y = np.asarray(x, np.float64), np.asarray(y, np.float64)
    total = np.zeros(np.broadcast(x, y).shape)
    for i in range(0, len(WAVES), 7):
        part = sum(np.sin(a * x + b * y + s) for a, b, s, _ in WAVES[i:i + 7]) / 2.6
        total += WAVES[i][3] * (1 - np.abs(part)).clip(-1, 1)
    return (total * 1350 - 900).clip(400, None) + 12 * np.sin(x / 90) * np.sin(y / 110)


def draw(x, y, direction, up, roll, tall):
    w, h = (1200, 1600) if tall else (1600, 1200)
    focal = LENS / 43.27 * math.hypot(4, 3) / 4 * max(w, h)
    eye = float(height(x, y)) + 2
    column, row = np.meshgrid(np.arange(w) + 0.5 - w / 2, np.arange(h) + 0.5 - h / 2)
    p, r = math.radians(up), math.radians(roll)
    a, b = column / focal, -row / focal
    right, top = a * math.cos(r) + b * math.sin(r), -a * math.sin(r) + b * math.cos(r)
    ahead, high = math.cos(p) - top * math.sin(p), math.sin(p) + top * math.cos(p)
    aside, above = np.degrees(np.arctan2(right, ahead)), high / np.hypot(right, ahead)
    ways = np.arange(aside.min() - 0.05, aside.max() + 0.05, 0.03)
    far = np.concatenate([np.arange(8, 2000, 8), np.geomspace(2000, 70000, 900)])
    angle = np.radians(direction + ways)[:, None]
    ex, ny = x + far * np.sin(angle), y + far * np.cos(angle)
    lie = height(ex, ny)
    slope = (lie - eye - far**2 * (1 - 0.13) / (2 * 6371000)) / far
    skyline = np.maximum.accumulate(slope, axis=1)
    which = ((aside - ways[0]) / 0.03).round().astype(int).clip(0, len(ways) - 1)
    hit = np.empty((h, w), np.int32)
    order = np.argsort(which, axis=None)
    flat, slopes, out = which.ravel()[order], above.ravel()[order], np.empty(h * w, np.int32)
    for i in range(len(ways)):
        lo, hi = np.searchsorted(flat, i), np.searchsorted(flat, i, side="right")
        out[order[lo:hi]] = np.searchsorted(skyline[i], slopes[lo:hi])
    hit = out.reshape(h, w)
    sky = hit >= len(far)
    at = hit.clip(0, len(far) - 1)
    px, py, d, z = ex[which, at], ny[which, at], far[at], lie[which, at]
    step = np.maximum(12, d / 300)
    dx, dy = (height(px + step, py) - height(px - step, py)) / (2 * step), (height(px, py + step) - height(px, py - step)) / (2 * step)
    light = ((-dx * -0.55 - dy * 0.35 + 0.75) / np.sqrt(dx**2 + dy**2 + 1)).clip(0.12, 1)[..., None]
    rng = np.random.default_rng(5)
    steep = np.hypot(dx, dy)[..., None]
    rock, grass, snow = np.array([118, 110, 102.0]), np.array([74, 98, 48.0]), np.array([236, 240, 246.0])
    ground = np.where(steep > 0.75, rock, grass)
    ground = np.where((z[..., None] > 1500) & (steep < 1.1), snow, ground)
    ground = ground * (0.45 + 0.65 * light) * (1 + 0.10 * rng.standard_normal((h, w, 1)))
    haze = (1 - np.exp(-d / 42000))[..., None]
    ground = ground * (1 - haze) + np.array([176, 196, 218.0]) * haze
    climb = (above / 0.6).clip(0, 1)[..., None]
    blue = np.array([186, 208, 232.0]) * (1 - climb) + np.array([64, 116, 190.0]) * climb
    picture = np.where(sky[..., None], blue + rng.normal(0, 1.5, (h, w, 1)), ground)
    return Image.fromarray(picture.clip(0, 255).astype(np.uint8))


def fraction(value, scale=10000):
    return int(round(abs(value) * scale)), scale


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
        raise SystemExit(f"land.py: Apple's note is there {data.count(entry)} times")
    return data.replace(entry, struct.pack(">HHI", 0x927C, 7, len(note)))


def notes(folder):
    """The same small photo with the note in three ways, for Properties.swift: which of them Apple's reader takes."""
    os.makedirs(folder, exist_ok=True)
    for name, version, right in (("numbers", None, False), ("bytes", None, True), ("bytes-and-version", 14, True)):
        exif = Image.Exif()
        exif[0x010F] = "Apple"
        part = exif.get_ifd(0x8769)
        part[0xA405], part[0xA002], part[0xA003], part[0x927C] = LENS, 64, 48, apple((-0.99, 0.02, 0.11), version)
        with open(os.path.join(folder, name + ".jpg"), "wb") as file:
            file.write(jpeg(Image.new("RGB", (64, 48)), exif, right, quality=93))


def save(folder, name, spec):
    x, y, direction, up, roll, other = spec
    tall = other.get("tall", False)
    picture = draw(x, y, direction, up, roll, tall)
    lat, lon = earth(*other.get("at", (x, y)))
    p, r = math.radians(up), math.radians(roll)
    level, lean = math.cos(p) * math.cos(r), math.cos(p) * math.sin(r)
    gravity = (lean, -level, math.sin(p)) if tall else (-level, -lean, math.sin(p))
    # The phone is never quite right about how it was held.
    gravity = (gravity[0] + 0.004, gravity[1] - 0.006, gravity[2] + 0.005)

    def degrees(value):
        whole = int(value)
        minutes = int((value - whole) * 60)
        return (whole, minutes, ((value - whole) * 60 - minutes) * 60)

    exif = Image.Exif()
    exif[0x010F], exif[0x0110] = "Apple", "invented"
    part = exif.get_ifd(0x8769)
    part[0xA405], part[0xA002], part[0xA003], part[0x927C] = LENS, picture.width, picture.height, apple(gravity)
    part[0x9000], part[0xA434] = b"0232", "invented back camera"
    place = exif.get_ifd(0x8825)
    place[1], place[2], place[3], place[4] = "N", degrees(lat), "E", degrees(lon)
    place[16], place[17] = "T", other.get("compass", (direction - north(x, y) + 6.87) % 360)
    place[29], place[7], place[31] = "2026:07:01", (10.0, 30.0, 0.0), 5.0
    with open(os.path.join(folder, name), "wb") as file:
        file.write(jpeg(picture, exif, quality=93))


def make(folder):
    os.makedirs(folder, exist_ok=True)
    for number, cell in enumerate(RINGS):
        line = (np.arange(CELLS) - (CELLS - 1) / 2) * cell
        written = (height(line[None, :], -line[:, None]) / STEP).round().astype(np.uint16)
        rgb = np.stack([written >> 8, written & 255, np.zeros_like(written)], -1).astype(np.uint8)
        Image.fromarray(rgb).save(os.path.join(folder, f"h{number}.webp"), lossless=True)
    place = {"name": "Land", "lon0": MERIDIAN, "sued": 0, "x": ORIGIN[0], "y": ORIGIN[1]}
    frame = {"ort": place, "ringe": [[0, 0, c] for c in RINGS], "zst": STEP, "zoff": 0.0}
    with open(os.path.join(folder, "angaben.json"), "w") as file:
        json.dump(frame, file)
    truth = {}
    for name, spec in PHOTOS.items():
        save(folder, name, spec)
        x, y, direction, up, roll, _ = spec
        truth[name] = {"direction": (direction - north(x, y)) % 360, "pitch": up, "roll": roll, "eye": float(height(x, y)) + 2}
    with open(os.path.join(folder, "truth.json"), "w") as file:
        json.dump(truth, file)
    places = [{"name": f"Ort {i}", "ort": earth(x, y), "hoehe": float(height(x, y)), "sehenswert": False}
              for i, (x, y) in enumerate(((0, 0), (1500, 900), (-2100, 1700)))]
    label = {"nummer": 1, "ort": "Land", "quellen": ["invented"], "reise": {"halte": places},
             "fotos": [{"datei": name, "halt": i % 3, "wer": "invented", "lizenz": "", "woher": ""} for i, name in enumerate(PHOTOS)]}
    with open(os.path.join(folder, "paket.json"), "w") as file:
        json.dump(label, file)
    with open(os.path.join(folder, "index.html"), "w") as file:
        file.write("<!doctype html>")


def pack(folder, target):
    with zipfile.ZipFile(target, "w", zipfile.ZIP_STORED) as file:
        for path, _, names in os.walk(folder):
            for name in sorted(names):
                whole = os.path.join(path, name)
                if name != "truth.json":
                    file.write(whole, "welt/" + os.path.relpath(whole, folder))
        print("LANDEN_LAND packed", len(file.namelist()), "files,", sum(i.file_size for i in file.infolist()) // 1_000_000, "MB")


if __name__ == "__main__":
    if sys.argv[1:2] == ["make"] and len(sys.argv) == 3:
        make(sys.argv[2])
    elif sys.argv[1:2] == ["notes"] and len(sys.argv) == 3:
        notes(sys.argv[2])
    elif sys.argv[1:2] == ["pack"] and len(sys.argv) == 4:
        pack(*sys.argv[2:])
    else:
        raise SystemExit(__doc__)
