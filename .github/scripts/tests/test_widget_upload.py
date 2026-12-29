"""The one extension that is signed and uploaded on Linux, and what it needs at Apple (linux_upload.py; A213, E30-181, 28.12.2026).

fixtures/linux_upload_widget: the app of fixtures/linux_upload with an extension of the same few lines inside, signed by the real
rcodesign 0.29.0 through linux_upload.write_info and sign_app, with a practice key whose certificates were made for this and thrown away.
Every case that must not reach Apple stops before anything is sent."""
import base64
import json
import os
import plistlib
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unittest
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
FIXTURE = os.path.join(HERE, "fixtures", "linux_upload_widget")
sys.path.insert(0, os.path.dirname(HERE))
sys.path.insert(0, HERE)
import ios_signature  # noqa: E402
import linux_upload as linux  # noqa: E402
import test_linux_upload as base  # noqa: E402

TEAM, COMMIT = base.TEAM, base.COMMIT
FOUR = {"com.apple.developer.team-identifier": TEAM, "get-task-allow": False, "beta-reports-active": True}


def fixture(name):
    return os.path.join(FIXTURE, name)


# Puts the fixture's signature into the program it is asked for. `leave`: the extension stays unsigned; `apps`: it gets the app's.
FAKE_TOOL = """#!{python}
import json, os, shutil, sys, tarfile
program, box = sys.argv[-1], {box!r}
with open(sys.argv[sys.argv.index("--entitlements-xml-file") + 1], "rb") as f:
    rights = f.read().decode()
pem = sys.argv[sys.argv.index("--pem-file") + 1]
with open(box + "/asked", "a") as f:
    f.write(json.dumps([os.path.basename(program), rights, pem]) + "\\n")
with tarfile.open({signed!r}) as tar:
    tar.extractall(box, filter="data")
widget = program.endswith(".appex")
if widget and os.path.exists(box + "/leave"):
    sys.exit(0)
app = box + "/Albumist.app"
source = app + "/PlugIns/AlbumistWidget.appex" if widget else app
if widget and os.path.exists(box + "/apps"):
    shutil.copy(app + "/Albumist", program + "/AlbumistWidget")
else:
    shutil.copy(source + "/" + ("AlbumistWidget" if widget else "Albumist"), program)
shutil.copytree(source + "/_CodeSignature", program + "/_CodeSignature")
"""


class WidgetCase(base.Folder):
    """An app with the extension, as the Mac hands it over."""

    def setUp(self):
        super().setUp()
        self.box = os.path.join(self.folder, "box")
        os.mkdir(self.box)
        tool = os.path.join(self.folder, "rcodesign")
        with open(tool, "w", encoding="utf-8") as f:
            f.write(FAKE_TOOL.format(python=sys.executable, box=self.box, signed=fixture("signed-app.tar.gz")))
        os.chmod(tool, 0o755)
        self.enterContext(mock.patch.dict(os.environ, {"RCODESIGN": tool}))
        self.key = os.path.join(self.folder, "key.pem")
        base.openssl("genrsa", "-out", self.key, "2048")
        self.fresh()

    def fresh(self):
        self.app = os.path.join(self.folder, "Albumist.app")
        shutil.rmtree(self.app, ignore_errors=True)
        with tarfile.open(fixture("signed-app.tar.gz")) as tar:
            tar.extractall(self.folder, filter="data")
        self.widget = os.path.join(self.app, linux.EXTENSION)
        for program in (self.app, self.widget):
            shutil.rmtree(os.path.join(program, "_CodeSignature"))
            os.remove(os.path.join(program, "embedded.mobileprovision"))
            self.change(program, CFBundleVersion="1")
        info = linux.info_in(self.app)
        del info[linux.INTERNAL_KEY]
        linux.write_plist(self.app, {**info, "AlbumistCommit": "unsigned"})

    def change(self, program, **values):
        linux.write_plist(program, {**linux.info_in(program), **values})

    def sign(self, widget="own", number="120.1"):
        """What write_info and sign_app stop with, None when all is well. `widget`: its profile, the fixture's own by default."""
        def both():
            linux.write_info(self.app, number, COMMIT)
            linux.sign_app(self.app, self.key, ios_signature.read(fixture("dist.der")), ios_signature.read(base.fixture("prof.mobileprovision")),
                           fixture("root.pem"), widget=ios_signature.read(fixture("widget.mobileprovision")) if widget == "own" else widget)
        return self.quietly(both)[0]

    def asked(self):
        path = os.path.join(self.box, "asked")
        if not os.path.exists(path):
            return []
        with open(path, encoding="utf-8") as f:
            return [json.loads(line) for line in f]


