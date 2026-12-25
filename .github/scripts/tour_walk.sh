#!/bin/bash
# One walk of the review (A219, only on this branch): tour_walk.sh pro|se. Never fails for what the walk finds.
set -uo pipefail
PART=$1
OUT="$RUNNER_TEMP/tour/$PART"; SEALED="$RUNNER_TEMP/sealed/$PART"
mkdir -p "$OUT" "$SEALED"
say() { echo "TOUR_HOST $(( $(date +%s) - START )) $*"; }
if [ "$PART" = se ]; then UDID=$(python3 .github/scripts/ui_tests.py pick --device se)
else UDID=$(xcrun simctl list devices available -j | python3 .github/scripts/pick_simulator.py --role pro); fi
say "simulator $UDID"
limit() { python3 -c 'import subprocess, sys
try: sys.exit(subprocess.run(sys.argv[2:], timeout=int(sys.argv[1])).returncode)
except subprocess.TimeoutExpired: print("timeout", sys.argv[2:6]); sys.exit(124)' "$@"; }
# The iPhone speaks German, so iOS asks its questions in German too: written into the switched-off simulator.
PREFS="$HOME/Library/Developer/CoreSimulator/Devices/$UDID/data/Library/Preferences"
german() {
  mkdir -p "$PREFS"
  defaults write "$PREFS/.GlobalPreferences" AppleLanguages -array de-DE de
  defaults write "$PREFS/.GlobalPreferences" AppleLocale -string de_DE
}
german
xcrun simctl boot "$UDID"; limit 600 xcrun simctl bootstatus "$UDID" -b > /dev/null; say "booted"
# The first start of a new simulator still asks in English (run 51717596266); after a second one it speaks German.
limit 90 xcrun simctl shutdown "$UDID"; german; xcrun simctl boot "$UDID"
limit 600 xcrun simctl bootstatus "$UDID" -b > /dev/null; say "booted again in German"
defaults read "$PREFS/.GlobalPreferences" AppleLanguages | tr -d '\n'; echo
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4
xcrun simctl ui "$UDID" appearance light
limit 60 xcrun simctl launch "$UDID" com.apple.mobileslideshow; sleep 15; limit 60 xcrun simctl terminate "$UDID" com.apple.mobileslideshow
for try in 1 2; do
  find "$RUNNER_TEMP/library" -name '*.jpg' -print0 | sort -z | xargs -0 -n 40 python3 -c 'import subprocess, sys; sys.exit(subprocess.run(["xcrun", "simctl", "addmedia", sys.argv[1], *sys.argv[2:]], timeout=240).returncode)' "$UDID" && break
  say "addmedia failed ($try)"; sleep 10; [ "$try" = 1 ] || break
done
say "library added"; sleep 20
XCTESTRUN=$(ls DD/Build/Products/*.xctestrun | head -1)
python3 .github/scripts/tour_host.py "$UDID" "$OUT" > "$OUT-host.txt" 2>&1 &
HOST=$!
TEST_RUNNER_TOUR_SCRIPT="$PWD/.github/tour/$PART.txt" TEST_RUNNER_TOUR_OUT="$OUT" limit "$([ "$PART" = se ] && echo 2700 || echo 5400)" \
  xcodebuild test-without-building -xctestrun "$XCTESTRUN" -destination "id=$UDID" -parallel-testing-enabled NO \
  -only-testing:AlbumistUITests/ReviewTourUITests/testTour > "$OUT-test.txt" 2>&1
say "walk ended $?"
touch "$OUT/tour-over"; wait "$HOST"
grep -E "TOUR|error:|Restarting|crash|\*\* TEST" "$OUT-test.txt" | cut -c1-220 | tail -n 700
cat "$OUT-host.txt" | cut -c1-200
cp "$OUT-host.txt" "$OUT/host.txt"; grep -vE "PREVIEW_JPEG" "$OUT-test.txt" | tail -c 3000000 > "$OUT/test.txt"
find ~/Library/Logs/DiagnosticReports -name 'Albumist*' -mmin -90 -exec cp {} "$OUT/" \; 2>/dev/null
ls "$OUT" | wc -l
# The recordings show Apple's map (film decision 12, 4.12.2026): everything leaves the Mac only encrypted.
KEY=$(openssl rand -hex 32); IV=$(openssl rand -hex 16)
tar -C "$OUT" -cf - . | openssl enc -aes-256-cbc -K "$KEY" -iv "$IV" -out "$SEALED/walk.enc"
printf '%s %s' "$KEY" "$IV" | openssl pkeyutl -encrypt -pubin -inkey .github/tour/key.pem -out "$SEALED/key.enc"
ls -la "$SEALED"; say "sealed"
xcrun simctl shutdown "$UDID"
rm -rf "$OUT"
exit 0
