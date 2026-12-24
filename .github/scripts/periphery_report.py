"""Job summary of the Periphery report (code-checks.yml, unused code), and its check for new unused code.

Usage: python3 .github/scripts/periphery_report.py --status N findings.json \\
           [--baseline .github/periphery-baseline.json] [--write-baseline FILE] >> "$GITHUB_STEP_SUMMARY"

The job fails when Periphery (pinned, .github/lint-tools.json) itself did not scan: an exit status other
than 0, or a JSON report that cannot be read. With `--baseline` it also fails on new unused code (A179, Fuchs
23.12.2026: „Passt“): a finding "unused" beyond those counted in the baseline by file and declaration, without line
numbers, so moving code changes nothing. Each is an annotation and a `PERIPHERY_NEW` line: remove the code, or add
it to the baseline when Periphery cannot see its use. The other kinds of finding (only assigned, needlessly public)
are reported and never fail, and neither do parameters, imports, the tests' own code and what is marked as made for
the tests or used as a binding (`fails`): in the first run all five new findings were of these kinds, and none was
dead code. Baseline entries that are gone are named, so the list shrinks (`PERIPHERY_GONE`).

The summary counts the findings by kind of finding ("unused", "assignOnlyProperty", ...), by
declaration kind and by folder, and lists the first ones with their place. Every finding also goes into
the log as a `PERIPHERY_FINDING place | declaration | finding` line: the artifact cannot be downloaded
through the API, the log can, and each finding is checked by hand.
"""
from __future__ import annotations

import argparse
import collections
import json
import re
import sys

from swiftlint_report import folder


def place(finding: dict) -> str:
    """"path:line" of a finding (Periphery's location is "path:line:column")."""
    location = str(finding.get("location", "?"))
    parts = location.rsplit(":", 2)
    return f"{parts[0]}:{parts[1]}" if len(parts) == 3 else location


def declaration(finding: dict) -> str:
    return f"{finding.get('kind', '?')} {finding.get('name', '?')}"


# An unused parameter is mostly one that a signature asks for (`@objc`, a delegate), an unused import costs nothing.
HARMLESS_KINDS = ("var.parameter", "module")
TEST_FOLDERS = ("App/AlbumistTests/", "App/AlbumistUITests/")
FOR_TESTS = re.compile(r"\b(for|only in) (the )?(\w+ )?test(s|ing)\b", re.IGNORECASE)


def source(finding: dict) -> tuple[list[str], int]:
    """The lines of the finding's file and the index of its own; no lines when the place is not there."""
    path, _, line = place(finding).rpartition(":")
    try:
        with open(path, encoding="utf-8") as f:
            lines = f.read().split("\n")
        return (lines, int(line) - 1) if 0 < int(line) <= len(lines) else ([], 0)
    except (OSError, ValueError):
        return [], 0


def bound(finding: dict) -> bool:
    """Whether a value is used as a binding, which Periphery does not count: `@State private var sheet` and `$sheet`."""
    if finding.get("kind") != "var.instance":
        return False
    binding = re.compile(r"\$" + re.escape(str(finding.get("name"))) + r"\b")
    return any(binding.search(line.partition("//")[0]) for line in source(finding)[0])


def for_tests(finding: dict) -> bool:
    """Whether the code says it is there for the tests: "…ForTesting" in its name, or "for the tests" in the comment at its
    line or right above it. Periphery sees only the app's scheme, not the core tests on Linux."""
    if "ForTest" in str(finding.get("name", "")):
        return True
    lines, at = source(finding)
    if not lines:
        return False
    comment = [lines[at].partition("//")[2]]
    while at > 0 and lines[at - 1].strip().startswith(("//", "@")):
        at -= 1
        comment.insert(0, lines[at].strip().lstrip("/ "))
    return bool(FOR_TESTS.search(" ".join(comment)))


def fails(finding: dict) -> bool:
    """Whether a finding is dead code of the app or its core, so a new one makes the check red."""
    return ("unused" in (finding.get("hints") or []) and finding.get("kind") not in HARMLESS_KINDS
            and not place(finding).startswith(TEST_FOLDERS) and not for_tests(finding) and not bound(finding))


def unused(findings: list[dict]) -> dict[str, dict[str, int]]:
    """The findings that would fail, counted by file and declaration: what the baseline holds."""
    counts: dict[str, dict[str, int]] = {}
    for f in sorted(findings, key=lambda f: (place(f).rsplit(":", 1)[0], declaration(f))):
        if fails(f):
            of_file = counts.setdefault(place(f).rsplit(":", 1)[0], {})
            of_file[declaration(f)] = of_file.get(declaration(f), 0) + 1
    return counts


