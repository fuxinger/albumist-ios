"""Unit tests for .github/scripts/asc_diagnostics.py and its use in asc_feedback.py.

The answers are shaped like the examples and schemas of Apple's App Store Connect API
specification 4.6.1 (diagnosticSignatures, diagnostic-logs+json, xcode-metrics+json)."""
import contextlib
import hashlib
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
import zipfile
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import asc_feedback  # noqa: E402
import asc_diagnostics  # noqa: E402
import feedback_inbox  # noqa: E402

API = asc_feedback.API
HOSTILE = "::error::evil `x` <b>y</b> ```\n# heading"


class FakeAPI:
    """Answers by URL prefix (longest first is up to the caller's order); records (method, url, headers)."""

    def __init__(self, routes):
        self.routes = routes
        self.calls = []

    def __call__(self, method, url, headers):
        self.calls.append((method, url, headers))
        for prefix, response in self.routes:
            if url.startswith(prefix):
                status, body = response
                return status, {}, body if isinstance(body, bytes) else json.dumps(body).encode()
        raise AssertionError(f"unexpected request {url}")

    def urls(self, part):
        return [url for _, url, _ in self.calls if part in url]

    def accept(self, part):
        return [headers.get("Accept") for _, url, headers in self.calls if part in url]


def client(fake):
    return asc_feedback.Client(lambda: "TOKEN", transport=fake, mask=lambda token: None, sleep=lambda s: None)


def version(id_, number, state, created, build_id=None, store_state=None):
    item = {"type": "appStoreVersions", "id": id_,
            "attributes": {"versionString": number, "appVersionState": state, "createdDate": created}}
    if store_state:
        item["attributes"]["appStoreState"] = store_state
    if build_id:
        item["relationships"] = {"build": {"data": {"type": "builds", "id": build_id}}}
    return item


VERSIONS = {
    "data": [
        version("v1", "1.0", "REPLACED_WITH_NEW_VERSION", "2026-12-01T08:00:00Z", "b100"),
        version("v2", "1.1", "READY_FOR_DISTRIBUTION", "2026-12-20T08:00:00Z", "b110"),
        version("v3", "1.2", "PREPARE_FOR_SUBMISSION", "2027-01-05T08:00:00Z", "b120"),   # no customers yet
        version("v4", "1.0.1", "READY_FOR_DISTRIBUTION", "2026-12-10T08:00:00Z"),        # no build: skipped
    ],
    "included": [{"type": "builds", "id": "b100", "attributes": {"version": "100"}},
                 {"type": "builds", "id": "b110", "attributes": {"version": "110"}},
                 {"type": "builds", "id": "b120", "attributes": {"version": "120"}}],
    "links": {},
}

SIGNATURES = {
    "data": [
        {"type": "diagnosticSignatures", "id": "sig-light",
         "attributes": {"diagnosticType": "DISK_WRITES", "signature": "Albumist  writeCache", "weight": 0.1,
                        "insight": {"direction": "DOWN"}}},
        {"type": "diagnosticSignatures", "id": "sig-heavy",
         "attributes": {"diagnosticType": "HANGS", "signature": "SecretHangSignature " + HOSTILE, "weight": 0.7,
                        "insight": {"direction": "UP"}}},
        {"type": "diagnosticSignatures", "id": "sig-launch",
         "attributes": {"diagnosticType": "LAUNCHES", "signature": "dyld  start", "weight": 0.2}},
    ],
    "links": {},
}

LOGS = {
    "version": "1.0",
    "productData": [{
        "signatureId": "sig-heavy",
        "diagnosticInsights": [],
        "diagnosticLogs": [{
            "callStackTree": [{"callStackPerThread": True, "callStacks": [{"callStackRootFrames": [{
                "binaryName": "Albumist", "symbolName": "AppMain", "sampleCount": 10,
                "subFrames": [{"binaryName": "Albumist", "symbolName": "TripAnalyzer.cluster(_:)",
                               "fileName": "TripAnalyzer.swift", "lineNumber": "88", "isBlameFrame": True,
                               "subFrames": [{"binaryName": "libsystem_kernel.dylib",
                                              "symbolName": "mach_msg2_trap"}]}]}]}]}],
            "diagnosticMetaData": {"bundleId": "app.albumist.ios", "event": "Hang", "osVersion": "iPhone OS 27.1",
                                   "appVersion": "1.1", "buildVersion": "110", "deviceType": "iPhone17,1",
                                   "eventDetail": "2.4 s"},
        }],
    }],
}

