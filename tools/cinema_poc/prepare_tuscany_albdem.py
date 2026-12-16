#!/usr/bin/env python3
"""Erzeugt das deterministische Geodaten-Bundle `tuscany_poc.albdem` für den
24-Sekunden-Toskana-PoC (Montepulciano -> San Quirico d'Orcia -> Montalcino).

Ausgabestruktur (`tuscany_poc.albdem/`):
  - manifest.json      : Metadaten, Projektion, Attribution, SHA-256-Prüfsummen
  - height_u16.png     : 2048x2048, 16-Bit PNG, linear [0 m .. 1800 m] (~0,0275 m/Stufe)
  - landcover_u8.png   : 2048x2048, 8-Bit PNG, 6 kompakte Shader-Klassen (0..5)
  - height_coarse.json : 64x64-Gitter (Meter) für plattformfreie Linux-Kollisionstests
"""

from __future__ import annotations

import argparse
import hashlib
import json
import shutil
import subprocess
import sys
import urllib.request
from pathlib import Path
from typing import Dict, List

import numpy as np
from PIL import Image

# ENU-Ankerpunkt bewusst bei 11.6100° E: bleibt strikt < 12.0° E (nur 2 DEM- + 1 WC-Kachel)
ORIGIN_LAT = 43.0750
ORIGIN_LON = 11.6100
GRID_SIZE = 2048
TEXEL_METERS = 30.0
EXTENT_METERS = GRID_SIZE * TEXEL_METERS  # 61440.0 m (±30720 m)
HALF_EXTENT = EXTENT_METERS / 2.0
MIN_ELEVATION_M = 0.0
MAX_ELEVATION_M = 1800.0  # deckt u. a. Monte Amiata (1738 m) im Südhorizont ab
COARSE_GRID_SIZE = 64

PROJ_AEQD = (
    f"+proj=aeqd +lat_0={ORIGIN_LAT:.6f} +lon_0={ORIGIN_LON:.6f} "
    "+datum=WGS84 +units=m +no_defs"
)

DEM_SOURCES = [
    (
        "Copernicus_DSM_COG_10_N43_00_E011_00_DEM.tif",
        "https://copernicus-dem-30m.s3.amazonaws.com/"
        "Copernicus_DSM_COG_10_N43_00_E011_00_DEM/"
        "Copernicus_DSM_COG_10_N43_00_E011_00_DEM.tif",
    ),
    (
        "Copernicus_DSM_COG_10_N42_00_E011_00_DEM.tif",
        "https://copernicus-dem-30m.s3.amazonaws.com/"
        "Copernicus_DSM_COG_10_N42_00_E011_00_DEM/"
        "Copernicus_DSM_COG_10_N42_00_E011_00_DEM.tif",
    ),
]

WORLDCOVER_SOURCE = (
    "ESA_WorldCover_10m_2021_v200_N42E009_Map.tif",
    "https://esa-worldcover.s3.eu-central-1.amazonaws.com/v200/2021/map/"
    "ESA_WorldCover_10m_2021_v200_N42E009_Map.tif",
)

# ESA WorldCover 2021 Klassen -> 6 kompakte Metal-Shader-Klassen
# 0 = Wasser, 1 = Wald/Zypressen, 2 = Busch/Macchia, 3 = Acker/Wiese, 4 = Fels/Kahl, 5 = Siedlung
WORLDCOVER_TO_SHADER: Dict[int, int] = {
    80: 0,   # Permanent water bodies
    90: 0,   # Herbaceous wetland
    95: 0,   # Mangroves
    10: 1,   # Tree cover
    20: 2,   # Shrubland
    30: 3,   # Grassland
    40: 3,   # Cropland
    60: 4,   # Bare / sparse vegetation
    70: 4,   # Snow and ice
    100: 4,  # Moss and lichen
    50: 5,   # Built-up
}

ATTRIBUTIONS = [
    {
        "dataset": "Copernicus DEM GLO-30",
        "license": "Copernicus DEM License (commercial use permitted with attribution)",
        "credit": "© DLR e.V. 2010–2014 and © Airbus Defence and Space GmbH 2014–2018 "
        "provided under COPERNICUS by the European Union and ESA; all rights reserved.",
    },
    {
        "dataset": "ESA WorldCover 2021 v200",
        "license": "CC BY 4.0",
        "credit": "© ESA WorldCover project 2021 / Contains modified Copernicus Sentinel data (2021) "
        "processed by ESA WorldCover consortium.",
    },
]


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def ensure_gdal() -> None:
    if shutil.which("gdalwarp") is None:
        sys.exit("Fehler: `gdalwarp` nicht im PATH gefunden (unter Ubuntu: `apt-get install gdal-bin`).")