class ExtensionTests(WidgetCase):
    def test_the_extension_first_then_the_app_each_with_its_own_rights(self):
        self.assertIsNone(self.sign())
        asked = self.asked()
        self.assertEqual([name for name, _, _ in asked], ["AlbumistWidget.appex", "Albumist.app"])
        self.assertEqual([plistlib.loads(rights.encode()) for _, rights, _ in asked], [
            {"application-identifier": f"{TEAM}.{linux.WIDGET}", **FOUR}, {"application-identifier": f"{TEAM}.{linux.BUNDLE}", **FOUR}])
        self.assertFalse(any(os.path.exists(pem) for _, _, pem in asked))  # no copy of the key stays
        for program in (self.app, self.widget):
            self.assertEqual(ios_signature.problems(program, fixture("root.pem")), [])

    def test_the_apps_own_right_never_goes_to_the_extension(self):
        self.assertEqual(set(linux.rights_of(linux.contents(ios_signature.read(fixture("widget.mobileprovision"))), linux.WIDGET)),
                         set(linux.RIGHTS))
        with self.asking(linux.SWITCHED_ON):  # E30-176: only the app asks for it, and its profile must give it
            self.assertEqual(set(linux.rights_of(linux.contents(ios_signature.read(fixture("widget.mobileprovision"))), linux.WIDGET)),
                             set(linux.RIGHTS))
            self.assertIn("the profile does not give com.apple.developer.background-tasks", str(self.sign()))
        self.assertEqual(self.asked(), [])

    def test_one_number_for_both_and_nothing_else_changes(self):
        before = linux.info_in(self.widget)
        self.assertEqual(linux.write_info(self.app, "129", COMMIT), "0.1.0")
        self.assertEqual(linux.info_in(self.widget), {**before, "CFBundleVersion": "129"})
        self.assertEqual({key: linux.info_in(self.app)[key] for key in ("CFBundleVersion", linux.INTERNAL_KEY)},
                         {"CFBundleVersion": "129", linux.INTERNAL_KEY: True})

    def test_every_other_program_stops_before_anything_is_signed(self):
        def second():
            shutil.copytree(self.widget, os.path.join(self.app, "PlugIns", "Second.appex"))

        def empty(name):
            return lambda: os.makedirs(os.path.join(self.app, name))

        def program(name):
            def copy():
                os.makedirs(os.path.dirname(os.path.join(self.app, name)), exist_ok=True)
                shutil.copy(os.path.join(self.app, "Albumist"), os.path.join(self.app, name))
            return copy

        for spoil, words in ((second, "PlugIns/Second.appex/AlbumistWidget would need"),
                             (empty("PlugIns/Second.appex"), "PlugIns/Second.appex would need"),
                             (empty("Extensions/Second.appex"), "Extensions/Second.appex would need"),
                             (empty("Watch/Albumist.app"), "Watch/Albumist.app would need"),
                             (empty("AppClips/Clip.APP"), "AppClips/Clip.APP would need"),
                             (program("Frameworks/libMore.dylib"), "Frameworks/libMore.dylib would need"),
                             (program("PlugIns/AlbumistWidget.appex/more"), "PlugIns/AlbumistWidget.appex/more would need"),
                             (empty("PlugIns/AlbumistWidget.appex/Frameworks/More.framework"), "More.framework would need")):
            with self.subTest(words):
                self.fresh()
                spoil()
                self.assertIn(words, str(self.sign()))
        self.assertEqual(self.asked(), [])

    def test_an_extension_that_is_not_ours_stops(self):
        for change, words in (({"CFBundleIdentifier": "app.albumist.ios.other"}, "its identifier is app.albumist.ios.other, not app.albumist.ios.widget"),
                              ({"CFBundleIdentifier": linux.BUNDLE}, "its identifier is app.albumist.ios, not"),
                              ({"NSExtension": {"NSExtensionPointIdentifier": "com.apple.share-services"}}, "its kind is com.apple.share-services"),
                              ({"NSExtension": {}}, "is no extension: KeyError"),
                              ({"NSExtension": "widget"}, "is no extension: TypeError"),
                              ({"CFBundleShortVersionString": "0.2.0"}, "its CFBundleShortVersionString is 0.2.0, not 0.1.0"),
                              ({"CFBundleVersion": "2"}, "its CFBundleVersion is 2, not 1"),
                              ({"CFBundleExecutable": "Nothing"}, "PlugIns/AlbumistWidget.appex/AlbumistWidget would need"),
                              ({"CFBundleExecutable": "../../Albumist"}, "PlugIns/AlbumistWidget.appex/AlbumistWidget would need")):
            with self.subTest(words):
                self.fresh()
                self.change(self.widget, **change)
                self.assertIn(words, str(self.sign()))
        self.assertEqual(self.asked(), [])

    def test_a_number_that_got_lost_between_the_two_stops(self):
        # Apple refuses a build whose extension bears another number: so the last look before the signature asks again.
        linux.write_info(self.app, "120.1", COMMIT)
        self.change(self.widget, CFBundleVersion="120")
        problem, _ = self.quietly(linux.sign_app, self.app, self.key, b"", b"", "", widget=b"x")
        self.assertIn("its CFBundleVersion is 120, not 120.1", str(problem))

    def test_an_empty_extension_stops(self):
        os.remove(os.path.join(self.widget, "AlbumistWidget"))
        self.assertIn("holds no program", str(self.sign()))
        shutil.rmtree(self.widget)
        os.makedirs(self.widget)
        self.assertIn("is no extension: FileNotFoundError", str(self.sign()))
        self.assertEqual(self.asked(), [])

    def test_without_its_own_profile_nothing_is_signed(self):
        other = base.profile_with({}, {"application-identifier": f"{TEAM}.{linux.WIDGET}", "com.apple.developer.team-identifier": "OTHER98765"})
        for profile, words in ((None, "needs a profile of its own (linux-upload.yml, step widget)"),
                               (ios_signature.read(base.fixture("prof.mobileprovision")), "exactly the rights of an App Store build"),
                               (base.profile_with({}, {"application-identifier": f"{TEAM}.*"}), "exactly the rights of an App Store build"),
                               (other, "exactly the rights of an App Store build")):
            with self.subTest(words):
                self.fresh()
                self.assertIn(words, str(self.sign(widget=profile)))
        self.assertEqual(self.asked(), [])

    def test_two_teams_stop(self):
        rights = linux.rights_of
        with mock.patch.object(linux, "rights_of", lambda profile, bundle: {
                **rights(profile, bundle), **({"com.apple.developer.team-identifier": "OTHER98765"} if bundle == linux.WIDGET else {})}):
            self.assertIn("of two teams", str(self.sign()))
        self.assertEqual(self.asked(), [])

    def test_an_extension_that_stays_unsigned_or_gets_the_apps_signature_is_found(self):
        for mode, words in (("leave", "the signature of PlugIns/AlbumistWidget.appex does not hold: "), ("apps", "it names another app")):
            with self.subTest(mode):
                self.fresh()
                self.strip()
                open(os.path.join(self.box, mode), "w").close()
                self.assertIn(words, str(self.sign()))
                os.remove(os.path.join(self.box, mode))

    def strip(self):
        """The fixture's program still holds its signature; here it is as the Mac's linker leaves it."""
        path = os.path.join(self.widget, "AlbumistWidget")
        data = ios_signature.read(path)
        with open(path, "wb") as f:
            f.write(data.replace(b"\xfa\xde\x0c\xc0", b"\0\0\0\0"))

    def test_other_rights_in_the_extensions_signature_are_found(self):
        real = ios_signature.Signature.entitlements
        with mock.patch.object(ios_signature.Signature, "entitlements", property(lambda s: {
                **real.fget(s), **({"com.apple.security.application-groups": ["group.x"]} if s.identifier == linux.WIDGET else {})})):
            self.assertIn("the signature of PlugIns/AlbumistWidget.appex gives other rights than the profile", str(self.sign()))

    def test_an_app_without_it_is_signed_as_before(self):
        shutil.rmtree(os.path.join(self.app, "PlugIns"))
        self.assertIsNone(linux.extension_of(self.app))
        self.sign(widget=None)
        self.assertEqual([name for name, _, _ in self.asked()], ["Albumist.app"])


