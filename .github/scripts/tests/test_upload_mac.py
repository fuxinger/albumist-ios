"""Unit tests for .github/scripts/upload_mac.py and the two requests for the Mac that uploads (testflight.yml, jobs release,
release-more and release-again; A209, 24.12.2026): the second one comes 2.5 minutes after the first and only while that one has
no Mac, one of the two uploads and never both, and a restart keeps the distance. The restart rule plays the real run of build
114 (fixtures/requeue), whose upload got no Mac in four attempts.

Run: python3 -m unittest discover -s .github/scripts/tests -p test_upload_mac.py
"""
import contextlib
import copy
import datetime as dt
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

import yaml

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import earlier_attempts  # noqa: E402
import requeue_no_runner  # noqa: E402
import test_requeue_no_runner as tr  # noqa: E402
import upload_mac  # noqa: E402
from test_workflows import ROOT, gh_expr, job_field, read  # noqa: E402
import conductor  # noqa: E402
import kennzahl  # noqa: E402
import mac_queue  # noqa: E402

TEXT = read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))
JOBS = yaml.safe_load(TEXT)["jobs"]
TAKEN, STILL = "steps.take.outputs.mine == 'true'", "steps.still.outputs.mine == 'true'"
NO_MAC = "i-testflight-upload-no-mac-51452007832-1"


class MoreTests(unittest.TestCase):
    """When the second Mac is asked for."""

    def more(self, *answers, after=20):
        made, slept, answers = dt.datetime(2026, 12, 23, 23, 0, tzinfo=dt.timezone.utc), [], list(answers)

        def jobs():
            answer = answers.pop(0)
            if isinstance(answer, Exception):
                raise answer
            return [{"name": "Upload setup", "status": "completed"}] + (
                [{"name": upload_mac.FIRST, "status": answer, "created_at": "2026-12-23T23:00:00Z"}] if answer else [])
        with contextlib.redirect_stdout(io.StringIO()):
            return upload_mac.more(jobs, slept.append, lambda: made + dt.timedelta(seconds=after)), slept

    def test_only_while_the_first_one_has_no_mac(self):
        self.assertEqual(self.more("queued", "queued"), (True, [130]))
        self.assertEqual(self.more("queued", "in_progress"), (False, [130]))
        self.assertEqual(self.more("in_progress", "completed"), (False, [130]))

    def test_counted_from_the_first_request(self):
        self.assertEqual(self.more("queued", "queued", after=400), (True, [0]))
        self.assertEqual(self.more("queued", "queued", after=-30), (True, [150]))  # the runner's clock is slow
        # Between two of GitHub's looks (at 0, 5 and 10 minutes), far enough from both.
        self.assertTrue(120 <= upload_mac.AFTER <= 180)

    def test_when_github_does_not_answer_it_is_asked_for(self):
        self.assertEqual(self.more(OSError("503"), OSError("503")), (True, [150]))
        self.assertEqual(self.more(None, None), (True, [150]))
        self.assertEqual(self.more(OSError("503"), "in_progress"), (False, [150]))


