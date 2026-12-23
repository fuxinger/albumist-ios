#!/usr/bin/env python3
"""The globe's relief, night lights and depth of the sea (E30-111), three grey pictures in one:

    python3 scripts/earth/build_earth_detail.py SR_50M.tif night.jpg OB_50M.tif App/Albumist/Map/Resources/EarthDetail.jpg

- red: the relief of the land (Natural Earth, "Shaded Relief" 1:50m, public domain), as brightness against its surroundings: plains
  are 128 everywhere, only mountains and valleys are left;
- green: the lights of the night (NASA), without the blue of land and ice;
- blue: how shallow the sea is (Natural Earth, "Ocean Bottom" 1:50m, public domain).
"""
import sys

import numpy as np
from PIL import Image, ImageFilter

Image.MAX_IMAGE_PIXELS = None
SIZE = (5400, 2700)


def relief(path):
    grey = Image.open(path).convert("L").resize(SIZE, Image.LANCZOS)
    around = grey.resize((1350, 675), Image.BOX).filter(ImageFilter.GaussianBlur(9)).resize(SIZE, Image.BICUBIC)
    return np.clip(128 + (np.asarray(grey, np.int16) - np.asarray(around, np.int16)) * 2.6, 0, 255).astype(np.uint8)


def lights(path):
    night = np.asarray(Image.open(path).convert("RGB"), np.int16)
    warm = np.clip((night[..., 0] - 14 - (night[..., 2] - 40).clip(0) * 0.5) * 1.55, 0, 255).astype(np.uint8)
    return np.asarray(Image.fromarray(warm).resize(SIZE, Image.LANCZOS))


def shallows(path):
    # The red falls with the depth. Only the large shapes: ridges and trenches would make the calm sea restless.
    red = Image.open(path).convert("RGB").getchannel(0).resize((1350, 675), Image.BOX).filter(ImageFilter.GaussianBlur(5)).resize(SIZE, Image.BICUBIC)
    # The land has one red everywhere, the shelves nearly the same; the deep sea is one calm colour.
    shelf = float(np.bincount(np.asarray(red).ravel()).argmax())
    return np.clip(80 + 175 * (np.asarray(red, np.float32) / shelf).clip(0, 1) ** 12, 0, 255).astype(np.uint8)


if __name__ == "__main__":
    land, night, sea, out = sys.argv[1:]
    Image.fromarray(np.dstack([relief(land), lights(night), shallows(sea)])).save(out, quality=84, subsampling=0)