class Apple(base.Apple):
    """The stand-in with identifiers that can be made. `made` changes what Apple answers to a new one."""

    def __init__(self):
        super().__init__()
        self.identifiers, self.made, self.widget_rights = [self.identifier("bundle", linux.BUNDLE)], {}, {}

    @staticmethod
    def identifier(name, identifier, platform="IOS", team=TEAM):
        return {"id": name, "attributes": {"identifier": identifier, "platform": platform, "seedId": team}}

    def GET_bundleIds(self, path, parameters, body):
        if "/" in path:
            return self.capabilities_of(path, parameters)
        return {"data": [i for i in self.identifiers if parameters["filter[identifier]"] in i["attributes"]["identifier"]]}

    def POST_bundleIds(self, path, parameters, body):
        asked = body["data"]["attributes"]
        assert set(asked) == {"identifier", "name", "platform"} and asked["platform"] == "IOS", asked
        assert asked["name"].replace(" ", "").isalnum(), "Apple takes only letters, digits and spaces in a name"
        self.identifiers.append(self.identifier("new", asked["identifier"], **self.made))
        return {"data": self.identifiers[-1]}

    def POST_profiles(self, path, parameters, body):
        identifier = body["data"]["relationships"]["bundleId"]["data"]["id"]
        assert identifier in [i["id"] for i in self.identifiers]
        body["data"]["relationships"]["bundleId"]["data"]["id"] = "bundle"  # what the stand-in below knows
        answer = super().POST_profiles(path, parameters, body)
        if identifier != "bundle":
            self.profiles[-1]["id"] = "w"
            self.profiles[-1]["attributes"]["profileContent"] = base64.b64encode(base.profile_with({}, {
                "application-identifier": f"{TEAM}.{linux.WIDGET}", **self.widget_rights})).decode()
        return answer


