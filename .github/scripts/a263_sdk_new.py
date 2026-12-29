#!/usr/bin/env python3
"""A263 (29.12.2026), only on its proof branch, never merged: which public names came with which iOS, read from the SDK's own
files (.swiftinterface, headers). Prints names only: A263_SDK version | framework | name. Everything from 27.1 on, types from 27.0."""
import collections
import pathlib
import re
import sys

ROOT = pathlib.Path(sys.argv[1])
SWIFT = re.compile(r"@available\(iOS (2[67])\.(\d+)[^)]*\)")
OBJC = re.compile(r"(?:API_AVAILABLE|NS_AVAILABLE_IOS|NS_CLASS_AVAILABLE_IOS|API_AVAILABLE_BEGIN)\([^;{]*?ios\((2[67])\.(\d+)\)")
DECL = re.compile(r"\b(struct|class|enum|protocol|actor|func|var|let|case|init|typealias|macro|subscript|extension)\b[ (]*([^\s({:<=]*)")
found = collections.defaultdict(set)


def swift(path, framework):
    waiting, inside = None, []
    for raw in path.open(encoding="utf-8", errors="replace"):
        line = raw.strip()
        indent = len(raw) - len(raw.lstrip())
        while inside and indent <= inside[-1][0] and line:
            inside.pop()
        match = SWIFT.search(line)
        if match:
            waiting = (int(match[1]), int(match[2]))
        rest = re.sub(r"@\w+(\([^)]*\))?", "", line).strip()
        decl = DECL.search(rest)
        if decl:
            name = decl[2] or decl[1]
            if waiting:
                owner = ".".join(part[1] for part in inside)
                found[waiting].add((framework, f"{decl[1]} {owner + '.' if owner else ''}{name}"))
            if line.endswith("{") and decl[1] in ("struct", "class", "enum", "protocol", "actor", "extension"):
                inside.append((indent, name))
            waiting = None


def header(path, framework):
    text = path.read_text(encoding="utf-8", errors="replace")
    text = re.sub(r"/\*.*?\*/|//[^\n]*", "", text, flags=re.S)
    for match in OBJC.finditer(text):
        version = (int(match[1]), int(match[2]))
        before = text[max(0, match.start() - 400):match.start()]
        after = text[match.end():match.end() + 200]
        # A class or enum carries the mark in front, a method, property or case behind its name.
        front = re.match(r"[^;@{]*?\)\s*(?:NS_\w+(?:\([^)]*\))?\s*|API_\w+\([^;@]*?\)\)?\s*)*@(interface|protocol)\s+(\w+)", after)
        tail = re.sub(r"^.*@interface[^\n]*\n", "", re.split(r"[;{}]", before)[-1], flags=re.S)
        name = f"{front[1]} {front[2]}" if front else " ".join(tail.split())[-140:]
        if name:
            found[version].add((framework, name))


for framework in sorted((ROOT / "System/Library/Frameworks").glob("*.framework")):
    name = framework.stem
    faces = sorted(framework.glob("Modules/*.swiftmodule/arm64-apple-ios.swiftinterface"))
    for face in faces:
        swift(face, name)
    for file in framework.glob("Headers/**/*.h"):
        header(file, name)
for module in sorted((ROOT / "usr/lib/swift").glob("*.swiftmodule")):
    for face in module.glob("arm64-apple-ios.swiftinterface"):
        swift(face, module.stem)

for version in sorted(found, reverse=True):
    entries = sorted(found[version])
    counts = collections.Counter(framework for framework, _ in entries)
    print(f"A263_SDK_COUNT {version[0]}.{version[1]} {len(entries)}: " + ", ".join(f"{k} {v}" for k, v in counts.most_common()))
    if version < (27, 0):
        continue
    for framework, name in entries:
        if version[1] >= 1 or re.match(r"(struct|class|enum|protocol|actor|interface) [^.]+$", name):
            print(f"A263_SDK {version[0]}.{version[1]} | {framework} | {name}")
