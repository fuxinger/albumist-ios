"""The folder the app and its real widget share (E30-178): two programs with a right that is a list, on both ways to Apple.

Nothing of it is in the app yet: App/Signing/AlbumistWidget.entitlements comes with the widget, after Fuchs has made the folder on Apple's
website. Here every test says itself what the two ask for. How Apple writes a list in what it read of a build is not known: DIFFERENT_WORDS."""
import json
import os
import plistlib
import shutil
import sys
import unittest
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
sys.path.insert(0, HERE)
import app_right as right  # noqa: E402
import ios_signature  # noqa: E402
import linux_upload as linux  # noqa: E402
import test_app_right as mac  # noqa: E402
import test_linux_upload as base  # noqa: E402
import test_widget_upload as widget  # noqa: E402

FOLDER = {linux.GROUPS: [linux.GROUP]}
APPS, WIDGETS = linux.MAY_ASK[linux.BUNDLE], linux.MAY_ASK[linux.WIDGET]
TEAM = base.TEAM
DIFFERENT_WORDS = ([linux.GROUP], f"[{linux.GROUP}]", f'["{linux.GROUP}"]', linux.GROUP, ["group.other", linux.GROUP], f"group.other, {linux.GROUP}")
OTHER_FOLDERS = (None, "", [], "true", linux.GROUP + ".more", linux.GROUP + "-x", "x" + linux.GROUP, [linux.GROUP + "2"])


class Asking:
    """What the app and the widget ask for, in the files the scripts read."""

    def ask(self, app=None, extension=None):
        for name, rights in (("RIGHTS_FILE", app), ("WIDGET_RIGHTS_FILE", extension)):
            path = os.path.join(self.folder, name)
            if rights is None:
                if os.path.exists(path):
                    os.remove(path)
            else:
                with open(path, "wb") as f:
                    plistlib.dump(rights, f)
            self.enterContext(mock.patch.object(linux, name, path))


class RightsTests(Asking, base.Folder):
    def test_only_these_rights_and_only_this_folder(self):
        self.ask(APPS, WIDGETS)
        self.assertEqual((linux.own_rights(), linux.own_rights(linux.WIDGET)), (APPS, WIDGETS))
        for bundle, odd in ((linux.WIDGET, linux.SWITCHED_ON), *((bundle, {linux.GROUPS: value}) for bundle in (linux.BUNDLE, linux.WIDGET) for value in (
                True, linux.GROUP, [], ["group.other"], [linux.GROUP, "group.other"], [linux.GROUP, linux.GROUP]))):
            with self.subTest(bundle, odd=odd):
                self.ask(**{"app" if bundle == linux.BUNDLE else "extension": odd})
                with self.assertRaisesRegex(linux.Stop, f"of {bundle} cannot be given here"):
                    linux.own_rights(bundle)

    def test_what_apple_says_of_a_folder_counts_however_it_is_written(self):
        for said in DIFFERENT_WORDS:
            with self.subTest(said):
                self.assertTrue(linux.says(linux.plain({"a": said})["a"], [linux.GROUP]))
        for said in OTHER_FOLDERS:
            with self.subTest(said):
                self.assertFalse(linux.says(linux.plain({"a": said})["a"] if said is not None else None, [linux.GROUP]))
        self.assertTrue(linux.says("true", True))
        self.assertFalse(linux.says("false", True) or linux.says(None, True))


