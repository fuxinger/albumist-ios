#!/usr/bin/env python3
"""Signs the app of an unsigned archive on Linux and uploads it to App Store Connect (A221 b, E30-156).

The probe Fuchs allowed on 24.12.2026 ("Ja, testen"): one distribution certificate with its profile and one internal build.
linux-upload.yml runs it, by hand and on main only. Each command does what the ones before it do not:

  check                      only reads: may the key make a certificate, how many there are, the newest build and its rights
  certificate                the distribution certificate for our own private key and a profile with it; what exists is taken
  sign TREE IPA              TREE is unsigned_archive.py's (Payload/, Symbols/): number, commit and "internal testers only" into
                             the Info.plist, profile in, signed with rcodesign, read again by ios_signature.py
  upload IPA                 to App Store Connect, waits for Apple's answer, compares the build with the newest one from Xcode

Never here: revoking or deleting a certificate or a profile. The number of a probe is <newest build>.<n>: a run of
testflight.yml has a whole number, so the two never meet, and the next real build is always newer.

Nothing private is printed: the team, the names in the certificate and the ids are taken out of every line (`say`).
Environment: KEY_ID, ISSUER_ID, KEY_PATH (App Store Connect), DISTRIBUTION_KEY_PATH (our private key, PEM), RCODESIGN.
"""
from __future__ import annotations

import argparse
import base64
import datetime
import hashlib
import json
import os
import plistlib
import re
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ios_signature  # noqa: E402
from testflight_notes import token  # noqa: E402

API = "https://api.appstoreconnect.apple.com/v1"
BUNDLE = "app.albumist.ios"
PROFILE = "Albumist Linux upload (A221)"
NUMBER = re.compile(r"([1-9]\d*)\.([1-9]\d*)")
COMMIT = re.compile(r"[0-9a-f]{40}")
APPLE_ROOT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "apple-root-ca.pem")
# What Xcode gives an App Store build of an app without rights of its own (App/project.yml has no entitlements file).
RIGHTS = ("application-identifier", "com.apple.developer.team-identifier", "get-task-allow", "beta-reports-active")
MACHO = (b"\xcf\xfa\xed\xfe", b"\xce\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf")  # 64 and 32 bit, universal
INTERNAL_KEY = "TFInternalTestingOnly"
UPLOAD_MINUTES, BUILD_MINUTES, POLL = 30, 30, 20
_private: dict[str, str] = {}


class Stop(Exception):
    """Something is not as it must be; nothing was sent after it."""


class Unclear(Stop):
    """Apple gave no answer to a write: it may have happened."""


def hide(value: str | None, name: str) -> None:
    if value and len(value) > 3:
        _private[value] = f"<{name}>"


def clean(text: str) -> str:
    for value in sorted(_private, key=len, reverse=True):
        text = re.sub(re.escape(value), _private[value], text, flags=re.IGNORECASE)
    return text


def say(text: str) -> None:
    print(clean(text), flush=True)


def summary(text: str) -> None:
    say(text)
    with open(os.environ.get("GITHUB_STEP_SUMMARY") or os.devnull, "a", encoding="utf-8") as out:
        out.write(clean(text) + "\n")


# App Store Connect

def answer(request: urllib.request.Request, timeout: float = 60) -> bytes:
    with urllib.request.urlopen(request, timeout=timeout) as response:
        return response.read()


def reasons(body: bytes) -> str:
    try:
        errors = json.loads(body)["errors"]
        return "; ".join(f"{e.get('code')}: {e.get('detail') or e.get('title')}" for e in errors)[:600]
    except (ValueError, KeyError, TypeError, AttributeError):
        return "no reason given"


