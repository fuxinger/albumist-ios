#!/usr/bin/env python3
"""Reads the signature of a signed iOS app without a Mac, and says what is wrong with it (A221 b, E30-156).

Written from Apple's open sources (cs_blobs.h) and not from the tool that signs (rcodesign), so it is a second opinion before
anything reaches Apple. `problems` answers [] only when
  - the executable is one arm64 program whose every page has the hash the signature names,
  - Info.plist, the requirements, the seal of the files and both forms of the entitlements have the hashes it names,
  - every file of the app is sealed with its own SHA-256, and no other file is,
  - the certificate behind the signature signed exactly this, and it chains to the root it is asked for.
"""
from __future__ import annotations

import hashlib
import os
import plistlib
import re
import struct
import subprocess
import tempfile

MACHO64, ARM64, LC_CODE_SIGNATURE = 0xFEEDFACF, 0x0100000C, 0x1D
SUPERBLOB, DIRECTORY, REQUIREMENTS, ENTITLEMENTS, ENTITLEMENTS_DER, CMS = (
    0xFADE0CC0, 0xFADE0C02, 0xFADE0C01, 0xFADE7171, 0xFADE7172, 0xFADE0B01)
SLOT_INFO, SLOT_REQUIREMENTS, SLOT_FILES, SLOT_ENTITLEMENTS, SLOT_ENTITLEMENTS_DER, SLOT_CMS = 1, 2, 3, 5, 7, 0x10000
SEAL = os.path.join("_CodeSignature", "CodeResources")
SHA256_TYPE = 2


class Unsigned(Exception):
    """No signature this reader understands."""


class Signature:
    """The signature inside one executable."""

    def __init__(self, data: bytes):
        self.data = data
        if len(data) < 32 or struct.unpack_from("<2I", data) != (MACHO64, ARM64):
            raise Unsigned("not one arm64 program")
        commands, at, place = struct.unpack_from("<I", data, 16)[0], 32, None
        for _ in range(commands):
            command, size = struct.unpack_from("<2I", data, at)
            if command == LC_CODE_SIGNATURE:
                place = struct.unpack_from("<2I", data, at + 8)
            at += size
        if place is None:
            raise Unsigned("no signature")
        blob = data[place[0]:place[0] + place[1]]
        magic, _, count = struct.unpack_from(">3I", blob)
        if magic != SUPERBLOB:
            raise Unsigned("no signature")
        self.start, self.blobs = place[0], {}
        for i in range(count):
            slot, offset = struct.unpack_from(">2I", blob, 12 + 8 * i)
            self.blobs[slot] = blob[offset:offset + struct.unpack_from(">I", blob, offset + 4)[0]]
        code = self.blobs.get(0, b"")
        if len(code) < 88 or struct.unpack_from(">I", code)[0] != DIRECTORY:
            raise Unsigned("no code directory")
        (_, _, self.version, self.flags, hashes, ident, special, pages, limit, size, self.kind, _, page) = struct.unpack_from(
            ">9I4B", code)
        if self.kind != SHA256_TYPE or size != 32 or self.version < 0x20400:
            raise Unsigned(f"hash type {self.kind}, version {self.version:#x}")
        team = struct.unpack_from(">I", code, 48)[0]
        self.exec_flags = struct.unpack_from(">Q", code, 80)[0]
        self.code, self.limit, self.page = code, limit, 1 << page
        self.identifier = self._text(ident)
        self.team = self._text(team) if team else ""
        self.pages = [code[hashes + 32 * i:hashes + 32 * (i + 1)] for i in range(pages)]
        self.special = {i: code[hashes - 32 * i:hashes - 32 * (i - 1)] for i in range(1, special + 1)}

    def _text(self, at: int) -> str:
        return self.code[at:self.code.index(b"\0", at)].decode()

    @property
    def entitlements(self) -> dict:
        blob = self.blobs.get(SLOT_ENTITLEMENTS, b"")
        return plistlib.loads(blob[8:]) if len(blob) > 8 else {}

    @property
    def cms(self) -> bytes:
        return self.blobs.get(SLOT_CMS, b"")[8:]


def read(path: str) -> bytes:
    with open(path, "rb") as f:
        return f.read()


