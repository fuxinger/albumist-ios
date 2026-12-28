# Helpers of the rounds.
P=/tmp/probe; OUT=$P/out; DD=$P/dd; ROOT=$PWD; W=$ROOT/entwurf-widget; APP=app.albumist.widgetprobe; GRUPPE=group.app.albumist.widgetprobe
udid() {
  if [ -f "$P/udid-$1" ]; then cat "$P/udid-$1"; return; fi
  if [ "$1" = se ]; then python3 .github/scripts/ui_tests.py pick --device se; else
    xcrun simctl list devices available -j | python3 .github/scripts/pick_simulator.py --role "$1"; fi | tee "$P/udid-$1"
}
deutsch() { # before the first start: the simulator speaks German
  python3 - "$1" <<'PY'
import os, plistlib, sys
folder = os.path.expanduser(f"~/Library/Developer/CoreSimulator/Devices/{sys.argv[1]}/data/Library/Preferences")
os.makedirs(folder, exist_ok=True)
path = os.path.join(folder, ".GlobalPreferences.plist")
old = plistlib.load(open(path, "rb")) if os.path.exists(path) else {}
old.update(AppleLanguages=["de-DE"], AppleLocale="de_DE", AppleKeyboards=["de_DE@sw=QWERTZ;hw=Automatic"])
plistlib.dump(old, open(path, "wb"), fmt=plistlib.FMT_BINARY)
PY
}
start() { deutsch "$1"; xcrun simctl boot "$1"; xcrun simctl bootstatus "$1" -b > /dev/null; }
leiste() { # leiste UDID 09:41
  xcrun simctl status_bar "$1" override --time "$2" --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 \
    --batteryState charged --batteryLevel 100
}
bau() { # bau UDID
  (cd "$W" && xcodegen generate --quiet && xcodebuild build-for-testing -project Widgetprobe.xcodeproj -scheme Probe -destination "id=$1" \
    -configuration Release -derivedDataPath "$DD" COMPILER_INDEX_STORE_ENABLE=NO ONLY_ACTIVE_ARCH=YES) > "$OUT/bau.log" 2>&1
  local ok=$?
  grep -E "error:|warning: .*Widget|BUILD (FAILED|SUCCEEDED)" "$OUT/bau.log" | sort -u | head -40
  return $ok
}
lege() { # lege UDID: installs the app
  xcrun simctl install "$1" "$(find "$DD/Build/Products" -name Probe.app -maxdepth 3 | head -1)" && gruppe "$1" > /dev/null
}
gruppe() { # the folder that app and widget share, should the simulator keep them out of /tmp
  local g; g=$(xcrun simctl get_app_container "$1" $APP $GRUPPE 2> /dev/null); [ -n "$g" ] && mkdir -p "$g/out" && echo "$g"
}
probe() { # probe UDID folge=morgen,mittag schritt=3 beginn=+8 nachlauf=2000 fest.x=arno zu … : what the widget shows and how it moves; "zu": all shades down
  python3 - "$W/Fotos/probe.json" "$P" "$(gruppe "$1")" "${@:2}" <<'PY'
import json, os, sys, time
probe, places = json.load(open(sys.argv[1])), [f for f in sys.argv[2:4] if f]
old = os.path.join(places[0], "probe.json")
if os.path.exists(old): probe.update({k: v for k, v in json.load(open(old)).items() if k != "fotos"})
for word in sys.argv[4:]:
    if word == "zu":
        for f in places:
            if os.path.exists(f + "/stand.json"): os.remove(f + "/stand.json")
        continue
    key, _, value = word.partition("=")
    if key == "folge": probe[key] = value.split(",")
    elif key.startswith("fest."): probe["fest"][key[5:]] = value
    elif key.startswith("art."): probe.setdefault("art", {})[key[4:]] = value
    else: probe[key] = time.time() + float(value) if value.startswith("+") else float(value)
for f in places: json.dump(probe, open(f + "/probe.json", "w"))
print({k: v for k, v in probe.items() if k != "fotos"})
PY
}
neu() { # neu UDID: loads the widget anew (the app asks for it when it comes to the front), then back to the Home Screen
  touch "$P/neu"; local g; g=$(gruppe "$1"); [ -n "$g" ] && touch "$g/neu"
  xcrun simctl launch "$1" $APP > /dev/null; sleep "${2:-2.5}"; schritte "$1" <<< "home"
}
fahrer() { # the remote control, alive for all rounds
  if [ -f "$P/fahrer.pid" ] && kill -0 "$(cat "$P/fahrer.pid")" 2> /dev/null; then return; fi
  rm -f "$P/bereit" "$P/schluss"; [ -f "$P/n" ] || echo 1 > "$P/n"
  nohup xcodebuild test-without-building -project "$W/Widgetprobe.xcodeproj" -scheme Probe -destination "id=$1" -configuration Release -derivedDataPath "$DD" \
    -test-timeouts-enabled NO -only-testing:ProbeUITests > "$P/fahrer.log" 2>&1 &
  echo $! > "$P/fahrer.pid"
  for _ in $(seq 1 480); do
    [ -f "$P/bereit" ] && { echo "Fernbedienung da $(date +%s)"; return; }
    kill -0 "$(cat "$P/fahrer.pid")" 2> /dev/null || break
    sleep 0.5
  done
  echo "Fernbedienung nicht bereit"; grep -v IDETest "$P/fahrer.log" | tail -12
}
fahrer_aus() { touch "$P/schluss"; [ -f "$P/fahrer.pid" ] && for _ in $(seq 1 60); do kill -0 "$(cat "$P/fahrer.pid")" 2> /dev/null || break; sleep 0.5; done; rm -f "$P/fahrer.pid"; }
schritte() { # schritte UDID < steps: does them and waits until they are done
  fahrer "$1"
  local n; n=$(cat "$P/n"); cat > "$P/auftrag.neu"; echo $((n + 1)) > "$P/n"; mv "$P/auftrag.neu" "$P/auftrag-$n.txt"
  for _ in $(seq 1 2400); do
    [ -f "$P/auftrag-$n.fertig" ] && break
    kill -0 "$(cat "$P/fahrer.pid")" 2> /dev/null || { echo "Fernbedienung weg"; grep -v IDETest "$P/fahrer.log" | tail -12; break; }
    sleep 0.1
  done
  cp "$OUT/schritte-log.txt" "$OUT/schritte-$n.txt" 2> /dev/null; cat "$OUT/schritte-log.txt" 2> /dev/null
}
film_an() { # film_an UDID NAME [ohne]: records, and begins with the app's clock, so that every picture has its time ("ohne": begins as it is)
  FILM=$2; local g; g=$(gruppe "$1")
  if [ "$3" != ohne ]; then touch "$P/uhr"; [ -n "$g" ] && touch "$g/uhr"; xcrun simctl launch "$1" $APP > /dev/null; sleep 1.2; fi
  xcrun simctl io "$1" recordVideo --codec h264 --force "$OUT/$2.mov" 2> "$OUT/$2-film.txt" & FILM_PID=$!
  for _ in $(seq 1 50); do grep -q started "$OUT/$2-film.txt" 2> /dev/null && break; sleep 0.1; done
  sleep 0.8; rm -f "$P/uhr"; [ -n "$g" ] && rm -f "$g/uhr"; return 0
}
film_aus() { kill -INT $FILM_PID; wait $FILM_PID; echo "Film $FILM: $(($(stat -f %z "$OUT/$FILM.mov") / 1024)) KB"; }
langsam() { # langsam UDID 1|0: the simulator's own slow animations
  xcrun simctl spawn "$1" notifyutil -s com.apple.UIKit.SimulatorSlowMotionAnimationState "$2"
  xcrun simctl spawn "$1" notifyutil -p com.apple.UIKit.SimulatorSlowMotionAnimationState
}
ende() { # what the round leaves behind
  local g; g=$(gruppe "$1"); [ -n "$g" ] && [ -f "$g/out/zeiten.txt" ] && cp "$g/out/zeiten.txt" "$OUT/zeiten-gruppe.txt" && rm "$g/out/zeiten.txt"
  cp "$P/fahrer.log" "$OUT/" 2> /dev/null; tail -60 "$OUT"/zeiten*.txt
  xcrun simctl spawn "$1" log show --last "${2:-8m}" --style compact \
    --predicate 'process == "ProbeWidget" OR ((process == "chronod" OR process == "SpringBoard") AND eventMessage CONTAINS[c] "widgetprobe")' > "$OUT/protokoll.txt" 2>&1
  grep -iE "error|fail|too large|exceed|limit" "$OUT/protokoll.txt" | cut -c1-300 | tail -15
}
tag() { # tag UDID 07:04=dark 11:20=light …: the status bar's clock and the look of every photo, in step with the widget's own day (runs beside a film)
  python3 - "$@" <<'PY'
import json, subprocess, sys, time
udid, probe = sys.argv[1], json.load(open("/tmp/probe/probe.json"))
for i, word in enumerate(sys.argv[2:]):
    clock, look = word.split("=")
    if i: time.sleep(max(probe["beginn"] + (i - 1) * probe["schritt"] - time.time(), 0))
    subprocess.Popen(["xcrun", "simctl", "ui", udid, "appearance", look])
    subprocess.Popen(["xcrun", "simctl", "status_bar", udid, "override", "--time", clock])
    print(f"{time.time():.3f} {clock} {look}", flush=True)
PY
}
beginn() { python3 -c 'import json, sys; print(json.load(open("/tmp/probe/probe.json"))["beginn"] + float(sys.argv[1]))' "${1:-0}"; }
seiten() { # seiten UDID "l:8;lB:8;m,mB:8;x:0": widgets on pages, by the Home Screen's own file while the simulator is off
  fahrer_aus; xcrun simctl shutdown "$1"; sleep 2
  python3 "$W/mac/anordnung.py" "$1" "$2"; local ok=$?
  xcrun simctl boot "$1"; xcrun simctl bootstatus "$1" -b > /dev/null; leiste "$1" 09:41; return $ok
}
