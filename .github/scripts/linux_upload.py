#!/usr/bin/env python3
"""Signs the app of an unsigned archive on Linux and uploads it to App Store Connect (A221 b, E30-156; every build since A221 c,
E30-170, 28.12.2026: "Ja mach vorziehen").

testflight.yml, jobs release-linux and apple, for the builds only the owner gets (never the gate big):

  sign TREE IPA              TREE is unsigned_archive.py's (Payload/, Symbols/): number, commit and "internal testers only" into
                             the Info.plist, profile in, signed with rcodesign, read again by ios_signature.py, compared with
                             what Apple read in the newest build it accepted
  send IPA                   to App Store Connect. sent=true once Apple says that it has the file; mac=true when Apple certainly has
                             nothing of it, so that the Mac way may build; red when that is not known, or when Apple refused it.
                             recovered=true when an earlier attempt already sent it
  arrived                    waits until Apple has taken the upload of this number, from Linux or from Xcode; red with Apple's
                             reasons when it refused it (Build 123, 25.12.2026: a green upload job, and no build, Z579)
  accepted                   waits until the build is VALID; with --internal it must be for internal testers only. Warns when
                             Apple reads fewer rights in it than the app asks for (own_rights)
  testers APP                for the Mac way, before Xcode's export sends the app; `send` and `upload` ask the same by themselves: an
                             app that holds the address of the inbox (E30-162) goes to Apple only while the app has exactly one
                             internal tester. Reads, and prints the number alone

The probe Fuchs allowed on 24.12.2026 ("Ja, testen"): one distribution certificate with its profile and one internal build.
linux-upload.yml runs it, by hand and on main only. Each command does what the ones before it do not, then `sign` as above and:

  source                     for the job without secrets: the commit of the build the probe repeats, whether the archive comes from
                             mac-proof.yml on main, and that no run of testflight.yml is under way (GitHub only)
  quiet                      for the job without secrets: that no run of testflight.yml is under way (GitHub only)
  check                      only reads: may the key make a certificate, how many there are, the newest build and its rights, and
                             every probe there is, compared with its build from Xcode; what became of the last five uploads,
                             with Apple's reasons (a build Apple refuses never shows up among the builds); how many internal
                             testers there are
  certificate                the distribution certificate for our own private key and a profile with it; what exists is taken
  profile                    our profiles anew, the app's and the extension's, for the same certificate, when one does not give what its
                             identifier may do now: the right of E30-176 (Fuchs 28.12.2026: "Ja, einbauen") and the shared folder. A
                             capability switched on at Apple makes the profiles of the identifier invalid, and a profile is never changed,
                             only made again under its name
  widget [--make]            what the one extension needs at Apple (E30-181; Fuchs 28.12.2026: "Ja, dann Test auf meinem iPhone"): its
                             identifier and one profile for it. Without --make it only reads and says what is missing. With it, what is
                             missing is made, one attempt each; anything there that is not as it must be stops, nothing is changed
  upload IPA                 to App Store Connect, waits for Apple's answer, compares the build with the newest one from Xcode

Signed is the app, with the one extension of EXTENSION or without it. Any other program inside stops it: at Apple each would be one more
identifier. The file is always for internal testers only, so no extension gets to testers this way (the Mac way takes none: app_right.py).

Never here: revoking or deleting a certificate, or any profile but our own two in the step profile. The number of a build is the run
number of testflight.yml, a whole number. The number of a probe is <newest build>.<n>, so the two never meet, and the next real build
is always newer. One probe is all there is: once Apple has taken one, `upload` stops.

Nothing private is printed: the team, the names in the certificate and the ids are taken out of every line (`say`).
Environment: KEY_ID, ISSUER_ID, KEY_PATH (App Store Connect), DISTRIBUTION_KEY_PATH (our private key, PEM), RCODESIGN, GITHUB_OUTPUT.
"""
from __future__ import annotations

import argparse
import base64
import datetime
import hashlib
import http.client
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
import owner_build  # noqa: E402
import upload_approval  # noqa: E402
from archive_check import xcode_problems  # noqa: E402
from pick_simulator import pins  # noqa: E402
from testflight_notes import token  # noqa: E402

API = "https://api.appstoreconnect.apple.com/v1"
BUNDLE = "app.albumist.ios"
PROFILE = "Albumist Linux upload (A221)"
# The one extension there may be (E30-203: the sun widget, for now only in Fuchs' builds): where it lies in the app, its
# identifier with the name Apple shows for it (letters, digits and spaces), and its own profile. App/project.yml, target AlbumistWidget.
EXTENSION = "PlugIns/AlbumistWidget.appex"
EXTENSION_POINT = "com.apple.widgetkit-extension"
WIDGET, WIDGET_NAME = "app.albumist.ios.widget", "Albumist Widget"
WIDGET_PROFILE = "Albumist Linux upload widget (A213)"
PROGRAMS = (".app", ".appex", ".xpc", ".framework", ".dylib")  # a folder or a file of this name is a program of its own, also an empty one
NUMBER = re.compile(r"([1-9]\d*)\.([1-9]\d*)")  # a probe
WHOLE = re.compile(r"[1-9]\d*")  # a build of testflight.yml
RELEASED_SDK = re.compile(r"\d+[A-Z]\d+")  # "24C61"; a beta's ends in a small letter
COMMIT = re.compile(r"[0-9a-f]{40}")
APPLE_ROOT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "apple-root-ca.pem")
# The rights the app asks for by itself (App/project.yml, CODE_SIGN_ENTITLEMENTS); without the file it has none.
SIGNING = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "App", "Signing")
RIGHTS_FILE, WIDGET_RIGHTS_FILE = os.path.join(SIGNING, "Albumist.entitlements"), os.path.join(SIGNING, "AlbumistWidget.entitlements")
# The one right Fuchs allowed to switch on at Apple (E30-176): app_right.py has Xcode do it, and the step profile asks for it.
SWITCHED_ON = {"com.apple.developer.background-tasks.continued-processing.inference": True}
# The folder the app and its widget share (E30-178, E30-181): the widget sees only what the app lays into it. App Store Connect's interface (4.6.1)
# knows the capability and neither makes a folder nor gives it to an identifier, so Fuchs does both on Apple's website, for both identifiers.
GROUPS, GROUP, CAPABILITY = "com.apple.security.application-groups", "group.app.albumist.ios", "APP_GROUPS"
# All that a program may ask for, and exactly so; whatever else stands in its file stops the build on every way.
MAY_ASK = {BUNDLE: {**SWITCHED_ON, GROUPS: [GROUP]}, WIDGET: {GROUPS: [GROUP]}}
# What Xcode gives an App Store build of an app without rights of its own.
RIGHTS = ("application-identifier", "com.apple.developer.team-identifier", "get-task-allow", "beta-reports-active")
MACHO = (b"\xcf\xfa\xed\xfe", b"\xce\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf")  # 64 and 32 bit, universal
INTERNAL_KEY = "TFInternalTestingOnly"
UPLOAD_MINUTES, BUILD_MINUTES, POLL = 30, 30, 20
ARRIVE_MINUTES = 10  # after the last step of an upload: until Apple says that it has the file
AT_APPLE = ("PROCESSING", "COMPLETE")  # the states of an upload Apple has; before them AWAITING_UPLOAD, and FAILED
# No answer, half an answer, or one that is no JSON: whatever was asked may have happened.
NO_ANSWER = (OSError, http.client.HTTPException, ValueError)
_private: dict[str, str] = {}


