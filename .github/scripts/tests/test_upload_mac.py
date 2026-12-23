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
import os
import subprocess
import sys
import tempfile
import unittest

import yaml

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import earlier_attempts  # noqa: E402
import requeue_no_runner  # noqa: E402
import test_requeue_no_runner as tr  # noqa: E402
import upload_mac  # noqa: E402
from test_workflows import ROOT, gh_expr, job_field, read  # noqa: E402

TEXT = read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))
JOBS = yaml.safe_load(TEXT)["jobs"]
TAKEN = "steps.take.outcome == 'success'"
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

    def test_only_the_mac_that_took_the_upload_does_anything(self):
        steps = JOBS["release"]["steps"]
        names = [s.get("name") or s["uses"].split("@")[0] for s in steps]
        self.assertEqual(names[:7], ["App Store Connect secrets present", "actions/checkout", "Upload taker written down",
                                     "Upload taken by this Mac", "Download who has the upload", "Upload held by the other Mac",
                                     "Not uploaded by this run yet"])
        take, other = steps[3], steps[5]
        self.assertEqual((take["id"], take["with"]["name"]), ("take", "upload-take-attempt-${{ github.run_attempt }}"))
        self.assertNotIn("overwrite", take["with"])  # an overwritten name would let both upload
        self.assertNotIn("if", take)
        self.assertEqual(steps[4]["with"]["name"], take["with"]["name"])
        for step in (steps[4], other):
            self.assertEqual(step["if"], "${{ steps.take.outcome != 'success' }}")
        self.assertNotIn("continue-on-error", other)
        for step in steps[6:]:
            with self.subTest(step=step["name"]):
                if step["name"] == "Remove key":
                    self.assertEqual(step["if"], "always()")
                    continue
                # And-ed with nothing but a narrower condition; without a status function a red before it stops it.
                self.assertRegex(step["if"], r"^\$\{\{ steps\.take\.outcome == 'success'( && [^|]*)? \}\}$")
                self.assertNotRegex(step["if"], r"always\(|failure\(|cancelled\(")

    def test_red_when_no_other_mac_has_it(self):
        run = next(s for s in JOBS["release"]["steps"] if s.get("name") == "Upload held by the other Mac")["run"]
        for has, status in (("release-again\n", 0), ("release\n", 1), ("", 1), (None, 1)):
            with self.subTest(has=has), tempfile.TemporaryDirectory() as folder:
                if has is not None:
                    os.mkdir(os.path.join(folder, "taken"))
                    with open(os.path.join(folder, "taken", "take.txt"), "w", encoding="utf-8") as f:
                        f.write(has)
                done = subprocess.run(["bash", "-eo", "pipefail", "-c", run], cwd=folder, capture_output=True, text=True, check=False,
                                      env={"PATH": os.environ["PATH"], "GITHUB_JOB": "release"})
                self.assertEqual(done.returncode, status, done.stdout + done.stderr)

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
        self.assertEqual(JOBS["release"]["outputs"]["attempt"], "${{ %s && github.run_attempt || '' }}" % TAKEN)

    def test_a_restart_after_a_red_there_hides_nothing(self):
        # Before the archive, and named like the other steps that only move files (earlier_attempts.MACHINERY_PREFIXES).
        for name in ("Upload has a Mac", "Upload taker written down", "Upload taken by this Mac", "Download who has the upload",
                     "Upload held by the other Mac"):
            self.assertTrue(earlier_attempts.is_machinery(name), name)


class RestartTests(unittest.TestCase):
    """requeue_no_runner.py, played with build 114's first attempt as GitHub answered (23.12.2026)."""

    def run_of(self, second=None, **changes):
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
                     "conclusion": second, "started_at": lost["started_at"]}])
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

    def test_an_uploaded_build_is_not_uploaded_again(self):
        api = self.run_of("success")
        self.assertEqual(tr.decide(api).reason, "the other Mac of this run uploaded the build (A209)")
        self.assertEqual(self.sent(api), [])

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
