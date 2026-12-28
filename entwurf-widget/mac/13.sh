# Round 13: once more the tap on iPhone 18 Pro, after loading the widget anew; with iOS's log in case the tap is not taken.
source entwurf-widget/mac/hilfe.sh
U=$(udid pro); rm -f "$P/schau"; fahrer "$U"; date +%s
probe "$U" art.l=voll-frei art.lB=voll-frei art.m=voll-frei art.mB=voll-frei art.x=voll-frei wippe=0 warte=430 zu; neu "$U" 4
xcrun simctl spawn "$U" log stream --level info --style compact --predicate '(process == "SpringBoard" OR process CONTAINS "WidgetRenderer" OR process == "chronod" OR process CONTAINS "Probe") AND (eventMessage CONTAINS[c] "interaction" OR eventMessage CONTAINS[c] "intent" OR eventMessage CONTAINS[c] "button")' > "$OUT/strom.txt" 2>&1 & STROM=$!
film_an "$U" pro-tipp
schritte "$U" <<'S' | grep -E "TIPP|NOT|basis"
home
sleep 1
home
sleep 2
basis 320 372 330 400
wtipp 172 200
sleep 2.4
wtipp 172 230
sleep 3.2
home
sleep 1.4
wtipp 172 34
sleep 1.8
drag 330 640 60 640
sleep 1.4
wtipp 172 80
sleep 2
S
film_aus; date +%s; kill $STROM
tail -30 "$OUT/zeiten.txt"; wc -l "$OUT/strom.txt"; tail -c 60000 "$OUT/strom.txt" > "$OUT/strom-kurz.txt"; rm "$OUT/strom.txt"
