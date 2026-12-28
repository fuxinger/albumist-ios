# Round 9: why does iOS answer "no movement" for every widget? Read the deciding step in the running simulator; then the same tap on iOS 27.0.
source entwurf-widget/mac/hilfe.sh
E=$(udid se)
sudo DevToolsSecurity -enable > /dev/null 2>&1
PID=$(pgrep -f "WidgetRenderer_Default" | head -1); echo "Zeichner $PID"
cat > "$P/l1" <<'L'
image lookup -rn "nimationFor.*easons"
image lookup -rn "nimation.*easons"
image lookup -rs "hostBatchAnimation"
L
timeout 100 lldb --batch -p "$PID" -s "$P/l1" > "$OUT/lldb-1.txt" 2>&1
grep -oE "Summary: [^ ]+\`.*" "$OUT/lldb-1.txt" | sort -u | head -40
python3 - "$OUT/lldb-1.txt" "$P/l2" <<'PY'
import re, sys
text = open(sys.argv[1]).read()
found = sorted(set(re.findall(r"Address: \S+\[(0x[0-9a-f]+)\]", text)))
load = sorted(set(re.findall(r"Summary: (\S+)`(.*)", text)))
print(len(found), "addresses", load[:12])
names = [n for m, n in load if "Chrono" in m or "Widget" in m][:4] or [n for m, n in load][:4]
open(sys.argv[2], "w").write("".join(f"disassemble -n '{n.split(' + ')[0]}'\n" for n in names))
PY
cat "$P/l2"; timeout 100 lldb --batch -p "$PID" -s "$P/l2" > "$OUT/lldb-2.txt" 2>&1; wc -l "$OUT"/lldb-*.txt
fahrer_aus; xcrun simctl shutdown "$E"
A=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
for k, v in json.load(sys.stdin)["devices"].items():
    if k.endswith("iOS-27-0"):
        for d in v:
            if d["name"] == "iPhone 18 Pro": print(d["udid"])' | head -1)
echo "iOS 27.0: $A"; [ -n "$A" ] || exit 0
echo "$A" > "$P/udid-alt"; start "$A"; lege "$A"; echo "liegt $?"
probe "$A" art.lB=einfach-frei art.l=voll-frei wippe=0 zu
xcrun simctl launch "$A" $APP > /dev/null; sleep 5
seiten "$A" "lB:8;l:4;m,mB:2"
xcrun simctl spawn "$A" log stream --level debug --style compact --predicate 'process CONTAINS "WidgetRenderer" AND subsystem == "com.apple.chrono"' > "$OUT/strom-alt.txt" 2>&1 & STROM=$!
film_an "$A" alt
schritte "$A" <<'S' | grep -E "TIPP|NOT|basis"
home
sleep 1.2
home
sleep 1.5
basis 320 372 330 400
wtipp 172 200
sleep 3.2
wtipp 172 34
sleep 3
drag 330 640 60 640
sleep 1.5
wtipp 172 200
sleep 3.2
wtipp 172 34
sleep 3
S
kill $STROM; film_aus
grep -E "animationForReasons|with animation|without animation" "$OUT/strom-alt.txt" | cut -c1-300 | tail -12
