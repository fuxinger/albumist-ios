# Records a day on the Home Screen: every photo comes at its minute, and the clock in the status bar with it.
# tag UDID NAME SECONDS PHOTOS TIMES [STEPS-FILE] [LIGHT-FROM LIGHT-TO]   (photos and times comma-separated)
tag() {
  local u=$1 n=$2 s=$3 fotos=$4 zeiten=$5 steps=${6:-}
  python3 - "$u" "$n" "$s" "$fotos" "$zeiten" "$steps" "${DUNKEL_AB:-99}" <<'PY'
import os, signal, subprocess, sys, time
u, name, step, photos, times, steps, dark = sys.argv[1], sys.argv[2], float(sys.argv[3]), sys.argv[4].split(","), sys.argv[5].split(","), sys.argv[6], int(sys.argv[7])
out, n = "/tmp/probe/out/", len(photos)
def bar(t):
    return subprocess.Popen(["xcrun", "simctl", "status_bar", u, "override", "--time", t])
def look(mode):
    return subprocess.Popen(["xcrun", "simctl", "ui", u, "appearance", mode])
def until(t):
    time.sleep(max(t - time.time(), 0))
# the photos lie on the clock itself: the first one begins where floor(t / step) % n == 0
now = time.time() + (24 if steps else 9)
first = (int(now // step) + 1) * step
while int(first // step + .5) % n: first += step
print("begins in", round(first - time.time(), 1), "s", flush=True)
driver = None
if steps:
    # the driver starts first (it needs its seconds) and waits for the moment the script names: @ENDE+x
    last = first + n * step
    lines = []
    for line in open(steps).read().splitlines():
        if line.startswith("@ENDE"): lines.append(f"at {last + float(line[5:]):.3f}")
        else: lines.append(line)
    open("/tmp/probe/schritte.txt", "w").write("\n".join(lines) + "\n")
    w = os.environ["W"]
    driver = subprocess.Popen(["xcodebuild", "test-without-building", "-project", w + "/Widgetprobe.xcodeproj", "-scheme", "Probe", "-destination", "id=" + u,
                               "-derivedDataPath", os.environ["DD"], "-only-testing:ProbeUITests"], stdout=open(out + name + "-test.log", "w"), stderr=subprocess.STDOUT)
until(first - 4)
bar(times[-1]).wait()
if dark < n: look("dark" if dark < n else "light").wait()
film = subprocess.Popen(["xcrun", "simctl", "io", u, "recordVideo", "--codec", "h264", "--force", out + name + ".mov"], stderr=open(out + name + "-film.txt", "w"))
marks = []
for i in range(n):
    until(first + i * step - 0.35)
    bar(times[i]); marks.append((i, photos[i], times[i], time.time()))
    if dark < n and i in (0, dark): look("dark" if i == dark else "light")
until(first + n * step + (7 if steps else 0) - (0 if steps else .4))
film.send_signal(signal.SIGINT); film.wait(timeout=30)
if driver: driver.wait(timeout=60)
open(out + name + "-marken.txt", "w").write("\n".join(map(str, [("first", first)] + marks)))
print("recorded", name, os.path.getsize(out + name + ".mov") // 1024, "KB")
PY
}
export W DD
