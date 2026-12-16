#!/bin/bash
# A143 proof branch only (Gemini's film probe, never in main): the probe's data, made on the Mac while the app builds.
# Usage: bash tools/cinema_poc/mac_prep.sh <dir>  (from the repository root). Writes <dir>/prep.ok when everything is
# there and always <dir>/prep.done at the end; the build step waits for prep.done.
set -uo pipefail
OUT="$1"
mkdir -p "$OUT"
START=$(date +%s)

prep() {
  # gdalwarp for Gemini's script (Copernicus DEM GLO-30 + ESA WorldCover), ffmpeg for the smaller copy of the film.
  brew install --quiet gdal ffmpeg || return 1
  echo "A143_PREP brew seconds=$(( $(date +%s) - START ))"
  python3 -m venv "$OUT/venv" || return 1
  "$OUT/venv/bin/pip" install --quiet numpy pillow huggingface_hub || return 1
  PATH="$OUT/venv/bin:$PATH" python3 tools/cinema_poc/prepare_tuscany_albdem.py \
    --cache-dir "$OUT/raw" --output-dir "$OUT/tuscany_poc.albdem" || return 1
  echo "A143_PREP terrain seconds=$(( $(date +%s) - START ))"
  # Depth Anything V2 Small as Core ML (Apple's conversion, Apache-2.0), as Gemini's workflow loads it.
  "$OUT/venv/bin/python3" - "$OUT/Models" <<'PY' || return 1
import sys
from huggingface_hub import snapshot_download
snapshot_download(repo_id="apple/coreml-depth-anything-v2-small",
                  allow_patterns=["DepthAnythingV2SmallF16.mlpackage/*"], local_dir=sys.argv[1])
PY
  [ -d "$OUT/Models/DepthAnythingV2SmallF16.mlpackage" ] && [ -d "$OUT/tuscany_poc.albdem" ]
}

if prep; then touch "$OUT/prep.ok"; fi
echo "A143_PREP done seconds=$(( $(date +%s) - START )) ok=$([ -f "$OUT/prep.ok" ] && echo 1 || echo 0)"
rm -rf "$OUT/raw"
touch "$OUT/prep.done"
