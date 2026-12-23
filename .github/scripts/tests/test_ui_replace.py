"""Unit tests for .github/scripts/ui_replace.py, ui.yml's job ui-watch (Z28, "kleine Lösung": Fuchs 2.12.2026, 15:26,
E30-30): a group GitHub gave no Mac is replaced once in the same run of a pull request, counted.

The fixtures (fixtures/z28/*.json) are real answers of GitHub's REST API for this repository, read on 2.12.2026 at
about 14:40 UTC, cut by the same rules as fixtures/requeue (test_requeue_no_runner.py); each file's "what" says what
happened, "source" which calls and what is derived. The jobs keep their times and steps:
  - pr74-three-groups-no-mac-46866312711-1: PR #74, UI flow: flow-full, contrast and flow-other got no Mac
    (11:02:47-11:17:48 UTC), device got its Mac after 5 min; ui-requeue.yml restarted the run at 11:48:20.
  - pr75-build-no-mac-46848285102-1: PR #75, UI flow: the UI build got no Mac (09:11:41-09:26:41 UTC).
  - pr79-healthy-46889634897-1: PR #79, UI flow: every group got its Mac (device after 7:16 min), verdict green.
  - pr207-attempt-2-groups-no-mac-51168494683-2: PR #207, UI flow, attempt 2 (22.12.2026, read at 22:30 UTC): attempt 1
    lost the UI build, so the groups first started in attempt 2; flow-full and contrast got no Mac, 75 s apart, device
    and flow-other ran on. ui-watch ran only in attempt 1 then; device ended red, so nothing restarted the two groups.
The watcher reads its attempt's job list about once a minute while the run goes on; GitHub keeps only the list at
the end. `GitHub` replays the list as it was at each moment of a simulated clock (test_mac_queue.job_at: a job is
listed from its creation, queued until it started, a job that never got a runner until it ended, then running until
it ended). The fixtures of fixtures/requeue (30.11.2026) keep no times of green jobs: they are read as they are, as
the watcher's read after the run. A derived case changes an answer on purpose; its test says what and why.

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import contextlib
import copy
import datetime as dt
import io
import json
import os
import re
import sys
import tempfile
import unittest
import urllib.error

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import earlier_attempts  # noqa: E402
import mac_queue  # noqa: E402
import requeue_no_runner  # noqa: E402
import ui_evidence  # noqa: E402
import ui_groups  # noqa: E402
import ui_replace  # noqa: E402
from test_mac_queue import iso, job_at, when  # noqa: E402

ROOT = os.path.join(HERE, "..", "..", "..")
Z28 = os.path.join(HERE, "fixtures", "z28")
REQUEUE = os.path.join(HERE, "fixtures", "requeue")
PR74 = "pr74-three-groups-no-mac-46866312711-1"
PR75 = "pr75-build-no-mac-46848285102-1"
PR79 = "pr79-healthy-46889634897-1"
PR207 = "pr207-attempt-2-groups-no-mac-51168494683-2"
BY_HAND = "e-ui-cancelled-by-hand-46472044986-1"
SUPERSEDED = "e-ui-superseded-46393323491-1"
CONTRAST_RED = "d-ui-contrast-red-46456160253-1"
# PR #74's jobs without a Mac (cancelled 11:17:48 UTC) and the healthy run's green jobs of the same groups.
LOST_74 = {"flow-full": 143411837300, "contrast": 143411837357, "flow-other": 143411837416}
GREEN_79 = {"flow-full": 143496063114, "contrast": 143496063191, "flow-other": 143496063073, "device": 143496063298}
START_74 = "2026-12-02T11:03:00Z"  # ui-watch's first read: the UI build ended 11:02:47, the groups were listed then
START_79 = "2026-12-02T13:26:00Z"  # the UI build ended 13:25:49
NOTE = "The job was not acquired by Runner of type hosted even after multiple attempts"


def load(folder, name):
    with open(os.path.join(folder, name + ".json"), encoding="utf-8") as f:
        return json.load(f)


def jobs_of(doc, attempt=1):
    return next(v for k, v in doc["answers"].items() if k.endswith(f"/attempts/{attempt}/jobs"))


def run_of(doc):
    return next(v for k, v in doc["answers"].items() if re.fullmatch(r"actions/runs/\d+", k))


def job_by_id(doc, job_id):
    return next(job for job in jobs_of(doc)["jobs"] if job["id"] == job_id)


_GROUPS = []


def tree_groups():
    if not _GROUPS:
        _GROUPS.append(ui_groups.Groups(ui_groups.GitTree("HEAD")))
    return _GROUPS[0]


def entry_of(name):
    """The plan's matrix entry for the group job `name` of a real run: the fields ui_groups.matrix_entry gives the
    group in this tree (only, skip, device, ...), with the title, app and test key of the real name (the run tested
    an older commit). A group this tree no longer has takes contrast's fields under its own name."""
    title, group, app, tests = re.fullmatch(r"UI (.*) \[([a-z0-9-]+) app ([0-9a-f]{12}) tests ([0-9a-f]{12})\]",
                                            name).groups()
    source = group if group in tree_groups().names() else "contrast"
    entry = tree_groups().matrix_entry(source, "0" * 64)
    entry.update(group=group, title=title, app=app, tests=tests)
    return entry


def plan_text(answer):
    """The matrix the plan wrote for the group jobs of ui in a real job list (ui_evidence.plan: json.dumps with
    separators (",", ":")), in the order GitHub created the jobs (the matrix order)."""
    names = [job["name"] for job in sorted(answer["jobs"], key=lambda job: job["id"]) if mac_queue.is_group(job)]
    return json.dumps(ui_evidence.matrix_of([entry_of(name) for name in names]), separators=(",", ":"))


def shifted(text, seconds):
    return iso(when(text) + dt.timedelta(seconds=seconds)) if text else text


