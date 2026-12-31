"""linux_gate.py against the real check runs of six commits (A71, BEFUNDE Z26: every new check line is
tested on Linux against saved real output, the green and the red case). Saved 30.11.2026 from
GET commits/{sha}/check-runs, cut down to what the gate reads and what tells the runs apart (id,
name, status, conclusion, start and end, check suite):

- 13725a99 (PR #53): "App rules and strings" red; the full Mac run went on anyway.
- 4a10b6f5: "SwiftLint" red.
- be07af56: "Core tests (Linux)" red, CI's and ui.yml's own.
- 87828a0b (PR #53): all green; two "Core tests (Linux)", CI's and ui.yml's (two check suites).
- 7bd7f2a7: three "Core tests (Linux)", the oldest cancelled, two green.
- dc4d82b7: "Core tests (Linux)" green, then a newer one cancelled.

What GitHub never gave on one commit so far (a newer run over an older red: a pull request opened
again, a re-run) is one of these with one run added or changed; each test says which.

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import io
import json
import os
import sys
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import linux_gate  # noqa: E402

FIXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "linux_gate")


def runs(sha):
    with open(os.path.join(FIXTURES, f"check-runs-{sha}.json"), encoding="utf-8") as f:
        return json.load(f)["check_runs"]


def only(sha, name):
    return [run for run in runs(sha) if run["name"] == name]


def newer(run, **changes):
    """A run of the same check after `run` (a new check suite: a pull request opened again)."""
    return dict(run, id=run["id"] + 1000, check_suite={"id": run["check_suite"]["id"] + 1}, **changes)


class Clock:
    """Wall-clock time that moves only when slept or read (`reading` seconds a read)."""

    def __init__(self, reading=0):
        self.now, self.slept, self.reading = 0.0, [], reading

    def __call__(self):
        return self.now

    def sleep(self, seconds):
        self.slept.append(seconds)
        self.now += seconds

    def read(self, answer):
        def read():
            self.now += self.reading
            return answer() if callable(answer) else answer
        return read


class LinuxGateTests(unittest.TestCase):
    def gate(self, answer, **kwargs):
        clock = Clock(kwargs.pop("reading", 0))
        status, out = linux_gate.gate(clock.read(answer), sleep=clock.sleep, clock=clock, **kwargs)
        return status, out, clock

    def test_the_red_checks_of_three_commits_keep_the_macs_free(self):
        for sha, name in (("13725a99", "App rules and strings"), ("4a10b6f5", "SwiftLint"), ("be07af56", "Core tests (Linux)")):
            with self.subTest(sha=sha):
                status, out, clock = self.gate(runs(sha))
                self.assertEqual(status, 1)
                self.assertEqual(out[0], f"LINUX_GATE red: {name}")
                self.assertIn("no Mac run", out[1])
                # M1 (second review, round 2): a red of the machinery is re-run once, not fixed in a commit.
                self.assertIn("re-run that job once, then this run", out[1])
                self.assertEqual(clock.slept, [])

    def test_the_green_commits_run_at_once(self):
        for sha in ("87828a0b", "7bd7f2a7", "dc4d82b7"):
            with self.subTest(sha=sha):
                status, out, clock = self.gate(runs(sha))
                self.assertEqual((status, out, clock.slept), (0, ["LINUX_GATE green or open: the run goes on"], []))

    def test_quick_checks_are_awaited_then_the_run_goes_on(self):
        pending = [dict(run, status="in_progress", conclusion=None) for run in runs("87828a0b")]
        status, out, clock = self.gate(pending, wait=60)
        self.assertEqual((status, clock.slept), (0, [15, 15, 15, 15]))
        self.assertIn("still running after 60 s: App rules and strings, SwiftLint", out[0])
        # Turning red while awaited stops the run.
        answers = iter([pending, runs("13725a99")])
        self.assertEqual(self.gate(lambda: next(answers))[0], 1)

    def test_the_wait_is_wall_clock_time_reads_included(self):
        # B5: a slow API (50 s a read) never stretches the wait: 60 s, plus one read at most.
        pending = [dict(run, status="in_progress", conclusion=None) for run in runs("87828a0b")]
        status, out, clock = self.gate(pending, wait=60, reading=50)
        self.assertEqual((status, clock.slept), (0, [10]))
        self.assertLessEqual(clock.now, 60 + 50)

    def test_the_second_look_after_the_mac_queue_reads_once_and_never_waits(self):
        # A100 (second review of step 2, M2): after up to 90 min in the queue the plan job reads the checks
        # again with --wait 0: core tests that ended red by then stop the Macs; open quick checks never hold.
        self.assertEqual(self.gate(runs("be07af56"), wait=0)[0], 1)
        pending = [dict(run, status="in_progress", conclusion=None) for run in runs("87828a0b")]
        reads = []
        status, out, clock = self.gate(lambda: reads.append(1) or pending, wait=0)
        self.assertEqual((status, clock.slept, len(reads)), (0, [], 1))
        self.assertIn("still running after 0 s: App rules and strings, SwiftLint", out[0])

    def test_the_slow_core_tests_are_not_awaited(self):
        core_running = [dict(run, status="in_progress", conclusion=None) if run["name"] == "Core tests (Linux)" else run
                        for run in runs("87828a0b")]
        status, _, clock = self.gate(core_running)
        self.assertEqual((status, clock.slept), (0, []))

    def test_an_older_red_under_a_newer_run_does_not_block(self):
        # B1: 13725a99's red rules under a newer run of them (the pull request opened again).
        red = only("13725a99", "App rules and strings")[0]
        others = [run for run in runs("13725a99") if run["name"] != red["name"]]
        going = [red, newer(red, status="in_progress", conclusion=None)] + others
        status, out, clock = self.gate(going, wait=30)
        self.assertEqual((status, clock.slept), (0, [15, 15]))
        self.assertIn("still running after 30 s: App rules and strings", out[0])
        self.assertEqual(self.gate([red, newer(red, conclusion="success")] + others)[0], 0)
        self.assertEqual(self.gate([red, newer(red, conclusion="failure")] + others)[0], 1)

    def test_a_red_of_the_core_tests_in_ci_or_in_ui_counts(self):
        # 87828a0b has two: CI's (older) and ui.yml's own (newer). A red of either holds the next run of the commit
        # back (a red test is fixed in a new commit, never re-run to green). Until A176 (22.12.2026) a newer green one hid
        # an older red; since then ui.yml's holds the hard time limits, and CI's only reports them.
        ci_run, ui_run = sorted(only("87828a0b", "Core tests (Linux)"), key=lambda run: run["id"])
        rest = [run for run in runs("87828a0b") if run["name"] != "Core tests (Linux)"]
        status, out, _ = self.gate(rest + [ci_run, dict(ui_run, conclusion="failure")])
        self.assertEqual((status, out[0]), (1, "LINUX_GATE red: Core tests (Linux)"))
        self.assertEqual(self.gate(rest + [dict(ci_run, conclusion="failure"), ui_run])[0], 1)
        # CI's run started again ("Re-run failed jobs" for its Mac job): its green core tests get a newer id, as in run
        # 51078560594 (717344030, then 747414983). The hard red of ui.yml stays.
        again = dict(ci_run, id=ui_run["id"] + 1000)
        self.assertEqual(self.gate(rest + [ci_run, dict(ui_run, conclusion="failure"), again])[0], 1)
        # The job itself run again in its own run (the machinery was red, apt): the newer result counts. GitHub lists only
        # that one, so a red test under a re-run is found by the verdict (OtherRunsTests), not here.
        red = dict(ui_run, conclusion="failure")
        self.assertEqual(self.gate(rest + [ci_run, red, dict(ui_run, id=ui_run["id"] + 1000)])[0], 0)

    def test_only_the_core_tests_for_a_full_run_by_hand(self):
        for sha, code in (("be07af56", 1), ("4a10b6f5", 0), ("13725a99", 0), ("87828a0b", 0)):
            with self.subTest(sha=sha), mock.patch.object(linux_gate, "check_runs", lambda asked: runs(asked)), \
                    mock.patch("sys.stdout", io.StringIO()):
                self.assertEqual(linux_gate.main(["--sha", sha, "--wait", "0", "--core-only"]), code)

    def test_a_run_without_result_leaves_the_one_before_it(self):
        # dc4d82b7: green core tests, then a newer cancelled one: green. 13725a99 with a newer
        # cancelled run of its red rules: still red. 13725a99's core tests, both cancelled: no result.
        self.assertEqual(linux_gate.judge(runs("dc4d82b7")), ([], []))
        red = only("13725a99", "App rules and strings")[0]
        self.assertEqual(linux_gate.judge([red, newer(red, conclusion="cancelled")]), (["App rules and strings"], []))
        self.assertEqual(linux_gate.judge(only("13725a99", "Core tests (Linux)")), ([], []))
        self.assertEqual(linux_gate.newest(only("13725a99", "Core tests (Linux)")), {})

    def test_other_checks_do_not_block(self):
        self.assertEqual(linux_gate.judge([{"id": 1, "name": "UI verdict (full)", "status": "completed",
                                            "conclusion": "failure"}]), ([], []))

    def test_an_unreadable_api_never_blocks(self):
        def broken():
            raise RuntimeError("HTTP 403")
        status, out, clock = self.gate(broken)
        self.assertEqual((status, clock.slept), (0, []))
        self.assertEqual(out, ["LINUX_GATE unreadable (HTTP 403): the run goes on"])


class OtherRunsTests(unittest.TestCase):
    """Second review of A176, round 2 (A): a red of "Core tests (Linux)" in another run of the commit stays one."""
    SHA = "5" * 40

    @staticmethod
    def job(conclusion, steps=(), attempt=1, name="Core tests (Linux)", job_id=1):
        listed = [{"name": "Install SQLite headers", "conclusion": "success"}] + [{"name": n, "conclusion": c} for n, c in steps]
        return {"id": job_id, "name": name, "status": "completed", "conclusion": conclusion, "run_attempt": attempt,
                "started_at": f"2026-12-22T1{attempt}:00:00Z", "steps": listed, "html_url": f"https://example/job/{job_id}"}

    def look(self, others, run_id=1, broken="", ci=None, **changed):
        """other_runs of run 1 with `others` {run id: its jobs, every attempt} of ui.yml and `ci` of ci.yml."""
        jobs = {1: [self.job("success")], **others, **(ci or {})}
        listed = lambda runs: {"total_count": len(runs), "workflow_runs": [{"id": i, "head_sha": self.SHA} for i in runs]}  # noqa: E731
        listing = dict(listed([1, *others]), **changed)
        self.asked = []

        def call(path, **params):
            self.asked.append((path, params))
            if broken and broken in path:
                raise linux_gate.ui_evidence.ApiError("HTTP 502")
            if path == "actions/workflows/ui.yml/runs":
                return listing
            if path == "actions/workflows/ci.yml/runs":
                return listed(ci or {})
            found = jobs[int(path.split("/")[2])]
            return {"total_count": len(found), "jobs": found}
        status, lines = linux_gate.other_runs(self.SHA, run_id, call)
        return status, "\n".join(lines)

    def test_a_red_in_any_attempt_of_another_run_blocks(self):
        red = self.job("failure", [("Build and test", "failure")], job_id=7)
        for what, jobs in {"attempt 1": [red], "under a green re-run": [red, self.job("success", attempt=2, job_id=8)],
                           "under a skipped re-run": [red, dict(self.job("skipped", attempt=2, job_id=8), steps=[])],
                           "stopped by its time limit": [self.job("cancelled", [("Build and test", "failure")], job_id=7)]}.items():
            with self.subTest(what=what):
                status, text = self.look({2: jobs})
                self.assertEqual(status, 1)
                self.assertRegex(text, r"^::error title=Core tests \(Linux\) red on this commit::run 2, attempt 1: \w+ in Build and "
                                       r"test \(https://example/job/7\)\. A red test is never run again to green")
        self.assertEqual(self.asked[0], ("actions/workflows/ui.yml/runs", {"head_sha": self.SHA, "per_page": 100}))
        self.assertEqual(self.asked[2][1]["filter"], "all")  # every attempt, not only the newest

    def test_a_red_of_the_draft_in_ci_blocks(self):
        # Z719: only CI runs a draft's core tests. Re-run there to green and then marked ready, or ready before they ended.
        red = self.job("failure", [("Build and test", "failure")], job_id=7)
        for what, jobs in {"red": [red], "under a green re-run": [red, self.job("success", attempt=2, job_id=8)]}.items():
            with self.subTest(what=what):
                status, text = self.look({}, ci={2: jobs})
                self.assertEqual(status, 1)
                self.assertIn("red on this commit::run 2, attempt 1: failure in Build and test", text)
        self.assertEqual(self.asked[1], ("actions/workflows/ci.yml/runs", {"head_sha": self.SHA, "per_page": 100}))
        for what, jobs in {"green": [self.job("success")], "still going": [dict(self.job(None), status="in_progress")],
                           "a download": [self.job("failure", [("Initialize containers", "failure")])]}.items():
            with self.subTest(what=what):
                self.assertEqual(self.look({}, ci={2: jobs})[0], 0)

    def test_red_load_step_blocks_while_the_log_is_uploading(self):
        # A real failed step, now in CI's load part. The verdict reads the job before the upload ends.
        with open(os.path.join(FIXTURES, "..", "kurzbefund", "jobs-48251522500.json"), encoding="utf-8") as f:
            core = next(j for j in json.load(f)["jobs"] if j["name"] == linux_gate.CORE)
        steps = core["steps"][:7]
        upload = {"name": "Upload the log for the job core-linux", "status": "in_progress", "conclusion": None}
        part = dict(core, id=7, name="Core tests, load (Linux)", status="in_progress", conclusion=None, steps=[*steps, upload])
        status, text = self.look({}, ci={2: [part]})
        self.assertEqual(status, 1)
        self.assertIn("failure in Build and test", text)
        upload.update(status="completed", conclusion="cancelled")
        self.assertEqual(self.look({}, ci={2: [dict(part, status="completed", conclusion="cancelled")]})[0], 1)

    def test_open_or_skipped_load_step_is_no_failure(self):
        for result in (None, "skipped"):
            part = self.job(None, [("Download the compile cache", "failure"), ("Build and test", result)], name="Core tests, load (Linux)")
            part["steps"][-1].update(status="in_progress" if result is None else "completed", started_at=part["started_at"])
            with self.subTest(result=result):
                self.assertEqual(self.look({}, ci={2: [dict(part, status="in_progress")]})[0], 0)

    def test_what_is_no_red_test_does_not_block(self):
        for what, jobs in {"green": [self.job("success")], "no job": [], "still going": [dict(self.job(None), status="in_progress")],
                           "apt": [self.job("failure", [("Time limits reported", "failure")])],
                           "a newer push": [self.job("cancelled", [("Build and test", "cancelled")])],
                           "another job": [self.job("failure", [("Build and test app", "failure")], name="UI build")]}.items():
            with self.subTest(what=what):
                self.assertEqual(self.look({2: jobs})[0], 0)
        # The run itself is not read here: its own attempts are the verdict's step before (earlier_attempts.py).
        self.assertEqual(self.look({}), (0, "OTHER_RUNS 0 other run(s) of 5555555: no red Core tests (Linux)"))
        self.assertEqual(len(self.asked), 2)

    def test_it_fails_closed(self):
        green = {2: [self.job("success")]}
        for what, case in {"no run list": {"broken": "ui.yml"}, "no list of CI": {"broken": "ci.yml"}, "no jobs": {"broken": "runs/2"}, "more runs than listed": {"total_count": 101},
                           "this run missing": {"run_id": 9}, "no answer": {"workflow_runs": None},
                           "another commit": {"workflow_runs": [{"id": 1, "head_sha": "6" * 40}, {"id": 2, "head_sha": self.SHA}]}}.items():
            with self.subTest(what=what):
                status, text = self.look(green, **case)
                self.assertEqual(status, 1)
                self.assertIn("::error title=Other runs of this commit::not readable (", text)
        self.assertEqual(self.look(green)[0], 0)

    def test_the_command_line(self):
        with mock.patch.object(linux_gate, "other_runs", return_value=(1, ["red"])) as looked, \
                mock.patch("sys.stdout", io.StringIO()) as out:
            self.assertEqual(linux_gate.main(["--sha", "abc", "--other-runs", "12"]), 1)
        looked.assert_called_once_with("abc", 12)
        self.assertEqual(out.getvalue(), "red\n")


class Page(io.BytesIO):
    def __enter__(self):
        return self

    def __exit__(self, *exc):
        return False


class CheckRunsReadTests(unittest.TestCase):
    """B4: every page is read; B5: one try of READ_TIMEOUT seconds each."""

    ENV = {"GITHUB_REPOSITORY": "fuxinger/albumist-ios", "GH_TOKEN": "t", "GITHUB_API_URL": "https://api.example"}

    @staticmethod
    def answers(total, sizes):
        pages = iter(sizes)
        asked = []

        def urlopen(request, timeout):
            asked.append((request.full_url, timeout))
            body = {"total_count": total, "check_runs": [{"id": len(asked) * 1000 + i} for i in range(next(pages))]}
            return Page(json.dumps(body).encode())
        return urlopen, asked

    def test_every_page_is_read(self):
        urlopen, asked = self.answers(150, [100, 50])
        with mock.patch.dict(os.environ, self.ENV), mock.patch.object(linux_gate.urllib.request, "urlopen", urlopen):
            self.assertEqual(len(linux_gate.check_runs("abc")), 150)
        self.assertEqual([url.split("?")[1] for url, _ in asked], ["per_page=100&page=1", "per_page=100&page=2"])
        self.assertTrue(asked[0][0].startswith("https://api.example/repos/fuxinger/albumist-ios/commits/abc/check-runs?"))
        self.assertEqual({timeout for _, timeout in asked}, {linux_gate.READ_TIMEOUT})

    def test_too_many_pages_count_as_unreadable(self):
        urlopen, _ = self.answers(400, [100, 100, 100])
        with mock.patch.dict(os.environ, self.ENV), mock.patch.object(linux_gate.urllib.request, "urlopen", urlopen):
            with self.assertRaises(ValueError):
                linux_gate.check_runs("abc")


if __name__ == "__main__":
    unittest.main()