def seal_problems(app: str, executable: str) -> list[str]:
    """The list of files against the files (version 2 of it, SHA-256, the one iOS reads)."""
    sealed = plistlib.loads(read(os.path.join(app, SEAL))).get("files2", {})
    there, problems = set(), []
    for folder, _, names in os.walk(app):
        for name in names:
            path = os.path.relpath(os.path.join(folder, name), app)
            if path not in (executable, "Info.plist", "PkgInfo", SEAL):
                there.add(path)
    for path in sorted(there | set(sealed)):
        entry = sealed.get(path)
        if entry is None:
            problems.append(f"{path} is not sealed")
        elif path not in there:
            # Entries that Apple's rules call optional may be missing; nothing of ours is.
            problems.append(f"{path} is sealed but not there")
        elif not isinstance(entry, dict) or entry.get("hash2") != hashlib.sha256(read(os.path.join(app, path))).digest():
            problems.append(f"{path} is not what was sealed")
    return problems


def cms_problem(signature: Signature, root: str) -> str:
    """'' when the certificate signed exactly this code directory and chains to `root` (a PEM file)."""
    if not signature.cms:
        return "no certificate signed it"
    with tempfile.TemporaryDirectory() as folder:
        cms, code = os.path.join(folder, "cms"), os.path.join(folder, "code")
        for path, data in ((cms, signature.cms), (code, signature.code)):
            with open(path, "wb") as f:
                f.write(data)
        # -ignore_critical: Apple's own extensions are marked critical, and OpenSSL does not know them.
        done = subprocess.run(["openssl", "cms", "-verify", "-binary", "-inform", "DER", "-in", cms, "-content", code,
                               "-CAfile", root, "-no-CApath", "-no-CAstore", "-purpose", "any", "-ignore_critical",
                               "-out", os.devnull], capture_output=True, text=True, check=False)
    if done.returncode == 0:
        return ""
    # Only OpenSSL's reason: its lines may name the certificate.
    reasons = re.findall(r":([a-z][^:\n]*):(?:\.\./)?crypto/", done.stderr)
    return "the certificate's signature does not hold" + (f" ({reasons[-1]})" if reasons else "")


def problems(app: str, root: str) -> list[str]:
    info = plistlib.loads(read(os.path.join(app, "Info.plist")))
    executable = info["CFBundleExecutable"]
    try:
        signature = Signature(read(os.path.join(app, executable)))
    except (Unsigned, struct.error, ValueError) as error:
        return [str(error)]
    found = []
    if signature.identifier != info["CFBundleIdentifier"]:
        found.append("it names another app")
    if signature.limit != signature.start:
        found.append("it does not cover the whole program")
    size = signature.page
    count = (signature.limit + size - 1) // size
    if count != len(signature.pages) or any(
            hashlib.sha256(signature.data[i * size:min((i + 1) * size, signature.limit)]).digest() != page
            for i, page in enumerate(signature.pages)):
        found.append("the program is not the one that was signed")
    if not signature.exec_flags & 1:
        found.append("it is not marked as the app's main program")
    parts = {SLOT_INFO: read(os.path.join(app, "Info.plist")), SLOT_FILES: read(os.path.join(app, SEAL)),
             SLOT_REQUIREMENTS: signature.blobs.get(SLOT_REQUIREMENTS, b""),
             SLOT_ENTITLEMENTS: signature.blobs.get(SLOT_ENTITLEMENTS, b""),
             SLOT_ENTITLEMENTS_DER: signature.blobs.get(SLOT_ENTITLEMENTS_DER, b"")}
    for slot, name in ((SLOT_INFO, "Info.plist"), (SLOT_REQUIREMENTS, "requirements"), (SLOT_FILES, "seal"),
                       (SLOT_ENTITLEMENTS, "entitlements"), (SLOT_ENTITLEMENTS_DER, "entitlements (DER)")):
        if not parts[slot] or signature.special.get(slot) != hashlib.sha256(parts[slot]).digest():
            found.append(f"{name}: not what was signed")
    found += seal_problems(app, executable)
    if problem := cms_problem(signature, root):
        found.append(problem)
    return found
