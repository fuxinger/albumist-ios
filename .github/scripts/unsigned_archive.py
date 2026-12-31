#!/usr/bin/env python3
"""The app of an unsigned Release archive, handed from a Mac to Linux (A221 b, E30-156; every build since A221 c, E30-170).

  python3 unsigned_archive.py build OUT --commit SHA [--facts]
      On the Mac: archives that commit from a fresh working copy without a signature and without a team, as testflight.yml does
      (test_unsigned_archive.py compares the two commands), with placeholders for the number and the commit, writes Apple's
      symbol files and packs both into OUT. ui.yml (a Mac of the full run, after its tests) and mac-proof.yml (mode archive) use
      it. --facts: also prints what is in the archive.
  python3 unsigned_archive.py unpack OUT TARGET [--sha256 SHA] --commit SHA
      On Linux. files.json must have exactly that SHA-256 (a probe, where a person names it; an archive that archive_source.py
      found has GitHub's own SHA-256 of the artifact, which download-artifact checks) and name that commit, and app.tar exactly the
      files it names, no other, each with its SHA-256, size and mode. Anything else (a link, a path outside, a file twice) is
      refused and TARGET stays empty.

An archive holds no secret as long as no team is in it: `pack` refuses one that names a team or carries a profile.
Environment (build): RUNNER_TEMP.
"""
from __future__ import annotations

import argparse
import glob
import hashlib
import json
import os
import plistlib
import shutil
import stat
import subprocess
import sys
import tarfile
import time

LIST, TAR = "files.json", "app.tar"
BLOCK = 1 << 20
# testflight.yml's own command (step "Archive (unsigned; signed for the App Store during export)") without the team.
ARCHIVE = ("xcodebuild", "archive", "-project", "Albumist.xcodeproj", "-scheme", "Albumist", "-configuration", "Release",
           "-destination", "generic/platform=iOS", "CODE_SIGNING_ALLOWED=NO", "CODE_SIGNING_REQUIRED=NO", "CODE_SIGN_IDENTITY=")
# Linux takes no archive for testers or the App Store (testflight.yml, release-linux): Fuchs' own build, with the big self-test
# (App/project.yml, E30-162). owner_build.py looks into the app before it is signed.
OWN_BUILD = ("ALBUMIST_OWN_BUILD=ALBUMIST_OWNER",)
# Linux writes the real ones (linux_upload.py, write_info).
PLACEHOLDERS = ("ALBUMIST_COMMIT=unsigned", "CURRENT_PROJECT_VERSION=1")


class Refused(Exception):
    """The hand-over is not what it says."""


def sha256(path: str) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as f:
        while block := f.read(BLOCK):
            digest.update(block)
    return digest.hexdigest()


def find_app(archive: str) -> str:
    apps = glob.glob(os.path.join(archive, "Products", "Applications", "*.app"))
    if len(apps) != 1:
        raise Refused(f"expected one app in {archive}/Products/Applications, found {len(apps)}")
    return apps[0]


def team_problems(archive: str, app: str) -> list[str]:
    """What must not leave the Mac: a profile, in the app or in an extension of it, or a team in the archive's own plist."""
    problems = [f"{os.path.relpath(os.path.join(at, name), app)} is in the app" for at, folders, names in os.walk(app)
                for name in ("embedded.mobileprovision", "_CodeSignature") if name in folders + names]
    plist = os.path.join(archive, "Info.plist")
    if os.path.exists(plist):
        with open(plist, "rb") as f:
            properties = plistlib.load(f).get("ApplicationProperties", {})
        for key in ("Team", "SigningIdentity"):
            if properties.get(key):
                problems.append(f"the archive names a {key}")
    return problems


def listing(root: str, prefix: str) -> dict[str, dict]:
    """Every file below root, named with prefix in front. A link is refused: an iOS app has none."""
    files = {}
    for folder, folders, names in os.walk(root):
        for name in sorted(folders + names):
            path = os.path.join(folder, name)
            if os.path.islink(path):
                raise Refused(f"{os.path.relpath(path, root)} is a link")
        for name in sorted(names):
            path = os.path.join(folder, name)
            mode = 0o755 if os.stat(path).st_mode & stat.S_IXUSR else 0o644
            files[f"{prefix}/{os.path.relpath(path, root)}"] = {
                "sha256": sha256(path), "size": os.path.getsize(path), "mode": mode}
    return files


