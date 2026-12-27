source entwurf-widget/mac/hilfe.sh
U=$(udid pro); echo "PRO $U"
xcrun simctl help ui > "$OUT/simctl-ui.txt" 2>&1; xcrun simctl help > "$OUT/simctl.txt" 2>&1
(start "$U"; leiste "$U" 11:20; echo "booted $(date +%s)"
 mkdir -p "$P/jpg"; for b in morgen siena gasse strasse arno nacht; do sips -s format jpeg "$W/Fotos/$b.webp" --out "$P/jpg/$b.jpg" > /dev/null; done
 xcrun simctl addmedia "$U" "$P"/jpg/*.jpg; echo "photos $?") &
bau "$U"; ok=$?
wait
[ $ok = 0 ] || exit 1
bilder siena
A=$(find "$DD/Build/Products" -name Probe.app -maxdepth 3 | head -1)
xcrun simctl install "$U" "$A"; xcrun simctl privacy "$U" grant photos $APP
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
dump 03-seite2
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
tap Albumist
sleep 2.5
shot 08-auswahl
dump 08-auswahl
drag 330 560 70 560
sleep 1.5
shot 09-mittel
drag 330 560 70 560
sleep 1.5
shot 10-gross
drag 330 560 70 560
sleep 1.5
shot 11-voll
dump 11-voll
drag 70 560 330 560
sleep 1
drag 70 560 330 560
sleep 1
tap Widget hinzufügen||Add Widget
sleep 2.5
shot 12-da
dump 12-da
tap Fertig||Done
sleep 1.5
shot 13-fertig
dump 13-fertig
S
cat "$OUT/masse.txt"; cat "$OUT/photokit.txt"
D=~/Library/Developer/CoreSimulator/Devices/$U/data/Library/SpringBoard
ls -la $D | head -40; cp $D/IconState.plist "$OUT/"; cp ~/Library/Developer/CoreSimulator/Devices/$U/data/Library/Preferences/com.apple.springboard.plist "$OUT/"
plutil -convert xml1 "$OUT/IconState.plist" "$OUT/com.apple.springboard.plist"
head -8 "$OUT/schrift/masse.tsv"