class Stop(Exception):
    """Something is not as it must be; nothing was sent after it."""


class There(Stop):
    """Nothing may be sent, on any way: Apple has a build of this number or a newer one, or the build is not for Fuchs alone."""


class Unclear(Stop):
    """Apple gave no answer: a write may have happened, and a question may be asked again."""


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


def reasons(error: urllib.error.HTTPError) -> str:
    """Apple's reasons for a refusal. Its sentences may name people: they are printed only when we know whose name to take out
    (a certificate told it, read_certificate); without one the code must do."""
    known = "<name>" in _private.values()
    try:
        errors = json.loads(error.read())["errors"]
        return "; ".join(str(e.get("code")) + (f": {e.get('detail') or e.get('title')}" if known else "") for e in errors)[:600]
    except (*NO_ANSWER, KeyError, TypeError, AttributeError):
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
            trouble = f"{method} {path.split('/')[0]}: HTTP {error.code}, {reasons(error)}"
            if error.code < 500 and error.code != 429:
                raise Stop(trouble) from None
        except NO_ANSWER as error:
            trouble = f"{method} {path.split('/')[0]}: {type(error).__name__}"
    raise Unclear(trouble)


def pages(path: str, **params) -> list[dict]:
    """Every entry of a list. One page holds 200; more than that is more than this account can have."""
    return one_page(path, limit="200", **params)


def one_page(path: str, **params) -> list[dict]:
    """A list that has to come on one page."""
    found = call("GET", path, **params)
    if (found.get("links") or {}).get("next"):
        raise Stop(f"{path.split('/')[0]}: more entries than one page holds")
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
    number = more.get("filter[version]")  # compared here too: nothing rests on Apple's filter being exact
    return [{"id": b["id"], **b["attributes"], "bundles": [
        bundles[r["id"]] for r in ((b.get("relationships") or {}).get("buildBundles") or {}).get("data") or []
        if r["id"] in bundles]} for b in found["data"] if number in (None, b["attributes"]["version"])]


def newest(app: str, valid: bool = False) -> dict:
    """The newest build of testflight.yml: a whole number. `valid`: the newest one Apple accepted (a refused one, or one still being
    read, says nothing that could be compared)."""
    whole = [b for b in builds(app) if WHOLE.fullmatch(b["version"]) and (not valid or b["processingState"] == "VALID")]
    if not whole:
        raise Stop("no build from testflight.yml among the last 20")
    return max(whole, key=lambda b: int(b["version"]))


def plain(rights: dict) -> dict:
    """Rights as text, however they were written: Apple's interface says "true" where a property list has a truth value."""
    return {k: str(v).lower() if str(v) in ("True", "False") else str(v) for k, v in sorted(rights.items())}


def allowed(bundle: str, key: str, value) -> bool:
    """Whether this program may ask for this right, word for word (1 is not true)."""
    wanted = MAY_ASK[bundle].get(key)
    return wanted is not None and type(value) is type(wanted) and value == wanted


def own_rights(bundle: str = BUNDLE) -> dict:
    """The rights in the program's own entitlements file, {} without one."""
    path = RIGHTS_FILE if bundle == BUNDLE else WIDGET_RIGHTS_FILE
    if not os.path.exists(path):
        return {}
    rights = plistlib.loads(ios_signature.read(path))
    if odd := [key for key, value in rights.items() if not allowed(bundle, key, value)]:
        raise Stop(f"the right {odd[0]} of {bundle} cannot be given here")
    return rights


def gives(given, wanted) -> bool:
    """A profile names every folder of its identifier, a program only the one it uses."""
    return set(wanted) <= set(given) if isinstance(wanted, list) and isinstance(given, list) else given == wanted


def says(told_by_apple: str | None, wanted) -> bool:
    """Whether what Apple read in a build (as `plain` gives it) holds this right. How Apple writes a list is not known: each entry counts where
    it stands whole."""
    if isinstance(wanted, list):
        return all(re.search(rf"(?<![\w.-]){re.escape(entry)}(?![\w.-])", told_by_apple or "") for entry in wanted)
    return told_by_apple == plain({"": wanted})[""]


def probes(app: str) -> list[dict]:
    """The builds that came this way."""
    return [b for b in builds(app, limit="200") if NUMBER.fullmatch(b["version"])]


def uploads(app: str) -> list[dict]:
    """What was sent, newest first: here a build stands at once, among `builds` only minutes later, and never if Apple refused it."""
    return call("GET", f"apps/{app}/buildUploads", **{"sort": "-uploadedDate", "limit": "200",
                                                      "fields[buildUploads]": "cfBundleVersion,state"})["data"]


def internal_testers(app: str) -> int:
    """How many people can get a build for internal testers only: whoever is in an internal group, each counted once. By their ids; no name
    or address is asked for. A group counts unless Apple says that it is not internal and does not get every build by itself."""
    try:
        groups = [g["id"] for g in complete("betaGroups", **{"filter[app]": app, "fields[betaGroups]": "isInternalGroup,hasAccessToAllBuilds"})
                  if g["attributes"]["isInternalGroup"] is not False or g["attributes"].get("hasAccessToAllBuilds")]
        return len({t["id"] for group in groups for t in complete(f"betaGroups/{group}/relationships/betaTesters")})
    except (KeyError, TypeError, AttributeError) as error:
        raise Stop(f"betaGroups: an answer nobody can read ({type(error).__name__})") from None


def complete(path: str, **params) -> list[dict]:
    """`pages`, where a missing entry would let something out: each has its id, and there are as many as Apple says."""
    found = call("GET", path, limit="200", **params)
    entries, said = found["data"], ((found.get("meta") or {}).get("paging") or {}).get("total", len(found["data"]))
    if (found.get("links") or {}).get("next") or said != len(entries) or not all(isinstance(e["id"], str) and e["id"] for e in entries):
        raise Stop(f"{path.split('/')[0]}: not the whole list")
    return entries


def only_one_tester(app: str) -> None:
    """Before an app that sends its report (E30-162, promised to Fuchs: only his own builds do) goes to Apple: exactly one internal
    tester. Without an answer nothing is sent either, and no other way may send it."""
    try:
        count = internal_testers(app)
    except Stop as problem:
        raise There(f"this app sends its report, and Apple does not say how many internal testers it has ({problem}): nothing was sent") from problem
    if count != 1:
        help = "Take the others out of" if count else "Put Fuchs into one of"
        raise There(f"this app sends its report, so exactly one internal tester may get it, and there are {count}: nothing was sent. {help} the "
                    "internal groups in App Store Connect, then re-run the failed jobs; without the secret OWNER_INBOX a build only offers „Teilen“")
    summary("- this app sends its report, and there is exactly one internal tester")


def testers(app: str) -> None:
    """`only_one_tester` for the finished app of an archive."""
    try:
        sends = owner_build.KEY in owner_build.read_info(app)
    except (owner_build.Problem, ValueError, OSError) as problem:
        raise Stop(f"the app cannot be read: {problem}") from problem
    if sends:
        only_one_tester(app_id())
    else:
        summary("- this app sends nothing: nobody asks for its testers")


def say_details(state: dict) -> None:
    for kind in ("errors", "warnings", "infos"):
        for detail in state.get(kind) or []:
            summary(f"- Apple, {kind}: {detail.get('code')}: {detail.get('description')}")


