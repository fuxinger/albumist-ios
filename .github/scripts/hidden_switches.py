"""Hidden switches only for the owner never reach a build for testers or the App Store (testflight.yml, job
"Upload setup", step "No hidden switch in a build for testers", before any Mac).

The owner's decision E30-42 (4.12.2026): a build only for him with the new trip film behind a hidden switch; testers
never see it. The gates small, fast and owner build only for him (their export keeps the build to internal testers,
testFlightInternalTestingOnly); the gate big builds for testers and the App Store, where a hidden switch would also go
against App Review Guideline 2.3.1 (no hidden or undocumented features). .github/hidden-switches.json lists each such
switch once: its name, decision, date, what it does, how it goes, and its marks: texts in files of the app by which
this check finds it in the code (the file's _comment says how to write an entry).

  python3 .github/scripts/hidden_switches.py check --gate GATE [--commit HEAD | --worktree]
      Reads the list and the files it names from the commit (git ls-tree and cat-file; the job checks out only a part
      of the repository), or with --worktree from the working tree (a look before the commit). Per switch: every mark
      found, it is in the app; none found, it was removed (it passes by itself, and a warning asks to delete its
      entry); some found, its entry no longer fits the code (a mark renamed or moved), so it counts as in the app
      (fails closed) and the error names the marks not found.
      Exit 1 with the gate big, and with any gate that is not one of OWNER_GATES, while a switch is in the app, or when
      the list or a file it names cannot be read or the list is broken; the error says what, why and what to do.
      Exit 0 with the gates small, fast and owner: a notice names each switch the build holds, a warning what the gate
      big would refuse. Writes a table to $GITHUB_STEP_SUMMARY when set.

test_hidden_switches.py also checks the repository as it stands: the list is valid and every mark of it is found, so a
renamed mark or a removed switch turns the unit tests red in the pull request that does it.
"""
from __future__ import annotations

import argparse
import dataclasses
import datetime
import json
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import earlier_attempts  # noqa: E402

LIST = ".github/hidden-switches.json"
# The gates that build only for the owner: the export of each sets testFlightInternalTestingOnly (testflight.yml, step
# "Upload to TestFlight"; test_hidden_switches.py checks that both agree). Every other gate, big and an unknown one,
# counts as a build for testers and the App Store.
OWNER_GATES = ("small", "fast", "owner")
TEXTS = ("name", "decision", "date", "what", "remove")
FIELDS = TEXTS + ("marks",)
DATE = re.compile(r"^\d{4}-\d{2}-\d{2}$")
TITLE = "Hidden switch"
GUIDELINE = "App Review Guideline 2.3.1 allows no hidden features"


@dataclasses.dataclass(frozen=True)
class Switch:
    name: str
    decision: str
    date: str
    what: str
    remove: str
    marks: tuple[tuple[str, str], ...]  # (file, text), in the order of the list

    def files(self) -> list[str]:
        return list(dict.fromkeys(file for file, _ in self.marks))


@dataclasses.dataclass(frozen=True)
class Finding:
    switch: Switch
    found: tuple[tuple[str, str], ...]
    missing: tuple[tuple[str, str], ...]

    @property
    def in_app(self) -> bool:
        """In the app as far as the gate big is concerned: every mark found, or some (fails closed)."""
        return bool(self.found)


def _is_date(text: str) -> bool:
    try:
        return bool(DATE.fullmatch(text)) and datetime.date.fromisoformat(text) is not None
    except ValueError:
        return False


def _is_path(path) -> bool:
    """A file of the repository as git names it: relative, with no empty, "." or ".." part."""
    return (isinstance(path, str) and bool(path) and "\\" not in path and path == path.strip()
            and all(part not in ("", ".", "..") for part in path.split("/")))


def _entry(entry, n: int) -> tuple[Switch | None, list[str]]:
    if not isinstance(entry, dict):
        return None, [f"entry {n} is no object"]
    name = entry.get("name")
    where = f"entry {n}" + (f" „{name}“" if isinstance(name, str) and name.strip() else "")
    problems = [f"{where}: unknown field {key!r}" for key in entry if key not in FIELDS]
    problems += [f"{where}: {key!r} must be a text" for key in TEXTS
                 if not isinstance(entry.get(key), str) or not entry[key].strip()]
    date = entry.get("date")
    if isinstance(date, str) and date.strip() and not _is_date(date):
        problems.append(f"{where}: date {date!r} is no day written YYYY-MM-DD")
    marks, pairs = entry.get("marks"), []
    if not isinstance(marks, dict) or not marks:
        problems.append(f"{where}: 'marks' must name at least one file with the texts that mark the switch in it")
        marks = {}
    for file, texts in marks.items():
        if not _is_path(file):
            problems.append(f"{where}: {file!r} is no file of the repository")
        if not isinstance(texts, list) or not texts or not all(isinstance(t, str) and t.strip() for t in texts):
            problems.append(f"{where}: the marks of {file} must be a list of texts")
        else:
            pairs += [(file, text) for text in texts]
    if problems:
        return None, problems
    return Switch(name.strip(), entry["decision"].strip(), date, entry["what"].strip(), entry["remove"].strip(),
                  tuple(pairs)), []


