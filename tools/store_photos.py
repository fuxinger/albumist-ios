#!/usr/bin/env python3
"""The public-domain travel photos of the App Store pictures (A83, Fuchs E30-14 of 1.12.2026).

Albumist's store screenshots, preview video and header images show a demo library of free travel
photos: CC0 or public domain only, each file's licence checked on Wikimedia Commons and written
down. Runs on a GitHub Linux runner (the agents' containers cannot reach Wikimedia), see
.github/workflows/store-photos.yml.

  candidates WANTED OUT   search Commons per trip, keep CC0/public-domain files only, write
                          OUT/candidates.json and one numbered contact sheet per trip
  fetch CHOSEN OUT        download the chosen files, check each licence again, strip the
                          metadata, scale to 1600 px on the long side and write OUT/LICENSES.json
                          (source page, licence, author, sha256 of the file we keep)
  check DIR               offline: every photo in DIR has exactly one licence entry, its licence
                          is allowed and its sha256 matches (no network; run in the Linux tests)
"""
from __future__ import annotations

import hashlib
import io
import json
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path

API = "https://commons.wikimedia.org/w/api.php"
# Wikimedia asks automated clients to name themselves; the public repository, nothing personal.
AGENT = "AlbumistStorePhotos/1.0 (https://github.com/fuxinger/albumist-ios; store screenshots)"
# Commons structured data: copyright licence CC0 (P275=Q6938433) or copyright status public
# domain (P6216=Q19652). The licence is checked again from the file page's own metadata below.
STATEMENTS = "haswbstatement:P275=Q6938433|P6216=Q19652"
# The licences we accept, as Commons' extmetadata "License" names them.
ALLOWED = {"cc0", "pd", "public domain"}
LONG_SIDE = 1600


def api(params: dict) -> dict:
    params = {**params, "format": "json", "formatversion": "2"}
    request = urllib.request.Request(API + "?" + urllib.parse.urlencode(params), headers={"User-Agent": AGENT})
    for attempt in range(4):
        try:
            with urllib.request.urlopen(request, timeout=60) as response:
                return json.load(response)
        except Exception:  # noqa: BLE001 - network: retry, then fail loudly
            if attempt == 3:
                raise
            time.sleep(2 ** attempt * 3)
    raise RuntimeError("unreachable")


def download(url: str) -> bytes:
    request = urllib.request.Request(url, headers={"User-Agent": AGENT})
    for attempt in range(4):
        try:
            with urllib.request.urlopen(request, timeout=120) as response:
                return response.read()
        except Exception:  # noqa: BLE001
            if attempt == 3:
                raise
            time.sleep(2 ** attempt * 3)
    raise RuntimeError("unreachable")


def plain(value: str) -> str:
    """extmetadata values are HTML; the text without tags."""
    import html
    import re
    return html.unescape(re.sub(r"<[^>]+>", "", value or "")).strip()


def licence_of(info: dict) -> dict | None:
    """The licence of a file from its own page's metadata, or None when it is not CC0/PD or has
    restrictions (personality rights, trademarks)."""
    meta = info.get("extmetadata", {})
    licence = plain(meta.get("License", {}).get("value", "")).lower()
    short = plain(meta.get("LicenseShortName", {}).get("value", ""))
    restrictions = plain(meta.get("Restrictions", {}).get("value", ""))
    if licence not in ALLOWED and short.lower() not in ALLOWED:
        return None
    if restrictions:
        return None
    return {
        "licence": short or licence,
        "licence_url": plain(meta.get("LicenseUrl", {}).get("value", "")),
        "author": plain(meta.get("Artist", {}).get("value", ""))[:200],
        "credit": plain(meta.get("Credit", {}).get("value", ""))[:200],
        "taken": plain(meta.get("DateTimeOriginal", {}).get("value", ""))[:40],
        "description": plain(meta.get("ImageDescription", {}).get("value", ""))[:300],
        # Where the photo was taken, when the file says so: the demo library puts it there.
        "lat": number(meta.get("GPSLatitude", {}).get("value")),
        "lon": number(meta.get("GPSLongitude", {}).get("value")),
    }


def number(value) -> float | None:
    try:
        return round(float(plain(str(value))), 5) if value not in (None, "") else None
    except ValueError:
        return None


def search(query: str, limit: int, thumb: int) -> list[dict]:
    data = api({
        "action": "query", "generator": "search", "gsrnamespace": "6", "gsrlimit": str(limit),
        "gsrsearch": f"{query} {STATEMENTS} filetype:bitmap filew:>1799",
        "prop": "imageinfo", "iiprop": "url|size|sha1|mime|extmetadata", "iiurlwidth": str(thumb),
    })
    found = []
    for page in data.get("query", {}).get("pages", []):
        info = (page.get("imageinfo") or [{}])[0]
        if info.get("mime") != "image/jpeg":
            continue
        licence = licence_of(info)
        if licence is None:
            continue
        found.append({
            "title": page["title"], "page": info.get("descriptionurl", ""), "url": info.get("url", ""),
            "thumb": info.get("thumburl", ""), "width": info.get("width"), "height": info.get("height"),
            "sha1": info.get("sha1", ""), **licence,
        })
    return found