def call(method: str, path: str, body: dict | None = None, **params) -> dict:
    """One question to App Store Connect. Only reading is repeated; a write that got no answer is not known to have failed."""
    url = f"{API}/{path}" + ("?" + urllib.parse.urlencode(params) if params else "")
    for attempt in range(4 if method == "GET" else 1):
        if attempt:
            time.sleep(5 * attempt)
        request = urllib.request.Request(url, method=method, data=json.dumps(body).encode() if body else None, headers={
            "Authorization": f"Bearer {token()}", "Content-Type": "application/json"})
        try:
            data = answer(request)
            return json.loads(data) if data else {}
        except urllib.error.HTTPError as error:
            trouble = f"{method} {path.split('/')[0]}: HTTP {error.code}, {reasons(error.read())}"
            if error.code < 500 and error.code != 429:
                raise Stop(trouble) from None
        except (urllib.error.URLError, TimeoutError, ConnectionError) as error:
            trouble = f"{method} {path.split('/')[0]}: {error}"
    raise (Stop if method == "GET" else Unclear)(trouble)


def pages(path: str, **params) -> list[dict]:
    """Every entry of a list. One page holds 200; more than that is more than this account can have."""
    found = call("GET", path, limit="200", **params)
    if (found.get("links") or {}).get("next"):
        raise Stop(f"{path}: more than 200 entries")
    return found["data"]


def app_id() -> str:
    apps = pages("apps", **{"filter[bundleId]": BUNDLE, "fields[apps]": "bundleId"})
    exact = [a["id"] for a in apps if a["attributes"]["bundleId"] == BUNDLE]
    if len(exact) != 1:
        raise Stop(f"{len(exact)} apps named {BUNDLE}")
    return exact[0]


def builds(app: str, **more) -> list[dict]:
    """The newest builds with what Apple read in them, newest upload first."""
    found = call("GET", "builds", **{"filter[app]": app, "sort": "-uploadedDate", "limit": "20", "include": "buildBundles",
                                     "fields[builds]": "version,uploadedDate,processingState,buildAudienceType,buildBundles",
                                     "fields[buildBundles]": "bundleId,includesSymbols,entitlements,sdkBuild,platformBuild,minimumOsVersion,"
                                                              "supportedArchitectures,requiredCapabilities,deviceProtocols,locales,"
                                                              "usesLocationServices,hasSirikit,hasPrerenderedIcon",
                                     **more})
    bundles = {b["id"]: b["attributes"] for b in found.get("included", []) if b["type"] == "buildBundles"}
    return [{"id": b["id"], **b["attributes"], "bundles": [
        bundles[r["id"]] for r in ((b.get("relationships") or {}).get("buildBundles") or {}).get("data") or []
        if r["id"] in bundles]} for b in found["data"]]


def newest(app: str) -> dict:
    """The newest build of testflight.yml: a whole number."""
    whole = [b for b in builds(app) if re.fullmatch(r"\d+", b["version"])]
    if not whole:
        raise Stop("no build from testflight.yml among the last 20")
    return max(whole, key=lambda b: int(b["version"]))


def plain(rights: dict) -> dict:
    """Rights as text, however they were written: Apple's interface says "true" where a property list has a truth value."""
    return {k: str(v).lower() if str(v) in ("True", "False") else str(v) for k, v in sorted(rights.items())}


def facts(build: dict) -> dict:
    """What must be the same in a build from Xcode and in ours. Rights without the names of the program in them."""
    main = [b for b in build["bundles"] if b.get("bundleId") == BUNDLE]
    if len(main) != 1:
        return {}
    rights = {}
    for given in (main[0].get("entitlements") or {}).values():
        rights.update(given)
    rest = {k: sorted(v) if isinstance(v, list) else v for k, v in main[0].items() if k not in ("bundleId", "entitlements")}
    return {"rights": plain(rights), **rest, "audience": build.get("buildAudienceType")}