def load(text: str | None) -> tuple[list[Switch], list[str]]:
    """The switches of the list, and what is wrong with it (any problem makes the list unusable for the gate big)."""
    if text is None:
        return [], [f"{LIST} is missing (with no switch it holds \"switches\": [])"]
    try:
        data = json.loads(text)
    except ValueError as error:
        return [], [f"{LIST} is no JSON ({error})"]
    if not isinstance(data, dict) or not isinstance(data.get("switches"), list):
        return [], [f"{LIST} has no list \"switches\""]
    switches, problems = [], []
    for n, raw in enumerate(data["switches"], 1):
        switch, wrong = _entry(raw, n)
        problems += wrong
        if switch is None:
            continue
        if any(other.name == switch.name for other in switches):
            problems.append(f"entry {n}: the name „{switch.name}“ is listed twice")
        switches.append(switch)
    return switches, problems


def scan(switches: list[Switch], files: dict[str, str | None]) -> list[Finding]:
    """Which marks of each switch the files hold (a file that is not in the commit holds none)."""
    findings = []
    for switch in switches:
        found = tuple((file, text) for file, text in switch.marks if text in (files.get(file) or ""))
        findings.append(Finding(switch, found, tuple(mark for mark in switch.marks if mark not in found)))
    return findings


# ---------------------------------------------------------------------------------------------
# Reading the commit


def git(*args: str, cwd: str | None = None) -> str:
    out = subprocess.run(["git", *args], cwd=cwd, capture_output=True, text=True, encoding="utf-8", errors="replace")
    if out.returncode != 0:
        raise RuntimeError(f"git {' '.join(args)}: {out.stderr.strip()}")
    return out.stdout


def reader(commit: str | None = "HEAD", cwd: str | None = None):
    """read(paths) -> {path: its text in the commit, None when the commit has no such file}. RuntimeError when git
    cannot read them (no such commit, an object it does not have), ValueError for a path that is a folder. With no
    commit, the files of the working tree under cwd (the unit tests; a look before the commit, --worktree)."""
    def worktree(paths: list[str]) -> dict[str, str | None]:
        found = {}
        for path in dict.fromkeys(paths):
            full = os.path.join(cwd or ".", path)
            if os.path.isdir(full):
                raise ValueError(f"{path} is no file")
            if os.path.isfile(full):
                with open(full, encoding="utf-8", errors="replace") as f:
                    found[path] = f.read()
            else:
                found[path] = None
        return found

    def read(paths: list[str]) -> dict[str, str | None]:
        paths = list(dict.fromkeys(paths))
        if not paths:
            return {}
        blobs = {}
        for entry in git("ls-tree", "--full-tree", "-z", commit, "--", *paths, cwd=cwd).split("\0"):
            if not entry:
                continue
            meta, path = entry.split("\t", 1)
            kind, blob = meta.split()[1:3]
            if path in paths and kind == "blob":
                blobs[path] = blob
            elif path in paths or any(path.startswith(p + "/") for p in paths):
                raise ValueError(f"{path if path in paths else path.rsplit('/', 1)[0]} is no file")
        return {path: git("cat-file", "blob", blobs[path], cwd=cwd) if path in blobs else None for path in paths}
    return read if commit is not None else worktree


# ---------------------------------------------------------------------------------------------
# The check


def _marks(marks) -> str:
    return "; ".join(f"{file}: {text}" for file, text in marks)


def _named(switch: Switch) -> str:
    return f"„{switch.name}“ ({switch.decision}, {switch.date})"


