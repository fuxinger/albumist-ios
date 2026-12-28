#!/usr/bin/env python3
"""The Mac proof of a film ground of our own (A244): do the light line and the markers lie on it?

Usage: python3 .github/scripts/own_world_proof.py run <simulator> <bundle id> <folder>     on the Mac: plays the film box's probe `welt`
                                                                                            and records the screen
       python3 .github/scripts/own_world_proof.py measure <folder>                          anywhere with ffmpeg: takes the probe's pictures
                                                                                            out of the recording and measures them

The page draws a magenta cross where a place lies on its ground, the app four green squares round the point where the film puts that
place (FilmBoxWelt.swift). Each picture comes with a .json: `spots` are the app's places in points, `width` the screen's. Measured is how far the middle of
the cross lies from the middle of its ring. Limits (Fragen, 28.12.2026): one point while the film stands; a planted mistake of three
points has to be found, or the measuring itself is worth nothing. While the film runs the distance is reported, no limit: the simulator
puts the two processes' pictures together in its own way, the delay on the iPhone is another.

The pictures come from a recording, not from `simctl io screenshot`: that did not come back within 30 seconds at the first picture
(run 52287130663, 28.12.2026), while every recording of the film box did its work. The app writes a picture's number into the squares of the film clock
(`FilmClockStrip`) while it stands. The recording stays with the run, so the measuring can be done again without a Mac. What it adds of its own,
tried with crosses at known places on a picture of the island, recorded as large as the iPhones' screens: at most 0.3 points on the large one, 0.4 on
the small one, 0.1 as a rule.
"""
import json
import os
import re
import signal
import struct
import subprocess
import sys
import threading
import time

LIMIT = 1.0
PLANTED = 3.0
# Square points of the cross and of the four squares: less than half of them seen counts as not seen.
CROSS, RING = 13 * 3 + 2 * 5 * 3, 4 * 16
REACH = 19
LONGEST = 660
RECORDING = "aufnahme.mov"
WRITTEN = "geschrieben"
KINDS = ("still", "weit", "fehler", "lauf")
# The film clock's squares in points (FilmProofSlate.swift): the first one's left edge, their side, the number's bits.
LEFT, SIDE, BITS = 30, 6, 18


class Picture:
    """An uncompressed .bmp, as `sips` writes it."""

    def __init__(self, data):
        if data[:2] != b"BM":
            raise ValueError("no .bmp")
        start, = struct.unpack_from("<I", data, 10)
        self.width, height = struct.unpack_from("<ii", data, 18)
        bits, = struct.unpack_from("<H", data, 28)
        if bits not in (24, 32):
            raise ValueError(f"{bits} bits a pixel")
        self.height, self.step, self.data = abs(height), bits // 8, data
        row = (self.width * bits + 31) // 32 * 4
        if len(data) < start + row * self.height:
            raise ValueError("the picture is cut off")
        self.first = start + row * (self.height - 1) if height > 0 else start
        self.row = -row if height > 0 else row

    def middle(self, share, x, y, reach):
        """Middle and size of what has a colour round (x, y), all in pixels. A pixel at an edge counts with its share: a recording keeps
        colours only for every second pixel, a yes or no would be off by up to half a point."""
        left, right = max(int(x - reach), 0), min(int(x + reach) + 1, self.width)
        total = sum_x = sum_y = 0
        for line in range(max(int(y - reach), 0), min(int(y + reach) + 1, self.height)):
            at = self.first + line * self.row + left * self.step
            for column in range(left, right):
                part = share(self.data[at + 2], self.data[at + 1], self.data[at])
                if part > 0:
                    part = min(part, 1)
                    total, sum_x, sum_y = total + part, sum_x + part * column, sum_y + part * line
                at += self.step
        return (sum_x / total + 0.5, sum_y / total + 0.5, total) if total else (None, None, 0)


# Whole also as a wide colour screen has them: (234, 51, 247) and (117, 251, 76). The island's own colours have none of either.
def magenta(red, green, blue):
    return (min(red, blue) - green - 40) / 80