class WorkflowTests(unittest.TestCase):
    def test_the_second_mac_is_the_first_one_s_twin(self):
        first, second = JOBS["release"], JOBS["release-again"]
        self.assertEqual((first["name"], second["name"]), upload_mac.JOBS)
        self.assertEqual({k: v for k, v in second.items() if k not in ("name", "needs", "if")},
                         {k: v for k, v in first.items() if k not in ("name", "needs", "if")})
        self.assertEqual(second["needs"], first["needs"] + ["release-more"])
        # The same gates for the wait and the second Mac; that one only when the wait says so.
        gates = job_field(TEXT, "release", "if")
        self.assertEqual(job_field(TEXT, "release-more", "if"), gates)
        self.assertEqual(JOBS["release-more"]["needs"], first["needs"])
        self.assertTrue(gates.startswith("${{ !cancelled() && "))
        self.assertEqual(job_field(TEXT, "release-again", "if"), gates.replace(
            "!cancelled() && ", "!cancelled() && needs.release-more.outputs.again == 'true' && ", 1))
        # The wait has no secret and no Mac.
        self.assertNotIn("environment", JOBS["release-more"])
        self.assertTrue(JOBS["release-more"]["runs-on"].startswith("ubuntu-"))

    def test_only_the_mac_that_has_the_upload_does_anything(self):
        steps = JOBS["release"]["steps"]
        names = [s.get("name") or s["uses"].split("@")[0] for s in steps]
        self.assertEqual(names[:4], ["App Store Connect secrets present", "actions/checkout", "Upload taken by this Mac",
                                     "Not uploaded by this run yet"])
        key = names.index("App Store Connect key")
        self.assertEqual(names[key - 6:], [
            "Archive of the tested commit", "Big self-test only in the owner's builds", "Rights of the app into the archive",
            "Upload still with this Mac", "Core tests of this app again right before the upload",
            "UI gate again right before the upload", "App Store Connect key", "Upload only to Fuchs when the app sends", upload_mac.UPLOAD_STEP,
            "Remove key"])
        again = key - 3
        take, still = steps[2], steps[again]
        for step, name in ((take, "take"), (still, "still")):
            self.assertEqual((step["id"], step["run"]), (name, "python3 .github/scripts/upload_mac.py mine"))
            self.assertEqual(step["env"], {"GH_TOKEN": "${{ github.token }}"})
            self.assertNotIn("continue-on-error", step)  # no answer is red, never an upload without knowing
        self.assertNotIn("if", take)
        for n, step in enumerate(steps[3:], 3):
            with self.subTest(step=step["name"]):
                if step["name"] == "Remove key":
                    self.assertEqual(step["if"], "always()")
                    continue
                # And-ed with nothing but a narrower condition; without a status function a red before it stops it.
                self.assertRegex(step["if"], r"^\$\{\{ %s( && [^|]*)? \}\}$" % (TAKEN if n <= again else STILL).replace(".", r"\."))
                self.assertNotRegex(step["if"], r"always\(|failure\(|cancelled\(")
        # The secrets are named only after the second look, but for the team id in the archive and "are they set at all".
        for step in steps[1:key]:
            self.assertNotRegex(str(step), r"secrets\.ASC_")
        # upload_mac.py knows the two jobs by their ids.
        self.assertEqual({job: JOBS[job]["name"] for job in upload_mac.IDS}, upload_mac.IDS)

    def test_the_tag_follows_the_mac_that_uploaded(self):
        def tagged(first, second):
            needs = {job: {"result": result, "outputs": {"attempt": attempt, "earlier": ""}}
                     for job, (result, attempt) in (("release", first), ("release-again", second))}
            rule = job_field(TEXT, "tag", "if")[4:-3].replace("always()", "true")
            env = JOBS["tag"]["steps"][0]["env"]["ATTEMPT"][4:-3]
            return bool(gh_expr(rule, {"needs": needs})) and gh_expr(env, {"needs": needs})
        self.assertEqual(tagged(("success", "1"), ("skipped", "")), "1")
        self.assertEqual(tagged(("success", "2"), ("success", "")), "2")  # the second one came later and had nothing to do
        self.assertEqual(tagged(("success", "2"), ("cancelled", "")), "2")
        self.assertEqual(tagged(("cancelled", ""), ("success", "1")), "1")
        self.assertEqual(tagged(("success", ""), ("success", "3")), "3")
        # The one that took it is red: no tag, whatever the other says.
        for pair in ((("failure", "1"), ("success", "")), (("success", ""), ("failure", "1")), (("cancelled", ""), ("cancelled", "")),
                     (("failure", ""), ("success", "")), (("cancelled", "1"), ("skipped", ""))):
            with self.subTest(pair=pair):
                self.assertFalse(tagged(*pair))
        for output in ("attempt", "earlier"):
            self.assertIn(output, JOBS["release"]["outputs"])
        # Only a Mac whose upload step is green says an attempt, not one that ended green with nothing to do.
        self.assertEqual(JOBS["release"]["outputs"]["attempt"], "${{ steps.upload.outcome == 'success' && github.run_attempt || '' }}")
        self.assertEqual([s["name"] for s in JOBS["release"]["steps"] if s.get("id") == "upload"], [upload_mac.UPLOAD_STEP])

    def test_a_restart_after_a_red_there_hides_nothing(self):
        # Before the archive, and named like the other steps that only move files (earlier_attempts.MACHINERY_PREFIXES).
        for name in ("Upload has a Mac", "Upload taken by this Mac", "Upload still with this Mac", "Upload made by neither Mac"):
            self.assertTrue(earlier_attempts.is_machinery(name), name)

    def test_a_run_that_uploaded_nothing_is_never_green(self):
        job = JOBS["uploaded"]
        self.assertEqual(set(JOBS["release-again"]["needs"]) - set(job["needs"]), {"ui", "ui-fast"})
        self.assertEqual([s["name"] for s in job["steps"]], ["Upload made by neither Mac"])
        self.assertTrue(job["steps"][0]["run"].rstrip().endswith("exit 1"))
        rule = job_field(TEXT, "uploaded", "if")[4:-3].replace("!cancelled()", "true")

        def red(ready="true", gate="success", first=("success", ""), second=("skipped", ""), linux="", **others):
            results = {**dict.fromkeys(("check", "tests", "stress", "release-smoke", "tsan", "release-more", "release-linux"), "success"),
                       "ui-gate": gate, "release": first[0], "release-again": second[0], **others}
            needs = {name: {"result": result, "outputs": {}} for name, result in results.items()}
            needs["check"]["outputs"] = {"ready": ready}
            needs["release"]["outputs"], needs["release-again"]["outputs"] = {"attempt": first[1]}, {"attempt": second[1]}
            needs["release-linux"]["outputs"] = {"attempt": linux}
            seen = re.sub(r"contains\(needs\.\*\.result, '(\w+)'\)", lambda m: str(m[1] in results.values()).lower(), rule)
            self.assertNotIn("contains", seen)
            return bool(gh_expr(seen, {"needs": needs}))

        # Both ended green and left it to the other one; nobody was asked; GitHub skipped both although the gates are green.
        self.assertTrue(red(second=("success", "")))
        self.assertTrue(red())
        self.assertTrue(red(first=("skipped", ""), **{"release-more": "skipped", "stress": "skipped", "release-smoke": "skipped",
                                                      "tsan": "skipped"}))
        # Uploaded by either one, also when the other one never got its Mac.
        for first, second in ((("success", "1"), ("skipped", "")), (("success", ""), ("success", "2")), (("cancelled", ""), ("success", "1")),
                              (("success", "1"), ("cancelled", ""))):
            self.assertFalse(red(first=first, second=second))
        # Uploaded from Linux: no Mac was asked for (A221 c). Red there: the run is red already.
        self.assertFalse(red(first=("skipped", ""), linux="1", **{"release-more": "skipped"}))
        self.assertFalse(red(first=("skipped", ""), **{"release-more": "skipped", "release-linux": "failure"}))
        # Red, cancelled or without a Mac: the run is red already, and a restart must find only that job.
        # Without a Mac GitHub says "abandoned" here (Z562; in the job's own answer "cancelled").
        for first, second in ((("failure", ""), ("success", "")), (("cancelled", ""), ("cancelled", "")), (("success", ""), ("failure", "")),
                              (("abandoned", ""), ("abandoned", "")), (("abandoned", ""), ("success", ""))):
            self.assertFalse(red(first=first, second=second))
        self.assertFalse(red(first=("skipped", ""), tsan="abandoned"))
        # Nothing to upload, or a gate that is not green.
        self.assertFalse(red(ready=""))
        self.assertFalse(red(gate="failure", first=("skipped", "")))
        self.assertFalse(red(gate="skipped", first=("skipped", "")))
        self.assertFalse(red(first=("skipped", ""), tsan="failure"))


