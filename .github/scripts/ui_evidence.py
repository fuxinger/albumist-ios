"""Which UI groups have to run, and whether every group is green for exactly this app and its own
test code (the owner's rule of 17.11.).

  python3 .github/scripts/ui_evidence.py plan --groups auto|all|"device contrast"|"auto flow-full contrast" [--quick]
      For ui.yml: writes the job matrix of the groups that run (`matrix`, `count`) to
      $GITHUB_OUTPUT and a table to the job summary. "auto" runs every group that has no usable
      green result for this app fingerprint and its test fingerprint (ui_groups.py); "all" runs
      every group; names run those groups (also when they have a result); "auto" with names
      runs those of the named groups that "auto" would run (E30-33 (1), P1: the small gate of
      the daily build takes over a green of exactly this state instead of a second sample).
  python3 .github/scripts/ui_evidence.py gate [--quick] [--groups "flow-full contrast"]
      For testflight.yml before the upload (always full) and the "UI verdict" job of ui.yml:
      exits 1 unless every group's evidence holds (below). Writes `text=<one line>` (for the tag
      message) to $GITHUB_OUTPUT. --groups checks only the named groups: the small gate of the
      daily TestFlight build (testflight.yml, gate small; the owner's decision 10 of 18.11.2026).
      The rules per group are the same; the groups left out are named in the summary and the
      text as not checked.
  python3 .github/scripts/ui_evidence.py stress-plan --photos 10000 --minutes 15 [--reuse]
      For ui-stress.yml: the key of the stress pass (job name "[stress-10000-15 app ... tests
      ...]") and whether it runs; with --reuse not when a green pass of that size exists for
      exactly this app and stress test code (the owner's decision of 20.11.2026, 17:20). The
      gate takes --stress 10000-15 (that pass green too) and --stress-only.
  python3 .github/scripts/ui_evidence.py merge-content [--base origin/main]
      For the "UI verdict (full)" job of a full run on a pull request's branch (the full pass
      before the merge, the owner's decision of 20.11.2026, 17:12): exits 0 only when merging
      this commit into --base gives the same app fingerprint and the same full test fingerprint
      of every group as this commit (git merge-tree), so this run's greens stand for exactly
      the content the merge brings to main. Otherwise (main changed the app or test code since
      the branch left it, or the merge has conflicts) it names what differs: merge main into
      the branch and run the full pass again (the groups whose keys did not change are reused).

Quick mode (--quick; runs by hand with quick, and the smoke test of a draft pull request since
26.11.2026, whose result counts for no group but blocks when red: smoke_red): the tests get
ALBUMIST_UI_QUICK=1, and
DeviceConditionUITests.test11_LargeLibrary (about 25 min) skips itself (XCTSkip). Every group
has another test fingerprint in a quick run (ui_groups.py adds the mode for all, also where no
file visibly reads the switch). A quick check may take a full green instead of a quick one; a
full check (the TestFlight gate, the "UI verdict (full)" job that Release needs) never takes a
quick green. A red blocks under both keys of the current test code, in both modes.

Evidence. Every group job of ui.yml carries both fingerprints in its name, for example
"UI device conditions [device app 0123456789ab tests 0123456789ab]" (ui.yml, from the plan).
This script lists EVERY run of ui.yml and testflight.yml of the last HISTORY_DAYS days (GitHub's
run retention; none before FINGERPRINTS_SINCE, when the names came), this repository only,
never a fork, always the current run, with all their attempts, and reads each group job. Not
from commit dates: a red on a commit that was rebased, amended or whose branch was deleted
stays in sight. A time range with more runs than the API lists for one filter is split. Jobs
are read for every run whose tested commit may have this app: the commit has it, or git does
not know the commit (then its reds count, its greens cannot be checked and do not). The tested
commit of a pull request run is the merge commit named in its run-name ("[merge <sha>] ...",
ui.yml). Runs of this app with only older test code of every group are read last, while calls
are left (RESERVED_CALLS stay for logs and annotations): only the "red with older test code"
listing needs them. Each invocation may make MAX_CALLS API calls (GITHUB_TOKEN: 1000 per hour
for the repository); beyond, `plan` runs every group and `gate` fails and says that a re-run
ends the same way (review P5-08 d: it said "re-run this job when the API answers"). That lock-out needs
more than about 200 runs in 90 days whose commit has this app AND the current test code of a
group (or a commit git cannot find), plus the run listing (100 runs per call): change the app
or raise MAX_CALLS then. A cache of parsed results (an artifact) would lift it; not done. A durable record of reds outside
GitHub's run list would need a token that can write from the test runs; not done.
  - green: the job succeeded. It counts as evidence only when the fingerprints in its name are
    those of the commit it tested, recomputed here from git.
  - red: the job did not pass "Run UI tests" after that step had started, and its log shows a
    test result that failed: ui_tests.py's last line "UI_RESULT <group> fail" (a hang past the
    pass deadline is one), or without it a failed test case (echoed live as UI_LIVE, so also
    before a cancel) or a failing UI_VERDICT; or the job was cancelled after its full time
    limit. A log GitHub no longer has is red: it deletes logs (HTTP 404, 410) with the run or
    earlier, and such a red then stays until the app or the test changes; the gate names it
    ("log gone"). So is an empty log (blanks only, A103 B-R1-06, 2.12.2026). A log read that
    fails otherwise (the API did not answer three times) is no verdict, like an unreadable run
    list: `plan` runs every group and `gate` fails with "re-run this job", never a red that no
    test showed (review P5-08 d).
  - no result: the step never started (a simulator that did not boot, a download, the
    toolchain, a run cancelled before it); a test step still running; a cancel or a lost runner while
    the tests ran with nothing failed in the log (ui-supersede.yml cancels the waiting or
    running UI runs of a pull request's older commits when a newer push comes; such a run leaves
    no evidence, and a test that had already failed in it stays red); every pass failed on the simulator or XCTest alone (ui_tests.py exits 75, "UI_RESULT
    <group> infra", and the job fails in "No test result (...)" instead). Listed, never counted.
A group is green for this app when its newest result for (app fingerprint, group, test
fingerprint) is green AND there is no red result for that key at all. Both rules together:
  - a group whose test files, shared helpers or definition changed has a new test fingerprint
    and must have run on that code;
  - any app change gives a new app fingerprint: everything must run;
  - a red result is never made green by running the same app and the same test code again,
    in this run (earlier_attempts.py) or in another run (here): the same key stays red until
    the app or the test changes, i.e. until a fix. The red run stays listed in the summary.
In `plan` a group with such a red runs again when asked (auto runs it too), so its result is
seen, but the gate does not take that green.

The app's own tests on the Mac (ui.yml, job core-macos; A75, 1.12.2026: the same is not tested
twice; until A176, 22.12.2026, with the core tests, which core-linux runs in the same run). Its job carries its key in its name like a group, "[core app ... tests ...]" (the pseudo
group ui_groups.CORE_GROUP; tests: ui_groups.core_fingerprint). `plan --late` (core-macos runs in
this run) writes core=reuse when the choice is auto, a green of that job exists for exactly this
key (recomputed from git, as for a group) and no red at all; otherwise core=run. A red blocks only
the reuse: the job runs again and, as before A75, its own result decides (`gate --core`: the
job of this run when it ran here, its attempts as earlier_attempts.py reads them; a reused green
only while the key still has no red). Green: the job succeeded and each of its test steps
(CORE_TEST_STEPS) passed. Red: it failed in a step that is not machinery (earlier_attempts.py), or
it ran into its time limit (GitHub: "cancelled"). Everything else (a newer push's cancel, no runner
however long the job waited for one, a simulator that did not boot) is no result.

Fails safe: when the API does not answer, `plan` runs every group and `gate` fails (re-run the
gate job then).

Environment: GH_TOKEN, GITHUB_REPOSITORY, GITHUB_RUN_ID, GITHUB_API_URL, GITHUB_OUTPUT,
GITHUB_STEP_SUMMARY.
"""
from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
from datetime import date, datetime, timedelta, timezone

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import earlier_attempts  # noqa: E402
import ui_groups  # noqa: E402

API = os.environ.get("GITHUB_API_URL", "https://api.github.com")
WORKFLOWS = ("ui.yml", "testflight.yml", "ui-stress.yml")
UI_WORKFLOW = ".github/workflows/ui.yml"
HISTORY_DAYS = 90     # GitHub's default run retention: older runs (and their reds) are gone
# No group job carries fingerprints in its name before this (they came with ui_evidence.py).
FINGERPRINTS_SINCE = datetime(2026, 11, 18, tzinfo=timezone.utc)
MAX_LISTED = 1000     # the run list answers at most this many runs for one filter: split the range
# API calls per invocation (plan or gate). GITHUB_TOKEN may make 1000 requests per hour in this
# repository, shared by all jobs; a UI run makes two invocations. Beyond it: `plan` runs every
# group, `gate` fails. Each invocation prints UI_API_CALLS.
MAX_CALLS = 300
# The groups that run beside core-macos at once: with it the account's five Macs. While the UI build has
# a Mac too, only three fit: a run with four or more groups and core-macos starts the groups with
# "after_build" (contrast, the shortest) in ui-late, on the Mac the build frees after 3-4 minutes. Before
# E30-121 (23.12.2026) all four asked at once, GitHub gave contrast a Mac before flow-other, the longest,
# in 4 of 6 full runs, and run 50967457938 ended 13 minutes later for it (flow-other waited 38).
MAC_GROUPS = 4
TEST_STEP = "Run UI tests"
# The steps of a group job (ui.yml: ui, ui-late, ui-replace) that may fail without failing it: continue-on-error, and the
# retry record has its second try (test_ui_evidence.py compares them with ui.yml). Z76 does not count them (other_failed).
MAY_FAIL_STEPS = frozenset({"Upload video of the sorting show", "Upload test output",
                            "Keep the retry record for the run summary", "Upload Kurzbefund (only when red)"})
# The stress pass (ui-stress.yml; the owner's decision of 20.11.2026, 17:20: it runs once before
# the merge and TestFlight takes its green by content). Its job carries the evidence key like a
# group job, as the pseudo group "stress-<photos>-<minutes>": the app fingerprint and a stress
# test fingerprint (stress_fingerprint). Its test step is "Stress run", its time limit 175 min.
STRESS_TEST = "DeviceConditionUITests/test12_StressManyPhotosICloudOnlyOffline"
STRESS_STEP = "Stress run"
STRESS_TIMEOUT_MINUTES = 175
STRESS_GROUP = re.compile(r"^stress-([1-9][0-9]{0,5})-([1-9][0-9]{0,5})$")
# The passes whose keys every commit is checked for: the small one before each upload and the
# weekly full one.
STRESS_PASSES = (("10000", "15"), ("50000", "45"))
# A186 (mac_keep.py): a Mac that tests one group after the other, and its steps.
UI_MAC, MAC_TESTS, MAC_NOT_GREEN = (re.compile(p) for p in (r"(?:^| / )UI Mac \d", r"Run UI tests \(\d\)$", r"Upload results \(\d\)$"))
JOB_NAME = re.compile(r"\[([a-z0-9-]+) app ([0-9a-f]{12}) tests ([0-9a-f]{12})\]$")
# The test steps of ui.yml's job core-macos: its green counts only when each of them passed (a
# step skipped by its condition, e.g. without a simulator, tested nothing). test_workflows.py
# checks the names against ui.yml. "Load test, hard limits" left the job with A100 1e (2.12.2026):
# a green of an older job that ran it still counts (it has every step here), and a red there
# stays red (no machinery step, classify_core).
# "Build the core and its tests (macOS)" and "Core tests (macOS), hard limits" left it with A176 (22.12.2026) the same
# way: the core tests run on Linux in every run (core-linux, hard in the full run), at night and before an upload on the
# Mac. An older job's red in one of these steps is a red too (every failed step that is no machinery is one, whatever
# this list names); its key is the one of then (ui_groups.core_fingerprint), so it is listed as red with older test code.
# RELEASE_BUILD_STEP since Z185 (13.12.2026): main did not build in Release and the day's upload failed; a green of an
# older job without it no longer counts (its app was never built for Release before the merge).
RELEASE_BUILD_STEP = "Build for testing (Release, as in TestFlight)"
CORE_TEST_STEPS = ("Build app and its tests", "App icon compiled", "Build and test app", "Screen images in German",
                   RELEASE_BUILD_STEP)
# timeout-minutes of core-macos in ui.yml (test_workflows.py checks it): a job still running then is a hang. 120 since E30-215
# (29.12.2026: loading a runtime the image lacks), 115 since Z590 (28.12.2026: a green job took 60, the self-test's tests add 10),
# and since then a step of the job says it in its name, also when it was skipped. Before: 65 since Z185 (the Release build after the tests, 7.5-9 min), 50 without that build (core_time_limit).
CORE_TIMEOUT_MINUTES = 120
CORE_LIMIT_STEP = re.compile(r"Time limit of (\d+) minutes")
CORE_TIMEOUT_MINUTES_BEFORE_Z590 = 65
CORE_TIMEOUT_MINUTES_BEFORE_Z185 = 50
# ui.yml's run-name of a pull request run starts with the merge commit it tests.
MERGE = re.compile(r"^\[merge ([0-9a-f]{40})\]")
# timeout-minutes of ui.yml's group jobs (test_workflows.py checks it): a job that did not
# succeed after running this long was stopped by its time limit, which is red (a hang), log or not.
GROUP_TIMEOUT_MINUTES = 150
# The artifacts of ui.yml's job ui-replace carry this after the group's name (Z28; ui_replace.ARTIFACT_SUFFIX).
REPLACEMENT_SUFFIX = "-replacement"
# Of the calls, this many are kept for the logs of reds and the annotations of reused greens:
# runs that only hold older test code of this app are read only while more are left.
RESERVED_CALLS = 60
# A job that did not pass "Run UI tests" is red only when its log shows a test result: the last
# "UI_RESULT <its group> fail" line of ui_tests.py (at the start of a log line, after GitHub's
# timestamp), or without such a line a failed test case or an error line (also echoed live,
# UI_LIVE, before a cancel: a test with continueAfterFailure that had not ended yet), a failing
# verdict of older logs, or the job's time limit (also ran_out_of_time). A
# cancel or a lost runner in the middle of the tests with nothing failed yet: no result (since
# ui-supersede.yml a newer push to a pull request cancels the UI runs of its older commits, also
# running ones; the result of an outdated commit is then simply missing). A log GitHub no longer
# has (HTTP 404, 410) or an empty one (present) counts as red, so such a red stays until the app or the test changes;
# a log the API did not answer for is no verdict (log_reader).
RESULT_LINE = re.compile(r"^(?:\ufeff)?(?:\d{4}-\d\d-\d\dT[\d:.]+Z )?UI_RESULT (\S+) (pass|fail|infra)\s*$", re.M)
RED_IN_LOG = re.compile(r"Test Case '-\[[^\]]+\]' failed|UI_LIVE .*: error: -\[|UI_VERDICT \S+ (?:first|retry|contrast|contrast-retry): fail|the failed pass stays red"
                        r"|has exceeded the maximum execution time")
