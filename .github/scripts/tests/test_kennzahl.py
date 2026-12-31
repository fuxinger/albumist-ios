"""Tests for .github/scripts/kennzahl.py and .github/workflows/kennzahl.yml (runs on Linux, no network).

GitHub's real answers of 9.12.2026, read at 10:31 UTC over the last day (fixtures/kennzahl/api-2026-12-09.json):
trimmed to the fields the script reads, the titles of the pull requests neutral, the plan jobs' logs cut to their
MAC_QUEUE lines. They pass through flaky_history.Api itself (its opener answers in GitHub's place), so the paths,
parameters and counted calls are the real ones. That day is the red case (four full runs at 70 minutes or more); the
green case is the same answers without the red and the slow runs (BEFUNDE Z26: a green and a red case against real
output). Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import contextlib
import copy
import datetime
import http.client
import io
import json
import os
import re
import sys
import tempfile
import unittest
import unittest.mock
import urllib.error

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
sys.path.insert(0, os.path.join(HERE, ".."))
import conductor  # noqa: E402
import flaky_history  # noqa: E402
import kennzahl  # noqa: E402

with open(os.path.join(HERE, "fixtures", "kennzahl", "api-2026-12-09.json"), encoding="utf-8") as fixture:
    REAL = json.load(fixture)
NOW = kennzahl.parse(REAL["now"])
PREFIX = f"{flaky_history.API}/repos/o/r/"
UI_RUNS = "actions/workflows/ui.yml/runs?per_page=100&page=1&created=%3E%3D2026-12-08T10%3A31%3A51Z"
# The real entry of .github/ui-report-only.json on main 142c90a (Z113, deleted again by the Bau-Strecke on 9.12.2026).
Z113 = {"test": "AlbumistFlowUITests/test3_TapThroughSweep", "failure": "Row '16 Vorschläge bereit, Ansehen' on Vorschläge did nothing",
        "jobs": [143950913628, 144761815242],
        "finding": "Z113 (zweimal an derselben Stelle: die Zeile scrollt mit Absicht in der Seite, U-01; der Durchgang kennt nur "
                   "neuen Titel oder Blatt)",
        "evidence": "UI-Nachtlauf 47017510621 Job 143950913628 (3.12.2026, main ad8ca04) und UI-Nachtlauf 47249459395 Job "
                    "144761815242 (4.12.2026, main ad8ca04)", "since": "2026-12-04 Bau-Strecke"}


class Response(io.BytesIO):
    def __init__(self, body: bytes, left: str):
        super().__init__(body)
        self.headers = {"X-RateLimit-Remaining": left}


class GitHub:
    """flaky_history.Api's opener: each request gets the saved answer of its path and parameters (404 for any other)."""

    def __init__(self, answers, broken=(), left="4000"):
        self.answers, self.broken, self.left, self.asked = answers, broken, left, []

    def __call__(self, request, timeout):
        path, _, query = request.full_url[len(PREFIX):].partition("?")
        key = f"download:{path}" if path.endswith("/logs") else f"{path}?{query}"
        self.asked.append((request, key))
        if any(part in key for part in self.broken):
            raise http.client.RemoteDisconnected("Remote end closed connection without response")
        if not request.full_url.startswith(PREFIX) or key not in self.answers:
            raise urllib.error.HTTPError(request.full_url, 404, "Not Found", None, None)
        answer = self.answers[key]
        return Response(answer.encode() if isinstance(answer, str) else json.dumps(answer).encode(), self.left)


def report_only_file(folder, entries):
    path = os.path.join(folder, "ui-report-only.json")
    with open(path, "w", encoding="utf-8") as f:
        json.dump({"entries": entries}, f, ensure_ascii=False)
    return path


def read(answers=None, max_calls=kennzahl.MAX_CALLS, broken=(), left="4000", entries=(), now=NOW):
    """(the report, the fake GitHub) for the last day before `now`."""
    github = GitHub(REAL["answers"] if answers is None else answers, broken, left)
    api = flaky_history.Api("t", "o/r", max_calls, opener=github)
    with tempfile.TemporaryDirectory() as folder:
        return kennzahl.collect(api, now, 1, report_only_file(folder, list(entries))), github


