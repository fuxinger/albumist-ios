"""Version and release notes for the release workflow.

  python3 release_notes.py version     prints MARKETING_VERSION from App/project.yml (X.Y.Z) and
                                       fails if CFBundleShortVersionString says something else
  python3 release_notes.py notes X.Y.Z prints the version section or an excerpt if too long for GitHub
"""
import os
import re
import sys

LIMIT = 125000  # GitHub rejects longer release bodies (cli/cli#7705).
OWNER_ONLY = re.compile(r"- [\d. ]*Nur in Fuchs['’] eigenen Builds")  # no published version has it


def version():
    project = open("App/project.yml", encoding="utf-8").read()
    marketing = set(re.findall(r'MARKETING_VERSION:\s*"?([0-9][0-9A-Za-z.\-]*)"?', project))
    short = set(re.findall(r'CFBundleShortVersionString:\s*"?([0-9][0-9A-Za-z.\-]*)"?', project))
    if len(marketing) != 1:
        sys.exit(f"App/project.yml: expected one MARKETING_VERSION, found {sorted(marketing) or 'none'}")
    value = marketing.pop()
    if short and short != {value}:
        sys.exit(f"App/project.yml: MARKETING_VERSION {value} but CFBundleShortVersionString {sorted(short)}")
    if not re.fullmatch(r"\d+\.\d+\.\d+", value):
        sys.exit(f"App/project.yml: MARKETING_VERSION {value} is not X.Y.Z")
    print(value)


def notes(value):
    with open("docs/CHANGELOG.md", encoding="utf-8") as changelog:
        text = changelog.read()
    match = re.search(rf"^## {re.escape(value)}\b[^\n]*\n(.*?)(?=^## |\Z)", text, re.S | re.M)
    if not match:
        sys.exit(f"docs/CHANGELOG.md has no section '## {value}'")
    body = re.sub(r"^### ", "## ", match.group(1).strip(), flags=re.M)
    full = body + "\n\nVollständige Liste: docs/CHANGELOG.md\n"
    if len(full) <= LIMIT:
        print(full, end="")
        return

    # Keep whole entries and link to the release commit, since main may already describe another version.
    path = "docs/CHANGELOG.md"
    repo, sha = os.getenv("GITHUB_REPOSITORY"), os.getenv("GITHUB_SHA")
    if repo and sha:
        path = f"{os.getenv('GITHUB_SERVER_URL', 'https://github.com')}/{repo}/blob/{sha}/{path}"
    link = f"\n\n[Vollständige Liste für {value}]({path})\n"
    short = f"Albumist {value} (Auszug)"
    for heading, entries in re.findall(r"^(## [^\n]+)\n(.*?)(?=^## |\Z)", body, re.S | re.M):
        shown = False
        for entry in re.findall(r"^- [^\n]+(?:\n  [^\n]*)*", entries, re.M):
            if OWNER_ONLY.match(entry):
                continue
            more = ("\n" if shown else f"\n\n{heading}\n") + entry
            if len(short) + len(more) + len(link) > LIMIT:
                break
            short, shown = short + more, True
    print(short + link, end="")


if __name__ == "__main__":
    if sys.argv[1:2] == ["version"]:
        version()
    elif sys.argv[1:2] == ["notes"] and len(sys.argv) == 3:
        notes(sys.argv[2])
    else:
        sys.exit(__doc__)
