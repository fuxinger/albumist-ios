#!/usr/bin/env python3
"""Does the keychain outlive the app? (A173, E30-108; mac-proof.yml, mode keychain)

Albumist remembers its own albums in the keychain, so a user who deletes the app and installs it again finds the history and
undo. All iOS versions so far keep an app's keychain items when the app is deleted, but Apple never promised it
(developer.apple.com/forums/thread/36442). This proof shows it for the iOS we build for, with a small app of its own
(.github/keychain-proof/KeychainProof.swift) that makes the app's own keychain calls (AlbumMemoryItems.swift). To run with every new iOS (.github/toolchain.json). A simulator is no iPhone: the real
device stays a point on Fuchs' list for the build.

Usage: keychain_proof.py make <folder>          writes the XcodeGen project, then: cd <folder> && xcodegen generate
       keychain_proof.py run <udid> <app>       fill, delete the app, install it again, read; exit code 1 when an item is missing
"""
import json
import os
import re
import shutil
import subprocess
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
# The proof's own app, and the keychain calls Albumist itself makes.
SOURCES = [".github/keychain-proof/KeychainProof.swift", "App/Albumist/Platform/AlbumMemoryItems.swift"]
BUNDLE = "app.albumist.keychainproof"
# A large library: 500 albums with 300 photos each, 8 characters a photo and some for the rest.
ITEMS, BYTES = 500, 2600
BIG = [1_000_000, 5_000_000]


def project():
    base = {
        "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE, "SWIFT_VERSION": "6.0", "TARGETED_DEVICE_FAMILY": "1", "GENERATE_INFOPLIST_FILE": True,
        "INFOPLIST_KEY_UILaunchScreen_Generation": True, "ASSETCATALOG_COMPILER_APPICON_NAME": "", "ENABLE_DEBUG_DYLIB": False,
        # Signed for this Mac only ("-"): without a signature the app has no keychain at all (errSecMissingEntitlement, -34018).
        "CODE_SIGN_IDENTITY": "-", "CODE_SIGN_STYLE": "Manual", "CODE_SIGNING_ALLOWED": True, "CODE_SIGNING_REQUIRED": False}
    target = {
        "type": "application", "platform": "iOS", "sources": [{"path": os.path.basename(source)} for source in SOURCES], "settings": {"base": base},
        "entitlements": {"path": "KeychainProof.entitlements", "properties": {"keychain-access-groups": ["$(AppIdentifierPrefix)" + BUNDLE]}}}
    return {
        "name": "KeychainProof", "options": {"bundleIdPrefix": "app.albumist", "deploymentTarget": {"iOS": "26.0"}},
        "targets": {"KeychainProof": target}, "schemes": {"KeychainProof": {"build": {"targets": {"KeychainProof": "all"}}}}}


def make(folder):
    os.makedirs(folder, exist_ok=True)
    for source in SOURCES:
        shutil.copyfile(os.path.join(ROOT, source), os.path.join(folder, os.path.basename(source)))
    # JSON is YAML: XcodeGen reads it as project.yml.
    with open(os.path.join(folder, "project.yml"), "w", encoding="utf-8") as f:
        json.dump(project(), f, indent=2)


def fields(line):
    """`read listed=500 file=0` as {"": "read", "listed": "500", "file": "0"}."""
    words = line.split("KEYCHAIN_PROOF ", 1)[1].split()
    return {"": words[0], **dict(re.findall(r"(\w+)=(\S+)", line))}


def verdict(filled, before, after):
    """What is wrong, or [] when every item outlived the app. `filled`: the fill line; `before` and `after`: the read lines
    (`fields`) around the deletion. Anything unclear is a failure: a missing line, an app that was not deleted, an item with other bytes."""
    wrong = []
    for key, expected in (("ok", str(ITEMS)), ("over", "50"), ("removed", "1")):
        if filled.get(key) != expected:
            wrong.append(f"fill: {key}={filled.get(key)}, expected {expected}")
    for name, line in (("before", before), ("after", after)):
        if not line:
            wrong.append(f"no answer {name} the app was deleted")
            continue
        for key in ("listed", "whole"):
            if line.get(key) != str(ITEMS):
                wrong.append(f"{name}: {key}={line.get(key)}, expected {ITEMS}")
    if before and (before.get("file"), before.get("default")) != ("1", "1"):
        wrong.append("before: the app's own file and default are not there, so their absence after it proves nothing")
    if after and (after.get("file"), after.get("default")) != ("0", "0"):
        wrong.append("after: the app's own file or default is still there, it was not deleted")
    return wrong


def simctl(*args, timeout=120):
    done = subprocess.run(["xcrun", "simctl", *args], capture_output=True, text=True, timeout=timeout)
    if done.returncode != 0:
        print(f"KEYCHAIN_STEP simctl {args[0]} exit={done.returncode} {done.stderr.strip()[:400]}", flush=True)
    return done


def ask(udid, *args):
    """The app's answer to one command, {} when there is none."""
    done = simctl("launch", "--console-pty", "--terminate-running-process", udid, BUNDLE, *args)
    lines = [line.strip() for line in done.stdout.splitlines() if "KEYCHAIN_PROOF " in line]
    for line in lines or [f"KEYCHAIN_STEP no answer to {' '.join(args)}: {done.stdout.strip()[-400:]}"]:
        print(line, flush=True)
    return fields(lines[-1]) if lines else {}


def run(udid, app):
    simctl("install", udid, app)
    ask(udid, "clear")
    filled = ask(udid, "fill", str(ITEMS), str(BYTES))
    before = ask(udid, "read")
    simctl("uninstall", udid, BUNDLE)
    gone = subprocess.run(["xcrun", "simctl", "get_app_container", udid, BUNDLE], capture_output=True, text=True).returncode != 0
    print(f"KEYCHAIN_STEP deleted={gone}", flush=True)
    simctl("install", udid, app)
    after = ask(udid, "read")
    for size in BIG:
        ask(udid, "big", str(size))
    ask(udid, "clear")
    wrong = verdict(filled, before, after) + ([] if gone else ["the app was still installed after it was deleted"])
    for line in wrong:
        print(f"::error title=Keychain proof::{line}")
    print("KEYCHAIN_VERDICT " + ("the keychain outlives the app" if not wrong else "NOT proven"))
    return 1 if wrong else 0


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "make":
        make(sys.argv[2])
    elif len(sys.argv) == 4 and sys.argv[1] == "run":
        sys.exit(run(sys.argv[2], sys.argv[3]))
    else:
        raise SystemExit(__doc__)
