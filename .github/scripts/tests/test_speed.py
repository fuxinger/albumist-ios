"""speed.py (A176, 22.12.2026): the app's speed at night against its own average, and its jobs in nightly.yml."""
import contextlib
import io
import json
import os
import re
import sys
import unittest
from datetime import date, timedelta
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import speed  # noqa: E402
import ui_evidence  # noqa: E402
import test_workflows as tw  # noqa: E402
import test_ui_tests  # noqa: E402

ROOT = tw.ROOT
ON = "Xcode 27.2, iOS 27.2, iPhone 18 Pro"
# The analysis of the demo library in the 78 full UI runs from 5. to 22.12.2026, in order (their job logs).
REAL = [88, 163, 162, 131, 114, 141, 146, 136, 162, 169, 142, 107, 126, 172, 157, 127, 153, 174, 177, 137, 174, 149, 146, 153, 144, 147, 166, 169,
        136, 138, 140, 147, 149, 140, 153, 166, 161, 136, 160, 154, 139, 150, 152, 151, 157, 160, 215, 146, 146, 141, 158, 134, 147, 140, 153, 131,
        161, 146, 139, 160, 145, 135, 146, 130, 147, 152, 151, 152, 142, 93, 154, 159, 146, 123, 137, 150, 117, 152]


def log(analysis=150.0, launches=(4.1, 3.9, 11.8, 4.0, 4.2), on=ON):
    """A job log as GitHub gives it: a time before each line."""
    lines = ([f"SPEED_ON {on}"] if on else []) + ["UI_STEP_OK perf start ready"] + [f"UI_PERF launch {s} s" for s in launches]
    lines += ["UI_PERFORMANCE other 9 s"] + ([f"UI_PERF analysis {analysis} s"] if analysis is not None else [])
    return "\n".join(f"2026-12-23T01:2{i % 10}:00.1234567Z {line}" for i, line in enumerate(lines))


def night(analysis=150.0, launch=4.0, on=ON):
    return {"on": on, "analysis": analysis, "launch": launch}