def green(red, green, blue):
    return (green - max(red, blue) - 40) / 80


def spots(picture, shot):
    """Per place of a still picture: how far apart cross and ring are in points, None where one of them is missing."""
    scale, out = picture.width / shot["width"], []
    for x, y in shot["spots"]:
        cross = picture.middle(magenta, x * scale, y * scale, REACH * scale)
        ring = picture.middle(green, x * scale, y * scale, REACH * scale)
        seen = cross[2] > CROSS * scale * scale / 2 and ring[2] > RING * scale * scale / 2
        out.append(((cross[0] - ring[0]) ** 2 + (cross[1] - ring[1]) ** 2) ** 0.5 / scale if seen else None)
    return out


def running(picture, shot):
    """The one cross and the one ring of a picture of the running film: their distance in points and the page's delay in milliseconds, by
    where the film has that place when (`way`)."""
    scale, way, found = picture.width / shot["width"], shot["way"], []
    if not way:
        return None
    (left, right), (top, low) = ((min(row[at] for row in way), max(row[at] for row in way)) for at in (1, 2))
    reach = max(right - left, low - top) / 2 + 40
    for colour, least in ((magenta, CROSS), (green, RING)):
        x, y, count = picture.middle(colour, (left + right) / 2 * scale, (top + low) / 2 * scale, reach * scale)
        if count < least * scale * scale / 2:
            return None
        found.append((x / scale, y / scale))
    cross, ring = found

    def when(point):
        return min(way, key=lambda row: (row[1] - point[0]) ** 2 + (row[2] - point[1]) ** 2)[0]

    return ((cross[0] - ring[0]) ** 2 + (cross[1] - ring[1]) ** 2) ** 0.5, (when(ring) - when(cross)) * 1000


def judge(shots):
    """`shots`: (name, shot, picture or None). Lines for the log and whether the proof holds."""
    lines, right, planted, stills, runs = [], True, [], [], []
    lost = [name for name, _, picture in shots if picture is None]
    if lost:
        lines.append(f"{len(lost)} of {len(shots)} pictures are not in the recording: {', '.join(lost)}")
        # A recording may leave out a moment; more than that, and it shows too little of the film.
        right = len(lost) * 4 <= len(shots)
    for name, shot, picture in shots:
        kind = name.split("-")[0]
        if picture is None:
            continue
        if kind in ("still", "weit"):
            offs = spots(picture, shot)
            missing = [n for n, off in zip(shot["names"], offs) if off is None]
            far = [f"{n} {off:.2f}" for n, off in zip(shot["names"], offs) if off is not None and off > LIMIT]
            stills += [off for off in offs if off is not None]
            if missing or far:
                right = False
            lines.append(f"{name} second={shot['time']:.1f} places={len(offs)} most={max([o for o in offs if o is not None], default=0):.2f}"
                         + (f" MISSING {', '.join(missing)}" if missing else "") + (f" TOO FAR {', '.join(far)}" if far else ""))
        elif kind == "fehler":
            planted += spots(picture, shot)
        elif kind == "lauf":
            found = running(picture, shot)
            if found:
                runs.append(found)
                lines.append(f"{name} second={shot['time']:.1f} apart={found[0]:.1f} delay={found[1]:.0f} ms")
            else:
                lines.append(f"{name} second={shot['time']:.1f} left the picture")
    if len(stills) < 60:
        right = False
        lines.append(f"only {len(stills)} places measured, too few")
    if not planted or any(off is None or abs(off - PLANTED) > LIMIT for off in planted):
        right = False
        lines.append(f"the planted mistake was not found: {planted}")
    stills.sort()
    if stills:
        lines.append(f"STANDING places={len(stills)} middle={stills[len(stills) // 2]:.2f} most={stills[-1]:.2f} points, limit {LIMIT}; "
                     f"planted mistake of {PLANTED:.0f} measured as {', '.join('?' if p is None else f'{p:.2f}' for p in planted)}")
    if runs:
        apart, delay = sorted(r[0] for r in runs), sorted(r[1] for r in runs)
        lines.append(f"RUNNING pictures={len(runs)} apart middle={apart[len(apart) // 2]:.1f} most={apart[-1]:.1f} points, "
                     f"delay middle={delay[len(delay) // 2]:.0f} ms from {delay[0]:.0f} to {delay[-1]:.0f} (reported only)")
    return lines, right


