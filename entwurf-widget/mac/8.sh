# Round 8, iPhone SE: does it move when the picture lies outside the button? Does the plain button style make a difference?
source entwurf-widget/mac/hilfe.sh
E=$(udid se)
fahrer_aus; bau "$E" || exit 1; lege "$E"; echo "liegt $?"
strom() { xcrun simctl spawn "$1" log stream --level debug --style compact --predicate '(process CONTAINS "WidgetRenderer" OR process == "chronod") AND subsystem == "com.apple.chrono"' > "$OUT/strom-$2.txt" 2>&1 & STROM=$!; sleep 6; }
tippen() { # opens and closes the first page's large widget, then the second page's
  film_an "$1" "$2"
  schritte "$1" <<'S' | grep -E "TIPP|NOT|basis"
home
sleep 1.2
home
sleep 1.5
wtipp 160 200
sleep 3.2
wtipp 160 -28
sleep 3
drag 300 560 40 560
sleep 1.5
wtipp 160 200
sleep 3.2
wtipp 160 -28
sleep 3
S
  film_aus
}
probe "$E" art.lB=einfach-frei art.l=einfach-schlicht wippe=0 zu; neu "$E" 4
strom "$E" a; tippen "$E" a; kill $STROM
probe "$E" art.lB=voll-frei art.l=ruhig-frei zu; neu "$E" 4; tippen "$E" b
probe "$E" art.lB=einfach-frei art.l=voll-frei wippe=1 schritt=4 beginn=+16 zu; neu "$E" 4; film_an "$E" c; schritte "$E" <<< "home
sleep 1
home"; sleep 24; film_aus
tail -60 "$OUT/zeiten.txt"