class SignedTogetherTests(Asking, widget.WidgetCase):
    def profiles(self, app, extension):
        """Both profiles as Apple would make them, with these rights beyond the four."""
        made = [base.profile_with(app, {}), base.profile_with(extension, {"application-identifier": f"{TEAM}.{linux.WIDGET}"})]
        return made

    def sign_both(self, app, extension):
        """What stopped it, and the rights the tool was asked to sign with. The stand-in's signatures are finished ones without these rights, so
        a run that went as far as the last look stops there."""
        self.fresh()
        if os.path.exists(os.path.join(self.box, "asked")):
            os.remove(os.path.join(self.box, "asked"))
        apps, its = self.profiles(app, extension)

        def both():
            linux.write_info(self.app, "130", base.COMMIT)
            linux.sign_app(self.app, self.key, ios_signature.read(widget.fixture("dist.der")), apps, widget.fixture("root.pem"), widget=its)
        return str(self.quietly(both)[0]), [plistlib.loads(rights.encode()) for _, rights, _ in self.asked()]

    def test_each_gets_what_it_asks_for_and_no_other_folder_of_the_profile(self):
        self.ask(APPS, WIDGETS)
        more = {linux.GROUPS: ["group.other", linux.GROUP]}
        for app, extension in ((APPS, WIDGETS), ({**APPS, **more}, more)):
            stopped, asked = self.sign_both(app, extension)
            self.assertIn("the signature of PlugIns/AlbumistWidget.appex does not hold", stopped)
            self.assertEqual(asked, [{"application-identifier": f"{TEAM}.{linux.WIDGET}", **widget.FOUR, **WIDGETS},
                                     {"application-identifier": f"{TEAM}.{linux.BUNDLE}", **widget.FOUR, **APPS}])

    def test_a_profile_without_the_folder_stops_before_anything_is_signed(self):
        self.ask(APPS, WIDGETS)
        for app, extension, whose in ((linux.SWITCHED_ON, WIDGETS, linux.BUNDLE), (APPS, {}, linux.WIDGET),
                                      (APPS, {linux.GROUPS: ["group.other"]}, linux.WIDGET)):
            with self.subTest(whose, extension=extension):
                stopped, asked = self.sign_both(app, extension)
                self.assertIn(f"Apple's website: {linux.GROUP} for {whose}, then linux-upload.yml, step profile", stopped)
                self.assertEqual(asked, [])

    def test_one_of_the_two_alone_stops_before_anything_is_signed(self):
        for app, extension in ((APPS, None), (linux.SWITCHED_ON, WIDGETS), (None, WIDGETS)):
            with self.subTest(app=app, extension=extension):
                self.ask(app, extension)
                stopped, asked = self.sign_both(APPS, WIDGETS)
                self.assertIn("the widget would stay empty", stopped)
                self.assertEqual(asked, [])


class NewestBuildTests(Asking, base.Folder):
    """`like_xcode`: the first build with a new right, on Linux. The same demand as before kept it from going up on any way."""

    def like(self, before, now, **more):
        """The newest build has the rights `before`, the signature of this one `now`; both beside the four."""
        app = self.signed()
        build = {"version": "129", "processingState": "VALID", "buildAudienceType": "INTERNAL_ONLY", "bundles": [{
            "bundleId": linux.BUNDLE, "includesSymbols": True, "sdkBuild": "24B8118", "platformBuild": "24B8118", "minimumOsVersion": "26.0",
            "entitlements": {"Albumist.app/Albumist": {**base.Apple.build("129")["rights"], **before}}, **more}]}
        real = ios_signature.Signature.entitlements
        with mock.patch.object(linux, "pins", lambda: {"xcode": {"version": "27.2", "build": "27B52"}}), \
                mock.patch.object(ios_signature.Signature, "entitlements", property(lambda s: {**real.fget(s), **now})):
            stopped, out = self.quietly(linux.like_xcode, app, True, build)
        return stopped, out

    def test_a_right_of_the_apps_own_file_may_be_new_or_gone_and_is_said(self):
        chip, = linux.SWITCHED_ON
        for before, now, new, gone in (
                ({chip: "true"}, APPS, [linux.GROUPS], []), ({}, APPS, [chip, linux.GROUPS], []),
                *(({chip: "true", linux.GROUPS: said}, APPS, [], []) for said in DIFFERENT_WORDS),
                ({chip: "true", linux.GROUPS: f"[{linux.GROUP}]"}, linux.SWITCHED_ON, [], [linux.GROUPS]), ({chip: "true"}, {}, [], [chip])):
            with self.subTest(before=before, now=now):
                stopped, out = self.like(before, now)
                self.assertIsNone(stopped, out)
                self.assertEqual([line for line in out.splitlines() if line.startswith("::")],
                                 [f"::notice title=A new right::{key}: build 129 did not have it, this one asks for it" for key in new]
                                 + [f"::warning title=A right is gone::{key}: build 129 had it, this one does not ask for it any more" for key in gone])

    def test_every_other_difference_stops_as_before(self):
        for before, now, more in (({"aps-environment": "production"}, APPS, {}), ({}, {**APPS, "com.apple.developer.healthkit": True}, {}),
                                  ({"beta-reports-active": "false"}, APPS, {}), ({}, APPS, {"sdkBuild": "23A1"})):
            with self.subTest(before=before, now=now, more=more):
                self.assertIn("build 129 from Xcode", str(self.like(before, now, **more)[0]))