def judge(gate: str, read) -> tuple[int, list[str], list[str]]:
    """(exit code, annotations, summary lines) of the check for `gate`; read(paths) as `reader` gives it."""
    testers = gate not in OWNER_GATES
    kind = "for testers and the App Store" if testers else "only for the owner (internal testers only)"
    findings, problems = [], []
    try:
        switches, problems = load(read([LIST])[LIST])
        if not problems:
            findings = scan(switches, read([file for switch in switches for file in switch.files()]))
    except (RuntimeError, ValueError) as error:
        problems = [f"git could not read {LIST} or a file it names ({error})"]
    notes = []
    lines = [f"### Hidden switches only for the owner ({LIST})", "", f"Gate {gate or '(none)'}: a build {kind}.", ""]
    refused = testers and bool(problems or any(f.in_app for f in findings))
    if problems:
        said = "; ".join(problems)
        if testers:
            notes.append(earlier_attempts.command(
                "error", TITLE, f"No build {kind} (gate {gate or '(none)'}): whether the app holds a hidden switch "
                f"only for the owner cannot be told: {said}. Fix that, then start a new run."))
        else:
            notes.append(earlier_attempts.command(
                "warning", TITLE, f"{said}. This build is only for the owner, so it goes on; the gate big refuses every "
                "build until the list is fixed."))
        lines += ["The list cannot be used:", ""] + [f"- {problem}" for problem in problems] + [""]
    if findings:
        lines += ["| Switch | Decision | In the app | Marks found |", "|---|---|---|---|"]
        for f in findings:
            state = "yes" if not f.missing else "no (removed)" if not f.found else "partly (counts as yes)"
            lines.append(f"| {f.switch.name} | {f.switch.decision} ({f.switch.date}) | {state} | "
                         f"{len(f.found)} of {len(f.switch.marks)} |")
        lines.append("")
    elif not problems:
        lines += ["No hidden switch is listed.", ""]
    for f in findings:
        notes += _notes(f, gate, testers, kind)
    if refused:
        lines.append(f"**Refused**: no hidden switch only for the owner may reach testers or App Review ({GUIDELINE}).")
    elif testers:
        lines.append("Allowed: no hidden switch only for the owner is in the app.")
    else:
        lines.append("Allowed: this build is only for the owner; the gate big refuses while the app holds a switch above.")
    return (1 if refused else 0), notes, lines


def _notes(f: Finding, gate: str, testers: bool, kind: str) -> list[str]:
    switch, named = f.switch, _named(f.switch)
    if not f.found:
        return [earlier_attempts.command(
            "warning", TITLE, f"The hidden switch {named} is no longer in the app: none of its {len(switch.marks)} marks "
            f"is found. Delete its entry from {LIST} (if it was only renamed or moved, update its marks instead).")]
    if f.missing:
        what = (f"The hidden switch {named} is still partly in the app, but {len(f.missing)} of its "
                f"{len(switch.marks)} marks in {LIST} are not found any more: {_marks(f.missing)}. Found: "
                f"{_marks(f.found)}. If the switch was renamed or moved, update its marks in the list; if it is "
                f"being removed, remove the rest of it too.")
        if testers:
            return [earlier_attempts.command(
                "error", TITLE, f"No build {kind} (gate {gate or '(none)'}): {what} Until then it counts as in the app.")]
        return [earlier_attempts.command("warning", TITLE, f"{what} The gate big refuses until then.")]
    if testers:
        return [earlier_attempts.command(
            "error", TITLE, f"No build {kind} (gate {gate or '(none)'}) while the app holds the hidden switch {named}: "
            f"{switch.what} It is only for the owner ({switch.decision}: testers never see it), and {GUIDELINE}. To do: "
            f"{switch.remove} Once it is out of the app, this check passes by itself. Until then a build for the owner "
            f"takes the gate small, fast or owner (internal testers only). Found: {_marks(f.found)}.")]
    return [earlier_attempts.command(
        "notice", TITLE, f"This build holds the hidden switch {named}, only for the owner: the gate {gate} builds for "
        f"him alone (internal testers only). The gate big refuses every build while the switch is in the app.")]


def check(gate: str, read, summary: str | None = None) -> int:
    code, notes, lines = judge(gate, read)
    for note in notes:
        print(note)
    print(f"HIDDEN_SWITCHES gate {gate or '(none)'}: {'refused' if code else 'allowed'}")
    if summary:
        with open(summary, "a", encoding="utf-8") as out:
            out.write("\n".join(lines) + "\n\n")
    return code


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    sub = parser.add_subparsers(dest="command", required=True)
    c = sub.add_parser("check")
    c.add_argument("--gate", required=True, help="the gate of testflight.yml (big, small, fast, owner)")
    c.add_argument("--commit", default="HEAD", help="the commit whose list and files are read (default HEAD)")
    c.add_argument("--worktree", action="store_true", help="read the files of the working tree instead of a commit")
    args = parser.parse_args(argv)
    # Paths count from the top of the repository, wherever it is run from.
    read = reader(None, git("rev-parse", "--show-toplevel").strip()) if args.worktree else reader(args.commit)
    return check(args.gate, read, summary=os.environ.get("GITHUB_STEP_SUMMARY"))


if __name__ == "__main__":
    sys.exit(main())