METRICS = {
    "version": "1.0",
    "insights": {"regressions": [{"metricCategory": "HANG", "metric": "hangRate", "latestVersion": "1.1",
                                  "summaryString": "Hang rate went up " + HOSTILE}],
                 "trendingUp": []},
    "productData": [{"platform": "IOS", "metricCategories": [{"identifier": "HANG", "metrics": [{
        "identifier": "hangRate", "unit": {"identifier": "s/hr", "displayName": "seconds per hour"},
        "goalKeys": [],
        "datasets": [{"filterCriteria": {"percentile": "percentile.fifty", "device": "all",
                                         "deviceMarketingName": "All iPhones"},
                      "points": [{"version": "1.0", "value": 0.8}, {"version": "1.1", "value": 1.9}]}]}]}]}],
}


def routes(versions=VERSIONS, signatures=(200, SIGNATURES), logs=(200, LOGS), metrics=(200, METRICS)):
    return [
        (f"{API}/v1/apps/123/appStoreVersions", (200, versions)),
        (f"{API}/v1/builds/", signatures),
        (f"{API}/v1/diagnosticSignatures/", logs),
        (f"{API}/v1/apps/123/perfPowerMetrics", metrics),
    ]


class FetchDiagnosticsTests(unittest.TestCase):
    def setUp(self):
        self.out = tempfile.mkdtemp()

    def tearDown(self):
        shutil.rmtree(self.out)

    def test_before_the_launch_there_is_a_note_and_no_error(self):
        fake = FakeAPI(routes(versions={"data": [version("v3", "1.0", "WAITING_FOR_REVIEW",
                                                         "2026-12-01T08:00:00Z", "b1")], "links": {}}))
        result = asc_diagnostics.fetch_diagnostics(client(fake), "123", self.out, details=True)
        self.assertEqual(result["errors"], [])
        self.assertEqual(result["versions"], [])
        self.assertIn("Noch keine Version im App Store", result["note"])
        self.assertEqual(len(fake.calls), 1)                     # only the versions were asked
        self.assertIn("Noch keine Version", asc_diagnostics.render_summary(result))

    def test_only_live_versions_with_a_build_newest_first(self):
        fake = FakeAPI(routes())
        found = asc_diagnostics.live_versions(client(fake), "123")
        self.assertEqual([(v["version"], v["build"]) for v in found], [("1.1", "110"), ("1.0", "100")])
        url = fake.urls("appStoreVersions")[0]
        for part in ("filter[platform]=IOS", "include=build", "appVersionState", "appStoreState"):
            self.assertIn(part, url)

    def test_the_deprecated_store_state_still_counts(self):
        data = {"data": [version("v9", "1.0", "", "2026-12-01T08:00:00Z", "b100", store_state="READY_FOR_SALE")],
                "included": VERSIONS["included"], "links": {}}
        found = asc_diagnostics.live_versions(client(FakeAPI(routes(versions=data))), "123")
        self.assertEqual([v["build"] for v in found], ["100"])

    def test_details_fetch_signatures_logs_and_metrics_with_apples_media_types(self):
        fake = FakeAPI(routes())
        result = asc_diagnostics.fetch_diagnostics(client(fake), "123", self.out, details=True)
        self.assertEqual(result["errors"], [])
        newest = result["versions"][0]
        self.assertEqual(newest["counts"], {"HANGS": 1, "DISK_WRITES": 1, "LAUNCHES": 1})
        self.assertEqual([s["id"] for s in newest["signatures"]], ["sig-heavy", "sig-launch", "sig-light"])
        self.assertEqual(set(fake.accept("/logs")), {asc_diagnostics.LOGS_ACCEPT})
        self.assertEqual(fake.accept("perfPowerMetrics"), [asc_diagnostics.METRICS_ACCEPT])
        self.assertEqual(set(fake.accept("diagnosticSignatures?")), {"application/json"})
        self.assertEqual(len(fake.urls("/logs")), 6)              # 3 signatures x 2 versions
        log = newest["logs"]["sig-heavy"]
        self.assertEqual(log["frames"], ["Albumist  TripAnalyzer.cluster(_:) (TripAnalyzer.swift:88)"])
        self.assertEqual(log["meta"]["event"], "Hang")
        names = sorted(os.listdir(os.path.join(self.out, "diagnostics")))
        self.assertIn("signatures-1.1-110.json", names)
        self.assertIn(asc_diagnostics.log_file_name("sig-heavy"), names)
        self.assertIn("metrics.json", names)
        for name in names:
            self.assertRegex(f"diagnostics/{name}", feedback_inbox.ALLOWED)

    def test_counts_only_writes_nothing_and_asks_for_no_logs_or_metrics(self):
        fake = FakeAPI(routes())
        result = asc_diagnostics.fetch_diagnostics(client(fake), "123", None, details=False)
        self.assertEqual(result["versions"][0]["counts"]["HANGS"], 1)
        self.assertEqual(fake.urls("/logs"), [])
        self.assertEqual(fake.urls("perfPowerMetrics"), [])
        self.assertIsNone(result["metrics"])

    def test_max_logs_limits_the_call_stacks(self):
        fake = FakeAPI(routes())
        asc_diagnostics.fetch_diagnostics(client(fake), "123", self.out, details=True, max_versions=1, max_logs=1)
        self.assertEqual(len(fake.urls("/logs")), 1)
        self.assertIn("sig-heavy", fake.urls("/logs")[0])

    def test_a_403_names_the_role_and_stops(self):
        fake = FakeAPI([(f"{API}/v1/apps/123/appStoreVersions", (403, {"errors": [{"detail": "forbidden"}]}))])
        result = asc_diagnostics.fetch_diagnostics(client(fake), "123", self.out, details=True)
        self.assertEqual(result["errors"], [])
        self.assertEqual(len(result["access_errors"]), 1)
        self.assertIn("role", result["access_errors"][0])
        self.assertIn("Users and Access", result["access_errors"][0])

    def test_a_403_on_the_logs_stops_without_more_calls(self):
        fake = FakeAPI(routes(logs=(403, {"errors": []})))
        result = asc_diagnostics.fetch_diagnostics(client(fake), "123", self.out, details=True)
        self.assertEqual(len(result["access_errors"]), 1)
        self.assertEqual(len(fake.urls("/logs")), 1)
        self.assertEqual(fake.urls("perfPowerMetrics"), [])

    def test_no_metrics_yet_is_a_note_not_an_error(self):
        for answer in ((404, {"errors": []}), (200, {"productData": []})):
            fake = FakeAPI(routes(metrics=answer))
            result = asc_diagnostics.fetch_diagnostics(client(fake), "123", self.out, details=True)
            self.assertEqual(result["errors"], [], answer)
            self.assertIn("noch keine Kennzahlen", result["metrics_note"])

    def test_a_failing_signature_list_is_counted_and_the_next_version_still_comes(self):
        fake = FakeAPI([(f"{API}/v1/builds/b110/", (500, b"down"))] + routes())
        result = asc_diagnostics.fetch_diagnostics(client(fake), "123", self.out, details=True)
        self.assertEqual(len(result["errors"]), 1)
        self.assertEqual(result["versions"][1]["counts"]["HANGS"], 1)

    def test_the_time_budget_ends_the_diagnostics(self):
        ticks = iter(range(0, 10_000, 4))
        fake = FakeAPI(routes())
        result = asc_diagnostics.fetch_diagnostics(client(fake), "123", self.out, details=True, budget=10,
                                                   clock=lambda: next(ticks))
        self.assertEqual(len(result["errors"]), 1)
        self.assertIn("Zeitbudget von 10 s", result["errors"][0])
        self.assertLessEqual(len(fake.calls), 3)

    def test_a_401_has_no_role_hint(self):
        fake = FakeAPI([(f"{API}/v1/apps/123/appStoreVersions", (401, {"errors": []}))])
        result = asc_diagnostics.fetch_diagnostics(client(fake), "123", self.out, details=True)
        self.assertEqual(result["errors"], [])
        self.assertEqual(len(result["access_errors"]), 1)
        self.assertNotIn(asc_diagnostics.ROLE_HINT, result["access_errors"][0])

    def test_no_metrics_yet_is_not_reported_as_no_regression(self):
        result = asc_diagnostics.fetch_diagnostics(client(FakeAPI(routes(metrics=(200, {"productData": []})))),
                                                   "123", self.out, details=True)
        summary = asc_diagnostics.render_summary(result)
        self.assertIn("noch keine Kennzahlen", summary)
        self.assertNotIn("keine Verschlechterung", summary)

    def test_odd_numbers_and_odd_insights_do_not_break_the_report(self):
        self.assertEqual(asc_diagnostics._number(10 ** 400), "?")
        self.assertEqual(asc_diagnostics._number(True), "?")
        self.assertEqual(asc_diagnostics.regressions({"insights": {"regressions": ["x", None]}}), [])
        self.assertEqual(asc_diagnostics.regressions({"insights": ["x"]}), [])

    def test_long_names_still_pass_the_inbox(self):
        data = {"data": [version("v", "9" * 200, "READY_FOR_DISTRIBUTION", "2026-12-01T08:00:00Z", "b")],
                "included": [{"type": "builds", "id": "b", "attributes": {"version": "8" * 200}}], "links": {}}
        signatures = {"data": [{"type": "diagnosticSignatures", "id": "x" * 300 + "/..", "attributes": {
            "diagnosticType": "HANGS", "signature": "s", "weight": 1}}], "links": {}}
        asc_diagnostics.fetch_diagnostics(client(FakeAPI(routes(versions=data, signatures=(200, signatures)))),
                                          "123", self.out, details=True)
        names = os.listdir(os.path.join(self.out, "diagnostics"))
        self.assertEqual(len(names), 3)
        for name in names:
            self.assertRegex(f"diagnostics/{name}", feedback_inbox.ALLOWED)
        self.assertNotEqual(asc_diagnostics.log_file_name("a/b"), asc_diagnostics.log_file_name("a_b"))

    def test_the_summary_shows_counts_only(self):
        result = asc_diagnostics.fetch_diagnostics(client(FakeAPI(routes())), "123", self.out, details=True)
        summary = asc_diagnostics.render_summary(result)
        self.assertIn("| 1\\.1 | 110 | 1 | 1 | 1 | 1 |", summary)
        self.assertIn("1 Verschlechterung", summary)
        self.assertIn("Abstürze liefert diese Schnittstelle nicht", summary)
        for private in ("SecretHangSignature", "TripAnalyzer", "iPhone17", "::error", "Hang rate went up"):
            self.assertNotIn(private, summary)

    def test_the_report_has_everything_escaped(self):
        result = asc_diagnostics.fetch_diagnostics(client(FakeAPI(routes())), "123", self.out, details=True)
        report = asc_diagnostics.render_report(result)
        self.assertIn("SecretHangSignature", report)
        self.assertIn("TripAnalyzer.cluster(_:) (TripAnalyzer.swift:88)", report)
        self.assertIn("nimmt zu", report)
        self.assertIn("All iPhones", report)
        self.assertIn("| p50 | 1\\.0: 0.8 | 1\\.1: 1.9 |", report)
        for line in report.splitlines():
            self.assertFalse(line.startswith("::"), line)
            self.assertNotEqual(line.strip(), "# heading")
        self.assertEqual(report.count("```") % 2, 0)


