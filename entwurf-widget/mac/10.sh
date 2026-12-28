# Round 10: the recordings: tap, flight warm and cold, dark, the full page; and the same window inside the app, where nothing holds its movement back.
source entwurf-widget/mac/hilfe.sh
U=$(udid pro); xcrun simctl list devices booted | grep Booted
fahrer_aus; for d in $(cat "$P/udid-alt" 2> /dev/null) $(udid se); do xcrun simctl shutdown "$d" 2> /dev/null; done
xcrun simctl boot "$U"; xcrun simctl bootstatus "$U" -b > /dev/null
bau "$U" || exit 1; lege "$U"; echo "liegt $?"
probe "$U" art.l=voll-frei art.lB=voll-frei art.m=voll-frei art.mB=voll-frei art.x=voll-frei wippe=0 warte=430 zu; rm -f "$P/schau"
xcrun simctl launch "$U" $APP > /dev/null; sleep 5
seiten "$U" "l:8;m,mB:4;x:0"
fahrer "$U"; date +%s
film_an "$U" pro-hell
schritte "$U" <<'S' | grep -E "TIPP|NOT|basis"
home
sleep 1.2
home
sleep 2
basis 320 372 330 400
wtipp 172 200
sleep 2.6
wtipp 172 230
sleep 3.6
home
sleep 1.6
wtipp 172 34
sleep 2
drag 330 640 60 640
sleep 1.4
wtipp 172 80
sleep 2.4
drag 330 640 60 640
sleep 1.4
wtipp 172 300
sleep 2.6
S
film_aus
# cold: the app is not running when the window is tapped
probe "$U" zu; neu "$U" 3; schritte "$U" <<< "home
sleep 0.5
home"
film_an "$U" pro-kalt; xcrun simctl terminate "$U" $APP; sleep 1.5
schritte "$U" <<'S' | grep -E "TIPP|NOT"
wtipp 172 200
sleep 2.4
wtipp 172 230
sleep 4
S
film_aus
for g in l m x; do
  echo $g > "$P/schau"
  film_an "$U" schau-$g; schritte "$U" <<< "home"; xcrun simctl launch "$U" $APP > /dev/null; sleep 1.5
  schritte "$U" <<'S' | grep -E "TIPP|NOT"
tipp 201 430
sleep 3
tipp 201 430
sleep 2
S
  film_aus
done
xcrun simctl ui "$U" appearance dark; echo l > "$P/schau"
film_an "$U" schau-dunkel; schritte "$U" <<< "home"; xcrun simctl launch "$U" $APP > /dev/null; sleep 1.5
schritte "$U" <<'S' | grep -E "TIPP|NOT"
tipp 201 430
sleep 3
tipp 201 430
sleep 2
S
film_aus; rm -f "$P/schau"
tail -90 "$OUT/zeiten.txt"
