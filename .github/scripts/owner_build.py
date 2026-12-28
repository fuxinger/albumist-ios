"""The big self-test of Fuchs' own builds in a finished app (A226, E30-162): stamps its inbox in, and proves before the upload that no
build for testers or the App Store holds it.

Usage: python3 owner_build.py stamp APP --gate GATE     (address in the environment: OWNER_INBOX)
       python3 owner_build.py check APP --gate GATE

  GATE   the gate of testflight.yml: big (testers and the App Store) or small, fast, owner (only Fuchs).
  stamp  writes the address the app sends its encrypted reports to into Info.plist (AlbumistOwnerInbox), before the app is signed. Only
         for the gates of his builds; without an address, or with one of another form (a warning), the build only offers "Teilen".
  check  reads the app itself, not its source: big needs an app without the self-test (its mark in no file) and without the address;
         the other gates need the self-test, and say whether it sends.

The address is a secret of the upload environment: neither command ever prints it.
"""
from __future__ import annotations

import argparse
import os
import plistlib
import re
import sys

KEY = "AlbumistOwnerInbox"
# OwnerEnvelope.mark (App/Albumist/OwnerCheck/Core/OwnerEnvelope.swift): in every app that can make a report.
MARK = b"albumist-owner-report-envelope/"
HIS = ("small", "fast", "owner")
GATES = ("big", *HIS)
# As OwnerInbox reads it: Oracle's pre-authenticated request for a whole bucket, in its two forms.
ADDRESS = re.compile(r"https://[a-z0-9.-]+\.(?:oraclecloud|customer-oci)\.com/p/[^/?#\s]+/n/[^/?#\s]+/b/[^/?#\s]+/o/")


class Problem(Exception):
    pass


def info_path(app: str) -> str:
    path = os.path.join(app, "Info.plist")
    if not os.path.isfile(path):
        raise Problem("the app has no Info.plist")
    return path


def read_info(app: str) -> dict:
    with open(info_path(app), "rb") as f:
        return plistlib.load(f)


def files_with_mark(app: str) -> list[str]:
    """Every file of the app that holds the mark, by its path in the app; read in pieces that overlap by the mark's length."""
    found = []
    for folder, _, names in os.walk(app):
        for name in names:
            path = os.path.join(folder, name)
            if os.path.islink(path):
                continue
            with open(path, "rb") as f:
                rest = b""
                while piece := f.read(1 << 20):
                    if MARK in rest + piece:
                        found.append(os.path.relpath(path, app))
                        break
                    rest = piece[-len(MARK):]
    return sorted(found)


def stamp(app: str, gate: str, address: str) -> str:
    info, address = read_info(app), address.strip()
    if KEY in info:
        raise Problem(f"{KEY} is in the app already")
    if gate not in HIS:
        return "for testers: no inbox stamped"
    if not address:
        return "no inbox is set up (secret OWNER_INBOX): the build only offers „Teilen“"
    if not files_with_mark(app):
        raise Problem("the app holds no self-test that could use the inbox")
    if not ADDRESS.fullmatch(address):
        return ("::warning title=Big self-test::the secret OWNER_INBOX is no address of the inbox (it ends with /o/ and is for the whole bucket): "
                "the build only offers „Teilen“")
    info[KEY] = address
    with open(info_path(app), "wb") as f:
        plistlib.dump(info, f, fmt=plistlib.FMT_BINARY)
    return "the inbox is stamped into the app"


def check(app: str, gate: str) -> str:
    inbox, files = read_info(app).get(KEY), files_with_mark(app)
    if gate not in HIS:
        problems = []
        if files:
            problems.append(f"it holds the big self-test ({', '.join(files)})")
        if inbox is not None:
            problems.append(f"it holds the address of its inbox ({KEY})")
        if problems:
            raise Problem("this build is for testers, but " + " and ".join(problems))
        return "for testers: neither the big self-test nor its inbox is in the app"
    if not files:
        raise Problem("the big self-test is missing in a build only for Fuchs")
    if inbox is not None and not ADDRESS.fullmatch(str(inbox)):
        raise Problem(f"{KEY} in the app is no address of the inbox")
    return "only for Fuchs: the big self-test is in the app, it " + ("sends its report" if inbox else "only shares its report")


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("command", choices=("stamp", "check"))
    parser.add_argument("app")
    parser.add_argument("--gate", required=True, choices=GATES)
    args = parser.parse_args(argv)
    try:
        said = stamp(args.app, args.gate, os.environ.get("OWNER_INBOX", "")) if args.command == "stamp" else check(args.app, args.gate)
    except Problem as problem:
        print(f"::error title=Big self-test::{problem}")
        return 1
    print(said if said.startswith("::") else f"OWNER_BUILD {args.command} {args.gate}: {said}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
