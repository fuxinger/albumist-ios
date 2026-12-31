"""mac_places.py: who may ask for one of the account's five Macs (A211, BEFUNDE Z528)."""
import contextlib
import io
import os
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

import yaml

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import conductor  # noqa: E402
import mac_places  # noqa: E402
import mac_queue  # noqa: E402
import upload_mac  # noqa: E402
from test_workflows import ROOT, dispatch_context, gh_expr, read  # noqa: E402

UI, CI, PROOF, FLIGHT, NIGHT = "ui.yml", "ci.yml", "mac-proof.yml", "testflight.yml", "nightly.yml"
WORKS, WAITS, DONE = "in_progress", "queued", "completed"
GROUP = "UI flow / UI full flow, video, atlas and library [flow-full app 3420ad263e11 tests 3fc9cffe8e7f]"


def job(name="Mac proof (one test class)", status=WORKS, mac=True, **more):
    return {"name": name, "status": status, "runner_id": 7 if status == WORKS else 0, "created_at": "2026-12-24T01:59:00Z",
            "started_at": "2026-12-24T01:59:00Z", "labels": ["xcode-27" if mac else "ubuntu-24.04"], **more}


def place(status=WORKS):
    return job("Mac place (a short proof waits here while a build needs the Macs)", status, mac=False)


class GitHub:
    """Runs (id, workflow, jobs), oldest first, as the two lists and each run's jobs."""

    def __init__(self, *runs, bot=(), status="in_progress"):
        self.runs = [{"id": n, "path": f".github/workflows/{name}", "status": status, "created_at": f"2026-12-24T01:{n:02}:00Z",
                      "event": "workflow_dispatch", "actor": {"login": "github-actions[bot]" if n in bot else "someone"}}
                     for n, name, _ in runs]
        self.jobs, self.calls = {n: jobs for n, _, jobs in runs}, []

    def __call__(self, path, **query):
        self.calls.append(path)
        if path == "actions/runs":
            return {"workflow_runs": [run for run in reversed(self.runs) if run["status"] == query["status"]]}
        return {"jobs": self.jobs[int(path.split("/")[2])]}