def replacement(lost, template, start, job_id, attempt=1):
    """Derived: the job ui-replace ran for the lost job `lost`, from `start` on: the steps, runner and result of a real
    group job (`template`, e.g. the same group's green job of the healthy run #79), moved in time, under the lost
    job's name (ui.yml gives both the same name) and in its run."""
    offset = (when(start) - when(template["started_at"])).total_seconds()
    job = copy.deepcopy(template)
    job.update(id=job_id, name=lost["name"], run_id=lost.get("run_id"), run_attempt=attempt,
               created_at=shifted(template.get("created_at") or template["started_at"], offset), started_at=start,
               completed_at=shifted(template["completed_at"], offset))
    for step in job["steps"]:
        for key in ("started_at", "completed_at"):
            if step.get(key):
                step[key] = shifted(step[key], offset)
    return job


def watcher(run_id, start, end, conclusion="success", job_id=1):
    """Derived: ui.yml's job ui-watch as GitHub lists it (Linux, its four steps), from `start` to `end` (None: it runs)."""
    names = ["Set up job", "Run actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1", ui_replace.WATCH_STEP,
             "Post Run actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1", "Complete job"]
    done = end is not None
    steps = [{"name": name, "status": "completed" if done else "in_progress" if n == 2 else "completed" if n < 2 else "pending",
              "conclusion": (conclusion if n == 2 else "success") if done or n < 2 else None, "number": n + 1,
              "started_at": start if done or n <= 2 else None, "completed_at": end if done or n < 2 else None}
             for n, name in enumerate(names)]
    return {"id": job_id, "run_id": run_id, "run_attempt": 1, "name": ui_replace.WATCH_JOB,
            "status": "completed" if done else "in_progress", "conclusion": conclusion if done else None,
            "runner_id": 1000009999, "runner_name": "GitHub Actions 1000009999", "labels": ["ubuntu-24.04"],
            "created_at": start, "started_at": start, "completed_at": end, "steps": steps}


class GitHub:
    """GitHub's answers at the moments of a simulated clock, for ui_replace.watch: `get` (through mac_queue.Api),
    `clock` and `sleep`; a read takes a second. The job list as GitHub listed it at that moment (replay), or as read
    after the run (replay=False). Annotations as read after the run, [] for a job that has none (GitHub's answer),
    or by `notes` (job id -> the answers of its reads in turn, the last one repeated; derived). `left`: calls of the
    hour left after each call; `errors`: the next reads that fail."""

    def __init__(self, doc, start, notes=None, left=4000, replay=True, errors=0, spend=0):
        self.doc, self.start, self.seconds = doc, when(start), 0.0
        self.run_id = run_of(doc)["id"]
        self.notes = {key: list(value) for key, value in (notes or {}).items()}
        self.left, self.replay, self.errors, self.spend = left, replay, errors, spend
        self.calls = []

    def moment(self):
        return iso(self.start + dt.timedelta(seconds=self.seconds))

    def clock(self):
        return self.seconds

    def sleep(self, seconds):
        self.seconds += seconds

    def paths(self):
        return [path for _, path in self.calls]

    def get(self, path, query):
        self.calls.append((self.moment(), path))
        self.seconds += 1
        self.left -= self.spend
        if self.errors:
            self.errors -= 1
            raise urllib.error.URLError("GitHub did not answer")
        answers = self.doc["answers"]
        if re.fullmatch(r"actions/runs/\d+/attempts/\d+/jobs", path):
            assert query == {"per_page": 100}, query
            answer = copy.deepcopy(answers[path])
            if self.replay:
                listed = [job for job in (job_at(job, self.moment()) for job in answer["jobs"]) if job]
                answer = {"total_count": len(listed), "jobs": listed}
            return answer, self.left
        found = re.fullmatch(r"check-runs/(\d+)/annotations", path)
        if found:
            reads = self.notes.get(int(found.group(1)))
            if reads:
                return copy.deepcopy(reads.pop(0) if len(reads) > 1 else reads[0]), self.left
            return copy.deepcopy(answers.get(path, [])), self.left
        raise AssertionError(f"ui_replace.py does not read {path}")


def watch(github, text, max_calls=ui_replace.MAX_CALLS, attempt=1, **kw):
    api = mac_queue.Api(github.get, max_calls=max_calls, reserve=ui_replace.RESERVE)
    return ui_replace.watch(text, github.run_id, attempt, api, github.clock, github.sleep, **kw), api


def derived_74(**ends):
    """PR #74 with the end (and so the "not acquired") of some lost jobs moved: group -> new completed_at."""
    doc = copy.deepcopy(load(Z28, PR74))
    for group, end in ends.items():
        job_by_id(doc, LOST_74[group])["completed_at"] = end
    return doc