def same_rights(app: str, xcode: dict, number: str) -> None:
    """Before anything is sent: the signed app has the rights Apple read in the newest build from Xcode."""
    info = plistlib.loads(ios_signature.read(os.path.join(app, "Info.plist")))
    rights = plain(ios_signature.Signature(ios_signature.read(os.path.join(app, info["CFBundleExecutable"]))).entitlements)
    if not xcode.get("rights"):
        summary(f"::warning::Apple names no rights for build {number}; ours are {json.dumps(rights)}")
    elif rights != xcode["rights"]:
        raise Stop(f"rights: build {number} from Xcode {json.dumps(xcode['rights'])}, ours {json.dumps(rights)}")
    else:
        summary(f"- rights: the {len(rights)} of build {number} from Xcode, no other")


# Our key, its certificate and its profile

def openssl(*arguments: str, data: bytes | None = None) -> bytes:
    done = subprocess.run(["openssl", *arguments], input=data, capture_output=True, check=False)
    if done.returncode:
        raise Stop(f"openssl {arguments[0]} failed")  # its own words may hold what must stay private
    return done.stdout


def own_key() -> tuple[str, bytes]:
    """Path and public half of the distribution key: RSA, 2048 bits, what Apple signs."""
    path = os.environ["DISTRIBUTION_KEY_PATH"]
    if not os.path.exists(path) or not os.path.getsize(path):
        raise Stop("the secret DISTRIBUTION_KEY is missing")
    public = openssl("pkey", "-in", path, "-pubout", "-outform", "DER")
    text = openssl("pkey", "-pubin", "-inform", "DER", "-noout", "-text", data=public).decode()
    if "Public-Key: (2048 bit)" not in text or "Modulus" not in text:
        raise Stop("DISTRIBUTION_KEY is no RSA key of 2048 bits")
    return path, public


def read_certificate(entry: dict) -> tuple[bytes, bytes]:
    """A certificate Apple keeps, and its public key. What it says about people is private from here on."""
    attributes = entry["attributes"]
    der = base64.b64decode(attributes["certificateContent"])
    for key in ("name", "displayName", "serialNumber"):
        hide(attributes.get(key), key)
    subject = openssl("x509", "-inform", "DER", "-noout", "-subject", "-nameopt", "multiline,utf8,-esc_msb", data=der).decode()
    for name, value in re.findall(r"^\s*(\w+)\s*= (.+)$", subject, re.M):
        if name != "countryName":
            hide(value.strip(), {"organizationalUnitName": "team", "userId": "team"}.get(name, "name"))
    public = openssl("x509", "-inform", "DER", "-noout", "-pubkey", data=der)
    return der, openssl("pkey", "-pubin", "-outform", "DER", data=public)


def certificates() -> list[dict]:
    return pages("certificates", **{"fields[certificates]": "name,displayName,certificateType,expirationDate,serialNumber,"
                                                            "certificateContent"})


def ours(public: bytes, listed: list[dict]) -> dict | None:
    """The certificate made for our key, if Apple has one that still holds."""
    for entry in listed:
        if entry["attributes"]["certificateType"] == "DISTRIBUTION" and read_certificate(entry)[1] == public:
            ends = datetime.datetime.fromisoformat(entry["attributes"]["expirationDate"].replace("Z", "+00:00"))
            if ends < datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(days=1):
                raise Stop("the certificate for this key has ended")
            return entry
    return None


def bundle_id() -> str:
    found = pages("bundleIds", **{"filter[identifier]": BUNDLE, "fields[bundleIds]": "identifier,platform,seedId"})
    exact = [b for b in found if b["attributes"]["identifier"] == BUNDLE]
    if len(exact) != 1:
        raise Stop(f"{len(exact)} identifiers {BUNDLE}")
    hide(exact[0]["attributes"].get("seedId"), "team")
    return exact[0]["id"]


def own_profile(certificate: str) -> dict | None:
    """Our profile: by its name, for our certificate alone, active."""
    found = [p for p in pages("profiles", **{"filter[name]": PROFILE, "include": "certificates"})
             if p["attributes"]["name"] == PROFILE]
    for profile in found:
        held = [c["id"] for c in profile["relationships"]["certificates"].get("data") or []]
        if (profile["attributes"]["profileState"] == "ACTIVE" and profile["attributes"]["profileType"] == "IOS_APP_STORE"
                and held == [certificate]):
            return profile
    if found:
        raise Stop(f"a profile named {PROFILE!r} is there, but not one for this certificate")
    return None