class FolderAtAppleTests(base.AppleCase):
    """The step `profile` once Fuchs has made the folder on the website: both profiles, and nothing before."""

    ON = ["IN_APP_PURCHASE", linux.CAPABILITY]

    def setUp(self):
        with mock.patch.object(base, "Apple", widget.Apple):
            super().setUp()
        self.apple.switched = dict(linux.SWITCHED_ON)
        for arguments in (("certificate",), ("widget", "--make")):
            self.assertEqual(self.run_it(*arguments)[0], 0)
        self.state = [json_of(p) for p in self.apple.profiles]

    def run_it(self, *arguments):
        self.apple.calls.clear()
        return super().run_it(*arguments)

    def website(self, app=True, extension=True, folder=linux.GROUP):
        """What Fuchs does there: the capability at both identifiers, and which folder. Their profiles are invalid from then on."""
        for on, identifier, profile, rights in ((app, "bundle", 0, self.apple.switched), (extension, "new", 1, self.apple.widget_rights)):
            if on:
                self.apple.capabilities[identifier] = self.ON
                self.apple.profiles[profile]["attributes"]["profileState"] = "INVALID"
                if folder:
                    rights[linux.GROUPS] = [folder]

    def test_before_the_website_nothing_is_touched(self):
        code, out = self.run_it("profile")
        self.assertEqual((code, self.writes(), [json_of(p) for p in self.apple.profiles]), (0, [], self.state), out)
        self.assertIn("- profile: there already, and it gives the right\n- profile of the widget: there already, and it gives no right of its own", out)
        self.assertIn(f"- shared folder {linux.GROUP}: not on for app.albumist.ios, not on for app.albumist.ios.widget\n", self.run_it("check")[1])

    def test_after_it_both_are_made_anew_once(self):
        self.website()
        self.assertIn(f"- shared folder {linux.GROUP}: on for app.albumist.ios, on for app.albumist.ios.widget\n", self.run_it("check")[1])
        code, out = self.run_it("profile")
        self.assertEqual((code, self.writes()), (0, [("DELETE", "profiles/p"), ("POST", "profiles"), ("DELETE", "profiles/w"), ("POST", "profiles")]), out)
        self.assertIn(f"- profile: made anew, and it gives the right and the folder {linux.GROUP}\n", out)
        self.assertIn(f"- profile of the widget: made anew, and it gives the folder {linux.GROUP}\n", out)
        self.assertEqual(sorted(p["attributes"]["name"] for p in self.apple.profiles), [linux.PROFILE, linux.WIDGET_PROFILE])
        code, out = self.run_it("profile")
        self.assertEqual((code, self.writes(), out.count("there already")), (0, [], 2), out)
        self.assertIn(f"with the right of E30-176 and the folder {linux.GROUP}\n", self.run_it("check")[1])

    def test_an_attempt_that_broke_off_is_finished_by_the_next(self):
        self.website()
        self.apple.refuse["POST", "profiles"] = [None, TimeoutError("lang")]
        self.assertEqual(self.run_it("profile")[0], 1)
        self.assertEqual([p["attributes"]["name"] for p in self.apple.profiles], [linux.PROFILE])
        self.assertEqual((self.run_it("profile")[0], self.writes()), (0, [("POST", "profiles")]))

    def test_the_capability_without_our_folder_is_red_and_says_where(self):
        for folder in (None, "group.other"):
            with self.subTest(folder):
                self.website(folder=folder)
                code, out = self.run_it("profile")
                self.assertEqual(code, 1)
                self.assertIn(f"the folder {linux.GROUP} is not assigned to app.albumist.ios on Apple's website", out)

    def test_one_of_the_two_identifiers_alone(self):
        self.website(extension=False)
        code, out = self.run_it("profile")
        self.assertEqual((code, self.writes()), (0, [("DELETE", "profiles/p"), ("POST", "profiles")]), out)
        self.assertIn("- profile of the widget: there already, and it gives no right of its own\n", out)
        self.assertIn("on for app.albumist.ios, not on for app.albumist.ios.widget\n", self.run_it("check")[1])

    def test_no_answer_about_it_changes_nothing(self):
        self.website()
        self.apple.refuse["GET", "bundleIds"] = [None, None, 403]  # both identifiers are there, what is on for the first nobody says
        code, _ = self.run_it("profile")
        self.assertEqual((code, self.writes()), (1, []))

    def test_what_is_not_ours_alone_stops_before_the_first_deletion(self):
        self.website()
        self.apple.profiles[1]["relationships"]["certificates"]["data"].append({"type": "certificates", "id": "old"})
        code, out = self.run_it("profile")
        self.assertEqual((code, self.writes()), (1, []))
        self.assertIn(f"a profile named {linux.WIDGET_PROFILE!r} is there that is not ours alone: nothing was changed", out)


