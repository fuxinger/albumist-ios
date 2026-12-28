# Round 11: read the step that decides "no movement" (the simulator's own renderer, nothing is changed in it).
source entwurf-widget/mac/hilfe.sh
U=$(udid pro); sudo DevToolsSecurity -enable > /dev/null 2>&1
PID=$(pgrep -f "WidgetRenderer_Default" | head -1); echo "Zeichner $PID"; csrutil status
perl -e 'alarm 200; exec @ARGV' lldb --batch -p "$PID" -o "command script import $W/mac/lesen.py" > "$OUT/lldb.txt" 2>&1
tail -5 "$OUT/lldb.txt"; wc -l "$OUT/lesen.txt"; grep "^==" "$OUT/lesen.txt"
