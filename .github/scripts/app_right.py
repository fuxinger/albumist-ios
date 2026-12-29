#!/usr/bin/env python3
"""The app's own right, on the Mac: into the archive, and switched on at Apple (E30-176, finding Z670; Fuchs 28.12.2026: "Ja, einbauen").

iOS 27 lets an app in the background use the Neural Engine only with the right in linux_upload.py, SWITCHED_ON (Apple's release notes,
174796039 and 179282606). The app asks for it in App/Signing/Albumist.entitlements.

  told FILE                  testflight.yml, job release: what Xcode's export wrote into FILE, as below
  embed ARCHIVE RIGHTS [WIDGET]  testflight.yml, job release. The archive is built without a signature, and the rights stand nowhere else: Xcode's
                             export gives the app only what it finds in its signature. So the app in the archive is signed for nobody
                             ("-") with the rights of that file; the export replaces the signature. Without the file nothing is touched.
                             A right that Fuchs did not allow is red: the export would switch it on at Apple. So is any program beside the
                             app, also an empty one: the export would make an identifier and a profile for it by itself, and a build for
                             testers, which only this way makes, must not hold the widget of Fuchs' builds (E30-181). WIDGET is the rights
                             file of the one extension that may go this way (E30-178): it comes into main only after everything it needs
                             is there at Apple, so the export has nothing left to make. Then both are signed, the extension first
  no-extension PROJECT WHY   testflight.yml, job release-linux, before it hands a build over to a Mac: red when App/project.yml has an extension
                             that `embed` would refuse after the whole archive. WHY: what went wrong on Linux
  archive FOLDER             linux-upload.yml, job capability: a small app of its own with the identifier of Albumist and that right,
                             archived as the real one. No key is there yet
  export FOLDER              Xcode's App Store export of it, which switches the right on for the identifier. App Store Connect's own interface
                             cannot do that (its list CapabilityType, version 4.6.1, does not know it). Nothing is uploaded; the exported app
                             is opened and must carry the right, in its signature and in Xcode's profile

What Apple's tools say may name the team and its owner: only `told` prints it.
Environment (archive, export): TEAM_ID; (export) KEY_PATH, KEY_ID, ISSUER_ID.
"""
from __future__ import annotations

import argparse
import glob
import json
import os
import plistlib
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from archive_check import find_app  # noqa: E402
from linux_upload import BUNDLE, EXTENSION, SWITCHED_ON, WIDGET, allowed  # noqa: E402
from unsigned_archive import ARCHIVE  # noqa: E402

WIDGET_RIGHTS = os.path.join("Signing", "AlbumistWidget.entitlements")  # beside App/project.yml
SOURCE = "import SwiftUI\n\n@main struct SmallApp: App {\n    var body: some Scene { WindowGroup { Text(verbatim: \"\") } }\n}\n"
MINUTES = 10


class Wrong(Exception):
    """Not as it must be."""


def nameless(line: str) -> str:
    """The team's id goes, of what stands in quotes only our own stays, and what follows "Apple Distribution:" goes to the line's end."""
    if team := os.environ.get("TEAM_ID"):
        line = line.replace(team, "<team>")
    line = re.sub(r"[\w.+-]+@[\w.-]+", "<mail>", line)
    for quoted in (r"[\"“]([^\"”]*)[\"”]", r"(?<!\w)['‘](.*?)['’](?!\w)"):  # the second one not at the apostrophe of "doesn't"
        line = re.sub(quoted, lambda m: m[0] if BUNDLE in m[1] or m[1].startswith("com.apple.") else '"<name>"', line)
    return re.sub(r"\b(Distribution|Development|Developer): .*", r"\1: <name>", line).strip()[:500]


def told(text: str, wanted: str = r"error:|\*\* ", last: int = 0) -> list[str]:
    """The lines about errors and the end, without names; where there is none, the `last` ones."""
    lines = [line for line in text.splitlines() if line.strip()]
    chosen = [line for line in lines if re.search(wanted, line)] or lines[len(lines) - min(last, len(lines)):]
    return list(dict.fromkeys(map(nameless, chosen)))[:80]