def without(*run_ids, conclusion=None):
    """The real answers without some UI runs: by id, and all of a conclusion."""
    answers = copy.deepcopy(REAL["answers"])
    runs = [r for r in answers[UI_RUNS]["workflow_runs"] if r["id"] not in run_ids and r.get("conclusion") != conclusion]
    answers[UI_RUNS].update(workflow_runs=runs, total_count=len(runs))
    return answers


SLOW = (48231049692, 48236641464, 48242698208, 48255206604)  # full runs of 9.12.2026 at 70 minutes or more


class RealDayTests(unittest.TestCase):
    """9.12.2026, the last day up to 10:31 UTC: the red case."""

    @classmethod
    def setUpClass(cls):
        cls.report, cls.github = read()

    def test_every_full_run_of_a_pull_request_with_its_times(self):
        full = {r["run"]: r for r in self.report["full_runs"]}
        # Ready to verdict, to the first Mac, the Mac queue (plan job), the verdict.
        expected = {48229119738: (58.9, 4.2, 0, "failure"), 48231049692: (100.5, 24.6, 0, "failure"),
                    48236641464: (92.9, 18.8, 11, "success"), 48242698208: (75.5, 8.1, 4, "success"),
                    48243944661: (66.7, 33.3, 29, "failure"), 48255206604: (86.2, 9.4, 4, "failure")}
        self.assertEqual({k: (r["ready_to_verdict"], r["first_mac_after"], r["queue_minutes"], r["verdict"])
                          for k, r in full.items() if r["mac_minutes"] > 0}, expected)
        # A documentation pull request: its full verdict without a Mac (E30-9), counted, never against the limit.
        self.assertEqual((full[48221894273]["mac_minutes"], full[48221894273]["verdict"]), (0, "success"))
        self.assertEqual(full[48231049692]["pr"], [103])
        self.assertEqual(full[48242698208]["longest"], "Core and app tests hard (macOS)")
        # The same numbers straight from GitHub's answers: the run's creation (Ready) to its verdict job's end, and
        # the plan job's own MAC_QUEUE line.
        for run_id, row in full.items():
            with self.subTest(run=run_id):
                jobs = REAL["answers"][f"actions/runs/{run_id}/jobs?per_page=100&page=1&filter=all"]["jobs"]
                verdict = next(j for j in jobs if j["name"].endswith(kennzahl.FULL_VERDICT))
                self.assertEqual(row["verdict_at"], verdict["completed_at"])
                if row["mac_minutes"]:
                    log = REAL["answers"][f"download:actions/jobs/{row['plan_job']}/logs"]
                    self.assertIn(f"MAC_QUEUE go after {row['queue_minutes']} min", log)

    def test_red_attempts_by_kind(self):
        reds = self.report["reds"]
        self.assertEqual((reds["finished"], reds["red"], reds["cancelled"]), (13, 6, 4))
        self.assertEqual(reds["kinds"], {"test red": 5, "verdict only": 1, "no result": 0, "machinery": 0, "cancelled": 0})
        # The UI night on main: every group green, the verdict refused by the lock after the red of 8.12. (same app and
        # tests): no red job, "verdict only".
        night = next(r for r in reds["reds"] if r["run"] == 48210837545)
        self.assertEqual((night["kind"], night["jobs"], night["branch"]), ("verdict only", [], "main"))
        contrast = next(r for r in reds["reds"] if r["run"] == 48229119738)
        self.assertEqual(contrast["kind"], "test red")
        self.assertTrue(contrast["jobs"][0].startswith("UI one accessibility audit of the main screens"), contrast)

    def test_the_limits_come_first_and_the_slow_runs_are_named(self):
        run_limit, unreal = self.report["limits"]
        self.assertTrue(run_limit["over"])
        self.assertEqual(re.findall(r"run (\d+)", run_limit["text"]), ["48231049692", "48236641464", "48242698208", "48255206604"])
        self.assertIn("run 48231049692 (#103) 100 min", run_limit["text"])
        # Nothing surely unreal (no "no result", no machinery), six reds to judge: possibly over, not over.
        self.assertEqual((unreal["over"], unreal["possibly"]), (False, True))
        self.assertTrue(unreal["text"].startswith("at least 0 of 13 (0 %: no result, machinery), at most 6 (46 %"), unreal["text"])
        md = kennzahl.markdown(self.report)
        self.assertLess(md.index("**Over a limit (Fuchs hears it at once, E30-15):**"), md.index("**Possibly over a limit"))
        self.assertLess(md.index("**Possibly over a limit"), md.index("#### Full UI runs of pull requests"))
        self.assertIn("6 run(s) with Macs; Ready to verdict median 81 min, p75 91, max 100 min; green 2. "
                      "Verdicts without a Mac (documentation): 1.", md)
        self.assertIn("| #103 | 48231049692 | 1 | 12-09T04:46 | 100.5 min | 24.6 min | 0 min | UI other flows, purchase and search "
                      "(44.5 min) | 163.6 | failure |", md)

    def test_main_the_build_and_the_open_pull_requests(self):
        main = {r["workflow"]: r for r in self.report["main"]}
        self.assertEqual(list(main), list(kennzahl.MAIN_WORKFLOWS))
        self.assertEqual((main["ui.yml"]["run"], main["ui.yml"]["conclusion"]), (48210837545, "failure"))
        # The Thread Sanitizer has a night run of its own since A189 (23.12.2026); on 9.12. it had none on main.
        self.assertEqual(main.pop("sanitize.yml"), {"workflow": "sanitize.yml", "run": None})
        self.assertEqual({r["sha"] for r in main.values()}, {"6b364654"})
        # build-65 is an annotated tag: its commit, not the tag object (dafb129b).
        self.assertEqual(self.report["build"], {"tag": "build-65", "sha": "6b364654"})
        pulls = {p["pr"]: p for p in self.report["pulls"]}
        self.assertEqual((pulls[105]["newest_run"], pulls[105]["newest_result"]), (48275211912, "in_progress"))
        # #103's head is a [skip ci] commit (no full verdict on it); its newest UI run is the red full run before it.
        self.assertEqual((pulls[103]["head_verdict"], pulls[103]["newest_run"], pulls[103]["newest_kind"]),
                         (None, 48255206604, "full"))
        self.assertEqual(pulls[103]["title"], "Pull request 103")

    def test_each_answer_is_read_once_with_the_token_only_for_the_api(self):
        keys = [key for _, key in self.github.asked]
        self.assertEqual(sorted(keys), sorted(REAL["answers"]))
        self.assertEqual(self.report["calls"], len(REAL["answers"]))
        self.assertLessEqual(self.report["calls"], kennzahl.MAX_CALLS)
        for request, _ in self.github.asked:
            self.assertEqual(request.get_method(), "GET")
            self.assertEqual(request.unredirected_hdrs.get("Authorization"), "Bearer t")
            self.assertNotIn("Authorization", request.headers)
        self.assertEqual((self.report["stopped"], self.report["capped"]), ("", ""))

    def test_the_log_lines_and_the_notices(self):
        lines = kennzahl.log_lines(self.report)
        self.assertEqual(lines[0], "KENNZAHL_WINDOW since=2026-12-08T10:31:51Z until=2026-12-09T10:31:51Z days=1 calls=36")
        self.assertTrue(lines[1].startswith("KENNZAHL_LIMIT OVER full UI run under 70 min"), lines[1])
        self.assertTrue(lines[2].startswith("KENNZAHL_LIMIT to_judge at most 1 in 10"), lines[2])
        self.assertIn("KENNZAHL_BUILD tag=build-65 sha=6b364654", lines)
        # Each red attempt has its line: the log is what a thread in a container can read (no artifact downloads).
        self.assertEqual(len([line for line in lines if line.startswith("KENNZAHL_RED ")]), 6)
        self.assertIn("KENNZAHL_RED run=48210837545 workflow=ui.yml branch=main event=workflow_dispatch attempt=1 kind=verdict_only jobs=-",
                      lines)
        self.assertIn("KENNZAHL_RED run=48252770437 workflow=ui.yml branch=claude/project-thread-522e4h event=workflow_dispatch "
                      "attempt=1 kind=test_red jobs=Core and app tests hard (macOS); Core tests (Linux)", lines)
        notices = [line for line in lines if line.startswith("::")]
        self.assertEqual(len(notices), 2)
        self.assertEqual(notices[0], "::notice title=Kennzahl (1 day(s))::6 full PR run(s) with Macs, Ready to verdict median 81 min; "
                                     "6 of 13 finished UI runs red (at least 0 without a real fault, at most 6); 2 open PR(s); "
                                     "0 report-only entries")
        self.assertTrue(notices[1].startswith("::warning title=Kennzahl over its limit::full UI run under 70 min"), notices[1])
        # A share over its limit: '%' escaped as the runner reads it (else "46 %:" could be taken for an escape).
        unreal = dict(self.report, limits=kennzahl.limits(self.report["full_runs"], dict(self.report["reds"], unreal_at_least=6)))
        warning = kennzahl.log_lines(unreal)[-1]
        self.assertTrue(warning.startswith("::warning title=Kennzahl over its limit::at most 1 in 10 finished UI runs red"), warning)
        self.assertIn("at least 6 of 13 (46 %25: no result, machinery)", warning)
        self.assertNotRegex(warning, r"%(?!25|0A|0D)")

    def test_main_writes_markdown_and_json_and_never_fails(self):
        with tempfile.TemporaryDirectory() as folder:
            out = os.path.join(folder, "out")
            api = flaky_history.Api("t", "o/r", kennzahl.MAX_CALLS, opener=GitHub(REAL["answers"]))
            printed = io.StringIO()
            with contextlib.redirect_stdout(printed):
                code = kennzahl.main(["--days", "1", "--out", out, "--report-only", report_only_file(folder, [Z113])], api=api, now=NOW)
            self.assertEqual(code, 0)
            with open(os.path.join(out, "kennzahl.json"), encoding="utf-8") as f:
                saved = json.load(f)
            with open(os.path.join(out, "kennzahl.md"), encoding="utf-8") as f:
                md = f.read()
        self.assertEqual(saved["limits"], self.report["limits"])
        self.assertEqual(md, kennzahl.markdown(saved))
        self.assertIn("KENNZAHL_REPORT_ONLY test=AlbumistFlowUITests/test3_TapThroughSweep until=2026-12-10 days_left=2",
                      printed.getvalue())
        self.assertEqual(api.deadline, kennzahl.DEADLINE)


