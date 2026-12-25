#!/usr/bin/env python3
"""What is left of the walk (A219, only on this branch): tour_rest.py <script> <log> <rest>. The scenes after the last one the
log names, behind a fresh start; exit 1 when the walk came to its end or nothing is left."""
import os
import sys

script, log, rest = sys.argv[1:4]
lines = open(script, encoding="utf-8").read().split("\n")
done = open(log, encoding="utf-8").read().split("\n") if os.path.exists(log) else []
done = [line for line in done if line.strip()]
if done and done[-1].split()[2:] == ["end"]:
    sys.exit(1)
seen = [line.split(" -> ")[0].split(None, 2)[2] for line in done if " scene " in line]
scenes = [i for i, line in enumerate(lines) if line.startswith("scene ")]
last = max((i for i in scenes if lines[i].strip() in [s.strip() for s in seen]), default=None)
after = [i for i in scenes if last is None or i > last]
if last is None or not after:
    sys.exit(1)
start = """launch
if onboarding.letsGo
tap onboarding.letsGo
wait 2
tap onboarding.start|access.continue
waitFor startPage.trips|startPage.hero 600
waitGone analysis.pause 900
end
"""
open(rest, "w", encoding="utf-8").write(start + "\n".join(lines[after[0]:]))
print("TOUR_REST goes on with", lines[after[0]])