class TakenTests(unittest.TestCase):
    def test_a_place_is_free_with_fewer_than_five_under_way(self):
        for number, free in ((0, True), (4, True), (5, False)):
            github = GitHub(*((n + 1, PROOF, [job(status=WORKS if n % 2 else WAITS)]) for n in range(number)))
            with self.subTest(number=number):
                self.assertEqual(mac_places.taken(github) == "", free)

    def test_a_request_that_waits_takes_a_place_too(self):
        github = GitHub((1, NIGHT, [job("Speed", WAITS), job("Stress", WAITS), job("Smoke", WAITS), job("Clean", WAITS)]),
                        (2, "codeql.yml", [job("Analyze (swift)", WAITS)]), bot=(1, 2))
        self.assertEqual(mac_places.taken(github), "5 of 5 Macs under way")

    def test_what_has_ended_or_needs_no_mac_takes_none(self):
        github = GitHub((1, PROOF, [job(status=DONE)] * 4), (2, PROOF, [job("Linux", WAITS, mac=False)] * 6), (3, "pages.yml", [job()] * 5))
        self.assertEqual(mac_places.taken(github), "")

    def test_nobody_goes_before_a_build_or_a_full_run_that_waits(self):
        for run in ((1, FLIGHT, [job(GROUP, WAITS)]), (1, FLIGHT, [job(upload_mac.FIRST, WAITS)]), (1, UI, [job("UI build", WAITS)]),
                    (1, CI, [job("iOS build and tests (macOS)", WAITS)])):
            with self.subTest(run=run[1]):
                self.assertIn(f"{run[1]} run 1: {run[2][0]['name']} waits for a Mac", mac_places.taken(GitHub(run)))
        # The night's own UI run is not more important than a proof.
        self.assertEqual(mac_places.taken(GitHub((1, UI, [job("UI build", WAITS)]), bot=(1,))), "")

    def test_a_full_run_that_keeps_its_mac_waits_for_no_other_but_its_request_counts(self):
        run = [job("UI Mac 1", WORKS), job("UI Mac 2", WAITS), job("UI Mac 2 (asked for once more)", WAITS)]
        self.assertEqual(mac_places.taken(GitHub((1, UI, run))), "")
        self.assertEqual(mac_places.taken(GitHub((1, UI, run), (2, UI, run))), "6 of 5 Macs under way")

    def test_one_place_stays_for_the_upload(self):
        build = [job("UI flow / UI build"), job(GROUP)]
        self.assertEqual(mac_places.taken(GitHub((1, FLIGHT, build))), "")
        self.assertEqual(mac_places.taken(GitHub((1, FLIGHT, build), (2, PROOF, [job()] * 2))),
                         "4 of 5 Macs under way, one kept for the upload of a build")
        # It has its Mac: nothing is kept any more.
        self.assertEqual(mac_places.taken(GitHub((1, FLIGHT, [job(upload_mac.FIRST)]), (2, PROOF, [job()] * 3))), "")
        # Uploaded from Linux (A221 c): no Mac will be asked for. Handed over to a Mac: its place stays.
        linux = dict(job(upload_mac.LINUX, DONE, mac=False), steps=[{"name": upload_mac.UPLOAD_STEP, "conclusion": "success"}])
        self.assertEqual(mac_places.taken(GitHub((1, FLIGHT, [linux]), (2, PROOF, [job()] * 4))), "")
        linux["steps"][0]["conclusion"] = "skipped"
        self.assertIn("one kept for the upload", mac_places.taken(GitHub((1, FLIGHT, [linux]), (2, PROOF, [job()] * 4))))
        # The second request beside it is not needed, but takes its place.
        both = [job(upload_mac.FIRST), job(upload_mac.SECOND, WAITS)]
        self.assertEqual(mac_places.taken(GitHub((1, FLIGHT, both))), "")
        self.assertEqual(mac_places.taken(GitHub((1, FLIGHT, both), (2, PROOF, [job()] * 3))), "5 of 5 Macs under way")

    def test_a_night_run_needs_room_for_all_its_macs(self):
        github = GitHub((1, PROOF, [job()]), (2, PROOF, [job()]))
        self.assertEqual([mac_places.taken(github, need) == "" for need in (1, 3, 4)], [True, True, False])