class WidgetAtAppleTests(base.AppleCase):
    """The step `widget`: what is missing, one attempt each, and nothing else."""

    BOTH = [("POST", "bundleIds"), ("POST", "profiles")]

    def setUp(self):
        with mock.patch.object(base, "Apple", Apple):
            super().setUp()
        self.assertEqual(self.run_it("certificate")[0], 0)
        self.apple.calls.clear()

    def run_it(self, *arguments):
        self.apple.calls.clear()
        return super().run_it(*arguments)

    def test_the_look_writes_nothing_and_says_what_is_missing(self):
        code, out = self.run_it("widget")
        self.assertEqual((code, self.writes()), (0, []))
        self.assertIn("identifier app.albumist.ios.widget: missing; to be made as 'Albumist Widget', for iOS, no right switched on", out)
        self.assertIn("profile 'Albumist Linux upload widget (A213)': missing; to be made for this identifier and our one certificate", out)
        self.assertIn("only looked: nothing was made or changed; the step widget makes what is missing", out)

    def test_both_are_made_once_and_the_apps_profile_stays(self):
        before = json.dumps(self.apple.profiles)
        code, out = self.run_it("widget", "--make")
        self.assertEqual((code, self.writes()), (0, self.BOTH), out)
        self.assertEqual(json.dumps(self.apple.profiles[:1]), before)
        self.assertIn("identifier: made", out)
        self.assertIn("profile: made, and it gives exactly the rights of an App Store build", out)
        self.assertIn("the app's own profile: as before", out)
        for arguments in (("widget",), ("widget", "--make")):
            code, out = self.run_it(*arguments)
            self.assertEqual((code, self.writes()), (0, []))
            self.assertEqual(out.count("there already"), 2)

    def test_what_an_attempt_left_out_is_made_by_the_next(self):
        for kind, left in (("bundleIds", self.BOTH), ("profiles", self.BOTH[1:])):
            for trouble in (409, TimeoutError("lang")):  # refused, or nobody knows
                with self.subTest(kind=kind, trouble=trouble):
                    self.apple.identifiers, self.apple.profiles = self.apple.identifiers[:1], self.apple.profiles[:1]
                    self.apple.refuse["POST", kind] = [trouble]
                    code, out = self.run_it("widget", "--make")
                    self.assertEqual((code, self.writes()), (1, self.BOTH[:self.BOTH.index(("POST", kind)) + 1]))  # each asked once
                    code, _ = self.run_it("widget", "--make")
                    self.assertEqual((code, self.writes()), (0, left))

    def test_an_answer_that_got_lost_is_found_by_the_look(self):
        real = self.apple.POST_bundleIds

        def lost(*arguments):
            real(*arguments)
            raise TimeoutError("lang")
        self.apple.POST_bundleIds = lost
        self.assertEqual((self.run_it("widget", "--make")[0], self.writes()), (1, self.BOTH[:1]))
        del self.apple.POST_bundleIds
        code, out = self.run_it("widget")
        self.assertEqual((code, self.writes()), (0, []))
        self.assertIn("identifier app.albumist.ios.widget: there already", out)
        self.assertEqual((self.run_it("widget", "--make")[0], self.writes()), (0, self.BOTH[1:]))

    def test_what_is_there_and_not_right_stays_and_stops(self):
        self.assertEqual(self.run_it("widget", "--make")[0], 0)
        right, profiles = self.apple.identifiers[1], self.apple.profiles

        def profile(**change):
            entry = json.loads(json.dumps(profiles[1]))
            entry["relationships"]["certificates"]["data"] = change.pop("certificates", entry["relationships"]["certificates"]["data"])
            entry["attributes"].update(change)
            return [profiles[0], entry]

        apps = profiles[0]["attributes"]["profileContent"]
        for identifiers, held, words in (
                ([Apple.identifier("w", linux.WIDGET, platform="MAC_OS")], profiles, "not for iOS and the app's own team"),
                ([Apple.identifier("w", linux.WIDGET, team="OTHER98765")], profiles, "not for iOS and the app's own team"),
                ([right, right], profiles, "2 identifiers"),
                ([], profiles, "0 identifiers app.albumist.ios.widget and a profile for it"),
                ([right], profile(certificates=[{"id": "old"}]), "not one for this certificate"),
                ([right], profile(profileState="INVALID"), "it is INVALID: linux-upload.yml, step profile, makes it anew"),
                ([right], profile(profileType="IOS_APP_DEVELOPMENT"), "not one for this certificate"),
                ([right], profile(profileContent=apps), "exactly the rights of an App Store build")):
            for arguments in (("widget",), ("widget", "--make")):
                with self.subTest(words, arguments=arguments):
                    self.apple.identifiers = [self.apple.identifiers[0], *identifiers]
                    self.apple.profiles = held
                    code, out = self.run_it(*arguments)
                    self.assertEqual((code, self.writes()), (1, []))
                    self.assertIn(words, out)

    def test_an_answer_of_apple_that_is_not_right_is_red(self):
        self.apple.made = {"platform": "MAC_OS"}
        code, out = self.run_it("widget", "--make")
        self.assertEqual((code, self.writes()), (1, self.BOTH[:1]))
        self.apple.identifiers.pop()
        self.apple.made, self.apple.widget_rights = {}, {"get-task-allow": True}
        code, out = self.run_it("widget", "--make")
        self.assertEqual((code, self.writes()), (1, self.BOTH))
        self.assertIn("exactly the rights of an App Store build", out)

    def test_the_apps_profile_gone_invalid_is_red(self):
        real = self.apple.POST_bundleIds

        def harm(*arguments):
            self.apple.profiles[0]["attributes"]["profileState"] = "INVALID"
            return real(*arguments)
        self.apple.POST_bundleIds = harm
        code, out = self.run_it("widget", "--make")
        self.assertEqual((code, self.writes()), (1, self.BOTH))
        self.assertIn("the app's own profile is not as it was", out)

    def test_what_can_stop_it_is_asked_before_anything_is_made(self):
        apps, identifier = self.apple.profiles[0], self.apple.identifiers[0]
        invalid = {**apps, "attributes": {**apps["attributes"], "profileState": "INVALID"}}
        twice = [{**apps, "id": n, "attributes": {**apps["attributes"], "name": linux.WIDGET_PROFILE}} for n in ("w1", "w2")]
        for profiles, team, words in (([], TEAM, "the app's own profile is missing"), ([invalid], TEAM, "the app's own profile is INVALID"),
                                      ([apps], None, "its team unknown"), ([apps, *twice], TEAM, "more than one profile named")):
            for arguments in (("widget",), ("widget", "--make")):
                with self.subTest(words, arguments=arguments):
                    self.apple.profiles = list(profiles)
                    self.apple.identifiers = [{**identifier, "attributes": {**identifier["attributes"], "seedId": team}}]
                    code, out = self.run_it(*arguments)
                    self.assertEqual((code, self.writes()), (1, []))
                    self.assertIn(words, out)

    def test_no_certificate_makes_nothing(self):
        self.key("again")
        for arguments in (("widget",), ("widget", "--make")):
            code, out = self.run_it(*arguments)
            self.assertEqual((code, self.writes()), (1, []))
            self.assertIn("no certificate for this key", out)

    def test_check_names_it(self):
        self.assertIn("- extension: 0 identifiers app.albumist.ios.widget, its profile missing\n", self.run_it("check")[1])
        self.run_it("widget", "--make")
        code, out = self.run_it("check")
        self.assertEqual((code, self.writes()), (0, []))
        self.assertIn("- extension: 1 identifiers app.albumist.ios.widget, its profile ACTIVE\n", out)

    def test_a_build_with_the_widget_needs_its_profile(self):
        """`sign` around a finished signature: without the profile it stops, with it the extension's own one goes in."""
        tree = os.path.join(self.folder, "tree")
        for made in (False, True):
            with self.subTest(made=made):
                shutil.rmtree(tree, ignore_errors=True)
                os.makedirs(os.path.join(tree, "Payload"))
                with tarfile.open(fixture("signed-app.tar.gz")) as tar:
                    tar.extractall(os.path.join(tree, "Payload"), filter="data")
                os.makedirs(os.path.join(tree, "Symbols"))
                open(os.path.join(tree, "Symbols", "A.symbols"), "w").close()
                # The big self-test, which every build for Fuchs alone holds (owner_build.py asks for its mark before the signature).
                with open(os.path.join(tree, "Payload", "Albumist.app", "Selbsttest"), "wb") as f:
                    f.write(b"albumist-owner-report-envelope/1")
                ipa = os.path.join(self.folder, "a.ipa")
                if made:
                    self.assertEqual(self.run_it("widget", "--make")[0], 0)
                with mock.patch.object(linux, "write_info", lambda app, number, commit: "0.1.0"), \
                        mock.patch.object(linux, "pins", lambda: {"xcode": {"version": "27.2", "build": "27B52"}}), \
                        mock.patch.object(linux, "sign_app", side_effect=None if made else linux.sign_app) as signed:
                    code, out = self.run_it("sign", tree, ipa, "--build", "120.1", "--commit", COMMIT)
                self.assertEqual((code, os.path.exists(ipa), self.writes()), (0 if made else 1, made, []), out)
                if made:
                    self.assertEqual(linux.contents(signed.call_args.kwargs["widget"])["Entitlements"]["application-identifier"],
                                     f"{TEAM}.{linux.WIDGET}")
                    self.assertIn("with PlugIns/AlbumistWidget.appex in", out)
                    names = subprocess.run(["unzip", "-Z1", ipa], capture_output=True, text=True, check=True).stdout.split("\n")
                    self.assertIn("Payload/Albumist.app/PlugIns/AlbumistWidget.appex/embedded.mobileprovision", names)
                else:
                    self.assertIn("needs a profile of its own", out)


