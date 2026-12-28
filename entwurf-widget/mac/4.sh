# Round 4: what does iOS move at all? The same window in simpler versions, toggle and button side by side.
source entwurf-widget/mac/hilfe.sh
U=$(udid pro)
fahrer_aus
probe "$U" art.l=einfach art.lB=einfach art.m=ruhig art.mB=ruhig zu
date +%s; bau "$U" || exit 1; date +%s
lege "$U"; echo "liegt $?"
neu "$U" 4
runde() { # runde NAME: opens and closes all four
  film_an "$U" "$1"
  schritte "$U" <<'S' | grep -E "TIPP|NOT"
home
sleep 1.5
home
sleep 1.5
basis 320 372 330 400
wtipp 172 200
sleep 3.2
wtipp 172 34
sleep 3
drag 330 700 60 700
sleep 1.5
wtipp 172 200
sleep 3.2
wtipp 172 34
sleep 3
drag 330 700 60 700
sleep 1.5
wtipp 172 80
sleep 3.2
wtipp 172 20
sleep 2.5
wtipp 172 280
sleep 3.2
wtipp 172 218
sleep 2.5
S
  film_aus
}
runde einfach
probe "$U" art.l=ruhig art.lB=ruhig art.m=eine art.mB=eine zu; neu "$U" 4
runde ruhig
ende "$U" 5m
xcrun simctl spawn "$U" log show --last 4m --style compact --predicate 'process CONTAINS "WidgetRenderer" OR (process == "chronod" AND (eventMessage CONTAINS[c] "anim" OR eventMessage CONTAINS[c] "archive"))' 2>&1 | cut -c1-400 | tail -400 > "$OUT/zeichner.txt"