class GreenDayTests(unittest.TestCase):
    """The same answers without the slow runs, then without the red ones: each limit green, no warning."""

    def test_full_runs_under_seventy_minutes(self):
        report, _ = read(without(*SLOW))
        self.assertEqual(kennzahl.mark(report["limits"][0]), "ok")
        self.assertEqual(report["limits"][0]["text"], "all 2 under 70 min")
        md = kennzahl.markdown(report)
        self.assertNotIn("Over a limit", md)
        self.assertIn("- ok: full UI run under 70 min from Ready to its verdict: all 2 under 70 min", md)
        self.assertIn("2 run(s) with Macs; Ready to verdict median 63 min, p75 65, max 67 min; green 0.", md)
        lines = kennzahl.log_lines(report)
        self.assertFalse([line for line in lines if line.startswith("::warning")], lines)
        self.assertTrue(lines[1].startswith("KENNZAHL_LIMIT ok full UI run"), lines[1])

    def test_no_red_run(self):
        report, _ = read(without(48236641464, 48242698208, conclusion="failure"))
        self.assertEqual([kennzahl.mark(limit) for limit in report["limits"]], ["ok", "ok"])
        self.assertEqual((report["reds"]["red"], report["reds"]["finished"]), (0, 5))
        self.assertEqual(report["limits"][1]["text"], "at least 0 of 5 (0 %: no result, machinery), at most 0 (0 %: with 0 test red, "
                                                      "0 verdict only, 0 cancelled to judge)")
        md = kennzahl.markdown(report)
        self.assertNotIn("Over a limit", md)
        self.assertNotIn("Possibly over", md)
        self.assertFalse([line for line in kennzahl.log_lines(report) if line.startswith("::warning")])


