#!/usr/bin/env python3
"""Whether the way from the start page's photo into the album and back is whole, picture by picture (A204, 24.12.2026).

Usage: python3 .github/scripts/stage_frames.py frames.txt

`frames.txt` comes from .github/film-box/Einzelbilder.swift: one line for each picture of the film box's recording (probe `stage`), with the
number in the film clock's strip. `FilmBoxStageWay.swift` writes them: each way has ten of them from its own `start` on:
    start + 0.1 ... start + 1 the page at rest, before the tap
    start + 1 ... start + 5   since the tap
    start + 5 ... start + 10  since ✕ or „Fertig“
    0                       the way is over: a recording that ends before is not whole

The accepted draft's check: how far each picture is from the last one. Once it is all but there it may never go away again; a layer that shows
its last picture once more after it faded was the draft's fault nobody saw. Also: nothing is black, no single picture flashes, the way begins
with the page as it was and ends with it. A way that is missing, or whose pictures cannot be read, is a failure, never a pass.
"""
import sys

WAYS = {"early": -95, "late": -85, "open": -75, "grown": -65}
# Grey steps of 255, as a mean over the picture.
QUIET, SAME, BLACK, FLASH = 4.0, 3.0, 8.0, 18.0
LEAST_REST, LEAST_MOVING = 3, 10
UNREADABLE = 0.1


def read(lines):
    """(number or None, picture) for each line; None for a line that is no picture."""
    found = []
    for line in lines:
        parts = line.split()
        if len(parts) != 3:
            found.append((None, None))
            continue
        try:
            picture = bytes.fromhex(parts[2])
            number = None if parts[1] == "-" else float(parts[1])
        except ValueError:
            picture, number = None, None
        found.append((number, picture or None))
    return found


def apart(a, b):
    return sum(abs(x - y) for x, y in zip(a, b)) / len(a)


def way(name, start, pictures):
    """What is wrong with one way."""
    own = [at for at, (number, picture) in enumerate(pictures) if number is not None and picture and start <= number < start + 10]
    if not own:
        return [f"{name}: no picture of it"]
    if not any(number == 0 for number, picture in pictures[own[-1] + 1:] if picture):
        return [f"{name}: the recording ends before the way does"]
    span = pictures[own[0]:own[-1] + 1]
    lost = sum(1 for number, picture in span if number is None or not picture)
    if lost > UNREADABLE * len(span):
        return [f"{name}: {lost} of {len(span)} pictures cannot be read"]
    span = [(number - start, picture) for number, picture in span if number is not None and picture]
    if len({len(picture) for _, picture in span}) != 1:
        return [f"{name}: its pictures are not of one size"]
    rest = [p for n, p in span if n < 1]
    into = [p for n, p in span if 1 <= n < 5]
    back = [p for n, p in span if n >= 5]
    if len(rest) < LEAST_REST or len(into) < LEAST_MOVING or len(back) < LEAST_MOVING:
        return [f"{name}: too few pictures ({len(rest)} at rest, {len(into)} on the way in, {len(back)} back)"]
    wrong = []
    page, last = rest[-1], back[-1]
    if apart(into[0], page) > SAME:
        wrong.append(f"{name}: the way begins {apart(into[0], page):.1f} away from the page")
    if apart(last, page) > SAME:
        wrong.append(f"{name}: it ends {apart(last, page):.1f} away from the page as it was")
    far = [apart(p, last) for p in back]
    quiet = next(at for at, d in enumerate(far) if d < QUIET)
    again = max(far[quiet:])
    if again >= QUIET:
        wrong.append(f"{name}: after picture {quiet} of {len(far)} it lay there and went away again, {again:.1f} at most")
    if len(far) - quiet < LEAST_REST:
        wrong.append(f"{name}: it does not come to rest")
    moving = into + back
    if min(sum(p) / len(p) for p in moving) < BLACK:
        wrong.append(f"{name}: a black picture")
    for part, what in ((into, "in"), (back, "back")):
        for one, middle, other in zip(part, part[1:], part[2:]):
            if apart(one, other) < QUIET and min(apart(one, middle), apart(middle, other)) > FLASH:
                wrong.append(f"{name}: a single picture flashes on the way {what}")
                break
    return wrong


def check(lines, ways=None):
    pictures = read(lines)
    return [wrong for name, start in (ways or WAYS).items() for wrong in way(name, start, pictures)]


def main():
    with open(sys.argv[1], encoding="utf-8") as f:
        lines = f.read().splitlines()
    wrong = check(lines)
    for line in wrong:
        print(f"::error title=Way back to the start page::{line}")
    print(f"STAGE_FRAMES pictures={len(lines)} ways={len(WAYS)} failures={len(wrong)}")
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())
