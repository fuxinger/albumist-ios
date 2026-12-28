#!/usr/bin/env python3
"""Is a copy of a simulator that has started once ready sooner than a fresh one? (A221, mac-proof.yml, mode sim-copy)

Why (measured 24.12.2026, jobs 159603773825, 159508413272, 159167126588): a Mac that builds and then tests waits 5 to 6.5
minutes for each group's simulator. A fresh simulator sets itself up in its first start, which keeps the Mac's three cores
busy for minutes: 100 to 175 s until it has started, and giving the app access to the photos, a second on a quiet Mac, takes
72 to 188 s beside it. The idea: let one simulator go through that once, switch it off and give every group a copy
(`simctl clone`). A copy has never seen the app either, so no group tests on a used device.

Usage: sim_copy_proof.py measure [--pack FILE]   on one Mac: fresh, two copies, and the fresh one erased as today's second group
       sim_copy_proof.py restore FILE            on another Mac, as its first start: the device made from FILE
Every start is one line: SIM_COPY <which> booted=<s> prepared=<s> calm=<s> (seconds since the start; calm: `settle` of
ui_tests.py, what a group waits for). SIM_COPY_DEVICE and SIM_COPY_PACK are sizes and times of the copy itself. Measures
only; exit code 1 when a start or a copy failed, so nothing unclear passes for a number.
"""
from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import sys
import time

import ui_tests

DEVICES = os.path.expanduser("~/Library/Developer/CoreSimulator/Devices")
UDID = re.compile(r"[0-9A-F]{8}(?:-[0-9A-F]{4}){3}-[0-9A-F]{12}")
# After the first calm a fresh simulator goes on setting itself up (SIM_WATCH, 2.12.2026); its copies should not have to.
REST_S = 60


class Failed(Exception):
    pass


def simctl(*command: str, timeout: float = 300) -> str:
    code, output = ui_tests.sh(["xcrun", "simctl", *command], timeout=timeout, quiet=True)
    if code != 0:
        raise Failed(f"simctl {command[0]}: {' '.join(output.split())[:200]}")
    return output.strip()


def new_udid(output: str) -> str:
    """The device `simctl clone` or `simctl create` names on its last line."""
    found = UDID.findall(output)
    if not found:
        raise Failed(f"no new device in {output[:200]!r}")
    return found[-1]


def start(which: str, udid: str, clock=time.monotonic) -> dict:
    """Starts the device exactly as a group does (ui_tests.py boot, prepare, settle) and says when it was ready."""
    begun = clock()
    if not ui_tests.boot(udid):
        raise Failed(f"{which} did not start")
    booted = clock() - begun
    ui_tests.prepare(udid)
    prepared = clock() - begun
    settled = ui_tests.settle(lambda: ui_tests.simulator_probe(udid), limit=ui_tests.SETTLE_LIMIT)
    calm = clock() - begun
    print(f"SIM_COPY {which} booted={booted:.0f} prepared={prepared:.0f} calm={f'{calm:.0f}' if settled else 'never'}", flush=True)
    return {"which": which, "booted": booted, "prepared": prepared, "calm": calm if settled else None}


def stop(udid: str) -> None:
    simctl("shutdown", udid, timeout=180)


def megabytes(path: str) -> int:
    code, output = ui_tests.sh(["du", "-sk", path], timeout=120, quiet=True)
    # du ends with 1 when it could not read a single file, and its lines about that are in the output too.
    sums = re.findall(r"^(\d+)\s+" + re.escape(path) + "$", output, re.M)
    if not sums:
        raise Failed(f"size of the device unknown (du {code})")
    return int(sums[-1]) // 1024


def measure(pack: str | None, clock=time.monotonic, sleep=time.sleep) -> None:
    first = ui_tests.pick("pro")
    if not first:
        raise Failed("no simulator")
    start("fresh", first)
    sleep(REST_S)
    stop(first)
    print(f"SIM_COPY_DEVICE size={megabytes(os.path.join(DEVICES, first))} MB", flush=True)
    for number in (1, 2):
        begun = clock()
        copy = new_udid(simctl("clone", first, f"Albumist copy {number}"))
        print(f"SIM_COPY_DEVICE copy {number} made in {clock() - begun:.1f} s", flush=True)
        start(f"copy-{number}", copy)
        stop(copy)
        simctl("delete", copy)
    if pack:
        begun = clock()
        code, output = ui_tests.sh(["tar", "-czf", pack, "-C", os.path.join(DEVICES, first), "data"], timeout=900, quiet=True)
        if code != 0:
            raise Failed(f"tar: {' '.join(output.split())[:200]}")
        print(f"SIM_COPY_PACK {os.path.getsize(pack) // 1024 // 1024} MB in {clock() - begun:.0f} s", flush=True)
    simctl("erase", first)
    start("erased", first)


def restore(pack: str, clock=time.monotonic) -> None:
    from pick_simulator import pins
    toolchain = pins()
    begun = clock()
    # The type of the image's own iPhone, on the pinned iOS: the device this file came from (ui_tests.py pick).
    listing = simctl("list", "devices", "available", "-j")
    device = new_udid(simctl("create", "Albumist prepared", device_type(listing, ui_tests.pick("pro")), toolchain["runtime"]["identifier"]))
    data = os.path.join(DEVICES, device, "data")
    shutil.rmtree(data, ignore_errors=True)
    code, output = ui_tests.sh(["tar", "-xzf", pack, "-C", os.path.join(DEVICES, device)], timeout=900, quiet=True)
    if code != 0 or not os.path.isdir(data):
        raise Failed(f"tar: {' '.join(output.split())[:200]}")
    print(f"SIM_COPY_PACK unpacked in {clock() - begun:.0f} s", flush=True)
    start("restored", device)


def device_type(listing: str, udid: str) -> str:
    """The device type of `udid` in `simctl list devices available -j`."""
    for devices in json.loads(listing)["devices"].values():
        for device in devices:
            if device.get("udid") == udid and udid:
                return device["deviceTypeIdentifier"]
    raise Failed("the pinned simulator is not in the list")


def main() -> int:
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="command", required=True)
    m = sub.add_parser("measure")
    m.add_argument("--pack")
    r = sub.add_parser("restore")
    r.add_argument("pack")
    args = parser.parse_args()
    try:
        measure(args.pack) if args.command == "measure" else restore(args.pack)
    except Failed as error:
        print(f"::error title=Simulator copy::{error}", flush=True)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