def contact_sheet(trip: str, items: list[dict], out: Path) -> None:
    from PIL import Image, ImageDraw
    columns, tile_w, tile_h, label = 6, 300, 225, 26
    rows = (len(items) + columns - 1) // columns
    sheet = Image.new("RGB", (columns * tile_w, rows * (tile_h + label)), "white")
    draw = ImageDraw.Draw(sheet)
    for index, item in enumerate(items):
        x, y = (index % columns) * tile_w, (index // columns) * (tile_h + label)
        try:
            image = Image.open(io.BytesIO(download(item["thumb"]))).convert("RGB")
            image.thumbnail((tile_w - 6, tile_h - 6))
            sheet.paste(image, (x + (tile_w - image.width) // 2, y + (tile_h - image.height) // 2))
        except Exception as error:  # noqa: BLE001
            draw.text((x + 10, y + 10), f"error {error}"[:40], fill="red")
        draw.text((x + 6, y + tile_h + 4), f"{trip}-{index:02d} {item['width']}x{item['height']}", fill="black")
    sheet.save(out / f"sheet-{trip}.jpg", quality=80)


def candidates(wanted_path: Path, out: Path) -> None:
    wanted = json.loads(wanted_path.read_text())
    out.mkdir(parents=True, exist_ok=True)
    result = {}
    for trip, spec in wanted["trips"].items():
        seen, items = set(), []
        for query in spec["queries"]:
            for item in search(query, spec.get("per_query", 25), 400):
                if item["sha1"] in seen:
                    continue
                seen.add(item["sha1"])
                items.append({**item, "query": query})
        items = items[: spec.get("max", 48)]
        result[trip] = items
        contact_sheet(trip, items, out)
        print(f"{trip}: {len(items)} candidates", flush=True)
    (out / "candidates.json").write_text(json.dumps(result, indent=1, ensure_ascii=False))


def fetch(chosen_path: Path, out: Path) -> None:
    """chosen.json: {"trip": [{"title": "File:...", "name": "island-01"}, ...], ...}"""
    from PIL import Image
    chosen = json.loads(chosen_path.read_text())
    out.mkdir(parents=True, exist_ok=True)
    licences = []
    for trip, files in chosen.items():
        for entry in files:
            data = api({"action": "query", "titles": entry["title"], "prop": "imageinfo",
                        "iiprop": "url|size|sha1|mime|extmetadata", "iiurlwidth": "2400"})
            page = data["query"]["pages"][0]
            info = (page.get("imageinfo") or [{}])[0]
            licence = licence_of(info)
            if licence is None:
                sys.exit(f"{entry['title']}: licence is not CC0/public domain (any more), not taken")
            image = Image.open(io.BytesIO(download(info["thumburl"] or info["url"]))).convert("RGB")
            image.thumbnail((LONG_SIDE, LONG_SIDE), Image.LANCZOS)
            buffer = io.BytesIO()
            # No EXIF, no XMP: the demo library sets date and place itself (DemoLibraryPlan).
            image.save(buffer, "JPEG", quality=84, optimize=True, progressive=False)
            name = f"{entry['name']}.jpg"
            (out / name).write_bytes(buffer.getvalue())
            licences.append({
                "file": name, "trip": trip, "source": info.get("descriptionurl", ""), "title": page["title"],
                "commons_sha1": info.get("sha1", ""), "sha256": hashlib.sha256(buffer.getvalue()).hexdigest(),
                "width": image.width, "height": image.height, **licence,
            })
            print(f"{name}: {licence['licence']} ({image.width}x{image.height})", flush=True)
            time.sleep(0.3)
    (out / "LICENSES.json").write_text(json.dumps(licences, indent=1, ensure_ascii=False) + "\n")


def check(directory: Path) -> list[str]:
    """Problems with the photos in DIR (empty: all fine)."""
    problems = []
    licences = json.loads((directory / "LICENSES.json").read_text())
    by_file = {}
    for entry in licences:
        if entry["file"] in by_file:
            problems.append(f"{entry['file']}: listed twice")
        by_file[entry["file"]] = entry
        if entry["licence"].lower() not in ALLOWED:
            problems.append(f"{entry['file']}: licence {entry['licence']!r} is not CC0/public domain")
        if not entry.get("source", "").startswith("https://commons.wikimedia.org/"):
            problems.append(f"{entry['file']}: no Commons source page")
    for photo in sorted(directory.glob("*.jpg")):
        entry = by_file.pop(photo.name, None)
        if entry is None:
            problems.append(f"{photo.name}: no licence entry")
        elif hashlib.sha256(photo.read_bytes()).hexdigest() != entry["sha256"]:
            problems.append(f"{photo.name}: file differs from the one whose licence was checked")
    problems += [f"{name}: listed, but the file is missing" for name in by_file]
    return problems


def main() -> None:
    command, *args = sys.argv[1:]
    if command == "candidates":
        candidates(Path(args[0]), Path(args[1]))
    elif command == "fetch":
        fetch(Path(args[0]), Path(args[1]))
    elif command == "check":
        problems = check(Path(args[0]))
        print("\n".join(problems) or "all photos licensed")
        sys.exit(1 if problems else 0)
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