class LimitTests(unittest.TestCase):
    """The limits of the project instructions (E30-15) at their edges."""

    def run_row(self, minutes, mac=100.0):
        return {"run": 1, "pr": [7], "branch": "b", "ready_to_verdict": minutes, "mac_minutes": mac}

    def reds(self, finished, sure, to_judge):
        kinds = dict.fromkeys(kennzahl.KINDS, 0)
        kinds.update({"machinery": sure, "test red": to_judge})
        return {"finished": finished, "red": sure + to_judge, "cancelled": 0, "kinds": kinds,
                "unreal_at_least": sure, "unreal_at_most": sure + to_judge, "reds": []}

    def test_seventy_minutes_is_over_and_a_documentation_verdict_never_counts(self):
        self.assertFalse(kennzahl.limits([self.run_row(69.9)], self.reds(1, 0, 0))[0]["over"])
        self.assertTrue(kennzahl.limits([self.run_row(70.0)], self.reds(1, 0, 0))[0]["over"])
        self.assertFalse(kennzahl.limits([self.run_row(95.0, mac=0)], self.reds(1, 0, 0))[0]["over"])
        self.assertEqual(kennzahl.limits([], self.reds(0, 0, 0))[0]["text"], "no full run in the window")

    def test_a_repeated_green_run_cannot_hide_the_warning(self):
        answers = copy.deepcopy(REAL["answers"])
        template = next(r for r in answers[UI_RUNS]["workflow_runs"] if r["conclusion"] == "success")
        for key in answers:
            if "/runs?" in key and "created=" in key:
                answers[key] = {"total_count": 0, "workflow_runs": []}
        runs = []
        for i in range(1, 110):
            result = "failure" if i <= 11 else "success"
            runs.append(dict(template, id=i, run_attempt=1, status="completed", conclusion=result))
            job = dict(id=i, name="UI Mac 1", run_attempt=1, runner_id=0, steps=[], status="completed", conclusion=result)
            answers[f"actions/runs/{i}/jobs?per_page=100&page=1&filter=all"] = {"total_count": 1, "jobs": [job]}
        # A new run at the front moves row 100 to the next page too.
        answers[UI_RUNS] = {"total_count": 109, "workflow_runs": runs[:100]}
        second = UI_RUNS.replace("page=1&", "page=2&")
        answers[second] = {"total_count": 110, "workflow_runs": runs[99:]}
        report, github = read(answers)
        self.assertEqual(kennzahl.mark(report["limits"][1]), "OVER")
        self.assertEqual((report["reds"]["unreal_at_least"], report["reds"]["finished"]), (11, 109))
        self.assertEqual(sum(key.startswith("actions/runs/100/jobs?") for _, key in github.asked), 1)
        self.assertIn("ui.yml", report["capped"])
        self.assertEqual(kennzahl.mark(report["limits"][0]), "to judge")
        self.assertIn("KENNZAHL_INCOMPLETE", "\n".join(kennzahl.log_lines(report)))
        self.assertTrue(any("::warning title=Kennzahl over its limit" in line for line in kennzahl.log_lines(report)))
        answers[second] = {"total_count": 109, "workflow_runs": runs[100:]}
        clean, _ = read(answers)
        self.assertEqual(clean["reds"], report["reds"])
        self.assertEqual(clean["capped"], "")

    def test_one_in_ten_is_allowed_two_are_over(self):
        self.assertEqual(kennzahl.mark(kennzahl.limits([], self.reds(10, 1, 0))[1]), "ok")
        self.assertEqual(kennzahl.mark(kennzahl.limits([], self.reds(10, 2, 0))[1]), "OVER")
        self.assertEqual(kennzahl.mark(kennzahl.limits([], self.reds(10, 1, 1))[1]), "to judge")
        self.assertEqual(kennzahl.limits([], self.reds(0, 0, 0))[1]["text"],
                         "at least 0 of 0 (-: no result, machinery), at most 0 (-: with 0 test red, 0 verdict only, 0 cancelled to judge)")

    def test_a_red_attempt_without_a_result_is_surely_unreal(self):
        # The contrast job of the real run 48229119738, as if every pass had ended without a result (flaky_history).
        run = next(r for r in REAL["answers"][UI_RUNS]["workflow_runs"] if r["id"] == 48229119738)
        jobs = copy.deepcopy(REAL["answers"]["actions/runs/48229119738/jobs?per_page=100&page=1&filter=all"]["jobs"])
        job = next(j for j in jobs if j["name"].startswith("UI one accessibility audit") and j["conclusion"] == "failure")
        step = next(s for s in job["steps"] if s.get("conclusion") == "failure")
        step["name"] = f"{flaky_history.NO_RESULT_STEP} (simulator or XCTest failed in every pass)"
        reds = kennzahl.judge([(run, jobs)])
        self.assertEqual((reds["kinds"]["no result"], reds["unreal_at_least"]), (1, 1))
        self.assertTrue(kennzahl.limits([], reds)[1]["over"])