def make_certificate() -> None:
    path, public = own_key()
    listed = certificates()
    mine = ours(public, listed)
    if mine is None:
        request = openssl("req", "-new", "-sha256", "-key", path, "-subj", "/CN=Albumist distribution/C=DE").decode()
        mine = call("POST", "certificates", {"data": {"type": "certificates", "attributes": {
            "csrContent": request, "certificateType": "DISTRIBUTION"}}})["data"]
        if read_certificate(mine)[1] != public:
            raise Stop("Apple's certificate is for another key")
        summary("- certificate: made, ends " + mine["attributes"]["expirationDate"][:10])
    else:
        summary("- certificate: there already, ends " + mine["attributes"]["expirationDate"][:10])
    if own_profile(mine["id"]):
        summary("- profile: there already")
        return
    call("POST", "profiles", {"data": {"type": "profiles", "attributes": {"name": PROFILE, "profileType": "IOS_APP_STORE"},
                                       "relationships": {
                                           "bundleId": {"data": {"type": "bundleIds", "id": bundle_id()}},
                                           "certificates": {"data": [{"type": "certificates", "id": mine["id"]}]}}}})
    summary("- profile: made")


def check() -> None:
    app = app_id()
    kinds: dict[str, int] = {}
    listed = certificates()
    for entry in listed:
        read_certificate(entry)
        kinds[entry["attributes"]["certificateType"]] = kinds.get(entry["attributes"]["certificateType"], 0) + 1
    summary("- certificates at Apple: " + (", ".join(f"{n} {kind}" for kind, n in sorted(kinds.items())) or "none"))
    bundle_id()
    last = newest(app)
    summary(f"- newest build {last['version']}: {last['processingState']}, " + json.dumps(facts(last), ensure_ascii=False))
    try:
        _, public = own_key()
        summary("- distribution key: there, " + ("its certificate too" if ours(public, listed) else "no certificate for it yet"))
    except Stop as problem:
        summary(f"- distribution key: {problem}")


# Signing

def rights_of(profile: bytes) -> dict:
    """The rights our app gets, out of the profile: Xcode's four, nothing the app does not use."""
    allowed = profile["Entitlements"]
    team = profile["TeamIdentifier"][0]
    hide(team, "team")
    rights = {key: allowed[key] for key in RIGHTS if key in allowed}
    expected = {"application-identifier": f"{profile['ApplicationIdentifierPrefix'][0]}.{BUNDLE}",
                "com.apple.developer.team-identifier": team, "get-task-allow": False, "beta-reports-active": True}
    if rights != expected:
        raise Stop("the profile does not give exactly the rights of an App Store build")
    return rights


def write_info(app: str, number: str, commit: str) -> str:
    """Number, commit and the lock for outside testers into the Info.plist; everything else stays. Returns the version."""
    path = os.path.join(app, "Info.plist")
    before = plistlib.loads(ios_signature.read(path))
    if before["CFBundleIdentifier"] != BUNDLE or before.get("AlbumistCommit") != "unsigned" or INTERNAL_KEY in before:
        raise Stop("this is not the app of an unsigned archive")
    after = {**before, "CFBundleVersion": number, "AlbumistCommit": commit, INTERNAL_KEY: True}
    with open(path, "wb") as f:
        plistlib.dump(after, f, fmt=plistlib.FMT_BINARY, sort_keys=False)
    return before["CFBundleShortVersionString"]


def nested_code(app: str) -> list[str]:
    """Programs beside the app's own: extensions, frameworks, libraries. Each would need its own signature, some a profile."""
    executable = plistlib.loads(ios_signature.read(os.path.join(app, "Info.plist")))["CFBundleExecutable"]
    found = []
    for folder, _, names in os.walk(app):
        for name in names:
            path = os.path.relpath(os.path.join(folder, name), app)
            with open(os.path.join(app, path), "rb") as f:
                if f.read(4) in MACHO and path != executable:
                    found.append(path)
    return sorted(found)