class LinuxWayTests(unittest.TestCase):
    """The job release-linux (A221 c, E30-170, 28.12.2026): the build is signed and uploaded on Linux; the Mac way stays as the
    reserve and goes on only when Apple certainly has nothing of the build and every gate was green."""

    LINUX = JOBS["release-linux"]
    # Each of these may fail and hand the build to a Mac; what stands between them (gates) or after them stops the build.
    HANDS_OVER = ("source", "download", "unpack", "tool", "keys", "sign")

    def steps(self):
        return [(step.get("name") or step["uses"].split("@")[0], step) for step in self.LINUX["steps"]]

    def play(self, red=(), light=True, core="1", secrets=True, found="true", sends="sent=true"):
        """The job's steps as GitHub runs them: (result, steps that ran, outputs). `red`: ids or names of steps that fail."""
        steps, ran, failed, outputs = {}, [], False, {}
        given = {"secrets": {"there": str(secrets).lower()}, "source": {"found": found, "run": "7", "name": "n", "commit": "c"} if found else {},
                 "send": dict(line.split("=", 1) for line in (sends or "").splitlines()), "mac": {"mac": "true"}}
        context = {"steps": steps, "github": {"run_attempt": "2"},
                   "needs": {"check": {"outputs": {"light": "true" if light else "", "core_green": core}}}}
        for name, step in self.steps():
            rule, key = str(step.get("if", "")), step.get("id") or name
            if rule == "always()":
                go = True
            else:
                self.assertNotRegex(rule, r"always\(|failure\(|cancelled\(|success\(")
                go = not failed and (not rule or bool(gh_expr(rule.removeprefix("${{ ").removesuffix(" }}"), context)))
            bad = go and (key in red or name in red)
            steps[key] = {"outcome": "skipped" if not go else "failure" if bad else "success",
                          "outputs": given.get(key, {}) if go and not bad else {}}
            if go:
                ran.append(key)
                failed |= bad and not step.get("continue-on-error")
        for output, value in self.LINUX["outputs"].items():
            outputs[output] = gh_expr(value[4:-3], dict(context, github={"run_attempt": "2"})) or ""
        return "failure" if failed else "success", ran, outputs

    def run_after(self, result, outputs, mac=None, **checks):
        """Which jobs run once release-linux has ended so. `mac`: (job, result, outputs) of a Mac that had the upload then."""
        needs = {job: {"result": "success", "outputs": {}} for job in ("check", "tests", "ui", "ui-gate")}
        needs.update({job: {"result": "skipped", "outputs": {}} for job in ("ui-fast", "stress", "release-smoke", "tsan", "release-again")})
        needs["check"]["outputs"] = {"ready": "true", "gate": "small", "light": "true", **checks}
        needs["release-linux"] = {"result": result, "outputs": outputs}
        needs["release"] = {"result": "skipped", "outputs": {}}
        if mac:
            needs[mac[0]] = {"result": mac[1], "outputs": mac[2]}

        def runs(job):
            rule = job_field(TEXT, job, "if")[4:-3].replace("!cancelled()", "true").replace("always()", "true")
            results = [need["result"] for name, need in needs.items() if name in JOBS[job]["needs"]]
            rule = re.sub(r"contains\(needs\.\*\.result, '(\w+)'\)", lambda m: str(m[1] in results).lower(), rule)
            return bool(gh_expr(rule, {"needs": needs, "inputs": {"way": "auto"}, "vars": {}}))
        return [job for job in (() if mac else ("release", "release-more")) + ("apple", "tag", "uploaded") if runs(job)]

    def test_the_same_gates_as_the_mac_way(self):
        mac, linux = job_field(TEXT, "release", "if"), job_field(TEXT, "release-linux", "if")
        only_mac = "(needs.release-linux.result == 'skipped' || needs.release-linux.outputs.mac == 'true')"
        only_linux = "needs.check.outputs.gate != 'big' && inputs.way != 'mac' && vars.LINUX_UPLOAD != 'off'"
        self.assertEqual((mac.count(only_mac), linux.count(only_linux)), (1, 1))
        self.assertEqual(mac.replace(" && " + only_mac, ""), linux.replace(only_linux + " && ", ""))
        self.assertEqual(self.LINUX["needs"] + ["release-linux"], JOBS["release"]["needs"])
        self.assertEqual((self.LINUX["environment"], self.LINUX["permissions"]), (JOBS["release"]["environment"], JOBS["release"]["permissions"]))
        self.assertEqual(self.LINUX["name"], upload_mac.LINUX)
        self.assertTrue(self.LINUX["runs-on"].startswith("ubuntu-"))
        # The checks right before the upload are the Mac way's, step by step.
        theirs = {step["name"]: step for step in JOBS["release"]["steps"] if "name" in step}
        own = dict(self.steps())
        for name in ("Not uploaded by this run yet", "Earlier attempts of this run", "Core tests of this app again right before the upload",
                     "UI gate again right before the upload"):
            with self.subTest(name):
                same = [{k: v for k, v in step.items() if k != "if"} for step in (own[name], theirs[name])]
                self.assertEqual(*same)
                self.assertNotIn("continue-on-error", own[name])
        self.assertEqual(self.LINUX["outputs"]["attempt"], JOBS["release"]["outputs"]["attempt"])

    def test_who_goes_the_mac_way_from_the_start(self):
        rule = job_field(TEXT, "release-linux", "if")[4:-3].replace("!cancelled()", "true")
        green = {job: {"result": "success", "outputs": {}} for job in self.LINUX["needs"]}

        def linux(gate="small", way="auto", switch=None, light=""):
            needs = dict(green, check={"result": "success", "outputs": {"ready": "true", "gate": gate, "light": light}})
            return bool(gh_expr(rule, {"needs": needs, "inputs": {"way": way}, "vars": {"LINUX_UPLOAD": switch} if switch else {}}))
        for gate in ("small", "fast", "owner"):
            self.assertTrue(linux(gate))
            self.assertFalse(linux(gate, way="mac"))
            self.assertFalse(linux(gate, switch="off"))
        # Started by daily-build.yml or the conductor without the input: GitHub fills in its default.
        way = yaml.safe_load(TEXT)[True]["workflow_dispatch"]["inputs"]["way"]
        self.assertEqual((way["default"], way["options"]), ("auto", ["auto", "mac"]))
        # Builds for testers and the App Store: his yes was for his own builds only.
        self.assertFalse(linux("big"))

    def test_the_way_through(self):
        result, ran, outputs = self.play()
        self.assertEqual((result, outputs["attempt"], outputs["mac"], outputs["archive_run"]), ("success", "2", "", "7"))
        self.assertEqual(ran, ["actions/checkout", "Not uploaded by this run yet", "earlier", "secrets", "source", "download", "unpack", "tool",
                               "keys", "sign", "Core tests of this app again right before the upload", "UI gate again right before the upload",
                               "send", "upload", "cleanup"])
        self.assertEqual(self.run_after(result, outputs), ["apple", "tag"])
        # A build that is not light has its core tests in this run: they are not asked for again, as on the Mac.
        self.assertNotIn("Core tests of this app again right before the upload", self.play(light=False)[1])

    def test_a_failed_cleanup_keeps_the_upload_but_stays_red(self):
        result, ran, outputs = self.play(red=("Remove keys",))
        self.assertEqual((result, outputs["attempt"], outputs["mac"], ran.count("send")), ("failure", "2", "", 1))
        self.assertEqual(self.run_after(result, outputs), ["apple", "tag"])
        self.assertEqual(self.run_after(result, dict(outputs, cleanup="success")), [])
        for mac in ("release", "release-again"):  # the same on the way over a Mac, which every build for testers takes
            for cleanup, attempt, follow in (("failure", "1", ["apple", "tag"]), ("success", "1", []), ("failure", "", [])):
                with self.subTest(mac=mac, cleanup=cleanup, attempt=attempt):
                    self.assertEqual(self.run_after("skipped", {}, mac=(mac, "failure", {"attempt": attempt, "cleanup": cleanup})), follow)
            self.assertEqual(JOBS[mac]["outputs"]["cleanup"], "${{ steps.cleanup.outcome }}")
        self.assertEqual([s["name"] for s in JOBS["release"]["steps"] if s.get("id") == "cleanup"], ["Remove key"])
        for step in ("earlier", "UI gate again right before the upload", "send", "upload"):
            with self.subTest(step=step):
                result, _, outputs = self.play(red=(step, "Remove keys"))
                self.assertEqual((result, outputs["attempt"], self.run_after(result, outputs)), ("failure", "", []))

    def test_earlier_attempts_keep_the_upload_and_block_after_failed_cleanup(self):
        job = {"name": upload_mac.LINUX, "conclusion": "failure", "steps": [
            {"name": upload_mac.UPLOAD_STEP, "conclusion": "success"}, {"name": "Remove keys", "conclusion": "failure"}]}
        rows = earlier_attempts.earlier_failures([(1, {"jobs": [job]})])
        lines, summary, blocked = earlier_attempts.report(rows, 2)
        self.assertTrue(blocked)
        self.assertIn("Remove keys", lines[0])
        self.assertNotIn("**Not uploaded**", summary)
        self.assertIn("**Already uploaded**", summary)

    def test_the_tag_and_summary_distinguish_a_recovered_upload(self):
        upload = dict(self.steps())[upload_mac.UPLOAD_STEP]
        tag = JOBS["tag"]["steps"][0]
        stub = 'gh() { case "$*" in *git/ref/tags/*) return 1 ;; *) echo "gh $*" ;; esac; }\n'
        for recovered in (True, False):
            with self.subTest(recovered=recovered), tempfile.TemporaryDirectory() as folder:
                sends = ("recovered=true\n" if recovered else "") + "sent=true"
                result, _, outputs = self.play(sends=sends)
                self.assertEqual(self.run_after(result, outputs), ["apple", "tag"])
                context = {"steps": {"source": {"outputs": {"run": "7"}},
                                     "send": {"outputs": dict(line.split("=") for line in sends.splitlines())}},
                           "needs": {"release-linux": {"outputs": outputs}}}
                for step in (upload, tag):
                    with self.subTest(step=step["name"]):
                        path = os.path.join(folder, step["name"])
                        env = {"PATH": os.environ["PATH"], "GITHUB_RUN_NUMBER": "141", "GITHUB_RUN_ID": "10", "GITHUB_SHA": "a" * 40,
                               "GITHUB_RUN_ATTEMPT": "3" if step == tag else "2", "GITHUB_STEP_SUMMARY": path, "GATE": "small", "TAG": "build-141"}
                        for key, value in step["env"].items():
                            if key in ("ATTEMPT", "ARCHIVE_RUN", "RECOVERED"):
                                env[key] = gh_expr(value[4:-3], context) or ""
                        subprocess.run(["bash", "-eo", "pipefail", "-c", stub + step["run"]], env=env, check=True, capture_output=True)
                        message = read(path)
                        if recovered:
                            self.assertIn("sent earlier, confirmed in attempt 2", message)
                            self.assertNotIn("archive of", message)
                            self.assertNotIn("uploaded on Linux", message)
                            self.assertNotIn("uploaded from Linux", message)
                        else:
                            self.assertIn("archive of", message)
                            self.assertNotIn("sent earlier", message)

    def test_a_mac_takes_over(self):
        """No archive, no secret, anything broken before the upload, or Apple refused it before the last step."""
        for case in ({"found": "false"}, {"found": ""}, {"secrets": False}, {"sends": "mac=true"}, *({"red": (step,)} for step in self.HANDS_OVER)):
            with self.subTest(case):
                result, ran, outputs = self.play(**case)
                self.assertEqual((result, outputs["attempt"], outputs["mac"]), ("success", "", "true"))
                self.assertNotIn("upload", ran)
                self.assertEqual("send" in ran, case.get("sends") == "mac=true")
                self.assertEqual(self.run_after(result, outputs), ["release", "release-more"])

    def test_no_mac_takes_over_an_app_with_an_extension(self):
        """E30-181: the hand-over itself is red then, no Mac is asked, and a re-run stays possible. Its own lines, with both projects."""
        for case in ({"found": "false"}, {"secrets": False}, {"sends": "mac=true"}, *({"red": (step,)} for step in self.HANDS_OVER)):
            with self.subTest(case):
                result, ran, outputs = self.play(**{**case, "red": (*case.get("red", ()), "mac")})
                self.assertEqual((result, outputs["attempt"], outputs["mac"]), ("failure", "", ""))
                self.assertEqual((ran[-1], self.run_after(result, outputs)), ("cleanup", []))
        self.assertTrue(earlier_attempts.is_machinery("Upload handed to a Mac"))
        step = dict(self.steps())["Upload handed to a Mac"]
        for kind, code in (("app-extension", 1), ("bundle.unit-test", 0)):
            with self.subTest(kind), tempfile.TemporaryDirectory() as folder:
                shutil.copytree(os.path.join(ROOT, ".github", "scripts"), os.path.join(folder, ".github", "scripts"), ignore=lambda *_: ["tests"])
                shutil.copy(os.path.join(ROOT, ".github", "toolchain.json"), os.path.join(folder, ".github"))
                os.mkdir(os.path.join(folder, "App"))
                with open(os.path.join(folder, "App", "project.yml"), "w", encoding="utf-8") as f:
                    f.write(f"targets:\n  Albumist:\n    type: application\n  More:\n    type: {kind}\n")
                output = os.path.join(folder, "output")
                open(output, "w").close()
                done = subprocess.run(["bash", "--noprofile", "--norc", "-eo", "pipefail", "-c", step["run"]], cwd=folder, capture_output=True, text=True,
                                      check=False, env={"PATH": os.environ["PATH"], "GITHUB_OUTPUT": output, "STEPS": '{"sign": {"outcome": "failure"}}'})
                self.assertEqual(done.returncode, code, done.stdout + done.stderr)
                with open(output, encoding="utf-8") as f:
                    self.assertEqual(f.read(), "" if code else "mac=true\n")
                self.assertIn("(sign)", done.stdout)

    def test_red_is_no_upload_at_all(self):
        """A gate that is red, an upload Apple refused or whose fate is not known: no Mac may send this number again."""
        gates = ("Not uploaded by this run yet", "earlier", "Core tests of this app again right before the upload",
                 "UI gate again right before the upload", "send")
        for step in gates:
            with self.subTest(step):
                result, ran, outputs = self.play(red=(step,))
                self.assertEqual((result, outputs["attempt"], outputs["mac"]), ("failure", "", ""))
                self.assertNotIn("upload", ran)
                self.assertEqual(ran[-1], "cleanup")
                self.assertEqual(self.run_after(result, outputs), [])
        self.assertEqual(self.run_after("cancelled", {"attempt": "", "mac": ""}), [])
        # The step after the upload has no question in it that could go wrong once the build is at Apple.
        self.assertEqual(self.play(sends=None)[2]["mac"], "true")  # `send` green without a word: the next test holds that it never is
        # Skipped although every gate is green (way "mac", big, the switch): the Mac way as before.
        self.assertEqual(self.run_after("skipped", {}), ["release", "release-more"])

    def test_green_without_a_word_does_not_exist(self):
        """send() ends green only after it has written sent=true or mac=true: read from its own lines."""
        with open(os.path.join(ROOT, ".github", "scripts", "linux_upload.py"), encoding="utf-8") as f:
            send = f.read().split("def send(", 1)[1].split("\ndef ", 1)[0]
        recovered = 'give(recovered="true", sent="true")'
        self.assertEqual(re.findall(r"give\(.*?\)", send), [recovered, 'give(mac="true")', 'give(sent="true")'])
        self.assertEqual(send.count("return\n"), 2)
        for word in (recovered, 'give(mac="true")'):
            self.assertIn(word + "\n        return\n", send)

    def test_which_steps_may_fail_and_how_the_keys_are_held(self):
        steps = self.steps()
        self.assertEqual([step["id"] for _, step in steps if step.get("continue-on-error")], list(self.HANDS_OVER))
        names = [name for name, _ in steps]
        keys = next(i for i, (_, step) in enumerate(steps) if step.get("id") == "keys")
        # Nothing foreign is fetched or unpacked once a key is on disk; the last step takes them away again.
        for name, step in steps[keys:]:
            self.assertNotIn("uses", step, name)
            self.assertNotRegex(step["run"], r"curl|tar |download", name)
        self.assertEqual((names[-1], steps[-1][1]["if"]), ("Remove keys", "always()"))
        for name in ("keys", "tree", "Albumist.ipa"):
            self.assertIn(f'"$RUNNER_TEMP/{name}"', steps[-1][1]["run"])
        # Before the keys the secrets are only asked whether they are there. The signed app names his team: it is no artifact.
        for name, step in steps[:keys]:
            for found in re.findall(r"(?<!steps\.)secrets\.\w+\b(?! != '')", json.dumps(step)):
                self.fail(f"{name}: {found}")
        self.assertNotIn("upload-artifact", json.dumps(self.LINUX))
        presence = next(step for _, step in steps if step.get("id") == "secrets")["env"]["PRESENT"]
        used = set(re.findall(r"(?<!steps\.)secrets\.(\w+)", json.dumps(self.LINUX)))
        # Without OWNER_INBOX the build goes up all the same (test_owner_build.py).
        used.remove("OWNER_INBOX")
        self.assertEqual(set(re.findall(r"secrets\.(\w+) != ''", presence)), used)
        self.assertEqual(used, {"ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_KEY_P8", "APPLE_TEAM_ID", "DISTRIBUTION_KEY"})
        self.assertRegex(next(step for _, step in steps if step.get("id") == "keys")["run"], r"^umask 077\n")

    def test_the_probe_s_tool_and_the_scripts_own_limits(self):
        import archive_source
        import linux_upload
        probe = yaml.safe_load(read(os.path.join(ROOT, ".github", "workflows", "linux-upload.yml")))["jobs"]["probe"]["steps"]
        theirs = next(step for step in probe if step.get("name") == "Signing tool")
        steps = {step.get("id"): step for _, step in self.steps()}
        self.assertEqual((steps["tool"]["env"], steps["tool"]["run"]), (theirs["env"], theirs["run"]))
        # A script's own wait ends before GitHub stops its step without an answer.
        self.assertGreater(steps["source"]["timeout-minutes"], archive_source.WAIT_MINUTES)
        self.assertGreater(steps["send"]["timeout-minutes"], linux_upload.ARRIVE_MINUTES + 20)
        apple = JOBS["apple"]
        self.assertGreater(apple["timeout-minutes"], linux_upload.UPLOAD_MINUTES + linux_upload.BUILD_MINUTES + 25)
        limits = [step["timeout-minutes"] for _, step in self.steps() if "timeout-minutes" in step]
        self.assertGreaterEqual(self.LINUX["timeout-minutes"], sum(limits))
        # What it signs is this run's number and main's commit.
        self.assertIn('--build "$GITHUB_RUN_NUMBER" --commit "$GITHUB_SHA"', steps["sign"]["run"])
        self.assertIn('--build "$GITHUB_RUN_NUMBER"', steps["send"]["run"])

    def test_apples_answer_is_read_for_both_ways(self):
        """Z579: Build 123 had a green upload and never became a build."""
        job = JOBS["apple"]
        self.assertEqual([step.get("name") for step in job["steps"][1:]], [
            "App Store Connect key", "Upload taken by Apple", 'Set "Was testen" for this build', "Upload accepted by Apple", "Remove key"])
        rules = [job_field(TEXT, name, "if")[4:-3].split(" && ", 1)[1] for name in ("apple", "tag")]
        self.assertEqual(*rules)  # wherever a build is tagged, Apple is asked
        reads = [step for step in job["steps"] if "linux_upload.py" in step.get("run", "")]
        self.assertEqual([re.search(r"linux_upload\.py (\w+)", step["run"])[1] for step in reads], ["arrived", "accepted"])
        for step in reads:
            self.assertNotIn("continue-on-error", step)
        # Only the gate big makes builds that may go to testers outside.
        self.assertIn('internal=(--internal)\nif [ "$GATE" = big ]; then internal=(); fi\n', reads[1]["run"])
        # It never signs: the key for that is not here.
        self.assertNotIn("DISTRIBUTION_KEY", json.dumps(job))

    def test_every_reader_knows_an_upload_from_linux(self):
        job = {"name": upload_mac.LINUX, "conclusion": "success", "runner_id": 3, "labels": ["ubuntu-24.04"], "steps": [
            {"name": upload_mac.UPLOAD_STEP, "conclusion": "success"}]}
        handed = dict(job, steps=[{"name": upload_mac.UPLOAD_STEP, "conclusion": "skipped"}])
        self.assertTrue(upload_mac.uploaded([job]))
        self.assertFalse(upload_mac.uploaded([handed]))
        self.assertFalse(upload_mac.uploaded([dict(job, name="Apple's answer to the build")]))
        # Its Macs are not asked for: a request that is skipped is no wait.
        self.assertEqual(mac_queue.queued_macs(upload_mac.needed([job]), release=True), [])
        # A restart after a red there: its steps that only move files or keys are machinery, its gates have their own rule.
        for name, _ in self.steps()[:-1]:
            self.assertTrue(earlier_attempts.is_machinery("Run actions/checkout@v7" if name == "actions/checkout" else name), name)


