#!/bin/bash
# The short Mac proof of the sun widget (A254, E30-203). Questions: does Xcode build the extension and the app, do both programs share a folder,
# does the app make the pictures out of photos on Apple's system, do the widgets show them in three sizes, does the sun set at a tap and does the
# next one open Albumist? Only free photos (CC0) and Albumist's own landscapes. The most certain red comes first.
P=/tmp/probe; OUT=$P/out; W=$PWD/widget-beweis; mkdir -p "$OUT" $P/fotos; START=$(date +%s); RED=0
note() { echo "PROOF $(( $(date +%s) - START )) s: $*" | tee -a "$OUT/ergebnis.txt"; }
within() { python3 -c 'import subprocess, sys; sys.exit(subprocess.run(sys.argv[2:], timeout=int(sys.argv[1])).returncode)' "$@"; }
errors() { grep -E "error:|BUILD (FAILED|SUCCEEDED)|warning: .*(SunWidget|idget|ntent)" "$1" | grep -v /SourcePackages/ | sort -u | cut -c1-400 | head -40; }
U=$(xcrun simctl list devices available -j | python3 .github/scripts/pick_simulator.py --role pro)
python3 - "$U" <<'PY'
import os, plistlib, sys
folder = os.path.expanduser(f"~/Library/Developer/CoreSimulator/Devices/{sys.argv[1]}/data/Library/Preferences")
os.makedirs(folder, exist_ok=True)
path = os.path.join(folder, ".GlobalPreferences.plist")
old = plistlib.load(open(path, "rb")) if os.path.exists(path) else {}
old.update(AppleLanguages=["de-DE"], AppleLocale="de_DE")
plistlib.dump(old, open(path, "wb"), fmt=plistlib.FMT_BINARY)
PY
cp "$W/SunWidgetProof.swift" App/AlbumistTests/
(cd App && xcodegen generate --quiet); (cd "$W" && xcodegen generate --quiet)

# 1. The extension alone, as the archive for the iPhone has it.
(cd App && xcodebuild build -project Albumist.xcodeproj -target AlbumistWidget -configuration Release -sdk iphoneos SYMROOT=$P/geraet \
  COMPILER_INDEX_STORE_ENABLE=NO CODE_SIGNING_ALLOWED=NO) > "$OUT/geraet.log" 2>&1; ok=$?
errors "$OUT/geraet.log"; note "extension for the iPhone, Release: exit $ok"
[ $ok = 0 ] || { tail -30 "$OUT/geraet.log"; exit 1; }
X=$(find $P/geraet -name AlbumistWidget.appex -maxdepth 3 | head -1)
plutil -p "$X/Info.plist" | grep -E "CFBundleIdentifier|CFBundleVersion|CFBundleShortVersionString|ExtensionPoint|MinimumOSVersion|CFBundleExecutable|Calendars" \
  | sed 's/^/PROOF   /'
(cd "$X" && find . -type f | sort | head -60 && du -sh .) | sed 's/^/PROOF   /'

# 2. The app with the extension in it and its tests, for the simulator, signed for this Mac alone (no name): only a signed program has the right
# to the shared folder. The simulator starts and the driver is built beside it.
(xcrun simctl boot "$U"; xcrun simctl bootstatus "$U" -b > /dev/null; note "simulator is up") &
(cd App && xcodebuild build-for-testing -project Albumist.xcodeproj -scheme Albumist -only-testing:AlbumistTests -destination "id=$U" -derivedDataPath $P/dd \
  COMPILER_INDEX_STORE_ENABLE=NO SWIFT_COMPILATION_MODE=wholemodule SWIFT_OPTIMIZATION_LEVEL=-O \
  CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=NO CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=-) > "$OUT/app.log" 2>&1; ok=$?
errors "$OUT/app.log"; note "app and its tests for the simulator: exit $ok"
[ $ok = 0 ] || { tail -30 "$OUT/app.log"; exit 1; }
(cd "$W" && xcodebuild build-for-testing -project Beweis.xcodeproj -scheme Beweis -destination "id=$U" -derivedDataPath $P/dd2 COMPILER_INDEX_STORE_ENABLE=NO) \
  > "$OUT/fahrer.log" 2>&1; ok=$?
errors "$OUT/fahrer.log"; note "driver: exit $ok"
[ $ok = 0 ] || { tail -30 "$OUT/fahrer.log"; exit 1; }
wait
APP=$P/dd/Build/Products/Debug-iphonesimulator/Albumist.app
ls "$APP/PlugIns" | sed 's/^/PROOF   PlugIns: /'
for part in "$APP" "$APP/PlugIns/AlbumistWidget.appex"; do
  codesign -dv "$part" 2>&1 | grep -E "^Identifier|^Signature" | sed 's/^/PROOF   /'
  codesign -d --entitlements - --xml "$part" 2> /dev/null | grep -c group.app.albumist.ios | sed 's/^/PROOF   the folder in the signature: /'
done
groups() { xcrun simctl get_app_container "$U" app.albumist.ios groups 2>&1; }
xcrun simctl install "$U" "$APP"; note "installed: exit $?"
groups | sed 's/^/PROOF   groups: /' | cut -c1-200
if ! groups | grep -q group.app.albumist.ios; then
  # Xcode left the right out: signed once more by hand, the inner programs first.
  codesign --force --sign - --entitlements App/Signing/AlbumistWidget.entitlements "$APP/PlugIns/AlbumistWidget.appex" \
    && codesign --force --sign - --entitlements App/Signing/Albumist.entitlements "$APP"; note "signed once more by hand: exit $?"
  xcrun simctl install "$U" "$APP"; note "installed again: exit $?"
  groups | sed 's/^/PROOF   groups: /' | cut -c1-200