def pack(archive: str, out: str, commit: str, symbols: str | None) -> str:
    """Writes OUT/app.tar (the app as Payload/<name>.app and Apple's symbol files as Symbols/) and OUT/files.json (the commit it was
    built from; SHA-256, size and mode of every file). Prints HANDOVER lines: sizes, what is inside, and the SHA-256 of files.json,
    which names this app for whoever takes it."""
    app = find_app(archive)
    if problems := team_problems(archive, app):
        raise Refused("; ".join(problems))
    sources = {f"Payload/{os.path.basename(app)}": app}
    if symbols and os.listdir(symbols):
        sources["Symbols"] = symbols
    os.makedirs(out, exist_ok=True)
    files = {}
    with tarfile.open(os.path.join(out, TAR), "w", format=tarfile.PAX_FORMAT) as tar:
        for prefix, root in sources.items():
            part = listing(root, prefix)
            files.update(part)
            for name, entry in sorted(part.items()):
                info = tarfile.TarInfo(name)
                info.size, info.mode = entry["size"], entry["mode"]
                with open(os.path.join(root, os.path.relpath(name, prefix)), "rb") as f:
                    tar.addfile(info, f)
    with open(os.path.join(out, LIST), "w", encoding="utf-8") as f:
        json.dump({"commit": commit, "files": files}, f, indent=1, sort_keys=True, ensure_ascii=False)
    name = sha256(os.path.join(out, LIST))
    app_size = sum(entry["size"] for path, entry in files.items() if path.startswith("Payload/"))
    print(f"HANDOVER {len(files)} files, app {app_size / 1e6:.1f} MB, "
          f"{sum(path.startswith('Symbols/') for path in files)} symbol files")
    print(f"HANDOVER sha256 {name}")
    return name


