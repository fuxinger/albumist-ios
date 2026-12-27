source entwurf-widget/mac/hilfe.sh
U=$(udid pro); echo "PRO $U"
(start "$U"; leiste "$U" 11:20; echo "booted $(date +%s)") &
bau "$U"; ok=$?
wait
[ $ok = 0 ] || exit 1
bilder siena
xcrun simctl install "$U" "$(find "$DD/Build/Products" -name Probe.app -maxdepth 3 | head -1)"
xcrun simctl launch "$U" $APP; sleep 4
xcrun simctl io "$U" screenshot "$OUT/00-app.png"
schritte "$U" <<'S'
home
sleep 1.5
shot 01-heim
dump 01-heim
press Albumist 1.3
sleep 1.2
shot 02-menue
dump 02-menue
home
sleep 1
drag 330 500 60 500
sleep 1
shot 03-seite2
pressxy 200 560 1.6
sleep 1
shot 04-wackeln
dump 04-wackeln
tap Bearbeiten||Edit
sleep 1
shot 05-bearbeiten
dump 05-bearbeiten
tap Widget hinzufügen||Add Widget
sleep 3
shot 06-galerie
dump 06-galerie
tap Widgets suchen||Widgets durchsuchen||Search Widgets
sleep 1
type Albumist
sleep 2
shot 07-suche
dump 07-suche
S
cat "$OUT/masse.txt"
cp ~/Library/Developer/CoreSimulator/Devices/$U/data/Library/SpringBoard/IconState.plist "$OUT/" 2>/dev/null
ls -la ~/Library/Developer/CoreSimulator/Devices/$U/data/Library/SpringBoard/ | head -40