class WaitTests(unittest.TestCase):
    def test_a_low_reserve_expires_at_github_reset(self):
        for reset, minutes in (("1001", 0), ("1120", 2), ("1240", 4), (None, 180), ("?", 180)):
            with self.subTest(reset=reset):
                now, calls = [1000], []

                def answer(request, timeout):
                    response = io.BytesIO(b'{"workflow_runs":[]}')
                    response.headers = {"X-RateLimit-Remaining": "499" if not calls else "999", "X-RateLimit-Reset": reset}
                    calls.append(now[0])
                    if reset == "1001":
                        now[0] = 1001  # The window changed in flight.
                    return response

                def sleep(seconds):
                    now[0] += seconds

                reader = mac_places.reader(1200)
                with mock.patch.dict(os.environ, GITHUB_REPOSITORY="example/app", GH_TOKEN="unused"), \
                        mock.patch.object(mac_queue.urllib.request, "urlopen", answer), mock.patch.object(mac_queue.time, "time", lambda: now[0]), \
                        contextlib.redirect_stdout(io.StringIO()):
                    went = mac_places.wait(reader, 9, sleep=sleep, clock=lambda: now[0])
                    if minutes == 180:
                        self.assertTrue(went.startswith("time limit after 180 min"), went)
                        self.assertEqual(calls, [1000])
                        continue
                    self.assertEqual(went, f"a place is free after {minutes} min")
                    expected = [1000] + [int(reset)] * (4 if minutes else 3)
                    self.assertEqual(calls, expected)
                    self.assertEqual(reader.calls, len(expected))
                    reader.calls = 1200
                    with self.assertRaises(mac_queue.Budget):
                        reader("actions/runs")
                    self.assertEqual(calls, expected)

    def wait(self, *githubs, me=9, limit=mac_places.LIMIT):
        """`githubs`: the answer of each look; the last one stays."""
        left, slept, now = list(githubs), [], [0.0]

        def get(path, **query):
            github = left[0]
            if isinstance(github, Exception):
                raise github
            return github(path, **query)

        def sleep(seconds):
            slept.append(seconds)
            now[0] += seconds
            if len(left) > 1:
                left.pop(0)
        with contextlib.redirect_stdout(io.StringIO()) as out:
            went = mac_places.wait(get, me, sleep=sleep, clock=lambda: now[0], limit=limit)
        return went, len(slept), out.getvalue()

    BUILD, FREE = (1, FLIGHT, [job(GROUP, WAITS)]), (1, FLIGHT, [job(GROUP)])

    def test_it_goes_at_once_when_a_place_is_free(self):
        self.assertEqual(self.wait(GitHub((9, PROOF, [place()]))), ("a place is free after 0 min", 0, ""))

    def test_it_waits_for_the_build_and_says_so_once(self):
        went, looks, out = self.wait(GitHub(self.BUILD), GitHub(self.BUILD), GitHub(self.FREE))
        self.assertEqual((went, looks, out.count("MAC_PLACES waits")), ("a place is free after 4 min", 2, 1))

    def test_the_older_proof_goes_first(self):
        older, newer = (3, PROOF, [place()]), (12, PROOF, [place()])
        self.assertEqual(self.wait(GitHub(older, (9, PROOF, [place()]), newer), GitHub((3, PROOF, [place(DONE), job(status=WAITS)]),
                                                                                      (9, PROOF, [place()]), newer))[:2], ("a place is free after 2 min", 1))

    def test_never_for_ever_and_never_red(self):
        for answer, why in ((GitHub(self.BUILD), "waits for a Mac"), (OSError("503"), "unreadable (OSError: 503)")):
            went, looks, out = self.wait(answer, limit=600)
            self.assertIn("time limit after 10 min", went)
            self.assertIn(why, went)
            self.assertEqual(looks, 5)
            self.assertIn("::warning title=Mac places::", out)

    def test_one_missing_answer_is_no_free_place(self):
        self.assertEqual(self.wait(OSError("503"), GitHub(self.BUILD), GitHub(self.FREE))[:2], ("a place is free after 4 min", 2))