def number(row, scale):
    """The film clock's number in the grey pixels of one row through its squares; None if it cannot be read."""
    white = [row[int((LEFT + n * SIDE + SIDE / 2) * scale)] > 127 for n in range(BITS + 4)]
    bits = white[2:BITS + 2]
    if not white[0] or white[1] or not white[-1] or (sum(bits) % 2 == 1) != white[BITS + 2]:
        return None
    return int("".join("1" if bit else "0" for bit in bits), 2) / 1000 - 100


def last_of_each(numbers):
    """{picture's number: the last frame that shows it}. 0 stands between the pictures; behind the point the screen's own frames are counted."""
    return {int(n + 0.0005): frame for frame, n in enumerate(numbers) if n is not None and n >= 1}


def take(folder, width):
    """The probe's pictures out of the recording: {number: path of the .bmp}. `width`: the screen's, in points."""
    recording, still = os.path.join(folder, RECORDING), os.path.join(folder, "bilder")
    size = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height", "-of", "csv=p=0", recording],
                          check=True, capture_output=True, text=True).stdout.strip().strip(",").split(",")
    scale = int(size[0]) / width
    wide, line = int((LEFT + (BITS + 4) * SIDE) * scale), int(SIDE / 2 * scale)
    read = ["ffmpeg", "-nostdin", "-y", "-v", "error", "-i", recording, "-fps_mode", "passthrough"]
    rows = subprocess.run(read + ["-vf", f"format=gray,crop={wide}:1:0:{line}", "-f", "rawvideo", "-"], check=False, capture_output=True)
    numbers = [number(rows.stdout[at:at + wide], scale) for at in range(0, len(rows.stdout) - wide + 1, wide)]
    last = last_of_each(numbers)
    print(f"OWN_WORLD_PROOF recording {size[0]}x{size[1]} frames={len(numbers)} unreadable={numbers.count(None)} pictures={len(last)}"
          + (f" ffmpeg: {rows.stderr.decode(errors='replace').strip()[:200]}" if rows.stderr else ""))
    if not last:
        return {}
    os.makedirs(still, exist_ok=True)
    wanted = sorted(last, key=last.get)
    select = "+".join(f"eq(n\\,{last[n]})" for n in wanted)
    subprocess.run(read + ["-vf", f"select={select}", os.path.join(still, "%04d.bmp")], check=False)
    return {n: os.path.join(still, f"{at + 1:04d}.bmp") for at, n in enumerate(wanted)}


def measure(folder):
    asked = []
    for file in sorted(os.listdir(folder)):
        name, kind = os.path.splitext(file)
        if kind == ".json" and re.fullmatch(r"[a-z]+-\d+", name):
            with open(os.path.join(folder, file), encoding="utf-8") as f:
                asked.append((name, json.load(f)))
    if not asked:
        print("OWN_WORLD_PROOF the probe asked for no picture")
        return False
    taken, shots = take(folder, asked[0][1]["width"]), []
    for name, shot in asked:
        path = taken.get(int(name.split("-")[1]))
        if name.split("-")[0] not in KINDS:
            continue
        try:
            with open(path or "", "rb") as f:
                shots.append((name, shot, Picture(f.read())))
        except (OSError, ValueError):
            shots.append((name, shot, None))
    lines, right = judge(shots)
    for line in lines:
        print("OWN_WORLD_PROOF " + line)
    print("OWN_WORLD_PROOF verdict=" + ("right" if right else "WRONG"))
    return right