def at_apple(build: dict, bundle: str) -> dict:
    """The rights Apple read in one program of a build, without the names of the program in them. Apple lists rights by program, and where it puts an
    extension's (beside the app's, or in an entry of its own) is not known: only the identifier in them counts, whichever comes last."""
    rights = {}
    for entry in build["bundles"]:
        for given in (entry.get("entitlements") or {}).values():
            if str((given or {}).get("application-identifier")).endswith(f".{bundle}"):
                rights.update(given)
    return plain(rights)


def facts(build: dict) -> dict:
    """What must be the same in a build from Xcode and in ours."""
    main = [b for b in build["bundles"] if b.get("bundleId") == BUNDLE]
    if len(main) != 1:
        return {}
    rest = {k: sorted(v) if isinstance(v, list) else v for k, v in main[0].items() if k not in ("bundleId", "entitlements")}
    return {"rights": at_apple(build, BUNDLE), **rest, "audience": build.get("buildAudienceType")}


def like_xcode(app: str, symbols: bool, last: dict) -> None:
    """Before anything is sent: the signed app says of itself what Apple read in the newest build from Xcode. What Apple does not
    tell about that build is not known to be the same, so it stops too."""
    number, xcode = last["version"], facts(last)
    if last["processingState"] != "VALID" or not xcode.get("rights"):
        raise Stop(f"build {number} is {last['processingState']}, and Apple names no rights for it yet: nothing to compare with")
    info = plistlib.loads(ios_signature.read(os.path.join(app, "Info.plist")))
    if problems := xcode_problems(info, pins()["xcode"]):
        raise Stop(problems[0])
    signed = ios_signature.Signature(ios_signature.read(os.path.join(app, info["CFBundleExecutable"]))).entitlements
    theirs, asked = xcode["rights"], MAY_ASK[BUNDLE]
    # What the app asks for by itself may be new or gone since that build: its file decides, and sign_app has read that the signature holds just that.
    # Without this the first build with a new right could go up on no way once the app has an extension. Every other right must be the same.
    xcode = {**xcode, "rights": {key: value for key, value in theirs.items() if key not in asked}}
    mine = {"rights": plain({key: value for key, value in signed.items() if key not in asked}),
            "minimumOsVersion": info.get("MinimumOSVersion"), "sdkBuild": info.get("DTSDKBuild"),
            "platformBuild": info.get("DTPlatformBuild"), "includesSymbols": symbols}
    different = [key for key in mine if mine[key] != xcode.get(key)]
    another = [key for key in different if key in ("sdkBuild", "platformBuild")]
    wrong = wrong_sdk(app, info, xcode) if another else None
    if another and not wrong:
        different = [key for key in different if key not in another]
    if different:
        raise Stop("; ".join(f"{key}: build {number} {told(xcode.get(key))}, ours {told(mine[key])}" for key in different) + (f" ({wrong})" if wrong else ""))
    if another:
        summary(f"::notice title=Another Xcode::build {number} came from SDK {xcode['sdkBuild']}, this one from {mine['sdkBuild']}, with the pinned Xcode "
                f"{info['DTXcodeBuild']}. The app holds an extension, so no Mac builds it first; Apple's answer is the proof")
    for key, value in asked.items():
        if key in signed and not says(theirs.get(key), value):
            summary(f"::notice title=A new right::{key}: build {number} did not have it, this one asks for it")
        elif key not in signed and key in theirs:
            summary(f"::warning title=A right is gone::{key}: build {number} had it, this one does not ask for it any more")
    summary(f"- as build {number}: the {len(mine['rights'])} rights that are not the app's own, no other one, minimum iOS, "
            + ("" if another else "SDK, ") + "symbols")


def wrong_sdk(app: str, info: dict, last: dict) -> str | None:
    """Why another SDK than the newest build's stops this one, None when it may go up: the app is of the pinned Xcode (`like_xcode` has compared
    its number), its extension too, and their SDK, a release and no beta, is for the iOS that .github/toolchain.json names. Only for an app with an
    extension: without one a Mac builds the first app of a new Xcode, and the next is compared with that. With one no Mac is asked (app_right.py,
    no-extension): it could go up on no way."""
    folder = extension_of(app)
    if not folder:
        return "without an extension a Mac builds the first app of another Xcode"
    sdk, extension, ios = str(info.get("DTSDKBuild")), info_in(folder), pins()["runtime"]["version"]
    if not RELEASED_SDK.fullmatch(sdk) or info.get("DTPlatformBuild") != sdk:
        return "that is no SDK of a released Xcode"
    # A simulator may be of 27.3.1 while the SDK stays that of 27.3.
    if str(info.get("DTPlatformVersion")).split(".")[:2] != ios.split(".")[:2]:
        return f"its SDK is for iOS {info.get('DTPlatformVersion')}, .github/toolchain.json names {ios}"
    if [extension.get(key) for key in ("DTXcodeBuild", "DTSDKBuild")] != [info["DTXcodeBuild"], sdk]:
        return "the extension comes from another Xcode than the app"
    return None if last.get("sdkBuild") and last.get("platformBuild") else "Apple does not say what that build came from"


def told(value) -> str:
    return json.dumps(value, ensure_ascii=False)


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


def ends(entry: dict) -> datetime.datetime:
    return datetime.datetime.fromisoformat(entry["attributes"]["expirationDate"].replace("Z", "+00:00"))


def ours(public: bytes, listed: list[dict]) -> dict | None:
    """The certificate made for our key, if Apple has one that still holds."""
    for entry in listed:
        if entry["attributes"]["certificateType"] == "DISTRIBUTION" and read_certificate(entry)[1] == public:
            if ends(entry) < datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(days=1):
                raise Stop("the certificate for this key has ended")
            return entry
    return None


def identifiers(bundle: str) -> list[dict]:
    """What Apple has under exactly this identifier: one entry, or none. The filter also finds longer ones."""
    found = pages("bundleIds", **{"filter[identifier]": bundle, "fields[bundleIds]": "identifier,platform,seedId"})
    exact = [b for b in found if b["attributes"]["identifier"] == bundle]
    for entry in exact:
        hide(entry["attributes"].get("seedId"), "team")
    return exact


def apps_identifier() -> dict:
    exact = identifiers(BUNDLE)
    if len(exact) != 1:
        raise Stop(f"{len(exact)} identifiers {BUNDLE}")
    return exact[0]


def own_profiles(name: str = PROFILE) -> list[dict]:
    return [p for p in pages("profiles", **{"filter[name]": name, "include": "certificates"}) if p["attributes"]["name"] == name]


def own_profile(certificate: str, name: str = PROFILE) -> dict | None:
    """Our profile: by its name, for our certificate alone, active."""
    found = own_profiles(name)
    for profile in found:
        held = [c["id"] for c in profile["relationships"]["certificates"].get("data") or []]
        if (profile["attributes"]["profileState"] == "ACTIVE" and profile["attributes"]["profileType"] == "IOS_APP_STORE"
                and held == [certificate]):
            return profile
    if found:
        states = sorted({profile["attributes"]["profileState"] for profile in found} - {"ACTIVE"})
        raise Stop(f"a profile named {name!r} is there, but " + (
            f"it is {states[0]}: linux-upload.yml, step profile, makes it anew" if states else "not one for this certificate"))
    return None