class SpeedTests(unittest.TestCase):
    def test_a_log_gives_one_number_each(self):
        # Five launches: their median, so one stall of the Mac (11.8 s) does not count.
        self.assertEqual(speed.of_log(log()), {"on": ON, "launch": 4.1, "analysis": 150.0})
        self.assertEqual(speed.of_log(log() + "\n" + log()), {"on": ON, "launch": 4.1, "analysis": 150.0})
        self.assertEqual(speed.of_log(None), {"on": None})
        self.assertEqual(speed.of_log("UI_PERF analysis x s\nUI_PERF_RAW launch 3 s"), {"on": None})

    def test_the_real_values_stay_quiet_and_a_slower_analysis_does_not(self):
        nights = [night(analysis=value) for value in REAL]
        for i in range(speed.NEEDED, len(REAL)):
            rows, errors = speed.judged(nights[i], nights[:i][::-1])
            self.assertEqual(errors, [], REAL[i])
        self.assertEqual({r["state"] for r in rows}, {"within its limit"})
        self.assertEqual(rows[1]["nights"], speed.NIGHTS)
        # An analysis that takes twice as long is found on every one of these nights, also on a fast Mac.
        found = sum(bool(speed.judged(night(analysis=2 * REAL[i]), nights[:i][::-1])[1]) for i in range(speed.NEEDED, len(REAL)))
        self.assertGreaterEqual(found, len(REAL) - speed.NEEDED - 3)
        _, errors = speed.judged(night(analysis=241), [night()] * 7)
        self.assertEqual(errors, [f"analysis: 241.0 s, usually 150.0 s (median of 7 nights with {ON}); the limit is 1.6 times that"])
        self.assertEqual(speed.judged(night(analysis=239), [night()] * 7)[1], [])
        self.assertEqual(len(speed.judged(night(launch=8.1), [night()] * 7)[1]), 1)

    def test_few_nights_or_another_xcode_only_report(self):
        for nights in ([], [night()] * 6, [night(on="Xcode 27.3, iOS 27.3, iPhone 18 Pro")] * 14, [night(on=None)] * 14):
            rows, errors = speed.judged(night(analysis=900), nights)
            self.assertEqual(errors, [])
            self.assertTrue(rows[1]["state"].startswith("reported only: "), rows[1])

    def test_a_missing_value_is_red_also_without_nights(self):
        # Launch and scrolling left no value in 78 runs and nobody saw it.
        for nights in ([], [night()] * 14):
            _, errors = speed.judged({"on": ON, "launch": 4.0}, nights)
            self.assertEqual(errors, ["analysis: no value of this run (UI_PERF analysis); no value is no green"])
        self.assertEqual(len(speed.judged({"on": None}, [])[1]), 2)

    def test_values_measured_on_nothing_known_are_red(self):
        # Without the line SPEED_ON no night was ever like this one: "reported only" for ever (second check of package 4, K4).
        rows, errors = speed.judged(night(on=None), [night()] * 14)
        self.assertEqual([r["state"] for r in rows], ["NOT COMPARED"] * 2)
        self.assertEqual(len(errors), 2)

    @staticmethod
    def jobs(number, conclusion="success", verdict="success"):
        """The jobs of a night: the speed job and the one that judged it."""
        return [{"id": number, "name": speed.JOB, "conclusion": conclusion}, {"id": number + 1000, "name": speed.JUDGE, "conclusion": verdict}]

    def judge(self, logs, jobs=None, branch="main", extra_logs=None, page_two=None, ends_meanwhile=None):
        """`logs`: {run id: log of its speed job}; run 100 is this one."""
        self.asked = []
        job_logs = {**logs, **(extra_logs or {})}

        def call(path, **params):
            self.asked.append((path, params))
            if path == "actions/workflows/nightly.yml/runs":
                ids = sorted(logs.keys() - {100}, reverse=True)
                page, size = params.get("page", 1), params["per_page"]
                if page == 2 and page_two is not None:
                    return page_two
                # The night `ends_meanwhile` ends after the first page was read: the pages behind it move by one.
                total = len(ids)
                if page > 1 and ends_meanwhile:
                    ids, total = [ends_meanwhile] + ids, total + 1
                return {"total_count": total, "workflow_runs": [{"id": i} for i in ids[(page - 1) * size:page * size]]}
            number = int(re.search(r"/(?:runs|jobs)/(\d+)/", path).group(1))
            if path.endswith("/jobs"):
                listed = (jobs or {}).get(number, self.jobs(number))
                return {"total_count": len(listed), "jobs": listed}
            if job_logs[number] is None:
                raise ui_evidence.LogGone("404")
            return job_logs[number]
        with mock.patch.dict(os.environ, {"GITHUB_STEP_SUMMARY": os.devnull}), contextlib.redirect_stdout(io.StringIO()) as out:
            status = speed.judge(100, branch, call=call)
        return status, out.getvalue()

    def test_it_reads_the_nights_on_main_and_judges(self):
        logs = {i: log() for i in range(80, 101)}
        status, text = self.judge(logs)
        self.assertEqual(status, 0, text)
        self.assertIn("| analysis | 150.0 s | 150.0 s | 14 | 1.6 times | within its limit |", text)
        listing = next(params for path, params in self.asked if path.endswith("nightly.yml/runs"))
        self.assertEqual((listing["branch"], listing["status"]), ("main", "completed"))
        status, text = self.judge({**logs, 100: log(analysis=300.0)})
        self.assertEqual(status, 1)
        self.assertIn("::error title=Speed of the app::analysis: 300.0 s, usually 150.0 s", text)
        # Nights whose job was cancelled, or whose log is gone, are no nights; this run without values is red. A red job counts.
        gone = {**{i: None for i in range(80, 100)}, 100: log(analysis=300.0)}
        self.assertEqual(self.judge(gone)[0], 0)
        for conclusion, status in (("cancelled", 0), ("failure", 1)):
            others = {i: self.jobs(i, conclusion) for i in range(80, 100)}
            self.assertEqual(self.judge({**logs, 100: log(analysis=300.0)}, jobs=others)[0], status, conclusion)
        # Nor is a night of before the judge.
        for verdict in ("failure", "cancelled"):
            others = {i: self.jobs(i, verdict=verdict) for i in range(80, 100)}
            self.assertIn("| 0 | 1.6 times | reported only: 0 of 7 nights |", self.judge(logs, jobs=others)[1])
        self.assertEqual(self.judge({**logs, 100: log(analysis=300.0)}, jobs={i: self.jobs(i)[:1] for i in range(80, 100)})[0], 0)
        self.assertEqual(self.judge({**logs, 100: log(analysis=None)})[0], 1)
        self.assertEqual(self.judge({**logs, 100: None})[0], 1)

    def test_green_does_not_cover_a_later_red_measurement(self):
        logs = {i: log(150 if i < 95 else 200) for i in range(91, 99)}
        logs.update({99: log(150), 100: log(300)})
        first = [dict(j, run_attempt=1) for j in self.jobs(99, conclusion="failure")]
        second = [dict(j, run_attempt=2) for j in self.jobs(199, verdict="failure")]
        status, text = self.judge(logs, jobs={99: first + second}, extra_logs={199: log(400)})
        self.assertEqual(status, 1, text)
        self.assertIn("| analysis | 300.0 s | 150.0 s | 9 | 1.6 times | TOO SLOW |", text)
        self.assertNotIn("actions/jobs/199/logs", [path for path, _ in self.asked])

    def test_the_verdict_identifies_its_measurement(self):
        logs = {i: log(150) for i in range(93, 101)}
        first = [dict(j, run_attempt=1) for j in self.jobs(99, verdict="failure")]
        second = [dict(j, run_attempt=2) for j in self.jobs(199, verdict="failure")]
        again = dict(second[1], id=1299, run_attempt=3, conclusion="success")
        # The third attempt only repeated the verdict. It must name the job it actually read.
        for marker, expected in (("SPEED_JOB 199", 0), ("SPEED_JOB 999", 1), ("", 0)):
            with self.subTest(marker=marker):
                status, text = self.judge(logs, jobs={99: first + second + [again]},
                                          extra_logs={199: log(150), 1299: "2026-12-23T01:20:00Z " + marker})
                self.assertEqual(status, expected, text)
                self.assertIn("SPEED_JOB 100", text)
                if marker == "SPEED_JOB 199":
                    self.assertIn("| 7 | 1.6 times | within its limit |", text)
                elif not marker:  # A night from before the marker (30.12.2026) is left out and does not turn every later night red.
                    self.assertIn("night 99 not counted", text)
                    self.assertIn("reported only: 6 of 7 nights", text)

    def test_a_slowdown_stays_red_until_somebody_accepts_it(self):
        # Second check of package 4 (22.12.2026, M3): with the red nights in the average, twice the time was green from the
        # eighth night on.
        logs, jobs = {i: log() for i in range(60, 74)}, {}

        def night_of(number, analysis):
            """The verdict of the night `number`, kept for the nights after it."""
            tonight = {**{100: log(analysis=analysis)}, **logs}
            status, _ = self.judge(tonight, jobs=jobs)
            logs[number], jobs[number] = log(analysis=analysis), self.jobs(number, verdict="failure" if status else "success")
            return status
        for number in range(74, 90):
            self.assertEqual(night_of(number, 300.0), 1, number)
        self.assertEqual(night_of(90, 150.0), 0)
        self.assertEqual(night_of(91, 300.0), 1)
        # Accepted: the next seven nights make the new average, after them its limit holds.
        with mock.patch.object(speed, "COUNT_FROM", 91):
            self.assertEqual([night_of(number, 300.0) for number in range(92, 99)], [0] * 7)
            self.assertEqual(night_of(99, 500.0), 1)
        self.assertEqual(speed.COUNT_FROM, 0)

    @staticmethod
    def many(reds):
        """Seven green nights, and after them this many red ones; this run is 1000."""
        return {i: log(150 if i <= 7 else 300) for i in range(1, 8 + reds)}, {i: SpeedTests.jobs(i, verdict="failure") for i in range(8, 8 + reds)}

    def test_the_seventh_green_night_on_page_two_still_counts(self):
        for reds in (93, 94):
            for new in (None, 999):  # another night may end while the list is read
                with self.subTest(reds=reds, new=new):
                    logs, jobs = self.many(reds)
                    logs = {(i if i < 100 else i + 1): text for i, text in logs.items()}  # 100 is this run
                    jobs = {(i if i < 100 else i + 1): entry for i, entry in jobs.items()}
                    # Nights after this run are not read, so they only fill the pages.
                    status, text = self.judge({**logs, 100: log(300)}, jobs, ends_meanwhile=new)
                    self.assertEqual(status, 1, text)
                    self.assertIn("| analysis | 300.0 s | 150.0 s | 7 | 1.6 times | TOO SLOW |", text)
                    pages = [p.get("page", 1) for path, p in self.asked if path.endswith("nightly.yml/runs")]
                    self.assertEqual(pages, [1] if reds == 93 else [1, 2])

    def test_incomplete_pages_never_start_a_new_average(self):
        logs, jobs = self.many(94)
        logs = {(i if i < 100 else i + 1): text for i, text in logs.items()}
        status, text = self.judge({**logs, 100: log(150)}, jobs, page_two={"total_count": 101, "workflow_runs": []})
        self.assertEqual(status, 1, text)
        self.assertIn("incomplete comparison", text)
        with mock.patch.object(ui_evidence, "MAX_CALLS", 59):
            status, text = self.judge({**logs, 100: log(150)}, jobs)
            self.assertEqual(status, 1, text)
            self.assertIn("more than 59 API calls needed", text)

    def test_the_nights_are_read_60_days_back_and_no_further(self):
        # After a new Xcode no older night matches: without a limit every night of the past was read, and from about 145 green
        # ones on that alone was more than MAX_CALLS and turned the night red.
        self.judge({99: log(), 100: log()})
        listing = next(params for path, params in self.asked if path.endswith("nightly.yml/runs"))
        self.assertEqual(listing["created"], f">={date.today() - timedelta(days=60)}")
        logs = {i: log(on="older Xcode") for i in range(40, 100)}
        status, text = self.judge({**logs, 100: log(300)})
        self.assertEqual(status, 0, text)
        self.assertIn("reported only: 0 of 7 nights", text)
        self.assertLess(2 * len(self.asked), ui_evidence.MAX_CALLS)  # room for a second green verdict in every night

    def test_only_matching_machines_fill_the_history(self):
        logs = {i: log(on=ON if i <= 7 else "older Xcode") for i in range(1, 22)}
        status, text = self.judge({**logs, 100: log(300)})
        self.assertEqual(status, 1, text)
        self.assertIn("| analysis | 300.0 s | 150.0 s | 7 | 1.6 times | TOO SLOW |", text)

    def test_the_machine_is_the_pinned_one(self):
        with open(os.path.join(ROOT, ".github", "toolchain.json"), encoding="utf-8") as f:
            pins = json.load(f)
        with contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertEqual(speed.main(["on"]), 0)
        self.assertEqual(speed.of_log(out.getvalue())["on"], speed.machine())
        self.assertIn(pins["xcode"]["version"], speed.machine())
        self.assertIn(pins["simulators"]["pro"]["name"], speed.machine())