PROBE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "upload-mac", "probe.json")


class MineTests(unittest.TestCase):
    """Which of two Macs has the upload, with GitHub's own answers from the probe of 24.12.2026 (three runs in a private
    repository with jobs named as these, on Linux): the jobs as they were listed while the two worked, and at the end."""

    @classmethod
    def setUpClass(cls):
        with open(PROBE, encoding="utf-8") as f:
            cls.probe = json.load(f)

    def mine(self, attempts, me, attempt=None):
        """`attempts`: the answers for attempt 1, 2 ...; one that is a list of lists changes with every look."""
        slept, attempt = [], attempt or len(attempts)

        def jobs(n):
            answer = attempts[n - 1]
            return answer.pop(0) if answer and isinstance(answer[0], list) else answer
        with contextlib.redirect_stdout(io.StringIO()) as out:
            return upload_mac.mine(jobs, me, attempt, sleep=slept.append), slept, out.getvalue()

    def test_the_probe(self):
        """Every look of the probe, played again: the answer is the one the job gave there, and never two yes in one attempt."""
        for case, looks in self.probe["looks"].items():
            for look in looks:
                with self.subTest(case=case, me=look["me"], attempt=look["attempt"]):
                    self.assertEqual(upload_mac.holder(look["jobs"]) == look["me"], look["mine"])
        for case, attempts in self.probe["ends"].items():
            for number, jobs in enumerate(attempts, 1):
                with self.subTest(case=case, attempt=number):
                    self.assertLessEqual(sum(upload_mac.uploaded([job]) and job["started_at"] >= job["created_at"] for job in jobs), 1)

    def job(self, name, started, status="in_progress", runner=5, created="2026-12-24T00:10:00Z", conclusion=None, steps=()):
        return {"name": name, "status": status, "runner_id": runner, "created_at": created, "started_at": started,
                "conclusion": conclusion, "steps": [{"name": s, "conclusion": c} for s, c in steps]}

    def test_the_first_to_begin_has_it(self):
        first = self.job(upload_mac.FIRST, "2026-12-24T00:16:00Z")
        for started, holder in (("2026-12-24T00:15:59Z", upload_mac.SECOND), ("2026-12-24T00:16:00Z", upload_mac.FIRST),
                                ("2026-12-24T00:16:01Z", upload_mac.FIRST)):
            jobs = [self.job(upload_mac.SECOND, started), first]
            with self.subTest(started=started):
                self.assertEqual([self.mine([jobs], me)[0] for me in upload_mac.JOBS], [me == holder for me in upload_mac.JOBS])

    def test_a_job_without_a_mac_holds_nothing(self):
        # GitHub fills started_at of a waiting job too (build 114).
        # Should it ever name a runner while the job still waits: both would leave the upload to the other one (round 2).
        for status, conclusion, runner in (("queued", None, 0), ("completed", "cancelled", 0), ("queued", None, 7), ("waiting", None, 7)):
            jobs = [self.job(upload_mac.FIRST, "2026-12-24T00:10:00Z", status, runner, conclusion=conclusion),
                    self.job(upload_mac.SECOND, "2026-12-24T00:16:00Z")]
            self.assertTrue(self.mine([jobs], upload_mac.SECOND)[0])

    def test_a_red_one_keeps_it(self):
        # A red archive is no reason for the other Mac to archive once more: the run stays red.
        jobs = [self.job(upload_mac.FIRST, "2026-12-24T00:11:00Z", "completed", conclusion="failure", steps=[("Archive", "failure")]),
                self.job(upload_mac.SECOND, "2026-12-24T00:16:00Z")]
        self.assertFalse(self.mine([jobs], upload_mac.SECOND)[0])

    def test_a_result_of_an_earlier_attempt_holds_nothing(self):
        # "Re-run failed jobs": the second one ended green in attempt 1 with nothing to do and is only taken over.
        taken_over = self.job(upload_mac.SECOND, "2026-12-24T00:16:00Z", "completed", created="2026-12-24T00:40:00Z", conclusion="success")
        jobs = [taken_over, self.job(upload_mac.FIRST, "2026-12-24T00:45:00Z", created="2026-12-24T00:40:00Z")]
        self.assertTrue(self.mine([[], jobs], upload_mac.FIRST)[0])

    def test_nothing_is_uploaded_twice(self):
        up = self.job(upload_mac.SECOND, "2026-12-24T00:11:00Z", "completed", conclusion="success", steps=[(upload_mac.UPLOAD_STEP, "success")])
        now = [self.job(upload_mac.FIRST, "2026-12-24T00:45:00Z", created="2026-12-24T00:40:00Z")]
        with self.assertRaisesRegex(LookupError, "uploaded the build already"):
            self.mine([[up], now], upload_mac.FIRST)
        up["steps"][0]["conclusion"] = "failure"
        self.assertTrue(self.mine([[up], now], upload_mac.FIRST)[0])
        # In the same attempt the later one has nothing to do.
        up = self.job(upload_mac.FIRST, "2026-12-24T00:11:00Z", "completed", conclusion="success", steps=[(upload_mac.UPLOAD_STEP, "success")])
        self.assertFalse(self.mine([[up, self.job(upload_mac.SECOND, "2026-12-24T00:16:00Z")]], upload_mac.SECOND)[0])

    def test_no_mac_after_an_upload_from_linux_nobody_knows_about(self):
        """Second review of A221 c, M1: attempt 1 sent it from Linux without an answer; a restart with LINUX_UPLOAD "off" goes the Mac way."""
        def linux(sends, hands=None, up=None):
            return self.job(upload_mac.LINUX, "2026-12-28T00:10:30Z", "completed", conclusion="x", steps=(
                (upload_mac.SENDS, sends), (upload_mac.HANDS_OVER, hands), (upload_mac.UPLOAD_STEP, up)))
        me = self.job(upload_mac.FIRST, "2026-12-28T00:16:00Z", created="2026-12-28T00:15:00Z")
        lost, over, before = linux("failure"), linux("success", "success", "skipped"), linux("skipped", "success", "skipped")
        for attempts in ([[lost], [me]], [[lost], [before, me]], [[over], [lost], [me]], [[linux("cancelled")], [me]], [[lost, me]]):
            with self.subTest(attempts=len(attempts)), self.assertRaisesRegex(LookupError, "never goes twice"):
                self.mine(attempts, upload_mac.FIRST)
        # Apple certainly had nothing the last time it was asked, or nothing was ever sent.
        for attempts in ([[over, me]], [[before, me]], [[over], [me]], [[lost], [over, me]], [[me]]):
            self.assertTrue(self.mine(attempts, upload_mac.FIRST)[0])
        with self.assertRaisesRegex(LookupError, "uploaded the build already"):
            self.mine([[linux("success", "skipped", "success")], [me]], upload_mac.FIRST)
        names = [step.get("name") for step in JOBS["release-linux"]["steps"]]
        self.assertTrue({upload_mac.SENDS, upload_mac.HANDS_OVER} <= set(names))
        self.assertEqual(JOBS["apple"]["name"], upload_mac.APPLE)

    def test_waits_until_github_lists_this_job_and_never_guesses(self):
        waiting, there = [self.job(upload_mac.FIRST, "2026-12-24T00:10:00Z", "queued", 0)], [self.job(upload_mac.FIRST, "2026-12-24T00:11:00Z")]
        self.assertEqual(self.mine([[waiting, [], there]], upload_mac.FIRST, 1)[:2], (True, [10, 10]))
        with self.assertRaisesRegex(LookupError, "does not list"):
            self.mine([[waiting] * 6], upload_mac.FIRST, 1)

    def test_no_answer_is_red(self):
        env = {"GITHUB_JOB": "release", "GITHUB_RUN_ATTEMPT": "1", "GITHUB_OUTPUT": os.devnull}
        for answer, status, line in ((OSError("503"), 1, "::error title=Upload::OSError: 503"), ([], 1, "does not list"),
                                     ([self.job(upload_mac.FIRST, "2026-12-24T00:11:00Z")], 0, "mine=true"),
                                     ([self.job(upload_mac.FIRST, "2026-12-24T00:11:00Z"),
                                       self.job(upload_mac.SECOND, "2026-12-24T00:10:30Z")], 0, "mine=false")):
            ask = mock.Mock(side_effect=answer) if isinstance(answer, Exception) else mock.Mock(return_value=answer)
            with self.subTest(line=line), mock.patch.dict(os.environ, env), mock.patch.object(upload_mac.mac_keep, "jobs_of", ask), \
                    mock.patch.object(upload_mac.mac_keep.again, "__defaults__", (5, 15, lambda _: None)), mock.patch.object(upload_mac.mine, "__defaults__", (6, 10, lambda _: None)), \
                    contextlib.redirect_stdout(io.StringIO()) as out:
                self.assertEqual(upload_mac.main(["mine"]), status)
                self.assertIn(line, out.getvalue())