class RealRunTests(unittest.TestCase):
    """The runs of 2.12.2026 replayed minute by minute; the acceptance of ERGEBNIS-Z28.md 4.3: the group cases replace
    exactly their groups, #75 (build) nothing; a healthy run and an outdated state replace nothing."""

    def test_pr74_exactly_the_three_groups_without_a_mac_byte_for_byte(self):
        doc = load(Z28, PR74)
        text = plan_text(jobs_of(doc))
        github = GitHub(doc, START_74)
        outcome, api = watch(github, text)
        self.assertEqual(outcome.kind, ui_replace.COUNTED)
        self.assertEqual([entry["group"] for entry in outcome.entries], ["flow-full", "contrast", "flow-other"])
        # The replacement's entry is the plan's entry, byte for byte (ERGEBNIS-Z28.md 4.1, KRITIK-Z28.md 1).
        planned = {entry["group"]: entry for entry in json.loads(text)["include"]}
        matrix, count = ui_replace.outputs(outcome)
        self.assertEqual(count, 3)
        for entry in json.loads(matrix)["include"]:
            with self.subTest(group=entry["group"]):
                self.assertEqual(entry, planned[entry["group"]])
                self.assertIn(ui_replace.serialize(entry), text)
                self.assertIn(ui_replace.serialize(entry), matrix)
                # ui-replace's job gets the lost job's name (the same name template as ui).
                self.assertEqual(ui_replace.job_name(entry), job_by_id(doc, LOST_74[entry["group"]])["name"])
        self.assertEqual(matrix, ui_replace.serialize({"include": [planned[g] for g in ("flow-full", "contrast", "flow-other")]}))
        self.assertNotIn('"group":"device"', matrix)  # device got its Mac at 11:07:50
        self.assertEqual(outcome.line, "UI_LOST_REPLACED flow-full contrast flow-other run 46866312711 attempt 1: GitHub "
                                       "gave no Mac (jobs 143411837300, 143411837357, 143411837416, \"was not acquired by "
                                       "Runner\"); replaced once in this run (job ui-replace)")
        # A read a minute until GitHub's cancel at 11:17:48, then one read of each lost job's annotations.
        jobs_path = "actions/runs/46866312711/attempts/1/jobs"
        self.assertEqual(github.paths(), [jobs_path] * 16 + [f"check-runs/{LOST_74[g]}/annotations"
                                                             for g in ("flow-full", "contrast", "flow-other")])
        self.assertEqual(api.calls, 19)

    def test_pr74_the_replacement_comes_minutes_after_githubs_cancel(self):
        # ERGEBNIS-Z28.md 4.3: the replacement at most 5 minutes after GitHub's cancel. ui-requeue.yml restarted the
        # run at 11:48:20, after the end of the whole run.
        github = GitHub(load(Z28, PR74), START_74)
        watch(github, plan_text(jobs_of(load(Z28, PR74))))
        decided = when(github.moment())
        self.assertLessEqual((decided - when("2026-12-02T11:17:48Z")).total_seconds(), ui_replace.POLL + 10)
        self.assertGreater((when("2026-12-02T11:48:20Z") - decided).total_seconds(), 29 * 60)

    def test_pr207_both_groups_lost_in_attempt_2_whenever_the_watch_began(self):
        # GitHub cancelled flow-full at 21:46:41 and contrast at 21:47:56. ui-watch reads once a minute, so its first
        # sight of the loss depends on the second it began; with SETTLE at 60 s two of these twelve left contrast behind.
        doc = load(Z28, PR207)
        text = plan_text(jobs_of(doc, 2))
        for second in range(0, 60, 5):
            with self.subTest(second=second):
                github = GitHub(doc, f"2026-12-22T21:23:{second:02d}Z")
                outcome, _ = watch(github, text, attempt=2)
                self.assertEqual(outcome.kind, ui_replace.COUNTED)
                self.assertEqual([entry["group"] for entry in outcome.entries], ["flow-full", "contrast"])
                self.assertIn("run 51168494683 attempt 2: GitHub gave no Mac (jobs 158045269218, 158045269219,", outcome.line)
                self.assertLess(github.moment(), "2026-12-22T21:49:00Z")  # device ran until 22:28:15, the run until 22:28:35

    def test_pr79_a_healthy_run_replaces_nothing(self):
        doc = load(Z28, PR79)
        github = GitHub(doc, START_79)
        outcome, api = watch(github, plan_text(jobs_of(doc)))
        self.assertEqual(outcome, ui_replace.Outcome((), "UI_LOST_NONE run 46889634897 attempt 1: every group of the job ui "
                                                         "got a Mac or ended with one (4 watched, 7 min)", ui_replace.NONE))
        self.assertEqual(ui_replace.outputs(outcome), (ui_replace.serialize(ui_evidence.matrix_of([])), 0))
        # Done once device had its Mac (13:33:05): eight reads, no annotation.
        self.assertEqual(github.paths(), ["actions/runs/46889634897/attempts/1/jobs"] * 8)
        self.assertLess(github.moment(), "2026-12-02T13:34:00Z")

    def test_pr75_a_build_without_a_mac_replaces_nothing(self):
        # The UI build got no Mac: ui-watch needs it green and does not run (test_workflows.py, ReplacementWiringTests).
        # Derived, in case it ran: no group of ui is listed (the matrix job was skipped, 143355525497), so none is
        # lost; at the time limit no replacement, and the run goes to ui-requeue.yml as before.
        doc = load(Z28, PR75)
        groups = tree_groups()
        text = json.dumps(ui_evidence.matrix_of([groups.matrix_entry(name, "05d60f85b3f8" + "0" * 52)
                                                 for name in ("flow-other", "device", "flow-full", "contrast")]),
                          separators=(",", ":"))
        github = GitHub(doc, "2026-12-02T09:26:50Z")
        outcome, api = watch(github, text)
        self.assertEqual(outcome.kind, ui_replace.UNCHECKED)
        self.assertEqual(outcome.entries, ())
        self.assertTrue(outcome.line.startswith("UI_REPLACE_UNCHECKED run 46848285102 attempt 1: no group went without a "
                                                "Mac in 72 min, still waiting for one: UI other flows"), outcome.line)
        self.assertEqual(api.calls, 72)  # one a minute for 72 minutes, within MAX_CALLS
        self.assertLessEqual(api.calls, ui_replace.MAX_CALLS)

    def test_a_run_cancelled_as_a_whole_replaces_nothing(self):
        # PR #55, 46472044986, cancelled by hand while four jobs waited for Macs: they look like jobs without a Mac
        # (no runner, no step), but their note says the run was cancelled. As read after the run.
        doc = load(REQUEUE, BY_HAND)
        github = GitHub(doc, "2026-11-30T18:16:40Z", replay=False)
        outcome, _ = watch(github, plan_text(jobs_of(doc)))
        self.assertEqual(outcome.kind, ui_replace.NONE)
        self.assertEqual(outcome.entries, ())
        self.assertIn("the run was cancelled as a whole (UI accessibility (small iPhone) [accessibility", outcome.line)
        self.assertIn('"The run was canceled by @fuxinger."', outcome.line)

    def test_an_outdated_state_replaces_nothing(self):
        # A newer push: ui-supersede.yml cancels the whole run, ui-watch with it, and ui-replace does not start
        # (!cancelled(), test_workflows.py). Derived, in case the watcher read the cancelled jobs first: PR #74's lost
        # jobs with the note ui-supersede.yml's cancel left on PR #53's jobs (46393323491).
        note = load(REQUEUE, SUPERSEDED)["answers"]["check-runs/141762173548/annotations"]
        self.assertEqual(note[0]["message"], "The run was canceled by @github-actions[bot].")
        doc = load(Z28, PR74)
        github = GitHub(doc, START_74, notes={job_id: [note] for job_id in LOST_74.values()})
        outcome, _ = watch(github, plan_text(jobs_of(doc)))
        self.assertEqual(outcome.kind, ui_replace.NONE)
        self.assertIn('the run was cancelled as a whole (UI full flow, video, atlas and library [flow-full', outcome.line)

    def test_a_red_test_is_never_replaced(self):
        # PR #53, 46456160253: contrast red in "Run UI tests" (it had a Mac and ran its steps). As read after the run.
        doc = load(REQUEUE, CONTRAST_RED)
        github = GitHub(doc, "2026-11-30T18:45:00Z", replay=False)
        outcome, _ = watch(github, plan_text(jobs_of(doc)))
        self.assertEqual(outcome.kind, ui_replace.NONE)
        self.assertEqual(outcome.entries, ())
        self.assertEqual(github.paths(), ["actions/runs/46456160253/attempts/1/jobs"])  # no annotation read