class ProofWorkflowTests(unittest.TestCase):
    def test_every_proof_waits_for_its_place(self):
        text = read(os.path.join(ROOT, ".github", "workflows", PROOF))
        jobs = yaml.safe_load(text)["jobs"]
        self.assertTrue(jobs["places"]["name"].startswith(mac_places.PLACES))
        self.assertTrue(jobs["places"]["runs-on"].startswith("ubuntu-"))
        self.assertGreater(jobs["places"]["timeout-minutes"] * 60, mac_places.LIMIT + mac_places.POLL + 5 * 60)
        step = jobs["places"]["steps"][-1]
        self.assertTrue(step["continue-on-error"])  # never red: a proof is not lost over it
        self.assertEqual(step["run"], "python3 .github/scripts/mac_places.py wait")
        macs = {name for name, body in jobs.items() if str(body["runs-on"]).startswith(("xcode-", "macos"))}
        # One job measures a Mac's recording on Linux, after it (A244).
        self.assertEqual(macs, set(jobs) - {"places", "welt-measured"})
        self.assertEqual(jobs["welt-measured"]["needs"], "film-box")
        # Red beside a request without a Mac, it would keep that one from its restart (run 52299069219).
        self.assertIn("(needs.film-box.result == 'success' || needs.film-box.result == 'failure')", jobs["welt-measured"]["if"])
        for name in macs:
            self.assertEqual(jobs[name]["needs"], "places")
            self.assertTrue(jobs[name]["if"].startswith("${{ !cancelled() && "))

    def test_a_film_box_that_is_not_whole_asks_for_no_mac(self):
        # The step is green or red on Linux, before the wait; without its green the film box has no Mac job. A commit that comes later
        # (waits) and every other proof go as before.
        text = read(os.path.join(ROOT, ".github", "workflows", PROOF))
        jobs = yaml.safe_load(text)["jobs"]
        names = [step.get("name", "") for step in jobs["places"]["steps"]]
        self.assertLess(names.index("Is the film box whole?"), names.index("Mac place"))
        check = jobs["places"]["steps"][names.index("Is the film box whole?")]
        self.assertNotIn("continue-on-error", check)
        self.assertEqual(jobs["places"]["outputs"]["film"], "${{ steps.film.outcome }}")
        self.assertEqual(check["id"], "film")
        whole = jobs["places"]["steps"][0]["with"]["sparse-checkout"]
        for mode, waits, outcome, checks, mac in (("filmbox", "false", "success", True, True), ("filmbox", "false", "failure", True, False),
                                                  ("filmbox", "false", "", True, False), ("filmbox", "true", "skipped", False, True),
                                                  ("unit", "false", "skipped", False, False)):
            with self.subTest(mode=mode, waits=waits, outcome=outcome):
                context = dict(dispatch_context("refs/heads/x"), inputs={"mode": mode, "waits": waits}, needs={"places": {"outputs": {"film": outcome}}})
                self.assertEqual(bool(gh_expr(check["if"][3:-2], context)), checks)
                self.assertEqual(bool(gh_expr(jobs["film-box"]["if"][3:-2].replace("!cancelled() && ", ""), context)), mac)
                self.assertEqual(gh_expr(whole[3:-2], context), "" if mode == "filmbox" else ".github")

    def test_the_film_check_stops_at_its_first_red(self):
        check = next(s for s in yaml.safe_load(read(os.path.join(ROOT, ".github", "workflows", PROOF)))["jobs"]["places"]["steps"] if s.get("id") == "film")
        for probe, red, status, ran in (("welt", "", 0, ["test_film_box.py"]), ("landen", "", 0, ["test_film_box.py", "test_landen.py"]),
                                        ("welt", "test_film_box.py", 1, ["test_film_box.py"]), ("landen", "test_film_box.py", 1, ["test_film_box.py"]),
                                        ("landen", "test_landen.py", 1, ["test_film_box.py", "test_landen.py"])):
            with self.subTest(probe=probe, red=red), tempfile.TemporaryDirectory() as folder:
                script = 'python3() { echo "${@: -1}" >> ran; [ "${@: -1}" != "$RED" ]; }\n' + check["run"]
                # The runner's own shell for `run` without `shell`: bash -e.
                done = subprocess.run(["bash", "-e", "-c", script], cwd=folder, env=dict(os.environ, PROBE=probe, RED=red))
                with open(os.path.join(folder, "ran"), encoding="utf-8") as f:
                    self.assertEqual((done.returncode, f.read().split()), (status, ran))

    def test_the_night_asks_for_as_many_as_it_has(self):
        # The Mac jobs a night run starts with. The UI night run asks for more than all five after its build (24.12.2026, run
        # 51490472958: seven beside Build 116, which had no Mac until that run was stopped).
        for name, need in (("codeql.yml", 1), ("ui-stress.yml", 1), ("code-checks.yml", 1), (NIGHT, 4), (UI, mac_queue.MACS)):
            self.assertEqual({slot.macs for slot in conductor.TIMETABLE if slot.workflow == name}, {need}, name)


if __name__ == "__main__":
    unittest.main()
