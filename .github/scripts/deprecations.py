"""A81: the app build's warnings about deprecated APIs, counted and compared with the known list (report only).

Usage: python3 .github/scripts/deprecations.py build-log.txt [--known .github/deprecations.json]
           [--summary "$GITHUB_STEP_SUMMARY"] [--root DIR]
       python3 .github/scripts/deprecations.py build-log.txt --list   (the known list for this log, to fill in)

CLAUDE.md, Immer 11 (Fuchs 30.11.2026, E30-12): Albumist builds on the newest stable technology; what Apple marks as
deprecated is replaced as soon as a stable successor exists. This watcher reads the log of a build of the app
(ui.yml, "UI build": the app, its packages and the UI tests, compiled from scratch in every UI run) and finds every
compiler warning that names something deprecated. It compares them with `.github/deprecations.json`, where every
deprecated API the app still uses stands with its file, the warning, how often it is used there and why it stays.
The comparison leaves out the line number, so moving code changes nothing; one more use of the same API in the same
file is new.

Report only (Aktualität 4.12.2026): the watcher never fails a job (exit 0, the workflow step has continue-on-error).
Each new warning is an annotation on the run and a `DEPRECATED_NEW` line in the log, each known one a
`DEPRECATED_KNOWN` line (the log can be read through the API, the artifact cannot), and the job summary counts them.
Making it a gate needs a second check first (CLAUDE.md, "Prüfen nach Risiko").
"""
from __future__ import annotations

import argparse
import collections
import json
import os
import re
import sys

KNOWN = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "deprecations.json")

# Colours and links of the compiler's own output (CSI and OSC 8), and the time GitHub puts in front of each line of
# a job's log (a log saved from the API reads the same as build-log.txt).
ANSI = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]|\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)")
STAMP = re.compile(r"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?Z ")
# "/path/File.swift:12:5: warning: 'x' was deprecated in iOS 26.0: Use y" (Swift and clang alike), also a file
# without a line ("/path/Albumist.xcodeproj: warning: ...", a build setting) or no place at all ("warning: ...",
# "ld: warning: ..."). The snippet the Swift compiler prints under a warning ("|   `- warning: ...") starts with "|"
# and is not counted a second time.
WARNING = re.compile(r"^(?:(?P<path>[^\s:|][^:]*?)(?::(?P<line>\d+))?(?::\d+)?: )?warning: (?P<message>.+)$")
# The group or flag a compiler names after the text ("[#DeprecatedDeclaration]", "[-Wdeprecated-declarations]"): left
# out of the comparison, so that a new Xcode that names it differently does not make every known warning new.
GROUP = re.compile(r"\s*\[(?:#[A-Za-z]+|-W[\w-]+)\]$")
DEPRECATED = re.compile(r"\bdeprecated\b", re.I)

Warning = collections.namedtuple("Warning", "file line message")


def clean(line: str) -> str:
    return STAMP.sub("", ANSI.sub("", line.rstrip("\r\n"))).strip()


def short_path(path: str, root: str) -> str:
    """The path inside the repository; Apple's own headers (inside Xcode) and a file the build wrote itself
    (DerivedData, macro expansions) by their name."""
    root = os.path.normpath(root) + "/"
    if path.startswith("/"):
        path = os.path.normpath(path)
    if path.startswith(root):
        return path[len(root):]
    if path.startswith("/") and ".app/Contents/Developer/" in path:
        return "(Xcode)/" + os.path.basename(path)
    if path.startswith("/") or "@__swiftmacro" in path:
        return "(build)/" + os.path.basename(path)
    return path


def warnings(text: str, root: str) -> list[Warning]:
    """Every warning of the log that names something deprecated, once per place (the build may print one twice)."""
    found: dict[tuple, Warning] = {}
    for raw in text.splitlines():
        match = WARNING.match(clean(raw))
        if not match:
            continue
        message = GROUP.sub("", match["message"]).strip()
        path = match["path"] or ""
        item = Warning(short_path(path, root) if path else "", int(match["line"] or 0), message)
        if DEPRECATED.search(item.message):
            found.setdefault(item, item)
    return sorted(found.values())


def load_known(path: str) -> list[dict]:
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    entries = data.get("known")
    if not isinstance(entries, list):
        raise ValueError(f"{path}: \"known\" must be a list")
    for entry in entries:
        if not isinstance(entry, dict) or set(entry) != {"file", "warning", "count", "why"}:
            raise ValueError(f"{path}: every entry has exactly file, warning, count and why: {entry!r}")
        if not isinstance(entry["count"], int) or entry["count"] < 1 or not str(entry["why"]).strip():
            raise ValueError(f"{path}: count is 1 or more and why says why it stays: {entry!r}")
    return entries