class WaveTests(unittest.TestCase):
    """One wave (rule 4): every group lost by then, once; GitHub's note may come late."""

    def test_groups_lost_a_moment_apart_go_in_one_wave(self):
        # Derived: GitHub ends flow-other 40 s after the other two (11:18:28 instead of 11:17:48).
        doc = derived_74(**{"flow-other": "2026-12-02T11:18:28Z"})
        outcome, _ = watch(GitHub(doc, START_74), plan_text(jobs_of(doc)))
        self.assertEqual(outcome.kind, ui_replace.COUNTED)
        self.assertEqual([entry["group"] for entry in outcome.entries], ["flow-full", "contrast", "flow-other"])
        self.assertNotIn("still waiting", outcome.line)

    def test_a_group_still_waiting_after_settle_is_left_to_ui_requeue(self):
        # Derived: flow-other waits longer (GitHub ends it at 11:30:00). After SETTLE seconds the two lost groups go;
        # flow-other is named, and if it is lost later, ui-requeue.yml restarts it after the run (no second wave).
        doc = derived_74(**{"flow-other": "2026-12-02T11:30:00Z"})
        github = GitHub(doc, START_74)
        outcome, _ = watch(github, plan_text(jobs_of(doc)))
        self.assertEqual([entry["group"] for entry in outcome.entries], ["flow-full", "contrast"])
        self.assertTrue(outcome.line.endswith("replaced once in this run (job ui-replace); still waiting for a Mac then, "
                                              "not replaced: UI other flows, purchase and search [flow-other app "
                                              "c6f6ade6a6e7 tests ff45243fad37]"), outcome.line)
        waited = (when(github.moment()) - when("2026-12-02T11:17:48Z")).total_seconds()
        self.assertLessEqual(waited, ui_replace.SETTLE + ui_replace.POLL + 10)  # three minutes; at most five (ERGEBNIS-Z28.md 4.3)

    def test_a_loss_after_70_minutes_is_still_seen(self):
        # GitHub's longest wait before "not acquired" seen so far: 70.6 min (46724749468). Derived: the three groups
        # of #74 lost after 70.6 min (12:13:23); the watcher (72 min) still replaces them.
        late = "2026-12-02T12:13:23Z"
        doc = derived_74(**{"flow-full": late, "contrast": late, "flow-other": late})
        github = GitHub(doc, START_74)
        outcome, api = watch(github, plan_text(jobs_of(doc)))
        self.assertEqual(outcome.kind, ui_replace.COUNTED)
        self.assertEqual(len(outcome.entries), 3)
        self.assertLessEqual(api.calls, ui_replace.MAX_CALLS)

    def test_githubs_note_a_minute_late(self):
        # Derived: GitHub writes "not acquired" a moment after it ended the jobs: the first read has no note.
        doc = load(Z28, PR74)
        notes = {job_id: [[], doc["answers"][f"check-runs/{job_id}/annotations"]] for job_id in LOST_74.values()}
        github = GitHub(doc, START_74, notes=notes)
        outcome, _ = watch(github, plan_text(jobs_of(doc)))
        self.assertEqual([entry["group"] for entry in outcome.entries], ["flow-full", "contrast", "flow-other"])
        self.assertEqual(sum(1 for path in github.paths() if path.startswith("check-runs/")), 6)

    def test_without_githubs_note_nothing_is_replaced(self):
        # Derived: the note never comes (NOTE_READS reads): no replacement; such a job is no loss for ui-requeue.yml
        # either (rule 1), it blocks there.
        doc = load(Z28, PR74)
        github = GitHub(doc, START_74, notes={job_id: [[]] for job_id in LOST_74.values()})
        outcome, _ = watch(github, plan_text(jobs_of(doc)))
        self.assertEqual(outcome.kind, ui_replace.NONE)
        self.assertIn("ended without a runner and without GitHub's note, not replaced: UI full flow", outcome.line)
        self.assertEqual(sum(1 for path in github.paths() if path.startswith("check-runs/")), 3 * ui_replace.NOTE_READS)

    def test_another_cancel_note_is_no_loss(self):
        # Derived: a note that is neither "not acquired" nor a cancel of the whole run ("The operation was canceled.").
        doc = load(Z28, PR74)
        other = [{"annotation_level": "failure", "title": "", "message": "The operation was canceled."}]
        github = GitHub(doc, START_74, notes={job_id: [other] for job_id in LOST_74.values()})
        outcome, _ = watch(github, plan_text(jobs_of(doc)))
        self.assertEqual((outcome.kind, outcome.entries), (ui_replace.NONE, ()))