class Recording:
    """The simulator's screen, recorded as the film box's other probes are."""

    def __init__(self, simulator, folder, patience=60):
        self.path, begun, words = os.path.join(folder, RECORDING), time.time(), os.path.join(folder, "aufnahme.txt")
        with open(words, "w", encoding="utf-8") as log:
            self.child = subprocess.Popen(["xcrun", "simctl", "io", simulator, "recordVideo", "--codec=h264", "--force", self.path],
                                          stdout=log, stderr=subprocess.STDOUT)
        self.runs, self.size = False, 0
        while not self.runs and self.child.poll() is None and time.time() - begun < patience:
            time.sleep(0.1)
            with open(words, encoding="utf-8", errors="replace") as log:
                self.runs = "Recording started" in log.read()
        print(f"OWN_WORLD_PROOF recording {'began' if self.runs else 'did NOT begin'} after {time.time() - begun:.1f} s", flush=True)

    def stop(self, patience=90):
        if self.child.poll() is None:
            self.child.send_signal(signal.SIGINT)
            try:
                self.child.wait(patience)
            except subprocess.TimeoutExpired:
                self.child.kill()
                self.child.wait()
        self.size = os.path.getsize(self.path) if os.path.exists(self.path) else 0
        print(f"OWN_WORLD_PROOF recording bytes={self.size}", flush=True)
        # The probe waits for it before it wants its page ended: while the Mac writes, it may hear nothing for minutes (run 52369436314).
        with open(os.path.join(os.path.dirname(self.path), WRITTEN), "w", encoding="utf-8"):
            pass


def run(simulator, bundle, folder):
    """Plays the probe and records it up to its last picture. Whether both came to a good end."""
    os.makedirs(folder, exist_ok=True)
    environment = dict(os.environ, SIMCTL_CHILD_FILM_BOX_FOLDER=os.path.abspath(folder), SIMCTL_CHILD_FILM_BOX_PROBE="welt")
    recording = Recording(simulator, folder)
    if not recording.runs:
        recording.stop(5)
        return False
    started, ended, clean = time.time(), False, True
    # Beside the probe, which plays on and soon wants its page ended.
    stopping = threading.Thread(target=recording.stop)
    child = subprocess.Popen(["xcrun", "simctl", "launch", "--console-pty", simulator, bundle, "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"],
                             env=environment, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
    guard = threading.Timer(LONGEST, child.kill)
    guard.start()
    try:
        for line in child.stdout:
            line = line.strip()
            if re.match(r"(FILM_|WELT_)|.*(rror:|atal)", line):
                print(f"{time.time() - started:6.1f} {line[:400]}", flush=True)
            ended = ended or line.startswith("FILM_BOX end failures=0")
            if line == "WELT_RECORDED" and stopping.ident is None:
                stopping.start()
            elif re.fullmatch(r"WELT_KILL \d+", line):
                # The simulator's processes are the Mac's. By its number, never by its name: `pkill -f` took up to 176 s (run 52378722544).
                try:
                    os.kill(int(line.split()[1]), signal.SIGKILL)
                    print("OWN_WORLD_PROOF ended the page's process: yes", flush=True)
                except OSError as error:
                    print(f"OWN_WORLD_PROOF ended the page's process: no, {error}", flush=True)
            elif line.startswith("FILM_WELT Apple's map"):
                clean = False
    finally:
        guard.cancel()
        child.kill()
        child.wait()
        child.stdout.close()
        if stopping.ident is None:
            stopping.start()
        stopping.join()
    if not clean:
        # The run's attachments are public, and Apple's map is in none of them.
        os.remove(recording.path)
        print("OWN_WORLD_PROOF Apple's map was on the screen: the recording is not kept")
    if not ended:
        print("OWN_WORLD_PROOF the probe did not end well")
    return recording.size > 0 and clean and ended


if __name__ == "__main__":
    if len(sys.argv) == 5 and sys.argv[1] == "run":
        sys.exit(0 if run(*sys.argv[2:]) else 1)
    if len(sys.argv) == 3 and sys.argv[1] == "measure":
        sys.exit(0 if measure(sys.argv[2]) else 1)
    raise SystemExit(__doc__)
