# Round 3: both widgets, all sizes, placed by the Home Screen's own file; if the system drops them, through the gallery.
source entwurf-widget/mac/hilfe.sh
U=$(udid pro)
probe "$U" folge=morgen nachlauf=0 zu
seiten "$U" "l:8;lB:4;m,mB:2;x:0"; echo "seiten $?"
[ -f "$P/bereit" ] || fahrer "$U"
xcrun simctl launch "$U" $APP > /dev/null; sleep 3
schritte "$U" <<'S' | tee "$OUT/a.txt"
home
sleep 1
home
sleep 2
shot 20-seite1
dump 20-seite1
basis 320 372 330 400
S
if grep -q "NOT FOUND basis" "$OUT/a.txt"; then
  echo "== through the gallery"
  schritte "$U" <<'S'
pressxy 200 640 1.6
sleep 1.5
tap Bearbeiten||Edit
sleep 1
tap Widget hinzufügen||Add Widget
sleep 3
tap Widgets suchen||In Widgets suchen||Search Widgets
sleep 1
type Albumist
sleep 2
tapxy 100 254
sleep 2.5
shot 30-mittel
dump 30-mittel
drag 330 560 70 560
sleep 1.5
shot 31-gross
dump 31-gross
tap Widget hinzufügen||Add Widget
sleep 2.5
tap Fertig||Done
sleep 2
shot 32-fertig
dump 32-fertig
S
else
  schritte "$U" <<'S'
drag 330 700 60 700
sleep 2
shot 21-seite2
drag 330 700 60 700
sleep 2
shot 22-seite3
dump 22-seite3
drag 330 780 60 780
sleep 2
shot 23-seite4
dump 23-seite4
S
fi
film_an "$U" l
schritte "$U" <<'S'
home
sleep 1.5
home
sleep 1.5
basis 320 372 330 400
wtipp 172 200
sleep 4
wtipp 172 250
sleep 4
home
sleep 2.5
wtipp 172 34
sleep 2.5
drag 330 700 60 700
sleep 1.5
wtipp 172 200
sleep 4
wtipp 172 34
sleep 3
S
film_aus
ende "$U" 6m