class LimitTests(unittest.TestCase):
    """Rule 6: time, calls, the hour's budget and failed reads end the watch without a replacement, counted."""

    def test_the_hours_budget_is_kept_for_the_other_runs(self):
        doc = load(Z28, PR74)
        github = GitHub(doc, START_74, left=ui_replace.RESERVE + 1, spend=1)
        outcome, api = watch(github, plan_text(jobs_of(doc)))
        self.assertEqual(outcome.kind, ui_replace.UNCHECKED)
        self.assertEqual(outcome.line, f"UI_REPLACE_UNCHECKED run 46866312711 attempt 1: API budget ({ui_replace.RESERVE - 1} "
                                       "calls of the hour left, kept for the plans and verdicts of other runs); no "
                                       "replacement, a group without a Mac goes the old way (ui-requeue.yml after the run)")
        self.assertEqual(api.calls, 2)

    def test_at_most_max_calls(self):
        doc = load(Z28, PR74)
        outcome, api = watch(GitHub(doc, START_74), plan_text(jobs_of(doc)), max_calls=5)
        self.assertEqual(outcome.kind, ui_replace.UNCHECKED)
        self.assertIn("API budget (5 calls, the most for one run)", outcome.line)

    def test_failed_reads_in_a_row(self):
        doc = load(Z28, PR74)
        github = GitHub(doc, START_74, errors=ui_replace.GIVE_UP)
        outcome, _ = watch(github, plan_text(jobs_of(doc)))
        self.assertEqual(outcome.kind, ui_replace.UNCHECKED)
        self.assertIn("3 reads in a row failed (URLError: <urlopen error GitHub did not answer>)", outcome.line)

    def test_a_failed_read_or_two_are_read_again(self):
        doc = load(Z28, PR74)
        outcome, _ = watch(GitHub(doc, START_74, errors=ui_replace.GIVE_UP - 1), plan_text(jobs_of(doc)))
        self.assertEqual([entry["group"] for entry in outcome.entries], ["flow-full", "contrast", "flow-other"])

    def test_an_incomplete_job_list_is_no_answer(self):
        doc = load(Z28, PR74)
        doc["answers"]["actions/runs/46866312711/attempts/1/jobs"]["total_count"] = 101  # derived: a second page
        outcome, _ = watch(GitHub(doc, START_74, replay=False), plan_text(jobs_of(load(Z28, PR74))))
        self.assertEqual(outcome.kind, ui_replace.UNCHECKED)
        self.assertIn("the job list of this attempt is missing or incomplete", outcome.line)


class PlanTests(unittest.TestCase):
    """Rule 5: only the plan's own entries, found byte for byte in the plan's text."""

    def setUp(self):
        self.doc = load(Z28, PR74)
        self.matrix = json.loads(plan_text(jobs_of(self.doc)))

    def outcome(self, text):
        return watch(GitHub(self.doc, START_74), text)

    def test_an_entry_not_written_as_the_plan_writes_it_is_never_handed_on(self):
        for kind, text in (("spaces", json.dumps(self.matrix)), ("indented", json.dumps(self.matrix, indent=1))):
            with self.subTest(kind=kind):
                outcome, api = self.outcome(text)
                self.assertEqual((outcome.kind, outcome.entries, api.calls), (ui_replace.UNCHECKED, (), 0))
                self.assertIn("the plan's matrix is not readable (the entry of device is not written as the plan "
                              "writes it)", outcome.line)

    def test_the_plans_order_of_keys_is_kept(self):
        # The entry is written again in the order the plan wrote its keys (json keeps it), so it is found byte for
        # byte whatever that order: here sorted (derived; ui_evidence.plan writes ui_groups.matrix_entry's order).
        text = json.dumps(self.matrix, separators=(",", ":"), sort_keys=True)
        outcome, _ = self.outcome(text)
        self.assertEqual(len(outcome.entries), 3)
        for entry in outcome.entries:
            self.assertEqual(list(entry), sorted(entry))
            self.assertIn(ui_replace.serialize(entry), text)

    def test_no_matrix_no_replacement(self):
        for text, why in (("", "Expecting value"), ('{"include":"device"}', "the plan's matrix has no list of entries"),
                          ("[1]", "the plan's matrix has no list of entries")):
            with self.subTest(text=text):
                outcome, api = self.outcome(text)
                self.assertEqual((outcome.kind, api.calls), (ui_replace.UNCHECKED, 0))
                self.assertIn(why, outcome.line)

    def split(self):
        """The plan's two matrices since E30-121 (23.12.2026): contrast alone in ui-late, the others in ui."""
        entries = self.matrix["include"]
        return tuple(ui_replace.serialize(dict(self.matrix, include=[e for e in entries if (e["group"] == "contrast") is late]))
                     for late in (False, True))

    def test_a_late_group_without_a_mac_is_replaced_like_the_others(self):
        text, late = self.split()
        outcome, _ = watch(GitHub(self.doc, START_74), text, late=late)
        self.assertEqual(outcome.kind, ui_replace.COUNTED)
        self.assertEqual(sorted(entry["group"] for entry in outcome.entries), ["contrast", "flow-full", "flow-other"])
        for entry in outcome.entries:
            self.assertIn(ui_replace.serialize(entry), late if entry["group"] == "contrast" else text)
        # Without the late matrix contrast would stay lost, unseen (the red case of this test).
        outcome, _ = watch(GitHub(self.doc, START_74), text)
        self.assertEqual(sorted(entry["group"] for entry in outcome.entries), ["flow-full", "flow-other"])

    def test_no_late_group(self):
        # The plan's placeholder (or nothing, a run from before) changes nothing.
        text = ui_replace.serialize(self.matrix)
        before, _ = self.outcome(text)
        for late in ("", ui_replace.serialize(ui_evidence.matrix_of([]))):
            with self.subTest(late=late):
                self.assertEqual(watch(GitHub(self.doc, START_74), text, late=late)[0], before)

    def test_a_group_in_both_matrices(self):
        _, late = self.split()
        outcome, api = watch(GitHub(self.doc, START_74), ui_replace.serialize(self.matrix), late=late)
        self.assertEqual((outcome.kind, outcome.entries, api.calls), (ui_replace.UNCHECKED, (), 0))
        self.assertRegex(outcome.line, r"a group is in both matrices: UI [^\[]* \[contrast app ")

    def test_two_entries_with_one_job_name(self):
        twice = dict(self.matrix, include=self.matrix["include"] + self.matrix["include"][:1])
        outcome, _ = self.outcome(ui_replace.serialize(twice))
        self.assertEqual(outcome.kind, ui_replace.UNCHECKED)
        self.assertIn("two entries give the job name UI device conditions [device", outcome.line)

    def test_the_placeholder_has_no_group(self):
        outcome, api = self.outcome(ui_replace.serialize(ui_evidence.matrix_of([])))
        self.assertEqual(outcome, ui_replace.Outcome((), "UI_LOST_NONE run 46866312711 attempt 1: the plan gave the job ui "
                                                         "no group", ui_replace.NONE))
        self.assertEqual(api.calls, 0)

    def test_a_title_beyond_ascii_stays_byte_for_byte(self):
        # Derived: a title with "ö" and "„“": the plan writes them as \\u escapes (json.dumps), so does this script.
        entry = dict(self.matrix["include"][1], title="Größe „groß“")
        text = ui_replace.serialize(dict(self.matrix, include=[self.matrix["include"][0], entry] + self.matrix["include"][2:]))
        self.assertIn("Gr\\u00f6\\u00dfe \\u201egro\\u00df\\u201c", text)
        doc = copy.deepcopy(self.doc)
        job_by_id(doc, LOST_74["flow-full"])["name"] = ui_replace.job_name(entry)
        outcome, _ = watch(GitHub(doc, START_74), text)
        self.assertEqual(outcome.entries[0], entry)
        self.assertIn(ui_replace.serialize(outcome.entries[0]), text)
        self.assertIn(ui_replace.serialize(outcome.entries[0]), ui_replace.outputs(outcome)[0])