FAILED_PASS = re.compile(r"UI_VERDICT \S+ (?:first|retry|contrast|contrast-retry): fail|the failed pass stays red")
# These app findings are final even if the Mac disappears before UI_RESULT. GitHub removes the title of an ::error::.
QUALITY_ERROR = re.compile(
    r"^\ufeff?(?:\d{4}-\d\d-\d\dT[\d:.]+Z )?(?:UI_QUALITY_GATE (\S+) red\b"
    r"|UI_HANG_GATE (\S+) mode fail, counts from \d+ ms: [1-9]\d* new\b"
    r"|(?:::error title=UI (\S+) Main Thread Checker::|##\[error\])[1-9]\d* report\(s\) of UI work off the main thread \(UI_MTC lines\)"
    r"|(?:::error::|##\[error\])SwiftUI navigation warning)", re.M)


class ApiError(Exception):
    pass


class CoverageError(ApiError):
    """The runs that may hold results for this app cannot all be read."""


class LogGone(ApiError):
    """GitHub no longer has a job's log (HTTP 404 or 410): asking again does not help."""


def api(path: str, **params):
    """JSON of a REST call; text for a job log (".../logs", which redirects to the file)."""
    repo = os.environ["GITHUB_REPOSITORY"]
    url = f"{API}/repos/{repo}/{path}" + ("?" + urllib.parse.urlencode(params) if params else "")
    request = urllib.request.Request(url, headers={"Accept": "application/vnd.github+json",
                                                   "X-GitHub-Api-Version": "2022-11-28"})
    # Not sent on to the redirect (the log file's signed URL takes no token).
    request.add_unredirected_header("Authorization", f"Bearer {os.environ['GH_TOKEN']}")
    for attempt in range(3):
        try:
            with urllib.request.urlopen(request, timeout=60) as response:
                if path.endswith("/logs"):
                    return response.read().decode("utf-8", errors="replace")
                return json.load(response)
        except (urllib.error.URLError, TimeoutError, ValueError) as error:
            last = error
            if isinstance(error, urllib.error.HTTPError) and error.code in (404, 410):
                if path.endswith("/logs"):
                    raise LogGone(f"GitHub API: {path}: {error}") from error
                break  # gone: no use asking again
            time.sleep(5 * (attempt + 1))
    raise ApiError(f"GitHub API: {path}: {last}")


def counted(call, limit: int | None = None):
    """`call` with a counter (.count) that raises CoverageError beyond `limit` (MAX_CALLS) calls."""
    def wrapped(path, **params):
        wrapped.count += 1
        top = MAX_CALLS if limit is None else limit
        if wrapped.count > top:
            raise CoverageError(f"more than {top} API calls needed")
        return call(path, **params)
    wrapped.count = 0
    return wrapped


# ---------------------------------------------------------------------------------------------
# Results of earlier group jobs


def stress_group(photos: str, minutes: str) -> str:
    return f"stress-{photos}-{minutes}"


def is_stress(group: str) -> bool:
    return bool(STRESS_GROUP.match(group or ""))


def stress_fingerprint(groups, photos: str, minutes: str) -> str:
    """The stress pass's test fingerprint: the full fingerprint of the group that lists its test
    (its test file, the helpers it uses, the harness, which holds ui-stress.yml; the device
    group), or of every group when none lists it by name (fails toward "changed"), and the size
    of the pass."""
    owners = [n for n in groups.names()
              if any(e == STRESS_TEST or STRESS_TEST.startswith(e + "/") for e in groups.group(n).get("only", "").split())]
    base = [f"{n} {groups.fingerprint(n)}" for n in (owners[:1] or groups.names())]
    return ui_groups._digest(["stress pass", STRESS_TEST, *base, f"photos {photos}", f"minutes {minutes}"])


def stress_keys(groups) -> dict[str, str]:
    """{stress group: its test fingerprint} for the passes of STRESS_PASSES."""
    return {stress_group(p, m): stress_fingerprint(groups, p, m) for p, m in STRESS_PASSES}


def classify(job: dict, step: str = TEST_STEP) -> str:
    """green, red or none (see the top of this file); "red" here is confirmed from the log by
    results(). `step`: the test step (the stress pass's is STRESS_STEP)."""
    steps = {s.get("name"): s for s in job.get("steps") or []}
    test = steps.get(step)
    if job.get("status") not in (None, "completed"):
        return "red" if test and test.get("conclusion") in ("failure", "timed_out") else "none"
    if job.get("conclusion") == "success":
        return "green" if test and test.get("conclusion") == "success" else "none"
    if test and step in earlier_attempts.failed_steps(job):
        return "red"  # started and not passed; results() reads the log
    return "none"


def classify_core(job: dict) -> str:
    """green, red or none for a job of core-macos (see the top of this file). No log is read: a
    red there only keeps its green from being reused, and the job's own steps say it. GitHub ends a
    job its time limit stopped as "cancelled" (job 141422545063: "exceeded the maximum execution
    time", its running step "failure"), a newer push's cancel marks the running step "cancelled":
    a job that ran steps into its time limit (core_time_limit) or has a failed step that is no machinery is red
    (Zweitprüfung A75, S1: a hang must never let an older green of its key be reused). A job no
    runner took has no steps and started_at = created_at: its wait is no hang (Runde 2, N2; job
    142037310657 waited 54.7 minutes)."""
    if job.get("status") not in (None, "completed"):
        # Two more steps, up to 55 minutes, run on after a red "Build and test app".
        return "red" if earlier_attempts.red_steps(job) else "none"
    if job.get("conclusion") == "success":
        steps = {s.get("name"): s.get("conclusion") for s in job.get("steps") or []}
        return "green" if all(steps.get(name) == "success" for name in CORE_TEST_STEPS) else "none"
    if job.get("conclusion") in ("failure", "timed_out"):
        failed = earlier_attempts.failed_steps(job)
        return "red" if failed and not all(earlier_attempts.is_machinery(s) for s in failed) else "none"
    if job.get("conclusion") == "cancelled":
        failed = [s.get("name", "?") for s in job.get("steps") or [] if s.get("conclusion") == "failure"]
        if (job.get("steps") and ran_out_of_time(job, core_time_limit(job))) or (
                failed and not all(earlier_attempts.is_machinery(s) for s in failed)):
            return "red"
    return "none"


def red_in_log(log: str | None, group: str) -> bool:
    """Whether a job log shows a test result that is red. The last UI_RESULT line of ui_tests.py
    for this group decides when there is one (so a testmanagerd crash in every pass is no result,
    though a test case "failed" in it); otherwise QUALITY_ERROR or RED_IN_LOG (a failure echoed
    while the pass ran, UI_LIVE, then a cancel; older logs). A log that is gone (None) is red."""
    if log is None:
        return True
    verdicts = [v for g, v in RESULT_LINE.findall(log) if g == group]
    if verdicts:
        return verdicts[-1] == "fail"
    if any(not group or mark.lastindex is None or group in mark.groups() for mark in QUALITY_ERROR.finditer(log)):
        return True
    # A pass ui_tests.py judged machinery ("UI_VERDICT <group> <pass>: retry") runs once more; the
    # failures it echoed are no result. Only its fail verdicts count before the last such line
    # (job 142475965033: cancelled in the repeat after a late launch, "no test found a problem").
    retries = [m.end() for m in re.finditer(rf"^(?:\ufeff)?(?:\d{{4}}-\d\d-\d\dT[\d:.]+Z )?UI_VERDICT "
                                            rf"{re.escape(group)} \S+: retry\b.*$", log, re.M)]
    if retries:
        return bool(FAILED_PASS.search(log[:retries[-1]]) or RED_IN_LOG.search(log[retries[-1]:]))
    return bool(RED_IN_LOG.search(log))


def core_time_limit(job: dict) -> int:
    """The timeout-minutes `job` of core-macos ran with, as its step CORE_LIMIT_STEP says. GitHub lists every step of a job, also
    the ones a failure or a cancel skipped (fixtures a75/core-jobs.json, earlier/), so a job without that step ran under an older
    ui.yml: 65 minutes with RELEASE_BUILD_STEP, 50 before Z185. Stopped there, it hung (a reading at 120 would call it a cancel)."""
    names = [s.get("name") or "" for s in job.get("steps") or []]
    said = next((int(found[1]) for found in map(CORE_LIMIT_STEP.fullmatch, names) if found), None)
    return said or (CORE_TIMEOUT_MINUTES_BEFORE_Z590 if RELEASE_BUILD_STEP in names else CORE_TIMEOUT_MINUTES_BEFORE_Z185)


def ran_out_of_time(job: dict, minutes: int = GROUP_TIMEOUT_MINUTES) -> bool:
    """A job that did not succeed after running `minutes` (its timeout-minutes; a group job's by
    default): GitHub's time limit stopped it (the log says only "The operation was canceled")."""
    try:
        start = datetime.fromisoformat(job["started_at"].replace("Z", "+00:00"))
        end = datetime.fromisoformat(job["completed_at"].replace("Z", "+00:00"))
    except (KeyError, AttributeError, TypeError, ValueError):
        return False
    return job.get("conclusion") != "success" and end - start >= timedelta(minutes=minutes - 1)


# A job that ended a few minutes ago may not have its log yet: GitHub answers 404 (BlobNotFound)
# until the file is up. PR #31, 27.11.: the plan of run 45938312628 read the device job
# 140302168847 two minutes after a newer push had cancelled it, found no log and took it as a
# red ("log gone"), so the whole run was red before a test ran. Such a log is asked for again
# for up to LOG_LATE_TRIES x LOG_LATE_WAIT s; only a log still missing after that counts as gone.
# The tries are shared by all jobs of one call of the script (`late_tries_left`), so the plan
# (10 min) waits at most 3 min however many jobs a push cancelled.
LOG_LATE_MINUTES = 15
LOG_LATE_TRIES = 6
LOG_LATE_WAIT = 30
late_tries_left = [LOG_LATE_TRIES]


def ended_lately(job: dict, now: datetime | None = None, minutes: int = LOG_LATE_MINUTES) -> bool:
    """Whether `job` ended less than `minutes` ago (its log may still be on its way)."""
    try:
        end = datetime.fromisoformat(job["completed_at"].replace("Z", "+00:00"))
    except (KeyError, AttributeError, TypeError, ValueError):
        return False
    return (now or datetime.now(timezone.utc)) - end < timedelta(minutes=minutes)


def present(text: str | None) -> str | None:
    """`text`, or None when it holds nothing but blanks and byte order marks: an empty log shows no test result, so it
    counts as one GitHub no longer has (red, "gone"), also as the output a job kept (A103, reviewer A, B-R1-06,
    2.12.2026; before, it was no result and the red left the history)."""
    return text if text is not None and text.replace("\ufeff", "").strip() else None


def late_log(logs, job: dict):
    """The log of `job`, asked for again while it ended lately and GitHub has none yet (or an empty one)."""
    text = present(logs(job.get("id")))
    while text is None and late_tries_left[0] > 0 and ended_lately(job):
        late_tries_left[0] -= 1
        print(f"UI_EVIDENCE log of job {job.get('id')} not there yet (ended {job.get('completed_at')}), "
              f"asking again in {LOG_LATE_WAIT} s ({late_tries_left[0]} tries left)", flush=True)
        time.sleep(LOG_LATE_WAIT)
        text = present(logs(job.get("id")))
    return text


# Jobs whose log GitHub never stored and that are approved, one by one, to count as "no result"
# instead of red (never as green: the group runs again and must be green). Each entry says why
# and who approved it (coordinator 27.11.: device job 140302168847, cancelled by a newer push).
UNREADABLE_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "ui-evidence-unreadable.json")


# The job of a group whose Mac was lost and has no log says so (A186, mac_keep.py replay): it is as good as its Mac's log.
MAC_LOG_GONE = re.compile(r"MAC_LOG_GONE job (\d+)\s*$", re.M)


def approved_unreadable(path: str = UNREADABLE_FILE) -> set[int]:
    """The job ids of `path` (none when the file is missing)."""
    try:
        with open(path, encoding="utf-8") as file:
            return {int(job_id) for job_id in json.load(file).get("jobs", {})}
    except FileNotFoundError:
        return set()


# Owner's rule of 29.11.2026 (Fuchs, decision card 20:49 UTC): a test that hangs or fails twice
# at the same place without a proven app fault is switched within an hour to "report only,
# counted" by the strand itself, with a line in the findings, and investigated on; after the fix
# the entry goes and the test is hard again. Real app faults always block. An entry names one test,
# its exact failure text (at least REPORT_ONLY_MIN characters) and the two jobs it failed in (both checked, REPORT_ONLY_PROOF).
# Simplified after the second review (round 2 found a false green): every line of the log is
# allowed only when it is one of these, otherwise the job stays red:
#   - a line of a listed test: started, passed, failed, skipped, or its error line whose text is
#     exactly the listed failure, after nothing or one of XCTest's prefixes (REPORT_ONLY_PREFIX);
#   - the summary of failures (a failed suite, "Executed n tests, with m failures");
#   - an A11Y_FAIL line that the entry names exactly (a11y_fail);
#   - any line that ui_tests.py does not count as real (ui_tests.REAL), and is no crash report,
#     no XCTest restart and no hang.
# Every failed test needs at least one listed error line, and no test may start and never end.
# A red that no failed test shows stays red too (A103, reviewer A, Ü1, 2.12.2026: a new finding of the Main Thread
# Checker beside a listed failure counted as reported): a line of ui_tests.py that marks one (QUALITY_ERROR or REPORT_ONLY_RED_MARK:
# a red quality gate, a cut report, a SwiftUI navigation error, a pass stopped at the job's deadline), and the verdict
# line of any pass but a green one or a "retry" that its allowed repeat replaced (REPEAT_OF) whose reasons are not all
# explained (verdict_explained): only the reasons of the lines checked one by one (REPORT_ONLY_REASONS) and the result
# bundle's text of a failure that the log shows on a listed entry's error line. So a verdict without reasons, an
# unreadable result bundle and reasons over several lines stay red. A job without a line UI_RESULT of its group (a
# cancel, a runner lost, ui_tests.py stopped) gives no result after listed failures only, not "reported"; without
# an entry it stays red (results; second review of Ü1: S1, M1-M4, K2; round 2: N4).
# Owner's decision of 1.12.2026 (E30-15, point 13): an entry holds REPORT_ONLY_DAYS calendar days
# counting its date (`since`, which starts with YYYY-MM-DD; none before it); then its test is hard again, unless the
# owner extended it (`extended_until` YYYY-MM-DD, with `extended_by`: his words and their date). An
# expired entry turns no red into a report. A build for testers or the App Store (the big gate of
# TestFlight, `gate --testers`) needs an empty list, or the owner's release of every entry for it
# (`testers_ok`: his words and their date).
REPORT_ONLY_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "ui-report-only.json")
HANG_GATE_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "hang-gate.json")
REPORT_ONLY_MIN = 20
WORDS_MIN = 20
# A date in the owner's words: day and month with their dots and an optional year (2.12., 2.12.2026, 02.12.26),
# or the ISO form (2026-12-02). "2.12" without its last dot is a number, not a date.
GERMAN_DATE = re.compile(r"(?<![\d.])(\d{1,2})\.(\d{1,2})\.(\d{4}|\d{2})?(?!\d)")
ISO_DATE = re.compile(r"(?<!\d)(\d{4})-(\d{2})-(\d{2})(?!\d)")
REPORT_ONLY_FIELDS = ("test", "failure", "finding", "evidence", "jobs", "since")
REPORT_ONLY_DAYS = 7
REPORT_ONLY_DATE = re.compile(r"^(\d{4})-(\d\d)-(\d\d)\b")
REPORT_ONLY_TEST = re.compile(r"^\w+/\w+$")
REPORT_ONLY_PREFIX = re.compile(r"^(?:failed - |Failed to launch <[^<>]*> )?")
REPORT_ONLY_ALWAYS_RED = re.compile(r"\bUI_CRASH_REPORT\b|Restarting after|\bUI_HANG\b(?!_)")
# At the start of a line of ui_tests.py (GitHub's job log shows its "::error ...::" as "##[error]", without the title;
# a workflow's script, which the job log also shows, never starts a line with these). The deadline line (run_pass)
# marks a pass stopped before all its tests ran (second review of Ü1, M1).
REPORT_ONLY_RED_MARK = re.compile(r"^(?:UI_REPORT_CUT\b"
                                  r"|(?:::error title=UI [^:]*::|##\[error\])The \S+ pass did not end before the job's deadline)")
