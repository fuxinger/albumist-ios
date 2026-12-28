#!/usr/bin/env python3
"""Which UI tests that run only at night may a change of the app touch? A hint, never a red (BEFUNDE Z592).

With the small gate (A184, E30-123) a pull request runs the UI groups flow-full and undo; the others (flow-other, device,
contrast, large-library) run once a night on main. The nights from 24.12.2026 on were red because the start page, the globe, the
passport and the result page had changed and nobody saw at the pull request that tests of the night knew the old screens. This
script says it there: the identifiers beside the app's changed lines (`.accessibilityIdentifier("world.trip")`, up to AROUND
lines away) that the code of a night group uses too, its helpers included, and no group that a pull request runs: those would
show a broken step there. Without the last part every larger change named all four groups (measured on #214, #235, #243 and #247).

  python3 .github/scripts/night_hint.py --base auto|<sha> [--head <sha>]
      --base auto (ci.yml): as in time_limit_rule.py, a pull request against the branch it goes into, a push against the commit
      before it. Prints NIGHT_HINT lines, one notice on the pull request's checks and a paragraph in the job's summary; exit 0
      always. No hint while the full gate holds: then a pull request runs these groups itself (but large-library).

What it cannot see: a change without an identifier near it (a rule in Sources that shows another trip on the start page), a test
that reads only words, and a night test that uses a button in another way than the pull request's tests. So "no group" is no
promise, and a named group is a question, not a finding.
"""
from __future__ import annotations

import argparse
import os
import re
import sys

from time_limit_rule import auto_base, git, have
from ui_groups import Groups, GitTree, closure

APP_DIR = "App/Albumist/"
# "world.trip", "startPage.all.\(area)" (its fixed beginning, "startPage.all."): lower case first, parts with dots between them.
IDENTIFIER = re.compile(r'"([a-z][A-Za-z0-9]*\.[A-Za-z0-9.]*)(?="|\\\()')
# Names of the same shape that are no identifiers of a screen.
NOT_A_SCREEN = re.compile(r"^(com|app|www|swift|apple)\.|\.(jpg|png|json|mov|heic|swift|sqlite|m4a)$")
# A line that names one of Apple's symbols ("chevron.right"), which looks like an identifier.
SYMBOL_LINE = re.compile(r"\bsystem(?:Image|Name)\b|\bImage\(")
AROUND = 12  # lines of a screen's code around a changed one: an element's identifier stands under its content
SHOWN = 8  # identifiers named per group; the rest is counted


def identifiers(source: str | None) -> set[str]:
    return {name for name in IDENTIFIER.findall(source or "") if not NOT_A_SCREEN.search(name)}


def same(app: str, test: str) -> bool:
    """The test asks for this identifier, or for all that begin like it ("suggestion.card."). Not for a whole screen ("startPage."):
    only the lists of what a page shows, written to the log, ask like that."""
    def begins(whole: str, start: str) -> bool:
        return start.endswith(".") and start.count(".") > 1 and whole.startswith(start)

    return app == test or begins(app, test) or begins(test, app)


def night_only(groups: Groups) -> list[str]:
    return [name for name in groups.night_names() if not groups.on_pull_requests(name)] if groups.small else []


def changed_identifiers(diff: str) -> set[str]:
    """The identifiers in the hunks of a diff of the app, on changed lines and beside them, before and after: one that is gone is the
    one a test still waits for."""
    lines = [line[1:] for line in diff.splitlines() if line[:1] in "+- " and not line.startswith(("+++", "---"))]
    return {name for line in lines if not SYMBOL_LINE.search(line) for name in identifiers(line)}


def files_of(groups: Groups, name: str) -> list[str]:
    """The Swift files whose steps the group runs: every file of its test classes ("WorldMapUITests+Globe.swift") and the helpers
    they use. Not the files of other test classes: `closure` reaches them through a function name they share ("tap", "shot"), which is
    right for a fingerprint (rather a run too many) and wrong here, where flow-full would seem to know the map's buttons."""
    classes = {test.split("/")[0] for test in groups.tests}
    own = {test.split("/")[0] for test in groups.selected_tests(name)}

    def owner(path: str) -> str:
        return re.split(r"[+.]", os.path.basename(path))[0]

    reached = closure(groups.own_files(name), groups.graph) | {path for path in groups.files if owner(path) in own}
    return sorted(path for path in reached if owner(path) in own or owner(path) not in classes)


def touched(tree, names: set[str]) -> dict[str, dict[str, list[str]]]:
    """{night group: {identifier: [its test files that use it]}} for the identifiers no group of a pull request uses."""
    if not names:
        return {}
    groups = Groups(tree)
    nights = night_only(groups)
    known = {path: identifiers(file.source) for path, file in groups.files.items()}

    files = {group: files_of(groups, group) for group in groups.names()}

    def users(name: str, group: str) -> list[str]:
        return [os.path.basename(path) for path in files[group] if any(same(name, test) for test in known[path])]

    by_day = [group for group in groups.names() if groups.on_pull_requests(group)]
    names = {name for name in names if not any(users(name, group) for group in by_day)}
    hits = {group: {name: users(name, group) for name in sorted(names)} for group in nights}
    hits = {group: {name: files for name, files in found.items() if files} for group, found in hits.items()}
    return {group: found for group, found in hits.items() if found}


def named(hits: dict[str, list[str]]) -> str:
    shown = list(hits)[:SHOWN]
    return ", ".join(shown) + (f" and {len(hits) - SHOWN} more" if len(hits) > SHOWN else "")


def report(found: dict[str, dict[str, list[str]]], out=print) -> str:
    """The lines of the log and the notice; returns the summary's text ("" without a hint)."""
    if not found:
        out("NIGHT_HINT no UI group that runs only at night uses an identifier of the changed screens")
        return ""
    for group, hits in found.items():
        users = sorted({user for names in hits.values() for user in names})
        out(f"NIGHT_HINT {group}: {named(hits)} (used in {', '.join(users)})")
    groups = " ".join(found)
    out("::notice title=Tests, die nur nachts laufen::This change touches screens that these UI groups open, and a pull request does not "
        f"run them: {groups}. Look at their steps, or run them alone: UI tests (ui.yml) by hand on this branch, groups \"{groups}\".")
    lines = ["### Tests, die nur nachts laufen", "",
             "Diese Änderung berührt Bildschirme, die diese Gruppen öffnen; im Pull Request laufen sie nicht (nur ein Hinweis, Z592):", ""]
    lines += [f"- `{group}`: {named(hits)}" for group, hits in found.items()]
    return "\n".join(lines) + "\n"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--base", required=True, help="auto (from the CI event) or a commit")
    parser.add_argument("--head", default="HEAD")
    args = parser.parse_args(argv)
    try:
        head = git("rev-parse", args.head).strip()
        base = auto_base(head) if args.base == "auto" else args.base
        if not base:
            print(f"NIGHT_HINT no change to look at for event {os.environ.get('GITHUB_EVENT_NAME') or '(none)'}")
            return 0
        if not have(base):
            print(f"NIGHT_HINT commit {base} not found: nothing to say")
            return 0
        diff = git("diff", f"-U{AROUND}", "--no-color", "--no-renames", base, head, "--", APP_DIR + "*.swift")
        text = report(touched(GitTree(head), changed_identifiers(diff)))
    except (ValueError, RuntimeError, OSError) as error:
        # A hint that cannot be given stops nobody; it says so.
        print(f"NIGHT_HINT not worked out: {error}")
        return 0
    if text and os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as summary:
            summary.write(text)
    return 0


if __name__ == "__main__":
    sys.exit(main())
