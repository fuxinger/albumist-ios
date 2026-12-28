# Round 1: build, place the large widget through the Home Screen's own gallery, first tap on the shade, first flight.
source entwurf-widget/mac/hilfe.sh
U=$(udid pro); echo "PRO $U"
xcrun simctl help ui > "$OUT/simctl-ui.txt" 2>&1; xcrun simctl help > "$OUT/simctl.txt" 2>&1
(start "$U"; leiste "$U" 09:41; echo "booted $(date +%s)") &
bau "$U"; ok=$?; echo "built $ok $(date +%s)"
wait
[ $ok = 0 ] || exit 1
lege "$U"; echo "installed $? group: $(gruppe "$U")"
probe "$U" folge=morgen nachlauf=0 zu
xcrun simctl launch "$U" $APP; sleep 3
xcrun simctl io "$U" screenshot "$OUT/00-app.png" 2> /dev/null
schritte "$U" <<'S'
home
sleep 1
home
sleep 1
shot 01-heim
dump 01-heim
press Kalender||Calendar 1.4
sleep 1
shot 02-menue
dump 02-menue
tap Home-Bildschirm bearbeiten||Edit Home Screen
sleep 1.5
shot 03-wackeln
dump 03-wackeln
tap Bearbeiten||Edit
sleep 1
shot 04-bearbeiten
dump 04-bearbeiten
tap Widget hinzufügen||Add Widget
sleep 3
shot 05-galerie
dump 05-galerie
tap Widgets suchen||Widgets durchsuchen||Search Widgets
sleep 1
type Albumist
sleep 2
shot 06-suche
dump 06-suche
tap Albumist
sleep 2.5
shot 07-mittel
dump 07-mittel
drag 330 560 70 560
sleep 1.5
shot 08-gross
dump 08-gross
tap Widget hinzufügen||Add Widget
sleep 2.5
shot 09-da
dump 09-da
tap Fertig||Done
sleep 2
shot 10-fertig
dump 10-fertig
basis 320 372 330 400
S
D=~/Library/Developer/CoreSimulator/Devices/$U/data/Library/SpringBoard
cp $D/IconState.plist "$OUT/"; cp ~/Library/Developer/CoreSimulator/Devices/$U/data/Library/Preferences/com.apple.springboard.plist "$OUT/"
plutil -convert xml1 "$OUT/IconState.plist" "$OUT/com.apple.springboard.plist"
film_an "$U" tipp-ohne-nachlauf
schritte "$U" <<'S'
home
sleep 2.5
shot 11-zu
wtipp 172 200
sleep 4
shot 12-offen
wtipp 172 250
sleep 4
shot 13-reise
home
sleep 2.5
wtipp 172 34
sleep 2.5
shot 14-zu
S
film_aus
probe "$U" nachlauf=2100 zu; neu "$U"
film_an "$U" tipp-mit-nachlauf
schritte "$U" <<'S'
home
sleep 2.5
wtipp 172 200
sleep 4.5
wtipp 172 250
sleep 3
home
sleep 2
S
film_aus
ende "$U"
