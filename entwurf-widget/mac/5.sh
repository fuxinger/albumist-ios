# Round 5: does the remote control (XCTest) switch the widgets' movements off? The shade moves by the clock, once without it, once with it; and a mouse click.
source entwurf-widget/mac/hilfe.sh
U=$(udid pro)
fahrer_aus
bau "$U" || exit 1
lege "$U"; echo "liegt $?"
swiftc -O "$W/mac/klick.swift" -o "$P/klick"
xcrun simctl spawn "$U" defaults read com.apple.Accessibility > "$OUT/hilfen-ohne.txt" 2>&1
probe "$U" art.l=voll art.lB=einfach wippe=1 schritt=4 beginn=+22 zu; touch "$P/neu"
xcrun simctl launch "$U" $APP > /dev/null; sleep 5
film_an "$U" ohne-fern
xcrun simctl terminate "$U" $APP
sleep 38; film_aus
defaults write com.apple.iphonesimulator ShowChrome -bool false; open -a Simulator --args -CurrentDeviceUDID "$U"; sleep 8
"$P/klick"; screencapture -x "$OUT/mac.png"
probe "$U" wippe=0 zu; touch "$P/neu"; xcrun simctl launch "$U" $APP > /dev/null; sleep 4
film_an "$U" klick
xcrun simctl terminate "$U" $APP; sleep 2
"$P/klick" 196 288; sleep 4; "$P/klick" 196 122; sleep 3; "$P/klick" 196 288; sleep 4
xcrun simctl io "$U" screenshot "$OUT/50-klick.png" > /dev/null 2>&1; screencapture -x "$OUT/mac2.png"
film_aus
fahrer "$U"
xcrun simctl spawn "$U" defaults read com.apple.Accessibility > "$OUT/hilfen-mit.txt" 2>&1; diff "$OUT/hilfen-ohne.txt" "$OUT/hilfen-mit.txt"
probe "$U" wippe=1 schritt=4 beginn=+22 zu; neu "$U" 4
film_an "$U" mit-fern
schritte "$U" <<< "home"; sleep 30; film_aus
ende "$U" 6m