class AcceptedTests(Asking, base.AppleCase):
    def test_a_widget_that_came_without_the_folder_is_a_warning(self):
        self.ask(APPS, WIDGETS)
        open(os.path.join(self.folder, "summary"), "w").close()  # a build without a warning writes none
        names = {"application-identifier": f"{TEAM}.{linux.WIDGET}"}
        for said, missing in ((f"[{linux.GROUP}]", False), ("[group.other]", True), (None, True)):
            for own_entry in (True, False):
                with self.subTest(said, own_entry=own_entry):
                    build = self.apple.build("130", rights=linux.plain(APPS))
                    given = {**names, **({linux.GROUPS: said} if said else {})}
                    bundles = [{"bundleId": linux.BUNDLE, "entitlements": {"a": build["rights"], **({} if own_entry else {"w": given})}}]
                    bundles += [{"bundleId": linux.WIDGET, "entitlements": {"w": given}}] if own_entry else []
                    with mock.patch.object(linux, "processed", lambda *_: {"buildAudienceType": "INTERNAL_ONLY", "bundles": bundles}):  # noqa: B023
                        code, out = self.run_it("accepted", "--build", "130", "--internal")
                    self.assertEqual((code, f"build 130 came to Apple without {linux.GROUPS}, which the widget asks for" in out), (0, missing), out)
                    self.assertNotIn("which the app asks for", out)


class MacWayTests(mac.RightTests):
    """The Mac takes the one extension once its rights are in main; without that file everything stays as RightTests has it."""

    def widget_in(self, name=linux.EXTENSION):
        archive = self.archive()
        os.makedirs(os.path.join(right.find_app(archive), name))
        return archive

    def file(self, name, rights):
        path = os.path.join(self.folder, name)
        with open(path, "wb") as f:
            plistlib.dump(rights, f)
        return path

    def test_both_are_signed_the_extension_first(self):
        archive = self.widget_in()
        code, out = self.main("embed", archive, self.file("a", APPS), self.file("w", WIDGETS))
        self.assertEqual(code, 0, out)
        app = right.find_app(archive)
        self.assertEqual([c[-1] for c in self.mac.calls if "--sign" in c], [os.path.join(app, linux.EXTENSION), app])
        self.assertEqual((right.rights_in(os.path.join(app, linux.EXTENSION)), right.rights_in(app)), (WIDGETS, APPS))

    def test_everything_else_stops_before_the_first_signature(self):
        apps, widgets, none = self.file("a", APPS), self.file("w", WIDGETS), os.path.join(self.folder, "none")
        for name, archive, rights, words in (
                ("no rights of the widget", self.widget_in, (apps, none), "goes up from Linux only"),
                ("another extension", lambda: self.widget_in("PlugIns/Other.appex"), (apps, widgets), "PlugIns/Other.appex is in the app"),
                ("no extension", self.archive, (apps, widgets), "is not in the app"),
                ("the app asks for nothing", self.widget_in, (none, widgets), "would stay empty"),
                ("a foreign folder", self.widget_in, (apps, self.file("o", {linux.GROUPS: ["group.other"]})), "the widget asks for com.apple.security"),
                ("the app's right for the widget", self.widget_in, (apps, self.file("c", APPS)), "the widget asks for com.apple.developer.background")):
            with self.subTest(name):
                self.mac.calls.clear()
                made = archive()
                code, out = self.main("embed", made, *rights)
                self.assertEqual((code, self.mac.calls), (1, []), out)
                self.assertIn(words, out)
                shutil.rmtree(made)

    def test_a_mac_is_asked_only_for_the_extension_with_its_rights(self):
        project = os.path.join(self.folder, "project.yml")
        for kinds, there, red in ((["AlbumistWidget"], True, 0), (["AlbumistWidget"], False, 1), (["AlbumistWidget", "Other"], True, 1), ([], True, 0)):
            with self.subTest(kinds, there=there):
                with open(project, "w", encoding="utf-8") as f:
                    f.write("targets:\n  Albumist:\n    type: application\n" + "".join(f"  {name}:\n    type: app-extension\n" for name in kinds))
                path = os.path.join(self.folder, "Signing", "AlbumistWidget.entitlements")
                os.makedirs(os.path.dirname(path), exist_ok=True)
                if there:
                    with open(path, "wb") as f:
                        plistlib.dump(WIDGETS, f)
                elif os.path.exists(path):
                    os.remove(path)
                self.assertEqual(self.main("no-extension", project, "sign")[0], red)


def json_of(entry):
    return json.dumps(entry, sort_keys=True)


if __name__ == "__main__":
    unittest.main()