def symbols_of(archive: str, folder: str, run=subprocess.run) -> None:
    """Apple's symbol files, as Xcode's export writes them with uploadSymbols: one <UUID>.symbols per architecture, for the folder
    Symbols of the ipa. A cached archive without them can block a replacement for seven days."""
    os.makedirs(folder, exist_ok=True)
    app = find_app(archive)
    done = run(["xcrun", "symbols", "-noTextInSOD", "-noDaemon", "-arch", "all", "-symbolsPackageDir", folder,
                os.path.join(app, os.path.splitext(os.path.basename(app))[0]), *sorted(glob.glob(os.path.join(archive, "dSYMs", "*.dSYM")))],
               stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace", check=False)
    if done.returncode:
        print("\n".join(done.stdout.splitlines()[-5:]))
        raise Refused(f"xcrun symbols failed with {done.returncode}")
    with os.scandir(folder) as entries:
        if not any(e.name.endswith(".symbols") and e.is_file(follow_symlinks=False) and e.stat().st_size for e in entries):
            raise Refused("xcrun symbols left no non-empty symbol file")


def facts(archive: str, run=subprocess.run) -> None:
    app = find_app(archive)
    binary = os.path.join(app, os.path.splitext(os.path.basename(app))[0])
    dsyms = sorted(glob.glob(os.path.join(archive, "dSYMs", "*.dSYM")))
    for word, command in (("UUID", ["xcrun", "dwarfdump", "--uuid", binary, *dsyms]), ("KB", ["du", "-sk", archive, app]),
                          ("SIGNATURE", ["codesign", "-dv", binary]),
                          ("APP_PLIST", ["plutil", "-convert", "xml1", "-o", "-", os.path.join(app, "Info.plist")]),
                          ("PLIST", ["plutil", "-convert", "xml1", "-o", "-", os.path.join(archive, "Info.plist")])):
        done = run(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace", check=False)
        print("\n".join(f"ARCHIVE_{word} {line}" for line in done.stdout.splitlines()), flush=True)


def build(out: str, commit: str, tell: bool, run=subprocess.run, clock=time.monotonic) -> str:
    """The archive of `commit`, packed into `out`. The working copy is a fresh one: what tests left in the checkout never gets in."""
    temp = os.environ["RUNNER_TEMP"]
    tree, archive, symbols = (os.path.join(temp, name) for name in ("archive-tree", "Unsigned.xcarchive", "Symbols"))
    begun = clock()
    run(["git", "worktree", "add", "--quiet", "--detach", tree, commit], check=True)
    run(["xcodegen", "generate", "--quiet"], cwd=os.path.join(tree, "App"), check=True)
    done = run([*ARCHIVE, *OWN_BUILD, "-archivePath", archive, *PLACEHOLDERS], cwd=os.path.join(tree, "App"), stdout=subprocess.PIPE,
               stderr=subprocess.STDOUT, text=True, errors="replace", check=False)
    lines = done.stdout.splitlines()
    print("\n".join([line for line in lines if "error:" in line or "** ARCHIVE" in line][:40]))
    print(f"ARCHIVE_SECONDS {clock() - begun:.0f}", flush=True)
    if done.returncode:
        print("\n".join(lines[-30:]))
        raise Refused(f"xcodebuild archive ended with {done.returncode}")
    symbols_of(archive, symbols, run)
    if tell:
        facts(archive, run)
    name = pack(archive, out, commit, symbols)
    print(f"ARCHIVE_READY after {(clock() - begun) / 60:.1f} min", flush=True)
    return name


def unpack(source: str, target: str, name: str | None, commit: str) -> dict[str, dict]:
    if os.path.exists(target) and os.listdir(target):
        raise Refused(f"{target} is not empty")
    got = sha256(os.path.join(source, LIST))
    if name is not None and got != name.lower():
        raise Refused(f"{LIST} has SHA-256 {got}, not {name}")
    with open(os.path.join(source, LIST), encoding="utf-8") as f:
        told = json.load(f)
    if told["commit"] != commit:
        raise Refused(f"the app was built from {told['commit']}, not from {commit}")
    files = told["files"]
    try:
        seen = set()
        with tarfile.open(os.path.join(source, TAR), "r:") as tar:
            for member in tar:
                path = member.name
                clean = path == os.path.normpath(path) and not path.startswith(("/", "..")) and "\\" not in path
                if not member.isreg() or not clean:
                    raise Refused(f"{path!r} is no plain file inside the app")
                if path in seen or path not in files:
                    raise Refused(f"{path!r} is {'there twice' if path in seen else 'not in the list'}")
                seen.add(path)
                entry, to = files[path], os.path.join(target, path)
                os.makedirs(os.path.dirname(to), exist_ok=True)
                with tar.extractfile(member) as read, open(to, "xb") as write:
                    shutil.copyfileobj(read, write, BLOCK)
                os.chmod(to, 0o755 if entry["mode"] == 0o755 else 0o644)
                if os.path.getsize(to) != entry["size"] or sha256(to) != entry["sha256"] or member.mode != entry["mode"]:
                    raise Refused(f"{path!r} is not the file in the list")
        if missing := sorted(set(files) - seen):
            raise Refused(f"{len(missing)} files are missing, first {missing[0]!r}")
    except (Refused, OSError, tarfile.TarError) as error:
        shutil.rmtree(target, ignore_errors=True)
        raise Refused(str(error)) from error
    print(f"HANDOVER {len(files)} files as the Mac wrote them")
    return files


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    commands = parser.add_subparsers(dest="command", required=True)
    one = commands.add_parser("build")
    one.add_argument("out")
    one.add_argument("--commit", required=True)
    one.add_argument("--facts", action="store_true")
    two = commands.add_parser("unpack")
    two.add_argument("out")
    two.add_argument("target")
    two.add_argument("--sha256")
    two.add_argument("--commit", required=True)
    args = parser.parse_args(argv)
    try:
        if args.command == "build":
            build(args.out, args.commit, args.facts)
        else:
            unpack(args.out, args.target, args.sha256, args.commit)
    except (Refused, OSError, tarfile.TarError, ValueError, KeyError, subprocess.SubprocessError) as error:
        print(f"::error title=Unsigned archive::{error}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
