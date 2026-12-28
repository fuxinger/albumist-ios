# Round 12: only the two recordings that matter; the simulator is ready, a few minutes are left.
source entwurf-widget/mac/hilfe.sh
U=$(udid pro); rm -f "$P/schau"
fahrer "$U"; date +%s
film_an "$U" pro-hell
schritte "$U" <<'S' | grep -E "TIPP|NOT|basis"
home
sleep 1
home
sleep 1.5
basis 320 372 330 400
wtipp 172 200
sleep 2.4
wtipp 172 230
sleep 3
S
film_aus; date +%s
echo l > "$P/schau"
film_an "$U" schau-l; schritte "$U" <<< "home"; xcrun simctl launch "$U" $APP > /dev/null; sleep 1.5
schritte "$U" <<'S' | grep -E "TIPP|NOT"
tipp 201 430
sleep 2.6
tipp 201 430
sleep 1.5
S
film_aus; date +%s