class StopTests(unittest.TestCase):
    """It stops early, says why and still writes what it has; it never fails its run."""

    def test_the_call_limit(self):
        report, github = read(max_calls=5)
        self.assertEqual(report["stopped"], "call limit (5)")
        self.assertEqual(len(github.asked), 5)
        self.assertIn("Stopped early: call limit (5).", kennzahl.markdown(report))
        self.assertIn("KENNZAHL_STOPPED call limit (5)", kennzahl.log_lines(report))

    def test_few_calls_left_in_the_hour_are_kept_for_the_gates(self):
        report, github = read(left="700")
        self.assertEqual(len(github.asked), 1)
        self.assertTrue(report["stopped"].startswith("only 700 API calls of the hour left"), report["stopped"])

    def test_a_broken_connection_costs_only_its_part(self):
        report, _ = read(broken=("pulls?",))
        self.assertTrue(report["stopped"].startswith("pulls: the API did not answer (RemoteDisconnected"), report["stopped"])
        self.assertEqual(report["pulls"], [])
        self.assertEqual(report["build"]["tag"], "build-65")
        self.assertEqual(len(report["main"]), len(kennzahl.MAIN_WORKFLOWS))
        self.assertEqual(next(r for r in report["full_runs"] if r["run"] == 48243944661)["queue_minutes"], 29)

    def test_a_wrong_report_only_list_is_named(self):
        report, _ = read(entries=[dict(Z113, failure="too short")])
        self.assertTrue(report["stopped"].startswith("report-only list: ValueError"), report["stopped"])
        self.assertEqual(report["build"]["tag"], "build-65")

    def test_without_a_token_it_reads_nothing(self):
        printed = io.StringIO()
        with tempfile.TemporaryDirectory() as folder, contextlib.redirect_stdout(printed), \
                unittest.mock.patch.dict(os.environ, {"GH_TOKEN": "", "GITHUB_REPOSITORY": ""}):
            self.assertEqual(kennzahl.main(["--out", os.path.join(folder, "out")]), 0)
            self.assertFalse(os.path.exists(os.path.join(folder, "out")))
        self.assertEqual(printed.getvalue().strip(), "KENNZAHL_STOPPED no GH_TOKEN or GITHUB_REPOSITORY, nothing read")

    def test_any_crash_ends_in_a_line_not_a_red_run(self):
        printed = io.StringIO()
        with tempfile.TemporaryDirectory() as folder, contextlib.redirect_stdout(printed):
            self.assertEqual(kennzahl.main(["--out", folder], api=object(), now=NOW), 0)
        self.assertTrue(printed.getvalue().startswith("KENNZAHL_STOPPED it failed (AttributeError"), printed.getvalue())