def download_if_needed(url: str, dest: Path, skip_download: bool) -> None:
    if dest.exists():
        print(f"[cache] {dest.name}")
        return
    if skip_download:
        sys.exit(f"Fehler: Datei fehlt im Cache und --skip-download aktiv: {dest}")
    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp = dest.with_suffix(dest.suffix + ".part")
    print(f"[download] {url}")
    urllib.request.urlretrieve(url, tmp)
    tmp.replace(dest)


def run_gdalwarp(inputs: List[Path], output: Path, resampling: str, ot: str, extra: List[str]) -> None:
    cmd = [
        "gdalwarp",
        "-overwrite",
        "-t_srs", PROJ_AEQD,
        "-te", str(-HALF_EXTENT), str(-HALF_EXTENT), str(HALF_EXTENT), str(HALF_EXTENT),
        "-ts", str(GRID_SIZE), str(GRID_SIZE),
        "-r", resampling,
        "-ot", ot,
        *extra,
        *[str(p) for p in inputs],
        str(output),
    ]
    print(f"[gdalwarp] {' '.join(cmd)}")
    subprocess.run(cmd, check=True)


def load_tiff_array(path: Path) -> np.ndarray:
    with Image.open(path) as img:
        arr = np.array(img)
    if arr.shape != (GRID_SIZE, GRID_SIZE):
        raise ValueError(f"Unerwartete Rastergröße für {path}: {arr.shape}")
    return arr


def quantize_height_u16(height_m: np.ndarray) -> np.ndarray:
    clamped = np.clip(height_m.astype(np.float64), MIN_ELEVATION_M, MAX_ELEVATION_M)
    scaled = np.rint((clamped - MIN_ELEVATION_M) / (MAX_ELEVATION_M - MIN_ELEVATION_M) * 65535.0)
    return scaled.astype(np.uint16)


def remap_landcover(wc: np.ndarray) -> np.ndarray:
    lut = np.full(256, 3, dtype=np.uint8)  # Default: Acker/Wiese
    for src_code, dst_class in WORLDCOVER_TO_SHADER.items():
        lut[src_code] = dst_class
    return lut[wc.astype(np.uint8)]


def downsample_coarse_max(height_m: np.ndarray, target: int) -> List[List[float]]:
    """Konservatives 64x64-Höhengitter (Block-Maximum) für sichere Kollisionsprüfung auf Linux."""
    factor = GRID_SIZE // target
    blocks = height_m.reshape(target, factor, target, factor)
    coarse = np.max(blocks, axis=(1, 3))
    return [[round(float(v), 1) for v in row] for row in coarse]


def verify_bundle(bundle_dir: Path) -> None:
    manifest_path = bundle_dir / "manifest.json"
    if not manifest_path.exists():
        sys.exit(f"Fehler: Manifest fehlt unter {manifest_path}")
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    for name, expected_hash in manifest["files"].items():
        file_path = bundle_dir / name
        if not file_path.exists():
            sys.exit(f"Fehler: Datei fehlt: {file_path}")
        actual = sha256_file(file_path)
        if actual != expected_hash:
            sys.exit(f"SHA-256-Abweichung für {name}: erwartet {expected_hash}, erhalten {actual}")
    print(f"[ok] Alle {len(manifest['files'])} Dateien in {bundle_dir} bytegenau verifiziert.")


