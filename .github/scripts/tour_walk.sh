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
LOOKS="$RUNNER_TEMP/looks.json"
[ -s "$LOOKS" ] || { xcrun swiftc -O -parse-as-library .github/scripts/tour_looks.swift -o "$RUNNER_TEMP/tour_looks" \
  && limit 600 "$RUNNER_TEMP/tour_looks" "$RUNNER_TEMP/library" "$LOOKS"; say "looks $?"; }
cp "$LOOKS" "$OUT/looks.json"
xcrun simctl boot "$UDID"; limit 600 xcrun simctl bootstatus "$UDID" -b > /dev/null; say "booted"
# Written from outside alone, iOS still asks in English (runs 51717596266 and 51728987881): once more from inside, then a new start.
limit 150 xcrun simctl spawn "$UDID" defaults write "Apple Global Domain" AppleLanguages -array de-DE de; say "written inside $?"
limit 60 xcrun simctl spawn "$UDID" defaults write "Apple Global Domain" AppleLocale -string de_DE
limit 90 xcrun simctl shutdown "$UDID"; xcrun simctl boot "$UDID"
limit 600 xcrun simctl bootstatus "$UDID" -b > /dev/null; say "booted again"
limit 60 xcrun simctl spawn "$UDID" defaults read "Apple Global Domain" AppleLanguages | tr -d '\n'; echo
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4
xcrun simctl ui "$UDID" appearance light
limit 60 xcrun simctl launch "$UDID" com.apple.mobileslideshow; sleep 15; limit 60 xcrun simctl terminate "$UDID" com.apple.mobileslideshow
for try in 1 2; do
  find "$RUNNER_TEMP/library" -name '*.jpg' -print0 | sort -z | xargs -0 -n 40 python3 -c 'import subprocess, sys; sys.exit(subprocess.run(["xcrun", "simctl", "addmedia", sys.argv[1], *sys.argv[2:]], timeout=240).returncode)' "$UDID" && break
  say "addmedia failed ($try)"; sleep 10; [ "$try" = 1 ] || break
done
say "library added"; sleep 20
XCTESTRUN=$(ls DD/Build/Products/*.xctestrun | head -1)
if [ "$PART" = film ]; then
  # This walk is about the film and the first run, not about iOS's question: in run 51802613946 Xcode answered it with no by itself.
  limit 180 xcrun simctl install "$UDID" "$(ls -d DD/Build/Products/*-iphonesimulator/Albumist.app | head -1)"; say "installed $?"
  limit 60 xcrun simctl privacy "$UDID" grant photos app.albumist.ios; say "photos allowed $?"
fi
LEFT=$([ "$PART" = se ] && echo 3300 || { [ "$PART" = film ] && echo 3700 || echo 5400; }); BEGAN=$(date +%s); SCRIPT="$PWD/.github/tour/$PART.txt"
# A question the app does not answer ends the test: the walk goes on with the next scene, up to six times.
for try in 1 2 3 4 5 6; do
  HERE="$OUT/teil-$try"; mkdir -p "$HERE"
  python3 .github/scripts/tour_host.py "$UDID" "$HERE" > "$HERE/host.txt" 2>&1 &
  HOST=$!
  TEST_RUNNER_TOUR_SCRIPT="$SCRIPT" TEST_RUNNER_TOUR_OUT="$HERE" TEST_RUNNER_TOUR_LOOKS="$LOOKS" TEST_RUNNER_TOUR_SEEN="$OUT/simulator-gesehen.txt" limit "$(( LEFT - $(date +%s) + BEGAN ))" \
    xcodebuild test-without-building -xctestrun "$XCTESTRUN" -destination "id=$UDID" -parallel-testing-enabled NO \
    -only-testing:AlbumistUITests/ReviewTourUITests/testTour > "$HERE/test-all.txt" 2>&1
  say "part $try ended $?"
  touch "$HERE/tour-over"; wait "$HOST"
  grep -E "TOUR|error:|Restarting|crash|\*\* TEST" "$HERE/test-all.txt" | cut -c1-200 | tail -n 400
  cut -c1-200 "$HERE/host.txt"
  grep -v PREVIEW_JPEG "$HERE/test-all.txt" | tail -c 2000000 > "$HERE/test.txt"; rm "$HERE/test-all.txt"
  # Xcode's own test runner fell over before the first scene (run 51793295552): the same walk once more.
  [ -s "$HERE/log.txt" ] || { say "no scene at all"; [ "$try" -lt 4 ] && continue; break; }
  python3 .github/scripts/tour_rest.py "$SCRIPT" "$HERE/log.txt" "$RUNNER_TEMP/rest-$PART-$try.txt" || break
  SCRIPT="$RUNNER_TEMP/rest-$PART-$try.txt"
  [ $(( LEFT - $(date +%s) + BEGAN )) -gt 240 ] || break
done
find ~/Library/Logs/DiagnosticReports -name 'Albumist*' -mmin -90 -exec cp {} "$OUT/" \; 2>/dev/null
[ -f "$OUT/simulator-gesehen.txt" ] && { wc -l < "$OUT/simulator-gesehen.txt"; cut -f2- "$OUT/simulator-gesehen.txt" | sort | uniq -c | sort -rn | head -12 | cut -c1-260; }
find "$OUT" -type f | wc -l
# The recordings show Apple's map (film decision 12, 4.12.2026): everything leaves the Mac only encrypted.
KEY=$(openssl rand -hex 32); IV=$(openssl rand -hex 16)
tar -C "$OUT" -cf - . | openssl enc -aes-256-cbc -K "$KEY" -iv "$IV" -out "$SEALED/walk.enc"
printf '%s %s' "$KEY" "$IV" | openssl pkeyutl -encrypt -pubin -inkey .github/tour/key.pem -out "$SEALED/key.enc"
ls -la "$SEALED"; say "sealed"
xcrun simctl shutdown "$UDID"
rm -rf "$OUT"
exit 0
