#!/usr/bin/env python3
"""The globe's mask (E30-111): which country lies where, and how far the nearest border is.

    EARTH_SHAPES_OUT=/tmp/shapes.json swift test --filter EarthShapesDump
    python3 scripts/earth/build_earth_mask.py /tmp/shapes.json App/Albumist/Map/Resources/EarthMask.png Sources/AlbumistMap/EarthCountries.swift

Painted from the same shapes as the passport's map (`AtlasShape`, Natural Earth, public domain), so the globe colours what the
passport counts, and a disputed area is never anybody's colour (Fuchs 18.11.2026). 4096 x 2048, equirectangular, north up:

- red: the distance to the nearest border or coast, 4 steps per pixel at the equator (9.8 km), 128 on the line, more inside land;
- green: the country, its place in `EarthCountries.codes` from 1 on; 255 for land nobody colours; at sea the nearest land;
- blue: how much of the pixel is land.
"""
import json
import math
import sys
from concurrent.futures import ProcessPoolExecutor

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

WIDTH, HEIGHT = 8192, 4096          # painted twice as large as kept
NOBODY = 255
BANDS, REACH = 64, 72               # the distances are worked out in bands, each with this many rows of its neighbours
SMALL = 110                         # islands of fewer pixels get no bright border: they would be white specks
FULL = IDS = LARGE = None


def painted(shape, onto=None):
    """The pixels inside a shape: its rings one over the other, so a lake in a country is none of it."""
    points = [[((ring[i] + 180) / 360 * WIDTH - 0.5, (90 - ring[i + 1]) / 180 * HEIGHT - 0.5) for i in range(0, len(ring), 2)] for ring in shape["rings"]]
    points = [ring for ring in points if len(ring) >= 3]
    if not points:
        return None
    left = max(0, int(min(x for r in points for x, _ in r)) - 1)
    top = max(0, int(min(y for r in points for _, y in r)) - 1)
    right = min(WIDTH, int(max(x for r in points for x, _ in r)) + 2)
    bottom = min(HEIGHT, int(max(y for r in points for _, y in r)) + 2)
    inside = np.zeros((bottom - top, right - left), bool)
    for ring in points:
        x0, y0 = max(left, int(min(x for x, _ in ring)) - 1), max(top, int(min(y for _, y in ring)) - 1)
        x1, y1 = min(right, int(max(x for x, _ in ring)) + 2), min(bottom, int(max(y for _, y in ring)) + 2)
        if x1 <= x0 or y1 <= y0:
            continue
        part = Image.new("1", (x1 - x0, y1 - y0), 0)
        ImageDraw.Draw(part).polygon([(x - x0, y - y0) for x, y in ring], fill=1)
        inside[y0 - top:y1 - top, x0 - left:x1 - left] ^= np.asarray(part)
    return (slice(top, bottom), slice(left, right)), inside


def countries(shapes):
    codes = sorted({s["code"] for s in shapes if s["code"]})
    assert len(codes) < NOBODY, len(codes)
    number = {code: i + 1 for i, code in enumerate(codes)}
    ids = np.zeros((HEIGHT, WIDTH), np.uint8)
    order = sorted((s for s in shapes if not s["over"]), key=lambda s: -max((len(r) for r in s["rings"]), default=0))
    for shape in order:
        found = painted(shape)
        if found:
            where, inside = found
            ids[where][inside] = number.get(shape["code"], NOBODY)
    for shape in shapes:          # a disputed area inside other countries' land, and only there
        if shape["over"]:
            where, inside = painted(shape)
            part = ids[where]
            part[inside & np.isin(part, [number[c] for c in shape["over"] if c in number])] = NOBODY
    return codes, ids


def band(k):
    rows = HEIGHT // BANDS
    first, last = max(0, k * rows - REACH), min(HEIGHT, (k + 1) * rows + REACH)
    land = LARGE[first:last]
    land = np.concatenate([land[:, -160:], land, land[:, :160]], 1)
    narrow = max(0.04, math.cos(math.radians(90 - (k + 0.5) * rows / HEIGHT * 180)))      # a pixel is narrower near the poles
    edge = np.zeros(land.shape, bool)
    across, down = land[:, 1:] != land[:, :-1], land[1:] != land[:-1]
    edge[:, 1:] |= across
    edge[:, :-1] |= across
    edge[1:] |= down
    edge[:-1] |= down
    if edge.any():
        away = ndimage.distance_transform_edt(~edge, sampling=(1, narrow)).astype(np.float32) + 0.5
        near = land
        if (land > 0).any():
            near = land[tuple(ndimage.distance_transform_edt(land == 0, sampling=(1, narrow), return_distances=False, return_indices=True))]
    else:
        away, near = np.full(land.shape, 999, np.float32), land
    own = (slice(k * rows - first, (k + 1) * rows - first), slice(160, -160))
    here = land[own] > 0
    away, near = np.where(here, away[own], -away[own]), np.ascontiguousarray(near[own])
    full = IDS[k * rows:(k + 1) * rows]
    island = (full > 0) & ~here
    away[island], near[island] = 5, full[island]
    return away, near


def main(source, picture, table):
    global IDS, LARGE
    codes, IDS = countries(json.load(open(source)))
    labels, count = ndimage.label(IDS > 0)
    large = np.bincount(labels.ravel(), minlength=count + 1) >= SMALL
    large[0] = False
    LARGE = np.where(large[labels], IDS, 0).astype(np.uint8)
    with ProcessPoolExecutor() as pool:
        bands = list(pool.map(band, range(BANDS)))
    half = (HEIGHT // 2, 2, WIDTH // 2, 2)
    away = np.concatenate([b[0] for b in bands]).reshape(half).mean((1, 3))
    near = np.concatenate([b[1] for b in bands])[::2, ::2]
    land = (IDS > 0).reshape(half).mean((1, 3))
    red = np.clip(128 + away * 4, 0, 255).round().astype(np.uint8)
    Image.fromarray(np.dstack([red, near, (land * 255).astype(np.uint8)])).save(picture, optimize=True)
    missing = [c for i, c in enumerate(codes) if not (near == i + 1).any()]
    lines = [" ".join(codes[i:i + 40]) for i in range(0, len(codes), 40)]
    with open(table, "w") as out:
        out.write('''/// The countries of the globe's mask (`EarthMask.png`), by their number in it from 1 on. Written by
/// `scripts/earth/build_earth_mask.py` with the picture: change neither alone.
public enum EarthCountries {
    /// Land nobody colours: a disputed area, the Antarctic, land without a country's code.
    public static let nobody = 255

    public static let codes: [String] = """
    ''' + "\n    ".join(lines) + '''
    """.split(whereSeparator: \\.isWhitespace).map(String.init)

    /// Too small for a pixel of their own in the picture: a dot stands for their colour however near the earth is.
    public static let withoutPixel: Set<String> = [''' + ", ".join(f'"{c}"' for c in missing) + ''']

    /// The number of each code.
    public static let numbers = Dictionary(uniqueKeysWithValues: codes.enumerated().map { ($0.element, $0.offset + 1) })
}
''')
    print(len(codes), "countries, too small for a pixel of their own:", " ".join(missing) or "none")


if __name__ == "__main__":
    main(*sys.argv[1:])