def build_bundle(cache_dir: Path, bundle_dir: Path, skip_download: bool) -> None:
    ensure_gdal()
    work_dir = cache_dir / "work"
    work_dir.mkdir(parents=True, exist_ok=True)
    bundle_dir.mkdir(parents=True, exist_ok=True)

    dem_inputs: List[Path] = []
    source_hashes: Dict[str, str] = {}
    for filename, url in DEM_SOURCES:
        dst = cache_dir / filename
        download_if_needed(url, dst, skip_download)
        dem_inputs.append(dst)
        source_hashes[filename] = sha256_file(dst)

    wc_name, wc_url = WORLDCOVER_SOURCE
    wc_path = cache_dir / wc_name
    download_if_needed(wc_url, wc_path, skip_download)
    source_hashes[wc_name] = sha256_file(wc_path)

    dem_warped = work_dir / "dem_enu_f32.tif"
    wc_warped = work_dir / "landcover_enu_u8.tif"

    run_gdalwarp(dem_inputs, dem_warped, resampling="cubic", ot="Float32", extra=["-dstnodata", "0"])
    run_gdalwarp([wc_path], wc_warped, resampling="mode", ot="Byte", extra=[])

    height_f32 = load_tiff_array(dem_warped)
    height_u16 = quantize_height_u16(height_f32)
    landcover_u8 = remap_landcover(load_tiff_array(wc_warped))

    # Hinweis zur Bildorientierung: Zeile 0 = Nord (+HALF_EXTENT), Spalte 0 = West (-HALF_EXTENT)
    height_png = bundle_dir / "height_u16.png"
    landcover_png = bundle_dir / "landcover_u8.png"
    coarse_json = bundle_dir / "height_coarse.json"

    # Pillow 13 takes the mode from the array's type ("I;16" for little-endian uint16, "L" for uint8); an explicit
    # mode argument fails there (A143 proof, 16.12.2026).
    Image.fromarray(np.ascontiguousarray(height_u16, dtype="<u2")).save(height_png, optimize=True)
    Image.fromarray(np.ascontiguousarray(landcover_u8, dtype=np.uint8)).save(landcover_png, optimize=True)

    coarse_payload = {
        "gridSize": COARSE_GRID_SIZE,
        "extentMeters": EXTENT_METERS,
        "aggregation": "block_max_meters",
        "rowsNorthToSouth": downsample_coarse_max(height_f32, COARSE_GRID_SIZE),
    }
    coarse_json.write_text(json.dumps(coarse_payload, separators=(",", ":")), encoding="utf-8")

    class_counts = {str(c): int(np.sum(landcover_u8 == c)) for c in range(6)}

    manifest = {
        "formatVersion": 1,
        "bundleId": "tuscany_poc",
        "projection": {
            "kind": "aeqd_wgs84",
            "proj4": PROJ_AEQD,
            "originLatitude": ORIGIN_LAT,
            "originLongitude": ORIGIN_LON,
            "extentMeters": EXTENT_METERS,
            "gridSize": GRID_SIZE,
            "texelMeters": TEXEL_METERS,
            "rowZeroIsNorth": True,
        },
        "elevation": {
            "minMeters": MIN_ELEVATION_M,
            "maxMeters": MAX_ELEVATION_M,
            "measuredMinMeters": round(float(np.min(height_f32)), 2),
            "measuredMaxMeters": round(float(np.max(height_f32)), 2),
            "stepMeters": round((MAX_ELEVATION_M - MIN_ELEVATION_M) / 65535.0, 6),
        },
        "landcoverClasses": {
            "0": "water",
            "1": "forest_cypress",
            "2": "shrub_macchia",
            "3": "cropland_grass",
            "4": "bare_rock",
            "5": "settlement",
        },
        "landcoverPixelCounts": class_counts,
        "files": {
            "height_u16.png": sha256_file(height_png),
            "landcover_u8.png": sha256_file(landcover_png),
            "height_coarse.json": sha256_file(coarse_json),
        },
        "sourceTilesSHA256": source_hashes,
        "attributions": ATTRIBUTIONS,
    }
    manifest_path = bundle_dir / "manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    print(
        f"[fertig] {bundle_dir} | Höhe: {manifest['elevation']['measuredMinMeters']}.."
        f"{manifest['elevation']['measuredMaxMeters']} m | "
        f"height_u16.png: {height_png.stat().st_size / 1024:.0f} KB | "
        f"landcover_u8.png: {landcover_png.stat().st_size / 1024:.0f} KB"
    )


def main() -> None:
    parser = argparse.ArgumentParser(description="Erzeugt oder prüft tuscany_poc.albdem")
    parser.add_argument("--cache-dir", type=Path, default=Path(".cache/albdem"))
    parser.add_argument("--output-dir", type=Path, default=Path("App/AlbumistTests/FilmProof/Data/tuscany_poc.albdem"))
    parser.add_argument("--skip-download", action="store_true")
    parser.add_argument("--verify-only", action="store_true")
    args = parser.parse_args()

    if args.verify_only:
        verify_bundle(args.output_dir)
    else:
        build_bundle(args.cache_dir, args.output_dir, args.skip_download)
        verify_bundle(args.output_dir)


if __name__ == "__main__":
    main()