def sign_app(app: str, key: str, certificate: bytes, profile: bytes, root: str, chain: bytes = b"") -> None:
    """Profile in, signed, and read again by our own reader against `root`. rcodesign knows Apple's certificates between the two
    by itself; `chain` (PEM) names others (the tests' own)."""
    if nested := nested_code(app):
        raise Stop(f"{nested[0]} would need a signature of its own; only an app that is one program is signed here")
    contents = plistlib.loads(openssl("cms", "-verify", "-noverify", "-inform", "DER", data=profile))
    rights = rights_of(contents)
    with open(os.path.join(app, "embedded.mobileprovision"), "wb") as f:
        f.write(profile)
    with tempfile.TemporaryDirectory() as folder:
        # Key and certificate in one PEM file: with the certificate apart rcodesign 0.29 leaves it out of the signature.
        both, wanted = os.path.join(folder, "both.pem"), os.path.join(folder, "rights.plist")
        with open(os.open(both, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "wb") as f:
            f.write(openssl("pkcs8", "-topk8", "-nocrypt", "-in", key) + openssl("x509", "-inform", "DER", data=certificate) + chain)
        with open(wanted, "wb") as f:
            plistlib.dump(rights, f)
        # --shallow, as Xcode's export: a package's resource bundle stays plain data, sealed file by file with the app.
        done = subprocess.run([os.environ["RCODESIGN"], "sign", "--shallow", "--pem-file", both, "--entitlements-xml-file", wanted,
                               "--team-name", rights["com.apple.developer.team-identifier"], "--timestamp-url", "none", app],
                              capture_output=True, text=True, check=False)
    if done.returncode:
        raise Stop("rcodesign: " + (done.stderr.strip().splitlines() or ["no reason given"])[-1])
    if problems := ios_signature.problems(app, root):
        raise Stop(f"the signature does not hold: {'; '.join(problems[:5])}")
    executable = plistlib.loads(ios_signature.read(os.path.join(app, "Info.plist")))["CFBundleExecutable"]
    signature = ios_signature.Signature(ios_signature.read(os.path.join(app, executable)))
    if signature.entitlements != rights or signature.team != rights["com.apple.developer.team-identifier"]:
        raise Stop("the signature gives other rights than the profile")


def sign(tree: str, ipa: str, number: str, commit: str) -> None:
    key, public = own_key()
    mine = ours(public, certificates())
    profile = own_profile(mine["id"]) if mine else None
    if not mine or not profile:
        raise Stop("no certificate or profile yet: run the step certificate first")
    apps = [name for name in os.listdir(os.path.join(tree, "Payload")) if name.endswith(".app")]
    if len(apps) != 1:
        raise Stop(f"{len(apps)} apps in Payload")
    app = os.path.join(tree, "Payload", apps[0])
    last = newest(app_id())
    begun = time.monotonic()
    version = write_info(app, number, commit)
    sign_app(app, key, read_certificate(mine)[0], base64.b64decode(profile["attributes"]["profileContent"]), APPLE_ROOT)
    same_rights(app, facts(last), last["version"])
    parts = ["Payload"] + (["Symbols"] if os.path.isdir(os.path.join(tree, "Symbols")) else [])
    ipa = os.path.abspath(ipa)
    subprocess.run(["zip", "-q", "-r", "-X", ipa, *parts], cwd=tree, check=True)
    summary(f"- signed {version} ({number}) in {time.monotonic() - begun:.0f} s: {os.path.getsize(ipa) / 1e6:.1f} MB, "
            f"parts {' and '.join(parts)}, read again without a fault")


# Upload

def send_part(ipa: str, operation: dict) -> None:
    """One part of the file to the address Apple named. It carries no key of ours, so it may be repeated."""
    if urllib.parse.urlsplit(operation["url"]).scheme != "https":
        raise Stop("Apple named an address without https")
    with open(ipa, "rb") as f:
        f.seek(operation["offset"])
        data = f.read(operation["length"])
    headers = {h["name"]: h["value"] for h in operation.get("requestHeaders") or []}
    for attempt in range(4):
        if attempt:
            time.sleep(5 * attempt)
        try:
            answer(urllib.request.Request(operation["url"], method=operation["method"], data=data, headers=headers), 300)
            return
        except urllib.error.HTTPError as error:
            trouble = f"HTTP {error.code}"
        except (urllib.error.URLError, TimeoutError, ConnectionError) as error:
            trouble = type(error).__name__
    raise Stop(f"part at {operation['offset']} not taken: {trouble}")


def whole(operations: list[dict], size: int) -> bool:
    at = 0
    for operation in sorted(operations, key=lambda o: o["offset"]):
        if operation["offset"] != at:
            return False
        at += operation["length"]
    return at == size


def wait(what: str, minutes: float, look) -> dict:
    """Asks `look` until it has an answer (not None)."""
    end = time.monotonic() + minutes * 60
    while (found := look()) is None:
        if time.monotonic() > end:
            raise Stop(f"{what}: no answer from Apple in {minutes:.0f} minutes; look in App Store Connect before anything else")
        time.sleep(POLL)
    return found


def upload(ipa: str, number: str) -> None:
    app = app_id()
    last = newest(app)
    if int(NUMBER.fullmatch(number)[1]) != int(last["version"]):
        raise Stop(f"the newest build is {last['version']}; a probe is numbered {last['version']}.n and made from it")
    if builds(app, **{"filter[version]": number}):
        raise Stop(f"build {number} is there already")
    info = info_of(ipa)
    if info["CFBundleVersion"] != number or info.get(INTERNAL_KEY) is not True:
        raise Stop("this file is not the probe")
    begun, size = time.monotonic(), os.path.getsize(ipa)
    made = call("POST", "buildUploads", {"data": {"type": "buildUploads", "attributes": {
        "cfBundleShortVersionString": info["CFBundleShortVersionString"], "cfBundleVersion": number, "platform": "IOS"},
        "relationships": {"app": {"data": {"type": "apps", "id": app}}}}})["data"]["id"]
    committed = False
    try:
        file = call("POST", "buildUploadFiles", {"data": {"type": "buildUploadFiles", "attributes": {
            "fileName": f"Albumist-{number}.ipa", "fileSize": size, "uti": "com.apple.ipa", "assetType": "ASSET"},
            "relationships": {"buildUpload": {"data": {"type": "buildUploads", "id": made}}}}})["data"]
        operations = file["attributes"]["uploadOperations"]
        if not whole(operations, size):
            raise Stop("Apple asks for other parts than the file has")
        for operation in operations:
            send_part(ipa, operation)
        try:
            call("PATCH", f"buildUploadFiles/{file['id']}", {"data": {"type": "buildUploadFiles", "id": file["id"], "attributes": {
                "uploaded": True, "sourceFileChecksums": {"file": {"algorithm": "SHA_256", "hash": sha256(ipa)}}}}})
        except Unclear as problem:  # the upload's own state below says whether it arrived
            say(f"::warning::no clear answer to the last step of the upload: {problem}")
        committed = True
    finally:
        if not committed:  # an upload Apple never got whole; its number is free again
            try:
                call("DELETE", f"buildUploads/{made}")
            except Stop as problem:
                say(f"::warning::the unfinished upload stays at Apple: {problem}")
    summary(f"- sent {size / 1e6:.1f} MB in {len(operations)} parts, {time.monotonic() - begun:.0f} s")
    begun = time.monotonic()

    def state() -> dict | None:
        now = call("GET", f"buildUploads/{made}")["data"]["attributes"]["state"]
        return now if now["state"] in ("COMPLETE", "FAILED") else None

    result = wait("upload", UPLOAD_MINUTES, state)
    for kind in ("errors", "warnings", "infos"):
        for detail in result.get(kind) or []:
            summary(f"- Apple, {kind}: {detail.get('code')}: {detail.get('description')}")
    if result["state"] == "FAILED":
        raise Stop("Apple refused the build")

    def processed() -> dict | None:
        now = builds(app, **{"filter[version]": number})
        return now[0] if now and now[0]["processingState"] != "PROCESSING" else None

    build = wait("build", BUILD_MINUTES, processed)
    summary(f"- build {number}: {build['processingState']} after {(time.monotonic() - begun) / 60:.0f} min, audience "
            f"{build.get('buildAudienceType')}")
    if build["processingState"] != "VALID":
        raise Stop("Apple did not accept the build")
    say_what_to_test(build["id"], number, last["version"])
    compare(facts(last), facts(build), last["version"], number)


def compare(xcode: dict, linux: dict, old: str, new: str) -> None:
    different = [key for key in sorted(set(xcode) | set(linux)) if xcode.get(key) != linux.get(key)]
    for key in different:
        summary(f"- {key}: build {old} {json.dumps(xcode.get(key))}, build {new} {json.dumps(linux.get(key))}")
    if different or not xcode.get("rights") or linux.get("audience") != "INTERNAL_ONLY":
        raise Stop(f"build {new} is not known to be like build {old}")
    summary(f"- build {new} is like build {old} in Apple's eyes: {', '.join(sorted(xcode))}")


def say_what_to_test(build: str, number: str, old: str) -> None:
    text = (f"Probe-Build {number}: dieselbe App wie Build {old}, nur auf einem anderen Weg signiert und hochgeladen. "
            f"Bitte über Build {old} installieren und kurz nachsehen, ob deine Reisen und Alben noch da sind.")
    try:
        there = call("GET", f"builds/{build}/betaBuildLocalizations")["data"]
        german = [entry for entry in there if entry["attributes"]["locale"].lower().startswith("de")]
        for entry in german:
            call("PATCH", f"betaBuildLocalizations/{entry['id']}", {"data": {
                "type": "betaBuildLocalizations", "id": entry["id"], "attributes": {"whatsNew": text}}})
        if not german:
            call("POST", "betaBuildLocalizations", {"data": {
                "type": "betaBuildLocalizations", "attributes": {"locale": "de-DE", "whatsNew": text},
                "relationships": {"build": {"data": {"type": "builds", "id": build}}}}})
    except Stop as problem:
        say(f"::warning::\"Was testen\" is not set: {problem}")


def info_of(ipa: str) -> dict:
    done = subprocess.run(["unzip", "-p", ipa, "Payload/*.app/Info.plist"], capture_output=True, check=True)
    return plistlib.loads(done.stdout)


def sha256(path: str) -> str:
    with open(path, "rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("check")
    commands.add_parser("certificate")
    one = commands.add_parser("sign")
    one.add_argument("tree")
    one.add_argument("ipa")
    one.add_argument("--build", required=True)
    one.add_argument("--commit", required=True)
    two = commands.add_parser("upload")
    two.add_argument("ipa")
    two.add_argument("--build", required=True)
    args = parser.parse_args(argv)
    hide(os.environ.get("APPLE_TEAM_ID"), "team")
    try:
        if "build" in args and not NUMBER.fullmatch(args.build):
            raise Stop("a probe is numbered <newest build>.<n>")
        if args.command == "sign" and not COMMIT.fullmatch(args.commit):
            raise Stop("the commit has 40 characters")
        # First of all the names in the certificates: Apple's words about a signature may hold them (read_certificate hides them).
        for entry in certificates():
            read_certificate(entry)
        if args.command == "check":
            check()
        elif args.command == "certificate":
            make_certificate()
        elif args.command == "sign":
            sign(args.tree, args.ipa, args.build, args.commit)
        else:
            upload(args.ipa, args.build)
    except Stop as problem:
        summary(f"::error title=Linux upload::{problem}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
