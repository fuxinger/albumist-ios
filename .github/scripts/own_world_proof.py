#!/usr/bin/env python3
"""The Mac proof of a film ground of our own (A244): do the light line and the markers lie on it?

Usage: python3 .github/scripts/own_world_proof.py run <simulator> <bundle id> <folder>     plays the film box's probe `welt`, takes
                                                                                            the pictures it asks for, measures them
       python3 .github/scripts/own_world_proof.py measure <folder>                          measures pictures (.bmp) that are there

The page draws a magenta cross where a place lies on its ground, the app four green squares round the point where the film puts that
place (FilmBoxWelt.swift). Each picture comes with a .json: `spots` are the app's places in points, `width` the screen's. Measured is how far the middle of
the cross lies from the middle of its ring. Limits (Fragen, 28.12.2026): one point while the film stands; a planted mistake of three
points has to be found, or the measuring itself is worth nothing. While the film runs the distance is reported, no limit: the simulator
puts the two processes' pictures together in its own way, the delay on the iPhone is another.
"""
import json
import os
import re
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

    def middle(self, is_colour, x, y, reach):
        """Middle and number of the pixels of a colour round (x, y), all in pixels."""
        left, right = max(int(x - reach), 0), min(int(x + reach) + 1, self.width)
        total = sum_x = sum_y = 0
        for line in range(max(int(y - reach), 0), min(int(y + reach) + 1, self.height)):
            at = self.first + line * self.row + left * self.step
            for column in range(left, right):
                if is_colour(self.data[at + 2], self.data[at + 1], self.data[at]):
                    total, sum_x, sum_y = total + 1, sum_x + column, sum_y + line
                at += self.step
        return (sum_x / total + 0.5, sum_y / total + 0.5, total) if total else (None, None, 0)


# Also as a wide colour screen has them: (234, 51, 247) and (117, 251, 76).
def is_magenta(red, green, blue):
    return red > 190 and blue > 190 and green < 110


def is_green(red, green, blue):
    return green > 190 and red < 160 and blue < 130


def spots(picture, shot):
    """Per place of a still picture: how far apart cross and ring are in points, None where one of them is missing."""
    scale, out = picture.width / shot["width"], []
    for x, y in shot["spots"]:
        cross = picture.middle(is_magenta, x * scale, y * scale, REACH * scale)
        ring = picture.middle(is_green, x * scale, y * scale, REACH * scale)
        seen = cross[2] > CROSS * scale * scale / 2 and ring[2] > RING * scale * scale / 2
        out.append(((cross[0] - ring[0]) ** 2 + (cross[1] - ring[1]) ** 2) ** 0.5 / scale if seen else None)
    return out


def running(picture, shot):
    """The one cross and the one ring of a picture of the running film: their distance in points and the page's delay in milliseconds, by
    where the film has that place when (`way`)."""
    scale = picture.width / shot["width"]
    found = []
    for colour, least in ((is_magenta, CROSS), (is_green, RING)):
        x, y, number = picture.middle(colour, picture.width / 2, picture.height / 2, picture.height)
        if number < least * scale * scale / 2:
            return None
        found.append((x / scale, y / scale))
    (cross, ring), way = found, shot["way"]

    def when(point):
        return min(way, key=lambda row: (row[1] - point[0]) ** 2 + (row[2] - point[1]) ** 2)[0]

    return ((cross[0] - ring[0]) ** 2 + (cross[1] - ring[1]) ** 2) ** 0.5, (when(ring) - when(cross)) * 1000


def judge(shots):
    """`shots`: (name, shot, picture). Lines for the log and whether the proof holds."""
    lines, right, planted, stills, runs = [], True, [], [], []
    for name, shot, picture in shots:
        kind = name.split("-")[0]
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


def measure(folder):
    shots = []
    for file in sorted(os.listdir(folder)):
        name, kind = os.path.splitext(file)
        if kind == ".json" and name.split("-")[0] in ("still", "weit", "fehler", "lauf"):
            with open(os.path.join(folder, file), encoding="utf-8") as f:
                shot = json.load(f)
            try:
                with open(os.path.join(folder, name + ".bmp"), "rb") as f:
                    shots.append((name, shot, Picture(f.read())))
            except (OSError, ValueError) as error:
                print(f"OWN_WORLD_PROOF {name} has no picture: {error}")
                return False
    lines, right = judge(shots)
    for line in lines:
        print("OWN_WORLD_PROOF " + line)
    print("OWN_WORLD_PROOF verdict=" + ("right" if right else "WRONG"))
    return right


def answer(line, simulator, folder):
    """What the probe asks for in a line of its output."""
    shot = re.match(r"WELT_SHOT ([a-z]+-\d+)\s*$", line)
    if shot:
        name = shot.group(1)
        path = os.path.join(folder, name)
        subprocess.run(["xcrun", "simctl", "io", simulator, "screenshot", "--type=png", path + ".png"], check=False, capture_output=True, timeout=30)
        open(path + ".done", "w").close()
    elif re.match(r"WELT_KILL\s*$", line):
        # The simulator's processes are the Mac's: the page's own, nothing else runs one here.
        killed = subprocess.run(["pkill", "-f", "com.apple.WebKit.WebContent"], check=False).returncode
        print(f"OWN_WORLD_PROOF ended the page's process: {'yes' if killed == 0 else 'there was none'}", flush=True)


def run(simulator, bundle, folder):
    os.makedirs(folder, exist_ok=True)
    environment = dict(os.environ, SIMCTL_CHILD_FILM_BOX_FOLDER=os.path.abspath(folder), SIMCTL_CHILD_FILM_BOX_PROBE="welt")
    started, ended = time.time(), False
    child = subprocess.Popen(["xcrun", "simctl", "launch", "--console-pty", simulator, bundle, "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"],
                             env=environment, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
    guard = threading.Timer(LONGEST, child.kill)
    guard.start()
    for line in child.stdout:
        line = line.strip()
        if re.match(r"(FILM_|WELT_)|.*(rror:|atal)", line):
            print(f"{time.time() - started:6.1f} {line[:400]}", flush=True)
        ended = ended or line.startswith("FILM_BOX end failures=0")
        answer(line, simulator, folder)
    child.wait()
    guard.cancel()
    for file in sorted(os.listdir(folder)):
        name, kind = os.path.splitext(file)
        if kind == ".png" and name.split("-")[0] in ("still", "weit", "fehler", "lauf"):
            path = os.path.join(folder, name)
            subprocess.run(["sips", "-s", "format", "bmp", path + ".png", "--out", path + ".bmp"], check=False, capture_output=True)
    right = measure(folder)
    for file in os.listdir(folder):
        if file.endswith((".bmp", ".done")):
            os.remove(os.path.join(folder, file))
    if not ended:
        print("OWN_WORLD_PROOF the probe did not end well")
    return right and ended


if __name__ == "__main__":
    if len(sys.argv) == 5 and sys.argv[1] == "run":
        sys.exit(0 if run(*sys.argv[2:]) else 1)
    if len(sys.argv) == 3 and sys.argv[1] == "measure":
        sys.exit(0 if measure(sys.argv[2]) else 1)
    raise SystemExit(__doc__)