class ProofTests(unittest.TestCase):
    """The Mac proof by hand (ui.yml input replace_proof): the named group goes to ui-replace after one read of the
    run's jobs and one of a job's annotations, never counted as a real loss."""

    def test_the_proof_hands_on_its_group_after_two_reads(self):
        doc = load(Z28, PR74)
        text = plan_text(jobs_of(doc))
        github = GitHub(doc, START_74)
        outcome, api = watch(github, text, proof="contrast")
        self.assertEqual(outcome.kind, ui_replace.PROOF)
        self.assertEqual(outcome.entries, tuple(e for e in json.loads(text)["include"] if e["group"] == "contrast"))
        self.assertEqual(outcome.line, "UI_REPLACE_PROOF contrast run 46866312711 attempt 1: counted as without a Mac by "
                                       "hand (input replace_proof), not by GitHub; 10 jobs read, 0 annotation(s) of UI "
                                       "plan (which groups run) read")
        self.assertEqual(github.paths(), ["actions/runs/46866312711/attempts/1/jobs", "check-runs/143408517472/annotations"])
        self.assertEqual(ui_replace.outputs(outcome)[1], 1)

    def test_a_proof_without_its_group_or_without_reads_replaces_nothing(self):
        doc = load(Z28, PR79)
        only = json.dumps(ui_evidence.matrix_of([entry_of(job_by_id(doc, GREEN_79["contrast"])["name"])]),
                          separators=(",", ":"))
        outcome, api = watch(GitHub(doc, START_79), only, proof="device")
        self.assertEqual((outcome.kind, api.calls), (ui_replace.UNCHECKED, 0))
        self.assertIn("the proof's group device is not in the plan's matrix (contrast)", outcome.line)
        outcome, _ = watch(GitHub(doc, START_79, errors=1), only, proof="contrast")
        self.assertEqual((outcome.kind, outcome.entries), (ui_replace.UNCHECKED, ()))
        self.assertIn("the proof could not read the run (URLError", outcome.line)