def make_profile(certificate: str, name: str = PROFILE, identifier: str | None = None) -> dict:
    """Apple's answer: the new profile. `identifier`: Apple's id of what it is for, the app without it."""
    return call("POST", "profiles", {"data": {"type": "profiles", "attributes": {"name": name, "profileType": "IOS_APP_STORE"},
                                       "relationships": {
                                           "bundleId": {"data": {"type": "bundleIds", "id": identifier or apps_identifier()["id"]}},
                                           "certificates": {"data": [{"type": "certificates", "id": certificate}]}}}})["data"]


def contents(profile: bytes) -> dict:
    return plistlib.loads(openssl("cms", "-verify", "-noverify", "-inform", "DER", data=profile))


def lacks(profile: dict, wanted: dict, bundle: str) -> list[str]:
    """The rights of `wanted` that this profile of Apple's list does not give; first of all that it is for this program."""
    given = contents(base64.b64decode(profile["attributes"]["profileContent"]))["Entitlements"]
    other = [] if str(given.get("application-identifier")).endswith(f".{bundle}") else ["application-identifier"]
    return other + [key for key, value in wanted.items() if not gives(given.get(key), value)]


def folder_on(identifier: dict) -> bool:
    """Whether the capability of the shared folder is switched on for it. Which folder it is only the profile says. This one list takes no
    `limit`: HTTP 400 (run 52556849642, 29.12.2026)."""
    return CAPABILITY in {c["attributes"].get("capabilityType") for c in one_page(f"bundleIds/{identifier['id']}/bundleIdCapabilities")}


def profile_wants(bundle: str, identifier: dict) -> dict:
    """What our profile for this identifier must give as things are at Apple: before Fuchs was on the website, no folder."""
    return {key: value for key, value in MAY_ASK[bundle].items() if key != GROUPS or folder_on(identifier)}


def renew_profile() -> None:
    """Our profiles again, with what their identifiers may do now: the app's, and the extension's once Apple knows it. A change on Apple's website
    makes a profile invalid. For the certificate that is there: none is made here, and a profile that is not wholly ours stays. Between the
    deletion and the new one there is no profile: then no build goes up from Linux, and this step run again makes it."""
    _, public = own_key()
    mine = ours(public, certificates())
    if mine is None:
        raise Stop("no certificate for this key: a new profile would be of no use")
    programs = [(BUNDLE, PROFILE, apps_identifier())]
    if there := identifiers(WIDGET):
        if len(there) > 1:
            raise Stop(f"{len(there)} identifiers {WIDGET}: nothing was changed")
        right_identifier(there[0], programs[0][2]["attributes"].get("seedId"))
        programs.append((WIDGET, WIDGET_PROFILE, there[0]))
    # Asked for both before anything is deleted.
    todo = [(bundle, name, identifier, profile_wants(bundle, identifier), renewable(mine["id"], name)) for bundle, name, identifier in programs]
    missing = []  # said at the end: with one of the two profiles invalid no build goes up at all, also none that needs nothing new
    for bundle, name, identifier, wanted, there in todo:
        what = "profile" if bundle == BUNDLE else "profile of the widget"
        rights = ("it gives " + (" and ".join("the folder " + GROUP if key == GROUPS else "the right" for key in wanted) or "no right of its own")
                  + ("" if GROUPS in wanted else f"; the shared folder is not on for {bundle} at Apple"))
        if there and there["attributes"]["profileState"] == "ACTIVE" and not lacks(there, wanted, bundle):
            summary(f"- {what}: there already, and {rights}")
            continue
        if there:
            call("DELETE", f"profiles/{there['id']}")
            summary(f"- {what}: the one before ({there['attributes']['profileState']}) is gone")
        make_profile(mine["id"], name, identifier["id"])
        fresh = own_profile(mine["id"], name)
        if fresh is None:
            missing.append(f"Apple does not show the new {what} yet: run this step again")
        elif lost := lacks(fresh, wanted, bundle):
            missing.append(f"the new {what} does not give {lost[0]}: " + (
                f"the folder {GROUP} is not assigned to {bundle} on Apple's website" if lost[0] == GROUPS else
                f"it is not switched on for {bundle} at Apple. Builds without this right go on as before" if lost[0] in wanted else
                f"it is not for {bundle}"))
        else:
            summary(f"- {what}: made anew, and {rights}")
    if len({GROUPS in wanted for _, _, _, wanted, _ in todo}) > 1:
        missing.append(f"App Groups is on for only one of {BUNDLE} and {WIDGET} on Apple's website: the widget would stay empty")
    if missing:
        raise Stop("; ".join(missing))


def renewable(certificate: str, name: str) -> dict | None:
    """The one profile of this name, None without one. One that is not wholly ours stops everything."""
    there = own_profiles(name)
    for profile in there:
        held = [c["id"] for c in profile["relationships"]["certificates"].get("data") or []]
        if len(there) > 1 or held != [certificate] or profile["attributes"]["profileType"] != "IOS_APP_STORE":
            raise Stop(f"a profile named {name!r} is there that is not ours alone: nothing was changed")
    return there[0] if there else None


def make_certificate() -> None:
    path, public = own_key()
    listed = certificates()
    mine = ours(public, listed)
    if mine is None:
        # One certificate is all this probe may make. A profile of ours, or a certificate made in the last month (they run a year),
        # says that one was made already: then the key is another one than before, and that is for Fuchs to put right.
        if own_profiles():
            raise Stop(f"a profile named {PROFILE!r} is there, but no certificate for this key: is it another key than before?")
        recent = datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(days=335)
        if any(entry["attributes"]["certificateType"] == "DISTRIBUTION" and ends(entry) > recent for entry in listed):
            raise Stop("a distribution certificate younger than a month is there, but not for this key: is it another key than before?")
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
    make_profile(mine["id"])
    summary("- profile: made")


def widget_at_apple(make: bool) -> None:
    """The extension's identifier and its one profile, E30-181. What is there already must be right and stays as it is: nothing here changes
    or deletes, and no right is switched on, so the extension gets only what every App Store build has. All that can stop it is asked before
    anything is made. A question without a clear answer counts as not done: the next look says what Apple has."""
    _, public = own_key()
    mine = ours(public, certificates())
    if mine is None:
        raise Stop("no certificate for this key: a profile would be of no use")
    team, before = apps_identifier()["attributes"].get("seedId"), apps_profiles()
    if not team or [state for _, state in before] != ["ACTIVE"]:
        raise Stop(f"the app's own profile is {', '.join(state for _, state in before) or 'missing'} and its team {'known' if team else 'unknown'}: "
                   "that comes first (step check), nothing was made")
    if len(own_profiles(WIDGET_PROFILE)) > 1:
        raise Stop(f"more than one profile named {WIDGET_PROFILE!r}: nothing was made")
    there, profile = identifiers(WIDGET), own_profile(mine["id"], WIDGET_PROFILE)
    if len(there) > 1 or (profile and not there):
        raise Stop(f"{len(there)} identifiers {WIDGET} and {'a' if profile else 'no'} profile for it: nothing was made")
    for entry in there:
        right_identifier(entry, team)
    if profile:
        right_profile(profile)
    summary(f"- identifier {WIDGET}: " + ("there already" if there else f"missing; to be made as {WIDGET_NAME!r}, for iOS, no right switched on"))
    summary(f"- profile {WIDGET_PROFILE!r}: " + ("there already" if profile else "missing; to be made for this identifier and our one certificate"))
    if not make:
        summary("- only looked: nothing was made or changed" + ("" if profile else "; the step widget makes what is missing"))
        return
    if not there:
        there = [call("POST", "bundleIds", {"data": {"type": "bundleIds", "attributes": {
            "identifier": WIDGET, "name": WIDGET_NAME, "platform": "IOS"}}})["data"]]
        right_identifier(there[0], team)
        summary("- identifier: made")
    if not profile:
        right_profile(make_profile(mine["id"], WIDGET_PROFILE, there[0]["id"]))
        summary("- profile: made, and it gives exactly the rights of an App Store build")
    if apps_profiles() != before:
        raise Stop("the app's own profile is not as it was before this step: look at it before the next build")
    summary("- the app's own profile: as before")