def tool(*command: str, folder: str | None = None, minutes: float = 5) -> bytes:
    done = subprocess.run(command, cwd=folder, capture_output=True, check=False, timeout=minutes * 60)
    if done.returncode:
        # Only Xcode writes "error:" before its reasons. What `security` read is the profile itself, with names: never shown.
        said = done.stderr if command[0] == "security" else done.stdout + b"\n" + done.stderr
        for line in told(said.decode("utf-8", "replace"), last=0 if command[0] == "xcodebuild" else 10):
            print(line)
        raise Wrong(f"{command[0]} {next((a for a in command[1:] if a in ('archive', '-exportArchive')), '')} ended with {done.returncode}".replace("  ", " "))
    return done.stdout


def rights_in(app: str) -> dict:
    """The rights in an app's signature."""
    found = tool("codesign", "--display", "--entitlements", "-", "--xml", app)
    return plistlib.loads(found) if found.strip() else {}


def second_programs(app: str) -> list[str]:
    """What needs an identifier of its own at Apple: extensions, app clips, apps for the watch, whatever they hold."""
    return sorted(os.path.relpath(os.path.join(at, name), app) for at, folders, _ in os.walk(app) for name in folders
                  if name.lower().endswith((".appex", ".app")))


def extensions(project_text: str) -> list[str]:
    """The targets of App/project.yml that are neither the app nor its tests: programs of their own inside the app."""
    return [name for name, kind in re.findall(r"^  (\w+):\n    type: (\S+)$", project_text, re.M)
            if kind != "application" and not kind.startswith("bundle.")]


def no_extension(path: str, why: str) -> None:
    with open(path, encoding="utf-8") as f:
        found = extensions(f.read())
    if os.path.exists(os.path.join(os.path.dirname(path), WIDGET_RIGHTS)):
        found = [name for name in found if f"PlugIns/{name}.appex" != EXTENSION]
    if found:
        raise Wrong(f"Linux did not upload this build ({why}), and no Mac may: the app holds the extension {found[0]}. Fix the cause; "
                    "\"Re-run failed jobs\" is allowed (docs/TESTFLIGHT.md, \"Eine Erweiterung in der App\")")


def asked(bundle: str, path: str) -> dict:
    with open(path, "rb") as f:
        wanted = plistlib.load(f)
    if odd := [key for key, value in wanted.items() if not allowed(bundle, key, value)]:
        raise Wrong(f"{'the app' if bundle == BUNDLE else 'the widget'} asks for {odd[0]}, which nobody allowed to switch on at Apple "
                    "(linux_upload.py, MAY_ASK)")
    return wanted


def embed(archive: str, rights: str, widget: str | None = None) -> None:
    app = find_app(archive)
    inside, may = second_programs(app), bool(widget) and os.path.exists(widget)
    if odd := [name for name in inside if not may or name != EXTENSION]:
        raise Wrong(f"{odd[0]} is in the app: an app with an extension goes up from Linux only (linux_upload.py), and never to testers")
    if may and not inside:
        raise Wrong(f"{EXTENSION} is not in the app, but its rights are in {widget}")
    programs = [(WIDGET, os.path.join(app, EXTENSION), widget)] if inside else []
    if os.path.exists(rights):
        programs.append((BUNDLE, app, rights))
    elif inside:
        raise Wrong("the widget has rights of its own and the app none: it would stay empty")
    else:
        print("The app asks for no right of its own: the archive stays as it is")
        return
    # Everything is read before the first signature. The extension first: the app's signature seals it.
    for wanted, program, path in [(asked(bundle, path), program, path) for bundle, program, path in programs]:
        tool("codesign", "--force", "--sign", "-", "--entitlements", path, program)
        if (found := rights_in(program)) != wanted:
            raise Wrong(f"the archive names {sorted(found)}, {'the app' if program == app else 'the widget'} asks for {sorted(wanted)}")
        print(f"The archive names the {'app' if program == app else 'widget'}'s right: {', '.join(sorted(wanted))}")


def project() -> dict:
    """Its names are Albumist's, so that the archive command of unsigned_archive.py fits word for word."""
    base = {"PRODUCT_BUNDLE_IDENTIFIER": BUNDLE, "SWIFT_VERSION": "6.0", "TARGETED_DEVICE_FAMILY": "1", "GENERATE_INFOPLIST_FILE": True,
            "INFOPLIST_KEY_UILaunchScreen_Generation": True, "ASSETCATALOG_COMPILER_APPICON_NAME": "", "MARKETING_VERSION": "0.1.0",
            "CURRENT_PROJECT_VERSION": "1", "CODE_SIGN_ENTITLEMENTS": "Small.entitlements"}
    return {"name": "Albumist", "options": {"deploymentTarget": {"iOS": "26.0"}},
            "targets": {"Albumist": {"type": "application", "platform": "iOS", "sources": [{"path": "Small.swift"}], "settings": {"base": base}}},
            "schemes": {"Albumist": {"build": {"targets": {"Albumist": "all"}}}}}