class MainTests(unittest.TestCase):
    """The outputs ui-replace reads, the counted lines, and never red."""

    def main(self, doc, start, text, **env):
        github = GitHub(doc, start)
        with tempfile.TemporaryDirectory() as folder:
            output, summary = os.path.join(folder, "output"), os.path.join(folder, "summary.md")
            environ = {"GITHUB_RUN_ID": str(github.run_id), "GITHUB_RUN_ATTEMPT": "1", "PLAN_MATRIX": text,
                       "GITHUB_OUTPUT": output, "GITHUB_STEP_SUMMARY": summary, **env}
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                status = ui_replace.main(environ, github.get, github.clock, github.sleep)
            with open(output, encoding="utf-8") as f:
                written = f.read()
            with open(summary, encoding="utf-8") as f:
                summed = f.read()
        return status, out.getvalue().splitlines(), written, summed

    def test_a_replacement_is_counted_in_the_log_the_summary_and_a_warning(self):
        doc = load(Z28, PR74)
        text = plan_text(jobs_of(doc))
        status, lines, written, summary = self.main(doc, START_74, text)
        self.assertEqual(status, 0)
        line = lines[0]
        self.assertTrue(line.startswith("UI_LOST_REPLACED flow-full contrast flow-other run 46866312711 attempt 1: "), line)
        self.assertTrue(line.endswith(" (19 API calls, 4000 of the hour left)"), line)
        self.assertEqual(lines[1:], [earlier_attempts.command("warning", "UI groups without a Mac replaced (counted)", line)])
        planned = {entry["group"]: entry for entry in json.loads(text)["include"]}
        matrix = ui_replace.serialize({"include": [planned[g] for g in ("flow-full", "contrast", "flow-other")]})
        self.assertEqual(written, f"matrix={matrix}\ncount=3\n")
        self.assertEqual(summary, f"### UI groups without a Mac (Z28)\n\n{line}\n")

    def test_no_replacement_gives_the_placeholder_and_count_0(self):
        doc = load(Z28, PR79)
        status, lines, written, _ = self.main(doc, START_79, plan_text(jobs_of(doc)))
        self.assertEqual(status, 0)
        self.assertEqual(len(lines), 1)  # no warning for a healthy run
        self.assertTrue(lines[0].startswith("UI_LOST_NONE run 46889634897 attempt 1: every group"), lines[0])
        self.assertEqual(written, f"matrix={ui_replace.serialize(ui_replace.PLACEHOLDER)}\ncount=0\n")

    def test_never_red(self):
        doc = load(Z28, PR74)
        status, lines, written, _ = self.main(doc, START_74, plan_text(jobs_of(doc)), GITHUB_RUN_ID="not a number")
        self.assertEqual(status, 0)
        self.assertTrue(lines[0].startswith("UI_REPLACE_UNCHECKED run not a number attempt 1: failed (ValueError: "), lines[0])
        self.assertTrue(lines[1].startswith("::warning title=UI replacement (counted)::UI_REPLACE_UNCHECKED"), lines[1])
        self.assertEqual(written, f"matrix={ui_replace.serialize(ui_replace.PLACEHOLDER)}\ncount=0\n")
        status, lines, written, _ = self.main(doc, START_74, "")
        self.assertEqual((status, written), (0, f"matrix={ui_replace.serialize(ui_replace.PLACEHOLDER)}\ncount=0\n"))

    def test_the_proof_is_a_warning_too(self):
        doc = load(Z28, PR74)
        status, lines, written, _ = self.main(doc, START_74, plan_text(jobs_of(doc)), UI_REPLACE_PROOF="contrast")
        self.assertEqual(status, 0)
        self.assertTrue(lines[0].startswith("UI_REPLACE_PROOF contrast run 46866312711 attempt 1: "), lines[0])
        self.assertTrue(lines[1].startswith("::warning title=UI replacement (counted)::UI_REPLACE_PROOF contrast"), lines[1])
        self.assertTrue(written.endswith("\ncount=1\n"), written)


class QueueTests(unittest.TestCase):
    """The Mac queue (mac_queue.waiting, A100) between GitHub's cancel and the replacement: PR #74's run still waits
    for Macs then, so no later full run takes the ones its replacement needs (ERGEBNIS-Z28.md 4.1; the cap of 3 Macs
    is gone, E30-32: no cap logic here). Its jobs as GitHub listed them at each moment, with ui-watch and the
    replacement derived (they did not exist on 2.12.)."""

    WATCH_END = "2026-12-02T11:18:20Z"

    def jobs(self, moment, watch="running", replaced=False):
        doc = load(Z28, PR74)
        listed = [job for job in (job_at(job, moment) for job in jobs_of(doc)["jobs"]) if job]
        if watch == "running":
            listed.append(watcher(46866312711, "2026-12-02T11:02:55Z", None))
        elif watch:
            listed.append(watcher(46866312711, "2026-12-02T11:02:55Z", self.WATCH_END, watch))
        if replaced:
            healthy = load(Z28, PR79)
            for n, (group, job_id) in enumerate(LOST_74.items()):
                job = replacement(job_by_id(doc, job_id), job_by_id(healthy, GREEN_79[group]), "2026-12-02T11:19:30Z",
                                  143420000001 + n)
                job["created_at"] = "2026-12-02T11:18:21Z"
                listed.append(job_at(job, moment))
        return listed

    def waiting(self, moment, **kw):
        return mac_queue.waiting(self.jobs(moment, **kw), when(moment))

    def test_after_githubs_cancel_the_run_waits_for_its_replacement(self):
        held = ("UI full flow, video, atlas and library [flow-full app c6f6ade6a6e7 tests d6d3c955aeb5] got no Mac, its "
                "replacement follows (UI groups without a Mac (replace once, Z28))")
        self.assertEqual(self.waiting("2026-12-02T11:17:50Z"), held)
        # ui-watch ended a moment ago and GitHub has not listed ui-replace yet: still waiting.
        self.assertEqual(self.waiting("2026-12-02T11:18:30Z", watch="success"), held)
        # Listed: its jobs wait for Macs like any group (three, beside device: four groups at once).
        self.assertEqual(self.waiting("2026-12-02T11:18:50Z", watch="success", replaced=True), "3 Mac job(s) not started")
        # They have their Macs: the run asks for none any more.
        self.assertEqual(self.waiting("2026-12-02T11:20:00Z", watch="success", replaced=True), "")

    def test_no_replacement_holds_nothing(self):
        # As GitHub answered (no ui-watch on 2.12.): the run waited for nothing between the cancel and its end.
        self.assertEqual(self.waiting("2026-12-02T11:17:50Z", watch=None), "")
        # ui-watch skipped (a draft, the switch off, TestFlight) or ended without a replacement SETTLE ago.
        self.assertEqual(self.waiting("2026-12-02T11:17:50Z", watch="skipped"), "")
        self.assertEqual(self.waiting("2026-12-02T11:30:00Z", watch="success"), "")
        self.assertEqual(self.waiting("2026-12-02T11:30:00Z", watch="failure"), "")


