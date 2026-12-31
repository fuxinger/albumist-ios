"""Signing and uploading on Linux (linux_upload.py, ios_signature.py, linux-upload.yml; A221 b, E30-156, 24.12.2026).

fixtures/linux_upload: a program of a few lines for arm64 iOS as Albumist.app, signed by rcodesign 0.29.0 with a practice key
whose certificates were made for this (Test Pérson, TEST123456; the keys were thrown away). Apple is a stand-in that keeps what
it is asked. Nothing here reaches the network."""
import base64
import contextlib
import datetime
import hashlib
import http.client
import io
import json
import os
import plistlib
import re
import shutil
import stat
import struct
import subprocess
import sys
import tarfile
import tempfile
import unittest
import urllib.error
import urllib.parse
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
FIXTURE = os.path.join(HERE, "fixtures", "linux_upload")
sys.path.insert(0, os.path.dirname(HERE))
import ios_signature  # noqa: E402
import linux_upload as linux  # noqa: E402
import owner_build  # noqa: E402

APPS_RIGHTS = linux.RIGHTS_FILE  # the app's own file; every other test says itself what the app asks for (Folder.setUp)

REAL_PINS = linux.pins
TEAM, PERSON, COMMIT = "TEST123456", "Test Pérson", "a" * 40


def fixture(name):
    return os.path.join(FIXTURE, name)


def openssl(*arguments, data=None):
    return subprocess.run(["openssl", *arguments], input=data, capture_output=True, check=True).stdout


class Clock:
    """Time that passes only while the script sleeps."""

    def __init__(self):
        self.now = 0.0

    def monotonic(self):
        return self.now

    def sleep(self, seconds):
        self.now += seconds


