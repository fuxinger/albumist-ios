#!/usr/bin/env python3
"""Every required-reason API the app's code uses is declared in the privacy manifest.

App Store Connect refuses an upload whose code calls an API from Apple's list of
required-reason APIs without that category in PrivacyInfo.xcprivacy (ITMS-91053, since
1.5.2024). Build 48 added `ProcessInfo.systemUptime` without the category System Boot Time
(senior review 29.11.2026, finding S-01); no check saw it.
Rule: each category whose APIs show in the shipped Swift code (App/Albumist, Sources; not the
tests) is in the manifest with at least one reason, and the manifest names no category the
code no longer uses (a stale reason misleads App Review).
Usage: privacy_manifest_rule.py <repo root>; prints the gaps and exits 1 if there are any.
"""
import pathlib
import plistlib
import re
import sys

MANIFEST = pathlib.Path("App/Albumist/Resources/PrivacyInfo.xcprivacy")
SHIPPED = ("App/Albumist", "Sources")
NOT_SHIPPED = re.compile(r"(^|/)(AlbumistTestSupport|Tests?)(/|$)")

# Apple's list (developer.apple.com, "Describing use of required reason API"), as Swift spells it.
# PHAsset.creationDate is no file timestamp, so only the file APIs count.
CATEGORIES = {
    "NSPrivacyAccessedAPICategoryFileTimestamp": re.compile(
        r"\.(creationDateKey|contentModificationDateKey|contentAccessDateKey|attributeModificationDateKey)\b"
        r"|\[\s*\.(modificationDate|creationDate)\s*\]|FileAttributeKey\.(modificationDate|creationDate)"
        r"|\.fileModificationDate\(|\bf?getattrlist(bulk|at)?\(|\bfstatat\("
        # The C calls take a pointer to their result (`stat(path, &info)`); the app's own
        # SwiftUI helper `stat(…)` in Atlas.swift does not, and must not keep the category alive.
        r"|\b[fl]?stat\([^)]*,\s*&"),
    "NSPrivacyAccessedAPICategorySystemBootTime": re.compile(r"\bsystemUptime\b|\bmach_absolute_time\("),
    "NSPrivacyAccessedAPICategoryDiskSpace": re.compile(
        r"\.volume(Available|Total)Capacity\w*Key\b|\.system(Free)?Size\b|\bf?statv?fs\("),
    "NSPrivacyAccessedAPICategoryActiveKeyboards": re.compile(r"\bactiveInputModes\b"),
    "NSPrivacyAccessedAPICategoryUserDefaults": re.compile(r"\bUserDefaults\b|@AppStorage\("),
}


def code_of(line: str) -> str:
    """The line without string contents and without its line comment (`//`, `///`, `//x`).

    A small tokenizer rather than a pattern (finding S-14): a "//" inside a string such as
    "https://…" or " // " is no comment, and the call after that string still counts.
    """
    out, i, in_string = [], 0, False
    while i < len(line):
        char = line[i]
        if in_string:
            if char == "\\":
                i += 2
                continue
            if char == '"':
                in_string = False
                out.append(char)
        elif char == '"':
            in_string = True
            out.append(char)
        elif line.startswith("//", i):
            break
        else:
            out.append(char)
        i += 1
    return "".join(out)


def used(root: pathlib.Path) -> dict:
    """Category -> first spot (path:line) in the shipped code that uses it."""
    spots = {}
    for top in SHIPPED:
        for path in sorted((root / top).rglob("*.swift")):
            rel = path.relative_to(root).as_posix()
            if NOT_SHIPPED.search(rel):
                continue
            for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
                code = code_of(line)
                for category, pattern in CATEGORIES.items():
                    if category not in spots and pattern.search(code):
                        spots[category] = f"{rel}:{number}"
    return spots


def declared(root: pathlib.Path) -> dict:
    """Category -> reasons in the manifest."""
    with open(root / MANIFEST, "rb") as handle:
        manifest = plistlib.load(handle)
    return {entry.get("NSPrivacyAccessedAPIType"): entry.get("NSPrivacyAccessedAPITypeReasons", [])
            for entry in manifest.get("NSPrivacyAccessedAPITypes", [])}


def gaps(root: pathlib.Path) -> list:
    spots, reasons = used(root), declared(root)
    found = [f"{spot}: uses {category} but {MANIFEST} has no reason for it"
             for category, spot in sorted(spots.items()) if not reasons.get(category)]
    found += [f"{MANIFEST}: declares {category}, which the shipped code no longer uses"
              for category in sorted(reasons) if category in CATEGORIES and category not in spots]
    return found


def main() -> int:
    root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".")
    bad = gaps(root)
    for gap in bad:
        print(f"::error::Privacy manifest: {gap}")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
