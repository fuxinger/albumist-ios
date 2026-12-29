"""owner_build.py: the big self-test and its inbox only in Fuchs' builds (A226, E30-162). The address in here is made up."""
import contextlib
import io
import os
import plistlib
import re
import sys
import tempfile
import unittest
from unittest import mock

import yaml

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
sys.path.insert(0, os.path.dirname(HERE))
import owner_build  # noqa: E402

ADDRESS = "https://objectstorage.eu-frankfurt-1.oraclecloud.com/p/made-up_SECRET/n/space/b/inbox/o/"


class OwnerBuildTests(unittest.TestCase):
    def app(self, mark=True, info=None, where="Albumist", before=b"\xcf\xfa\xed\xfe" + bytes(5000)):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        app = os.path.join(folder.name, "Albumist.app")
        os.makedirs(os.path.join(app, os.path.dirname(where)), exist_ok=True)
        with open(os.path.join(app, where), "wb") as f:
            f.write(before + (owner_build.MARK + b"1\n\0" if mark else b"nothing") + bytes(300))
        with open(os.path.join(app, "Info.plist"), "wb") as f:
            plistlib.dump({"CFBundleVersion": "125", **(info or {})}, f, fmt=plistlib.FMT_BINARY)
        return app

    def run_it(self, *args, address=None):
        out = io.StringIO()
        with mock.patch.dict(os.environ, {"OWNER_INBOX": address} if address is not None else {}), contextlib.redirect_stdout(out):
            if address is None:
                os.environ.pop("OWNER_INBOX", None)
            code = owner_build.main(list(args))
        self.assertNotIn("SECRET", out.getvalue(), "the address is never printed")
        return code, out.getvalue()

    def test_his_build_gets_the_inbox_and_passes(self):
        for gate in owner_build.HIS:
            app = self.app()
            self.assertEqual(self.run_it("stamp", app, "--gate", gate, address=ADDRESS + "\n")[0], 0)
            info = owner_build.read_info(app)
            self.assertEqual((info[owner_build.KEY], info["CFBundleVersion"]), (ADDRESS, "125"))
            code, said = self.run_it("check", app, "--gate", gate)
            self.assertEqual(code, 0)
            self.assertIn("sends its report", said)

    def test_without_an_inbox_it_only_shares(self):
        for address in (None, "", " \n"):
            app = self.app()
            self.assertEqual(self.run_it("stamp", app, "--gate", "small", address=address)[0], 0)
            self.assertNotIn(owner_build.KEY, owner_build.read_info(app))
            code, said = self.run_it("check", app, "--gate", "small")
            self.assertEqual(code, 0)
            self.assertIn("only shares", said)

    def test_a_build_for_testers_never_gets_it(self):
        app = self.app(mark=False)
        self.assertEqual(self.run_it("stamp", app, "--gate", "big", address=ADDRESS)[0], 0)
        self.assertNotIn(owner_build.KEY, owner_build.read_info(app))
        self.assertEqual(self.run_it("check", app, "--gate", "big")[0], 0)

    def test_a_build_for_testers_with_it_is_refused(self):
        self.assertEqual(self.run_it("check", self.app(), "--gate", "big")[0], 1)
        self.assertEqual(self.run_it("check", self.app(mark=False, info={owner_build.KEY: ADDRESS}), "--gate", "big")[0], 1)
        self.assertEqual(self.run_it("check", self.app(mark=False, info={owner_build.KEY: ""}), "--gate", "big")[0], 1)
        # In a library of the app, and across the border of two pieces read.
        self.assertEqual(self.run_it("check", self.app(where="Frameworks/A.framework/A"), "--gate", "big")[0], 1)
        for cut in (1, 10, len(owner_build.MARK) - 1):
            self.assertEqual(self.run_it("check", self.app(before=bytes((1 << 20) - cut)), "--gate", "big")[0], 1, cut)

    def test_his_build_without_the_self_test_is_refused(self):
        app = self.app(mark=False)
        self.assertEqual(self.run_it("check", app, "--gate", "small")[0], 1)
        self.assertEqual(self.run_it("stamp", app, "--gate", "small", address=ADDRESS)[0], 1)

    def test_only_an_address_of_the_inbox_is_stamped(self):
        """Another one stops no build: it says so and only offers „Teilen“."""
        for wrong in ("x", ADDRESS[:-1], ADDRESS + "file", ADDRESS + "?a=1", ADDRESS.replace("https", "http"), ADDRESS + "\n" + ADDRESS,
                      "https://example.org/p/a_SECRET/n/b/b/c/o/", "https://x.oraclecloud.com.example.org/p/a_SECRET/n/b/b/c/o/"):
            app = self.app()
            code, said = self.run_it("stamp", app, "--gate", "owner", address=wrong)
            self.assertEqual((code, said.startswith("::warning title=Big self-test::")), (0, True), wrong)
            self.assertNotIn(owner_build.KEY, owner_build.read_info(app))
            self.assertIn("only shares", self.run_it("check", app, "--gate", "owner")[1])
        self.assertEqual(self.run_it("stamp", self.app(info={owner_build.KEY: ADDRESS}), "--gate", "small", address=ADDRESS)[0], 1, "twice")

    def test_no_app_is_no_pass(self):
        with tempfile.TemporaryDirectory() as empty:
            for gate in owner_build.GATES:
                self.assertEqual(self.run_it("check", empty, "--gate", gate)[0], 1)

    def test_the_words_are_those_of_the_app(self):
        """The mark and the key are written the same way in the app, and its gates are those of testflight.yml."""
        core = os.path.join(ROOT, "App/Albumist/OwnerCheck/Core")
        with open(os.path.join(core, "OwnerEnvelope.swift"), encoding="utf-8") as f:
            mark = re.search(r'static let mark = "([^"\\]+)', f.read()).group(1)
        self.assertTrue(mark.encode().startswith(owner_build.MARK))
        with open(os.path.join(core, "OwnerInbox.swift"), encoding="utf-8") as f:
            self.assertIn(f'static let infoKey = "{owner_build.KEY}"', f.read())

    def workflow(self, name):
        with open(os.path.join(ROOT, ".github/workflows", name), encoding="utf-8") as f:
            return f.read()

    def test_a_mac_builds_it_only_for_his_gates_and_looks_into_the_app(self):
        """testflight.yml: the condition only for the gates of his builds; the finished app is read before the export signs and sends it."""
        text = self.workflow("testflight.yml")
        steps = yaml.safe_load(text)["jobs"]["release"]["steps"]
        names = [step.get("name", "") for step in steps]
        archive = next(i for i, step in enumerate(steps) if "xcodebuild archive" in step.get("run", ""))
        look, export = names.index("Big self-test only in the owner's builds"), next(i for i, s in enumerate(steps) if "-exportArchive" in s.get("run", ""))
        self.assertTrue(archive < look < export)
        his = "${{ contains(fromJSON('[" + ", ".join(f'"{gate}"' for gate in owner_build.HIS) + "]'), needs.check.outputs.gate) && 'ALBUMIST_OWNER' || '' }}"
        self.assertEqual(steps[archive]["env"]["OWN_BUILD"], his)
        self.assertIn('ALBUMIST_OWN_BUILD="$OWN_BUILD"', steps[archive]["run"])
        self.assertEqual(steps[look]["if"], steps[archive]["if"])
        self.assertNotIn("continue-on-error", steps[look])
        run = steps[look]["run"]
        self.assertTrue(run.index("owner_build.py stamp") < run.index("owner_build.py check"))
        self.assertTrue(run.rstrip().endswith('--gate "$GATE"'))
        self.assertEqual(steps[look]["env"]["GATE"], "${{ needs.check.outputs.gate }}")
        self.assertEqual(steps[look]["env"]["OWNER_INBOX"], "${{ needs.check.outputs.gate != 'big' && secrets.OWNER_INBOX || '' }}")
        self.assertEqual(text.count("ALBUMIST_OWN_BUILD"), 1)
        # And before the export, on both Macs (one list of steps), whether only Fuchs could get what sends (linux_upload.py, `testers`).
        self.assertEqual(steps[export - 1], {
            "name": "Upload only to Fuchs when the app sends", "if": steps[export]["if"], "timeout-minutes": 10, "env": steps[export - 1]["env"],
            "run": 'python3 .github/scripts/linux_upload.py testers "$ARCHIVE"/Products/Applications/*.app'})
        self.assertEqual(set(steps[export - 1]["env"]), {"KEY_ID", "ISSUER_ID", "APPLE_TEAM_ID"})
        self.assertIn('-archivePath "$ARCHIVE"', steps[export]["run"])
        self.assertEqual(yaml.safe_load(text)["jobs"]["release-again"]["steps"], steps)
        # Linux signs only his builds.
        self.assertIn("needs.check.outputs.gate != 'big'", yaml.safe_load(text)["jobs"]["release-linux"]["if"])

    def test_a_release_build_is_without_it_unless_it_says_so(self):
        """App/project.yml, for every target that has the condition: only the configuration Debug (tests) sets it by itself."""
        with open(os.path.join(ROOT, "App/project.yml"), encoding="utf-8") as f:
            text = f.read()
        project = yaml.safe_load(text)
        targets = {name: target["settings"] for name, target in project["targets"].items() if "ALBUMIST_OWN" in str(target)}
        # The sun widget is a program of its own (E30-203): no build for testers may hold it, not even empty, and the list of hidden
        # switches, not this condition, keeps it out (test_hidden_switches.py, ExtensionTests). It goes when the widget comes for everybody.
        widget = targets.pop("AlbumistWidget", None)
        if widget:
            self.assertEqual(widget["base"]["SWIFT_ACTIVE_COMPILATION_CONDITIONS"], "$(inherited) ALBUMIST_OWNER")
        self.assertEqual(sorted(targets), ["Albumist", "AlbumistTests"])
        for name, settings in targets.items():
            self.assertEqual(settings["base"]["SWIFT_ACTIVE_COMPILATION_CONDITIONS"], "$(inherited) $(ALBUMIST_OWN_BUILD)", name)
            self.assertNotIn("ALBUMIST_OWN_BUILD", settings["base"], name)
            self.assertEqual(settings["configs"], {"Debug": {"ALBUMIST_OWN_BUILD": "ALBUMIST_OWNER"}}, name)
        self.assertNotIn("ALBUMIST_OWN", str({key: value for key, value in project.items() if key != "targets"}))

    def test_the_address_reaches_two_steps_only(self):
        found = []
        for name in sorted(os.listdir(os.path.join(ROOT, ".github/workflows"))):
            if not name.endswith(".yml"):
                continue
            for job, body in (yaml.safe_load(self.workflow(name)).get("jobs") or {}).items():
                self.assertNotIn("OWNER_INBOX", str({key: value for key, value in body.items() if key != "steps"}), f"{name} {job}")
                found += [(name, job, step["name"]) for step in body.get("steps") or [] if "OWNER_INBOX" in str(step)]
        look = "Big self-test only in the owner's builds"
        self.assertEqual(found, [("testflight.yml", "release-linux", "Upload app signed"), ("testflight.yml", "release", look),
                                 ("testflight.yml", "release-again", look)])


if __name__ == "__main__":
    unittest.main()