class ReportOnlyTests(unittest.TestCase):
    """The entries of .github/ui-report-only.json with the days they still hold (ui_evidence's rules)."""

    def test_days_left_counting_today(self):
        future = dict(Z113, since="2026-12-12 typed ahead")
        old = dict(Z113, since="2026-11-30 Bau-Strecke")
        released = dict(Z113, testers_ok="Fuchs 9.12.2026: darf in den Build für Tester")
        report, _ = read(answers={}, entries=[Z113, future, old, released])
        rows = [(e["until"], e["days_left"], e["testers_ok"]) for e in report["report_only"]]
        # Holds 4.12. to 10.12.: on 9.12. two days with today; one dated ahead holds nothing yet; one expired.
        self.assertEqual(rows, [("2026-12-10", 2, False), ("2026-12-18", 0, False), ("2026-12-06", 0, False), ("2026-12-10", 2, True)])
        md = kennzahl.markdown(report)
        self.assertIn("| AlbumistFlowUITests/test3_TapThroughSweep | 2026-12-04 | 2026-12-10 | 2 | no |", md)
        self.assertIn("| AlbumistFlowUITests/test3_TapThroughSweep | 2026-12-04 | 2026-12-10 | 2 | yes |", md)

    def test_an_empty_list_says_a_build_for_testers_may_go(self):
        report, _ = read(answers={})
        self.assertIn("None (the list is empty: a build for testers may go).", kennzahl.markdown(report))


