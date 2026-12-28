# Round 7, on the iPhone SE that is still running: what the widgets' renderer says while a tap changes something; then with the simulator's window open.
source entwurf-widget/mac/hilfe.sh
E=$(udid se); xcrun simctl list devices booted | grep Booted
find /Applications /System/Library/CoreServices /Library/Developer -maxdepth 7 \( -iname "*Simulator*.app" -o -iname "*Device*Hub*.app" -o -iname "Devices.app" \) 2> /dev/null | head
mdfind "kMDItemCFBundleIdentifier == 'com.apple.iphonesimulator'" | head -3
ls "$(xcode-select -p)/Applications" "$(dirname "$(xcode-select -p)")/Applications" 2> /dev/null | head -20
strom() { xcrun simctl spawn "$1" log stream --level debug --style compact --predicate 'process CONTAINS "WidgetRenderer" OR (process == "chronod" AND subsystem == "com.apple.chrono")' > "$OUT/strom-$2.txt" 2>&1 & STROM=$!; sleep 6; }
tippen() { # tippen UDID NAME: opens and closes the button's large widget, then the toggle's
  film_an "$1" "$2"
  schritte "$1" <<'S' | grep -E "TIPP|NOT|basis"
home
sleep 1.2
home
sleep 1.5
basis 280 372 300 400
wtipp 160 200
sleep 3.5
wtipp 160 20
sleep 3
drag 300 560 40 560
sleep 1.5
wtipp 160 200
sleep 3.5
wtipp 160 20
sleep 3
S
  film_aus
}
probe "$E" art.l=einfach art.lB=einfach wippe=0 zu; neu "$E" 4
strom "$E" se; tippen "$E" se; kill $STROM
A=$(find /Applications -maxdepth 7 -iname "Simulator.app" 2> /dev/null | head -1); [ -z "$A" ] && A=$(find /Applications -maxdepth 7 -iname "*Device*Hub*.app" 2> /dev/null | head -1)
echo "Fenster: $A"
if [ -n "$A" ]; then open "$A"; sleep 12; screencapture -x "$OUT/mac.png"; tippen "$E" se-fenster; screencapture -x "$OUT/mac2.png"; fi
probe "$E" art.l=voll art.lB=voll zu; neu "$E" 4; tippen "$E" se-voll
tail -80 "$OUT/zeiten.txt"