# "UI_VERDICT <group> <pass>: <verdict> (<reasons>)" (ui_tests.py run_phase, contrast_phase), the reasons joined by
# "; ". A line that starts so (VERDICT_START) but does not end its reasons on the same line (a message over several
# lines) is not read (M2). Not verdicts: "UI_VERDICT retry skipped: ...", "UI_VERDICT retry impossible: ...".
VERDICT_START = re.compile(r"^UI_VERDICT \S+ (first|retry|contrast|contrast-retry): (\w+)")
VERDICT_LINE = re.compile(r"^UI_VERDICT \S+ (first|retry|contrast|contrast-retry): (\w+)(?: \((.*)\))?$")
# The repeat of a pass whose verdict was "retry" (ui_tests.run_phase): its verdict replaces that one (M3).
REPEAT_OF = {"first": "retry", "contrast": "contrast-retry"}
# The reasons of a red pass that the lines checked one by one explain (labels of ui_tests.REAL).
REPORT_ONLY_REASONS = frozenset({"an error was recorded", "a test failed", "a test suite failed", "failures counted",
                                 "accessibility finding"})
# ui_tests.bundle_findings keeps this many characters of a failure message ("result bundle: <text>").
REPORT_ONLY_BUNDLE_CUT = 200
REPORT_ONLY_SUMMARY = re.compile(r"^Test Suite '[^']*' failed\b|^\s*Executed \d+ tests?, with [1-9]\d* failures? \(")
GITHUB_STAMP = re.compile(r"^\d{4}-\d\d-\d\dT[\d:.]+Z ")
CASE_LINE = re.compile(r"^Test Case '-\[(\w+)\.(\w+) (\w+)\]' (started|passed|failed|skipped)\b")
ERROR_LINE = re.compile(r"^\S*:\d*:? error: -\[(\w+)\.(\w+) (\w+)\] : (.*)$")
# A103, reviewer A, B-R3-05 2 (2.12.2026): an entry covers only while each job it names (`jobs`) failed in exactly its
# test, as XCTest's line for it in the job's log shows ("Test Case '-[AlbumistUITests.<Class> <test>]' failed", also as
# UI_LIVE). Each log is read once per call of results() (proven); one that is gone, empty or not readable proves nothing:
# the entry covers nothing and its test is hard. Not the text: a new text at the same place is covered once listed (the
# owner's rule of 29.11.); the 7 days and the release for testers bound it.
REPORT_ONLY_PROOF = re.compile(r"Test Case '-\[(\w+)\.(\w+) (\w+)\]' failed\b")


def report_only_date(text) -> date | None:
    """The date a text starts with (YYYY-MM-DD), None when it starts with none or no real date."""
    match = REPORT_ONLY_DATE.match(str(text or "").strip())
    if not match:
        return None
    try:
        return date(*(int(part) for part in match.groups()))
    except ValueError:
        return None


def report_only_entries(path: str | None = None) -> list[dict]:
    """The entries of `path` (none when the file is missing). An entry without every field of
    REPORT_ONLY_FIELDS, with a test that is not Class/test, a failure text shorter than
    REPORT_ONLY_MIN, fewer than two different jobs or a `since` that does not start with its date
    is an error: a vague entry would turn real reds into reports, one without a date would never
    expire. So is an extension without the owner's words or with a date not after `since`, and a
    release for testers (`testers_ok`) without his words."""
    path = path or REPORT_ONLY_FILE
    try:
        with open(path, encoding="utf-8") as file:
            entries = json.load(file).get("entries", [])
    except FileNotFoundError:
        return []
    for entry in entries:
        missing = [f for f in REPORT_ONLY_FIELDS if not str(entry.get(f, "")).strip()]
        jobs = entry.get("jobs")
        a11y = entry.get("a11y_fail", [])
        since = report_only_date(entry.get("since"))
        extended = "extended_until" in entry or "extended_by" in entry
        until = report_only_date(entry.get("extended_until"))
        if (missing or len(str(entry["failure"]).strip()) < REPORT_ONLY_MIN
                or not REPORT_ONLY_TEST.match(str(entry["test"]))
                or not isinstance(jobs, list) or len({j for j in jobs if isinstance(j, int)}) < 2
                or not isinstance(a11y, list) or any(len(str(a).strip()) < REPORT_ONLY_MIN for a in a11y)
                or since is None
                or (extended and (until is None or until <= since
                                  or len(str(entry.get("extended_by", "")).strip()) < REPORT_ONLY_MIN))
                or ("testers_ok" in entry and words_problem(str(entry["testers_ok"])))):
            raise ValueError(f"{path}: entry {entry!r} needs {', '.join(REPORT_ONLY_FIELDS)}, a test "
                             f"Class/test, a failure text of at least {REPORT_ONLY_MIN} characters, two "
                             "different job ids in jobs and a since that starts with its date (YYYY-MM-DD) "
                             "(a11y_fail: a list of exact texts; extended_until: a later date with the owner's "
                             f"words in extended_by; testers_ok: the owner's words with their date; words at "
                             f"least {REPORT_ONLY_MIN} characters)")
    return entries


def is_date(day, month, year: int | None = None) -> bool:
    """Whether day and month (and the year, when given) make a day of the calendar; without a year a leap year
    is taken, so 29.2. is one."""
    try:
        date(year or 2024, int(month), int(day))
    except ValueError:
        return False
    return True


def has_date(text: str) -> bool:
    for day, month, year in GERMAN_DATE.findall(text):
        if is_date(day, month, None if not year else int(year) + (2000 if len(year) == 2 else 0)):
            return True
    return any(is_date(day, month, int(year)) for year, month, day in ISO_DATE.findall(text))


def words_problem(text: str) -> str:
    """Why the owner's words do not hold, "" when they do."""
    if any(unicodedata.category(ch) == "Cc" for ch in text):
        return "a control character (a line break or a tab) is in them"
    if len("".join(text.split())) < WORDS_MIN:
        return f"fewer than {WORDS_MIN} characters without the spaces"
    if not has_date(text):
        return "no date in them (such as 2.12. or 2.12.2026)"
    return ""


def report_only_until(entry: dict) -> date:
    """The last day an entry holds: REPORT_ONLY_DAYS calendar days counting its date (since 1.12.
    holds to 7.12.; on 8.12. the test is hard again), or the owner's later `extended_until`.
    Entries come from report_only_entries (checked there)."""
    last = report_only_date(entry["since"]) + timedelta(days=REPORT_ONLY_DAYS - 1)
    extended = report_only_date(entry.get("extended_until"))
    return max(last, extended) if extended else last


def report_only_split(entries: list[dict], now: datetime | None = None) -> tuple[list[dict], list[dict]]:
    """(entries that hold today, the others): from their date to report_only_until; after it the
    test is hard again (owner's decision of 1.12.2026). An entry dated in the future holds nothing:
    a mistyped year would lift the limit (Zweitprüfung A75, k1)."""
    today = (now or datetime.now(timezone.utc)).date()
    holding = [e for e in entries if report_only_date(e["since"]) <= today <= report_only_until(e)]
    return holding, [e for e in entries if e not in holding]


def report_only_notes(now: datetime | None = None, testers: bool = False) -> tuple[list[str], list[str]]:
    """(warnings, errors) about .github/ui-report-only.json: every expired entry is a warning (its
    test is hard again; remove the entry, or the owner extends it); with `testers` (a build for
    testers or the App Store) every entry without the owner's release (testers_ok) is an error."""
    entries = report_only_entries()
    holding, expired = report_only_split(entries, now)
    today = (now or datetime.now(timezone.utc)).date()
    warnings = [f"{e['test']} ({e['finding']}): since {report_only_date(e['since'])} lies in the future, so the "
                "entry holds nothing and its test is hard. Correct the date in .github/ui-report-only.json"
                if report_only_date(e["since"]) > today else
                f"{e['test']} ({e['finding']}): reported only since {report_only_date(e['since'])}, expired after "
                f"{report_only_until(e)}; its test is hard again. Remove the entry from .github/ui-report-only.json "
                "(or the owner extends it: extended_until, extended_by)" for e in expired]
    errors = [f"{e['test']} ({e['finding']}) is listed in .github/ui-report-only.json without the owner's release "
              "for testers (testers_ok): a build for testers or the App Store needs an empty list or his release "
              "of every entry (owner's decision of 1.12.2026, E30-15)" for e in entries if testers
              and not str(e.get("testers_ok", "")).strip()]
    return warnings, errors


def hang_gate_notes(path: str | None = None) -> list[str]:
    """What the lists `known` of .github/hang-gate.json hold back from a build for testers or the App Store (finding Z395,
    22.12.2026): every hang and every report of the Main Thread Checker accepted there without the owner's release
    (`testers_ok`, his words and their date: words_problem), as for .github/ui-report-only.json (E30-15): the green groups
    the build takes over may owe their green to such an entry. A mode other than "fail" accepts everything, and of a file that
    cannot be read or a list that is none nobody knows what was accepted: both hold it back too. Each text starts with the
    file's name, so that none reads like one of this gate's other errors (requeue_no_runner.py)."""
    path = path or HANG_GATE_FILE
    try:
        with open(path, encoding="utf-8") as file:
            gate = json.load(file)
        lists = {name: gate[name]["known"] for name in ("hangs", "main_thread_checker")}
        if not all(isinstance(known, list) and all(isinstance(e, dict) for e in known) for known in lists.values()):
            raise ValueError("known is not a list of entries")
    except (OSError, ValueError, KeyError, TypeError) as error:
        return [f".github/hang-gate.json could not be read ({type(error).__name__}: {error}): a build for testers or the App "
                "Store needs to know which hangs were accepted"]
    notes = [f".github/hang-gate.json: {name}.mode is {gate[name].get('mode')!r}, so no finding turned a group red; a build for "
             "testers or the App Store needs \"fail\"" for name in lists if gate[name].get("mode") != "fail"]
    return notes + [f".github/hang-gate.json ({name}.known) accepts {str(e.get('why', '')).strip() or 'an entry without a reason'}, "
                    f"without the owner's release for testers (testers_ok: {words_problem(str(e.get('testers_ok') or ''))}): a build "
                    "for testers or the App Store needs an empty list or his release of every entry (Z395, as E30-15)"
                    for name, known in lists.items() for e in known if words_problem(str(e.get("testers_ok") or ""))]


def testers_lists(gate: str) -> int:
    """The step "No accepted red in a build for testers" of testflight.yml's first job: what the big gate's UI gate stops for
    at the very end stands in the commit already, so the run ends before any Mac (second check of Z395, M1 and M2: the Macs'
    results would be worth nothing once the entry is gone, and a run red only for it held back the owner's next daily build,
    daily_build.py). Any gate unknown here is the big one. The UI gate checks the lists again."""
    if gate in ("small", "fast", "owner"):
        print(f"The gate {gate} is a build for the owner alone: the lists of accepted reds and hangs hold nothing back.")
        return 0
    try:
        unreleased = report_only_notes(testers=True)[1]
    except (OSError, ValueError, AttributeError, TypeError) as error:
        unreleased = [f".github/ui-report-only.json could not be read ({type(error).__name__}: {error})"]
    hangs = hang_gate_notes()
    for title, notes in (("UI report only before a build for testers", unreleased),
                         ("UI hangs accepted before a build for testers", hangs)):
        for note in notes:
            print(earlier_attempts.command("error", title, note))
    if unreleased or hangs:
        return 1
    print("No red and no hang is accepted without the owner's release for testers.")
    return 0


def reported_only(log: str, entries: list[dict]) -> list[dict]:
    """The entries that cover every failure of `log`, or [] when anything is not covered (then
    the job stays red): see the comment above REPORT_ONLY_FILE."""
    if not entries:
        return []
    import ui_tests  # the same list of real failures that decides the group's own verdict
    listed = {e["test"] for e in entries}
    used: list[dict] = []
    running: set[str] = set()
    failed: set[str] = set()
    explained: set[str] = set()
    a11y_lines: list[str] = []
    verdicts: list[tuple[str, str, str | None]] = []
    for raw in log.splitlines():
        body = GITHUB_STAMP.sub("", raw)
        line = body.strip()
        live = line.startswith("UI_LIVE ")
        if live:
            line = line[len("UI_LIVE "):].strip()
        if REPORT_ONLY_ALWAYS_RED.search(line) or QUALITY_ERROR.match(line) or REPORT_ONLY_RED_MARK.match(line):
            return []
        if start := VERDICT_START.match(line):
            verdict = VERDICT_LINE.match(line)
            if verdict:  # checked below, once the listed failures are known
                verdicts.append((verdict.group(1), verdict.group(2), verdict.group(3)))
            elif start.group(2) != "pass":
                return []  # its reasons go on over more lines (M2)
        if case := CASE_LINE.match(line):
            module, test, state = case.group(1), f"{case.group(2)}/{case.group(3)}", case.group(4)
            if module != ui_tests.TARGET:
                return []
            if state == "started":
                if test in running:
                    return []  # started again before it ended
                running.add(test)
                continue
            running.discard(test)
            if state == "failed":
                if test not in listed:
                    return []
                failed.add(test)
            continue
        if error := ERROR_LINE.match(line):
            module, test, message = error.group(1), f"{error.group(2)}/{error.group(3)}", error.group(4).rstrip()
            rest = REPORT_ONLY_PREFIX.sub("", message, count=1)
            hit = next((e for e in entries if e["test"] == test and rest == e["failure"].strip()), None)
            if (hit is None and live and module == ui_tests.TARGET and len(body.strip("\r\n")) >= len("UI_LIVE ") + ui_tests.LIVE_CUT
                    and len(rest) >= REPORT_ONLY_MIN and any(e["test"] == test and e["failure"].strip().startswith(rest) for e in entries)):
                continue  # its copy at once, cut after ui_tests.LIVE_CUT characters; the pass's whole line decides (M4)
            if module != ui_tests.TARGET or hit is None:
                return []
            explained.add(test)
            if hit not in used:
                used.append(hit)
            continue
        if REPORT_ONLY_SUMMARY.search(line):
            continue
        if line.startswith("A11Y_FAIL "):
            a11y_lines.append(line[len("A11Y_FAIL "):].strip())
            continue
        if any(pattern.search(line) for pattern, _ in ui_tests.REAL):
            return []
    allowed = {str(a).strip() for e in used for a in e.get("a11y_fail", [])}
    if running or not failed or failed != explained or any(a not in allowed for a in a11y_lines):
        return []
    failures = [e["failure"].strip() for e in used]
    for index, (label, state, reasons) in enumerate(verdicts):
        if state == "pass" or (state == "retry" and any(later == REPEAT_OF.get(label) for later, _, _ in verdicts[index + 1:])):
            continue  # green, or the allowed repeat ran and its verdict decides (docs/TESTFLIGHT.md, "Erlaubte Wiederholungen")
        if not verdict_explained(reasons, failures):
            return []
    return used