class ReadersTests(unittest.TestCase):
    """Who else reads the two requests: the conductor (it cancels no night run for a request that is not needed) and the
    daily figures (an uploaded build is no red run)."""

    def jobs(self, first, second):
        def job(name, state):
            status, runner, conclusion = state
            created, begun = "2026-12-24T00:10:00Z", "2026-12-24T00:11:00Z" if runner else "2026-12-24T00:10:00Z"
            return {"name": name, "status": status, "conclusion": conclusion, "runner_id": runner, "labels": ["xcode-27"],
                    "created_at": created, "started_at": begun, "completed_at": "2026-12-24T00:25:00Z", "run_attempt": 1, "steps": [
                        {"name": upload_mac.UPLOAD_STEP, "status": "completed", "conclusion": conclusion}] if runner and conclusion else []}
        return [job(upload_mac.FIRST, first), job(upload_mac.SECOND, second)]

    WAITS, WORKS, LOST = ("queued", 0, None), ("in_progress", 5, None), ("completed", 0, "cancelled")
    UP, RED = ("completed", 5, "success"), ("completed", 5, "failure")

    def test_nobody_waits_for_the_request_that_is_not_needed(self):
        for first, second, waiting in ((self.WAITS, self.WAITS, 2), (self.LOST, self.WAITS, 1), (self.WORKS, self.WAITS, 0),
                                       (self.WAITS, self.WORKS, 0), (self.UP, self.WAITS, 0), (self.RED, self.WAITS, 0)):
            with self.subTest(first=first, second=second):
                self.assertEqual(len(mac_queue.queued_macs(upload_mac.needed(self.jobs(first, second)), release=True)), waiting)

    def test_a_result_of_an_earlier_attempt_does_not_hide_the_one_that_waits(self):
        first, second = self.jobs(self.WAITS, self.UP)
        second.update(created_at="2026-12-24T00:40:00Z", started_at="2026-12-24T00:11:00Z")
        self.assertEqual(mac_queue.queued_macs(upload_mac.needed([first, second]), release=True), [first])

    def test_the_conductor_sees_no_wait_either(self):
        now = dt.datetime(2026, 12, 24, 0, 21, tzinfo=dt.timezone.utc)
        for states, waited in (((self.WORKS, self.WAITS), -1), ((self.WAITS, self.WAITS), 660)):
            def get(path, jobs=self.jobs(*states), **query):
                if path.endswith("/jobs"):
                    return {"jobs": jobs}
                return {"workflow_runs": [{"id": 1}] if "testflight" in path and query["status"] == "in_progress" else []}
            self.assertEqual(conductor.mac_waiting(now, get)[0], waited)

    def test_an_uploaded_build_is_no_red_run(self):
        run = {"id": 1, "path": ".github/workflows/testflight.yml", "run_attempt": 1, "status": "completed", "conclusion": "failure"}
        for first, second, red in ((self.UP, self.LOST, 0), (self.LOST, self.UP, 0), (self.LOST, self.LOST, 1), (self.RED, self.LOST, 1),
                                   (self.UP, self.RED, 1)):
            with self.subTest(first=first, second=second):
                self.assertEqual(kennzahl.judge([(run, self.jobs(first, second))])["red"], red)
        # A red that only sums up or tags stays red, with and without the request that was not needed (second review, round 2).
        for name in ("Tag the TestFlight build", "UI flow / UI verdict"):
            for conclusion, runner in (("failure", 9), ("cancelled", 0)):
                other = dict(self.jobs(self.UP, self.UP)[0], name=name, conclusion=conclusion, runner_id=runner, steps=[])
                for jobs in (self.jobs(self.UP, self.LOST) + [other], self.jobs(self.UP, self.UP)[:1] + [other]):
                    with self.subTest(name=name, runner=runner, jobs=len(jobs)):
                        self.assertEqual(kennzahl.judge([(run, jobs)])["red"], 1)

    def test_a_build_apple_refused_is_no_fault_of_the_machinery(self):
        run = {"id": 1, "path": ".github/workflows/testflight.yml", "run_attempt": 1, "status": "completed", "conclusion": "failure"}
        apple = {"name": upload_mac.APPLE, "status": "completed", "conclusion": "failure", "runner_id": 9, "labels": ["ubuntu-24.04"],
                 "run_attempt": 1, "steps": [{"name": "Upload taken by Apple", "status": "completed", "conclusion": "failure"}]}
        self.assertEqual(kennzahl.judge([(run, [apple])])["kinds"]["test red"], 1)

    def test_a_group_without_a_mac_stays_without_a_mac(self):
        """"UI results of the Macs" is red too when a group has no result (A221 c); it only sums up, so it is not counted as a cause."""
        run = {"id": 1, "path": ".github/workflows/ui.yml", "run_attempt": 1, "status": "completed", "conclusion": "failure"}
        lost = {"name": "UI Mac 2", "status": "completed", "conclusion": "cancelled", "runner_id": 0, "labels": ["xcode-27"], "run_attempt": 1, "steps": []}
        sums = {"name": requeue_no_runner.MAC_RESULTS, "status": "completed", "conclusion": "failure", "runner_id": 9, "labels": ["ubuntu-24.04"],
                "run_attempt": 1, "steps": [{"name": "Which groups have one", "status": "completed", "conclusion": "failure"}]}
        before, now = (kennzahl.judge([(run, jobs)]) for jobs in ([lost], [lost, sums]))
        self.assertEqual(now, before)

    def test_the_newest_testflight_run_says_so(self):
        tag, refused = [{"ref": "refs/tags/build-115"}], [{"name": upload_mac.APPLE, "conclusion": "failure"}]
        for tags, jobs, said in ((tag, [], "failure (build uploaded)"), ([], [], "failure"), ([], refused, "failure"),
                                 (tag, [dict(refused[0], conclusion="success")], "failure (build uploaded)"),
                                 (tag, refused, "failure (Apple has not accepted the build)")):  # Build 123 (Z579)
            api = mock.Mock()
            api.get = lambda path, tags=tags, jobs=jobs, **query: tags if "matching-refs/tags/build-115" in path else {"workflow_runs": [
                {"id": 1, "run_number": 115, "event": "workflow_dispatch", "status": "completed", "conclusion": "failure"}], "jobs": jobs}
            rows = {row["workflow"]: row["conclusion"] for row in kennzahl.main_state(api)}
            self.assertEqual(rows["testflight.yml"], said)
            self.assertEqual({v for k, v in rows.items() if k != "testflight.yml"}, {"failure"})