class SpeedWiringTests(unittest.TestCase):
    def setUp(self):
        self.nightly = tw.read(os.path.join(ROOT, ".github", "workflows", "nightly.yml"))
        self.swift = tw.read(os.path.join(ROOT, "App", "AlbumistUITests", "PerformanceUITests.swift"))

    def test_what_no_group_runs_runs_every_night_and_the_limit_reads_that_job(self):
        blocks = tw.job_blocks(self.nightly)
        self.assertIn(f"    name: {speed.JOB}\n", blocks["speed"])
        self.assertIn("    needs: speed\n", blocks["speed-limit"])
        self.assertIn(f"    name: {speed.JUDGE}\n", blocks["speed-limit"])
        self.assertNotIn("continue-on-error", blocks["speed-limit"])
        steps = {name: (rule, run) for name, rule, run in tw.job_steps(self.nightly, "speed")}
        self.assertIn("--only PerformanceUITests", steps["Speed tests"][1])
        self.assertIn("python3 .github/scripts/speed.py on", steps["Speed tests"][1])
        self.assertEqual({name: run for name, _, run in tw.job_steps(self.nightly, "speed-limit")}["Compare with the last nights"],
                         'python3 .github/scripts/speed.py judge --run "$GITHUB_RUN_ID"')
        # The slow UI tests after them, also after a red speed test; a red one does not hide the values.
        self.assertGreater(list(steps).index("Slow UI tests"), list(steps).index("Speed tests"))
        slow = steps["Slow UI tests"][1]
        asked = re.findall(r"--only (\S+)", steps["Speed tests"][1] + slow)
        self.assertEqual(sorted(asked), sorted(test_ui_tests.GroupTests.SLOW))  # what a pull request leaves out, runs here
        context = tw.dispatch_context("refs/heads/main")
        for outcome, runs in (("success", True), ("failure", True), ("skipped", False)):
            for rule, known in ((steps["Slow UI tests"][0], {"steps": {"speed": {"outcome": outcome}}}),
                                (tw.job_field(self.nightly, "speed-limit", "if"), {"needs": {"speed": {"result": outcome}}})):
                self.assertTrue(rule.startswith("${{ !cancelled() && "), rule)
                rule = rule[3:-2].replace("cancelled()", "false")
                self.assertEqual(bool(tw.gh_expr(rule, dict(context, **known))), runs, f"{outcome}: {rule}")
        # A pass stopped by its deadline ends before the job does, so its log says where it stood.
        ends = [int(re.search(r"JOB_START \+ (\d+) \* 60", run).group(1)) for run in (steps["Speed tests"][1], slow)]
        self.assertLess(ends[0], ends[1])
        self.assertLessEqual(ends[1] + 5, int(tw.job_field(self.nightly, "speed", "timeout-minutes")))

    def test_each_switch_starts_only_its_own_job(self):
        for job, only_speed, only_tsan, only_core in (("speed", True, False, False), ("core-linux", False, False, False),
                                                      ("macos", False, False, True), ("release-smoke", False, False, False),
                                                      ("tsan", False, True, False)):
            rule = tw.job_field(self.nightly, job, "if").replace("${{", "").replace("}}", "")
            for inputs, runs in (({}, True), ({"only_speed": True}, only_speed), ({"only_tsan": True}, only_tsan),
                                 ({"only_core": True}, only_core)):
                with self.subTest(job=job, inputs=inputs):
                    self.assertEqual(bool(tw.gh_expr(rule, dict(tw.dispatch_context("refs/heads/main"), inputs=inputs))), runs)

    def test_only_core_leaves_the_app_out(self):
        # Run 51698181425 (25.12.2026): the core tests did not build on the Mac, and no way there took one Mac and half an hour only.
        rules = {name: rule for name, rule, _ in tw.job_steps(self.nightly, "macos")}
        for name, app in (("Core tests", False), ("Load tests", False), ("Build (no cache) and test app", True)):
            rule = rules[name][3:-2].replace("cancelled()", "false")
            for only_core in (False, True):
                context = dict(tw.dispatch_context("refs/heads/main"), inputs={"only_core": only_core}, steps={"corebuild": {"outcome": "success"}})
                self.assertEqual(bool(tw.gh_expr(rule, context)), not (app and only_core), f"{name}, only_core {only_core}: {rule}")

    def test_only_core_needs_no_simulator(self):
        steps = {name: (rule, run) for name, rule, run in tw.job_steps(self.nightly, "macos")}
        mac = tw.job_blocks(self.nightly)["macos"]
        pick = mac.split("- name: Select pinned Xcode\n", 1)[1].split("\n      - ", 1)[0]
        app = re.search(r"TEST_APP: \$\{\{ (.*?) \}\}", pick)
        stress = next(name for name in steps if name.startswith("Stress test with "))
        for inputs in ({"only_core": True}, {"only_core": False}, {}):
            with self.subTest(inputs=inputs):
                context = dict(tw.dispatch_context("refs/heads/main"), inputs=inputs, steps={"corebuild": {"outcome": "success"}})
                wants_app = not inputs.get("only_core")
                rule, command = steps["Select pinned Xcode"]
                self.assertFalse(rule)
                flag = "--runtime" if app and tw.gh_expr(app[1], context) else ""
                actual = command.replace("${TEST_APP:+--runtime}", flag).split()
                self.assertEqual(actual, ["python3", ".github/scripts/toolchain.py", "xcode"] + (["--runtime"] if wants_app else []))
                for name in ("Install XcodeGen", "Generate Xcode project", "Pick simulator"):
                    rule = steps[name][0]
                    self.assertEqual(not rule or bool(tw.gh_expr(rule[3:-2], context)), wants_app, name)
                self.assertEqual(steps["Build the core and its tests"], ("", "swift build --build-tests"))
                for name in ("Core tests", stress, "Load tests"):
                    self.assertTrue(tw.gh_expr(steps[name][0][3:-2].replace("cancelled()", "false"), context), name)

    def test_every_limited_value_is_printed_by_a_test(self):
        printed = set(re.findall(r'print\("UI_PERF (\w+) \\\(String\(format: "%\.1f", seconds\)\) s"\)', self.swift))
        self.assertEqual(printed, set(speed.LIMITS))
        # XCTest's own measurements never left a value on these simulators.
        self.assertNotIn("measure(metrics", self.swift)
        self.assertEqual(len(re.findall(r"UITestAppEnd\.launch\(app\) \{ began = Date\(\) \}", self.swift)), 2)


if __name__ == "__main__":
    unittest.main()
