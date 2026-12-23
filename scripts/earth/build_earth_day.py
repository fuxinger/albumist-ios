#!/usr/bin/env python3
"""The globe's day (E30-111): NASA's Blue Marble without its sea.

    python3 scripts/earth/build_earth_day.py bmng.jpg App/Albumist/Map/Resources/EarthMask.png App/Albumist/Map/Resources/EarthBlueMarble-5400.jpg

The globe shows this picture only on land the user has visited; its sea is drawn, not photographed. But a pixel here is 7 km wide: a
coast shares its pixels with the dark sea, and from afar a small island is one pixel among sea. Bornholm and the Azores were
black dots, every coast had a dark blue edge. So wherever the picture shows water, it gets the colour of the nearest land.
"""
import sys

import numpy as np
from PIL import Image
from scipy import ndimage

Image.MAX_IMAGE_PIXELS = None


def ramp(x, low, high):
    t = np.clip((x - low) / (high - low), 0, 1)
    return t * t * (3 - 2 * t)


def bluer(day):
    """How much more blue than the colours of the land a pixel is: leaves, sand and rock are below 0, the sea and its shallows above."""
    red, green, blue = day[..., 0], day[..., 1], day[..., 2]
    return (blue - np.maximum(red, green * 0.75)) / np.maximum(blue, 0.02)


def dryness(day, land):
    """1 where the picture shows land and nothing else, 0 where it shows water. Away from the sea every pixel stays as it is, and so do
    snow and ice."""
    blue, red = bluer(day), day[..., 0]                         # only snow and ice are blue and have much red
    sea = (land < 0.25) | ((blue > 0.15) & (red < 0.5))
    coast = ndimage.binary_dilation(sea, np.ones((3, 3), bool), iterations=2)
    mixed = ramp(blue, -0.50, -0.15) * (1 - ramp(red, 0.40, 0.60))
    return ((land > 0.25) * np.where(coast, 1 - mixed, 1)).astype(np.float32)


def halved(a):
    height, width = a.shape[:2]
    a = np.pad(a, ((0, height % 2), (0, width % 2), (0, 0)), "edge")
    return (a[::2, ::2] + a[1::2, ::2] + a[::2, 1::2] + a[1::2, 1::2]) / 4


def filled(day, dry):
    """Every pixel that is not `dry` gets the colour of the land round it: its nearest neighbours', and further out that of more and more."""
    if dry.min() >= 1 or min(day.shape[:2]) < 2:
        return day
    parts = halved(np.concatenate([day * dry[..., None], dry[..., None]], 2))
    weight = parts[..., 3]
    coarse = filled(parts[..., :3] / np.maximum(weight, 1e-6)[..., None], np.minimum(weight * 4, 1))
    height, width = day.shape[:2]
    wide = [np.asarray(Image.fromarray(coarse[..., k]).resize((width + width % 2, height + height % 2), Image.BILINEAR))[:height, :width] for k in range(3)]
    return day * dry[..., None] + np.dstack(wide) * (1 - dry[..., None])


def main(source, mask, out):
    picture = Image.open(source).convert("RGB")
    day = np.asarray(picture, np.float32) / 255
    land = np.asarray(Image.open(mask).getchannel(2).resize(picture.size, Image.BILINEAR), np.float32) / 255
    dry = dryness(day, land)
    Image.fromarray((filled(day, dry) * 255).round().astype(np.uint8)).save(out, quality=88, subsampling=0)
    print(f"land {(land > 0.25).mean():.3f} of the picture, {1 - dry[land > 0.25].mean():.3f} of it was water")


if __name__ == "__main__":
    main(*sys.argv[1:])