def compare(found: list[Warning], known: list[dict]) -> tuple[list[Warning], list[Warning], list[tuple[dict, int]]]:
    """(known warnings, new warnings, known entries the log shows fewer times than listed)."""
    allowed = collections.Counter()
    for entry in known:
        allowed[(entry["file"], entry["warning"])] += entry["count"]
    by_key: dict[tuple, list[Warning]] = collections.defaultdict(list)
    for item in found:
        by_key[(item.file, item.message)].append(item)
    old, new = [], []
    for key, items in by_key.items():
        if len(items) <= allowed[key]:
            old += items
        else:
            # More uses than listed: which one came last cannot be told from the log, so all of them are named.
            new += items
    fewer = [(entry, len(by_key.get((entry["file"], entry["warning"]), [])))
             for entry in known if len(by_key.get((entry["file"], entry["warning"]), [])) < entry["count"]]
    return sorted(old), sorted(new), fewer


def place(item: Warning) -> str:
    if not item.file:
        return "(no place)"
    return f"{item.file}:{item.line}" if item.line else item.file


def escape(text: str, prop: bool = False) -> str:
    """A workflow command's value (and, for a property, also ':' and ',')."""
    text = text.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")
    return text.replace(":", "%3A").replace(",", "%2C") if prop else text


def annotation(item: Warning) -> str:
    where = f"file={escape(item.file, True)}," if item.file else ""
    where += f"line={item.line}," if item.line else ""
    return f"::warning {where}title={escape('Deprecated API (A81, new)', True)}::{escape(item.message)}"


def summary(found: list[Warning], old: list[Warning], new: list[Warning], fewer: list[tuple[dict, int]],
            finished: bool, listed: int = 40) -> str:
    lines = ["## Deprecated APIs (A81, report only)", ""]
    if not finished:
        lines += ["The log shows no finished build, so the count may be short.", ""]
    files = {item.file for item in found}
    lines.append(f"{len(found)} warnings about deprecated APIs in {len(files)} files: {len(old)} known "
                 f"(.github/deprecations.json), {len(new)} new. Nothing fails on them yet.")
    for title, items in (("New", new), ("Known", old)):
        if not items:
            continue
        lines += ["", f"| {title} | Warning |", "|---|---|"]
        for item in items[:listed]:
            lines.append(f"| {place(item)} | {item.message.replace('|', '/')} |")
        if len(items) > listed:
            lines.append(f"| {len(items) - listed} more (DEPRECATED_ lines in the log) | |")
    if fewer:
        lines += ["", "Listed more often than this build shows (fixed? then take it off the list):", ""]
        for entry, seen in fewer:
            lines.append(f"- {entry['file'] or '(no place)'}: {entry['warning']} ({seen} of {entry['count']})")
    return "\n".join(lines) + "\n"


def known_list(found: list[Warning]) -> str:
    """The known list for a log: one entry per file and warning, `why` left for a person to fill in."""
    counts = collections.Counter((item.file, item.message) for item in found)
    entries = [{"file": f, "warning": w, "count": n, "why": ""} for (f, w), n in sorted(counts.items())]
    return json.dumps({"known": entries}, ensure_ascii=False, indent=2) + "\n"


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("logs", nargs="+", help="build logs (xcodebuild output)")
    parser.add_argument("--known", default=KNOWN, help="the known list (default .github/deprecations.json)")
    parser.add_argument("--summary", help="append the Markdown summary to this file ($GITHUB_STEP_SUMMARY)")
    parser.add_argument("--root", default=os.environ.get("GITHUB_WORKSPACE", os.getcwd()),
                        help="the repository's folder in the build's paths")
    parser.add_argument("--list", action="store_true", help="print the known list for these logs and stop")
    args = parser.parse_args(argv)
    texts = []
    for path in args.logs:
        try:
            with open(path, encoding="utf-8", errors="replace") as f:
                texts.append(f.read())
        except OSError as error:
            print(f"::notice title=Deprecated APIs (A81)::{escape(f'no build log {path}: {error}')}")
    text = "\n".join(texts)
    found = warnings(text, args.root)
    if args.list:
        sys.stdout.write(known_list(found))
        return 0
    try:
        known = load_known(args.known)
    except (OSError, ValueError) as error:
        print(f"::warning title=Deprecated APIs (A81)::{escape(f'known list unreadable, all count as new: {error}')}")
        known = []
    old, new, fewer = compare(found, known)
    for item in old:
        print(f"DEPRECATED_KNOWN {place(item)} | {item.message}")
    for item in new:
        print(f"DEPRECATED_NEW {place(item)} | {item.message}")
        print(annotation(item))
    finished = "BUILD SUCCEEDED" in text
    print(f"DEPRECATED_COUNT {len(found)} known {len(old)} new {len(new)}")
    if args.summary:
        with open(args.summary, "a", encoding="utf-8") as f:
            f.write(summary(found, old, new, fewer, finished))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
