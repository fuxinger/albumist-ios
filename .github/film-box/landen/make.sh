#!/bin/bash
# The landscape of FilmBoxLanden.swift as one file: bash make.sh <work folder> <folder for the app>
# Asks for Python 3.11 to 3.13 (torch 2.7, the last coremltools 9 was tried with, knows none newer).
set -euo pipefail
WORK=$1 OUT=$2 HERE=$(cd "$(dirname "$0")" && pwd)
MODEL=https://huggingface.co/facebook/detr-resnet-50-panoptic/resolve/d53b52a799403a8867920f82c869e40732b47037
mkdir -p "$WORK/model" "$WORK/land" "$OUT"
PYTHON=
STORE=${RUNNER_TOOL_CACHE:-/none}/Python
for one in python3.12 python3.13 python3.11 "$STORE"/3.12.*/*/bin/python3 "$STORE"/3.1[13].*/*/bin/python3; do
  if command -v "$one" > /dev/null; then PYTHON=$one; break; fi
done
[ -n "$PYTHON" ] || { brew install --quiet python@3.12; PYTHON=$(brew --prefix)/bin/python3.12; }
SECONDS=0
"$PYTHON" -m venv "$WORK/python"
"$WORK/python/bin/pip" install --quiet --disable-pip-version-check torch==2.7.0 coremltools==9.0 numpy==2.6.0 pillow==13.0.0
echo "LANDEN_MAKE $("$PYTHON" --version), packages after $SECONDS s"
curl -fsSL --retry 3 -o "$WORK/model/pytorch_model.bin" "$MODEL/pytorch_model.bin"
curl -fsSL --retry 3 -o "$WORK/model/config.json" "$MODEL/config.json"
(cd "$WORK/model" && shasum -a 256 -c "$HERE/model.sha256")
echo "LANDEN_MAKE weights after $SECONDS s"
if [ "$(uname)" = Darwin ]; then
  "$WORK/python/bin/python" "$HERE/land.py" notes "$WORK/notes"
  xcrun --sdk macosx swiftc "$HERE/Properties.swift" -o "$WORK/properties"
  "$WORK/properties" "$WORK"/notes/*.jpg || true
  "$WORK/properties" "$WORK/notes/bytes-and-version.jpg" > /dev/null || { echo "::error title=Landen::Apple does not read how the phone was held"; exit 1; }
fi
"$WORK/python/bin/python" "$HERE/land.py" make "$WORK/land" &
LAND=$!
"$WORK/python/bin/python" "$HERE/network.py" make "$WORK/model" "$WORK/land/netz.mlpackage" 2>&1 | grep -E "LANDING_NETWORK|Error|error" || true
wait "$LAND"
[ -d "$WORK/land/netz.mlpackage" ] || { echo "::error title=Landen::the network was not made"; exit 1; }
echo "LANDEN_MAKE land and network after $SECONDS s"
if [ "$(uname)" = Darwin ]; then
  "$WORK/properties" "$WORK"/land/*.jpg
  "$WORK/python/bin/python" "$HERE/network.py" check "$WORK/model" "$WORK/land/netz.mlpackage" "$WORK"/land/{mountains,leaning,upright}.jpg
  echo "LANDEN_MAKE checked after $SECONDS s"
fi
"$WORK/python/bin/python" "$HERE/land.py" pack "$WORK/land" "$OUT/welt.zip"
cp "$WORK/land/truth.json" "$OUT/"
