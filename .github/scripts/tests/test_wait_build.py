"""wait_build.py against the real job lists of four runs (BAU-LISTE B3; BEFUNDE Z26: every new check line of the build
pipeline is tested on Linux against saved real output, the green and the red case). Saved 2.12.2026 from
GET actions/runs/{id}/attempts/{n}/jobs, cut down to what the script reads (fixtures/wait_build/):

- ui-46866312711-attempt-2: a PR run's second attempt (A73 restarted three groups): the UI build of attempt 1 is
  listed again in attempt 2, green. A group of a re-run must take it at once.
- ui-46912414660-attempt-1: PR #81, the UI build got no Mac (Z28): cancelled after 15 min without a step.
- ui-46912414660-attempt-2-queued: the same run restarted, the UI build queued again.
- testflight-46916890340-early: a TestFlight run whose fast-gate call of ui.yml was skipped (one job, no "UI build").
And from fixtures/requeue/: c-testflight-daily-46436899782-1 ("UI flow / UI build" green in a TestFlight run).

What GitHub never gave in a saved answer is one of these with one job changed; each test says which.

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import copy
import io
import json
import os
import sys
import unittest
from contextlib import redirect_stdout
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import wait_build  # noqa: E402

FIXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures")


def jobs(name):
    with open(os.path.join(FIXTURES, "wait_build", f"{name}.json"), encoding="utf-8") as f:
        return json.load(f)["answer"]["jobs"]


def testflight_jobs():
    with open(os.path.join(FIXTURES, "requeue", "c-testflight-daily-46436899782-1.json"), encoding="utf-8") as f:
        return json.load(f)["answers"]["actions/runs/46436899782/attempts/1/jobs"]["jobs"]


def changed(job_list, job_name, **fields):
    """The list with the job `job_name` changed (a state GitHub gives, not saved yet)."""
    out = copy.deepcopy(job_list)
    for job in out:
        if job["name"] == job_name:
            job.update(fields)
    return out


class Clock:
    def __init__(self):
        self.now = 0.0
        self.slept = []

    def sleep(self, seconds):
        self.slept.append(seconds)
        self.now += seconds

    def __call__(self):
        return self.now


def run(mode, answers, limit=600, poll=10):
    """wait() over a sequence of answers (a list of jobs, or an exception for an unreadable read); the last repeats."""
    clock, left = Clock(), list(answers)

    def read():
        answer = left.pop(0) if len(left) > 1 else left[0]
        if isinstance(answer, Exception):
            raise answer
        return answer
    status, lines = wait_build.wait(mode, read, limit, poll, sleep=clock.sleep, clock=clock)
    return status, lines, clock


class StateTests(unittest.TestCase):
    def test_a_build_carried_over_green_lets_both_waits_go_at_once(self):
        for mode in ("started", "done"):
            with self.subTest(mode=mode):
                verdict, what = wait_build.state(jobs("ui-46866312711-attempt-2"), mode)
                self.assertEqual(verdict, "go")
                self.assertIn("UI build green", what)

    def test_a_build_without_a_mac_is_red_for_both(self):
        for mode in ("started", "done"):
            with self.subTest(mode=mode):
                verdict, what = wait_build.state(jobs("ui-46912414660-attempt-1"), mode)
                self.assertEqual(verdict, "red")
                self.assertEqual(what, "UI build ended cancelled, no runner")

    def test_a_queued_build_waits(self):
        for mode in ("started", "done"):
            with self.subTest(mode=mode):
                self.assertEqual(wait_build.state(jobs("ui-46912414660-attempt-2-queued"), mode),
                                 ("queued", "UI build queued"))

    def test_a_running_build_lets_only_the_groups_start(self):
        # The queued build of attempt 2 as GitHub lists it once a Mac took it (status in_progress, a runner name).
        running = changed(jobs("ui-46912414660-attempt-2-queued"), "UI build", status="in_progress",
                          runner_name="GitHub Actions 1000006999", started_at="2026-12-02T15:50:01Z")
        verdict, what = wait_build.state(running, "started")
        self.assertEqual(verdict, "go")
        self.assertIn("has a Mac (GitHub Actions 1000006999, since 2026-12-02T15:50:01Z)", what)
        self.assertEqual(wait_build.state(running, "done"), ("wait", "UI build in_progress"))

    def test_a_build_red_after_its_steps_is_red_without_the_runner_note(self):
        # The green build of 46866312711 as a failed one (a compile error ends "Build for testing" red).
        red = changed(jobs("ui-46866312711-attempt-2"), "UI build", conclusion="failure")
        for mode in ("started", "done"):
            with self.subTest(mode=mode):
                self.assertEqual(wait_build.state(red, mode), ("red", "UI build ended failure"))

    def test_the_build_of_a_called_workflow(self):
        verdict, what = wait_build.state(testflight_jobs(), "done")
        self.assertEqual(verdict, "go")
        self.assertTrue(what.startswith("UI flow / UI build green"), what)

    def test_no_build_job_or_two_fail_closed(self):
        # The TestFlight run before its UI flow is listed: only the skipped fast-gate call.
        self.assertEqual(wait_build.state(jobs("testflight-46916890340-early"), "started"),
                         ("missing", "no job \"UI build\" in this run attempt"))
        both = testflight_jobs() + changed([j for j in testflight_jobs() if j["name"] == "UI flow / UI build"],
                                           "UI flow / UI build", name="UI smoke test (fast gate) / UI build")
        verdict, what = wait_build.state(both, "done")
        self.assertEqual(verdict, "red")
        self.assertIn("2 jobs \"UI build\"", what)

    def test_a_skipped_build_is_no_build(self):
        skipped = changed(jobs("ui-46866312711-attempt-2"), "UI build", conclusion="skipped")
        self.assertEqual(wait_build.state(skipped, "started")[0], "missing")

    def test_only_the_job_named_ui_build_counts(self):
        names = [j["name"] for j in jobs("ui-46866312711-attempt-2")]
        self.assertIn("UI build", names)
        self.assertEqual([j["name"] for j in wait_build.build_jobs(jobs("ui-46866312711-attempt-2"))], ["UI build"])
        self.assertEqual(wait_build.build_jobs([{"name": "UI build has a Mac"}, {"name": "Release build smoke test (UI)"}]),
                         [])


class WaitTests(unittest.TestCase):
    def test_green_at_once_with_one_read(self):
        status, lines, clock = run("done", [jobs("ui-46866312711-attempt-2")])
        self.assertEqual(status, 0)
        self.assertEqual(clock.slept, [])
        self.assertTrue(lines[0].startswith("UI_BUILD_WAIT done: UI build green"), lines)
        self.assertTrue(lines[0].endswith("waited 0 s, 1 reads"), lines)

    def test_queued_then_running_then_green(self):
        queued = jobs("ui-46912414660-attempt-2-queued")
        running = changed(queued, "UI build", status="in_progress", runner_name="GitHub Actions 1")
        green = changed(running, "UI build", status="completed", conclusion="success")
        status, lines, clock = run("started", [queued, queued, running])
        self.assertEqual((status, clock.slept), (0, [10, 10]))
        self.assertIn("has a Mac", lines[0])
        status, lines, clock = run("done", [running, running, running, green], poll=30)
        self.assertEqual((status, clock.slept), (0, [30, 30, 30]))
        self.assertIn("waited 90 s, 4 reads", lines[0])

    def test_red_build_ends_the_wait_red_with_an_error_line(self):
        status, lines, _ = run("done", [jobs("ui-46912414660-attempt-1")])
        self.assertEqual(status, 1)
        self.assertTrue(lines[0].startswith("UI_BUILD_WAIT done red: UI build ended cancelled, no runner"), lines)
        self.assertTrue(lines[1].startswith("::error title=UI build::UI build ended cancelled, no runner: no test ran"))

    def test_unreadable_answers_are_read_again_and_counted(self):
        status, lines, clock = run("started", [OSError("HTTP 502"), OSError("timed out"),
                                               jobs("ui-46866312711-attempt-2")])
        self.assertEqual((status, clock.slept), (0, [10, 10]))
        self.assertIn("3 reads, 2 unreadable", lines[0])

    def test_the_limit_ends_a_wait_red(self):
        status, lines, clock = run("started", [jobs("ui-46912414660-attempt-2-queued")], limit=25, poll=10)
        self.assertEqual(status, 1)
        self.assertEqual(clock.slept, [10, 10, 5])
        self.assertIn("still UI build queued after 25 s", lines[0])
        self.assertTrue(lines[1].startswith("::error title=UI build::no green \"UI build\" within 0 min"), lines)

    def test_a_long_wait_reads_every_30_s_after_10_min(self):
        # The token's calls of the hour are shared by every run of the repository (a build waiting an hour for a Mac).
        status, lines, clock = run("started", [jobs("ui-46912414660-attempt-2-queued")], limit=700, poll=10)
        self.assertEqual(status, 1)
        self.assertEqual(clock.slept, [10] * 60 + [30, 30, 30, 10])
        self.assertIn("still UI build queued after 700 s; waited 700 s, 65 reads", lines[0])

    def test_done_frees_the_mac_when_its_build_has_none_for_5_min(self):
        # Second review B3, M1: "Re-run failed jobs" by hand after a build red with a Mac carries "UI build has a Mac"
        # over, so the groups start beside their build, which may wait for exactly their Macs. The state a group sees
        # then is the saved answer of PR #81's restart: its UI build queued again.
        queued = jobs("ui-46912414660-attempt-2-queued")
        status, lines, clock = run("done", [queued], limit=3600, poll=30)
        self.assertEqual(status, 1)
        self.assertEqual(clock.slept, [30] * 10)
        self.assertEqual(lines[0], "UI_BUILD_WAIT done red: UI build queued for 5 min while this group has a Mac; "
                                   "waited 300 s, 11 reads")
        self.assertTrue(lines[1].startswith("::error title=UI build::UI build queued: the UI build of this run attempt "
                                            "has no Mac after 5 min, but this group has one"), lines)
        self.assertIn("Re-run the failed jobs again once the UI build has run", lines[1])

    def test_done_waits_on_when_the_build_gets_its_mac_within_5_min(self):
        queued = jobs("ui-46912414660-attempt-2-queued")
        running = changed(queued, "UI build", status="in_progress", runner_name="GitHub Actions 1")
        green = changed(running, "UI build", status="completed", conclusion="success")
        status, lines, clock = run("done", [queued] * 9 + [running] * 9 + [green], limit=3600, poll=30)
        self.assertEqual(status, 0)
        self.assertIn("waited 540 s, 19 reads", lines[0])
        # The count starts again: a build without a Mac twice for 4.5 min is no 5 min in a row.
        status, _, _ = run("done", [queued] * 10 + [running] + [queued] * 10 + [green], limit=3600, poll=30)
        self.assertEqual(status, 0)

    def test_an_unreadable_read_keeps_the_count_of_a_build_without_a_mac(self):
        queued = jobs("ui-46912414660-attempt-2-queued")
        status, lines, _ = run("done", [queued] * 5 + [OSError("HTTP 502")] + [queued], limit=3600, poll=30)
        self.assertEqual(status, 1)
        self.assertIn("queued for 5 min", lines[0])
        self.assertIn("11 reads, 1 unreadable", lines[0])

    def test_started_waits_for_a_build_without_a_mac_as_long_as_it_takes(self):
        # The build may wait for a Mac that other runs hold; the groups have none yet, so no limit but the job's.
        status, lines, clock = run("started", [jobs("ui-46912414660-attempt-2-queued")], limit=1200, poll=10)
        self.assertEqual(status, 1)
        self.assertIn("still UI build queued after 1200 s", lines[0])

    def test_a_missing_build_is_read_again_for_2_min(self):
        # Second review B3: GitHub might list the build a moment after this job (never seen); before, the first read
        # ended it red at once and no group started.
        early, listed = jobs("testflight-46916890340-early"), testflight_jobs()
        status, lines, clock = run("started", [early] * 12 + [listed], limit=9000, poll=10)
        self.assertEqual((status, clock.slept), (0, [10] * 12))
        self.assertIn("waited 120 s, 13 reads", lines[0])
        status, lines, _ = run("done", [early], limit=3600, poll=30)
        self.assertEqual(status, 1)
        self.assertEqual(lines[0], "UI_BUILD_WAIT done red: no job \"UI build\" in this run attempt after 2 min; "
                                   "waited 120 s, 5 reads")
        self.assertEqual(lines[1], "::error title=UI build::no job \"UI build\" in this run attempt after 2 min: no test "
                                   "ran here.")

    def test_unreadable_until_the_limit_fails_closed(self):
        status, lines, _ = run("done", [OSError("HTTP 403 rate limit")], limit=60, poll=30)
        self.assertEqual(status, 1)
        self.assertIn("still unreadable (HTTP 403 rate limit) after 60 s", lines[0])


class MainTests(unittest.TestCase):
    def test_limits_and_polls_by_mode(self):
        self.assertEqual(wait_build.LIMITS, {"started": 9000, "done": 3600})
        self.assertEqual(wait_build.POLLS, {"started": 10, "done": 30})
        self.assertEqual((wait_build.SLOW_AFTER, wait_build.SLOW_POLL), (600, 30))
        self.assertEqual((wait_build.QUEUED_LIMIT, wait_build.MISSING_GRACE), (300, 120))

    def test_main_reads_this_attempt_and_writes_the_summary(self):
        seen = {}

        def fake_wait(mode, read, limit, poll):
            seen.update(mode=mode, limit=limit, poll=poll)
            return 0, ["UI_BUILD_WAIT done: UI build green; waited 0 s, 1 reads"]
        with mock.patch.object(wait_build, "wait", fake_wait), \
                mock.patch.dict(os.environ, {"GITHUB_STEP_SUMMARY": os.devnull}):
            with redirect_stdout(io.StringIO()) as out:
                self.assertEqual(wait_build.main(["done"]), 0)
        self.assertEqual(seen, {"mode": "done", "limit": 3600, "poll": 30})
        self.assertIn("UI_BUILD_WAIT done", out.getvalue())

    def test_the_api_path_names_the_attempt(self):
        answer = io.BytesIO(json.dumps({"total_count": 1, "jobs": [{"name": "UI build"}]}).encode())
        env = {"GITHUB_REPOSITORY": "o/r", "GITHUB_RUN_ID": "46912414660", "GITHUB_RUN_ATTEMPT": "2", "GH_TOKEN": "t",
               "GITHUB_API_URL": "https://api.example"}
        with mock.patch.dict(os.environ, env), mock.patch("urllib.request.urlopen") as urlopen:
            urlopen.return_value.__enter__.return_value = answer
            self.assertEqual(wait_build.attempt_jobs(), [{"name": "UI build"}])
        url = urlopen.call_args[0][0].full_url
        self.assertEqual(url, "https://api.example/repos/o/r/actions/runs/46912414660/attempts/2/jobs?per_page=100&page=1")


if __name__ == "__main__":
    unittest.main()