def archive_small(folder: str) -> None:
    os.makedirs(folder)
    with open(os.path.join(folder, "Small.swift"), "w", encoding="utf-8") as f:
        f.write(SOURCE)
    rights = os.path.join(folder, "Small.entitlements")
    with open(rights, "wb") as f:
        plistlib.dump(SWITCHED_ON, f)
    with open(os.path.join(folder, "project.yml"), "w", encoding="utf-8") as f:
        json.dump(project(), f, indent=2)  # JSON is YAML
    tool("xcodegen", "generate", "--quiet", folder=folder)
    path = os.path.join(folder, "Small.xcarchive")
    tool(*ARCHIVE, "-archivePath", path, f"DEVELOPMENT_TEAM={os.environ['TEAM_ID']}", folder=folder, minutes=MINUTES)
    embed(path, rights)


def options() -> dict:
    """As testflight.yml's export, except that the app stays here."""
    return {"method": "app-store-connect", "destination": "export", "signingStyle": "automatic", "teamID": os.environ["TEAM_ID"]}


def export_small(folder: str) -> None:
    wish, out = os.path.join(folder, "ExportOptions.plist"), os.path.join(folder, "export")
    with open(wish, "wb") as f:
        plistlib.dump(options(), f)
    tool("xcodebuild", "-exportArchive", "-archivePath", os.path.join(folder, "Small.xcarchive"), "-exportOptionsPlist", wish,
         "-exportPath", out, "-allowProvisioningUpdates", "-authenticationKeyPath", os.environ["KEY_PATH"],
         "-authenticationKeyID", os.environ["KEY_ID"], "-authenticationKeyIssuerID", os.environ["ISSUER_ID"], minutes=MINUTES)
    files = glob.glob(os.path.join(out, "*.ipa"))
    if len(files) != 1:
        raise Wrong(f"Xcode exported {len(files)} apps")
    tool("ditto", "-x", "-k", files[0], os.path.join(folder, "open"))
    apps = glob.glob(os.path.join(folder, "open", "Payload", "*.app"))
    if len(apps) != 1:
        raise Wrong(f"{len(apps)} apps in what Xcode exported")
    profile = plistlib.loads(tool("security", "cms", "-D", "-i", os.path.join(apps[0], "embedded.mobileprovision")))
    for name, rights in (("signature", rights_in(apps[0])), ("profile", profile["Entitlements"])):
        if not str(rights.get("application-identifier")).endswith("." + BUNDLE):
            raise Wrong(f"the {name} is not for {BUNDLE}")
        if lost := [key for key, value in SWITCHED_ON.items() if rights.get(key) is not value]:
            raise Wrong(f"the {name} of Xcode's export does not give {lost[0]}: it is not switched on")
    print(f"RIGHT switched on for {BUNDLE}: Xcode's App Store export carries {', '.join(SWITCHED_ON)}, in its signature and in its profile")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    commands = parser.add_subparsers(dest="command", required=True)
    one = commands.add_parser("embed")
    one.add_argument("archive")
    one.add_argument("rights")
    one.add_argument("widget", nargs="?")
    two = commands.add_parser("no-extension")
    two.add_argument("project")
    two.add_argument("why")
    commands.add_parser("told").add_argument("file")
    for name in ("archive", "export"):
        commands.add_parser(name).add_argument("folder")
    args = parser.parse_args(argv)
    try:
        if args.command == "told":
            with open(args.file, encoding="utf-8", errors="replace") as f:
                print("\n".join(told(f.read(), r"error:|Upload|EXPORT|\*\* ")))
        elif args.command == "embed":
            embed(args.archive, args.rights, args.widget)
        elif args.command == "no-extension":
            no_extension(args.project, args.why)
        else:
            {"archive": archive_small, "export": export_small}[args.command](os.path.abspath(args.folder))
    except (Wrong, subprocess.TimeoutExpired) as problem:
        # A command that took too long names itself with every argument, the team's id among them.
        print(f"::error title=Right of the app::{problem if isinstance(problem, Wrong) else problem.cmd[0] + ' took too long'}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