fi

# 3. Two free photos, as large as an iPhone's thumbnails need them, then the app makes the pictures and the plan.
sips --resampleWidth 2400 App/AlbumistTests/FilmProof/montepulciano.jpg --out $P/fotos/a.jpg > /dev/null
sips --resampleWidth 2400 App/AlbumistTests/FilmProof/kopenhagen.jpg --out $P/fotos/b.jpg > /dev/null
within 120 xcrun simctl addmedia "$U" $P/fotos/a.jpg $P/fotos/b.jpg; note "photos: exit $?"
for right in photos calendar; do within 90 xcrun simctl privacy "$U" grant $right app.albumist.ios; note "may use $right: exit $?"; done
(cd App && within 420 xcodebuild test-without-building -project Albumist.xcodeproj -scheme Albumist -destination "id=$U" -derivedDataPath $P/dd \
  -parallel-testing-enabled NO -only-testing:AlbumistTests/SunWidgetProof) > "$OUT/bilder.log" 2>&1; ok=$?
grep -E "PROOF|error:|Executed|TEST (EXECUTE )?(FAILED|SUCCEEDED)" "$OUT/bilder.log" | sort -u | cut -c1-400 | tee -a "$OUT/ergebnis.txt"
note "the app made the pictures: exit $ok"; [ $ok = 0 ] || RED=1
FOLDER=$(groups | grep group.app.albumist.ios | cut -f2)/sun-widget
keep() { rm -rf "$OUT/ordner"; cp -R "$FOLDER" "$OUT/ordner" 2> /dev/null; cat "$FOLDER/record.json" 2> /dev/null | cut -c1-900 | sed 's/^/PROOF   record: /'; }
[ -f "$FOLDER/plan.json" ] || { note "no plan in the shared folder"; keep; tail -40 "$OUT/bilder.log"; exit 1; }
python3 - "$FOLDER" <<'PY'
import os, sys, collections
sizes = collections.defaultdict(list)
for root, _, files in os.walk(os.path.join(sys.argv[1], "scenes")):
    for name in files: sizes[name.split("-")[-1]].append((os.path.getsize(os.path.join(root, name)), open(os.path.join(root, name), "rb").read(12)[4:12]))
for layer, found in sorted(sizes.items()):
    print(f"PROOF   {layer}: {len(found)} files, {sum(s for s, _ in found) // 1024} KB, largest {max(s for s, _ in found) // 1024} KB, {collections.Counter(k for _, k in found)}")
PY

# 4. The large and the medium widget on the first page, two small ones on the second, by the Home Screen's own file while the simulator is off.
xcrun simctl shutdown "$U"; sleep 2
python3 "$W/anordnung.py" "$U" "l,m:0;s,s:8"; note "placed: exit $?"
xcrun simctl boot "$U"; xcrun simctl bootstatus "$U" -b > /dev/null; sleep 5; note "simulator is up again"
drive() { within "$1" xcodebuild test-without-building -project "$W/Beweis.xcodeproj" -scheme Beweis -destination "id=$U" -derivedDataPath $P/dd2 \
  -only-testing:HostUITests/WidgetProof/"$2" > "$OUT/$2.log" 2>&1; local ok=$?
  grep -E "PROOF|error:|Executed|TEST (EXECUTE )?(FAILED|SUCCEEDED)" "$OUT/$2.log" | sort -u | cut -c1-500 | tee -a "$OUT/ergebnis.txt"; return $ok; }
xcrun simctl io "$U" recordVideo --codec h264 --force "$OUT/tippen.mov" 2> "$OUT/film.txt" & FILM=$!
drive 780 testTheSunSetsAndOpensTheFilm; ok=$?; note "the widgets answer the taps: exit $ok"; [ $ok = 0 ] || RED=1
kill -INT $FILM; wait $FILM
keep

# 5. Only to look: the largest type, then dark.
look() { echo -n "$1" > $P/look.txt; sleep 3; drive 150 testLook; note "look at $1: exit $?"; }
if [ $(( $(date +%s) - START )) -lt 2700 ]; then
  within 60 xcrun simctl ui "$U" content_size accessibility-extra-extra-extra-large; look groesste-schrift
  within 60 xcrun simctl ui "$U" content_size large; within 60 xcrun simctl ui "$U" appearance dark; look dunkel
fi
(within 120 xcrun simctl spawn "$U" log show --last 12m --style compact --predicate \
  'process == "AlbumistWidget" OR ((process == "chronod" OR process == "SpringBoard") AND eventMessage CONTAINS "app.albumist.ios.widget")') > "$OUT/protokoll.txt" 2>&1
grep -iE "error|fail|crash|too large|exceed|limit" "$OUT/protokoll.txt" | cut -c1-300 | tail -15
tail -c 3000000 "$OUT/protokoll.txt" > "$OUT/p" && mv "$OUT/p" "$OUT/protokoll.txt"
find ~/Library/Logs/DiagnosticReports \( -name 'AlbumistWidget*' -o -name 'Albumist-*' \) -mmin -45 -exec cp {} "$OUT/" \; 2> /dev/null
note "end"; exit $RED