def apps_profiles() -> list[tuple[str, str]]:
    return sorted((p["id"], p["attributes"]["profileState"]) for p in own_profiles())


def right_identifier(entry: dict, team: str | None) -> None:
    """Of the app's own team, and for iOS ("UNIVERSAL" is what Apple says of an identifier for every platform)."""
    attributes = entry["attributes"]
    if attributes["identifier"] != WIDGET or attributes.get("platform") not in ("IOS", "UNIVERSAL") or attributes.get("seedId") != team:
        raise Stop(f"the identifier {WIDGET} at Apple is not for iOS and the app's own team: look at it before anything else")


def right_profile(profile: dict) -> None:
    rights_of(contents(base64.b64decode(profile["attributes"]["profileContent"])), WIDGET)


def check() -> None:
    app = app_id()
    kinds: dict[str, int] = {}
    listed = certificates()
    for entry in listed:
        read_certificate(entry)
        kinds[entry["attributes"]["certificateType"]] = kinds.get(entry["attributes"]["certificateType"], 0) + 1
    summary("- certificates at Apple: " + (", ".join(f"{n} {kind}" for kind, n in sorted(kinds.items())) or "none"))
    identifier = apps_identifier()
    last = newest(app)
    summary(f"- newest build {last['version']}: {last['processingState']}, " + told(facts(last)))
    try:
        summary(f"- internal testers: {internal_testers(app)}")
    except Stop as problem:
        summary(f"- internal testers: {problem}")
    try:
        _, public = own_key()
        summary("- distribution key: there, " + ("its certificate too" if ours(public, listed) else "no certificate for it yet"))
    except Stop as problem:
        summary(f"- distribution key: {problem}")
    for profile in own_profiles():
        state = profile["attributes"]["profileState"]
        if state != "ACTIVE":  # Apple may leave its content out then
            summary(f"- our profile: {state}, the step profile makes it anew")
            continue
        lost = lacks(profile, SWITCHED_ON, BUNDLE)
        summary(f"- our profile: {state}, " + (f"without {lost[0]}" if lost else "with the right of E30-176")
                + (f" and the folder {GROUP}" if not lacks(profile, {GROUPS: [GROUP]}, BUNDLE) else ""))
    widget = identifiers(WIDGET)
    try:  # which folder it is only the profiles say
        summary("- App Groups (the shared folder): " + ", ".join(f"{'on' if folder_on(i) else 'not on'} for {i['attributes']['identifier']}"
                                                                 for i in (identifier, *widget)))
    except Stop as problem:
        summary(f"- App Groups (the shared folder): {problem}")
    states = [p["attributes"]["profileState"] + (f" with the folder {GROUP}" if p["attributes"]["profileState"] == "ACTIVE"
                                                 and not lacks(p, {GROUPS: [GROUP]}, WIDGET) else "") for p in own_profiles(WIDGET_PROFILE)]
    summary(f"- extension: {len(widget)} identifiers {WIDGET}, its profile {', '.join(states) or 'missing'}")
    for sent in uploads(app)[:5]:
        state = sent["attributes"]["state"]
        summary(f"- upload of build {sent['attributes']['cfBundleVersion']}: {state['state']}")
        say_details(state)
    known = {b["version"]: b for b in builds(app, limit="200")}
    for probe in probes(app):
        summary(f"- probe {probe['version']}: {probe['processingState']}, audience {probe.get('buildAudienceType')}")
        if probe["processingState"] == "VALID":
            old = NUMBER.fullmatch(probe["version"])[1]
            compare(facts(known[old]) if old in known else {}, facts(probe), old, probe["version"])


# Signing

def rights_of(profile: dict, bundle: str = BUNDLE) -> dict:
    """The rights a program gets, out of its profile: Xcode's four and the ones it asks for, nothing it does not use."""
    given, wanted = profile["Entitlements"], own_rights(bundle)
    team = profile["TeamIdentifier"][0]
    hide(team, "team")
    if lost := [key for key, value in wanted.items() if not gives(given.get(key), value)]:
        raise Stop(f"the profile does not give {lost[0]}, which {'the app' if bundle == BUNDLE else 'the widget'} asks for ("
                   + (f"Apple's website: {GROUP} for {bundle}, then linux-upload.yml, step profile)" if lost[0] == GROUPS else
                      "linux-upload.yml, step capability)"))
    rights = {**{key: given[key] for key in RIGHTS if key in given}, **wanted}
    expected = {"application-identifier": f"{profile['ApplicationIdentifierPrefix'][0]}.{bundle}",
                "com.apple.developer.team-identifier": team, "get-task-allow": False, "beta-reports-active": True, **wanted}
    if rights != expected:
        raise Stop("the profile does not give exactly the rights of an App Store build")
    return rights


def write_info(app: str, number: str, commit: str) -> str:
    """Number, commit and the lock for outside testers into the Info.plist; everything else stays. Returns the version."""
    before = info_in(app)
    if before["CFBundleIdentifier"] != BUNDLE or before.get("AlbumistCommit") != "unsigned" or INTERNAL_KEY in before:
        raise Stop("this is not the app of an unsigned archive")
    # The extension bears the app's number, or Apple refuses the build. Until here both have the archive's placeholder.
    inside = extension_of(app)
    write_plist(app, {**before, "CFBundleVersion": number, "AlbumistCommit": commit, INTERNAL_KEY: True})
    if inside:
        write_plist(inside, {**info_in(inside), "CFBundleVersion": number})
    return before["CFBundleShortVersionString"]


def info_in(program: str) -> dict:
    return plistlib.loads(ios_signature.read(os.path.join(program, "Info.plist")))


def write_plist(program: str, info: dict) -> None:
    with open(os.path.join(program, "Info.plist"), "wb") as f:
        plistlib.dump(info, f, fmt=plistlib.FMT_BINARY, sort_keys=False)


def extension_of(app: str) -> str | None:
    """The folder of the one extension an app may hold, None in an app that is one program. Whatever else is a program of its own stops
    here, by its content or by its name, also an empty one; so does this extension when it is not the one of App/project.yml."""
    folder = os.path.join(app, EXTENSION)
    there = os.path.isdir(folder)
    try:
        info = info_in(folder) if there else {}
        own = [f"{EXTENSION}/{info['CFBundleExecutable']}"] if there else []
        point = info["NSExtension"]["NSExtensionPointIdentifier"] if there else None
    except (OSError, ValueError, KeyError, TypeError) as problem:
        raise Stop(f"{EXTENSION} is no extension: {type(problem).__name__}") from None
    code = nested_code(app)
    named = [os.path.relpath(os.path.join(at, name), app) for at, folders, names in os.walk(app) for name in folders + names
             if name.lower().endswith(PROGRAMS)]
    if odd := sorted(set(code) - set(own)) + sorted(set(named) - {EXTENSION}):
        raise Stop(f"{odd[0]} would need a signature of its own; only the app and its one extension {EXTENSION} are signed here")
    if not there:
        return None
    if own != code:
        raise Stop(f"{EXTENSION} holds no program")
    apps = info_in(app)
    for what, found, wanted in (("identifier", info.get("CFBundleIdentifier"), WIDGET), ("kind", point, EXTENSION_POINT),
                                *((key, info.get(key), apps[key]) for key in ("CFBundleShortVersionString", "CFBundleVersion"))):
        if found != wanted:
            raise Stop(f"{EXTENSION}: its {what} is {found}, not {wanted}")
    return folder