class RestartTests(unittest.TestCase):
    """requeue_no_runner.py, played with build 114's first attempt as GitHub answered (23.12.2026)."""

    def run_of(self, second=None, uploaded=True, **changes):
        """The real run; `second`: the second request's end beside it, as the real job without a Mac or `second` instead."""
        api = tr.Api(NO_MAC)
        answer = api.answers[f"actions/runs/{api.run['id']}/attempts/1/jobs"]
        lost = api.job(upload_mac.FIRST)
        if second:
            other = dict(copy.deepcopy(lost), id=lost["id"] + 1, name=upload_mac.SECOND)
            api.answers[f"check-runs/{other['id']}/annotations"] = copy.deepcopy(api.answers[f"check-runs/{lost['id']}/annotations"])
            if second != "no mac":
                other.update(conclusion=second, runner_id=7, steps=[
                    {"name": "Archive (unsigned; signed for the App Store during export)", "status": "completed",
                     "conclusion": second if uploaded else "skipped", "started_at": lost["started_at"]},
                    {"name": upload_mac.UPLOAD_STEP, "status": "completed", "started_at": lost["started_at"],
                     "conclusion": "success" if second == "success" and uploaded else "skipped"}])
            answer["jobs"].append(other)
            answer["total_count"] += 1
        for name, conclusion in changes.items():
            api.job(getattr(requeue_no_runner, name))["conclusion"] = conclusion
        return api

    def sent(self, api):
        return tr.MainTests.main(self, api)[3]

    def test_both_requests_are_made_anew_through_the_ui_gate(self):
        for second, lost in ((None, upload_mac.JOBS[:1]), ("no mac", upload_mac.JOBS)):
            with self.subTest(second=second):
                api = self.run_of(second)
                gate = api.job(requeue_no_runner.TESTFLIGHT_UI_GATE)["id"]
                self.assertEqual(tr.decide(api), requeue_no_runner.Decision(True, "TestFlight", tr.REQUEUED, lost, (), gate))
                self.assertEqual(self.sent(api), [f"actions/jobs/{gate}/rerun"])
        # The wait and both requests come after the gate, so GitHub runs them again with it (probe 24.12.2026: a green job
        # started again takes every job after it along, the others keep their results).
        for job in ("release", "release-more", "release-again", "tag"):
            self.assertIn("ui-gate", JOBS[job]["needs"])

    def missing(self, api):
        """Adds the job "Upload missing" as GitHub answered it beside the two requests without a Mac (51573017605, 24.12.2026)."""
        answer = api.answers[f"actions/runs/{api.run['id']}/attempts/1/jobs"]
        started = api.job(upload_mac.FIRST)["started_at"]
        steps = (("Set up job", "success"), ("Upload made by neither Mac", "failure"), ("Complete job", "success"))
        job = {"id": 159411998345, "name": requeue_no_runner.UPLOAD_MISSING, "status": "completed", "conclusion": "failure", "runner_id": 9,
               "started_at": started, "steps": [{"name": name, "status": "completed", "conclusion": end, "started_at": started} for name, end in steps]}
        api.answers[f"check-runs/{job['id']}/annotations"] = [
            {"annotation_level": "failure", "title": "Upload", "message": "Every gate is green, but neither Mac uploaded the build."}]
        answer["jobs"].append(job)
        answer["total_count"] += 1
        return api

    def test_the_job_that_says_so_does_not_stop_the_restart(self):
        # Z562: it is red beside two requests without a Mac, for GitHub calls those "abandoned" in `needs`, not "cancelled".
        self.assertEqual(JOBS["uploaded"]["name"], requeue_no_runner.UPLOAD_MISSING)
        api = self.missing(self.run_of("no mac"))
        gate = api.job(requeue_no_runner.TESTFLIGHT_UI_GATE)["id"]
        self.assertEqual(tr.decide(api), requeue_no_runner.Decision(True, "TestFlight", tr.REQUEUED, upload_mac.JOBS, (), gate))
        self.assertEqual(self.sent(api), [f"actions/jobs/{gate}/rerun"])

    def test_the_job_that_says_so_restarts_nothing_alone(self):
        # Both Macs came and neither uploaded: that is no missing Mac, someone has to look.
        api = self.run_of("success", uploaded=False)
        api.job(upload_mac.FIRST).update(conclusion="success", runner_id=8, steps=copy.deepcopy(api.job(upload_mac.SECOND)["steps"]))
        self.missing(api)
        self.assertEqual(tr.decide(api).reason, "no job of this attempt went without a runner")
        self.assertEqual(self.sent(api), [])

    def test_a_red_archive_beside_it_stays_red(self):
        api = self.missing(self.run_of("failure"))
        self.assertIn(f"job {upload_mac.SECOND} is failure after its steps had started", tr.decide(api).reason)
        self.assertEqual(self.sent(api), [])

    def test_an_uploaded_build_is_not_uploaded_again(self):
        api = self.run_of("success")
        self.assertEqual(tr.decide(api).reason, "this run uploaded the build (A209)")
        self.assertEqual(self.sent(api), [])

    def test_a_green_job_that_uploaded_nothing_is_no_upload(self):
        # The other Mac had nothing to do in an earlier attempt and its green is only taken over.
        api = self.run_of("success", uploaded=False)
        self.assertEqual(self.sent(api), [f"actions/jobs/{api.job(requeue_no_runner.TESTFLIGHT_UI_GATE)['id']}/rerun"])

    def test_a_missing_tag_is_made_alone(self):
        # The build is up and GitHub had no runner for the tag's job: only that one runs again, never an upload.
        api = self.run_of("success")
        lost, tag = api.job(upload_mac.FIRST), api.job(requeue_no_runner.TESTFLIGHT_TAG)
        tag.update({k: copy.deepcopy(lost[k]) for k in ("status", "conclusion", "runner_id", "runner_name", "steps") if k in lost})
        api.answers[f"check-runs/{tag['id']}/annotations"] = copy.deepcopy(api.answers[f"check-runs/{lost['id']}/annotations"])
        self.assertEqual(tr.decide(api), requeue_no_runner.Decision(True, "TestFlight", tr.REQUEUED, (requeue_no_runner.TESTFLIGHT_TAG,), (),
                                                                    tag["id"]))
        self.assertEqual(self.sent(api), [f"actions/jobs/{tag['id']}/rerun"])
        self.assertEqual(JOBS["tag"]["name"], requeue_no_runner.TESTFLIGHT_TAG)

    def test_a_red_archive_on_the_other_mac_stays_red(self):
        for second in ("failure", "cancelled"):
            decision = tr.decide(self.run_of(second))
            self.assertFalse(decision.requeue)
            self.assertIn(f"job {upload_mac.SECOND} is {second} after its steps had started", decision.reason)

    def test_with_another_job_without_a_mac_the_failed_jobs_run_again(self):
        # Derived: another Mac job of the run lost as well; "Re-run failed jobs" takes both and the jobs after them.
        api = self.run_of()
        answer, lost = api.answers[f"actions/runs/{api.run['id']}/attempts/1/jobs"], api.job(upload_mac.FIRST)
        other = dict(copy.deepcopy(lost), id=lost["id"] + 1, name="Release build smoke test (UI)")
        answer["jobs"].append(other)
        answer["total_count"] += 1
        api.answers[f"check-runs/{other['id']}/annotations"] = api.answers[f"check-runs/{lost['id']}/annotations"]
        self.assertEqual(self.sent(api), [f"actions/runs/{api.run['id']}/rerun-failed-jobs"])


if __name__ == "__main__":
    unittest.main()