def compared(findings: list[dict], known: dict[str, dict[str, int]]) -> tuple[list[dict], list[str]]:
    """The findings that fail beyond the baseline (the last ones of a declaration counted there), and the entries of the
    baseline that Periphery no longer finds."""
    left = {(path, name): count for path, names in known.items() for name, count in names.items()}
    new = []
    for f in sorted(findings, key=place):
        if not fails(f):
            continue
        key = (place(f).rsplit(":", 1)[0], declaration(f))
        if left.get(key, 0) > 0:
            left[key] -= 1
        else:
            new.append(f)
    return new, [f"{path} | {name}" for (path, name), count in sorted(left.items()) if count > 0]


def summary(findings: list[dict], listed: int = 40, new: list[dict] | None = None, gone: list[str] | None = None) -> str:
    lines = ["## Periphery: unused code", ""]
    if new is not None:
        lines += [f"**{len(new)} new** unused beyond .github/periphery-baseline.json" + (":" if new else "."), ""]
        lines += [f"- {place(f)} | {declaration(f)}" for f in new[:listed]] + ([""] if new else [])
    if gone:
        lines += [f"{len(gone)} entries of the baseline are gone (take them out): " + "; ".join(gone[:10]), ""]
    if not findings:
        lines.append("No findings.")
        return "\n".join(lines) + "\n"
    files = {place(f).rsplit(":", 1)[0] for f in findings}
    lines.append(f"{len(findings)} findings in {len(files)} files. Each one is checked by "
                 "hand before code is removed (Periphery cannot see every use, for example from SwiftUI previews or "
                 "a string).")
    hints = collections.Counter("/".join(f.get("hints") or ["?"]) for f in findings)
    kinds = collections.Counter(str(f.get("kind", "?")) for f in findings)
    folders = collections.Counter(folder(place(f).rsplit(":", 1)[0]) for f in findings)
    for title, counter in (("Finding", hints), ("Declaration", kinds), ("Folder", folders)):
        lines += ["", f"| {title} | Count |", "|---|---|"]
        for name, count in sorted(counter.items(), key=lambda item: (-item[1], item[0])):
            lines.append(f"| {name} | {count} |")
    lines += ["", "| Place | Declaration | Finding |", "|---|---|---|"]
    for f in sorted(findings, key=place)[:listed]:
        lines.append(f"| {place(f)} | {f.get('kind', '?')} {f.get('name', '?')} | {'/'.join(f.get('hints') or ['?'])} |")
    if len(findings) > listed:
        lines.append(f"| {len(findings) - listed} more (PERIPHERY_FINDING lines in the log, artifact \"periphery\") | | |")
    return "\n".join(lines) + "\n"


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--status", type=int, required=True, help="Periphery's exit status")
    parser.add_argument("--baseline", help="the known unused code (.github/periphery-baseline.json); more of it fails")
    parser.add_argument("--write-baseline", help="writes the unused code of this report as a new baseline")
    parser.add_argument("report", help="Periphery's JSON report")
    args = parser.parse_args(argv)
    if args.status != 0:
        print(f"::error title=Periphery::Periphery stopped with exit status {args.status}, so it did not scan "
              "(see its output above)", file=sys.stderr)
        return 1
    try:
        with open(args.report, encoding="utf-8") as f:
            findings = json.load(f)
        if not isinstance(findings, list):
            raise ValueError("not a list")
    except (OSError, ValueError) as error:
        print(f"::error title=Periphery::its report {args.report} cannot be read: {error}", file=sys.stderr)
        return 1
    known = None
    if args.baseline:
        try:
            with open(args.baseline, encoding="utf-8") as f:
                known = json.load(f)["unused"]
            if not all(isinstance(n, int) and n > 0 for names in known.values() for n in names.values()):
                raise ValueError("a count is no positive number")
        except (OSError, ValueError, KeyError, TypeError, AttributeError) as error:
            print(f"::error title=Periphery::the baseline {args.baseline} cannot be read: {error!r}", file=sys.stderr)
            return 1
    if args.write_baseline:
        with open(args.write_baseline, "w", encoding="utf-8") as f:
            json.dump({"unused": unused(findings)}, f, indent=2, ensure_ascii=False)
            f.write("\n")
    print(f"PERIPHERY findings={len(findings)}", file=sys.stderr)
    for f in sorted(findings, key=place):
        print(f"PERIPHERY_FINDING {place(f)} | {f.get('kind', '?')} {f.get('name', '?')} | "
              f"{'/'.join(f.get('hints') or ['?'])}", file=sys.stderr)
    new, gone = compared(findings, known) if known is not None else (None, None)
    for f in new or []:
        path, line = place(f).rsplit(":", 1)
        print(f"PERIPHERY_NEW {place(f)} | {declaration(f)}", file=sys.stderr)
        print(f"::error file={path},line={line},title=New unused code::{declaration(f)} is used nowhere: remove it, or add it to "
              ".github/periphery-baseline.json when Periphery cannot see its use", file=sys.stderr)
    for entry in gone or []:
        print(f"PERIPHERY_GONE {entry}", file=sys.stderr)
    sys.stdout.write(summary(findings, new=new, gone=gone))
    return 1 if new else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