class ConstantsTests(unittest.TestCase):
    """What ui_replace.py shares with ui.yml, requeue_no_runner.py, mac_queue.py, ui_evidence.py and
    earlier_attempts.py: a rename on one side would switch the replacement off or let it hide a red."""

    def setUp(self):
        with open(os.path.join(ROOT, ".github", "workflows", "ui.yml"), encoding="utf-8") as f:
            self.ui = f.read()

    def test_names_in_ui_yml(self):
        self.assertIn("\n  ui-watch:\n", self.ui)
        self.assertIn(f"\n    name: {ui_replace.WATCH_JOB}\n", self.ui)
        self.assertIn(f"\n      - name: {ui_replace.WATCH_STEP}\n", self.ui)
        self.assertIn("run: python3 .github/scripts/ui_replace.py\n", self.ui)
        self.assertIn(f"\n  {ui_replace.REPLACE_JOB}:\n", self.ui)
        self.assertIn(f"vars.{ui_replace.SWITCH} != 'off'", self.ui)
        # The artifacts of a group job: its test output, its results, its retry record (two tries) and its Kurzbefund.
        self.assertEqual(self.ui.count(f"${{{{ github.job == '{ui_replace.REPLACE_JOB}' && '{ui_replace.ARTIFACT_SUFFIX}' "
                                       "|| '' }}"), 5 + 4)  # the groups' own steps; the job kept (A186) has four of them
        self.assertEqual(ui_replace.WATCH_JOB, mac_queue.REPLACE_WATCH)

    def test_the_same_signs_as_the_restart(self):
        self.assertEqual(ui_replace.NOT_ACQUIRED, requeue_no_runner.NOT_ACQUIRED)
        self.assertIn(ui_replace.NOT_ACQUIRED, NOTE)
        self.assertEqual(ui_replace.WHOLE_RUN_CANCELLED, requeue_no_runner.WHOLE_RUN_CANCELLED)
        self.assertEqual(ui_replace.RED, requeue_no_runner.RED)
        self.assertIn(ui_replace.WATCH_JOB, requeue_no_runner.WATCHED[".github/workflows/ui.yml"].verdicts)
        self.assertTrue(earlier_attempts.is_machinery(ui_replace.WATCH_STEP))
        self.assertEqual(ui_replace.PLACEHOLDER, ui_evidence.matrix_of([]))
        self.assertEqual(ui_replace.ARTIFACT_SUFFIX, ui_evidence.REPLACEMENT_SUFFIX)
        self.assertEqual(ui_replace.RESERVE, mac_queue.RESERVE)
        # Every real job of the fixtures: the same view of "ran a step" and "lost" as the restart and the queue.
        jobs = [job for folder, name in ((Z28, PR74), (Z28, PR75), (Z28, PR79), (REQUEUE, BY_HAND), (REQUEUE, SUPERSEDED),
                                         (REQUEUE, CONTRAST_RED)) for job in jobs_of(load(folder, name))["jobs"]]
        for job in jobs:
            with self.subTest(job=job["id"]):
                self.assertEqual(ui_replace.ran_a_step(job), requeue_no_runner.ran_a_step(job))
                if mac_queue.is_group(job):
                    self.assertEqual(ui_replace.lost_leg(job), mac_queue.lost_group(job))
        self.assertEqual(sorted(job["id"] for job in jobs if ui_replace.lost_leg(job) and mac_queue.is_group(job)),
                         sorted([*LOST_74.values(), 142051209904, 142051209975, 142051210047]))

    def test_the_numbers(self):
        # Longer than GitHub's longest wait before "not acquired" seen (70.6 min, 46724749468); one read a minute
        # and the annotations of every group of a full run (ui_evidence.MAC_GROUPS) up to NOTE_READS times fit.
        self.assertGreater(ui_replace.LIMIT, 70.6 * 60)
        self.assertGreaterEqual(ui_replace.MAX_CALLS, ui_replace.LIMIT // ui_replace.POLL + 1
                                + ui_evidence.MAC_GROUPS * ui_replace.NOTE_READS)
        # The hour's budget (1,000 calls of the job token) is shared: the watcher is a small part of it.
        self.assertLessEqual(ui_replace.MAX_CALLS, 100)
        self.assertLessEqual(ui_replace.SETTLE, 2 * ui_replace.POLL)

    def test_the_replacement_is_documented(self):
        # CLAUDE.md: a new automatic repeat needs a dated decision and its row in "Erlaubte Wiederholungen"
        # (docs/TESTFLIGHT.md); the section names the lines to count and the code's numbers.
        with open(os.path.join(ROOT, "docs", "TESTFLIGHT.md"), encoding="utf-8") as f:
            docs = f.read()
        rows = [line for line in docs.splitlines() if line.startswith("| Kein Mac zugeteilt ")]
        self.assertEqual(len(rows), 1)
        for word in ("E30-30", ui_replace.REPLACE_JOB, ui_replace.COUNTED, "ui-requeue.yml", requeue_no_runner.COUNTED):
            with self.subTest(row=word):
                self.assertIn(word, rows[0])
        section = docs.split("\n## Jobs ohne Mac (Z28, 30.11.2026)\n", 1)[1].split("\n## ", 1)[0]
        self.assertIn("\n### Ersatz im selben Lauf (Fuchs 2.12.2026, 15:26", section)
        for word in (ui_replace.WATCH_JOB, ui_replace.COUNTED, ui_replace.NONE, ui_replace.UNCHECKED, ui_replace.PROOF,
                     f"`{ui_replace.SWITCH}`", "`replace_proof`", f"{ui_replace.LIMIT // 60} Minuten",
                     f"{ui_replace.MAX_CALLS}-mal", f"{ui_replace.RESERVE} Abfragen", f"{ui_replace.SETTLE} Sekunden"):
            with self.subTest(section=word):
                self.assertIn(word, section)


if __name__ == "__main__":
    unittest.main()