def own_build(app: str) -> None:
    """The app of an archive for Fuchs alone holds the big self-test (E30-162) and gets the address of its inbox, before the signature
    seals both. An archive without it is not his build: then a Mac builds."""
    try:
        for said in (owner_build.stamp(app, "small", os.environ.get("OWNER_INBOX", "")), owner_build.check(app, "small")):
            summary(said if said.startswith("::") else f"- {said}")
    except owner_build.Problem as problem:
        raise Stop(f"big self-test: {problem}") from problem


def nested_code(app: str) -> list[str]:
    """Programs beside the app's own: extensions, frameworks, libraries. Each would need its own signature, some a profile."""
    executable = info_in(app)["CFBundleExecutable"]
    found = []
    for folder, _, names in os.walk(app):
        for name in names:
            path = os.path.relpath(os.path.join(folder, name), app)
            with open(os.path.join(app, path), "rb") as f:
                if f.read(4) in MACHO and path != executable:
                    found.append(path)
    return sorted(found)


def sign_app(app: str, key: str, certificate: bytes, profile: bytes, root: str, chain: bytes = b"", widget: bytes | None = None) -> None:
    """Profile in, signed, and read again by our own reader against `root`. The extension comes first, with its own profile (`widget`): the
    app's signature seals it file by file. rcodesign knows Apple's certificates between the two by itself; `chain` (PEM) names others (the
    tests' own)."""
    inside = extension_of(app)
    if inside and not widget:
        raise Stop(f"{EXTENSION} is in the app and needs a profile of its own (linux-upload.yml, step widget)")
    programs = ([(inside, widget, rights_of(contents(widget), WIDGET))] if inside else []) + [(app, profile, rights_of(contents(profile), BUNDLE))]
    teams = {rights["com.apple.developer.team-identifier"] for _, _, rights in programs}
    if len(teams) != 1:
        raise Stop("the two profiles are of two teams")
    if len({GROUPS in rights for _, _, rights in programs}) != 1:
        raise Stop(f"only one of the app and its extension asks for the folder {GROUP}: the widget would stay empty")
    for program, its_profile, _ in programs:
        with open(os.path.join(program, "embedded.mobileprovision"), "wb") as f:
            f.write(its_profile)
    with tempfile.TemporaryDirectory() as folder:
        # Key and certificate in one PEM file: with the certificate apart rcodesign 0.29 leaves it out of the signature.
        both, wanted = os.path.join(folder, "both.pem"), os.path.join(folder, "rights.plist")
        with open(os.open(both, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "wb") as f:
            f.write(openssl("pkcs8", "-topk8", "-nocrypt", "-in", key) + openssl("x509", "-inform", "DER", data=certificate) + chain)
        for program, _, rights in programs:
            with open(wanted, "wb") as f:
                plistlib.dump(rights, f)
            # --shallow, as Xcode's export: a package's resource bundle stays plain data, sealed file by file with the app.
            done = subprocess.run([os.environ["RCODESIGN"], "sign", "--shallow", "--pem-file", both, "--entitlements-xml-file", wanted,
                                   "--team-name", rights["com.apple.developer.team-identifier"], "--timestamp-url", "none", program],
                                  capture_output=True, text=True, check=False, env={"PATH": os.environ.get("PATH", os.defpath)})
            if done.returncode:
                raise Stop("rcodesign: " + (done.stderr.strip().splitlines() or ["no reason given"])[-1])
    for program, _, rights in programs:
        name = "" if program == app else f" of {EXTENSION}"
        if problems := ios_signature.problems(program, root):
            raise Stop(f"the signature{name} does not hold: {'; '.join(problems[:5])}")
        signature = ios_signature.Signature(ios_signature.read(os.path.join(program, info_in(program)["CFBundleExecutable"])))
        if signature.entitlements != rights or signature.team != rights["com.apple.developer.team-identifier"]:
            raise Stop(f"the signature{name} gives other rights than the profile")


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
    widget = own_profile(mine["id"], WIDGET_PROFILE) if extension_of(app) else None
    last = newest(app_id(), valid=bool(WHOLE.fullmatch(number)))
    begun = time.monotonic()
    version = write_info(app, number, commit)
    own_build(app)
    sign_app(app, key, read_certificate(mine)[0], base64.b64decode(profile["attributes"]["profileContent"]), APPLE_ROOT,
             widget=base64.b64decode(widget["attributes"]["profileContent"]) if widget else None)
    folder = os.path.join(tree, "Symbols")
    symbols = os.path.isdir(folder) and any(name.endswith(".symbols") for name in os.listdir(folder))
    like_xcode(app, symbols, last)
    parts = ["Payload"] + (["Symbols"] if symbols else [])
    ipa = os.path.abspath(ipa)
    subprocess.run(["zip", "-q", "-r", "-X", ipa, *parts], cwd=tree, check=True)
    summary(f"- signed {version} ({number}){' with ' + EXTENSION if widget else ''} in {time.monotonic() - begun:.0f} s: {os.path.getsize(ipa) / 1e6:.1f} MB, "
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
        except NO_ANSWER as error:
            trouble = type(error).__name__
    raise Stop(f"part at {operation['offset']} not taken: {trouble}")


def whole(operations: list[dict], size: int) -> bool:
    at = 0
    for operation in sorted(operations, key=lambda o: o["offset"]):
        if operation["offset"] != at:
            return False
        at += operation["length"]
    return at == size


def commit(file: str, ipa: str) -> None:
    """Says that every part is there. Apple's description of the interface knows SHA_256 too, but Apple refused it (24.12.2026, run
    51687197306: "is not a valid value for the attribute 'sourceFileChecksums'"), as others found as well. So MD5, and if Apple does not
    take that either, none: it is optional, Apple counts the bytes, and the signature covers the app itself. A refusal commits nothing."""
    with open(ipa, "rb") as f:
        checksum = hashlib.file_digest(f, lambda: hashlib.md5(usedforsecurity=False)).hexdigest()
    step = {"type": "buildUploadFiles", "id": file}
    try:
        call("PATCH", f"buildUploadFiles/{file}", {"data": step | {"attributes": {
            "uploaded": True, "sourceFileChecksums": {"file": {"algorithm": "MD5", "hash": checksum}}}}})
    except Unclear:
        raise
    except Stop as problem:
        say(f"::warning::once more without a checksum: {problem}")
        call("PATCH", f"buildUploadFiles/{file}", {"data": step | {"attributes": {"uploaded": True}}})


def wait(what: str, minutes: float, look) -> dict:
    """Asks `look` until it has an answer (not None). A question that Apple leaves open is asked again like any other."""
    end = time.monotonic() + minutes * 60
    while True:
        try:
            if (found := look()) is not None:
                return found
        except Unclear as problem:
            say(f"- {what}: {problem}; asked again")
        if time.monotonic() > end:
            raise Stop(f"{what}: no final answer from Apple in {minutes:.0f} minutes; the step check "
                       "shows later what became of it")
        time.sleep(POLL)


def deliver(app: str, ipa: str, number: str) -> str:
    """The file to Apple, up to the last step; returns the id of the upload. Stop: Apple has nothing of it and its number is free
    again. Unclear: neither is known. There: it may go to Apple on no way."""
    info = info_of(ipa)
    if info["CFBundleVersion"] != number or info.get(INTERNAL_KEY) is not True:
        raise Stop(f"this file is not build {number} for internal testers only")
    if owner_build.KEY in info:
        only_one_tester(app)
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
        committed = True  # from here on only a clear refusal says that Apple does not have it
        try:
            commit(file["id"], ipa)
        except Unclear as problem:  # the upload's own state, asked for next, says whether it arrived
            say(f"::warning::no clear answer to the last step of the upload: {problem}")
        except Stop:
            committed = False
            raise
    except BaseException as trouble:
        if committed:
            raise
        try:  # an upload Apple never got whole; its number is free again
            call("DELETE", f"buildUploads/{made}")
        except Stop as problem:
            say(f"::warning::the unfinished upload stays at Apple: {problem}")
            raise Unclear(f"{trouble}; the unfinished upload stays at Apple") from trouble
        if isinstance(trouble, Unclear):  # whatever that was, it is gone with its upload
            raise Stop(str(trouble)) from trouble
        raise
    summary(f"- sent {size / 1e6:.1f} MB in {len(operations)} parts, {time.monotonic() - begun:.0f} s")
    return made


def upload_state(made: str) -> dict:
    return call("GET", f"buildUploads/{made}")["data"]["attributes"]["state"]


def valid_there(app: str, number: str) -> bool:
    """Whether Apple lists the build of exactly this number as VALID."""
    return any(b["processingState"] == "VALID" for b in builds(app, **{"filter[version]": number}))


def taken(state: dict) -> None:
    """Apple's last word on an upload: its notes, and red when it refused the build."""
    say_details(state)
    if state["state"] == "FAILED":
        raise Stop("Apple refused the build")


def upload(ipa: str, number: str) -> None:
    """The probe, from its file to a build Apple has accepted."""
    app = app_id()
    last = newest(app)
    if int(NUMBER.fullmatch(number)[1]) != int(last["version"]):
        raise Stop(f"the newest build is {last['version']}; a probe is numbered {last['version']}.n and made from it")
    for sent in uploads(app):
        version, state = sent["attributes"]["cfBundleVersion"], sent["attributes"]["state"]["state"]
        if state in AT_APPLE and WHOLE.fullmatch(version) and int(version) > int(last["version"]):
            raise Stop(f"build {version} is on its way: the probe would be older than the newest build")
        if state in AT_APPLE and NUMBER.fullmatch(version):
            raise Stop(f"the probe {version} was sent already, and one is all there is; the step check shows it")
    if there := [b["version"] for b in probes(app) if b["processingState"] not in ("FAILED", "INVALID") or b["version"] == number]:
        raise Stop(f"the probe {there[0]} is there already, and one is all there is; the step check shows it")
    made = deliver(app, ipa, number)
    begun = time.monotonic()

    def state() -> dict | None:
        now = upload_state(made)
        if now["state"] in ("COMPLETE", "FAILED"):
            return now
        return now | {"state": "COMPLETE"} if valid_there(app, number) else None  # Z773, as in `arrived`; Apple's notes stay

    taken(wait("upload", UPLOAD_MINUTES, state))
    build = processed(app, number, begun)
    compare(facts(last), facts(build), last["version"], number)
    say_what_to_test(build["id"], number, last["version"])


def processed(app: str, number: str, begun: float) -> dict:
    """The build once Apple has read it, VALID."""
    def look() -> dict | None:
        now = builds(app, **{"filter[version]": number})
        return now[0] if now and now[0]["processingState"] != "PROCESSING" else None

    build = wait("build", BUILD_MINUTES, look)
    summary(f"- build {number}: {build['processingState']} after {(time.monotonic() - begun) / 60:.0f} min, audience "
            f"{build.get('buildAudienceType')}")
    if build["processingState"] != "VALID":
        raise Stop("Apple did not accept the build")
    return build


# The builds of testflight.yml

def give(**values) -> None:
    with open(os.environ.get("GITHUB_OUTPUT") or os.devnull, "a", encoding="utf-8") as out:
        out.write("".join(f"{key}={value}\n" for key, value in values.items()))


def send(ipa: str, number: str) -> None:
    """The build to Apple. Its number is this run's own, so whatever Apple has of it an earlier attempt of this run sent, from the
    same commit: a build is not sent again, a refusal is final, and an upload that never got whole is taken away first."""
    app = app_id()
    listed = [(u["attributes"]["cfBundleVersion"], u["attributes"]["state"]["state"], u["id"]) for u in uploads(app)]
    at_apple = [version for version, state, _ in listed if state in AT_APPLE] + [b["version"] for b in builds(app)]
    if number in at_apple:
        summary(f"::warning title=Upload from Linux::Apple has build {number} from an earlier attempt of this run: not sent again")
        give(recovered="true", sent="true")
        return
    if newer := [version for version in at_apple if WHOLE.fullmatch(version) and int(version) > int(number)]:
        raise There(f"Apple has build {newer[0]} already, a newer one: nothing was sent")
    own = [(state, made) for version, state, made in listed if version == number]
    if any(state == "FAILED" for state, _ in own):
        raise There(f"Apple refused build {number} in an earlier attempt: nothing was sent; fix the cause and start a new run")
    for state, made in own:  # an earlier attempt does not know what became of it
        try:
            call("DELETE", f"buildUploads/{made}")
        except Stop as problem:
            raise Unclear(f"an upload of build {number} is still open at Apple ({state}) and could not be taken away: {problem}") from problem
    try:
        made = deliver(app, ipa, number)
    except (There, Unclear):
        raise
    except Stop as problem:  # certainly nothing at Apple: the Mac way may build this number
        summary(f"::warning title=Upload from Linux::Apple has nothing of build {number} ({problem}); a Mac builds and uploads it")
        give(mac="true")
        return

    def arrived_there() -> dict | None:
        now = upload_state(made)
        return now if now["state"] in (*AT_APPLE, "FAILED") else None

    taken(wait("upload", ARRIVE_MINUTES, arrived_there))
    give(sent="true")
    summary(f"- build {number} is at Apple")


def arrived(number: str) -> None:
    """Apple's answer to the upload of this number, whoever sent it (Xcode's uploads stand in the same list)."""
    app, begun = app_id(), time.monotonic()

    def look() -> dict | None:
        states = {u["attributes"]["state"]["state"]: u["attributes"]["state"] for u in reversed(uploads(app))
                  if u["attributes"]["cfBundleVersion"] == number}
        # A refused upload of this number says nothing once another one is taken or on its way. That one's state can stand on
        # PROCESSING while the build is there already (Z773, 29.12.2026: build 137, run 52613198412): a VALID build has arrived.
        if going := [state for name, state in states.items() if name != "FAILED"]:
            return states.get("COMPLETE") or (going[-1] | {"state": "COMPLETE"} if valid_there(app, number) else None)
        if "FAILED" in states:
            return states["FAILED"]
        return {"state": "COMPLETE"} if builds(app, **{"filter[version]": number}) else None

    taken(wait("upload", UPLOAD_MINUTES, look))
    summary(f"- upload of build {number}: taken by Apple after {(time.monotonic() - begun) / 60:.0f} min")


def accepted(number: str, internal: bool) -> None:
    app = app_id()
    build = processed(app, number, time.monotonic())
    if internal and build.get("buildAudienceType") != "INTERNAL_ONLY":
        raise Stop(f"build {number} is not for internal testers only ({build.get('buildAudienceType')}): nobody outside may get it, so "
                   "it must expire in App Store Connect (Fuchs' word)")
    # The build is good either way, so no red: without its right the work in the background is only slower, without the folder the widget is empty.
    for bundle, name in ((BUNDLE, "the app"), (WIDGET, "the widget")):
        given = at_apple(build, bundle)
        if lost := [key for key, value in own_rights(bundle).items() if not says(given.get(key), value)]:
            summary(f"::warning title=A right is missing::build {number} came to Apple without {lost[0]}, which {name} asks for")


def compare(xcode: dict, linux: dict, old: str, new: str) -> None:
    """A probe Apple has taken against its build from Xcode. Who may test it is asked by itself: only internal testers, whatever
    the build from Xcode was made for."""
    if linux.get("audience") != "INTERNAL_ONLY":
        raise Stop(f"build {new} is not for internal testers only ({linux.get('audience')}): nobody outside may get it, so it must "
                   "expire in App Store Connect (Fuchs' word)")
    different = [key for key in sorted(set(xcode) | set(linux)) if key != "audience" and xcode.get(key) != linux.get(key)]
    for key in different:
        summary(f"- {key}: build {old} {told(xcode.get(key))}, build {new} {told(linux.get(key))}")
    if different or not xcode.get("rights"):
        raise Stop(f"build {new} is not known to be like build {old}")
    summary(f"- build {new} is like build {old} in Apple's eyes ({', '.join(sorted(set(xcode) - {'audience'}))}) and for internal "
            "testers only")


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


def quiet() -> None:
    runs = upload_approval._get("actions/workflows/testflight.yml/runs?per_page=100")["workflow_runs"]
    if busy := [r["id"] for r in runs if r["status"] != "completed"]:
        raise Stop(f"TestFlight run {busy[0]} is under way: the newest build may change")


def source(number: str, archive_run: str) -> str:
    """The commit this probe repeats, once everything GitHub knows about it is as it must be. Without any of Apple's keys."""
    ask = upload_approval._get
    if not re.fullmatch(r"[1-9]\d*", archive_run):
        raise Stop("archive_run is the number of a run of mac-proof.yml")
    run = ask(f"actions/runs/{archive_run}") or {}
    wanted = {"path": ".github/workflows/mac-proof.yml", "head_branch": "main", "event": "workflow_dispatch", "conclusion": "success"}
    wrong = [f"{key} {run.get(key)}" for key, value in wanted.items() if str(run.get(key)).split("@")[0] != value]
    if wrong or (run.get("head_repository") or {}).get("full_name") != os.environ["GITHUB_REPOSITORY"]:
        raise Stop(f"run {archive_run} is no finished archive of mac-proof.yml on main: {', '.join(wrong) or 'another repository'}")
    # A build that was only just sent is not in Apple's list yet, and its tag comes last of all.
    quiet()
    # An annotated tag (job tag of testflight.yml): it points at a tag object, and that at the commit.
    name = f"build-{NUMBER.fullmatch(number)[1]}"
    tag = (ask(f"git/ref/tags/{name}") or {}).get("object") or {}
    commit = (ask(f"git/tags/{tag['sha']}") or {}).get("object") or {} if tag.get("type") == "tag" else {}
    if commit.get("type") != "commit" or not COMMIT.fullmatch(commit["sha"]):
        raise Stop(f"{name} names no commit: testflight.yml has uploaded no such build")
    return commit["sha"]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    commands = parser.add_subparsers(dest="command", required=True)
    first = commands.add_parser("source")
    first.add_argument("--build", required=True)
    first.add_argument("--archive-run", required=True)
    for name in ("quiet", "check", "certificate", "profile"):
        commands.add_parser(name)
    commands.add_parser("widget").add_argument("--make", action="store_true", help="without it nothing is written")
    one = commands.add_parser("sign")
    one.add_argument("tree")
    one.add_argument("ipa")
    one.add_argument("--build", required=True)
    one.add_argument("--commit", required=True)
    two = commands.add_parser("upload")
    two.add_argument("ipa")
    two.add_argument("--build", required=True)
    three = commands.add_parser("send")
    three.add_argument("ipa")
    three.add_argument("--build", required=True)
    commands.add_parser("testers").add_argument("app")
    commands.add_parser("arrived").add_argument("--build", required=True)
    four = commands.add_parser("accepted")
    four.add_argument("--build", required=True)
    four.add_argument("--internal", action="store_true")
    args = parser.parse_args(argv)
    hide(os.environ.get("APPLE_TEAM_ID"), "team")
    hide((os.environ.get("OWNER_INBOX") or "").strip(), "inbox")
    try:
        if args.command in ("source", "upload") and not NUMBER.fullmatch(args.build):
            raise Stop("a probe is numbered <newest build>.<n>")
        if args.command in ("send", "arrived", "accepted") and not WHOLE.fullmatch(args.build):
            raise Stop("a build has the number of its run, a whole number")
        if args.command == "sign" and not (NUMBER.fullmatch(args.build) or WHOLE.fullmatch(args.build)):
            raise Stop("neither the number of a build nor of a probe")
        if args.command == "sign" and not COMMIT.fullmatch(args.commit):
            raise Stop("the commit has 40 characters")
        if args.command == "source":
            commit = source(args.build, args.archive_run)
            with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as out:
                out.write(f"commit={commit}\n")
            summary(f"- build {args.build.split('.')[0]}: commit {commit}")
            return 0
        if args.command == "quiet":
            quiet()
            summary("- no TestFlight run is under way")
            return 0
        if missing := [name for name in ("KEY_ID", "ISSUER_ID", "APPLE_TEAM_ID") if not os.environ.get(name)]:
            raise Stop(f"the environment gives no {' and no '.join(missing)}")
        if not os.path.exists(os.environ.get("KEY_PATH", "")) or os.path.getsize(os.environ["KEY_PATH"]) < 10:
            raise Stop("the environment gives no App Store Connect key")
        if args.command == "testers":  # on a Mac, whose openssl is another one: it needs no certificate
            testers(args.app)
            return 0
        # First of all the names in the certificates: Apple's words about a signature may hold them (read_certificate hides them).
        for entry in certificates():
            read_certificate(entry)
        if args.command == "check":
            check()
        elif args.command == "certificate":
            make_certificate()
        elif args.command == "profile":
            renew_profile()
        elif args.command == "widget":
            widget_at_apple(args.make)
        elif args.command == "sign":
            sign(args.tree, args.ipa, args.build, args.commit)
        elif args.command == "send":
            send(args.ipa, args.build)
        elif args.command == "arrived":
            arrived(args.build)
        elif args.command == "accepted":
            accepted(args.build, args.internal)
        else:
            upload(args.ipa, args.build)
    except (Stop, upload_approval.ApiError) as problem:
        summary(f"::error title=Linux upload::{problem}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