def failed_tests(log: str) -> set[str]:
    """The tests (Class/test of the UI test target) whose failure a job log shows (REPORT_ONLY_PROOF)."""
    import ui_tests
    return {f"{cls}/{test}" for module, cls, test in REPORT_ONLY_PROOF.findall(log) if module == ui_tests.TARGET}


def verdict_explained(reasons: str | None, failures: list[str]) -> bool:
    """Whether every reason of a pass's red verdict line (`reasons`, joined by "; " as ui_tests.py prints them) is one
    that the lines reported_only checks one by one explain (REPORT_ONLY_REASONS) or the result bundle's text of one of
    `failures` (the listed failures of the log), after nothing or one of XCTest's prefixes, or its first
    REPORT_ONLY_BUNDLE_CUT characters; blanks at either end do not count (K2). No reasons, any other reason, an
    unreadable bundle or a bundle failure without a message: False (the job stays red)."""
    if not reasons:
        return False
    parts = re.split(r"; (?=result bundle\b)", reasons)
    general = [] if parts[0].startswith("result bundle") else parts.pop(0).split("; ")
    if any(reason not in REPORT_ONLY_REASONS for reason in general):
        return False
    for part in parts:
        if not part.startswith("result bundle: "):
            return False  # "result bundle not readable (...)"
        text = part[len("result bundle: "):]
        core = REPORT_ONLY_PREFIX.sub("", text.strip(), count=1)
        if not core or not any(core == f or (len(text) >= REPORT_ONLY_BUNDLE_CUT and f.startswith(core)) for f in failures):
            return False
    return True


def kept_log(job: dict, group: str, folder: str | None = None, run_id: str | None = None) -> str | None:
    """The output of ui_tests.py that `job` kept as its artifact ui-out-<group>-attempt-<n>
    (ui.yml, step "Upload test output"), downloaded by this run's verdict into `folder`
    (UI_KEPT_LOGS). Only for a job of this run (GITHUB_RUN_ID): GitHub stored no job log for
    accessibility job 141173061519 although the job kept its records (Z13, 29.11.). None when
    there is no such file, or it is empty (present)."""
    folder = os.environ.get("UI_KEPT_LOGS", "") if folder is None else folder
    run_id = os.environ.get("GITHUB_RUN_ID", "") if run_id is None else run_id
    if not folder or not run_id or str(job.get("run_id")) != str(run_id):
        return None
    # The job ui-replace (Z28, ui_replace.py) keeps its output as ui-out-<group>-replacement-attempt-<n>: a group it
    # replaced has no other job that ran in that attempt. Both there: whose is whose cannot be told, none is read
    # (a red stays red).
    attempt = job.get("run_attempt") or 1
    paths = [os.path.join(folder, f"ui-out-{group}{suffix}-attempt-{attempt}", "ui-tests-out.txt")
             for suffix in ("", REPLACEMENT_SUFFIX)]
    found = [path for path in paths if os.path.isfile(path)]
    if len(found) != 1:
        return None
    try:
        with open(found[0], encoding="utf-8", errors="replace") as file:
            return present(file.read())
    except OSError:
        return None


def results(runs_and_jobs, logs=None, now: datetime | None = None) -> list[dict]:
    """One entry per group job: group, app, tests (short), result, and where it ran. `logs`
    (job id -> log text or None) confirms a red; without it a red stays red. A red whose every
    failure an entry of .github/ui-report-only.json covers counts as reported, only while that
    entry still holds on `now`'s day (report_only_split)."""
    found, seen = [], set()
    holding: list[dict] | None = None  # the entries that hold on now's day, read at the first red
    failed_in: dict = {}  # job id -> the tests its log shows failed (none when not readable), read once (proven)

    def proven(entry: dict) -> bool:
        """Whether each job `entry` names failed in exactly its test (REPORT_ONLY_PROOF)."""
        for job_id in entry["jobs"]:
            if type(job_id) is int and job_id not in failed_in:
                try:
                    text = present(logs(job_id))
                except CoverageError:
                    raise
                except ApiError:
                    text = None
                failed_in[job_id] = failed_tests(text) if text else set()
            if entry["test"] not in failed_in.get(job_id, ()):
                print(earlier_attempts.command("warning", "UI report only not proven", f"{entry['test']} ({entry['finding']}): "
                                               f"the log of job {job_id} does not show this test failed, or is not readable; "
                                               "the entry covers nothing, its test is hard (.github/ui-report-only.json)"))
                return False
        return True

    def covering(text: str, job_id) -> list[dict]:
        nonlocal holding
        if holding is None:
            holding = report_only_split(report_only_entries(), now)[0]
        covered = reported_only(text, holding)
        if covered:
            failed_in.setdefault(job_id, failed_tests(text))  # the job's own log, when an entry names it
        while unproven := [e for e in covered if not proven(e)]:  # they cover nothing; may the others cover all?
            holding = [e for e in holding if e not in unproven]
            covered = reported_only(text, holding)
        return covered

    for run, jobs in runs_and_jobs:
        for job in jobs:
            match = JOB_NAME.search(job.get("name", ""))
            # "Re-run failed jobs" carries a finished job over into the next attempt (same name,
            # start and end): counted once.
            key = (run.get("id"), job.get("name"), job.get("started_at"), job.get("completed_at"))
            if not match or job.get("id") in seen or (job.get("completed_at") and key in seen):
                continue
            seen.update({job.get("id"), key})
            stress, core = is_stress(match.group(1)), match.group(1) == ui_groups.CORE_GROUP
            result, log_state = classify_core(job) if core else classify(job, STRESS_STEP if stress else TEST_STEP), ""
            limit = STRESS_TIMEOUT_MINUTES if stress else GROUP_TIMEOUT_MINUTES
            # A failed step already blocks. GitHub serves its log only when the job ends, including uploads.
            if result == "red" and job.get("status") not in (None, "completed"):
                log_state = "test step failed, job still running"
            elif result == "red" and logs is not None and not core and not ran_out_of_time(job, limit):
                text = late_log(logs, job)
                if text is None:
                    text = kept_log(job, match.group(1))
                    log_state = "" if text is None else "kept by the job (GitHub has no log)"
                ids = {job.get("id")}
                if text is not None and (gone := MAC_LOG_GONE.search(text)):
                    text, ids = None, ids | {int(gone.group(1))}
                if text is None and ids & approved_unreadable():
                    result, log_state = "none", "gone, approved as no result"
                elif text is None:
                    log_state = "gone"  # red: whether a test failed cannot be checked any more
                elif not red_in_log(text, "stress" if stress else match.group(1)):
                    result = "none"  # stopped during the tests without a test result (a cancel)
                elif not stress and (covered := covering(text, job.get("id"))):
                    if any(g == match.group(1) for g, _ in RESULT_LINE.findall(text)):
                        result = "reported"
                        log_state = "reported only: " + "; ".join(f"{e['test']} ({e['finding']})" for e in covered)
                    else:
                        # Stopped after listed failures, before its own verdict (a cancel, a runner lost, ui_tests.py
                        # stopped): the tests after them never ran. No result instead of "reported"; without the
                        # entry it is red (second review of Ü1, S1 and N4; red here would hold the key for good).
                        result, log_state = "none", "stopped before its verdict, after listed failures only"
            found.append({
                "group": match.group(1), "app": match.group(2), "tests": match.group(3),
                "result": result, "conclusion": job.get("conclusion"), "log": log_state,
                "completed_at": job.get("completed_at") or "", "job_id": job.get("id"),
                "url": job.get("html_url", ""), "run_id": run.get("id"), "run_number": run.get("run_number"),
                "attempt": job.get("run_attempt", 1), "workflow": run.get("path", "").rsplit("/", 1)[-1],
                "event": run.get("event", ""), "sha": tested_sha(run) or run.get("head_sha", ""),
                "failed_steps": earlier_attempts.failed_steps(job),  # gate --ui-red, Z76
            })
    return found


def log_reader(call):
    """job id -> its log, None when GitHub no longer has it (HTTP 404 or 410; then a red stays
    red). Any other failure (the API did not answer three times) raises ApiError: no verdict,
    like an unreadable run list, instead of a red that no test showed (review P5-08 d)."""
    def read(job_id):
        try:
            text = call(f"actions/jobs/{job_id}/logs")
        except LogGone:
            return None
        return text if isinstance(text, str) else None
    return read


def tested_sha(run: dict) -> str | None:
    """The commit a run tested: for a pull request the merge commit from its run-name (ui.yml),
    None when the name does not carry it (an older run); else head_sha."""
    if run.get("event") == "pull_request":
        match = MERGE.search(run.get("display_title") or "")
        return match.group(1) if match else None
    return run.get("head_sha")


def _stamp(moment: datetime) -> str:
    return moment.strftime("%Y-%m-%dT%H:%M:%SZ")


def listed_count(answer: dict, what: str) -> int:
    """The total_count of a list's first page (AP1-NEU-01, A103 reviewer A, 2.12.2026): a whole number, else the list is
    not readable (ApiError, as when the API does not answer: `plan` runs every group, `gate` fails); before, a missing
    one counted as 0 and the list as complete. complete() checks the pages against it."""
    total = answer.get("total_count")
    if type(total) is not int or total < 0:
        raise ApiError(f"{what}: no total_count ({total!r})")
    return total


def complete(found: dict, total: int, what: str) -> list:
    """The items of `found` (by id, so an item a page repeats counts once) when there are at least `total`, the count of
    the first page. A run or job added while the pages are read moves the later pages: an item comes twice, none is
    left out, and the count grows; neither stops the reading (in `plan` that would run every group, about 187 Mac
    minutes). Fewer means one was missed (deleted while reading): not readable (AP1-NEU-01, A103 reviewer A)."""
    if len(found) < total:
        raise ApiError(f"{what}: {len(found)} of {total} listed")
    return list(found.values())


def list_runs(call, workflow: str, start: datetime, end: datetime, **only) -> list[dict]:
    """Every run of `workflow` created in [start, end]; a range that holds more than the API
    lists for one filter is split in two (C: never a lock-out by volume). `only`: more filters (branch, event)."""
    created = f"{_stamp(start)}..{_stamp(end)}"
    answer = call(f"actions/workflows/{workflow}/runs", per_page=100, page=1, created=created, **only)
    total = listed_count(answer, f"runs of {workflow} created {created}")
    if total > MAX_LISTED:
        if end - start < timedelta(seconds=2):
            raise CoverageError(f"{total} runs of {workflow} created within one second")
        middle = start + (end - start) / 2
        middle = middle.replace(microsecond=0)
        return list_runs(call, workflow, start, middle, **only) + list_runs(call, workflow, middle + timedelta(seconds=1), end, **only)
    found = {r["id"]: r for r in answer.get("workflow_runs", [])}
    page = 1
    while len(found) < total and answer.get("workflow_runs"):
        page += 1
        answer = call(f"actions/workflows/{workflow}/runs", per_page=100, page=page, created=created, **only)
        found.update({r["id"]: r for r in answer.get("workflow_runs", [])})
    return complete(found, total, f"runs of {workflow} created {created}")


def job_list(call, run: dict) -> list[dict]:
    """The jobs of every attempt of a run, each once (complete). Each run is read once per invocation (runs are kept by
    id), and only when its commit may have this app: that is what keeps the calls in budget."""
    what = f"jobs of run {run['id']}"
    answer = call(f"actions/runs/{run['id']}/jobs", filter="all", per_page=100, page=1)
    total, found, page = listed_count(answer, what), {j.get("id"): j for j in answer.get("jobs", [])}, 1
    while len(found) < total and answer.get("jobs"):
        page += 1
        answer = call(f"actions/runs/{run['id']}/jobs", filter="all", per_page=100, page=page)
        found.update({j.get("id"): j for j in answer.get("jobs", [])})
    return complete(found, total, what)


def fetch_history(target_app: str, run_id: int | None, verifier, call=None,
                  now: datetime | None = None, keys: set[str] | None = None,
                  info: dict | None = None, core: bool = False) -> list[tuple[dict, list[dict]]]:
    """[(run, jobs of every attempt)] of ui.yml and testflight.yml of the last HISTORY_DAYS days
    (since FINGERPRINTS_SINCE at most), this repository only, the current run always. A run whose
    tested commit git can tell is skipped when its app fingerprint differs (no call for its
    jobs); a run whose commit is unknown (rebased away, an older pull request run) is read.
    `core`: `keys` holds core-macos's key too, so a run whose commit has it is read first."""
    call = call if hasattr(call, "count") else counted(call or api)
    repo = os.environ["GITHUB_REPOSITORY"]
    now = (now or datetime.now(timezone.utc)).replace(microsecond=0)
    start = max(now - timedelta(days=HISTORY_DAYS), FINGERPRINTS_SINCE)
    runs = {}
    for workflow in WORKFLOWS:
        for run in list_runs(call, workflow, start, now + timedelta(hours=1)):
            if (run.get("head_repository") or {}).get("full_name") == repo:
                runs[run["id"]] = run
    if run_id and run_id not in runs:
        runs[run_id] = call(f"actions/runs/{run_id}")
    # The commits of these runs, fetched together instead of one `git fetch` each (Verifier.prefetch).
    if hasattr(verifier, "prefetch"):
        started = time.monotonic()
        missing = verifier.prefetch(tested_sha(run) for run in runs.values() if run["id"] != run_id)
        if missing:
            print(f"UI_PREFETCH {missing} commit(s) of earlier runs missing here: {getattr(verifier, 'fetches', '?')} git fetch, "
                  f"{len(getattr(verifier, 'gone', ()))} no longer on the remote, {time.monotonic() - started:.1f} s")
    # Must read: the current run, runs whose commit git does not know, and runs whose commit has
    # this app and the test code of one of the groups now (`keys`: their short test fingerprints,
    # full and quick). May read: runs of this app with only older test code (their reds are
    # listed, "red with older test code", and feed the "cleared by a shared change" warning),
    # newest first while calls are left.
    # Before that, in one git call for all, the runs of surely another app (Verifier.may_have, BEFUNDE Z449).
    shas = {tested_sha(run) for run in runs.values()} - {None}
    maybe = verifier.may_have(target_app, shas)
    if len(maybe) < len(shas):
        print(f"UI_SOURCES {len(shas) - len(maybe)} of {len(shas)} commits have other sources than this app: not read")
    must, may = [], []
    for run in sorted(runs.values(), key=lambda r: r.get("created_at", ""), reverse=True):
        sha = tested_sha(run) if run["id"] != run_id else None
        if sha and sha not in maybe:
            continue
        app = verifier.app(sha) if sha else None
        if run["id"] == run_id or app is None:
            must.append(run)
        elif app[:ui_groups.SHORT] != target_app[:ui_groups.SHORT]:
            continue
        elif keys is None or not (own := verifier.test_keys(sha, core=True) if core else verifier.test_keys(sha)) or own & keys:
            # No key at all: its test code could not be read, so its reds may be this content's (as an unknown commit).
            must.append(run)
        else:
            may.append(run)
    history = [(run, job_list(call, run)) for run in must]
    skipped = 0
    for run in may:
        if call.count >= MAX_CALLS - RESERVED_CALLS:
            skipped += 1
            continue
        history.append((run, job_list(call, run)))
    if info is not None:
        info["older_skipped"] = skipped
    return history