class WiringTests(unittest.TestCase):
    """kennzahl.yml: by hand and by the clock only, read-only, no secret, no Mac, never red (Bau-Strecke checklist)."""

    @classmethod
    def setUpClass(cls):
        with open(os.path.join(ROOT, ".github", "workflows", "kennzahl.yml"), encoding="utf-8") as f:
            cls.text = f.read()
        cls.code = "\n".join(line.split(" #", 1)[0].rstrip() for line in cls.text.splitlines() if not line.lstrip().startswith("#"))

    def test_started_by_the_clock_or_by_hand_only(self):
        trigger = self.code.split("\non:\n", 1)[1].split("\npermissions:", 1)[0]
        self.assertEqual(re.findall(r"^  ([a-z_]+):", trigger, re.M), ["workflow_dispatch"])
        self.assertIn("      days:\n", trigger)
        self.assertIn("        default: '1'\n", trigger)
        slots = [s for s in conductor.TIMETABLE if s.workflow == "kennzahl.yml"]
        self.assertEqual([(s.time, s.inputs, s.yields) for s in slots],
                         [("07:00", (("days", "1"),), False), ("07:00", (("days", "7"),), False)])
        # Each weekday once: the week on Thursdays (the weekly KPI, 07:10 UTC), else the last day.
        self.assertEqual(sorted(d for s in slots for d in s.days), list(range(7)))
        self.assertEqual(slots[1].days, (3,))
        thursday = datetime.datetime(2026, 12, 10, 7, 0, tzinfo=datetime.timezone.utc)
        self.assertEqual([(s.inputs, m) for s, m in conductor.occurrences(thursday - datetime.timedelta(minutes=1), thursday)
                          if s.workflow == "kennzahl.yml"], [((("days", "7"),), thursday)])

    def test_read_only_without_a_secret_and_without_a_mac(self):
        self.assertIn("\npermissions:\n  contents: read\n", self.code)
        self.assertNotRegex(self.code, r":\s*write\b")
        self.assertNotRegex(self.code, r"secrets[.\[]|secrets:\s*inherit")
        self.assertIn("    runs-on: ubuntu-24.04\n", self.code)
        self.assertIn("persist-credentials: false", self.code)
        # A second run waits for the first (two at once), none is cancelled.
        self.assertIn("\nconcurrency:\n  group: kennzahl\n  cancel-in-progress: false\n", self.code)

    def test_a_report_never_fails_its_run_and_stops_in_time(self):
        step = self.code.split("      - name: Read the numbers\n", 1)[1].split("\n      - ", 1)[0]
        self.assertIn("        continue-on-error: true\n", step)
        limit = int(re.search(r"        timeout-minutes: (\d+)\n", step).group(1))
        job = int(re.search(r"\n    timeout-minutes: (\d+)\n", self.code).group(1))
        self.assertLess(kennzahl.DEADLINE, limit * 60)
        self.assertLess(limit, job)
        self.assertIn('python3 .github/scripts/kennzahl.py --days "$DAYS" --out build/kennzahl', step)
        self.assertIn("DAYS: ${{ inputs.days || '1' }}", step)
        self.assertIn("GH_TOKEN: ${{ github.token }}", step)
        upload = self.code.split("      - name: Upload kennzahl\n", 1)[1]
        self.assertIn("if: always()", upload)
        self.assertIn("name: kennzahl\n", upload)
        self.assertIn("path: build/kennzahl\n", upload)


if __name__ == "__main__":
    unittest.main()
