"""Signing and uploading on Linux (linux_upload.py, ios_signature.py, linux-upload.yml; A221 b, E30-156, 24.12.2026).

fixtures/linux_upload: a program of a few lines for arm64 iOS as Albumist.app, signed by rcodesign 0.29.0 with a practice key
whose certificates were made for this (Test Pérson, TEST123456; the keys were thrown away). Apple is a stand-in that keeps what
it is asked. Nothing here reaches the network."""
import base64
import contextlib
import io
import json
import os
import plistlib
import re
import shutil
import stat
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
json.dump({{"arguments": sys.argv[1:-1], "mode": stat.S_IMODE(os.stat(pem).st_mode), "pem": pem,
           "keys": text.count("PRIVATE KEY") // 2, "certificates": text.count("BEGIN CERTIFICATE")}}, open(box + "/asked", "w"))
if os.path.exists(box + "/fail"):
    sys.exit("Error: no luck with {team}")
with tarfile.open({signed!r}) as tar:
    tar.extractall(box, filter="data")
shutil.copy(box + "/Albumist.app/Albumist", app)
shutil.copytree(box + "/Albumist.app/_CodeSignature", app + "/_CodeSignature")
"""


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

    def test_signed_and_read_again(self):
        linux.write_info(self.app, "120.1", COMMIT)
        result, _ = self.sign()
        self.assertIsNone(result)
        asked = self.asked()
        self.assertEqual((asked["mode"], asked["keys"], asked["certificates"]), (0o600, 1, 2))
        self.assertFalse(os.path.exists(asked["pem"]))  # the copy of the key is gone
        self.assertEqual(asked["arguments"][:2], ["sign", "--shallow"])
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
        contents = plistlib.loads(openssl("cms", "-verify", "-noverify", "-inform", "DER", "-in", fixture("prof.mobileprovision")))
        certificate = os.path.join(self.folder, "any.pem")
        openssl("req", "-x509", "-key", self.key, "-subj", "/CN=any", "-days", "2", "-out", certificate)
        for change in ({"get-task-allow": True}, {"application-identifier": f"{TEAM}.*"}, {"beta-reports-active": False}):
            with self.subTest(change):
                changed = {**contents, "Entitlements": {**contents["Entitlements"], **change}}
                profile = openssl("cms", "-sign", "-nodetach", "-binary", "-signer", certificate, "-inkey", self.key,
                                  "-outform", "DER", data=plistlib.dumps(changed))
                self.assertIn("exactly the rights of an App Store build", str(self.sign(profile)[0]))


class Apple:
    """App Store Connect as far as the script asks it. `refuse` answers a question with an error, `calls` keeps them all."""

    def __init__(self):
        self.calls, self.refuse, self.certificates, self.profiles, self.builds = [], {}, [], [], []
        self.states = [{"state": "PROCESSING"}, {"state": "COMPLETE", "warnings": [{"code": "90000", "description": "Kleinigkeit"}]}]
        self.next_build = self.build("120.1")
        self.parts, self.put, self.notes = [(0, 6), (6, None)], b"", None
        self.signer = None

    @staticmethod
    def build(version, audience="INTERNAL_ONLY", state="VALID", symbols=True, rights=None):
        return {"version": version, "processingState": state, "buildAudienceType": audience, "rights": {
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
                    "bundleId": linux.BUNDLE, "includesSymbols": b["symbols"], "sdkBuild": "24B8117", "minimumOsVersion": "26.0",
                    "locales": ["de", "en"] if b["version"] == "120" else ["en", "de"],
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

    def GET_bundleIds(self, path, parameters, body):
        return {"data": [{"id": "bundle", "attributes": {"identifier": linux.BUNDLE, "seedId": TEAM}}]}

    def GET_profiles(self, path, parameters, body):
        return {"data": self.profiles}

    def POST_profiles(self, path, parameters, body):
        held = body["data"]["relationships"]
        self.profiles.append({"id": "p", "attributes": {
            "name": body["data"]["attributes"]["name"], "profileType": body["data"]["attributes"]["profileType"],
            "profileState": "ACTIVE", "profileContent": base64.b64encode(ios_signature.read(fixture("prof.mobileprovision"))).decode()},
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
        self.sum = body["data"]["attributes"]["sourceFileChecksums"]["file"]
        return {}

    def GET_buildUploads(self, path, parameters, body):
        state = self.states.pop(0) if len(self.states) > 1 else self.states[0]
        if state["state"] == "COMPLETE" and self.next_build not in self.builds:
            self.builds.insert(0, self.next_build)
        return {"data": {"id": "up", "attributes": {"state": state}}}


class AppleTests(Folder):
    """Every question to Apple, with every answer that is not the hoped-for one."""

    @classmethod
    def setUpClass(cls):
        folder = tempfile.TemporaryDirectory()
        cls.addClassCleanup(folder.cleanup)
        cls.keys = folder.name
        for name in ("mine", "other"):
            openssl("genrsa", "-out", os.path.join(cls.keys, name), "2048")
        openssl("genpkey", "-algorithm", "EC", "-pkeyopt", "ec_paramgen_curve:P-256", "-out", os.path.join(cls.keys, "ec"))
        openssl("genrsa", "-out", os.path.join(cls.keys, "short"), "1024")
        with open(os.path.join(cls.keys, "text"), "w", encoding="utf-8") as f:
            f.write("DISTRIBUTION_KEY\n")

    def setUp(self):
        super().setUp()
        self.apple = Apple()
        self.apple.signer = self.certificate_for
        self.apple.builds = [self.apple.build("120"), self.apple.build("119")]
        self.apple.certificates = [self.certificate_for(self.request("other"), "old")]
        self.key("mine")
        for patch in (mock.patch.object(linux, "answer", self.apple.answer), mock.patch.object(linux, "token", lambda: "jwt"),
                      mock.patch.object(linux, "time", Clock())):
            self.enterContext(patch)

    def key(self, name):
        self.enterContext(mock.patch.dict(os.environ, {"DISTRIBUTION_KEY_PATH": os.path.join(self.keys, name)}))

    def certificate_for(self, request, identity, ends="2036-12-24T00:00:00.000+00:00", kind="DISTRIBUTION"):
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
                                               "expirationDate": ends, "name": f"Apple Distribution: {PERSON} ({TEAM})",
                                               "displayName": PERSON, "serialNumber": "5E71A1"}}

    def request(self, name):
        return openssl("req", "-new", "-key", os.path.join(self.keys, name), "-subj", "/CN=any").decode()

    def run_it(self, *arguments):
        """Exit code and output; the output must never hold anything private."""
        with mock.patch.dict(os.environ, {"APPLE_TEAM_ID": TEAM}):
            code, out = self.quietly(linux.main, list(arguments))
        for private in (TEAM, PERSON, "5E71A1", "PRIVATE KEY"):
            self.assertNotIn(private, out)
        return code, out

    def writes(self):
        return [call for call in self.apple.calls if call[0] != "GET"]

    # check

    def test_check_only_reads(self):
        self.apple.certificates.append(self.certificate_for(self.request("other"), "dev", kind="DEVELOPMENT"))
        code, out = self.run_it("check")
        self.assertEqual((code, self.writes()), (0, []))
        self.assertIn("1 DEVELOPMENT, 1 DISTRIBUTION", out)
        self.assertIn("newest build 120: VALID", out)
        self.assertIn('"application-identifier": "<team>.app.albumist.ios"', out)
        self.assertIn("distribution key: there, no certificate for it yet", out)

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
        self.apple.certificates = [self.certificate_for(self.request("mine"), "mine", ends="2026-01-01T00:00:00.000+00:00")]
        self.assertIn("has ended", self.run_it("certificate")[1])
        self.apple.certificates = [self.certificate_for(self.request("mine"), "mine")]
        self.apple.profiles = [{"id": "p", "attributes": {"name": linux.PROFILE, "profileType": "IOS_APP_STORE", "profileState": "INVALID"},
                                "relationships": {"certificates": {"data": [{"id": "mine"}]}}}]
        code, out = self.run_it("certificate")
        self.assertEqual((code, self.writes()), (1, []))
        self.assertIn("not one for this certificate", out)

    def test_reading_is_repeated_and_gives_up(self):
        self.apple.refuse["GET", "apps"] = [503, TimeoutError("lang"), 429]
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

    def sign_fixture(self):
        """`sign` around the app that is signed already; the signing itself is SigningTests'."""
        self.run_it("certificate")
        payload = os.path.join(self.folder, "tree", "Payload")
        os.makedirs(payload)
        shutil.move(self.signed(), payload)
        os.makedirs(os.path.join(self.folder, "tree", "Symbols"))
        open(os.path.join(self.folder, "tree", "Symbols", "A.symbols"), "w").close()
        ipa = os.path.join(self.folder, "a.ipa")
        with mock.patch.object(linux, "write_info", lambda app, number, commit: "0.1.0"), \
                mock.patch.object(linux, "sign_app") as signed:
            code, out = self.run_it("sign", os.path.join(self.folder, "tree"), ipa, "--build", "120.1", "--commit", COMMIT)
        self.assertEqual(signed.call_args.args[4], linux.APPLE_ROOT)
        return code, out, ipa

    def test_other_rights_than_the_newest_build_stop_before_anything_is_sent(self):
        self.apple.builds = [self.apple.build("120", rights={"aps-environment": "production"})]
        code, out, ipa = self.sign_fixture()
        self.assertEqual((code, os.path.exists(ipa)), (1, False))
        self.assertIn("rights: build 120 from Xcode", out)

    def test_rights_apple_does_not_name_are_said_out_loud(self):
        self.apple.builds[0]["rights"] = {}
        code, out, _ = self.sign_fixture()
        self.assertEqual(code, 0, out)
        self.assertIn("::warning::Apple names no rights for build 120", out)
        self.apple.next_build["rights"] = {}
        code, out = self.upload()
        self.assertEqual(code, 1)
        self.assertIn("build 120.1 is not known to be like build 120", out)

    def test_sign_writes_an_ipa_with_the_symbols(self):
        code, out, ipa = self.sign_fixture()
        self.assertEqual(code, 0, out)
        self.assertIn("rights: the 4 of build 120 from Xcode, no other", out)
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

    def upload(self, **change):
        return self.run_it("upload", self.ipa(**change), "--build", "120.1")

    def test_a_probe_goes_up_and_is_compared(self):
        code, out = self.upload()
        self.assertEqual(code, 0, out)
        self.assertEqual(self.apple.asked, {"cfBundleShortVersionString": "0.1.0", "cfBundleVersion": "120.1", "platform": "IOS"})
        with open(os.path.join(self.folder, "probe.ipa"), "rb") as f:
            self.assertEqual(self.apple.put, f.read())
        self.assertEqual((self.apple.file["uti"], self.apple.file["assetType"]), ("com.apple.ipa", "ASSET"))
        self.assertEqual(self.apple.sum, {"algorithm": "SHA_256", "hash": linux.sha256(os.path.join(self.folder, "probe.ipa"))})
        self.assertNotIn(("DELETE", "buildUploads/up"), self.apple.calls)
        self.assertIn("Apple, warnings: 90000: Kleinigkeit", out)
        self.assertIn("audience INTERNAL_ONLY", out)
        self.assertIn("build 120.1 is like build 120 in Apple's eyes", out)
        self.assertIn("dieselbe App wie Build 120", self.apple.notes)

    def test_nothing_is_sent_when_the_probe_does_not_fit(self):
        newer = [self.apple.build("121")] + self.apple.builds
        there = [self.apple.build("120.1")] + self.apple.builds
        for builds, change, words in ((newer, {}, "the newest build is 121"), (there, {}, "build 120.1 is there already"),
                                      ([], {}, "no build from testflight.yml"), (None, {"CFBundleVersion": "120.2"}, "not the probe"),
                                      (None, {"TFInternalTestingOnly": False}, "not the probe"),
                                      (None, {"TFInternalTestingOnly": "YES"}, "not the probe")):
            with self.subTest(words, change=change):
                kept = self.apple.builds
                self.apple.builds = kept if builds is None else builds
                code, out = self.upload(**change)
                self.assertEqual((code, self.writes()), (1, []))
                self.assertIn(words, out)
                self.apple.builds = kept

    def test_a_part_is_sent_again_and_then_given_up(self):
        real, times = self.apple.answer, []

        def answer(request, timeout=60):
            if request.method == "PUT":
                times.append(request.full_url)
                if len(times) <= self.lost:
                    raise urllib.error.URLError("weg")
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
        self.apple.parts = [(0, 6), (7, None)]
        code, out = self.upload()
        self.assertEqual((code, self.apple.put, self.writes()[-1]), (1, b"", ("DELETE", "buildUploads/up")))

    def test_the_last_step_refused_or_unclear(self):
        self.apple.refuse["PATCH", "buildUploadFiles"] = [409]
        self.assertEqual((self.upload()[0], self.writes()[-1]), (1, ("DELETE", "buildUploads/up")))
        self.apple.calls.clear()
        self.apple.refuse["PATCH", "buildUploadFiles"] = [TimeoutError("lang")]
        code, out = self.upload()
        self.assertEqual(code, 0, out)
        self.assertIn("no clear answer to the last step", out)
        self.assertNotIn(("DELETE", "buildUploads/up"), self.apple.calls)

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
        self.assertIn("upload: no answer from Apple in 30 minutes", out)
        self.assertNotIn(("DELETE", "buildUploads/up"), self.apple.calls)

    def test_a_build_apple_finds_invalid_or_for_everyone_or_different(self):
        for build, words in ((self.apple.build("120.1", state="INVALID"), "Apple did not accept the build"),
                             (self.apple.build("120.1", audience="APP_STORE_ELIGIBLE"), "audience: build 120"),
                             (self.apple.build("120.1", symbols=False), "includesSymbols: build 120 true, build 120.1 false"),
                             (self.apple.build("120.1", rights={"keychain-access-groups": "x"}), "rights: build 120")):
            with self.subTest(words):
                self.apple.builds = [b for b in self.apple.builds if b["version"] != "120.1"]
                self.apple.next_build, self.apple.states = build, [{"state": "COMPLETE"}]
                code, out = self.upload()
                self.assertEqual(code, 1)
                self.assertIn(words, out)

    def test_a_newest_build_open_to_everyone_never_makes_an_open_probe_right(self):
        self.apple.builds = [self.apple.build("120", audience="APP_STORE_ELIGIBLE")]
        self.apple.next_build = self.apple.build("120.1", audience="APP_STORE_ELIGIBLE")
        self.assertEqual(self.upload()[0], 1)

    def test_what_to_test_is_only_a_warning(self):
        self.apple.refuse["POST", "betaBuildLocalizations"] = [409]
        code, out = self.upload()
        self.assertEqual(code, 0)
        self.assertIn('::warning::"Was testen" is not set', out)

    def test_it_never_revokes_or_deletes_anything_but_its_own_upload(self):
        with open(linux.__file__, encoding="utf-8") as f:
            self.assertEqual(re.findall(r'call\("DELETE", (.+?)\)', f.read()), ['f"buildUploads/{made}"'])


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
        for job in self.jobs.values():
            self.assertEqual(job["if"], "github.ref == 'refs/heads/main'")
            self.assertEqual(job["runs-on"], "ubuntu-24.04")
        self.assertEqual((self.jobs["probe"]["needs"], self.jobs["probe"]["environment"]), ("setup", "testflight-upload"))
        self.assertIn("upload_approval.py check", self.jobs["setup"]["steps"][1]["run"])
        self.assertNotIn("environment", self.jobs["setup"])
        self.assertNotIn("secrets.", json.dumps(self.jobs["setup"]))
        self.assertEqual(self.flow["concurrency"], {"group": "linux-upload", "cancel-in-progress": False})
        for permissions in [self.flow["permissions"]] + [job["permissions"] for job in self.jobs.values()]:
            self.assertNotIn("write", permissions.values())

    def test_the_first_choice_only_reads(self):
        step = self.flow[True]["workflow_dispatch"]["inputs"]["step"]
        self.assertEqual((step["default"], step["options"]), ("check", ["check", "certificate", "sign", "upload"]))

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