class ProjectTests(unittest.TestCase):
    def test_the_project_and_the_script_mean_the_same_extension(self):
        """Without the target there is nothing to compare: the test widget goes before the first build for testers."""
        import yaml
        with open(os.path.join(ROOT, "App", "project.yml"), encoding="utf-8") as f:
            targets = yaml.safe_load(f)["targets"]
        extensions = {name: t for name, t in targets.items() if "extension" in t["type"]}
        if not extensions:
            return
        self.assertEqual([f"PlugIns/{name}.appex" for name in extensions], [linux.EXTENSION])
        (target,), app = extensions.values(), targets["Albumist"]
        said, apps = target["info"]["properties"], app["info"]["properties"]
        self.assertEqual(target["settings"]["base"]["PRODUCT_BUNDLE_IDENTIFIER"], linux.WIDGET)
        self.assertEqual(said["NSExtension"], {"NSExtensionPointIdentifier": linux.EXTENSION_POINT})
        for key in ("CFBundleShortVersionString", "CFBundleVersion"):
            self.assertEqual(said[key], apps[key], key)
        # No team: the archive leaves the Mac unsigned. Its rights stand in the one file the scripts read, or it has none.
        self.assertNotIn("DEVELOPMENT_TEAM", target["settings"]["base"])
        self.assertEqual(target["settings"]["base"].get("CODE_SIGN_ENTITLEMENTS"),
                         "Signing/AlbumistWidget.entitlements" if os.path.exists(os.path.join(ROOT, "App", "Signing", "AlbumistWidget.entitlements")) else None)


if __name__ == "__main__":
    unittest.main()
