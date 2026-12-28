# Round 6: nothing moves in a widget here, not even one bar. Is it this iPhone (always-on display), the hidden simulator window, or the system? With the system's own log.
source entwurf-widget/mac/hilfe.sh
U=$(udid pro)
fahrer_aus; bau "$U" || exit 1; lege "$U"; echo "liegt $?"
probe "$U" art.l=einfach art.lB=einfach wippe=0 zu; neu "$U" 4
strom() { xcrun simctl spawn "$1" log stream --level debug --style compact --predicate 'subsystem == "com.apple.chrono" OR process CONTAINS "WidgetRenderer"' > "$OUT/strom-$2.txt" 2>&1 & STROM=$!; }
tippen() { # tippen UDID NAME: opens and closes the button's large widget
  film_an "$1" "$2"; schritte "$1" <<< "home
sleep 1.5"; strom "$1" "$2"
  schritte "$1" <<'S' | grep -E "TIPP|NOT|basis"
basis 280 372 300 400
wtipp 160 200
sleep 3.5
wtipp 160 34
sleep 3
S
  kill $STROM; film_aus
}
S=$(xcode-select -p)/Applications/Simulator.app; ls -d "$S" /Applications/Xcode*/Contents/Developer/Applications/*.app 2> /dev/null | head
schritte "$U" <<'S'
home
sleep 1
drag 330 640 60 640
sleep 1.2
S
schritte "$U" <<'S'
drag 330 640 60 640
sleep 1.2
drag 330 640 60 640
sleep 1.5
shot 60-ganze-seite
drag 330 640 60 640
sleep 1.5
shot 61-danach
home
S
seiten "$U" "lB:8;l:4;x:0"
cp ~/Library/Developer/CoreSimulator/Devices/$U/data/Library/SpringBoard/IconState.plist "$OUT/"
tippen "$U" pro
schritte "$U" <<'S'
drag 330 640 60 640
sleep 1.2
drag 330 640 60 640
sleep 1.5
shot 62-ganze-seite
dump 62-ganze-seite
home
S
if [ -d "$S" ]; then open "$S"; sleep 10; screencapture -x "$OUT/mac.png"; tippen "$U" pro-fenster; fi
ende "$U" 3m
fahrer_aus; xcrun simctl shutdown "$U"
E=$(udid se); echo "SE $E"; start "$E"; lege "$E"; xcrun simctl launch "$E" $APP > /dev/null; sleep 5
cp ~/Library/Developer/CoreSimulator/Devices/$E/data/Library/SpringBoard/IconState.plist "$OUT/IconState-se.plist"
seiten "$E" "lB:4;l:4"
tippen "$E" se
xcrun simctl io "$E" screenshot "$OUT/63-se.png" > /dev/null 2>&1
