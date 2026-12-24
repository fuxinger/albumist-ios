#!/usr/bin/env python3
"""Puts the drawn table of the start page's tiles (A197, draft „Auf dem Tisch“, E30-145) into the app's asset catalog.

    python3 tools/tile_pictures.py <folder „vorlagen“ of the draft>

Pictures: 600 pixels wide (1240 the wide ones), what the widest iPhone shows at three pixels a point; JPEG, light and dark, the passport
in German and English, and the passport's cover alone, flat, for the book. Masks: where a photo or the stamp is seen under the passport and the light, as the alpha of a small picture.
"""
import json
import os
import shutil
import sys

import numpy as np
from PIL import Image

SCALE, QUALITY = 3.35 / 4, 85
CATALOG = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "App/Albumist/Resources/Assets.xcassets/Table")
INFO = {"author": "xcode", "version": 1}


def smaller(image):
    return image.resize((round(image.width * SCALE), round(image.height * SCALE)), Image.LANCZOS)


def write(name, light, dark=None):
    """An image set: `light` and `dark` are (file ending, function that saves to a path)."""
    folder = os.path.join(CATALOG, name + ".imageset")
    os.makedirs(folder)
    images = []
    for look, given in (("", light), ("-dark", dark)):
        if given is None:
            continue
        ending, save = given
        save(os.path.join(folder, name + look + ending))
        entry = {"filename": name + look + ending, "idiom": "universal"}
        if look:
            entry = {"appearances": [{"appearance": "luminosity", "value": "dark"}], **entry}
        images.append(entry)
    contents(folder, {"images": images, "info": INFO})


def contents(folder, value):
    with open(os.path.join(folder, "Contents.json"), "w") as file:
        json.dump(value, file, indent=2, separators=(",", " : "))
        file.write("\n")


def picture(path, whole=False):
    image = Image.open(path).convert("RGB")
    image = image if whole else smaller(image)
    return ".jpg", lambda to: image.save(to, "JPEG", quality=QUALITY, subsampling=0, optimize=True)


def cover(path):
    """The passport's cover alone, flat. Its round corners are see-through in the drawing: the app cuts them, so they take the
    cloth beside them."""
    image = Image.open(path).convert("RGBA")
    flat = np.array(image.convert("RGB"))
    holes = np.array(image.getchannel("A")) < 255
    inner = flat[:, 60:-60].reshape(-1, 3)
    for row in np.flatnonzero(holes.any(axis=1)):
        solid = flat[row][~holes[row]]
        flat[row][holes[row]] = solid[-1] if len(solid) else np.median(inner, axis=0)
    width = 828
    image = Image.fromarray(flat).resize((width, round(width * image.height / image.width)), Image.LANCZOS)
    return ".jpg", lambda to: image.save(to, "JPEG", quality=82, optimize=True)


def mask(path, channel):
    alpha = smaller(Image.open(path).convert("RGB").getchannel(channel))
    black = Image.fromarray(np.zeros((alpha.height, alpha.width), np.uint8))
    return ".png", lambda to: Image.merge("LA", (black, alpha)).save(to, "PNG", optimize=True)


def main(source):
    shutil.rmtree(CATALOG, ignore_errors=True)
    os.makedirs(CATALOG)
    contents(CATALOG, {"info": INFO})
    both = lambda file: [picture(f"{source}/{look}/{file}.jpg") for look in ("hell", "dunkel")]
    for wide, end in (("", ""), ("Wide", "-breit")):
        write(f"TableGlobe{wide}", *both(f"kugel{end}"))
        write(f"TablePassGone{wide}", *both(f"pass-ohne{end}"))
        for language in ("de", "en"):
            write(f"TablePass{language.capitalize()}{wide}", *both(f"pass{end}.{language}"))
            write(f"TablePassEmpty{language.capitalize()}{wide}", *both(f"pass-leer{end}.{language}"))
        for name, file, count in (("Globe", "kugel", 2 if wide else 1), ("Pass", "pass", 3 if wide else 2), ("PassGone", "pass-ohne", 3 if wide else 2)):
            for number in range(count):
                write(f"Table{name}{wide}Print{number + 1}", mask(f"{source}/masken/{file}{end}-fotos.png", "RGB"[number]))
        write(f"TablePass{wide}Stamp", mask(f"{source}/masken/pass{end}-pass.png", "G"))
    for language in ("de", "en"):
        write(f"PassportCover{language.capitalize()}", *(cover(f"{source}/{look}/deckel.{language}.png") for look in ("hell", "dunkel")))
    write("TableGlobeLight", picture(f"{source}/hell/kugel-licht.jpg", whole=True))


if __name__ == "__main__":
    main(sys.argv[1])