class Folder(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = folder.name
        linux._private.clear()
        self.addCleanup(linux._private.clear)
        for name in ("RIGHTS_FILE", "WIDGET_RIGHTS_FILE"):
            self.enterContext(mock.patch.object(linux, name, os.path.join(self.folder, "asks for nothing")))

    def asking(self, rights):
        """An app that asks for these rights."""
        path = os.path.join(self.folder, "asks.entitlements")
        with open(path, "wb") as f:
            plistlib.dump(rights, f)
        return mock.patch.object(linux, "RIGHTS_FILE", path)

    def signed(self):
        """The signed app, fresh."""
        with tarfile.open(fixture("signed-app.tar.gz")) as tar:
            tar.extractall(self.folder, filter="data")
        return os.path.join(self.folder, "Albumist.app")

    def quietly(self, call, *arguments, **named):
        """The call's answer (or what it stopped with) and everything it printed."""
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            try:
                result = call(*arguments, **named)
            except linux.Stop as problem:
                result = problem
        return result, out.getvalue()


class SignatureTests(Folder):
    """ios_signature.py against an app that is signed right, and against every way it can be wrong."""

    def problems(self, app, root="root.pem"):
        return ios_signature.problems(app, fixture(root))

    def spoil(self, app, name, change):
        path = os.path.join(app, name)
        with open(path, "rb") as f:
            data = f.read()
        with open(path, "wb") as f:
            f.write(change(data))

    def test_a_right_signature_has_no_problem(self):
        app = self.signed()
        self.assertEqual(self.problems(app), [])
        signature = ios_signature.Signature(ios_signature.read(os.path.join(app, "Albumist")))
        self.assertEqual((signature.identifier, signature.team), (linux.BUNDLE, TEAM))
        self.assertEqual(signature.entitlements, {
            "application-identifier": f"{TEAM}.{linux.BUNDLE}", "com.apple.developer.team-identifier": TEAM,
            "get-task-allow": False, "beta-reports-active": True})

    def test_a_changed_program_is_found(self):
        app = self.signed()
        self.spoil(app, "Albumist", lambda d: d[:5000] + bytes([d[5000] ^ 1]) + d[5001:])
        self.assertEqual(self.problems(app), ["the program is not the one that was signed"])

    def test_changed_files_are_found(self):
        cases = {
            "Info.plist": (lambda app: self.spoil(app, "Info.plist", lambda d: d.replace(b"120.1", b"120.2")),
                           ["Info.plist: not what was signed"]),
            "text": (lambda app: self.spoil(app, "de.lproj/Localizable.strings", lambda d: d + b"!"),
                     ["de.lproj/Localizable.strings is not what was sealed"]),
            "more": (lambda app: open(os.path.join(app, "more"), "w").close(), ["more is not sealed"]),
            "less": (lambda app: os.remove(os.path.join(app, "Größe 1.txt")), ["Größe 1.txt is sealed but not there"]),
            "profile": (lambda app: self.spoil(app, "embedded.mobileprovision", lambda d: d + b"!"),
                        ["embedded.mobileprovision is not what was sealed"]),
        }
        for name, (spoil, expected) in cases.items():
            with self.subTest(name):
                app = self.signed()
                spoil(app)
                self.assertEqual(self.problems(app), expected)
                shutil.rmtree(app)

    def test_changed_rights_are_found(self):
        app = self.signed()
        self.spoil(app, "Albumist", lambda d: d.replace(b"<false/>", b"<true/> "))
        self.assertEqual(self.problems(app), ["entitlements: not what was signed"])

    def test_a_certificate_of_someone_else_is_found(self):
        self.assertEqual(ios_signature.problems(self.signed(), linux.APPLE_ROOT),
                         ["the certificate's signature does not hold (certificate verify error)"])

    def test_another_code_directory_than_the_certificate_signed_is_found(self):
        app = self.signed()
        # The flags of the code directory: no hash covers them, only the certificate's signature.
        def change(data):
            at = data.index(b"\xfa\xde\x0c\x02") + 12
            return data[:at] + b"\0\0\0\2" + data[at + 4:]
        self.spoil(app, "Albumist", change)
        found = self.problems(app)
        self.assertEqual(len(found), 1)
        self.assertIn("the certificate's signature does not hold", found[0])

    def in_code_directory(self, app, offset, data):
        path = os.path.join(app, "Albumist")
        with open(path, "r+b") as f:
            at = f.read().index(b"\xfa\xde\x0c\x02")
            f.seek(at + offset)
            f.write(data)

    def test_what_the_code_directory_leaves_out_is_found(self):
        # The fields of the code directory: pages, code limit, flags of the main program (Apple's CS_CodeDirectory).
        for offset, data, words in ((32, struct.pack(">I", 4096), "it does not cover the whole program"),
                                    (28, struct.pack(">I", 1), "the program is not the one that was signed"),
                                    (80, struct.pack(">Q", 0), "it is not marked as the app's main program")):
            with self.subTest(words):
                app = self.signed()
                self.in_code_directory(app, offset, data)
                self.assertIn(words, self.problems(app))
                shutil.rmtree(app)

    def test_the_signature_of_another_app_is_found(self):
        app = self.signed()
        data = ios_signature.read(os.path.join(app, "Albumist"))
        at = data.index(b"\xfa\xde\x0c\x02")
        self.in_code_directory(app, data.index(b"app.albumist.ios\0", at) - at, b"app.albumist.iox")
        self.assertIn("it names another app", self.problems(app))

    def test_no_signature_and_no_program(self):
        app = self.signed()
        for data, words in ((b"#!/bin/sh\n" * 9, "not one arm64 program"), (b"", "not one arm64 program")):
            self.spoil(app, "Albumist", lambda _, data=data: data)
            self.assertEqual(self.problems(app), [words])

    def test_apples_root_is_the_one_apple_publishes(self):
        # The SHA-256 fingerprint of "Apple Root CA" (apple.com/certificateauthority).
        told = openssl("x509", "-in", linux.APPLE_ROOT, "-noout", "-fingerprint", "-sha256").decode()
        self.assertEqual(told.strip().split("=")[1].replace(":", "").lower(),
                         "b0b1730ecbc7ff4505142c49f1295e6eda6bcaed7e2c68c5be91b5a11001f024")


FAKE_TOOL = """#!{python}
import json, os, shutil, stat, sys, tarfile
app, box = sys.argv[-1], {box!r}
pem = sys.argv[sys.argv.index("--pem-file") + 1]
with open(pem) as f:
    text = f.read()
json.dump({{"arguments": sys.argv[1:-1], "environment": sorted(os.environ), "mode": stat.S_IMODE(os.stat(pem).st_mode), "pem": pem,
           "keys": text.count("PRIVATE KEY") // 2, "certificates": text.count("BEGIN CERTIFICATE")}}, open(box + "/asked", "w"))
if os.path.exists(box + "/fail"):
    sys.exit("Error: no luck with {team}")
with tarfile.open({signed!r}) as tar:
    tar.extractall(box, filter="data")
shutil.copy(box + "/Albumist.app/Albumist", app)
shutil.copytree(box + "/Albumist.app/_CodeSignature", app + "/_CodeSignature")
"""


def profile_with(rights, change=None):
    """The fixture's profile with more rights, signed by anybody (whose signature it is Apple's upload checks, not this script)."""
    if not rights and not change:
        return ios_signature.read(fixture("prof.mobileprovision"))
    contents = plistlib.loads(openssl("cms", "-verify", "-noverify", "-inform", "DER", "-in", fixture("prof.mobileprovision")))
    contents["Entitlements"].update({**rights, **(change or {})})
    with tempfile.TemporaryDirectory() as folder:
        key, certificate = os.path.join(folder, "key"), os.path.join(folder, "any.pem")
        openssl("genrsa", "-out", key, "2048")
        openssl("req", "-x509", "-key", key, "-subj", "/CN=any", "-days", "2", "-out", certificate)
        return openssl("cms", "-sign", "-nodetach", "-binary", "-signer", certificate, "-inkey", key, "-outform", "DER",
                       data=plistlib.dumps(contents))


class SigningTests(Folder):
    """linux_upload.py around the signing tool; the tool is a stand-in that puts the fixture's signature in."""

    def setUp(self):
        super().setUp()
        self.box = os.path.join(self.folder, "box")
        os.mkdir(self.box)
        tool = os.path.join(self.folder, "rcodesign")
        with open(tool, "w", encoding="utf-8") as f:
            f.write(FAKE_TOOL.format(python=sys.executable, box=self.box, signed=fixture("signed-app.tar.gz"), team=TEAM))
        os.chmod(tool, 0o755)
        self.enterContext(mock.patch.dict(os.environ, {"RCODESIGN": tool}))
        self.key = os.path.join(self.folder, "key.pem")
        openssl("genrsa", "-out", self.key, "2048")
        self.app = self.unsigned()

    def unsigned(self):
        """The fixture's app as the Mac hands it over."""
        app = self.signed()
        shutil.rmtree(os.path.join(app, "_CodeSignature"))
        os.remove(os.path.join(app, "embedded.mobileprovision"))
        path = os.path.join(app, "Info.plist")
        info = plistlib.loads(ios_signature.read(path))
        del info[linux.INTERNAL_KEY]
        info.update(CFBundleVersion="1", AlbumistCommit="unsigned")
        with open(path, "wb") as f:
            plistlib.dump(info, f, fmt=plistlib.FMT_BINARY, sort_keys=False)
        return app

    def info(self):
        return plistlib.loads(ios_signature.read(os.path.join(self.app, "Info.plist")))

    def sign(self, profile=None, root="root.pem"):
        return self.quietly(
            linux.sign_app, self.app, self.key, ios_signature.read(fixture("dist.der")),
            profile or ios_signature.read(fixture("prof.mobileprovision")), fixture(root), ios_signature.read(fixture("wwdr.pem")))

    def asked(self):
        with open(os.path.join(self.box, "asked"), encoding="utf-8") as f:
            return json.load(f)

    def test_number_commit_and_the_lock_and_nothing_else(self):
        before = self.info()
        self.assertEqual(linux.write_info(self.app, "120.1", COMMIT), "0.1.0")
        self.assertEqual(self.info(), {**before, "CFBundleVersion": "120.1", "AlbumistCommit": COMMIT, "TFInternalTestingOnly": True})
        self.assertTrue(ios_signature.read(os.path.join(self.app, "Info.plist")).startswith(b"bplist00"))

    def test_an_app_that_was_filled_in_before_is_refused(self):
        linux.write_info(self.app, "120.1", COMMIT)
        with self.assertRaisesRegex(linux.Stop, "not the app of an unsigned archive"):
            linux.write_info(self.app, "120.2", COMMIT)

    def test_his_build_holds_the_self_test_and_its_inbox(self):
        inbox = "https://objectstorage.eu-frankfurt-1.oraclecloud.com/p/made-up_SECRET/n/space/b/inbox/o/"
        linux.write_info(self.app, "120.1", COMMIT)
        before = self.info()
        with mock.patch.dict(os.environ, {"OWNER_INBOX": inbox}):
            problem, _ = self.quietly(linux.own_build, self.app)
            self.assertIn("big self-test: the app holds no self-test", str(problem))
            with open(os.path.join(self.app, "Albumist"), "ab") as f:
                f.write(owner_build.MARK)
            problem, said = self.quietly(linux.own_build, self.app)
        self.assertIsNone(problem)
        self.assertEqual(self.info(), {**before, owner_build.KEY: inbox})
        self.assertIn("sends its report", said)
        self.assertNotIn("SECRET", said)

    def test_his_build_without_an_inbox_only_shares(self):
        with open(os.path.join(self.app, "Albumist"), "ab") as f:
            f.write(owner_build.MARK)
        before = self.info()
        for address in ("", "https://example.org/SECRET"):
            with mock.patch.dict(os.environ, {"OWNER_INBOX": address}):
                problem, said = self.quietly(linux.own_build, self.app)
            self.assertEqual((problem, self.info()), (None, before))
            self.assertIn("only shares its report", said)
            self.assertNotIn("SECRET", said)

    def test_signed_and_read_again(self):
        linux.write_info(self.app, "120.1", COMMIT)
        result, _ = self.sign()
        self.assertIsNone(result)
        asked = self.asked()
        self.assertEqual((asked["mode"], asked["keys"], asked["certificates"]), (0o600, 1, 2))
        self.assertFalse(os.path.exists(asked["pem"]))  # the copy of the key is gone
        self.assertEqual(asked["arguments"][:2], ["sign", "--shallow"])
        self.assertFalse({"KEY_ID", "KEY_PATH", "DISTRIBUTION_KEY_PATH", "RCODESIGN"} & set(asked["environment"]))
        self.assertEqual(asked["arguments"][asked["arguments"].index("--timestamp-url") + 1], "none")
        self.assertEqual(asked["arguments"][asked["arguments"].index("--team-name") + 1], TEAM)

    def test_a_signature_that_does_not_fit_stops(self):
        # Another number than the one the fixture was signed with.
        linux.write_info(self.app, "120.2", COMMIT)
        self.assertIn("the signature does not hold: Info.plist", str(self.sign()[0]))

    def test_a_certificate_that_is_not_apples_stops(self):
        linux.write_info(self.app, "120.1", COMMIT)
        with mock.patch(f"{__name__}.fixture", lambda name, real=fixture: linux.APPLE_ROOT if name == "root.pem" else real(name)):
            self.assertIn("the certificate's signature does not hold", str(self.sign()[0]))

    def test_a_signature_with_other_rights_than_the_profile_stops(self):
        linux.write_info(self.app, "120.1", COMMIT)
        other = {"application-identifier": f"{TEAM}.{linux.BUNDLE}"}
        with mock.patch.object(linux, "rights_of", lambda profile, bundle: {**other, "com.apple.developer.team-identifier": TEAM}):
            self.assertIn("the signature gives other rights than the profile", str(self.sign()[0]))

    def test_a_tool_that_fails_stops_and_leaves_no_key(self):
        open(os.path.join(self.box, "fail"), "w").close()
        linux.write_info(self.app, "120.1", COMMIT)
        problem, _ = self.sign()
        self.assertEqual(linux.clean(str(problem)), "rcodesign: Error: no luck with <team>")
        self.assertFalse(os.path.exists(self.asked()["pem"]))

    def test_a_program_beside_the_app_is_refused(self):
        os.makedirs(os.path.join(self.app, "PlugIns", "Widget.appex"))
        shutil.copy(os.path.join(self.app, "Albumist"), os.path.join(self.app, "PlugIns", "Widget.appex", "Widget"))
        self.assertIn("PlugIns/Widget.appex/Widget would need a signature of its own", str(self.sign()[0]))
        self.assertFalse(os.path.exists(os.path.join(self.box, "asked")))

    def test_a_profile_with_other_rights_is_refused(self):
        for change in ({"get-task-allow": True}, {"application-identifier": f"{TEAM}.*"}, {"beta-reports-active": False}):
            with self.subTest(change):
                self.assertIn("exactly the rights of an App Store build", str(self.sign(profile_with({}, change))[0]))

    def test_the_rights_the_app_asks_for_and_no_other(self):
        """E30-176, every pair of app and profile: an app that asks for nothing takes nothing, one that asks gets it or stops."""
        four = linux.rights_of(linux.contents(profile_with({})))
        self.assertEqual(set(four), set(linux.RIGHTS))
        self.assertEqual(linux.rights_of(linux.contents(profile_with(linux.SWITCHED_ON))), four)
        with self.asking(linux.SWITCHED_ON):
            self.assertEqual(linux.rights_of(linux.contents(profile_with(linux.SWITCHED_ON))), {**four, **linux.SWITCHED_ON})
            for given in ({}, dict.fromkeys(linux.SWITCHED_ON, False)):
                with self.assertRaisesRegex(linux.Stop, "does not give com.apple.developer.background-tasks.*step capability"):
                    linux.rights_of(linux.contents(profile_with(given)))
        for odd in ({"keychain-access-groups": ["A.b"]}, {"get-task-allow": True}, {"com.apple.developer.x": False}):
            with self.asking(odd), self.assertRaisesRegex(linux.Stop, "cannot be given here"):
                linux.own_rights()

    def test_the_app_asks_for_nothing_that_fuchs_did_not_allow(self):
        # App/Signing/Albumist.entitlements as it is: another right needs his word and its own step at Apple first.
        with mock.patch.object(linux, "RIGHTS_FILE", APPS_RIGHTS):
            self.assertLessEqual(set(linux.own_rights()), set(linux.MAY_ASK[linux.BUNDLE]))
        self.assertEqual(os.path.relpath(APPS_RIGHTS, ROOT), "App/Signing/Albumist.entitlements")


class Apple:
    """App Store Connect as far as the script asks it. `refuse` answers a question with an error, `calls` keeps them all."""

    def __init__(self):
        self.calls, self.refuse, self.certificates, self.profiles, self.builds, self.uploads = [], {}, [], [], [], []
        self.states = [{"state": "PROCESSING"}, {"state": "COMPLETE", "warnings": [{"code": "90000", "description": "Kleinigkeit"}]}]
        self.next_build = self.build("120.1")
        self.parts, self.put, self.notes = [(0, 6), (6, None)], b"", None
        self.signer = None
        self.switched = {}  # rights switched on for the identifier
        self.capabilities = {}  # by Apple's id of an identifier: what else is on there
        self.groups = {"ich": (True, ["1"]), "tester": (False, ["7", "8", "9"])}

    def GET_betaGroups(self, path, parameters, body):
        if path != "betaGroups":
            return {"data": [{"type": "betaTesters", "id": t} for t in self.groups[path.split("/")[1]][1]]}
        assert parameters["filter[app]"] == "app"
        return {"data": [{"id": name, "attributes": {"isInternalGroup": group[0], "hasAccessToAllBuilds": (*group, None)[2]}}
                         for name, group in self.groups.items()]}

    @staticmethod
    def build(version, audience="INTERNAL_ONLY", state="VALID", symbols=True, rights=None, **more):
        return {"version": version, "processingState": state, "buildAudienceType": audience, "more": more, "rights": {
            "application-identifier": f"{TEAM}.{linux.BUNDLE}", "com.apple.developer.team-identifier": TEAM,
            "get-task-allow": "false", "beta-reports-active": "true", **(rights or {})}, "symbols": symbols}

    def answer(self, request, timeout=60):
        url = urllib.parse.urlsplit(request.full_url)
        path = url.path.removeprefix("/v1/")
        kind = path.split("/")[0]
        parameters = dict(urllib.parse.parse_qsl(url.query))
        body = request.data
        self.calls.append((request.method, path))
        if queue := self.refuse.get((request.method, kind)):
            problem = queue.pop(0)
            if isinstance(problem, int):
                text = json.dumps({"errors": [{"code": "NO", "detail": f"nicht für {PERSON} ({TEAM})"}]}).encode()
                raise urllib.error.HTTPError(request.full_url, problem, "no", {}, io.BytesIO(text))
            if problem:
                raise problem
        if url.netloc == "store.example":
            assert not request.has_header("Authorization"), "the key must not go to the store"
            self.put += body
            return b""
        assert request.get_header("Authorization") == "Bearer jwt"
        return json.dumps(getattr(self, f"{request.method}_{kind}")(path, parameters, json.loads(body) if body else None)).encode()

    def GET_apps(self, path, parameters, body):
        if path == "apps/app/buildUploads":
            return {"data": [{"id": version, "attributes": {"cfBundleVersion": version, "state": {"state": state, "errors": [
                {"code": "90626", "description": f"Invalid Siri Support ({PERSON}, {TEAM})"}] if state == "FAILED" else None}}}
                             for version, state in self.uploads]}
        return {"data": [{"id": "app", "attributes": {"bundleId": linux.BUNDLE}},
                         {"id": "other", "attributes": {"bundleId": linux.BUNDLE + ".more"}}]}

    def GET_builds(self, path, parameters, body):
        if path.endswith("betaBuildLocalizations"):
            return {"data": []}
        there = [b for b in self.builds if parameters.get("filter[version]", b["version"]) == b["version"]]
        return {"data": [{"id": b["version"], "attributes": {k: b[k] for k in ("version", "processingState", "buildAudienceType")},
                          "relationships": {"buildBundles": {"data": [{"type": "buildBundles", "id": "b" + b["version"]}]}}}
                         for b in there],
                "included": [{"type": "buildBundles", "id": "b" + b["version"], "attributes": {
                    "bundleId": linux.BUNDLE, "includesSymbols": b["symbols"], "sdkBuild": "24B8118", "platformBuild": "24B8118",
                    "minimumOsVersion": "26.0",
                    "locales": ["de", "en"] if b["version"] == "120" else ["en", "de"], **b["more"],
                    "entitlements": {"Albumist.app/Albumist": b["rights"]}}} for b in there]}

    def POST_betaBuildLocalizations(self, path, parameters, body):
        self.notes = body["data"]["attributes"]["whatsNew"]
        return {}

    def GET_certificates(self, path, parameters, body):
        return {"data": self.certificates}

    def POST_certificates(self, path, parameters, body):
        asked = body["data"]["attributes"]
        assert asked["certificateType"] == "DISTRIBUTION"
        entry = self.signer(asked["csrContent"], f"new{len(self.certificates)}")
        self.certificates.append(entry)
        return {"data": entry}

    def capabilities_of(self, path, parameters):
        """This one list takes no `limit` (Apple's own answer, run 52556849642, 29.12.2026)."""
        assert path.endswith("/bundleIdCapabilities"), path
        if "limit" in parameters:
            text = {"errors": [{"code": "PARAMETER_ERROR.ILLEGAL", "detail": "The parameter 'limit' can not be used with this request"}]}
            raise urllib.error.HTTPError(path, 400, "Bad Request", {}, io.BytesIO(json.dumps(text).encode()))
        return {"data": [{"id": kind, "attributes": {"capabilityType": kind}} for kind in self.capabilities.get(path.split("/")[1], ["IN_APP_PURCHASE"])]}

    def GET_bundleIds(self, path, parameters, body):
        if "/" in path:
            return self.capabilities_of(path, parameters)
        return {"data": [{"id": "bundle", "attributes": {"identifier": linux.BUNDLE, "seedId": TEAM}}]}

    def GET_profiles(self, path, parameters, body):
        return {"data": self.profiles}

    def DELETE_profiles(self, path, parameters, body):
        self.profiles = [p for p in self.profiles if path != f"profiles/{p['id']}"]
        return {}

    def POST_profiles(self, path, parameters, body):
        held = body["data"]["relationships"]
        if any(p["attributes"]["name"] == body["data"]["attributes"]["name"] for p in self.profiles):  # so the real one
            raise urllib.error.HTTPError(path, 409, "no", {}, io.BytesIO(b'{"errors": [{"code": "ENTITY_ERROR"}]}'))
        self.profiles.append({"id": "p", "attributes": {
            "name": body["data"]["attributes"]["name"], "profileType": body["data"]["attributes"]["profileType"],
            "profileState": "ACTIVE", "profileContent": base64.b64encode(profile_with(self.switched)).decode()},
            "relationships": {"certificates": {"data": held["certificates"]["data"]}}})
        assert held["bundleId"]["data"]["id"] == "bundle"
        return {"data": self.profiles[-1]}

    def POST_buildUploads(self, path, parameters, body):
        self.asked = body["data"]["attributes"]
        return {"data": {"id": "up", "attributes": {"state": {"state": "AWAITING_UPLOAD"}}}}

    def DELETE_buildUploads(self, path, parameters, body):
        return {}

    def POST_buildUploadFiles(self, path, parameters, body):
        self.file = body["data"]["attributes"]
        size = self.file["fileSize"]
        return {"data": {"id": "file", "attributes": {"uploadOperations": [
            {"method": "PUT", "url": f"https://store.example/{at}", "offset": at, "length": length or size - at,
             "requestHeaders": [{"name": "Content-Type", "value": "application/octet-stream"}]} for at, length in self.parts]}}}

    def PATCH_buildUploadFiles(self, path, parameters, body):
        assert body["data"]["attributes"]["uploaded"] is True
        self.sum = (body["data"]["attributes"].get("sourceFileChecksums") or {}).get("file")
        if self.sum and self.sum["algorithm"] != "MD5":  # so the real one on 24.12.2026
            raise urllib.error.HTTPError(path, 409, "no", {}, io.BytesIO(b'{"errors": [{"code": "ENTITY_ERROR.ATTRIBUTE.INVALID"}]}'))
        return {}

    def GET_buildUploads(self, path, parameters, body):
        state = self.states.pop(0) if len(self.states) > 1 else self.states[0]
        if state["state"] == "COMPLETE" and self.next_build not in self.builds:
            self.builds.insert(0, self.next_build)
        return {"data": {"id": "up", "attributes": {"state": state}}}


class AppleCase(Folder):
    """What the tests with questions to Apple share: the fake Apple, keys and certificates."""

    @classmethod
    def setUpClass(cls):
        folder = tempfile.TemporaryDirectory()
        cls.addClassCleanup(folder.cleanup)
        cls.keys = folder.name
        for name in ("mine", "other", "again"):
            openssl("genrsa", "-out", os.path.join(cls.keys, name), "2048")
        openssl("genpkey", "-algorithm", "EC", "-pkeyopt", "ec_paramgen_curve:P-256", "-out", os.path.join(cls.keys, "ec"))
        openssl("genrsa", "-out", os.path.join(cls.keys, "short"), "1024")
        with open(os.path.join(cls.keys, "text"), "w", encoding="utf-8") as f:
            f.write("DISTRIBUTION_KEY\n")

    def setUp(self):
        super().setUp()
        self.apple, self.without = Apple(), {}
        self.apple.signer = self.certificate_for
        self.apple.builds = [self.apple.build("120"), self.apple.build("119")]
        self.apple.certificates = [self.certificate_for(self.request("other"), "old")]
        self.key("mine")
        for patch in (mock.patch.object(linux, "answer", self.apple.answer), mock.patch.object(linux, "token", lambda: "jwt"),
                      mock.patch.object(linux, "time", Clock())):
            self.enterContext(patch)

    def key(self, name):
        self.enterContext(mock.patch.dict(os.environ, {"DISTRIBUTION_KEY_PATH": os.path.join(self.keys, name)}))

    def certificate_for(self, request, identity, days=200, kind="DISTRIBUTION"):
        """What Apple makes of a request: its own names, the request's key."""
        with tempfile.TemporaryDirectory() as folder:
            ca = os.path.join(folder, "ca.pem")
            openssl("req", "-x509", "-key", os.path.join(self.keys, "other"), "-subj", "/CN=CA", "-days", "2", "-out", ca)
            public = os.path.join(folder, "public.pem")
            with open(public, "wb") as f:
                f.write(openssl("req", "-noout", "-pubkey", data=request.encode()))
            subject = f"/UID={TEAM}/CN=Apple Distribution: {PERSON} ({TEAM})/OU={TEAM}/O={PERSON}/C=DE"
            new = openssl("req", "-new", "-utf8", "-key", os.path.join(self.keys, "other"), "-subj", subject)
            der = openssl("x509", "-req", "-CA", ca, "-CAkey", os.path.join(self.keys, "other"), "-days", "2",
                          "-force_pubkey", public, "-outform", "DER", data=new)
        return {"id": identity, "attributes": {"certificateType": kind, "certificateContent": base64.b64encode(der).decode(),
                                               "expirationDate": self.in_days(days), "name": f"Apple Distribution: {PERSON} ({TEAM})",
                                               "displayName": PERSON, "serialNumber": "5E71A1"}}

    @staticmethod
    def in_days(days):
        ends = datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(days=days)
        return ends.strftime("%Y-%m-%dT%H:%M:%S.000+00:00")

    def request(self, name):
        return openssl("req", "-new", "-key", os.path.join(self.keys, name), "-subj", "/CN=any").decode()

    def run_it(self, *arguments):
        """Exit code and output; neither it nor the run's summary may ever hold anything private."""
        summary, key = os.path.join(self.folder, "summary"), os.path.join(self.folder, "AuthKey.p8")
        with open(key, "w", encoding="utf-8") as f:
            f.write("a key of App Store Connect")
        with mock.patch.dict(os.environ, {"APPLE_TEAM_ID": TEAM, "KEY_ID": "K", "ISSUER_ID": "I", "KEY_PATH": key,
                                          "GITHUB_STEP_SUMMARY": summary, **self.without}):
            code, out = self.quietly(linux.main, list(arguments))
        with open(summary, encoding="utf-8") as f:
            told = f.read()
        for private in (TEAM, PERSON, "5E71A1"):
            self.assertNotIn(private, told)
        for private in (TEAM, PERSON, "5E71A1", "PRIVATE KEY"):
            self.assertNotIn(private, out)
        return code, out

    def writes(self):
        return [call for call in self.apple.calls if call[0] != "GET"]

    def ipa(self, **change):
        app = os.path.join(self.folder, "ipa", "Payload", "Albumist.app")
        os.makedirs(app, exist_ok=True)
        info = {"CFBundleVersion": "120.1", "CFBundleShortVersionString": "0.1.0", "TFInternalTestingOnly": True, **change}
        with open(os.path.join(app, "Info.plist"), "wb") as f:
            plistlib.dump(info, f)
        path = os.path.join(self.folder, "probe.ipa")
        if os.path.exists(path):
            os.remove(path)
        subprocess.run(["zip", "-q", "-r", path, "Payload"], cwd=os.path.join(self.folder, "ipa"), check=True)
        return path


class AppleTests(AppleCase):
    """Every question to Apple, with every answer that is not the hoped-for one."""

    # check

    def test_check_only_reads(self):
        self.apple.certificates.append(self.certificate_for(self.request("other"), "dev", kind="DEVELOPMENT"))
        code, out = self.run_it("check")
        self.assertEqual((code, self.writes()), (0, []))
        self.assertIn("1 DEVELOPMENT, 1 DISTRIBUTION", out)
        self.assertIn("newest build 120: VALID", out)
        self.assertIn("- internal testers: 1\n", out)
        self.assertIn('"application-identifier": "<team>.app.albumist.ios"', out)
        self.assertIn("distribution key: there, no certificate for it yet", out)

    def test_check_says_that_the_key_may_not_read_the_testers(self):
        self.apple.refuse = {("GET", "betaGroups"): [403]}
        code, out = self.run_it("check")
        self.assertEqual(code, 0, out)
        self.assertIn("- internal testers: GET betaGroups: HTTP 403", out)

    def test_check_shows_a_probe_and_whether_it_is_right(self):
        self.apple.builds.insert(0, self.apple.build("120.1"))
        code, out = self.run_it("check")
        self.assertEqual((code, self.writes()), (0, []), out)
        self.assertIn("probe 120.1: VALID, audience INTERNAL_ONLY", out)
        self.assertIn("build 120.1 is like build 120 in Apple's eyes", out)
        for build, code, words in ((self.apple.build("120.1", audience="APP_STORE_ELIGIBLE"), 1, "must expire in App Store Connect"),
                                   (self.apple.build("120.1", symbols=False), 1, "not known to be like build 120"),
                                   (self.apple.build("118.1"), 1, "not known to be like build 118"),
                                   (self.apple.build("120.1", state="PROCESSING"), 0, "probe 120.1: PROCESSING")):
            with self.subTest(words):
                self.apple.builds[0] = build
                found, out = self.run_it("check")
                self.assertEqual(found, code)
                self.assertIn(words, out)

    def test_check_says_what_became_of_the_last_uploads(self):
        # 24.12.2026: build 123 was sent, its job was green, and Apple never listed it.
        self.apple.uploads = [("121", "FAILED"), ("120", "COMPLETE"), ("119", "COMPLETE"), ("118", "FAILED"), ("117", "COMPLETE"), ("116", "FAILED")]
        code, out = self.run_it("check")
        self.assertEqual((code, self.writes()), (0, []))
        self.assertIn("- upload of build 121: FAILED\n- Apple, errors: 90626: Invalid Siri Support (<name>, <team>)\n"
                      "- upload of build 120: COMPLETE\n", out)
        self.assertIn("build 117", out)
        self.assertNotIn("build 116", out)

    def test_only_the_apps_own_rights_are_compared(self):
        """Apple lists the rights by program. With an extension beside the app in the same entry the last one won, and the build after the
        first one with the widget would have found "other rights" (second check of A213, M1)."""
        theirs = {"application-identifier": f"{TEAM}.{linux.BUNDLE}.widget", "beta-reports-active": "true", "aps-environment": "production"}
        own = self.apple.build("120")["rights"]
        for programs in ([("a", own)], [("a", own), ("b", theirs)], [("b", theirs), ("a", own)]):
            build = {"bundles": [{"bundleId": linux.BUNDLE, "entitlements": dict(programs)}, {"bundleId": linux.WIDGET, "entitlements": {"b": theirs}}]}
            self.assertEqual(linux.facts(build)["rights"], linux.plain(own))
        self.assertEqual(linux.facts({"bundles": [{"bundleId": linux.BUNDLE, "entitlements": {"b": theirs}}]})["rights"], {})

    def test_a_missing_secret_is_said(self):
        for name, words in (("KEY_ID", "gives no KEY_ID"), ("ISSUER_ID", "gives no ISSUER_ID"), ("APPLE_TEAM_ID", "gives no APPLE_TEAM_ID"),
                            ("KEY_PATH", "no App Store Connect key")):
            with self.subTest(name):
                self.without = {name: ""}
                code, out = self.run_it("check")
                self.assertEqual((code, self.apple.calls), (1, []))
                self.assertIn(words, out)

    def test_check_says_what_is_wrong_with_the_key(self):
        for name, words in (("none", "is missing"), ("ec", "no RSA key of 2048 bits"), ("short", "no RSA key of 2048 bits"),
                            ("text", "openssl pkey failed")):
            with self.subTest(name):
                self.key(name)
                code, out = self.run_it("check")
                self.assertEqual(code, 0)
                self.assertIn(words, out)

    # certificate

    def test_one_certificate_and_one_profile_and_no_second_one(self):
        code, out = self.run_it("certificate")
        self.assertEqual((code, self.writes()), (0, [("POST", "certificates"), ("POST", "profiles")]), out)
        self.apple.calls.clear()
        code, out = self.run_it("certificate")
        self.assertEqual((code, self.writes()), (0, []))
        self.assertIn("certificate: there already", out)
        self.assertIn("profile: there already", out)

    def test_a_bad_key_makes_nothing(self):
        for name in ("none", "ec", "short", "text"):
            with self.subTest(name):
                self.key(name)
                self.assertEqual((self.run_it("certificate")[0], self.writes()), (1, []))

    def test_apple_refuses_a_certificate(self):
        self.apple.refuse["POST", "certificates"] = [409]
        code, out = self.run_it("certificate")
        self.assertEqual((code, self.writes()), (1, [("POST", "certificates")]))
        self.assertIn("HTTP 409, NO: nicht für <name> (<team>)", out)

    def test_apples_sentences_wait_until_the_name_is_known(self):
        self.apple.certificates = []
        self.apple.refuse["POST", "certificates"] = [409]
        code, out = self.run_it("certificate")
        self.assertEqual(code, 1)
        self.assertIn("POST certificates: HTTP 409, NO\n", out)

    def test_another_key_makes_no_second_certificate(self):
        self.assertEqual(self.run_it("certificate")[0], 0)
        self.key("again")
        self.apple.calls.clear()
        code, out = self.run_it("certificate")
        self.assertEqual((code, self.writes()), (1, []))
        self.assertIn("no certificate for this key: is it another key than before?", out)
        # Also when the profile was never made.
        self.apple.profiles, self.apple.certificates[-1] = [], self.certificate_for(self.request("mine"), "fresh", days=364)
        code, out = self.run_it("certificate")
        self.assertEqual((code, self.writes()), (1, []))
        self.assertIn("younger than a month", out)

    def test_an_unclear_answer_is_not_asked_twice_and_the_next_run_finds_it(self):
        self.apple.refuse["POST", "certificates"] = [TimeoutError("lang")]
        self.assertEqual((self.run_it("certificate")[0], self.writes()), (1, [("POST", "certificates")]))
        self.apple.certificates = [self.certificate_for(self.request("mine"), "made after all")]
        self.apple.calls.clear()
        self.assertEqual((self.run_it("certificate")[0], self.writes()), (0, [("POST", "profiles")]))

    def test_a_certificate_for_another_key_stops(self):
        self.apple.signer = lambda request, identity: self.certificate_for(self.request("other"), identity)
        code, out = self.run_it("certificate")
        self.assertEqual((code, self.writes()), (1, [("POST", "certificates")]))
        self.assertIn("for another key", out)

    def test_an_ended_certificate_and_a_foreign_profile_stop(self):
        self.apple.certificates = [self.certificate_for(self.request("mine"), "mine", days=-1)]
        self.assertIn("has ended", self.run_it("certificate")[1])
        self.apple.certificates = [self.certificate_for(self.request("mine"), "mine")]
        self.apple.profiles = [{"id": "p", "attributes": {"name": linux.PROFILE, "profileType": "IOS_APP_STORE", "profileState": "INVALID"},
                                "relationships": {"certificates": {"data": [{"id": "mine"}]}}}]
        code, out = self.run_it("certificate")
        self.assertEqual((code, self.writes()), (1, []))
        self.assertIn("it is INVALID: linux-upload.yml, step profile, makes it anew", out)
        # A profile that holds ours and one more.
        self.apple.profiles[0]["attributes"]["profileState"] = "ACTIVE"
        self.apple.profiles[0]["relationships"]["certificates"]["data"].append({"id": "old"})
        code, out = self.run_it("certificate")
        self.assertEqual((code, self.writes()), (1, []))
        self.assertIn("not one for this certificate", out)

    def test_reading_is_repeated_and_gives_up(self):
        self.apple.refuse["GET", "apps"] = [503, http.client.IncompleteRead(b""), 429]
        self.assertEqual(self.run_it("check")[0], 0)
        self.apple.refuse["GET", "apps"] = [503] * 4
        self.assertIn("HTTP 503", self.run_it("check")[1])
        self.apple.refuse["GET", "apps"] = [403]
        self.apple.calls.clear()
        self.assertEqual(self.run_it("check")[0], 1)
        self.assertEqual(self.apple.calls, [("GET", "certificates"), ("GET", "apps")])

    # sign

    def test_sign_needs_the_certificate_first(self):
        code, out = self.run_it("sign", self.folder, "x.ipa", "--build", "120.1", "--commit", COMMIT)
        self.assertEqual((code, self.writes()), (1, []))
        self.assertIn("run the step certificate first", out)

    def sign_fixture(self, symbols=True, number="120.1"):
        """`sign` around the app that is signed already; the signing itself is SigningTests'."""
        self.run_it("certificate")
        payload = os.path.join(self.folder, "tree", "Payload")
        shutil.rmtree(os.path.dirname(payload), ignore_errors=True)
        os.makedirs(payload)
        shutil.move(self.signed(), payload)
        os.makedirs(os.path.join(self.folder, "tree", "Symbols"))
        if symbols:
            open(os.path.join(self.folder, "tree", "Symbols", "A.symbols"), "w").close()
        ipa = os.path.join(self.folder, "a.ipa")
        # The pinned Xcode moves on; the fixture says 27B52 for good.
        if linux.pins is REAL_PINS:
            self.enterContext(mock.patch.object(linux, "pins", lambda: {"xcode": {"version": "27.2", "build": "27B52"}}))
        steps = mock.Mock()
        steps.write_info.return_value = "0.1.0"
        with mock.patch.multiple(linux, write_info=steps.write_info, own_build=steps.own_build, sign_app=steps.sign_app):
            code, out = self.run_it("sign", os.path.join(self.folder, "tree"), ipa, "--build", number, "--commit", COMMIT)
        # The self-test and the address of its inbox before the signature seals the app.
        self.assertEqual([call[0] for call in steps.method_calls], ["write_info", "own_build", "sign_app"])
        self.assertEqual(steps.sign_app.call_args.args[4], linux.APPLE_ROOT)
        return code, out, ipa

    def test_a_probe_unlike_the_newest_build_stops_before_anything_is_sent(self):
        build = self.apple.build
        for newest, words in ((build("120", rights={"aps-environment": "production"}), "rights: build 120 "),
                              (build("120", minimumOsVersion="17.0"), 'minimumOsVersion: build 120 "17.0", ours "26.0"'),
                              (build("120", sdkBuild="23A1"), 'sdkBuild: build 120 "23A1"'),
                              (build("120", platformBuild="23A1"), 'platformBuild: build 120 "23A1"'),
                              (build("120", symbols=False), "includesSymbols: build 120 false, ours true"),
                              (build("120", state="PROCESSING"), "build 120 is PROCESSING"),
                              ({**build("120"), "rights": {}}, "Apple names no rights for it yet")):
            with self.subTest(words):
                self.apple.builds[0] = newest
                code, out, ipa = self.sign_fixture()
                self.assertEqual((code, os.path.exists(ipa)), (1, False))
                self.assertIn(words, out)

    def test_a_build_is_compared_with_the_newest_one_apple_accepted(self):
        # Build 123, 25.12.2026: refused, so nothing to compare with. A probe repeats the newest build and stops there.
        for state in ("INVALID", "PROCESSING", "FAILED"):
            with self.subTest(state):
                self.apple.builds = [self.apple.build("121", state=state, sdkBuild="23A1"), self.apple.build("120")]
                code, out, ipa = self.sign_fixture(number="122")
                self.assertEqual((code, os.path.exists(ipa)), (0, True), out)
                self.assertIn("as build 120: ", out)
                os.remove(ipa)
                self.assertIn(f"build 121 is {state}", self.sign_fixture(number="121.1")[1])

    def test_a_probe_without_symbols_or_from_another_xcode_stops(self):
        code, out, ipa = self.sign_fixture(symbols=False)
        self.assertEqual((code, os.path.exists(ipa)), (1, False))
        self.assertIn("includesSymbols: build 120 true, ours false", out)
        with mock.patch.object(linux, "pins", lambda: {"xcode": {"version": "28", "build": "28A1"}}):
            code, out, ipa = self.sign_fixture()
        self.assertEqual((code, os.path.exists(ipa)), (1, False))
        self.assertIn("the pinned Xcode 28 is 28A1", out)

    def test_sign_writes_an_ipa_with_the_symbols(self):
        code, out, ipa = self.sign_fixture()
        self.assertEqual(code, 0, out)
        self.assertIn("as build 120: the 4 rights that are not the app's own, no other one, minimum iOS, SDK, symbols\n", out)
        names = subprocess.run(["unzip", "-Z1", ipa], capture_output=True, text=True, check=True).stdout.split("\n")
        self.assertIn("Payload/Albumist.app/Albumist", names)
        self.assertIn("Symbols/A.symbols", names)
        with tempfile.TemporaryDirectory() as folder:
            subprocess.run(["unzip", "-q", ipa, "-d", folder], check=True)
            self.assertTrue(os.stat(os.path.join(folder, "Payload/Albumist.app/Albumist")).st_mode & stat.S_IXUSR)
            self.assertEqual(ios_signature.problems(os.path.join(folder, "Payload", "Albumist.app"), fixture("root.pem")), [])

    def test_numbers_and_commits_that_are_none(self):
        for number in ("120", "121.0", "0.1", "120.1.1", "120.1 ", "a.b", ""):
            with self.subTest(number):
                self.assertEqual(self.run_it("upload", "x.ipa", "--build", number)[0], 1)
        self.assertEqual(self.run_it("sign", "x", "x.ipa", "--build", "120.1", "--commit", "main")[0], 1)
        self.assertEqual(self.apple.calls, [])

    # upload

    def upload(self, **change):
        return self.run_it("upload", self.ipa(**change), "--build", "120.1")

    def test_a_probe_goes_up_and_is_compared(self):
        code, out = self.upload()
        self.assertEqual(code, 0, out)
        self.assertEqual(self.apple.asked, {"cfBundleShortVersionString": "0.1.0", "cfBundleVersion": "120.1", "platform": "IOS"})
        with open(os.path.join(self.folder, "probe.ipa"), "rb") as f:
            self.assertEqual(self.apple.put, f.read())
        self.assertEqual((self.apple.file["uti"], self.apple.file["assetType"]), ("com.apple.ipa", "ASSET"))
        self.assertEqual(self.apple.sum, {"algorithm": "MD5", "hash": hashlib.md5(self.apple.put).hexdigest()})
        self.assertNotIn("without a checksum", out)
        self.assertNotIn(("DELETE", "buildUploads/up"), self.apple.calls)
        self.assertIn("Apple, warnings: 90000: Kleinigkeit", out)
        self.assertIn("audience INTERNAL_ONLY", out)
        self.assertIn("build 120.1 is like build 120 in Apple's eyes", out)
        self.assertIn("dieselbe App wie Build 120", self.apple.notes)
        self.apple.calls.clear()
        self.assertEqual((self.upload()[0], self.writes()), (1, []))  # one is all there is

    def test_a_probe_whose_upload_stands_on_processing_is_there_once_its_build_is_valid(self):
        """Z773, as in `arrived`: only a VALID build of this number says it."""
        before = list(self.apple.builds)
        for state, code in (("VALID", 0), ("PROCESSING", 1), ("INVALID", 1)):
            def stands(path, parameters, body, state=state):
                self.apple.builds = [dict(self.apple.next_build, processingState=state), *before]
                return {"data": {"id": "up", "attributes": {"state": {
                    "state": "PROCESSING", "warnings": [{"code": "90725", "description": "SDK version issue"}]}}}}
            with self.subTest(state=state):
                self.apple.GET_buildUploads, self.apple.builds = stands, before
                got, out = self.upload()
                self.assertEqual(got, code, out)
                self.assertIn("Apple, warnings: 90725: SDK version issue" if not code else "upload: no final answer from Apple", out)

    def test_a_probe_that_sends_goes_to_one_tester_only_too(self):
        self.apple.groups = {"ich": (True, ["1", "2"])}
        code, out = self.run_it("upload", self.ipa(**{owner_build.KEY: "x"}), "--build", "120.1")
        self.assertEqual((code, self.writes()), (1, []), out)
        self.assertIn("there are 2: nothing was sent", out)

    def test_nothing_is_sent_when_the_probe_does_not_fit(self):
        newer = [self.apple.build("121")] + self.apple.builds
        there = [self.apple.build("120.1")] + self.apple.builds
        for builds, change, words in ((newer, {}, "the newest build is 121"), (there, {}, "the probe 120.1 is there already"),
                                      ([self.apple.build("119.1")] + self.apple.builds, {}, "the probe 119.1 is there already"),
                                      ([self.apple.build("120.1", state="INVALID")] + self.apple.builds, {}, "120.1 is there already"),
                                      ([], {}, "no build from testflight.yml"), (None, {"CFBundleVersion": "120.2"}, "this file is not build"),
                                      (None, {"TFInternalTestingOnly": False}, "this file is not build"),
                                      (None, {"TFInternalTestingOnly": "YES"}, "this file is not build")):
            with self.subTest(words, change=change):
                kept = self.apple.builds
                self.apple.builds = kept if builds is None else builds
                code, out = self.upload(**change)
                self.assertEqual((code, self.writes()), (1, []))
                self.assertIn(words, out)
                self.apple.builds = kept

    def test_a_build_on_its_way_and_a_probe_on_its_way_stop(self):
        for uploads, code, words in (([("121", "PROCESSING")], 1, "build 121 is on its way"), ([("121", "COMPLETE")], 1, "build 121 is on"),
                                     ([("120.1", "PROCESSING")], 1, "the probe 120.1 was sent already"),
                                     ([("119.2", "COMPLETE")], 1, "the probe 119.2 was sent already"),
                                     ([("121", "FAILED"), ("119.2", "FAILED"), ("120", "COMPLETE"), ("119.3", "AWAITING_UPLOAD")], 0, "sent")):
            with self.subTest(uploads):
                self.apple.uploads = uploads
                self.apple.calls.clear()
                found, out = self.upload()
                self.assertEqual((found, bool(self.writes())), (code, not code), out)
                self.assertIn(words, out)

    def test_a_part_is_sent_again_and_then_given_up(self):
        real, times = self.apple.answer, []

        def answer(request, timeout=60):
            if request.method == "PUT":
                times.append(request.full_url)
                if len(times) <= self.lost:
                    raise http.client.RemoteDisconnected("weg")
            return real(request, timeout)

        with mock.patch.object(linux, "answer", answer):
            self.lost = 3
            self.assertEqual(self.upload()[0], 0)
            self.assertEqual(len(times), 5)
            self.apple.builds = [b for b in self.apple.builds if b["version"] != "120.1"]
            self.apple.calls.clear()
            times.clear()
            self.lost = 99
            code, out = self.upload()
        self.assertEqual(code, 1)
        self.assertIn("part at 0 not taken", out)
        self.assertEqual(self.writes()[-1], ("DELETE", "buildUploads/up"))
        self.assertNotIn(("PATCH", "buildUploadFiles/file"), self.apple.calls)

    def test_parts_that_are_not_the_file_are_refused(self):
        for parts in ([(0, 6), (7, None)], [(0, 6)], [(6, None)]):
            with self.subTest(parts):
                self.apple.parts = parts
                code, out = self.upload()
                self.assertEqual((code, self.apple.put, self.writes()[-1]), (1, b"", ("DELETE", "buildUploads/up")))
                self.assertIn("other parts than the file has", out)

    def test_a_part_goes_nowhere_without_https(self):
        with self.assertRaisesRegex(linux.Stop, "without https"):
            linux.send_part(self.ipa(), {"method": "PUT", "url": "http://store.example/0", "offset": 0, "length": 6})
        self.assertEqual(self.apple.put, b"")

    def test_the_last_step_refused_or_unclear(self):
        self.apple.refuse["PATCH", "buildUploadFiles"] = [409, 409]
        self.assertEqual((self.upload()[0], self.writes()[-1]), (1, ("DELETE", "buildUploads/up")))
        self.assertEqual(self.apple.calls.count(("PATCH", "buildUploadFiles/file")), 2)
        self.apple.calls.clear()
        for lost in (TimeoutError("lang"), http.client.IncompleteRead(b"{"), 502, ValueError("no JSON")):
            with self.subTest(lost):
                self.apple.builds = [b for b in self.apple.builds if b["version"] != "120.1"]
                self.apple.refuse["PATCH", "buildUploadFiles"] = [lost]
                code, out = self.upload()
                self.assertEqual(code, 0, out)
                self.assertIn("no clear answer to the last step", out)
                self.assertNotIn(("DELETE", "buildUploads/up"), self.apple.calls)

    def test_a_checksum_apple_does_not_take_is_left_out(self):
        self.apple.refuse["PATCH", "buildUploadFiles"] = [409]
        code, out = self.upload()
        self.assertEqual((code, self.apple.sum), (0, None), out)
        self.assertIn("once more without a checksum: PATCH buildUploadFiles: HTTP 409", out)
        self.assertNotIn(("DELETE", "buildUploads/up"), self.apple.calls)
        self.apple.builds = [b for b in self.apple.builds if b["version"] != "120.1"]
        self.apple.calls.clear()
        self.apple.refuse["PATCH", "buildUploadFiles"] = [409, 502]  # not known whether the second one arrived: Apple's state says it
        code, out = self.upload()
        self.assertEqual(code, 0, out)
        self.assertIn("no clear answer to the last step", out)
        self.assertNotIn(("DELETE", "buildUploads/up"), self.apple.calls)

    def test_a_stop_from_outside_in_the_last_step_deletes_nothing(self):
        self.apple.refuse["PATCH", "buildUploadFiles"] = [KeyboardInterrupt()]
        with self.assertRaises(KeyboardInterrupt):
            self.upload()
        self.assertNotIn(("DELETE", "buildUploads/up"), self.apple.calls)

    def test_a_question_apple_leaves_open_while_waiting_is_asked_again(self):
        self.apple.refuse["GET", "buildUploads"] = [503] * 9 + [http.client.IncompleteRead(b"")]
        code, out = self.upload()
        self.assertEqual(code, 0, out)
        self.assertIn("asked again", out)

    def test_apple_refuses_the_build(self):
        self.apple.states = [{"state": "FAILED", "errors": [{"code": "90034", "description": f"Missing or invalid signature {TEAM}"}]}]
        code, out = self.upload()
        self.assertEqual(code, 1)
        self.assertIn("Apple, errors: 90034: Missing or invalid signature <team>", out)
        self.assertIn("Apple refused the build", out)

    def test_apple_never_answers(self):
        self.apple.states = [{"state": "PROCESSING"}]
        code, out = self.upload()
        self.assertEqual(code, 1)
        self.assertIn("upload: no final answer from Apple in 30 minutes", out)
        self.assertNotIn(("DELETE", "buildUploads/up"), self.apple.calls)

    def test_a_build_apple_finds_invalid_or_for_everyone_or_different(self):
        for build, words in ((self.apple.build("120.1", state="INVALID"), "Apple did not accept the build"),
                             (self.apple.build("120.1", audience="APP_STORE_ELIGIBLE"), "is not for internal testers only"),
                             (self.apple.build("120.1", symbols=False), "includesSymbols: build 120 true, build 120.1 false"),
                             (self.apple.build("120.1", rights={"keychain-access-groups": "x"}), "rights: build 120")):
            with self.subTest(words):
                self.apple.builds = [b for b in self.apple.builds if b["version"] != "120.1"]
                self.apple.next_build, self.apple.states = build, [{"state": "COMPLETE"}]
                code, out = self.upload()
                self.assertEqual((code, self.apple.notes), (1, None))
                self.assertIn(words, out)

    def test_a_newest_build_open_to_everyone_never_makes_an_open_probe_right(self):
        self.apple.builds = [self.apple.build("120", audience="APP_STORE_ELIGIBLE")]
        self.apple.next_build = self.apple.build("120.1", audience="APP_STORE_ELIGIBLE")
        self.assertEqual(self.upload()[0], 1)
        # A probe for internal testers is right beside it.
        self.apple.builds, self.apple.next_build = self.apple.builds[1:], self.apple.build("120.1")
        code, out = self.upload()
        self.assertEqual(code, 0, out)

    def test_what_to_test_is_only_a_warning(self):
        self.apple.refuse["POST", "betaBuildLocalizations"] = [409]
        code, out = self.upload()
        self.assertEqual(code, 0)
        self.assertIn('::warning::"Was testen" is not set', out)

    def test_it_never_revokes_or_deletes_anything_but_its_own_upload(self):
        with open(linux.__file__, encoding="utf-8") as f:
            text = f.read()
        self.assertEqual(sorted(re.findall(r'call\("DELETE", (.+)\)', text)),
                         ['f"buildUploads/{made}"'] * 2 + ['''f"profiles/{there['id']}"'''])
        # The profile: only in the step for it (ProfileTests).
        self.assertIn('call("DELETE", f"profiles/', text[text.index("def renew_profile"):text.index("def renewable")])
        # The one it has just made, and what an earlier attempt of the same run left open under the run's own number.
        self.assertIn('own = [(state, made) for version, state, made in listed if version == number]\n', text)


class ProfileTests(AppleCase):
    """The step `profile` (E30-176): our one profile anew once the right is switched on, never a certificate."""

    MADE = [("DELETE", "profiles/p"), ("POST", "profiles")]

    def setUp(self):
        super().setUp()
        self.assertEqual(self.run_it("certificate")[0], 0)
        self.apple.calls.clear()

    def state(self, value):
        self.apple.profiles[0]["attributes"]["profileState"] = value

    def test_made_anew_when_apple_calls_it_invalid_and_then_left_alone(self):
        self.apple.switched = linux.SWITCHED_ON
        self.state("INVALID")
        code, out = self.run_it("profile")
        self.assertEqual((code, self.writes()), (0, self.MADE), out)
        self.assertIn("(INVALID) is gone", out)
        self.assertIn("made anew, and it gives the right", out)
        self.assertEqual([p["attributes"]["name"] for p in self.apple.profiles], [linux.PROFILE])
        self.apple.calls.clear()
        code, out = self.run_it("profile")
        self.assertEqual((code, self.writes()), (0, []), out)
        self.assertIn("there already, and it gives the right", out)
        self.assertIn("our profile: ACTIVE, with the right", self.run_it("check")[1])

    def test_check_names_an_invalid_profile_even_without_its_content(self):
        self.state("INVALID")
        self.apple.profiles[0]["attributes"]["profileContent"] = None
        code, out = self.run_it("check")
        self.assertEqual((code, self.writes()), (0, []), out)
        self.assertIn("our profile: INVALID, the step profile makes it anew", out)

    def test_not_switched_on_is_red_and_the_new_profile_does_for_builds_without_it(self):
        self.assertIn("our profile: ACTIVE, without com.apple.developer.background", self.run_it("check")[1])
        code, out = self.run_it("profile")
        self.assertEqual((code, self.writes()), (1, self.MADE))
        self.assertIn("it is not switched on for app.albumist.ios at Apple", out)
        self.assertIsNotNone(linux.own_profile("new1"))

    def test_an_attempt_that_broke_off_is_finished_by_the_next(self):
        self.apple.switched = linux.SWITCHED_ON
        self.state("INVALID")
        self.apple.refuse["POST", "profiles"] = [TimeoutError("lang")]
        self.assertEqual((self.run_it("profile")[0], self.apple.profiles), (1, []))
        self.apple.calls.clear()
        self.assertEqual((self.run_it("profile")[0], self.writes()), (0, [("POST", "profiles")]))

    def test_a_refused_deletion_makes_no_second_one(self):
        self.state("INVALID")
        self.apple.refuse["DELETE", "profiles"] = [403]
        self.assertEqual((self.run_it("profile")[0], self.writes()), (1, self.MADE[:1]))

    def test_what_is_not_ours_alone_stays(self):
        ours = self.apple.profiles[0]
        foreign = json.loads(json.dumps(ours))
        foreign["relationships"]["certificates"]["data"].append({"type": "certificates", "id": "old"})
        other = json.loads(json.dumps(ours))
        other["attributes"]["profileType"] = "IOS_APP_ADHOC"
        for there in ([foreign], [other], [ours, foreign], [ours, {**ours, "id": "q"}]):
            with self.subTest(len(there)):
                self.apple.profiles = there
                for entry in there:
                    entry["attributes"]["profileState"] = "INVALID"
                self.apple.calls.clear()
                code, out = self.run_it("profile")
                self.assertEqual((code, self.writes()), (1, []))
                self.assertIn("nothing was changed", out)

    def test_no_certificate_for_this_key_changes_nothing(self):
        self.key("again")
        self.state("INVALID")
        code, out = self.run_it("profile")
        self.assertEqual((code, self.writes()), (1, []))
        self.assertIn("no certificate for this key", out)

    def test_apple_shows_the_new_one_later(self):
        self.apple.switched = linux.SWITCHED_ON
        self.state("INVALID")
        with mock.patch.object(linux, "own_profile", lambda certificate, name: None):
            self.assertIn("does not show the new profile yet", self.run_it("profile")[1])
        self.assertIn("there already", self.run_it("profile")[1])


class BuildTests(AppleCase):
    """`send`, `arrived` and `accepted` (A221 c): the builds of testflight.yml, from a file to a build Apple has accepted."""

    def setUp(self):
        super().setUp()
        self.out = os.path.join(self.folder, "outputs")
        self.enterContext(mock.patch.dict(os.environ, {"GITHUB_OUTPUT": self.out}))
        self.apple.next_build = self.apple.build("121")

    def outputs(self):
        if not os.path.exists(self.out):
            return ""
        with open(self.out, encoding="utf-8") as f:
            text = f.read()
        os.remove(self.out)
        return text

    def send(self, number="121", **change):
        code, out = self.run_it("send", self.ipa(**{"CFBundleVersion": number, **change}), "--build", number)
        return code, self.outputs(), out

    def test_a_build_goes_up_and_apple_has_it(self):
        self.apple.states = [{"state": "AWAITING_UPLOAD"}, {"state": "PROCESSING"}]
        code, wrote, out = self.send()
        self.assertEqual((code, wrote), (0, "sent=true\n"), out)
        self.assertEqual(self.apple.asked["cfBundleVersion"], "121")
        self.assertNotIn(("DELETE", "buildUploads/up"), self.apple.calls)

    def test_a_number_apple_has_already_is_never_sent(self):
        """The number is this run's own. What Apple has of it came from an earlier attempt: tagged and asked after, never sent again."""
        found = "recovered=true\nsent=true\n"
        for uploads, builds, code, said in (
                ([("121", "PROCESSING")], [], 0, found), ([("121", "COMPLETE")], [], 0, found), ([], ["121"], 0, found),
                ([("121", "FAILED"), ("121", "COMPLETE")], [], 0, found),
                # Red, not handed over: a Mac would send the same app with the same number.
                ([("121", "FAILED")], [], 1, ""), ([("121", "FAILED"), ("121", "AWAITING_UPLOAD")], [], 1, ""),
                ([("122", "PROCESSING")], [], 1, ""), ([], ["122"], 1, "")):
            with self.subTest(uploads=uploads, builds=builds):
                self.apple.uploads = uploads
                self.apple.builds = [self.apple.build(v) for v in (*builds, "120")]
                code_, wrote, out = self.send()
                self.assertEqual((code_, wrote, self.writes()), (code, said, []))
                self.assertIn("nothing was sent" if code else "not sent again", out)
        # Probes and other builds' uploads hold no number.
        self.apple.uploads = [("119", "FAILED"), ("120.1", "COMPLETE"), ("999.1", "COMPLETE"), ("122", "AWAITING_UPLOAD")]
        self.apple.builds = [self.apple.build("120.1"), self.apple.build("120")]
        self.assertEqual(self.send()[:2], (0, "sent=true\n"))

    def test_after_a_lost_answer_send_marks_the_earlier_upload(self):
        self.apple.states = [{"state": "AWAITING_UPLOAD"}]
        with mock.patch.object(linux, "deliver", wraps=linux.deliver) as deliver:
            code, wrote, log = self.send("141")
            self.assertEqual((code, wrote), (1, ""))
            self.assertIn("no final answer from Apple", log)
            self.apple.calls.clear()
            self.apple.uploads = [("141", "COMPLETE")]
            self.apple.builds.insert(0, self.apple.build("141"))
            code, wrote, log = self.send("141")
            self.assertEqual((code, self.writes(), deliver.call_count), (0, [], 1), log)
            self.assertEqual(wrote, "recovered=true\nsent=true\n")

    def test_an_upload_an_earlier_attempt_left_open(self):
        """Attempt 1 got no answer to its last step. Attempt 2 takes that upload away first, else it is red: nobody may guess."""
        self.apple.uploads, self.apple.states = [("121", "AWAITING_UPLOAD")], [{"state": "PROCESSING"}]
        code, wrote, out = self.send()
        self.assertEqual((code, wrote, self.writes()[:2]), (0, "sent=true\n", [("DELETE", "buildUploads/121"), ("POST", "buildUploads")]), out)
        # Taken away, and then Apple takes no new one: it certainly has nothing, a Mac may go on.
        self.apple.refuse = {("POST", "buildUploads"): [409]}
        self.assertEqual(self.send()[:2], (0, "mac=true\n"))
        for answer in (409, 500, TimeoutError("lang")):
            with self.subTest(answer):
                self.apple.refuse = {("DELETE", "buildUploads"): [answer] * 9}
                self.apple.calls.clear()
                code, wrote, out = self.send()
                self.assertEqual((code, wrote, self.writes()), (1, "", [("DELETE", "buildUploads/121")]))
                self.assertIn("still open at Apple", out)

    def test_only_a_file_for_internal_testers_with_this_number(self):
        for change in ({"CFBundleVersion": "120"}, {"TFInternalTestingOnly": False}, {"TFInternalTestingOnly": "YES"}):
            with self.subTest(change):
                code, wrote, out = self.send(**change)
                self.assertEqual((code, wrote, self.writes()), (0, "mac=true\n", []))
                self.assertIn("this file is not build 121", out)
        for number in ("121.1", "0", "", "abc"):
            self.assertEqual(self.run_it("send", self.ipa(), "--build", number)[0], 1)

    def test_a_mac_takes_over_only_when_apple_has_nothing(self):
        """Before the last step of the upload: refused, broken off, without an answer; the upload is deleted, its number is free."""
        for method, kind, answers in (("POST", "buildUploads", [409]), ("POST", "buildUploadFiles", [409]), ("POST", "buildUploadFiles", [502]),
                                      ("PUT", "", [TimeoutError("lang")] * 9), ("PATCH", "buildUploadFiles", [409, 409])):
            with self.subTest(method=method, kind=kind):
                self.apple.refuse, self.apple.states = {(method, kind): list(answers)}, [{"state": "PROCESSING"}]
                self.apple.calls.clear()
                code, wrote, out = self.send()
                self.assertEqual((code, wrote), (0, "mac=true\n"), out)
                self.assertIn("a Mac builds and uploads it", out)
                if kind != "buildUploads":
                    self.assertEqual(self.writes()[-1], ("DELETE", "buildUploads/up"))

    # An app that sends its report (E30-162) goes to Fuchs alone: whether it may go, by the groups Apple shows or its answer.
    TESTERS = (
        ({"ich": (True, ["1"]), "tester": (False, ["7", "8"])}, {}, True),
        ({"ich": (True, ["1"]), "mehr": (True, ["1"]), "leer": (True, [])}, {}, True),  # one person in two groups is one
        ({"ich": (True, ["1"]), "mehr": (True, ["2"])}, {}, False),
        ({"ich": (True, ["1", "2"])}, {}, False),
        ({"ich": (True, [])}, {}, False),
        ({"tester": (False, ["7"])}, {}, False),
        ({}, {}, False),
        ({"ich": (True, ["1"]), "unklar": (None, ["2"])}, {}, False),  # not known to be for testers outside: it counts
        ({"ich": (True, ["1"]), "alle Builds": (False, ["2"], True)}, {}, False),  # gets every build by itself: it counts too
        ({"ich": (True, ["1"]), "tester": (False, ["2"], False)}, {}, True),
        ({"ich": (True, ["1"])}, {("GET", "betaGroups"): [403]}, False),
        ({"ich": (True, ["1"])}, {("GET", "betaGroups"): [None, 403]}, False),
        ({"ich": (True, ["1"])}, {("GET", "betaGroups"): [500] * 9}, False),
        ({"ich": (True, ["1"])}, {("GET", "betaGroups"): [TimeoutError("lang")] * 9}, False))

    def test_an_app_that_sends_its_report_goes_to_one_tester_only(self):
        for groups, refuse, goes in self.TESTERS:
            with self.subTest(groups=groups, refuse=refuse):
                self.apple.groups, self.apple.refuse = groups, {k: list(v) for k, v in refuse.items()}
                self.apple.states = [{"state": "PROCESSING"}]
                self.apple.calls.clear()
                code, wrote, out = self.send(**{owner_build.KEY: "https://x.oraclecloud.com/p/GEHEIM/n/a/b/c/o/"})
                self.assertNotIn("GEHEIM", out)
                if goes:
                    self.assertEqual((code, wrote), (0, "sent=true\n"), out)
                    self.assertIn("exactly one internal tester", out)
                    # Their ids and nothing else: no name, no address of a tester is ever in an answer.
                    self.assertTrue({path for _, path in self.apple.calls if "etaTesters" in path} <= {
                        f"betaGroups/{group}/relationships/betaTesters" for group in groups})
                else:  # and no Mac takes over: it would send the same app
                    self.assertEqual((code, wrote, self.writes()), (1, "", []), out)
                    self.assertIn("nothing was sent", out)

    @staticmethod
    def groups_then(testers):
        """One internal group, and this answer for who is in it."""
        return lambda path: testers if "/" in path else {"data": [{"id": "ich", "attributes": {"isInternalGroup": True}}]}

    def test_an_answer_nobody_can_read_sends_nothing(self):
        for answer in ({}, {"data": None}, {"data": [{"id": "ich"}]}, {"data": [{"id": "ich", "attributes": None}]}, [],
                       {"data": [{"id": "ich", "attributes": {"isInternalGroup": True}}], "links": {"next": "mehr"}},
                       # One tester, as it seems: without an id, or not all there are.
                       self.groups_then({"data": [{"id": None}, {"id": None}]}), self.groups_then({"data": [{"id": ""}]}),
                       self.groups_then({"data": [{"id": "1"}], "meta": {"paging": {"total": 3}}}),
                       self.groups_then({"data": [{"id": "1"}], "links": {"next": "mehr"}})):
            with self.subTest(answer=answer), mock.patch.object(
                    self.apple, "GET_betaGroups", lambda path, *_, a=answer: a(path) if callable(a) else a):
                self.apple.calls.clear()
                code, wrote, out = self.send(**{owner_build.KEY: ""})
                self.assertEqual((code, wrote, self.writes()), (1, "", []), out)

    def test_an_app_that_only_shares_does_not_ask_for_testers(self):
        self.apple.groups, self.apple.states = {"ich": (True, ["1", "2"])}, [{"state": "PROCESSING"}]
        self.assertEqual(self.send()[:2], (0, "sent=true\n"))
        self.assertNotIn(("GET", "betaGroups"), self.apple.calls)

    def test_the_mac_way_asks_the_same_before_the_export(self):
        self.ipa(**{owner_build.KEY: "x"})
        app = os.path.join(self.folder, "ipa", "Payload", "Albumist.app")
        for groups, refuse, goes in self.TESTERS:
            with self.subTest(groups=groups, refuse=refuse):
                self.apple.groups, self.apple.refuse = groups, {k: list(v) for k, v in refuse.items()}
                code, out = self.run_it("testers", app)
                self.assertEqual((code, self.writes()), (0 if goes else 1, []), out)
        # It needs neither a certificate nor the signing key, which are not on a Mac.
        self.assertNotIn(("GET", "certificates"), self.apple.calls)
        self.apple.calls.clear()
        self.ipa()
        self.assertEqual((self.run_it("testers", app)[0], self.apple.calls), (0, []))
        os.remove(os.path.join(app, "Info.plist"))
        self.assertEqual(self.run_it("testers", app)[0], 1)
        with open(os.path.join(app, "Info.plist"), "wb") as f:
            f.write(b"kaputt")
        self.assertEqual(self.run_it("testers", app)[0], 1)

    def test_unclear_is_red_and_no_mac_takes_over(self):
        # Not known whether Apple made an upload of this number at all.
        self.apple.refuse = {("POST", "buildUploads"): [502]}
        self.assertEqual(self.send()[:2], (1, ""))
        # The unfinished upload could not be deleted.
        self.apple.refuse = {("POST", "buildUploadFiles"): [409], ("DELETE", "buildUploads"): [500] * 9}
        self.assertEqual(self.send()[:2], (1, ""))
        # The last step had no clear answer, and Apple never says that it has the file.
        self.apple.refuse, self.apple.states = {("PATCH", "buildUploadFiles"): [TimeoutError("lang")]}, [{"state": "AWAITING_UPLOAD"}]
        code, wrote, out = self.send()
        self.assertEqual((code, wrote), (1, ""))
        self.assertIn("upload: no final answer from Apple in 10 minutes", out)
        # Apple refused the file at once: the Mac would send the same app.
        self.apple.states = [{"state": "FAILED", "errors": [{"code": "90626", "description": f"Siri ({PERSON}, {TEAM})"}]}]
        code, wrote, out = self.send()
        self.assertEqual((code, wrote), (1, ""))
        self.assertIn("Apple, errors: 90626: Siri (", out)
        # And with the last step unclear, but the file there: sent.
        self.apple.refuse, self.apple.states = {("PATCH", "buildUploadFiles"): [502]}, [{"state": "PROCESSING"}]
        self.assertEqual(self.send()[:2], (0, "sent=true\n"))

    def test_apples_answer_to_an_upload(self):
        for uploads, builds, code, words in (
                ([("121", "COMPLETE")], [], 0, "taken by Apple"), ([("121", "FAILED"), ("121", "COMPLETE")], [], 0, "taken by Apple"),
                ([("121", "FAILED")], [], 1, "Apple refused the build"),  # Build 123 (Z579)
                ([], ["121"], 0, "taken by Apple"),  # known as a build, whatever the list of uploads says
                ([("121", "PROCESSING")], [], 1, "no final answer from Apple in 30 minutes"),
                ([("121", "FAILED"), ("121", "PROCESSING")], [], 1, "no final answer from Apple in 30 minutes"),
                ([("121", "FAILED"), ("121", "AWAITING_UPLOAD")], [], 1, "no final answer from Apple in 30 minutes"),
                ([("120", "COMPLETE"), ("121.1", "COMPLETE")], ["121.1"], 1, "no final answer from Apple in 30 minutes"), ([], [], 1, "no final answer")):
            with self.subTest(uploads=uploads, builds=builds):
                self.apple.uploads = uploads
                self.apple.builds = [self.apple.build(v) for v in (*builds, "120")]
                got, out = self.run_it("arrived", "--build", "121")
                self.assertEqual((got, self.writes()), (code, []), out)
                self.assertIn(words, out)
        self.apple.uploads = [("121", "FAILED")]
        self.assertIn("Apple, errors: 90626: Invalid Siri Support (", self.run_it("arrived", "--build", "121")[1])

    def test_an_upload_that_stands_on_processing_has_arrived_once_its_build_is_valid(self):
        """Z773 (29.12.2026, run 52613198412): build 137 was VALID, its upload said PROCESSING for 30 minutes and more, and the job
        was red. Only a VALID build of exactly this number says it: not a refused one, none, one Apple still reads or another number."""
        build, stands = self.apple.build, [("121", "PROCESSING")]
        for uploads, builds, code in ((stands, [build("121"), build("120")], 0), ([("121", "FAILED"), *stands], [build("121")], 0),
                                      (stands, [build("121", state="INVALID")], 1), (stands, [build("121", state="FAILED")], 1),
                                      (stands, [build("121", state="PROCESSING")], 1), (stands, [], 1),
                                      (stands, [build("120"), build("122"), build("121.1")], 1),
                                      # Refused, and nothing else of this number on its way: Apple's refusal counts.
                                      ([("121", "FAILED")], [build("121", state="INVALID")], 1)):
            with self.subTest(uploads=uploads, builds=[(b["version"], b["processingState"]) for b in builds]):
                self.apple.uploads, self.apple.builds = uploads, builds
                got, out = self.run_it("arrived", "--build", "121")
                self.assertEqual((got, self.writes()), (code, []), out)
                self.assertIn("upload of build 121: taken by Apple after 0 min" if not code else
                              "Apple refused the build" if uploads == [("121", "FAILED")] else "upload: no final answer from Apple in 30 minutes", out)
        # It becomes VALID while the job waits.
        self.apple.uploads, reads = stands, []
        real = self.apple.GET_builds

        def later(*question):
            reads.append(1)
            self.apple.builds = [build("121", state="VALID" if len(reads) > 3 else "PROCESSING")]
            return real(*question)
        self.apple.GET_builds = later
        self.assertEqual((self.run_it("arrived", "--build", "121")[0], len(reads)), (0, 4))
        # Apple's notes on the upload are shown all the same.
        self.apple.GET_builds, self.apple.builds = real, [build("121")]
        apps = self.apple.GET_apps

        def noted(path, parameters, body):
            found = apps(path, parameters, body)
            if path.endswith("buildUploads"):
                found["data"][0]["attributes"]["state"]["warnings"] = [{"code": "90725", "description": "SDK version issue"}]
            return found
        self.apple.GET_apps = noted
        code, out = self.run_it("arrived", "--build", "121")
        self.assertEqual(code, 0, out)
        self.assertIn("Apple, warnings: 90725: SDK version issue", out)

    def test_another_number_in_apples_list_is_never_taken_for_the_build(self):
        """Nothing rests on Apple's filter being exact: neither the arrival nor the build Apple has read."""
        build, real = self.apple.build, self.apple.GET_builds
        self.apple.GET_builds = lambda path, parameters, body: real(path, {}, body)
        for uploads in ([("121", "PROCESSING")], []):
            for step in ("arrived", "accepted"):
                with self.subTest(uploads=uploads, step=step):
                    self.apple.uploads, self.apple.builds = uploads, [build("122"), build("120"), build("1210")]
                    code, out = self.run_it(step, "--build", "121")
                    self.assertEqual(code, 1, out)
                    self.assertIn("no final answer from Apple", out)

    def test_the_build_is_there_only_when_apple_says_valid(self):
        for build, internal, code, words in (
                (self.apple.build("121"), True, 0, "build 121: VALID"), (self.apple.build("121", state="INVALID"), True, 1, "did not accept"),
                (self.apple.build("121", state="FAILED"), False, 1, "did not accept"),
                (self.apple.build("121", state="PROCESSING"), True, 1, "build: no final answer from Apple in 30 minutes"),
                (self.apple.build("121", audience="APP_STORE_ELIGIBLE"), True, 1, "is not for internal testers only"),
                (self.apple.build("121", audience="APP_STORE_ELIGIBLE"), False, 0, "build 121: VALID"),  # the gate big
                (self.apple.build("121.1"), True, 1, "no final answer from Apple")):
            with self.subTest(build["version"], state=build["processingState"], internal=internal):
                self.apple.builds = [build, self.apple.build("120")]
                got, out = self.run_it("accepted", "--build", "121", *(["--internal"] if internal else []))
                self.assertEqual((got, self.writes()), (code, []), out)
                self.assertIn(words, out)
                self.assertNotIn("A right is missing", out)

    def test_a_right_that_got_lost_on_the_way_is_a_warning(self):
        with self.asking(linux.SWITCHED_ON):
            for rights, missing in (({}, True), (linux.plain(linux.SWITCHED_ON), False)):
                self.apple.builds = [self.apple.build("121", rights=rights)]
                code, out = self.run_it("accepted", "--build", "121", "--internal")
                self.assertEqual((code, "::warning title=A right is missing::build 121 came to Apple without com.apple" in out), (0, missing), out)


class SourceTests(Folder):
    """`source`: which commit a probe repeats, and what GitHub must say before any key is there."""

    def setUp(self):
        super().setUp()
        self.answers = {
            "actions/runs/7": {"path": ".github/workflows/mac-proof.yml", "head_branch": "main", "event": "workflow_dispatch",
                               "conclusion": "success", "head_repository": {"full_name": "me/app"}},
            "actions/workflows/testflight.yml/runs?per_page=100": {"workflow_runs": [{"id": 1, "status": "completed"}]},
            "git/ref/tags/build-120": {"object": {"type": "tag", "sha": "t"}},
            "git/tags/t": {"object": {"type": "commit", "sha": COMMIT}}}
        self.out = os.path.join(self.folder, "out")
        self.enterContext(mock.patch.object(linux.upload_approval, "_get", lambda path: self.answers.get(path)))
        self.enterContext(mock.patch.dict(os.environ, {"GITHUB_REPOSITORY": "me/app", "GITHUB_OUTPUT": self.out}))
        for name in ("KEY_ID", "ISSUER_ID", "KEY_PATH", "GITHUB_STEP_SUMMARY"):
            os.environ.pop(name, None)

    def source(self, build="120.1", run="7"):
        code, out = self.quietly(linux.main, ["source", "--build", build, "--archive-run", run])
        return code, out, os.path.exists(self.out)

    def test_the_commit_of_the_tag(self):
        self.assertEqual(self.source()[0], 0)
        with open(self.out, encoding="utf-8") as f:
            self.assertEqual(f.read(), f"commit={COMMIT}\n")

    def test_an_archive_from_elsewhere_is_refused(self):
        run = self.answers["actions/runs/7"]
        for change in ({"path": ".github/workflows/ci.yml"}, {"head_branch": "claude/other"}, {"event": "push"}, {"conclusion": "failure"},
                       {"conclusion": None}, {"head_repository": {"full_name": "other/app"}}, {"head_repository": None}):
            with self.subTest(change):
                self.answers["actions/runs/7"] = {**run, **change}
                code, out, wrote = self.source()
                self.assertEqual((code, wrote), (1, False))
                self.assertIn("is no finished archive of mac-proof.yml on main", out)
        for number in ("8", "", "7/jobs", "0"):
            self.assertEqual(self.source(run=number)[0], 1)

    def test_a_testflight_run_under_way_stops(self):
        for status in ("queued", "in_progress", "waiting"):
            self.answers["actions/workflows/testflight.yml/runs?per_page=100"]["workflow_runs"][0]["status"] = status
            code, out, wrote = self.source()
            self.assertEqual((code, wrote), (1, False))
            self.assertIn("TestFlight run 1 is under way", out)
            self.assertEqual(self.quietly(linux.main, ["quiet"])[0], 1)
        self.answers["actions/workflows/testflight.yml/runs?per_page=100"]["workflow_runs"][0]["status"] = "completed"
        self.assertEqual(self.quietly(linux.main, ["quiet"])[0], 0)

    def test_a_build_without_its_tag_is_refused(self):
        self.assertEqual(self.source(build="121.1")[0], 1)
        for tag in ({"object": {"type": "commit", "sha": COMMIT}}, {"object": {"type": "tag", "sha": "gone"}}, {}):
            self.answers["git/ref/tags/build-120"] = tag
            self.assertEqual((self.source()[0], self.source()[2]), (1, False))
        self.assertEqual(self.source(build="120")[0], 1)

    def test_github_does_not_answer(self):
        def lost(path):
            raise linux.upload_approval.ApiError("GitHub API: lost")
        with mock.patch.object(linux.upload_approval, "_get", lost):
            self.assertEqual((self.source()[0], self.source()[2]), (1, False))


class WorkflowTests(unittest.TestCase):
    """linux-upload.yml: by hand, on main, the keys as short as they can be, nothing private handed out."""

    @classmethod
    def setUpClass(cls):
        import yaml
        with open(os.path.join(ROOT, ".github", "workflows", "linux-upload.yml"), encoding="utf-8") as f:
            cls.text = f.read()
        cls.flow = yaml.safe_load(cls.text)
        cls.jobs = cls.flow["jobs"]
        cls.steps = cls.jobs["probe"]["steps"]

    def step(self, name):
        return next(i for i, step in enumerate(self.steps) if step.get("name") == name)

    def test_by_hand_on_main_and_behind_the_check_of_the_environment(self):
        self.assertEqual(list(self.flow[True]), ["workflow_dispatch"])
        self.assertEqual({name: job["runs-on"] for name, job in self.jobs.items()},
                         {"setup": "ubuntu-24.04", "capability": "xcode-27", "probe": "ubuntu-24.04"})
        self.assertEqual(self.jobs["setup"]["if"], "github.ref == 'refs/heads/main'")
        self.assertEqual(self.jobs["capability"]["if"], "github.ref == 'refs/heads/main' && inputs.step == 'capability'")
        # The Mac's half first, and only when it was asked for: green, or not there at all.
        self.assertEqual(self.jobs["probe"]["if"], (
            "${{ !cancelled() && github.ref == 'refs/heads/main' && needs.setup.result == 'success' "
            "&& needs.capability.result == (inputs.step == 'capability' && 'success' || 'skipped') }}"))
        self.assertEqual((self.jobs["probe"]["needs"], self.jobs["probe"]["environment"]), (["setup", "capability"], "testflight-upload"))
        self.assertEqual((self.jobs["capability"]["needs"], self.jobs["capability"]["environment"]), ("setup", "testflight-upload"))
        self.assertIn("upload_approval.py check", self.jobs["setup"]["steps"][1]["run"])
        self.assertNotIn("environment", self.jobs["setup"])
        # Only whether the key lies where every workflow could read it, never the key.
        self.assertEqual(re.findall(r"\$\{\{ (secrets\..+?) \}\}", json.dumps(self.jobs["setup"])), ["secrets.DISTRIBUTION_KEY != ''"])
        self.assertIn("MISPLACED", self.jobs["setup"]["steps"][2]["env"])
        self.assertEqual(self.flow["concurrency"], {"group": "linux-upload", "cancel-in-progress": False})
        for permissions in [self.flow["permissions"]] + [job["permissions"] for job in self.jobs.values()]:
            self.assertNotIn("write", permissions.values())

    def test_the_first_choice_only_reads(self):
        step = self.flow[True]["workflow_dispatch"]["inputs"]["step"]
        self.assertEqual((step["default"], step["options"]), ("check", ["check", "certificate", "capability", "profile", "widget-look", "widget",
                                                                      "sign", "upload"]))

    def test_the_mac_has_the_key_only_for_the_export(self):
        steps = self.jobs["capability"]["steps"]
        names = [step.get("name") for step in steps]
        self.assertEqual(names[3:], ["A small app that asks for the right", "Still no build under way", "Key", "Switched on by Xcode's export",
                                     "Remove key and app"])
        # Asked again after the wait for a Mac (second check, K5).
        self.assertEqual((steps[4]["run"], self.jobs["capability"]["permissions"]),
                         ("python3 .github/scripts/linux_upload.py quiet", {"contents": "read", "actions": "read"}))
        self.assertEqual([re.findall(r"secrets\.(\w+)", json.dumps(step)) for step in steps],
                         [[], [], [], ["APPLE_TEAM_ID"], [], ["ASC_KEY_P8"], ["ASC_KEY_ID", "ASC_ISSUER_ID", "APPLE_TEAM_ID"], []])
        self.assertEqual(steps[6]["run"], 'KEY_PATH="$RUNNER_TEMP/keys/AuthKey.p8" python3 .github/scripts/app_right.py export "$SMALL"')
        self.assertEqual((steps[7]["if"], steps[7]["run"]), ("always()", 'rm -rf "$RUNNER_TEMP/keys" "$SMALL"'))

    def test_the_profile_changes_only_while_no_build_is_under_way(self):
        look = self.jobs["setup"]["steps"][-1]
        self.assertEqual((look["if"], look["run"]), (
            "${{ inputs.step == 'capability' || inputs.step == 'profile' || inputs.step == 'widget' }}",
            "python3 .github/scripts/linux_upload.py quiet"))
        run = self.steps[self.step("Keys") + 1]["run"]
        for asked, command in (("capability", "profile"), ("profile", "profile"), ("certificate", "certificate"), ("check", "check"),
                               ("widget-look", "widget"), ("widget", "widget --make")):
            with tempfile.TemporaryDirectory() as folder:
                with open(os.path.join(folder, "python3"), "w", encoding="utf-8") as f:
                    f.write(f'#!/bin/sh\nshift\necho "$@" >> {folder}/calls\n')
                os.chmod(os.path.join(folder, "python3"), 0o755)
                subprocess.run(["bash", "-e", "-c", run], check=True, env={"PATH": f"{folder}:{os.environ['PATH']}", "STEP": asked,
                                                                           "RUNNER_TEMP": folder, "BUILD": "", "COMMIT": ""})
                with open(os.path.join(folder, "calls"), encoding="utf-8") as f:
                    self.assertEqual(f.read().splitlines(), [command])

    def test_a_job_started_again_asks_once_more_for_a_build_under_way(self):
        """"Re-run failed jobs" does not run the job setup again (second check of A213, M2)."""
        first, again = self.jobs["setup"]["steps"][-1], self.steps[self.step("Keys") - 1]
        self.assertEqual(again["name"], "Still no build under way")
        self.assertEqual([again[key] for key in ("if", "run", "env")], [first[key] for key in ("if", "run", "env")])
        self.assertEqual(self.jobs["probe"]["permissions"]["actions"], "read")

    def test_the_rights_of_the_app_are_there_where_it_is_signed(self):
        self.assertEqual(self.steps[0]["with"]["sparse-checkout"].split(), [".github", "App/Signing"])
        import yaml
        with open(os.path.join(ROOT, ".github", "workflows", "testflight.yml"), encoding="utf-8") as f:
            jobs = yaml.safe_load(f)["jobs"]
        for name in ("release-linux", "release", "apple"):
            checkout = next(step for step in jobs[name]["steps"] if step.get("uses", "").startswith("actions/checkout@"))
            self.assertNotIn("sparse-checkout", checkout["with"], name)

    def test_the_tool_is_checked_before_it_runs_and_before_any_key_is_there(self):
        tool, keys = self.steps[self.step("Signing tool")], self.step("Keys")
        self.assertLess(self.step("Signing tool"), keys)
        self.assertLess(self.step("The unsigned app, file by file"), keys)
        self.assertRegex(tool["env"]["SHA256"], r"^[0-9a-f]{64}$")
        run = tool["run"]
        self.assertLess(run.index("sha256sum --check"), run.index("tar xzf"))
        for i, step in enumerate(self.steps):
            named = re.findall(r"secrets\.(\w+)", json.dumps(step))
            self.assertEqual(bool(named), i in (keys, keys + 1), step.get("name"))
        self.assertNotIn("secrets.", json.dumps(self.jobs["probe"].get("env")))

    def test_the_commit_is_the_builds_own_and_the_mac_says_what_it_built(self):
        source = self.jobs["setup"]["steps"][3]
        self.assertEqual((source["id"], source["run"]), (
            "source", 'python3 .github/scripts/linux_upload.py source --build "$BUILD" --archive-run "$ARCHIVE_RUN"'))
        self.assertEqual(source["env"]["ARCHIVE_RUN"], "${{ inputs.archive_run }}")
        self.assertEqual(self.jobs["setup"]["outputs"], {"commit": "${{ steps.source.outputs.commit }}"})
        self.assertEqual(self.jobs["probe"]["env"]["COMMIT"], "${{ needs.setup.outputs.commit }}")
        self.assertEqual(self.steps[self.step("The unsigned app")]["with"]["run-id"], "${{ inputs.archive_run }}")
        unpack = self.steps[self.step("The unsigned app, file by file")]["run"]
        self.assertTrue(unpack.endswith('--sha256 "$SHA256" --commit "$COMMIT"'))
        with open(os.path.join(ROOT, ".github", "workflows", "mac-proof.yml"), encoding="utf-8") as f:
            mac = f.read()
        # The Mac builds that commit from a fresh working copy (unsigned_archive.py build; test_unsigned_archive.py).
        self.assertIn('unsigned_archive.py build "$RUNNER_TEMP/handover" --commit "$COMMIT" --facts\n', mac)

    def test_the_keys_and_the_commands_word_for_word(self):
        # Every way a key could reach the log or a red could turn green is a change of these lines.
        self.assertEqual(self.steps[self.step("Keys")]["run"].splitlines(), [
            "umask 077", 'mkdir "$RUNNER_TEMP/keys"', """printf '%s\\n' "$KEY_P8" > "$RUNNER_TEMP/keys/AuthKey.p8\"""",
            "# Empty until Fuchs has stored it; `check` says so, every other step stops.",
            """[ -z "$DISTRIBUTION_KEY" ] || printf '%s\\n' "$DISTRIBUTION_KEY" > "$RUNNER_TEMP/keys/distribution.pem\""""])
        self.assertNotIn("||", self.steps[self.step("Keys") + 1]["run"])
        self.assertNotIn("continue-on-error", self.text)

    def test_the_shell_stops_after_a_signature_that_failed(self):
        run = self.steps[self.step("Keys") + 1]["run"]
        with tempfile.TemporaryDirectory() as folder:
            tool = os.path.join(folder, "python3")
            for red, code, calls in (("nothing", 0, ["sign", "upload"]), ("sign", 1, ["sign"]), ("upload", 1, ["sign", "upload"])):
                with open(tool, "w", encoding="utf-8") as f:
                    f.write(f'#!/bin/sh\necho "$2" >> {folder}/calls\n[ "$2" != {red} ]\n')
                os.chmod(tool, 0o755)
                done = subprocess.run(["bash", "-e", "-c", run], env={"PATH": f"{folder}:{os.environ['PATH']}", "STEP": "upload",
                                                                       "RUNNER_TEMP": folder, "BUILD": "120.1", "COMMIT": COMMIT}, check=False)
                with open(os.path.join(folder, "calls"), encoding="utf-8") as f:
                    self.assertEqual((done.returncode, f.read().split()), (code, calls))
                os.remove(os.path.join(folder, "calls"))

    def test_the_keys_go_and_nothing_signed_is_handed_out(self):
        last = self.steps[-1]
        self.assertEqual((last["name"], last["if"]), ("Remove keys", "always()"))
        for path in ("keys", "tree", "Albumist.ipa"):
            self.assertIn(f'"$RUNNER_TEMP/{path}"', last["run"])
        for word in ("upload-artifact", "actions/cache", "set -x"):
            self.assertNotIn(word, self.text)

    def test_no_input_reaches_a_script_as_text(self):
        for job in self.jobs.values():
            for step in job["steps"]:
                self.assertNotIn("${{", step.get("run", ""))


if __name__ == "__main__":
    unittest.main()
