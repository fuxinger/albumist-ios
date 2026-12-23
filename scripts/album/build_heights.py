#!/usr/bin/env python3
"""Builds App/Albumist/Map/Resources/TravelBookHeights.bin: how high the land lies, coarsely, for the whole world.

Source: "Terrain Tiles" of the AWS Open Data registry (https://registry.opendata.aws/terrain-tiles/), the terrarium pictures of level 6
(16,384 points for the whole world, about 1.7 km at 45 degrees). Levels 6 and 4 go into the file, level 4 averaged from level 6.

File: "TBH1", the number of levels, then per level its number and, for each of its 4^level pictures row by row, where its JPEG begins and
how long it is (0: only sea); then the JPEGs, 256 x 256 grey values, 255 * sqrt(height / 8,500 m). All numbers are UInt32, little endian.

    python3 scripts/album/build_heights.py <folder for the tiles>
"""
import io
import os
import struct
import sys
import urllib.request
from concurrent.futures import ProcessPoolExecutor, ThreadPoolExecutor

import numpy as np
from PIL import Image

LEVEL, COARSE, SIDE, HIGHEST, QUALITY = 6, 4, 256, 8500.0, 62
OUT = os.path.join(os.path.dirname(__file__), "..", "..", "App", "Albumist", "Map", "Resources", "TravelBookHeights.bin")
SOURCE = "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/6/{}/{}.png"


def path(folder, x, y):
    return os.path.join(folder, f"{x}_{y}.png")


def fetch(job):
    folder, x, y = job
    name = path(folder, x, y)
    if not os.path.exists(name) or os.path.getsize(name) < 50:
        data = urllib.request.urlopen(SOURCE.format(x, y), timeout=30).read()
        with open(name, "wb") as file:
            file.write(data)


def metres(folder, x, y):
    rgb = np.asarray(Image.open(path(folder, x, y)).convert("RGB")).astype(np.int32)
    return rgb[..., 0] * 256 + rgb[..., 1] + rgb[..., 2] / 256.0 - 32768


def packed(height):
    if height.max() <= 2:
        return b""
    grey = np.round(np.sqrt(np.clip(height, 0, HIGHEST) / HIGHEST) * 255).astype(np.uint8)
    out = io.BytesIO()
    Image.fromarray(grey).save(out, "JPEG", quality=QUALITY, optimize=True)
    return out.getvalue()


def fine(job):
    folder, x, y = job
    height = metres(folder, x, y)
    step = 1 << (LEVEL - COARSE)
    small = np.clip(height, 0, HIGHEST).reshape(SIDE // step, step, SIDE // step, step).mean(axis=(1, 3))
    return packed(height), small


def main():
    folder = sys.argv[1]
    os.makedirs(folder, exist_ok=True)
    wide = 1 << LEVEL
    jobs = [(folder, x, y) for y in range(wide) for x in range(wide)]
    with ThreadPoolExecutor(16) as pool:
        list(pool.map(fetch, jobs))
    with ProcessPoolExecutor() as pool:
        tiles = list(pool.map(fine, jobs, chunksize=64))
    small = np.block([[tiles[y * wide + x][1] for x in range(wide)] for y in range(wide)])
    few = 1 << COARSE
    coarse = [packed(small[y * SIDE:(y + 1) * SIDE, x * SIDE:(x + 1) * SIDE]) for y in range(few) for x in range(few)]
    levels = [(LEVEL, [tile[0] for tile in tiles]), (COARSE, coarse)]
    at = 8 + sum(4 + 8 * len(files) for _, files in levels)
    head, body = [b"TBH1", struct.pack("<I", len(levels))], []
    for level, files in levels:
        head.append(struct.pack("<I", level))
        for file in files:
            head.append(struct.pack("<II", at if file else 0, len(file)))
            at += len(file)
            body.append(file)
    with open(OUT, "wb") as file:
        file.write(b"".join(head + body))
    print(f"{os.path.getsize(OUT) / 1e6:.2f} MB, {sum(1 for tile in tiles if tile[0])} pictures of level {LEVEL}")


if __name__ == "__main__":
    main()
