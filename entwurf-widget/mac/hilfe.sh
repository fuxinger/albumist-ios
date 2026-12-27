# Helpers of the rounds.
P=/tmp/probe; OUT=$P/out; DD=$P/dd; ROOT=$PWD; W=$ROOT/entwurf-widget; APP=app.albumist.widgetprobe
udid() {
  if [ -f "$P/udid-$1" ]; then cat "$P/udid-$1"; return; fi
  if [ "$1" = se ]; then python3 .github/scripts/ui_tests.py pick --device se; else
    xcrun simctl list devices available -j | python3 .github/scripts/pick_simulator.py --role "$1"; fi | tee "$P/udid-$1"
}
deutsch() { # before the first start: the simulator speaks German
  python3 - "$1" <<'PY'
import os, plistlib, sys
folder = os.path.expanduser(f"~/Library/Developer/CoreSimulator/Devices/{sys.argv[1]}/data/Library/Preferences")
os.makedirs(folder, exist_ok=True)
path = os.path.join(folder, ".GlobalPreferences.plist")
old = plistlib.load(open(path, "rb")) if os.path.exists(path) else {}
old.update(AppleLanguages=["de-DE"], AppleLocale="de_DE", AppleKeyboards=["de_DE@sw=QWERTZ;hw=Automatic"])
plistlib.dump(old, open(path, "wb"), fmt=plistlib.FMT_BINARY)
PY
}
start() { deutsch "$1"; xcrun simctl boot "$1"; xcrun simctl bootstatus "$1" -b > /dev/null; }
leiste() { # leiste UDID 11:20
  xcrun simctl status_bar "$1" override --time "$2" --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 \
    --batteryState charged --batteryLevel 100
}
bau() { # bau UDID
  (cd "$W" && xcodegen generate --quiet && xcodebuild build-for-testing -project Widgetprobe.xcodeproj -scheme Probe -destination "id=$1" \
    -derivedDataPath "$DD" COMPILER_INDEX_STORE_ENABLE=NO) > "$OUT/bau.log" 2>&1
  local ok=$?
  grep -E "error:|warning: .*Widget|BUILD (FAILED|SUCCEEDED)" "$OUT/bau.log" | sort -u | head -40
  return $ok
}
schritte() { # schritte UDID < steps
  cat > "$P/schritte.txt"
  xcodebuild test-without-building -project "$W/Widgetprobe.xcodeproj" -scheme Probe -destination "id=$1" -derivedDataPath "$DD" \
    -only-testing:ProbeUITests > "$OUT/test-$(date +%s).log" 2>&1
  cat "$OUT/schritte-log.txt"
  cp "$OUT/schritte-log.txt" "$OUT/schritte-log-$(date +%s).txt"
}
# bilder siena            one photo per size, as `fest` says       bilder morgen,siena,… 6    a day, six seconds each   (WELCHE=-se: the small iPhone)
bilder() { rm -rf "$P/Fotos"; cp -R "$W/Fotos" "$P/Fotos"; python3 - "$W/Fotos/probe${WELCHE:-}.json" "$P/probe.json" "$@" <<'PY'
import json, sys
probe = json.load(open(sys.argv[1]))
if len(sys.argv) > 3: probe["folge"] = sys.argv[3].split(",")
if len(sys.argv) > 4: probe["schritt"] = float(sys.argv[4])
json.dump(probe, open(sys.argv[2], "w"))
PY
}