class Verifier:
    """Recomputes the fingerprints of commits from git (fetching a missing one once)."""

    PREFETCH_CHUNK = 200
    # After this many commits the remote refused alone, prefetch splits no more batches: when
    # every fetch fails (remote unreachable), halving takes twice the calls of one fetch each
    # (review K1). A batch that fails then is left to `_have`, one fetch each as before.
    PREFETCH_GONE_LIMIT = 8

    def __init__(self, cwd: str = ui_groups.ROOT):
        self.cwd, self.cache, self.apps, self.trees, self.cores = cwd, {}, {}, {}, {}
        # What `prefetch` found in git or fetched, and what the remote no longer has: `_have`
        # asks git about neither again.
        self.present: set[str] = set()
        self.gone: set[str] = set()
        self.fetches = 0

    def _have(self, sha: str) -> bool:
        if not (sha and re.fullmatch(r"[0-9a-f]{40}", sha)):
            return False
        if sha in self.present or sha in self.gone:
            return True
        if subprocess.run(["git", "cat-file", "-e", f"{sha}^{{commit}}"], cwd=self.cwd,
                          env=ui_groups.no_lazy_fetch(), capture_output=True).returncode != 0:
            subprocess.run(["git", "fetch", "--quiet", "--no-tags", "origin", sha], cwd=self.cwd, capture_output=True)
        return True

    def _missing(self, shas: list[str]) -> list[str]:
        """Those of `shas` git does not have (one `git cat-file --batch-check` for all)."""
        out = subprocess.run(["git", "cat-file", "--batch-check"], cwd=self.cwd, capture_output=True, text=True,
                             env=ui_groups.no_lazy_fetch(), input="".join(f"{sha}\n" for sha in shas))
        if out.returncode != 0:
            return list(shas)
        return [line.split()[0] for line in out.stdout.splitlines() if line.endswith(" missing")]

    def prefetch(self, shas) -> int:
        """Fetches every commit of `shas` that git does not have in as few `git fetch` calls as it
        can and returns how many were missing. C, 2.12.2026: the verdict of full UI run 46848285102
        read 433 runs since FINGERPRINTS_SINCE and fetched their merge commits one by one (285
        fetches, 175 s of its 3 min, more with every day). A batch that fails, as when the remote
        no longer has one of them, is split in halves until that commit stands alone. After
        PREFETCH_GONE_LIMIT such commits a batch is tried once more but no longer split; whatever
        is still missing then is left to `_have`, which tries it alone as before."""
        wanted = sorted({s for s in shas if s and re.fullmatch(r"[0-9a-f]{40}", s)} - self.present - self.gone)
        if not wanted:
            return 0
        missing = self._missing(wanted)
        self.present.update(set(wanted) - set(missing))
        refused = 0

        def fetch(chunk: list[str]) -> None:
            nonlocal refused
            self.fetches += 1
            if subprocess.run(["git", "fetch", "--quiet", "--no-tags", "origin", *chunk], cwd=self.cwd,
                              capture_output=True).returncode == 0:
                return
            if len(chunk) == 1:
                self.gone.add(chunk[0])
                refused += 1
                return
            if refused >= self.PREFETCH_GONE_LIMIT:
                return
            fetch(chunk[:len(chunk) // 2])
            fetch(chunk[len(chunk) // 2:])

        for start in range(0, len(missing), self.PREFETCH_CHUNK):
            fetch(missing[start:start + self.PREFETCH_CHUNK])
        fetched = [sha for sha in missing if sha not in self.gone]
        self.present.update(set(fetched) - set(self._missing(fetched) if fetched else []))
        return len(missing)

    def with_these_sources(self, shas, head: str = "HEAD") -> set[str]:
        """Those of `shas` whose folder Sources is the same as in `head`, and those git cannot tell: only they can have its app
        (every file under Sources is the app's, ui_groups.is_app). One `git cat-file --batch-check` for all."""
        shas = [sha for sha in shas if sha and re.fullmatch(r"[0-9a-f]{40}", sha)]
        out = subprocess.run(["git", "cat-file", "--batch-check=%(objectname) %(objecttype)"], cwd=self.cwd, capture_output=True,
                             text=True, env=ui_groups.no_lazy_fetch(), input="".join(f"{sha}:Sources\n" for sha in [head, *shas]))
        lines = out.stdout.splitlines()
        if out.returncode != 0 or len(lines) != len(shas) + 1 or not lines[0].endswith(" tree"):
            return set(shas)
        return {sha for sha, line in zip(shas, lines[1:]) if line == lines[0] or not line.endswith(" tree")}

    def may_have(self, app: str, shas) -> set[str]:
        """Those of `shas` that may have the app fingerprint `app`, without reading each commit: a fingerprint takes 70 ms, and
        the UI runs of five weeks had 636 commits (23.12.2026: 44 s in the plan, the verdict, the gate and the upload, each
        time). Compared with HEAD, so only when `app` is HEAD's own; asked for another app, or without a HEAD to read, all of
        them. What stays in is read one by one as before. A commit left out here never had this app, as long as no file under
        Sources changes its mode alone: git's folder id holds the mode, the fingerprint does not (test_ui_evidence.py keeps every
        file there at 100644)."""
        shas = set(shas)
        head = subprocess.run(["git", "rev-parse", "--verify", "--quiet", "HEAD^{commit}"], cwd=self.cwd, capture_output=True,
                              text=True, env=ui_groups.no_lazy_fetch()).stdout.strip()
        # `with_these_sources` answers for commit ids alone; what is none (never seen) is for `app` to say.
        odd = {sha for sha in shas if not re.fullmatch(r"[0-9a-f]{40}", sha)}
        return self.with_these_sources(shas - odd, head) | odd if head and self.app(head) == app else shas

    def app(self, sha: str) -> str | None:
        """The app fingerprint of a commit, None when git cannot read it."""
        if sha not in self.apps:
            try:
                self.apps[sha] = ui_groups.app_fingerprint(ui_groups.GitTree(sha, self.cwd)) if self._have(sha) else None
            except ValueError:
                self.apps[sha] = None
        return self.apps[sha]

    def _groups(self, sha: str):
        """(app, {group: full fingerprint}, {group: quick fingerprint}) of a commit, or None. The
        full ones hold the stress pass's keys too (stress_keys); one of another size is added when
        an entry asks for it (matches)."""
        if sha not in self.cache:
            value = None
            app = self.app(sha)
            if app:
                try:
                    groups = ui_groups.Groups(ui_groups.GitTree(sha, self.cwd))
                    # The smoke test is a quick run of its own key (ui_groups.Groups.smoke_fingerprint).
                    value = (app, {**groups.fingerprints(), **stress_keys(groups)},
                             {**groups.fingerprints(quick=True), ui_groups.SMOKE_GROUP: groups.smoke_fingerprint()})
                    self.trees[sha] = groups
                except (ValueError, KeyError):
                    value = (app, {}, {})
            self.cache[sha] = value
        return self.cache[sha]

    def core(self, sha: str) -> str | None:
        """The test fingerprint of core-macos at a commit (ui_groups.core_fingerprint), None when git
        cannot read the commit."""
        if sha not in self.cores:
            try:
                self.cores[sha] = ui_groups.core_fingerprint(ui_groups.GitTree(sha, self.cwd)) if self.app(sha) else None
            except ValueError:
                self.cores[sha] = None
        return self.cores[sha]

    def linux_core(self, sha: str) -> str | None:
        """ui_groups.linux_core_fingerprint of a commit, None when git cannot read it."""
        try:
            return ui_groups.linux_core_fingerprint(ui_groups.GitTree(sha, self.cwd)) if self.app(sha) else None
        except ValueError:
            return None

    def matches(self, entry: dict) -> bool:
        if entry["group"] == ui_groups.CORE_GROUP:
            app, core = self.app(entry["sha"]), self.core(entry["sha"])
            return bool(app and core) and app[:ui_groups.SHORT] == entry["app"] and core[:ui_groups.SHORT] == entry["tests"]
        found = self._groups(entry["sha"])
        if not found:
            return False
        app, full, quick = found
        size = STRESS_GROUP.match(entry["group"])
        if size and entry["group"] not in full and sha_groups(self, entry["sha"]):
            full[entry["group"]] = stress_fingerprint(self.trees[entry["sha"]], *size.groups())
        keys = {full.get(entry["group"], "")[:ui_groups.SHORT], quick.get(entry["group"], "")[:ui_groups.SHORT]}
        return app[:ui_groups.SHORT] == entry["app"] and entry["tests"] in keys - {""}

    def test_keys(self, sha: str, core: bool = False) -> set[str]:
        """The short test fingerprints (full and quick) of every group of a commit; with `core`
        also that of core-macos."""
        found = self._groups(sha)
        if not found:
            return set()
        found_keys = {v[:ui_groups.SHORT] for fps in found[1:] for v in fps.values()}
        if core and self.core(sha):
            found_keys.add(self.core(sha)[:ui_groups.SHORT])
        return found_keys

    def changed_since(self, sha: str) -> list[str] | None:
        if not self._have(sha):
            return None
        try:
            return ui_groups.changed_files(sha, "HEAD", self.cwd)
        except ValueError:
            return None


def mac_pending(job: dict) -> bool:
    """The Mac step exits successfully even on a failed test. Until its failure-only upload is skipped,
    the result or video upload can still be hiding a failure. A Mac lost during a test leaves that step "in_progress"
    for good, without a result, in a job that ended "failure" (run 52896811600, 31.12.2026)."""
    steps = {step.get("name") or "": step for step in job.get("steps") or []}
    for name, step in steps.items():
        result = step.get("conclusion")
        if MAC_NOT_GREEN.match(name) and step.get("status") in ("in_progress", "completed") and result != "skipped":
            return True
        if MAC_TESTS.match(name):
            if result in ("failure", "cancelled", "timed_out"):
                return True
            if job.get("status") == "completed" and step.get("status") == "in_progress":
                return True
            upload = steps.get(name.replace("Run UI tests", "Upload results"), {})
            if result == "success" and upload.get("conclusion") != "skipped":
                return True
    return False


def original_jobs(jobs: list[dict]):
    """A completed job copied into a later attempt still belongs to the first one (as in results)."""
    seen = set()
    for job in sorted(jobs, key=lambda j: j.get("run_attempt") or 1):
        if job.get("completed_at"):
            key = (job.get("name"), job.get("started_at"), job["completed_at"])
            if key in seen:
                continue
            seen.add(key)
        yield job


def unsettled(history: list[tuple[dict, list[dict]]], run_id: int | None, wanted: set[str], verifier) -> list[str]:
    """Runs with a possible Mac failure not yet accounted for by the group's own job."""
    found = []
    for run, jobs in history:
        jobs = list(original_jobs(jobs))
        macs = [j for j in jobs if UI_MAC.search(j.get("name", "")) and mac_pending(j)]
        if not macs:
            continue
        groups = [(j, m.groups()) for j in jobs if (m := JOB_NAME.search(j.get("name", ""))) and m.group(1) != ui_groups.CORE_GROUP]
        if (run["id"] == run_id and not groups and all(j.get("status") == "in_progress" for j in macs)
                and not any(j.get("name", "").endswith("UI results of the Macs") for j in jobs)):
            continue  # This run still waits for its own jobs.
        latest = max(j.get("run_attempt") or 1 for j in macs)
        # A failed download ends the job without ever replaying the Mac's result. Only a later replay of that same
        # group in this run can settle it, even for this run's own verdict.
        played, missing = {}, {}
        for job, key in groups:
            if key[2] not in wanted or job.get("status") != "completed":
                continue
            steps = {s.get("name"): s.get("conclusion") for s in job.get("steps") or []}
            attempts = played if steps.get(TEST_STEP) in ("success", "failure") else missing
            attempts[key] = max(attempts.get(key, 0), job.get("run_attempt") or 1)
        unplayed = any(played.get(key, 0) <= attempt for key, attempt in missing.items())
        recent = any((j.get("run_attempt") or 1) >= latest for j, _ in groups)
        if not unplayed and recent and all(job.get("status") == "completed" for job, _ in groups):
            continue
        sha = tested_sha(run)
        own = verifier.test_keys(sha) if sha else set()
        if not own or own & wanted:
            found.append(run.get("html_url") or f"run {run['id']}")
    return found


def sha_groups(verifier, sha: str) -> bool:
    return sha in getattr(verifier, "trees", {})


def decide(group: str, app: str, tests: str, entries: list[dict], verifier, accept=None, block=None) -> dict:
    """The state of one group for (app, tests): {"state": green|red|missing, "evidence", "reds",
    "unverified", "older_reds"}. Greens count under the keys in `accept` (default: tests), reds
    under those and the keys in `block`."""
    short = ui_groups.SHORT
    app, tests = app[:short], tests[:short]
    accept = {k[:short] for k in (accept or [tests])}
    block = accept | {k[:short] for k in (block or [])}
    mine = [e for e in entries if e["group"] == group and e["app"] == app]
    reds = [e for e in mine if e["result"] == "red" and e["tests"] in block]
    greens = [e for e in mine if e["result"] in ("green", "reported") and e["tests"] in accept]
    verified = [e for e in greens if verifier.matches(e)]
    unverified = [e for e in greens if e not in verified]
    older_reds = [e for e in mine if e["result"] == "red" and e["tests"] not in block]
    newest = max(reds + verified, key=lambda e: e["completed_at"], default=None)
    if reds:
        state = "red"
    elif newest:
        state = "green"
    else:
        state = "missing"
    return {"group": group, "state": state, "evidence": newest if state == "green" else None, "reds": reds,
            "unverified": unverified, "older_reds": older_reds, "app": app, "tests": tests}


def decide_mode(group: str, app: str, groups, entries: list[dict], verifier, quick: bool) -> dict:
    """decide() for the run's mode. A red under the group's full or quick key of this tree blocks
    in both modes (the same test code failed, whatever the mode). A full check takes full greens
    only; a quick one a quick or a full green (a full run ran more)."""
    full, fast = groups.fingerprint(group), groups.fingerprint(group, quick=True)
    if quick:
        return decide(group, app, fast, entries, verifier, accept=[fast, full], block=[full])
    return decide(group, app, full, entries, verifier, accept=[full], block=[fast])


def cleared_notes(decisions: list[dict], groups, verifier) -> list[str]:
    """Groups that were red for this app with older test code and are not red now, where none of
    their own test files changed since that red, only files they share with others (a helper, the
    harness, a workflow): worth a look that this really was the fix."""
    notes = []
    for d in decisions:
        if d["state"] == "red" or not d["older_reds"]:
            continue
        red = max(d["older_reds"], key=lambda e: e["completed_at"])
        changed = verifier.changed_since(red["sha"])
        if changed is None:
            continue
        mine = set(groups.files_of(d["group"]))
        touched = [c for c in changed if c in mine]
        if touched and not set(touched) & groups.own_files(d["group"]):
            notes.append(f"{d['group']}: red for this app in run {red['run_id']} ({red['sha'][:7]}); since then only "
                         f"shared files changed ({', '.join(touched[:6])}), none of its own test files")
    return notes


# ---------------------------------------------------------------------------------------------
# Reports


def where(entry: dict) -> str:
    gone = ", log gone" if entry.get("log") == "gone" else ""
    return (f"[run {entry['run_id']} attempt {entry['attempt']}]({entry['url']}) "
            f"({entry['workflow']}, {entry['event']}, {entry['sha'][:7]}{gone})")


def unreadable(error: ApiError, ui_red: str = "") -> str:
    """What the gate or the plan says when the history could not all be read, and what helps."""
    if isinstance(error, CoverageError):
        return (f"earlier results not readable completely ({error}; MAX_CALLS {MAX_CALLS} in "
                ".github/scripts/ui_evidence.py): more runs of this app and test code than one call budget reads, "
                "so a re-run ends the same way; change the app or the test code, or raise MAX_CALLS (docs/TESTFLIGHT.md)")
    return f"earlier results not readable completely ({error}); {again(ui_red)}"


def again(ui_red: str, when: str = " when the API answers") -> str:
    """What helps after the gate could not read something. With a red UI flow (--ui-red) a re-run helps only when
    this run has no red reported only: earlier_attempts.py holds a re-run after one, and only a new run uploads
    (docs/TESTFLIGHT.md; second review of Build 53, round 2, N3)."""
    text = f"re-run this job{when}"
    if ui_red:
        text += "; after a red reported only in this run start a new run instead (earlier_attempts.py holds a re-run)"
    return text


def table(decisions: list[dict], running: set[str] | None = None) -> str:
    rows = ["| Group | App | Tests | State | Evidence | Red for this key | Red with older test code |",
            "|---|---|---|---|---|---|---|"]
    for d in decisions:
        if running is not None and d["group"] in running:
            state = "runs now" + (" (red before for this key: its green will not count)" if d["state"] == "red" else "")
        else:
            state = {"green": "green", "red": "RED", "missing": "no result"}[d["state"]]
            if d["evidence"] and d["evidence"]["result"] == "reported":
                state = f"green, REPORTED ONLY ({d['evidence']['log']}; .github/ui-report-only.json)"
        evidence = where(d["evidence"]) if d["evidence"] else "-"
        if d["unverified"]:
            evidence += f"; {len(d['unverified'])} green job(s) whose name does not match its commit, not counted"
        rows.append(f"| {d['group']} | {d['app']} | {d['tests']} | {state} | {evidence} | "
                    f"{', '.join(where(e) for e in d['reds']) or '-'} | "
                    f"{', '.join(where(e) for e in d['older_reds']) or '-'} |")
    return "\n".join(rows) + "\n"


def append(variable: str, text: str) -> None:
    with open(os.environ.get(variable, os.devnull), "a", encoding="utf-8") as out:
        out.write(text)


def flaky_notes(decisions: list[dict], call=None) -> list[str]:
    """Flaky warnings (ui_tests.py: tests that passed only on a repeat) of reused evidence jobs,
    read from their annotations, so a reused green does not hide them."""
    call = call or api
    notes = []
    for d in decisions:
        e = d["evidence"]
        if not e:
            continue
        try:
            annotations = call(f"check-runs/{e['job_id']}/annotations", per_page=100)
        except ApiError:
            notes.append(f"{d['group']}: annotations of run {e['run_id']} not readable; see its summary")
            continue
        for a in annotations if isinstance(annotations, list) else []:
            title = a.get("title") or ""
            if "flaky" in title.lower() or "FLAKY" in (a.get("message") or ""):
                notes.append(f"{d['group']} (run {e['run_id']}): {title}: {(a.get('message') or '')[:300]}")
    return notes


# ---------------------------------------------------------------------------------------------
# Commands


def keys(groups, stress: tuple[str, str] | None = None, core: str = "") -> set[str]:
    """The short test fingerprints, full and quick, of every group of this tree, and the stress
    pass's (STRESS_PASSES, and `stress` (photos, minutes) when given), and `core` (core-macos's)."""
    found = {fp[:ui_groups.SHORT] for quick in (False, True) for fp in groups.fingerprints(quick).values()}
    found |= {fp[:ui_groups.SHORT] for fp in stress_keys(groups).values()}
    found.add(groups.smoke_fingerprint()[:ui_groups.SHORT])
    if stress:
        found.add(stress_fingerprint(groups, *stress)[:ui_groups.SHORT])
    if core:
        found.add(core[:ui_groups.SHORT])
    return found


def group_keys(groups, names) -> set[str]:
    """The short test fingerprints, full and quick, of these groups alone: whose Mac results a gate has to wait for."""
    return {fp[:ui_groups.SHORT] for quick in (False, True) for name, fp in groups.fingerprints(quick).items() if name in names}


def current(tree=None):
    tree = tree or ui_groups.GitTree("HEAD")
    groups = ui_groups.Groups(tree)
    return tree, groups, ui_groups.app_fingerprint(tree)


def plan(choice: str, call=None, verifier=None, tree=None, quick: bool = False, now: datetime | None = None,
         smoke: bool = False, pr: bool = False, late: bool = False, night: bool = False, base=None) -> int:
    """`pr`: a pull request's run; a group with "pull_requests": false (large-library) is left
    out of it, also with "all" or by name (only TestFlight, the nightly run and runs by hand
    have it); with the small gate (A184, ui_groups.Groups.small) every group but those marked for it.
    `night`: ui.yml's nightly run; its groups are Groups.night_names whatever `choice` says, with the small
    gate only those without a green (auto). Where core-macos belongs to another run (Groups.core_here) the
    plan writes core=off and that job does not start. `late`: core-macos runs in this run (ui.yml); when as many groups run as fit beside
    it (MAC_GROUPS) or more, the groups with "after_build" go to `late_matrix` (job ui-late, after
    the UI build, on the Mac it frees) instead of `matrix`, so the run never asks for more Macs
    than the account has (27.11.; E30-121: after the build, no longer after core-macos). With `late` the plan also writes core-macos's
    key (core_app, core_tests: its job name) and core=reuse when that job's green for exactly
    this key can stand for it (choice auto, no red for the key; A75), else core=run.
    keep=true: the run builds and tests on the same Macs (Groups.keeps, A186).
    build_only=true: a pull request with the small gate in which no group runs, but which changes the UI tests against
    `base` (default: the merge commit's first parent), builds them all the same (needs_build).
    app_tests=true: that build compiles the app's own unit tests too (needs_app_tests, BEFUNDE Z507)."""
    tree, groups, app = current(tree)
    if smoke:
        return plan_smoke(groups, app)
    core_off = late and not groups.core_here(pr, night)
    late = late and not core_off
    if night:
        choice = " ".join((["auto"] if groups.small else []) + groups.night_names())
    core_tests = ui_groups.core_fingerprint(tree) if late else ""
    core = None
    names = groups.names()
    not_here = [n for n in names if pr and not groups.on_pull_requests(n)]
    fps = groups.fingerprints(quick)
    words = choice.split()
    unknown = [w for w in words if w not in names + ["auto", "all"]]
    # "auto" may come first, followed by names (E30-33 (1), P1, Fuchs 2.12.2026: of the small gate's groups only those
    # without a usable green for exactly this app and test code); "all" only alone.
    if unknown or words.count("auto") + words.count("all") > 1 or "auto" in words[1:] or ("all" in words and len(words) > 1):
        print(f"::error title=UI groups::unknown choice {choice!r}; use auto, all, some of: {' '.join(names)}, "
              "or auto followed by some of them")
        return 1
    only = words[1:] if words[:1] == ["auto"] else []
    decisions, note = None, ""
    mode = "quick" if quick else "full"
    if words[:1] in ([], ["auto"]):
        verifier = verifier or Verifier()
        call = counted(call or api)
        try:
            info = {}
            history = fetch_history(app, None, verifier, call=call, now=now, keys=keys(groups, core=core_tests),
                                    info=info, core=bool(core_tests))
            entries = results(history, logs=log_reader(call), now=now)
            if info.get("older_skipped"):
                print(f"UI_PLAN {info['older_skipped']} run(s) with only older test code of this app not read "
                      "(call budget); their reds are not listed")
            if core_tests:
                core = decide(ui_groups.CORE_GROUP, app, core_tests, entries, verifier)
                core["night"] = night
            decisions = [decide_mode(n, app, groups, entries, verifier, quick) for n in names if not only or n in only]
            # "Re-run all jobs": a group whose Mac of an earlier attempt still owes its result runs here even with a green of
            # another run. Only a job of the group in this run can settle that (unsettled).
            mine = [(r, jobs) for r, jobs in history if str(r["id"]) == os.environ.get("GITHUB_RUN_ID")]
            owed = {n for n in names if unsettled(mine, None, group_keys(groups, [n]), verifier)}
            run = [d["group"] for d in decisions if d["state"] != "green" or d["group"] in owed]
            decisions += smoke_red(app, groups, entries, verifier)
        except (ApiError, KeyError) as error:
            run, core = [n for n in names if not only or n in only], None
            note = f"Earlier results not readable completely ({error}): every {'named ' if only else ''}group runs."
            if isinstance(error, CoverageError):
                note += f" More runs of this app and test code than one call budget reads (MAX_CALLS {MAX_CALLS}): the gate will fail the same way."
            print(f"::warning title=UI groups::{note}")
        print(f"UI_API_CALLS {call.count} (budget {MAX_CALLS})")
    elif words == ["all"]:
        run = names
    else:
        run = [n for n in names if n in words]
    if not_here:
        run = [n for n in run if n not in not_here]
        decisions = [d for d in decisions or [] if d["group"] not in not_here] or None
        print(f"UI_PLAN not in a pull request's run: {' '.join(not_here)} ({off_pull_requests(groups)})")
    build_only = pr and not run and needs_build(groups, tree, base)
    app_tests = pr and needs_app_tests(groups, tree, base)
    # An empty matrix is an error in GitHub even for a skipped job: a placeholder, never run (the
    # group jobs need the build, which is skipped when count is 0; ui-late runs only when
    # late_count is not 0).
    # They wait for the UI build only when the run needs every Mac (MAC_GROUPS): core-macos, the build
    # and four groups would be six. With fewer groups contrast starts with the others (A74, 30.11.: the
    # last run of #53, 46487845723, planned contrast only and waited 39 min for core-macos).
    reuse_core = bool(core and core["state"] == "green")
    # A reused core-macos runs no job: then every group fits beside the build.
    later = [n for n in run if late and not reuse_core and len(run) >= MAC_GROUPS and groups.after_build(n)]
    matrix = matrix_of([groups.matrix_entry(n, app, quick) for n in run if n not in later])
    late_matrix = matrix_of([groups.matrix_entry(n, app, quick) for n in later])
    # An expired entry of .github/ui-report-only.json turns no red into a report any more (owner's
    # decision of 1.12.2026): said here already, so the strand removes it before the verdict.
    for text in report_only_notes(now)[0]:
        print(earlier_attempts.command("warning", "UI report only expired", text))
    print(f"UI_PLAN app {app} {mode} tests " + " ".join(f"{n}={fps[n]}" for n in names))
    print(f"UI_PLAN runs: {' '.join(run) or 'nothing'} (choice: {choice or 'auto'}, {mode})")
    if later:
        print(f"UI_PLAN after the UI build (ui-late): {' '.join(later)}")
    if pr and groups.keeps(run):
        print("UI_PLAN keeps its Macs: whoever comes first builds and goes on testing (A186, mac_keep.py)")
        append("GITHUB_OUTPUT", "keep=true\n")
    if build_only:
        print("UI_PLAN builds only: no group runs, but the UI tests or the app's own tests changed, and the night runs them")
        append("GITHUB_OUTPUT", "build_only=true\n")
    if app_tests and (run or build_only):
        print("UI_PLAN the UI build compiles the app's own tests too (Z507): they, the app or this workflow changed")
        append("GITHUB_OUTPUT", "app_tests=true\n")
    md = [f"### UI groups for app {app[:ui_groups.SHORT]} (choice: {choice or 'auto'}, {mode})", ""]
    if note:
        md += [note, ""]
    if late:
        text = core_note(core, reuse_core)
        print(f"UI_PLAN core: {text}")
        md += [f"{ui_groups.CORE_JOB} [core app {app[:ui_groups.SHORT]} tests {core_tests[:ui_groups.SHORT]}]: {text}", ""]
    if core_off:
        print("UI_PLAN core: off, not in this run" + (" (small gate, A184: at night on main)" if pr else ""))
    if decisions:
        md.append(table(decisions, set(run)))
        for d in decisions:
            if d["group"] not in run and d["state"] == "green":
                print(f"UI_PLAN reuse {d['group']}: green in {where(d['evidence'])}")
                if d["evidence"]["result"] == "reported":
                    print(f"UI_REPORT_ONLY {d['group']} {d['evidence']['job_id']} {d['evidence']['log']}")
        for text in cleared_notes(decisions, groups, verifier):
            print(earlier_attempts.command("warning", "UI red cleared by a shared change", text))
            md += [f"- Check: {text}"]
    else:
        md.append("Runs: " + (", ".join(run) or "nothing"))
    if later:
        md += ["", f"After the UI build, on the Mac it frees: {', '.join(later)} (job ui-late; at most five Macs "
               "at once)."]
    left = [n for n in names if n not in run and n not in not_here and (not only or n in only)]
    if not_here:
        md += ["", f"Not in a pull request's run: {', '.join(not_here)} ({off_pull_requests(groups)})."]
    if left and decisions:
        md += ["", f"Not run again: {', '.join(left)} (green for this app and their own test code; the gate "
               "of a TestFlight run checks that again)."]
    elif left:
        md += ["", f"Not chosen: {', '.join(left)}."]
    if only and len(set(only)) < len(names):
        md += ["", f"Not chosen: {', '.join(n for n in names if n not in only)}."]
    append("GITHUB_STEP_SUMMARY", "\n".join(md) + "\n")
    red, red_text = known_red(decisions or [])
    append("GITHUB_OUTPUT", f"matrix={json.dumps(matrix, separators=(',', ':'))}\ncount={len(run)}\n"
                            f"late_matrix={json.dumps(late_matrix, separators=(',', ':'))}\nlate_count={len(later)}\n"
                            f"known_red={' '.join(red)}\nknown_red_text={red_text}\n")
    if late:
        append("GITHUB_OUTPUT", f"core={'reuse' if reuse_core else 'run'}\ncore_app={app[:ui_groups.SHORT]}\n"
                                f"core_tests={core_tests[:ui_groups.SHORT]}\n")
    elif core_off:
        append("GITHUB_OUTPUT", "core=off\n")
    return 0


def off_pull_requests(groups) -> str:
    """When the groups a pull request's run leaves out are run."""
    return ("small gate, A184: once a night on main, before a build for testers and by hand" if groups.small else
            "before an upload, at night and by hand")


def any_change(tree, base, ours) -> bool:
    """Whether a file with `ours(path)` differs between the base and this state. `base` not readable: yes."""
    try:
        base = base or ui_groups.GitTree("HEAD^1")
        before, after = base.files(), tree.files()
    except ValueError as error:
        print(f"UI_PLAN the base is not readable ({error}): counted as changed")
        return True
    return any(before.get(p) != after.get(p) for p in before.keys() | after.keys() if ours(p))


def needs_build(groups, tree, base=None) -> bool:
    """Whether a pull request in which no group runs must build the UI tests all the same (second check of A184, M2): with
    the small gate a changed test of a night group starts no group here, so without the build a test that does not
    compile would reach main and stop every build after it. The same for the app's own unit tests, which run only at night
    (BEFUNDE Z507). With the full gate a changed test always runs its group. `base` not readable: builds."""
    return groups.small and any_change(tree, base, lambda p: p.startswith((ui_groups.UI_DIR, *ui_groups.MAC_ONLY_TEST_PREFIXES)))


def needs_app_tests(groups, tree, base=None) -> bool:
    """Whether the UI build of a pull request, when it runs (a group runs, or needs_build), compiles the app's own unit tests
    (App/AlbumistTests) as well: the small gate runs them only at night, and on 23.12.2026 two lines that did not compile
    reached main that way (BEFUNDE Z507). A changed test can break them, a changed app too, and a changed ui.yml must show
    that its step works. With the full gate core-macos builds and runs them. `base` not readable: compiles them."""
    return groups.small and any_change(tree, base, lambda p: p == UI_WORKFLOW or ui_groups.is_app(p)
                                    or p.startswith(ui_groups.MAC_ONLY_TEST_PREFIXES))


def core_note(core: dict | None, reuse: bool) -> str:
    """What the plan does with core-macos, in one line."""
    if reuse:
        return f"reuse: green for this app and core test code in {where(core['evidence'])}"
    if core is None:
        return "runs (choice not auto, or earlier results not readable)"
    if core["state"] == "red":
        return ("runs: red for this key in " + ", ".join(where(e) for e in core["reds"])
                + ("; it stays red until the app or the test changes" if core.get("night") else
                   "; a red is never reused, the job runs and its own result decides"))
    return "runs: no green for this app and core test code yet"


def matrix_of(entries: list[dict]) -> dict:
    """A job matrix; an empty one gets the placeholder entry, never run."""
    return {"include": entries or [{"group": "none", "title": "none", "app": "0" * ui_groups.SHORT,
                                    "tests": "0" * ui_groups.SHORT}]}


def plan_smoke(groups, app: str) -> int:
    """The plan of a draft pull request (rebuild stage 1, 26.11.2026): only the smoke test
    (ui_groups.SMOKE_TESTS, quick, one Mac). No earlier result is read: the smoke test is no
    evidence for a group and always runs; its red blocks later verdicts (smoke_red)."""
    missing = [t for t in ui_groups.SMOKE_TESTS if t not in groups.tests]
    if missing:
        print(f"::error title=UI smoke test::{' '.join(missing)} not found among the UI tests "
              "(renamed or moved? see ui_groups.SMOKE_TESTS)")
        return 1
    entry = ui_groups.smoke_entry(app, groups.smoke_fingerprint())
    print(f"UI_PLAN app {app} smoke: {entry['only']}")
    append("GITHUB_STEP_SUMMARY", "\n".join([
        f"### UI smoke test for app {app[:ui_groups.SHORT]} (draft pull request)", "",
        f"Runs: {', '.join(ui_groups.SMOKE_TESTS)} (quick, one Mac).", "",
        "The full UI run (every group, full) starts once the pull request is marked ready for review.",
    ]) + "\n")
    append("GITHUB_OUTPUT", f"matrix={json.dumps({'include': [entry]}, separators=(',', ':'))}\ncount=1\n"
                            f"late_matrix={json.dumps(matrix_of([]), separators=(',', ':'))}\nlate_count=0\n"
                            "known_red=\nknown_red_text=\n")
    return 0


def smoke_red(app: str, groups, entries: list[dict], verifier) -> list[dict]:
    """[the smoke test's decision] when the smoke test of a draft was red for this app and smoke
    test code, else []: then the verdict of every later run of this content is red too (a red
    test is never re-run to green, also not by marking the draft ready; second review 26.11.).
    A green or missing smoke test changes nothing: it is no evidence for a group."""
    found = decide(ui_groups.SMOKE_GROUP, app, groups.smoke_fingerprint(), entries, verifier)
    return [found] if found["state"] == "red" else []


def known_red(decisions: list[dict]) -> tuple[list[str], str]:
    """The groups already red for this app and their test code (tempo plan 20.11.): the verdict of
    this run will be red whatever they show now (a red test is never re-run to green), so ui.yml's
    job "UI known red" says so within a minute instead of after the groups (8b71209: the verdict
    was red after 69 min from a red known at minute 0). The groups still run."""
    red = [d for d in decisions if d["state"] == "red"]
    text = "; ".join(f"{d['group']} red in " + ", ".join(e["url"] for e in d["reds"]) for d in red)
    return [d["group"] for d in red], " ".join(text.splitlines())[:900]


def ui_flow_check(run_id: int | None, prefix: str, call) -> tuple[list[str], dict[str, str]]:
    """For `gate --ui-red`: (why this run's UI flow blocks, {group: how its job ended} for the group
    jobs of the flow). The flow's jobs are the jobs named "<prefix> / ..." (how GitHub names the
    jobs of a called workflow), each in its latest attempt. A group job (JOB_NAME) is judged by its
    own result in gate(), also when it was skipped (it was planned here and did not run); every
    other job of the flow (UI plan, UI build, ...) must have passed or been skipped. No such job
    listed blocks too (fails closed)."""
    if not run_id:
        return [f"{prefix}: no run id (GITHUB_RUN_ID) to read this run's jobs"], {}
    latest = {}
    for job in job_list(call, {"id": run_id}):
        name = job.get("name") or ""
        if name.startswith(prefix + " / "):
            mark = (job.get("run_attempt") or 0, job.get("completed_at") or "", job.get("id") or 0)
            if name not in latest or mark > latest[name][0]:
                latest[name] = (mark, job)
    mine = [job for _, job in latest.values()]
    reds, here = [], {}
    for job in mine:
        ended = job.get("conclusion") or job.get("status") or "unknown"
        match = JOB_NAME.search(job["name"])
        if match:
            here[match.group(1)] = ended
        elif ended not in ("success", "skipped"):
            reds.append(f"{job['name']}: {ended} in this run")
    if not mine:
        reds.append(f"{prefix}: none of its jobs listed for run {run_id}")
    return reds, here


def other_failed(entry: dict) -> list[str]:
    """Z76: the steps of a group job besides its test step that did not pass, but for those that may fail without
    failing it (MAY_FAIL_STEPS: continue-on-error in ui.yml)."""
    return [s for s in entry["failed_steps"] if s != TEST_STEP and s not in MAY_FAIL_STEPS]


def gate(run_id: int | None, call=None, verifier=None, tree=None, quick: bool = False,
         now: datetime | None = None, only: str = "", stress: str = "", stress_only: bool = False,
         smoke_only: bool = False, pr: bool = False, testers: bool = False, core: bool = False,
         ui_red: str = "", night: bool = False) -> int:
    """`stress` ("<photos>-<minutes>", e.g. 10000-15): the stress pass of that size must be green
    for this app and its stress test fingerprint too (the owner's decision of 20.11.2026, 17:20:
    TestFlight takes the pass before the merge by content); `stress_only`: no UI group checked
    (the verdict of ui-stress.yml); `smoke_only`: only the smoke test, green for this app and its
    smoke test code (the fast gate of testflight.yml, 26.11.2026: no group, no stress pass);
    `testers`: a build for testers or the App Store (TestFlight's big gate), which also needs an
    empty .github/ui-report-only.json or the owner's release of every entry (1.12.2026, E30-15);
    `core`: core-macos belongs to this run (ui.yml's full verdict, A75): green when its job in this
    run is green in every attempt (it ran here), or, when the plan reused it, a green for exactly
    this key exists and no red at all. Not checked where core-macos does not belong to the run (Groups.core_here:
    with the small gate, A184, a pull request's verdict leaves it to the night); decided here from the commit's own
    ui-groups.json, not from what the plan said.
    `night`: the verdict of ui.yml's nightly run, over Groups.night_names. With the small gate the groups this gate leaves
    out are named with their state (a red or a missing result of the night), which never blocks here.
    `ui_red`: the UI flow of this TestFlight run ended red; its caller job's name ("UI flow", or "UI
    smoke test (fast gate)"). Only a red that .github/ui-report-only.json covers may stand then
    (Build 53, 2.12.2026; second review, S1: else a red without an entry, a simulator that did not
    boot or a red UI build, let an older green of the same group upload): every other job of that
    flow must have passed or been skipped (ui_flow_check), and a group whose job ran in it is
    decided by this run's job alone (green or reported), never by a green of another run; a red
    of its key anywhere still blocks."""
    tree, groups, app = current(tree)
    names = groups.names()
    chosen = groups.night_names() if night else only.split()
    asked, core = core, core and groups.core_here(pr, night)
    unknown = [w for w in chosen if w not in names]
    size = STRESS_GROUP.match(f"stress-{stress}") if stress else None
    if unknown or (stress and not size) or (stress_only and not stress):
        print(earlier_attempts.command("error", "UI gate", f"unknown group(s) {' '.join(unknown)} or stress size "
                                       f"{stress!r}; use some of: {' '.join(names)}; --stress <photos>-<minutes>"))
        return 1
    checked = [] if stress_only or smoke_only else ([n for n in names if n in chosen] if chosen else names)
    if pr:
        # A pull request's verdict: the groups that run only before uploads, at night and by hand
        # (large-library) are not checked; the big TestFlight gate checks them (27.11.).
        checked = [n for n in checked if groups.on_pull_requests(n)]
    left_out = [] if stress_only or smoke_only else [n for n in names if n not in checked]
    verifier = verifier or Verifier()
    mode = "quick" if quick else "full"
    scope = f"{mode}, only {' '.join(checked)}" if left_out else mode
    if stress:
        scope = f"stress pass {stress} only" if stress_only else f"{scope}, stress pass {stress}"
    if smoke_only:
        scope = "smoke test only (fast gate)"
    # core-macos where this gate does not ask for it (second check of A184, M1 and K4): with the small gate the night has
    # it, so its red is named here like that of the other groups of the night; and it stops a build for testers.
    beside = not core and (testers or groups.small and (asked or bool(left_out)))
    core_tests = ui_groups.core_fingerprint(tree) if core or beside else ""
    if core:
        scope += ", core-macos"
    call = counted(call or api)
    try:
        info = {}
        wanted = keys(groups, size.groups() if size else None, core=core_tests)
        history = fetch_history(app, run_id, verifier, call=call, now=now, keys=wanted, info=info, core=bool(core_tests))
        entries = results(history, logs=log_reader(call), now=now)
        waiting = unsettled(history, run_id, group_keys(groups, checked), verifier) if checked else []
        if info.get("older_skipped"):
            print(earlier_attempts.command("notice", "UI gate", f"{info['older_skipped']} run(s) with only older "
                                           "test code of this app not read (call budget); the warning 'UI red cleared "
                                           "by a shared change' may miss them"))
    except (ApiError, KeyError) as error:
        print(f"UI_API_CALLS {call.count} (budget {MAX_CALLS})")
        text = unreadable(error, ui_red) if isinstance(error, ApiError) else \
            f"earlier results not readable completely ({error}); {again(ui_red)}"
        print(earlier_attempts.command("error", "UI gate", text))
        return 1
    flow_reds, judged, planned = [], entries, {}
    if ui_red:
        try:
            flow_reds, planned = ui_flow_check(run_id, ui_red, call)
        except (ApiError, KeyError) as error:
            print(f"UI_API_CALLS {call.count} (budget {MAX_CALLS})")
            print(earlier_attempts.command("error", "UI gate", unreadable(error, ui_red) if isinstance(error, ApiError) else
                                           f"the jobs of this run are not readable ({error}); {again(ui_red, '')}"))
            return 1
        expected = set(checked) | ({ui_groups.SMOKE_GROUP} if smoke_only else set())
        flow_reds += [f"{ui_red}: the job of group {g}, which this gate does not check, ended {planned[g]} in this run"
                      for g in sorted(set(planned) - expected) if planned[g] not in ("success", "skipped")]
        # A group whose job was planned here: a green of another run no longer stands for it (S1).
        judged = [e for e in entries if not (e["group"] in planned and e["result"] in ("green", "reported")
                                             and e["run_id"] != run_id)]
        # Z76 (2.12.2026; second review of Build 53, round 2, N1): reported only when "Run UI tests" is the only step of
        # that job that did not pass; another (the retry record's second try, "Upload results") holds the gate, as with
        # green tests.
        flow_reds += [f"{ui_red}: the job of group {e['group']} in this run, reported only, did not pass "
                      f"{', '.join(other_failed(e))} either" for e in judged
                      if e["result"] == "reported" and e["run_id"] == run_id and other_failed(e)]
    print(f"UI_API_CALLS {call.count} (budget {MAX_CALLS})")
    decisions = [decide_mode(n, app, groups, judged, verifier, quick) for n in checked]
    if smoke_only:
        decisions.append(decide(ui_groups.SMOKE_GROUP, app, groups.smoke_fingerprint(), judged, verifier))
    elif not stress_only:
        decisions += smoke_red(app, groups, entries, verifier)
    if size:
        decisions.append(decide(stress_group(*size.groups()), app, stress_fingerprint(groups, *size.groups()),
                                entries, verifier))
    if core:
        # Ran here: this run's job decides, as before A75 (a red elsewhere only stops a reuse). Not at night (A184): there
        # the same key runs again by itself, and a red test must not turn green in the next night without a change.
        here = [] if night else [e for e in entries if e["group"] == ui_groups.CORE_GROUP and e["run_id"] == run_id]
        decisions.append(decide(ui_groups.CORE_GROUP, app, core_tests, here or entries, verifier))
    aside = [decide_mode(n, app, groups, entries, verifier, quick) for n in left_out] if groups.small else []
    if beside:
        core_beside = decide(ui_groups.CORE_GROUP, app, core_tests, entries, verifier)
        if not testers:
            aside.append(core_beside)
        elif core_beside["state"] == "red":
            decisions.append(core_beside)
    flaky = flaky_notes(decisions, call)
    cleared = cleared_notes([d for d in decisions if not is_stress(d["group"]) and d["group"] != ui_groups.CORE_GROUP],
                            groups, verifier)
    expired, unreleased = report_only_notes(now, testers)
    hangs = hang_gate_notes() if testers else []
    parts, blocked = [], bool(unreleased) or bool(hangs) or bool(flow_reds) or bool(waiting)
    for url in waiting:
        parts.append("a Mac result for this app is still unresolved")
        print(earlier_attempts.command("error", "UI red not settled", f"{url} has a Mac result still to check. "
                                       "Check the group jobs and the download of the Mac's result first. When only "
                                       "that download or a lost Mac's log failed, use \"Re-run failed jobs\" there; "
                                       "once its group jobs have ended, re-run this verdict."))
    for note in flow_reds:
        parts.append(note)
        print(earlier_attempts.command("error", "UI flow red", note + ". With a red UI flow only a red that "
                                       ".github/ui-report-only.json covers may stand (Build 53, second review S1)."))
    for note in expired:
        print(earlier_attempts.command("warning", "UI report only expired", note))
    for note in unreleased:
        print(earlier_attempts.command("error", "UI report only before a build for testers", note))
    for note in hangs:
        print(earlier_attempts.command("error", "UI hangs accepted before a build for testers", note))
    for d in decisions:
        label = ui_groups.CORE_JOB if d["group"] == ui_groups.CORE_GROUP else f"UI {d['group']}"
        if d["state"] == "green":
            e = d["evidence"]
            here = e["run_id"] == run_id
            parts.append(f"{d['group']} {'here' if here else 'reused from run %s (%s)' % (e['run_id'], e['sha'][:7])}"
                         # The tag of a TestFlight build says it too (Build 53, 2.12.2026: a red that the list
                         # covers no longer skips the gate, so a build can rest on it).
                         + (" (red, reported only)" if e["result"] == "reported" else ""))
            if not here:
                print(earlier_attempts.command("notice", f"{label} reused",
                                               f"green for this app and test code in {e['url']}"))
            if e["result"] == "reported":
                print(f"UI_REPORT_ONLY {d['group']} {e['job_id']} {e['log']}")
                print(earlier_attempts.command("warning", f"UI {d['group']} reported only",
                                               f"{e['log']} in {e['url']} (owner's rule 29.11.: counted, not red; "
                                               ".github/ui-report-only.json, fix and remove the entry)"))
        else:
            blocked = True
            gone = [e for e in d["reds"] if e.get("log") == "gone"]
            why = ("red for this app and this test code in " + ", ".join(e["url"] for e in d["reds"])
                   + ". A red test is never re-run to green: fix it (the test or the app changes) and start a new run."
                   + (f" Of these, {', '.join(e['url'] for e in gone)}: GitHub has no log of it (deleted or never stored) "
                      "and the job kept no output, so whether a test failed there cannot be checked any more; it counts "
                      "as red until the app or the test changes." if gone else "")
                   if d["state"] == "red" else
                   f"its job in this run ended {planned[d['group']]} without a green result; with a red UI flow a green "
                   "of another run does not stand in for it (Build 53, second review S1)" if d["group"] in planned else
                   f"no green {mode} result for this app and this test code")
            parts.append(f"{d['group']} {d['state']}")
            print(earlier_attempts.command("error", label, why))
    for d in aside:
        if d["state"] == "red":
            print(earlier_attempts.command("warning", f"UI {d['group']} red at night", "red for this app and this test code in "
                                           + ", ".join(e["url"] for e in d["reds"]) + "; it holds nothing here (small gate, "
                                           "A184), but it is a finding and stops a build for testers"))
    for note in flaky:
        print(earlier_attempts.command("warning", "Flaky in a reused UI group", note))
    for note in cleared:
        print(earlier_attempts.command("warning", "UI red cleared by a shared change", note))
    md = [f"### UI groups for app {app[:ui_groups.SHORT]} ({scope}): {'NOT green' if blocked else 'green'}", "",
          table(decisions)]
    states = {d["group"]: {"green": "green", "red": "RED", "missing": "no result"}[d["state"]] for d in aside}
    apart = [f"{n} ({states[n]})" if n in states else n for n in left_out + [n for n in states if n not in left_out]]
    if apart:
        md += [f"Not checked by this gate: {', '.join(apart)}.", ""]
    if flaky:
        md += ["Flaky tests in reused results (passed only on a repeat; counted, to be fixed):", ""]
        md += [f"- {n}" for n in flaky] + [""]
    if cleared:
        md += ["Red with older test code, cleared only by shared files (check that this was the fix):", ""]
        md += [f"- {n}" for n in cleared] + [""]
    if expired or unreleased:
        md += ["Reported only (.github/ui-report-only.json):", ""]
        md += [f"- {n}" for n in unreleased + expired] + [""]
    if hangs:
        md += ["Accepted hangs (.github/hang-gate.json):", ""]
        md += [f"- {n}" for n in hangs] + [""]
    if blocked:
        md.append(f"**Not green** (no upload, no release): every group needs a green {mode} result for exactly this "
                  "app and its own test code, and none may be red for that pair.")
    append("GITHUB_STEP_SUMMARY", "\n".join(md) + "\n")
    text = f"UI groups ({scope}): " + "; ".join(parts)
    if apart:
        text += f"; not checked: {', '.join(apart) if aside else ' '.join(left_out)}"
    append("GITHUB_OUTPUT", f"text={' '.join(text.splitlines())[:900]}\n")
    return 1 if blocked else 0


def content_differences(head, merged) -> list[str]:
    """What differs between two trees in the keys the gate uses: the app fingerprint and each
    group's full test fingerprint (also a group that exists in only one of them)."""
    out = []
    if ui_groups.app_fingerprint(head) != ui_groups.app_fingerprint(merged):
        out.append("the app")
    mine, theirs = ui_groups.Groups(head).fingerprints(), ui_groups.Groups(merged).fingerprints()
    for group in sorted(set(mine) | set(theirs), key=lambda g: (g not in mine, g)):
        if mine.get(group) != theirs.get(group):
            out.append(f"the test code of {group}")
    # The stress pass's key follows from its group's (stress_fingerprint); said for the reader.
    if stress_keys(ui_groups.Groups(head)) != stress_keys(ui_groups.Groups(merged)):
        out.append("the stress pass's test code")
    return out


def merge_content(base: str, cwd: str = ui_groups.ROOT) -> int:
    """The full pass before the merge (decision 20.11.2026): this commit's greens stand for the
    merge only when the merge into `base` has the same keys (content_differences)."""
    merged = subprocess.run(["git", "merge-tree", "--write-tree", base, "HEAD"], cwd=cwd, capture_output=True, text=True)
    if merged.returncode > 1:
        # 1 is a conflict; above it git could not do the merge at all (128: a file left out of the checkout that GitHub
        # did not hand out now). Red as well, but there is nothing to merge into the branch.
        print(earlier_attempts.command("error", "UI merge content",
                                       f"git could not try the merge into {base} (code {merged.returncode}: "
                                       f"{merged.stderr.strip()[:300]}): run this job again"))
        return 1
    if merged.returncode != 0 or not merged.stdout.strip():
        detail = (merged.stdout + merged.stderr).strip().splitlines()[:5]
        print(earlier_attempts.command("error", "UI merge content",
                                       f"this commit does not merge cleanly into {base} ({' / '.join(detail)}): "
                                       "merge it into the branch and run the full pass again"))
        return 1
    tree = merged.stdout.split()[0]
    differ = content_differences(ui_groups.GitTree("HEAD", cwd), ui_groups.GitTree(tree, cwd))
    if differ:
        print(earlier_attempts.command("error", "UI merge content",
                                       f"merging into {base} changes {', '.join(differ)}: this run's greens do not "
                                       "stand for the merge. Merge it into the branch and run the full pass again "
                                       "(groups whose keys did not change are reused)."))
        append("GITHUB_STEP_SUMMARY", f"**Merge content differs** from this commit ({', '.join(differ)}): "
                                      "update the branch, then the full pass again.\n")
        return 1
    print(f"UI_MERGE_CONTENT same app and test fingerprints as the merge into {base} (tree {tree[:12]})")
    append("GITHUB_STEP_SUMMARY", f"Merge into {base}: same app and test fingerprints as this commit, so this "
                                  "run's full greens stand for the merge.\n")
    return 0


def stress_plan(photos: str, minutes: str, reuse: bool, call=None, verifier=None, tree=None,
                now: datetime | None = None) -> int:
    """ui-stress.yml's first job: the key of this pass (outputs group, app, tests, for the stress
    job's name) and whether it has to run (run=true|false). With `reuse` (a run by hand or from
    TestFlight, never the weekly one) a green pass of this size for exactly this app and stress
    test code, from an earlier run, and no red for that key, makes run=false: the decision of
    20.11.2026, 17:20 (the pass before the merge counts for TestFlight). Fails safe: when the
    API does not answer, the pass runs."""
    for value in (photos, minutes):
        if not re.fullmatch(r"[1-9][0-9]{0,5}", value or ""):
            print("::error::photos and minutes must be whole numbers from 1 to 999999")
            return 1
    tree, groups, app = current(tree)
    group, fp = stress_group(photos, minutes), stress_fingerprint(groups, photos, minutes)
    run, note = True, "runs (no reuse asked for)"
    if reuse:
        verifier = verifier or Verifier()
        call = counted(call or api)
        try:
            entries = results(fetch_history(app, None, verifier, call=call, now=now,
                                            keys=keys(groups, (photos, minutes))), logs=log_reader(call), now=now)
            d = decide(group, app, fp, entries, verifier)
            if d["state"] == "green":
                run, note = False, f"green for this app and stress test code in {where(d['evidence'])}: not run again"
            elif d["state"] == "red":
                note = "runs (red before for this key: its green will not count)"
            else:
                note = "runs (no green result for this app and stress test code)"
        except (ApiError, KeyError) as error:
            note = f"runs (earlier results not readable: {error})"
            print(f"::warning title=Stress plan::{note}")
        print(f"UI_API_CALLS {call.count} (budget {MAX_CALLS})")
    print(f"UI_STRESS_PLAN {group} app {app[:ui_groups.SHORT]} tests {fp[:ui_groups.SHORT]}: {note}")
    append("GITHUB_STEP_SUMMARY", f"### Stress pass {photos} photos, {minutes} min (app {app[:ui_groups.SHORT]}, "
                                  f"stress test code {fp[:ui_groups.SHORT]}): {note}\n")
    append("GITHUB_OUTPUT", f"group={group}\napp={app[:ui_groups.SHORT]}\ntests={fp[:ui_groups.SHORT]}\n"
                            f"run={'true' if run else 'false'}\n")
    return 0


def docs_only(base: str, head: str, cwd: str = ui_groups.ROOT) -> int:
    """ui.yml's step "Documentation only?" of a pull request's plan (rebuild stage S7, 30.11.):
    writes docs_only=true when the pull request (its merge commit against the base, the first
    parent) changes documentation only and no fingerprint (ui_groups.docs_only). Then no Mac job
    starts and the verdict is green at once, so "UI verdict (full)" exists on every pull request
    (a required check of main needs it). Any error answers false: the run goes on as before."""
    try:
        ok, why = ui_groups.docs_only(ui_groups.GitTree(base, cwd), ui_groups.GitTree(head, cwd),
                                      ui_groups.changed_files(base, head, cwd))
    except ValueError as error:
        ok, why = False, f"not readable ({error}): the run goes on as usual"
    print(f"UI_DOCS_ONLY {'true' if ok else 'false'}: {why}")
    if ok:
        print(f"::notice title=Documentation only::{why}; no Mac job runs, the verdict is green.")
        append("GITHUB_STEP_SUMMARY", f"### Documentation only\n\n{why}: no UI group, no Mac job; the verdict "
                                      "checks the Linux core tests only.\n")
    append("GITHUB_OUTPUT", f"docs_only={'true' if ok else 'false'}\n")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("plan")
    p.add_argument("--groups", default="auto")
    p.add_argument("--quick", action="store_true", help="a quick run (ALBUMIST_UI_QUICK=1)")
    p.add_argument("--smoke", action="store_true", help="a draft pull request: only the smoke test (ui_groups.SMOKE_TESTS)")
    p.add_argument("--pr", action="store_true", help="a pull request's run: groups with pull_requests false are left out")
    p.add_argument("--night", action="store_true", help="the nightly run: its groups are ui_groups.night_names, --groups is not read")
    p.add_argument("--late", action="store_true",
                   help="core-macos runs in this run: with MAC_GROUPS groups or more, the groups with after_build go to "
                        "late_matrix (job ui-late)")
    g = sub.add_parser("gate")
    g.add_argument("--quick", action="store_true", help="the verdict of a quick run; never for an upload")
    g.add_argument("--groups", default="", help="check only these groups (the small gate of the daily build)")
    g.add_argument("--stress", default="", help="<photos>-<minutes>: the stress pass of that size must be green too")
    g.add_argument("--stress-only", action="store_true", help="check only the stress pass (ui-stress.yml's verdict)")
    g.add_argument("--smoke-only", action="store_true", help="check only the smoke test (the fast gate of testflight.yml)")
    g.add_argument("--pr", action="store_true", help="a pull request's verdict: groups with pull_requests false not checked")
    g.add_argument("--night", action="store_true", help="the nightly run's verdict: checks the groups of ui_groups.night_names")
    g.add_argument("--testers", action="store_true",
                   help="a build for testers or the App Store (big gate): .github/ui-report-only.json and the lists known of "
                        ".github/hang-gate.json must be empty or every entry released by the owner (testers_ok)")
    g.add_argument("--core", action="store_true",
                   help="core-macos belongs to this run (ui.yml's full verdict): green here, or reused for exactly its key")
    g.add_argument("--ui-red", default="",
                   help="TestFlight: this run's UI flow ended red; the name of its caller job (\"UI flow\" or \"UI smoke test "
                        "(fast gate)\"): only a red the report-only list covers may stand, groups that ran here count only here")
    sp = sub.add_parser("stress-plan")
    sp.add_argument("--photos", required=True)
    sp.add_argument("--minutes", required=True)
    sp.add_argument("--reuse", action="store_true", help="skip the pass when a green one for this content exists")
    m = sub.add_parser("merge-content")
    m.add_argument("--base", default="origin/main")
    t = sub.add_parser("testers-lists")
    t.add_argument("--gate", required=True, help="TestFlight's gate: only the big one (and any unknown) is a build for testers")
    d = sub.add_parser("docs-only")
    d.add_argument("--base", default="HEAD^1", help="the base: for a pull request's merge commit its first parent")
    d.add_argument("--head", default="HEAD")
    args = parser.parse_args(argv)
    if args.command == "merge-content":
        return merge_content(args.base)
    if args.command == "testers-lists":
        return testers_lists(args.gate.strip())
    if args.command == "docs-only":
        return docs_only(args.base, args.head)
    if args.command == "stress-plan":
        return stress_plan(args.photos.strip(), args.minutes.strip(), args.reuse)
    if args.command == "plan":
        return plan(args.groups.strip(), quick=args.quick, smoke=args.smoke, pr=args.pr, late=args.late,
                    night=args.night)
    run_id = int(os.environ.get("GITHUB_RUN_ID", "0") or 0) or None
    if args.smoke_only and (args.stress or args.groups or args.stress_only):
        print("::error title=UI gate::--smoke-only checks the smoke test alone")
        return 1
    if args.night and (args.pr or args.groups or args.smoke_only or args.stress_only or args.ui_red):
        print("::error title=UI gate::--night is the nightly run's verdict: its groups are fixed")
        return 1
    if args.testers and (args.smoke_only or args.quick or args.pr or args.night or args.groups or args.stress_only):
        print("::error title=UI gate::--testers is the big gate of a build for testers: every group, full, no smoke test alone")
        return 1
    if args.core and (args.smoke_only or args.stress_only or args.quick):
        print("::error title=UI gate::--core is for a full run with core-macos: not with --smoke-only, --stress-only or --quick")
        return 1
    if args.ui_red and (args.pr or args.quick or args.core or args.stress_only):
        print("::error title=UI gate::--ui-red is for TestFlight's gate only: not with --pr, --quick, --core or --stress-only")
        return 1
    return gate(run_id, quick=args.quick, only=args.groups, stress=args.stress.strip(), stress_only=args.stress_only,
                smoke_only=args.smoke_only, pr=args.pr, testers=args.testers, core=args.core, ui_red=args.ui_red.strip(),
                night=args.night)


if __name__ == "__main__":
    sys.exit(main())