class FeedbackRunTests(unittest.TestCase):
    """asc_feedback.run with the real fetch and fetch_diagnostics against faked answers."""

    def setUp(self):
        self.base = tempfile.mkdtemp()
        self.summary = os.path.join(self.base, "summary.md")

    def tearDown(self):
        shutil.rmtree(self.base)

    def run_main(self, extra_routes, args=()):
        feedback = {"data": [], "links": {}, "meta": {"paging": {"total": 0}}}
        fake = FakeAPI([(f"{API}/v1/apps?", (200, {"data": [{"type": "apps", "id": "123", "attributes": {
                            "bundleId": "app.albumist.ios", "name": "Albumist"}}]})),
                        (f"{API}/v1/apps/123/betaFeedback", (200, feedback))] + extra_routes)
        env = {"KEY_ID": "k", "ISSUER_ID": "i", "KEY_PATH": "unused.p8", "GITHUB_ACTIONS": "", "GITHUB_OUTPUT": ""}
        with mock.patch.dict(os.environ, env), mock.patch.object(asc_feedback, "urllib_transport", fake), \
                mock.patch.object(asc_feedback, "make_token", return_value="TOKEN"), \
                contextlib.redirect_stdout(io.StringIO()) as log:
            code = asc_feedback.main(["--out", os.path.join(self.base, "feedback"), "--summary", self.summary]
                                     + list(args))
        self.log, self.fake = log.getvalue(), fake
        with open(self.summary, encoding="utf-8") as handle:
            self.summary_text = handle.read()
        return code

    def test_counts_mode_adds_the_diagnostics_counts_to_the_summary(self):
        self.assertEqual(self.run_main(routes()), 0, self.log)
        self.assertIn("## Diagnose der App-Store-Versionen", self.summary_text)
        self.assertIn("| 1\\.1 | 110 | 1 | 1 | 1 | 1 |", self.summary_text)
        self.assertNotIn("SecretHangSignature", self.summary_text + self.log)
        self.assertIn("diagnostic_versions=2 diagnostic_signatures=6 diagnostic_errors=0", self.log)
        self.assertEqual(self.fake.urls("/logs"), [])
        self.assertFalse(os.path.exists(os.path.join(self.base, "feedback")))   # counts writes no folder

    def test_a_403_is_a_warning_and_leaves_the_feedback_alone(self):
        code = self.run_main([(f"{API}/v1/apps/123/appStoreVersions", (403, {"errors": []}))])
        self.assertEqual(code, 0)
        self.assertIn("::warning title=App Store Connect diagnostics::", self.log)
        self.assertNotIn("::error", self.log)
        self.assertIn("role", self.summary_text)
        self.assertIn("# TestFlight-Feedback", self.summary_text)    # the feedback part is still there
        self.assertNotIn("TestFlight feedback and crash logs need", self.summary_text)

    def test_no_diagnostics_skips_them(self):
        self.assertEqual(self.run_main([], ["--no-diagnostics"]), 0, self.log)
        self.assertEqual(self.fake.urls("appStoreVersions"), [])
        self.assertIn("diagnostics=off", self.log)
        self.assertNotIn("Diagnose", self.summary_text)

    def test_full_details_land_beside_report_md(self):
        out = os.path.join(self.base, "content")
        os.makedirs(out)
        result = asc_feedback.run_diagnostics(client(FakeAPI(routes())), "123", out, True)
        self.assertEqual(result["errors"], [])
        with open(os.path.join(out, "diagnostics.md"), encoding="utf-8") as handle:
            self.assertIn("TripAnalyzer.cluster", handle.read())
        self.assertTrue(os.path.isfile(os.path.join(out, "diagnostics", "metrics.json")))

    def test_an_unexpected_failure_becomes_a_diagnostics_error(self):
        with mock.patch.object(asc_diagnostics, "fetch_diagnostics", side_effect=TypeError("odd answer")):
            result = asc_feedback.run_diagnostics(None, "123", self.base, True)
        self.assertEqual(result["errors"], ["Diagnose: TypeError"])          # type only: text may quote Apple

    def test_a_403_beside_a_real_failure_still_gives_exit_1(self):
        # Signatures of 1.1 fail (Apple), the metrics are forbidden (role): the role is a warning,
        # the failure stays an error. Counts mode asks for no metrics, so check the result itself.
        fake = FakeAPI([(f"{API}/v1/builds/b110/", (404, {"errors": []}))]
                       + routes(metrics=(403, {"errors": []})))
        out = os.path.join(self.base, "content")
        os.makedirs(out)
        result = asc_feedback.run_diagnostics(client(fake), "123", out, True)
        self.assertEqual(len(result["access_errors"]), 1)
        self.assertEqual(len(result["errors"]), 1)
        code = self.run_main([(f"{API}/v1/builds/b110/", (404, {"errors": []}))]
                             + routes(versions=VERSIONS, metrics=(403, {"errors": []})))
        self.assertEqual(code, 1)

    def test_the_retries_come_back_after_an_exception(self):
        c = client(FakeAPI(routes()))
        with mock.patch.object(asc_diagnostics, "fetch_diagnostics", side_effect=KeyError("x")):
            asc_feedback.run_diagnostics(c, "123", self.base, True)
        self.assertEqual(c.retries, 4)

    def test_one_odd_log_costs_only_itself(self):
        out = os.path.join(self.base, "content")
        os.makedirs(out)
        result = asc_diagnostics.fetch_diagnostics(client(FakeAPI(routes(logs=(200, {"productData": ["x"]})))),
                                                   "123", out, details=True)
        self.assertEqual(result["errors"], [])
        self.assertEqual(result["versions"][0]["counts"]["HANGS"], 1)
        self.assertIn("nicht lesbar", " ".join(result["versions"][0]["problems"]))

    def test_apple_failing_gives_exit_1(self):
        code = self.run_main([(f"{API}/v1/apps/123/appStoreVersions", (404, {"errors": []}))])   # no retry sleeps
        self.assertEqual(code, 1)
        self.assertIn("::error title=App Store Connect diagnostics::", self.log)

    def test_before_the_launch_the_run_is_green_with_one_line(self):
        code = self.run_main(routes(versions={"data": [], "links": {}}))
        self.assertEqual(code, 0, self.log)
        self.assertIn("Noch keine Version im App Store", self.summary_text)
        self.assertNotIn("::", self.log)

    def test_a_failing_summary_costs_only_the_diagnostics_lines(self):
        with mock.patch.object(asc_diagnostics, "render_summary", side_effect=AttributeError("x")):
            code = self.run_main(routes())
        self.assertEqual(code, 1)
        self.assertIn("# TestFlight-Feedback", self.summary_text)
        self.assertIn("Zusammenfassung nicht erstellt", self.summary_text)

    def test_failing_logs_stop_after_one_retry_and_the_retries_come_back(self):
        sleeps = []
        fake = FakeAPI(routes(logs=(503, b"busy"), metrics=(503, b"busy")))
        c = asc_feedback.Client(lambda: "TOKEN", transport=fake, mask=lambda token: None, sleep=sleeps.append)
        out = os.path.join(self.base, "content")
        os.makedirs(out)
        with contextlib.redirect_stdout(io.StringIO()):
            result = asc_feedback.run_diagnostics(c, "123", out, True, "2026-12-01 06:00 UTC")
        self.assertEqual(len(fake.urls("/logs")), 4)            # first log of each version, 2 attempts each
        self.assertEqual(len(fake.urls("perfPowerMetrics")), 2)
        self.assertLessEqual(sum(sleeps), 20)
        self.assertEqual(c.retries, 4)
        self.assertEqual(len(result["errors"]), 1)               # the metrics; logs are problems
        self.assertIn("Aufrufstapel: 0 von 6", asc_diagnostics.render_summary(result))
        with open(os.path.join(out, "diagnostics.md"), encoding="utf-8") as handle:
            report = handle.read()
        self.assertIn("weitere Aufrufstapel dieser Version übersprungen", report)
        self.assertIn("Abgeholt: 2026", report)

    def test_run_as_a_script_shares_one_access_error(self):
        # When asc_feedback.py runs as a script it is __main__; asc_diagnostics must catch the
        # AccessError that this very module raises, not one of a second copy.
        path = os.path.join(HERE, "..", "asc_feedback.py")
        code = ("import importlib.util, sys\n"
                f"spec = importlib.util.spec_from_file_location('__main__', {path!r})\n"
                "module = importlib.util.module_from_spec(spec)\n"
                "sys.modules['__main__'] = module\n"
                "try:\n    spec.loader.exec_module(module)\nexcept SystemExit:\n    pass\n"
                "print(module.diagnostics_module().AccessError is module.AccessError)\n")
        env = {k: v for k, v in os.environ.items() if k not in ("KEY_ID", "ISSUER_ID", "KEY_PATH")}
        result = subprocess.run([sys.executable, "-I", "-c", code], capture_output=True, text=True, env=env,
                                cwd=self.base, check=False)
        self.assertEqual(result.stdout.strip().splitlines()[-1], "True", result.stderr)


class InboxDiagnosticsTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.keys = tempfile.mkdtemp()
        cls.key = os.path.join(cls.keys, "key.pem")
        cls.cert = os.path.join(cls.keys, "cert.pem")
        subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", cls.key,
                        "-out", cls.cert, "-subj", "/CN=throwaway", "-days", "2"], check=True, capture_output=True)
        der = subprocess.run(["openssl", "x509", "-in", cls.cert, "-outform", "DER"], check=True,
                             capture_output=True).stdout
        cls.der = asc_feedback.read_recipient(cls.cert, pin=hashlib.sha256(der).hexdigest())

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.keys)

    def setUp(self):
        self.base = tempfile.mkdtemp()
        self.out = os.path.join(self.base, "inbox")

    def tearDown(self):
        shutil.rmtree(self.base)

    def sealed(self, files, tag):
        content = os.path.join(self.base, f"content-{tag}")
        files = dict(files, **{"submissions.json": json.dumps({"format": 1, "app": "Albumist", "generated": tag,
                                                               "days": 14, "submissions": []}).encode()})
        for name, data in files.items():
            path = os.path.join(content, *name.split("/"))
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "wb") as handle:
                handle.write(data)
        tar_path = os.path.join(self.base, f"bundle-{tag}.tar")
        asc_feedback.pack(content, tar_path)
        cms = os.path.join(self.base, f"testflight-feedback-{tag}.cms")
        asc_feedback.encrypt(tar_path, self.der, cms, self.base)
        archive = os.path.join(self.base, f"artifact-{tag}.zip")
        with zipfile.ZipFile(archive, "w") as handle:
            handle.write(cms, os.path.basename(cms))
        return archive

    def run_tool(self, *args):
        with contextlib.redirect_stdout(io.StringIO()) as out, contextlib.redirect_stderr(io.StringIO()) as err:
            code = feedback_inbox.main(list(args))
        self.stdout, self.stderr = out.getvalue(), err.getvalue()
        return code

    def test_diagnostics_are_extracted_and_the_newest_is_linked(self):
        first = self.sealed({"diagnostics.md": b"# old", "diagnostics/metrics.json": b"{}"}, "a")
        self.assertEqual(self.run_tool("--key", self.key, "--out", self.out, first), 0, self.stderr)
        second = self.sealed({"diagnostics.md": b"# new " + HOSTILE.encode(), "diagnostics/log-sig.json": b"{}",
                              "diagnostics/sub/deep.json": b"{}", "diagnostics/x.md": b"no"}, "b")
        self.assertEqual(self.run_tool("--key", self.key, "--out", self.out, second), 0, self.stderr)
        self.assertIn("skipped_members=2", self.stdout)            # the nested and the .md one
        runs = os.path.join(self.out, "runs")
        newest = [n for n in os.listdir(runs)
                  if os.path.isfile(os.path.join(runs, n, "diagnostics", "log-sig.json"))]
        self.assertEqual(len(newest), 1)
        with open(os.path.join(self.out, "INBOX.md"), encoding="utf-8") as handle:
            inbox = handle.read()
        self.assertIn(f"`runs/{newest[0]}/diagnostics.md`", inbox)
        self.assertNotIn("::error", inbox)                         # linked, never copied
        self.assertNotIn("::error", self.stdout)

    def test_no_diagnostics_no_line(self):
        artifact = self.sealed({"report.md": b"# r"}, "c")
        self.assertEqual(self.run_tool("--key", self.key, "--out", self.out, artifact), 0, self.stderr)
        with open(os.path.join(self.out, "INBOX.md"), encoding="utf-8") as handle:
            self.assertNotIn("Diagnose", handle.read())


if __name__ == "__main__":
    unittest.main()
