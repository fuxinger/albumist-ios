"""mac_queue.py against real answers of GitHub's REST API (A100 step 2; CLAUDE.md rule 9 and the checklist of
the build pipeline: green and red case against saved real output, time limit, no Mac, two runs at once,
documentation, Dependabot and fork pull requests, missing token, calls of the API).

Fixtures (fixtures/a100-queue), saved from the REST API and cut down to what the queue reads and what tells the
runs apart:
- live-0013: the active runs and their jobs at 2.12.2026 00:13 UTC, saved live by the A72 strand (a72-rest,
  snapshot-0013): full run 46770836406 (PR #68) on five Macs, full run 46775196128 (PR #70) waiting with its
  UI build and core-macos queued, Mac proof 46776625541 queued, CI 46775073204 (push to main) in its Linux jobs,
  the conductor (one run, one "pending" for its concurrency group). Jobs without steps; no pull requests saved
  (PULLS_0013: #70 and #68 were open then, evening-pulls).
- live-0233: the active runs at 2.12.2026 02:33 UTC, saved live for this test: the nightly run 46792965880
  (started by the conductor, a bot) on a Mac, the conductor; the open pull requests (#70, #66, Dependabot's #32).
- evening-*: every run of a Mac workflow (and of the conductor) active between 1.12. 19:30 and 2.12. 01:00 UTC
  with its jobs, as GitHub listed them at the end, and the pull requests #66-#70. `evening` replays the answers
  GitHub gave at a moment: a run is listed from its creation to its last update, a job from its creation,
  queued until it started (a job that never got a runner: until it ended), then running until it ended; the
  steps of a plan job alike. A run whose first job came more than PENDING seconds after it waited until then
  for its concurrency group (an older run of the same pull request was still being cancelled): "pending",
  which the queue does not read (as the conductor's waiting run in live-0013). Not in the data: the first
  attempt of the two runs that ui-requeue.yml re-ran (46724749468, 46725039833; they are left out before their
  second attempt) and the draft state of a pull request at a moment: the replay takes it from its newest UI run
  then (a smoke test: draft).
- same-second-h6mv71: two runs of PR #53 created in the same second (09:41:07, 30.11.), the draft's smoke test
  46392863761 and the full run 46392864115 of the same commit.
- docs-only-46559118344: a pull request with documentation only (step "Plan the UI groups" skipped, no Mac).
- dependabot-46270767735: a Dependabot pull request's UI run (no plan, no Mac).
What GitHub never gave so far (a pull request from a fork, two full runs in the same second, an unreadable
answer, a time limit) is one of these with one field changed; each test says which.

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import datetime as dt
import glob
import io
import json
import os
import re
import sys
import tempfile
import unittest
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import flaky_history  # noqa: E402
import mac_queue  # noqa: E402
import ui_evidence  # noqa: E402

ROOT = os.path.join(HERE, "..", "..", "..")
FIXTURES = os.path.join(HERE, "fixtures", "a100-queue")
REPO = "fuxinger/albumist-ios"
NEW = 99000000000  # a run that is not in the data: created at the moment of the test, after every real one
PENDING = 20  # seconds from a run's creation to its first job above which it waited for its concurrency group


def load(*name):
    with open(os.path.join(FIXTURES, *name), encoding="utf-8") as f:
        return json.load(f)


def when(text):
    return dt.datetime.fromisoformat(text.replace("Z", "+00:00"))


def iso(moment):
    return moment.strftime("%Y-%m-%dT%H:%M:%SZ")


EVENING_RUNS = load("evening-runs.json")["workflow_runs"]
EVENING_JOBS = {int(run_id): jobs for run_id, jobs in load("evening-jobs.json").items()}
EVENING_PULLS = load("evening-pulls.json")


def new_run(moment, branch="claude/project-thread-new", **change):
    """A full run of a ready pull request created at `moment` (not in the data)."""
    run = {"id": NEW, "name": "UI flow", "path": ".github/workflows/ui.yml", "event": "pull_request",
           "status": "in_progress", "conclusion": None, "created_at": moment, "run_started_at": moment,
           "updated_at": moment, "run_attempt": 1, "head_branch": branch, "actor": {"login": "fuxinger"},
           "triggering_actor": {"login": "fuxinger"}, "head_repository": {"full_name": REPO}, "pull_requests": []}
    run.update(change)
    return run


def new_pull(branch="claude/project-thread-new", number=99, draft=False):
    return {"number": number, "draft": draft, "user": {"login": "fuxinger"},
            "head": {"ref": branch, "repo": {"full_name": REPO}}}


PULLS_0013 = (new_pull("claude/project-thread-i7kexo", 70), new_pull("claude/project-thread-2orksx", 68))


def step_at(step, moment):
    if step.get("completed_at") and step["completed_at"] <= moment:
        return step
    if step.get("started_at") and step["started_at"] <= moment:
        return dict(step, status="in_progress", conclusion=None, completed_at=None)
    return dict(step, status="pending", conclusion=None, started_at=None, completed_at=None)


def job_at(job, moment):
    """The job as GitHub listed it at `moment`, or None before it was created. A queued job has its creation
    as its start (as in live-0013)."""
    if job["created_at"] > moment:
        return None
    out = dict(job)
    if not (job.get("completed_at") and job["completed_at"] <= moment):
        if job.get("runner_name") and job.get("started_at") and job["started_at"] <= moment:
            out.update(status="in_progress", conclusion=None, completed_at=None)
        else:
            out.update(status="queued", conclusion=None, completed_at=None, started_at=job["created_at"])
    if "steps" in job:
        out["steps"] = [step_at(step, moment) for step in job["steps"]]
    return out


def known(run, moment):
    """Created by `moment`, and not a run whose first attempt (not in the data) ran then."""
    return run["created_at"] <= moment and not (run["run_attempt"] > 1 and run["run_started_at"] > moment)


def replay(saved_runs, saved_jobs, saved_pulls=(), extra=(), more_pulls=()):
    """answers(moment) -> (runs, jobs, open pull requests) as GitHub listed them at `moment` (module docstring).
    `extra`: runs not in the data (listed as running from their creation); `more_pulls`: their pull requests."""

    def smoke(run_id):
        return any(job["name"] == "UI verdict (smoke)" or "[smoke app " in job["name"] for job in saved_jobs.get(run_id, []))

    def answers(moment):
        runs, jobs = [], {}
        for run in list(saved_runs) + list(extra):
            if not known(run, moment) or (run["updated_at"] <= moment and run in saved_runs):
                continue
            listed = [job for job in (job_at(job, moment) for job in saved_jobs.get(run["id"], [])) if job]
            if run in saved_runs:
                first = min((job["created_at"] for job in saved_jobs.get(run["id"], [])), default=None)
                if (first and run["run_attempt"] == 1 and moment < first
                        and (when(first) - when(run["created_at"])).total_seconds() > PENDING):
                    status = "pending"
                else:
                    status = "in_progress" if any(job["status"] == "in_progress" for job in listed) else "queued"
                run = dict(run, status=status, conclusion=None)
            runs.append(run)
            jobs[run["id"]] = listed
        pulls = list(more_pulls)
        for pull in saved_pulls:
            if pull["created_at"] <= moment and not (pull["closed_at"] and pull["closed_at"] <= moment):
                mine = [run for run in saved_runs if run["head_branch"] == pull["head"]["ref"] and run["event"] == "pull_request"
                        and run["path"].endswith("/ui.yml") and pull["created_at"] <= run["created_at"] and known(run, moment)]
                newest = max(mine, key=mac_queue.order) if mine else None
                pulls.append(dict(pull, draft=bool(newest and smoke(newest["id"]))))
        return runs, jobs, pulls

    return answers


def evening(moment, extra=(), more_pulls=()):
    """(runs, jobs, open pull requests) as GitHub answered at `moment` on the evening of 1.12."""
    return replay(EVENING_RUNS, EVENING_JOBS, EVENING_PULLS, extra, more_pulls)(moment)


def saved(name, pulls=(), extra=()):
    """The answers of a fixture with "workflow_runs" and "jobs" (docs-only, same-second), replayed."""
    data = load(name)
    return replay(data["workflow_runs"], {int(k): v for k, v in data["jobs"].items()}, (), extra, pulls)


class GitHub:
    """GitHub's REST API from saved answers, as mac_queue.Api calls it: get(path, query) -> (answer, calls left).
    `answers(moment)` gives (runs, jobs, pulls); the clock starts at `start` and moves only when slept."""

    def __init__(self, answers, start, left=None, fail=None):
        self.answers, self.moment, self.left, self.fail = answers, when(start), left, fail
        self.begin, self.paths, self.looks, self.queries = self.moment, [], [], []

    def now(self):
        return self.moment

    def clock(self):
        return (self.moment - self.begin).total_seconds()

    def sleep(self, seconds):
        self.looks.append(len(self.paths))
        self.moment += dt.timedelta(seconds=seconds)

    def __call__(self, path, query):
        self.paths.append(path)
        self.queries.append(query.get("status", ""))
        if self.fail and len(self.paths) > self.fail[0]:
            raise self.fail[1]
        runs, jobs, pulls = self.answers(iso(self.moment))
        page = query.get("page", 1)
        if path == "actions/runs":
            listed = [run for run in runs if run["status"] == query["status"]]
            return {"total_count": len(listed), "workflow_runs": listed[(page - 1) * 100:page * 100]}, self.left
        found = re.fullmatch(r"actions/runs/(\d+)/jobs", path)
        if found:
            listed = jobs.get(int(found.group(1)), [])
            return {"total_count": len(listed), "jobs": listed[(page - 1) * 100:page * 100]}, self.left
        found = re.fullmatch(r"actions/runs/(\d+)", path)
        if found:
            return next(run for run in runs if run["id"] == int(found.group(1))), self.left
        if path == "pulls":
            return pulls[(page - 1) * 100:page * 100], self.left
        raise AssertionError(f"unexpected call {path}")

    def calls_per_look(self):
        marks = [0] + self.looks + [len(self.paths)]
        return [later - earlier for earlier, later in zip(marks, marks[1:])]


def live(folder, extra=(), pulls=None):
    """The answers of a live snapshot (live-0013, live-0233), the same at every moment."""
    names = os.listdir(os.path.join(FIXTURES, folder))
    runs = []
    for name in sorted(names):
        if name.startswith("runs-"):
            runs += load(folder, name)["workflow_runs"]
    jobs = {int(name[5:-5]): load(folder, name)["jobs"] for name in names if name.startswith("jobs-")}
    if pulls is None:
        pulls = load(folder, "pulls-open.json") if "pulls-open.json" in names else []
    runs += list(extra)
    return lambda moment: (runs, jobs, list(pulls))


def decide(github, own, **kwargs):
    queue = mac_queue.Queue(mac_queue.Api(github), REPO, own, github.now)
    log, summary = mac_queue.decide(queue, sleep=github.sleep, clock=github.clock, **kwargs)
    return "\n".join(log), "\n".join(summary), queue


def look(github, own):
    """One full look: [(run id, why)] of the runs ahead, and the queue."""
    queue = mac_queue.Queue(mac_queue.Api(github), REPO, own, github.now)
    return [(run["id"], why) for run, why, _, _ in queue.scan()], queue


class InTurnTests(unittest.TestCase):
    def test_no_other_full_run_lets_the_run_go_at_once_with_all_macs(self):
        # live-0233: the nightly run (started by the conductor, a bot) holds a Mac; it is not ahead (it gives way to
        # the day's runs anyway, A72).
        moment = "2026-12-02T02:34:00Z"
        github = GitHub(live("live-0233", [new_run(moment)]), moment)
        log, summary, queue = decide(github, NEW)
        self.assertIn("MAC_QUEUE place 1: no earlier full run waits for Macs", log)
        self.assertIn("MAC_QUEUE go after 0 min: no earlier full run waits for Macs\nMAC_QUEUE all 5 Macs (4 groups at once)\n",
                      log)
        self.assertEqual(queue.kinds[46792965880], "night")
        self.assertEqual(github.looks, [])  # never slept
        self.assertTrue(summary.startswith("### Mac queue: went after 0 min, all 5 Macs (4 groups at once)"))
        # Three lists of active runs (running, queued, running again: K2) and the night run's jobs; no pull request
        # is read without another one's run.
        self.assertEqual(github.paths, ["actions/runs"] * 3 + ["actions/runs/46792965880/jobs"])
        self.assertEqual([status for status in github.queries if status],
                         ["in_progress", "queued", "in_progress"])
        self.assertIn("MAC_QUEUE_API_CALLS 4", log)

    def test_an_earlier_full_run_with_mac_jobs_not_started_holds_the_run_back(self):
        # live-0013: 46775196128 (PR #70) has its UI build and core-macos queued, so a full run created after it
        # waits; 46770836406 has started every Mac job it asks for (four groups and core-macos), so it is not ahead.
        moment = "2026-12-02T00:13:30Z"
        github = GitHub(live("live-0013", [new_run(moment)], PULLS_0013), moment)
        ahead, queue = look(github, NEW)
        self.assertEqual(ahead, [(46775196128, "2 Mac job(s) not started")])
        self.assertEqual(mac_queue.waiting(queue.jobs[46770836406], github.now()), "")
        self.assertEqual(mac_queue.holding(queue.jobs[46770836406]), 5)
        # The Mac proof and CI are never ahead, also when they are older and wait for a Mac.
        self.assertEqual((queue.kinds[46776625541], queue.kinds[46775073204]), ("mac-proof", "ci"))

    def test_the_run_ahead_has_every_mac_it_asks_for_then_this_one_goes(self):
        # live-0013 from the side of 46775196128 itself: the only earlier full run (46770836406) has all its Macs,
        # so it goes at once, with all five Macs although the Mac proof 46776625541 waits for one (until E30-32 it
        # took three then; now the proof takes the next free Mac). CI's Mac job is not listed yet.
        github = GitHub(live("live-0013", pulls=PULLS_0013), "2026-12-02T00:13:30Z")
        log, summary, _ = decide(github, 46775196128)
        self.assertIn("MAC_QUEUE place 1", log)
        self.assertIn("MAC_QUEUE go after 0 min: no earlier full run waits for Macs\n", log)
        for other in ("46770836406", "46775073204", "46776625541", "important", "at most"):
            self.assertNotIn(other, log)
        self.assertTrue(summary.startswith("### Mac queue: went after 0 min, all 5 Macs (4 groups at once)"))

    def test_a_run_that_starts_between_the_lists_is_seen(self):
        # Second review, K2: a run changes its status both ways (live-0013: 46775196128 is "queued" while its Linux
        # core tests run). Here its UI build and core-macos get their Macs between the first two lists (queued ->
        # running): with two lists it was in neither and a later run passed it; the third list has it, and it still
        # waits (its UI build runs, its groups follow).
        moment = "2026-12-02T00:13:30Z"
        base, started = live("live-0013", [new_run(moment)], PULLS_0013), []

        def answers(at):
            runs, jobs, pulls = base(at)
            if not started:
                return runs, jobs, pulls
            jobs = dict(jobs)
            jobs[46775196128] = [dict(job, status="in_progress", started_at="2026-12-02T00:13:31Z")
                                 if job["name"].startswith(("UI build", "Core and app")) else job for job in jobs[46775196128]]
            return [dict(run, status="in_progress") if run["id"] == 46775196128 else run for run in runs], jobs, pulls

        github = GitHub(answers, moment)
        self.assertEqual(next(run for run in base(moment)[0] if run["id"] == 46775196128)["status"], "queued")

        def flip(path, query):
            answer = github(path, query)
            if path == "actions/runs" and query.get("status") == "in_progress":
                started.append(True)  # the run gets its Macs right after the first list
            return answer
        queue = mac_queue.Queue(mac_queue.Api(flip), REPO, NEW, github.now)
        self.assertEqual([(run["id"], why) for run, why, _, _ in queue.scan()],
                         [(46775196128, "UI build running, its groups follow")])

    def test_the_evening_of_1_12_in_turn(self):
        # 46752856472 (PR #67, created 21:48:01) in the queue from 21:50 (its plan ran until 21:50:31, so the step
        # would have started half a minute later; in the data its Mac jobs were let go at 21:50:34): ahead are the
        # full runs 46748528487 (PR #69, groups queued) and 46750177768 (PR #66); not the draft's smoke test
        # 46749588777 (PR #68) nor the smoke test 46748511165 of #69's commit (its full run followed). It goes once
        # both have every Mac they ask for: when 46748528487's last group started (22:28:25 in the data).
        github = GitHub(evening, "2026-12-01T21:50:00Z")
        log, summary, queue = decide(github, 46752856472)
        self.assertRegex(log, r"MAC_QUEUE place 3: 2 earlier full run\(s\) wait for Macs: run 46748528487 .*: "
                              r"4 Mac job\(s\) not started; run 46750177768 .*: 1 Mac job\(s\) not started")
        went = github.moment
        self.assertEqual(iso(went), "2026-12-01T22:29:00Z")
        self.assertIn("MAC_QUEUE go after 39 min: no earlier full run waits for Macs any more", log)
        last_group = max(job["started_at"] for job in EVENING_JOBS[46748528487] if mac_queue.is_group(job))
        self.assertEqual(last_group, "2026-12-01T22:28:25Z")
        self.assertLess(last_group, iso(went))
        self.assertLessEqual((went - when(last_group)).total_seconds(), mac_queue.POLL)
        # All five Macs, although CI's Mac job of the draft #68 waited for one then (21:40:58 to 22:53:27): until
        # E30-32 this was the one full run of the evening under the cap (three Macs).
        self.assertIn("MAC_QUEUE all 5 Macs (4 groups at once)\n", log)
        self.assertNotIn("46749588562", log)
        _, first = look(GitHub(evening, "2026-12-01T21:50:00Z"), 46752856472)
        self.assertEqual((first.kinds[46749588777], first.kinds[46748511165]), ("smoke", "superseded"))

    def test_testflight_is_a_full_run_ahead(self):
        # 19:45: TestFlight 46716566715 (small gate, created 18:35) waits for a Mac for one of its jobs, so a full
        # run created now waits behind it, as behind the full run 46725039833 of PR #66. 20:40: it holds a Mac and
        # waits for none: not ahead.
        moment = "2026-12-01T19:45:00Z"
        ahead, queue = look(GitHub(lambda at: evening(at, [new_run(moment)]), moment), NEW)
        self.assertEqual(ahead, [(46716566715, "1 Mac job(s) not started"), (46725039833, "1 Mac job(s) not started")])
        self.assertEqual(queue.kinds[46716566715], "testflight")
        moment = "2026-12-01T20:40:00Z"
        github = GitHub(lambda at: evening(at, [new_run(moment)]), moment)
        ahead, queue = look(github, NEW)
        self.assertNotIn(46716566715, [run_id for run_id, _ in ahead])

    def test_order_is_the_creation_then_the_id_and_never_both_ways(self):
        # Every full run active on the evening of 1.12. (every 5 minutes, 19:30-01:00) seen from each other: a run
        # is ahead of another only when it was created before it, and never two runs ahead of each other.
        moment, pairs = when("2026-12-01T19:30:00Z"), 0
        while moment <= when("2026-12-02T01:00:00Z"):
            github = GitHub(evening, iso(moment))
            runs, _, _ = evening(iso(moment))
            full = [run for run in runs if run["path"].endswith("/ui.yml") and run["event"] == "pull_request"]
            ahead_of = {run["id"]: {run_id for run_id, _ in look(github, run["id"])[0]} for run in full}
            for run in full:
                for other in ahead_of[run["id"]]:
                    pairs += 1
                    self.assertLess(mac_queue.order(next(r for r in runs if r["id"] == other)), mac_queue.order(run))
                    self.assertNotIn(run["id"], ahead_of.get(other, set()))
            moment += dt.timedelta(minutes=5)
        self.assertGreater(pairs, 20)
        # The same second (PR #53, 30.11. 09:41:07): the newer of two runs of one branch is the higher id, so the
        # draft's smoke test 46392863761 counts as replaced by the full run 46392864115 of the same commit.
        runs = load("same-second-h6mv71.json")["workflow_runs"]
        self.assertEqual(runs[0]["created_at"], runs[1]["created_at"])
        self.assertEqual(mac_queue.superseded(runs), {46392863761})
        # Two full runs of different pull requests in the same second (not seen yet: 46750177768 created as late
        # as 46752856472): the lower id goes first, the other waits for it.
        late = next(run for run in EVENING_RUNS if run["id"] == 46752856472)
        moment = "2026-12-01T21:50:00Z"
        same = [dict(run, created_at=late["created_at"]) if run["id"] == 46750177768 else run for run in EVENING_RUNS]
        answers = replay(same, EVENING_JOBS, EVENING_PULLS)
        first = [run_id for run_id, _ in look(GitHub(answers, moment), 46750177768)[0]]
        second = [run_id for run_id, _ in look(GitHub(answers, moment), 46752856472)[0]]
        self.assertNotIn(46752856472, first)
        self.assertIn(46750177768, second)

    def test_two_runs_in_the_queue_at_once(self):
        # 21:35:00: 46750177768 (PR #66, created 21:33:31, its plan from 21:34:36) and a new full run created now
        # both look: the new run waits for it and for 46748528487 (PR #69, its UI build running); 46750177768
        # waits only for 46748528487, never for the new run.
        moment = "2026-12-01T21:35:00Z"
        answers = lambda at: evening(at, [new_run(moment)])  # noqa: E731
        older = [run_id for run_id, _ in look(GitHub(answers, moment), 46750177768)[0]]
        newer = look(GitHub(answers, moment), NEW)[0]
        self.assertEqual(older, [46748528487])
        self.assertEqual(newer, [(46748528487, "UI build running, its groups follow"),
                                 (46750177768, "UI plan (which groups run) running")])


class NoFullRunTests(unittest.TestCase):
    """Who is never waited for: module docstring of mac_queue.py, 1."""

    def test_a_replaced_or_cancelled_run_does_not_count(self):
        # 30.11. 09:43:00, PR #53 just marked ready: the draft's smoke test 46392863761 and the full run 46392864115
        # of the same commit, created in the same second, both wait for a Mac for their UI build. The smoke test
        # would count as a full run of the now ready pull request; the newer run of its branch replaces it.
        moment = "2026-11-30T09:43:00Z"
        answers = saved("same-second-h6mv71.json", [new_pull("claude/project-thread-h6mv71", 53)], [new_run(moment)])
        ahead, queue = look(GitHub(answers, moment), NEW)
        self.assertEqual(queue.kinds[46392863761], "superseded")
        self.assertEqual(ahead, [(46392864115, "2 Mac job(s) not started")])
        # 1.12. 21:34:00: ui-supersede.yml cancels 46746514487 (PR #66) for the newer 46750177768, which waits for
        # their concurrency group ("pending", not read) until 21:34:34. GitHub still lists the cancelled run; every
        # Mac job of it has ended (its last group cancelled 21:33:45), so it is not ahead.
        moment = "2026-12-01T21:34:00Z"
        ahead, queue = look(GitHub(lambda at: evening(at, [new_run(moment)]), moment), NEW)
        self.assertEqual(queue.kinds[46746514487], "full")
        self.assertNotIn(46750177768, queue.runs)
        self.assertNotIn(46746514487, [run_id for run_id, _ in ahead])

    def test_a_full_run_whose_mac_jobs_ended_needs_no_mac(self):
        # 23:20: 46748528487 (PR #69) has ended every Mac job; its verdict runs on Linux.
        moment = "2026-12-01T23:20:00Z"
        ahead, queue = look(GitHub(lambda at: evening(at, [new_run(moment)]), moment), NEW)
        self.assertEqual(queue.kinds[46748528487], "full")
        self.assertNotIn(46748528487, [run_id for run_id, _ in ahead])

    def test_documentation_only(self):
        # 46559118344 (PR #61, documentation only): during its plan (12 s) it may still be a full run (ahead); once
        # its step "Plan the UI groups" is skipped it is none, also while its Linux tests run (02:15).
        pull = new_pull("claude/project-thread-iffbrw", 61)
        for moment, ahead in (("2026-12-01T02:11:20Z", [(46559118344, "UI plan (which groups run) running")]),
                              ("2026-12-01T02:11:30Z", []), ("2026-12-01T02:15:00Z", [])):
            with self.subTest(moment=moment):
                github = GitHub(saved("docs-only-46559118344.json", [pull], [new_run(moment)]), moment)
                found, queue = look(github, NEW)
                self.assertEqual(found, ahead)
        self.assertEqual(queue.kinds[46559118344], "documentation only")

    def test_a_drafts_smoke_test(self):
        # 21:45: the smoke test 46749588777 of the draft #68 holds a Mac and is not ahead.
        moment = "2026-12-01T21:45:00Z"
        ahead, queue = look(GitHub(lambda at: evening(at, [new_run(moment)]), moment), NEW)
        self.assertEqual(queue.kinds[46749588777], "smoke")
        self.assertNotIn(46749588777, [run_id for run_id, _ in ahead])
        # From its jobs too, when the pull request was not read: a group "[smoke ...]".
        jobs = [job_at(job, iso(when(moment))) for job in EVENING_JOBS[46749588777]]
        self.assertEqual(mac_queue.bypass([job for job in jobs if job]), "smoke test")

    def test_nightly_runs_mac_proofs_and_ci_are_never_ahead(self):
        # Older than the new run and on Macs or waiting for one: the nightly run started by the conductor
        # (live-0233), the scheduled nightly run 46722226192 (19:45), the Mac proof 46776625541 and CI 46775073204
        # (live-0013).
        moment = "2026-12-02T02:34:00Z"
        ahead, queue = look(GitHub(live("live-0233", [new_run(moment)]), moment), NEW)
        self.assertEqual((ahead, queue.kinds[46792965880]), ([], "night"))
        moment = "2026-12-01T19:45:00Z"
        ahead, queue = look(GitHub(lambda at: evening(at, [new_run(moment)]), moment), NEW)
        self.assertEqual(queue.kinds[46722226192], "night")
        self.assertNotIn(46722226192, [run_id for run_id, _ in ahead])
        moment = "2026-12-02T00:13:30Z"
        ahead, queue = look(GitHub(live("live-0013", [new_run(moment)], pulls=[]), moment), NEW)
        self.assertEqual(ahead, [])  # and 46775196128 is a run of a closed pull request here (none listed open)
        self.assertEqual(queue.kinds[46775196128], "closed")

    def test_dependabot_and_a_fork(self):
        data = load("dependabot-46270767735.json")
        run, moment = data["run"], data["run"]["created_at"]
        answers = replay([run], {run["id"]: data["jobs"]}, (), [new_run(moment)], [new_pull("dependabot/github_actions/x", 32)])
        ahead, queue = look(GitHub(answers, moment), NEW)
        self.assertEqual((ahead, queue.kinds[run["id"]]), ([], "dependabot"))
        self.assertNotIn(f"actions/runs/{run['id']}/jobs", GitHub(answers, moment).paths)
        # A pull request from a fork (not seen yet: 46748528487 with another head repository): not ahead; its own
        # queue step waits like any other.
        fork = dict(next(r for r in EVENING_RUNS if r["id"] == 46748528487), head_repository={"full_name": "someone/albumist-ios"})
        moment = "2026-12-01T21:50:00Z"
        runs = [fork if r["id"] == 46748528487 else r for r in EVENING_RUNS]
        ahead, queue = look(GitHub(replay(runs, EVENING_JOBS, EVENING_PULLS, [new_run(moment)]), moment), NEW)
        self.assertEqual(queue.kinds[46748528487], "fork")
        self.assertNotIn(46748528487, [run_id for run_id, _ in ahead])
        mine, _ = look(GitHub(replay(runs, EVENING_JOBS, EVENING_PULLS), moment), 46748528487)
        self.assertEqual(mine, [])  # nothing older than it waits for Macs


class MacsTests(unittest.TestCase):
    """How many Macs: all five in every full run (E30-32, Fuchs 2.12.2026: the cap of three while something else
    important waited for a Mac is gone; the moments it took three are in InTurnTests: live-0013 and the evening of
    1.12.). TestFlight's UI flow keeps its three groups. The queue writes no outputs: ui.yml fixes the groups at
    once."""

    def test_the_groups_at_once(self):
        moment = "2026-12-02T00:13:30Z"
        for release, what in ((False, "MAC_QUEUE all 5 Macs (4 groups at once)\n"),
                              (True, "MAC_QUEUE 3 groups at once as always in TestFlight's UI flow (beside its stress pass "
                                     "and Release smoke test)\n")):
            with self.subTest(release=release):
                log, summary, _ = decide(GitHub(live("live-0013", pulls=PULLS_0013), moment), 46775196128, release=release)
                self.assertIn(what, log)
                self.assertNotIn("at most", log + summary)

    def test_a_later_full_run_never_holds_the_first(self):
        # 2.12. 02:34:40 (live-0233): a second full run, created 30 s after this one, still plans and will wait
        # for it. The first goes at once ("So läuft der erste zügig durch"); seen from the second, the first is
        # ahead while it plans.
        other = new_run("2026-12-02T02:34:30Z", branch="claude/project-thread-other", id=NEW + 1)
        pulls = load("live-0233", "pulls-open.json") + [new_pull(), new_pull("claude/project-thread-other", 98)]
        github = GitHub(live("live-0233", [new_run("2026-12-02T02:34:00Z"), other], pulls), "2026-12-02T02:34:40Z")
        log, _, _ = decide(github, NEW)
        self.assertIn("MAC_QUEUE go after 0 min: no earlier full run waits for Macs\n", log)
        ahead, _ = look(GitHub(live("live-0233", [new_run("2026-12-02T02:34:00Z"), other], pulls), "2026-12-02T02:34:40Z"),
                        NEW + 1)
        self.assertEqual(ahead, [(NEW, "no job listed yet")])

    def test_one_look_only(self):
        moment = "2026-12-02T00:13:30Z"
        github = GitHub(live("live-0013", [new_run(moment)], PULLS_0013), moment)
        log, _, _ = decide(github, NEW, once=True)
        self.assertEqual(github.looks, [])
        self.assertIn("one look only (--once): place 2, this run would wait", log)


class NeverBlocksTests(unittest.TestCase):
    """An unreadable answer, the time limit or the API budget let the run go, with a counted warning; the step
    never fails the plan job (module docstring, 3.)."""

    def unchecked(self, log, summary, why):
        self.assertIn(f"MAC_QUEUE_UNCHECKED {why}", log)
        self.assertIn(f"::warning title=Mac queue (counted)::MAC_QUEUE_UNCHECKED {why}", log)
        self.assertIn(f"- MAC_QUEUE_UNCHECKED {why}", summary)

    def test_an_unreadable_first_answer_lets_the_run_go_with_all_macs(self):
        error = OSError("connection reset")
        github = GitHub(evening, "2026-12-01T21:50:00Z", fail=(0, error))
        log, summary, _ = decide(github, 46752856472)
        self.assertIn("the run goes after 0 min with all 5 Macs (4 groups at once)", log)
        self.unchecked(log, summary, "unreadable (OSError: connection reset)")

    def test_an_unreadable_answer_while_waiting_lets_it_go_with_all_macs_too(self):
        # Until E30-32 three Macs once it had waited; now all five.
        github = GitHub(evening, "2026-12-01T21:50:00Z", fail=(20, OSError("timed out")))
        log, summary, _ = decide(github, 46752856472)
        self.assertRegex(log, r"the run goes after \d+ min with all 5 Macs \(4 groups at once\)")
        self.unchecked(log, summary, "unreadable (OSError: timed out)")
        self.assertLess(github.clock(), 15 * 60)

    def test_the_time_limit(self):
        # live-0013 stays as it was: 46775196128 never gets its Macs.
        moment = "2026-12-02T00:13:30Z"
        github = GitHub(live("live-0013", [new_run(moment)], PULLS_0013), moment)
        log, summary, _ = decide(github, NEW)
        self.unchecked(log, summary, "time limit (90 min)")
        self.assertEqual(github.clock(), mac_queue.LIMIT)
        self.assertEqual(len(github.looks), mac_queue.LIMIT // mac_queue.POLL)
        self.assertTrue(summary.startswith("### Mac queue: went after 90 min without its turn checked, all 5 Macs"))

    def test_the_api_budget(self):
        # Fewer calls of the hour left than the other runs' plans and verdicts need: the run goes with all Macs,
        # before the first look as before A100, and while waiting too (E30-32).
        github = GitHub(evening, "2026-12-01T21:50:00Z", left=mac_queue.RESERVE - 1)
        log, summary, _ = decide(github, 46752856472)
        self.assertIn("with all 5 Macs", log)
        self.unchecked(log, summary, f"API budget ({mac_queue.RESERVE - 1} calls of the hour left")
        self.assertEqual(len(github.paths), 1)
        github = GitHub(evening, "2026-12-01T21:50:00Z")
        queue = mac_queue.Queue(mac_queue.Api(github, max_calls=30), REPO, 46752856472, github.now)
        log, summary = mac_queue.decide(queue, sleep=github.sleep, clock=github.clock)
        self.assertEqual(len(github.paths), 30)
        self.assertIn("with all 5 Macs", "\n".join(log))
        self.unchecked("\n".join(log), "\n".join(summary), "API budget (30 calls, the most for one run)")

    def test_no_token_and_no_run_id(self):
        # The checklist of the build pipeline: a missing secret. Here the token: the run goes with all Macs.
        with tempfile.TemporaryDirectory() as folder:
            output, summary = os.path.join(folder, "output"), os.path.join(folder, "summary")
            env = {"GITHUB_REPOSITORY": REPO, "GITHUB_RUN_ID": "46752856472", "GITHUB_OUTPUT": output,
                   "GITHUB_STEP_SUMMARY": summary}
            with mock.patch.dict(os.environ, env, clear=True), mock.patch("sys.stdout", new_callable=io.StringIO) as out:
                self.assertEqual(mac_queue.main([]), 0)
            self.assertFalse(os.path.exists(output))  # no outputs since E30-32
            self.assertIn("MAC_QUEUE_UNCHECKED unreadable (KeyError: 'GH_TOKEN')", out.getvalue())
            with open(summary, encoding="utf-8") as f:
                self.assertIn("MAC_QUEUE_UNCHECKED unreadable", f.read())
            with mock.patch.dict(os.environ, dict(env, GH_TOKEN="x", GITHUB_RUN_ID=""), clear=True), \
                    mock.patch.object(mac_queue, "http_get", side_effect=ValueError("404 run 0")), \
                    mock.patch("sys.stdout", new_callable=io.StringIO) as out:
                self.assertEqual(mac_queue.main([]), 0)
            self.assertIn("MAC_QUEUE_UNCHECKED unreadable (ValueError: 404 run 0)", out.getvalue())
            # Whatever fails outside the look, the step still ends 0 with all Macs.
            with mock.patch.dict(os.environ, env, clear=True), mock.patch.object(mac_queue, "decide", side_effect=RuntimeError("x")), \
                    mock.patch("sys.stdout", new_callable=io.StringIO) as out:
                self.assertEqual(mac_queue.main([]), 0)
            self.assertIn("MAC_QUEUE_UNCHECKED failed (RuntimeError: x)", out.getvalue())


class WaitingTests(unittest.TestCase):
    """When a full run still waits for Macs (module docstring, 1.), on real jobs."""

    def jobs(self, run_id, moment):
        return [job for job in (job_at(job, moment) for job in EVENING_JOBS[run_id]) if job]

    def test_groups_held_by_their_own_runs_max_parallel(self):
        # 46752856472 at 22:40: core-macos and one group running, three groups not started (they got Macs only
        # 22:59-23:12). As it ran (4 groups at once) three wait for a Mac. With the cap in its build's name (a run from
        # before E30-32 may still run; 2 groups
        # at once) one more may start and two are held by its own max-parallel; with a second group running none
        # waits. In TestFlight's UI flow (3 at once) two may start; with three running none.
        moment = "2026-12-01T22:40:00Z"
        jobs = self.jobs(46752856472, moment)
        queued = [job for job in jobs if mac_queue.is_group(job) and job["status"] == "queued"]
        self.assertEqual(sorted(job["status"] for job in jobs if mac_queue.is_group(job)), ["in_progress"] + ["queued"] * 3)
        capped = [dict(job, name="UI build (at most 3 Macs, 2 groups at once)") if job["name"] == "UI build" else job for job in jobs]
        self.assertEqual(mac_queue.groups_at_once(capped, "", False), 2)
        self.assertEqual(mac_queue.waiting(jobs, when(moment)), "3 Mac job(s) not started")
        self.assertEqual(mac_queue.waiting(capped, when(moment)), "1 Mac job(s) not started")
        two = [dict(job, status="in_progress") if job is queued[0] else job for job in capped]
        self.assertEqual(mac_queue.waiting(two, when(moment)), "")
        self.assertEqual(mac_queue.waiting(jobs, when(moment), release=True), "2 Mac job(s) not started")
        three = [dict(job, status="in_progress") if job is queued[0] or job is queued[1] else job for job in jobs]
        self.assertEqual(mac_queue.waiting(three, when(moment), release=True), "")

    def test_a_plan_or_build_that_just_ended(self):
        # GitHub lists a job only once the jobs it needs have ended: 46775196128's plan ended 00:03:59 and its UI
        # build and core-macos were listed in the same second; 46770836406's UI build ended 23:38:04 and its groups
        # came in the same second. Without them listed it still waits, for SETTLE seconds.
        jobs = self.jobs(46775196128, "2026-12-02T00:04:00Z")
        plan_only = [job for job in jobs if not mac_queue.is_mac(job)]
        self.assertEqual(mac_queue.waiting(plan_only, when("2026-12-02T00:04:30Z")),
                         "UI plan (which groups run) done, its Mac jobs not listed yet")
        self.assertEqual(mac_queue.waiting(plan_only, when("2026-12-02T00:06:00Z")), "")
        jobs = self.jobs(46770836406, "2026-12-01T23:38:30Z")
        without_groups = [job for job in jobs if not mac_queue.is_group(job)]
        self.assertEqual(mac_queue.waiting(without_groups, when("2026-12-01T23:39:00Z")), "UI build done, its groups not listed yet")
        self.assertEqual(mac_queue.waiting(without_groups, when("2026-12-01T23:41:00Z")), "")
        # Listed, one group started at once and three waited for Macs (until 23:51-23:57).
        self.assertEqual(mac_queue.waiting(jobs, when("2026-12-01T23:38:30Z")), "3 Mac job(s) not started")
        # A plan job whose own queue step was skipped (no Mac job, or no queue): its run is no full run.
        plan = dict(jobs[0], steps=[{"name": "Mac queue", "status": "completed", "conclusion": "skipped"}])
        self.assertEqual(mac_queue.bypass([plan]), "no Mac job or not in the queue")
        self.assertEqual(mac_queue.waiting([], when("2026-12-01T23:39:00Z")), "no job listed yet")

    def test_groups_listed_while_their_build_runs(self):
        # BAU-LISTE B3 (2.12.2026): a run's groups are listed (and ask for Macs) once its UI build has a Mac, not after
        # it. 46770836406 at 23:37 (UI build and core-macos running) as B3 lists it: its four groups queued beside the
        # build. The run still waits for Macs, and the estimate wants as many as without B3 (three: four groups, one
        # of them on the build's Mac), not seven.
        moment = "2026-12-01T23:37:00Z"
        jobs = self.jobs(46770836406, moment)
        groups = [dict(job, status="queued", conclusion=None, started_at=moment, completed_at=None, runner_name=None,
                       steps=[]) for job in self.jobs(46770836406, "2026-12-01T23:38:30Z") if mac_queue.is_group(job)]
        self.assertEqual(len(groups), 4)
        self.assertEqual(mac_queue.waiting(jobs, when(moment)), "UI build running, its groups follow")
        self.assertEqual(mac_queue.wanted(jobs), 3)
        self.assertEqual(mac_queue.waiting(jobs + groups, when(moment)), "4 Mac job(s) not started")
        self.assertEqual(mac_queue.wanted(jobs + groups), 3)
        # Three got a Mac (with the build and core-macos the five): one still waits, for the build's Mac.
        three = [dict(job, status="in_progress", runner_name="GitHub Actions 1") if n < 3 else job
                 for n, job in enumerate(groups)]
        self.assertEqual(mac_queue.waiting(jobs + three, when(moment)), "1 Mac job(s) not started")
        self.assertEqual(mac_queue.wanted(jobs + three), 1)
        # All four with a Mac (a run without core-macos): it has every Mac it asks for, though its build still runs.
        four = [dict(job, status="in_progress", runner_name="GitHub Actions 1") for job in groups]
        self.assertEqual(mac_queue.waiting(jobs + four, when(moment)), "")
        # Its build red after the groups were listed (they stop in their wait, wait_build.py): nothing to wait for.
        red = [dict(job, status="completed", conclusion="failure", completed_at=moment) if job["name"] == "UI build"
               else job for job in jobs]
        self.assertEqual(mac_queue.waiting(red + four, when(moment)), "")

    def test_the_shortest_group_follows_on_the_builds_mac(self):
        # E30-121 (23.12.2026): of four groups the shortest is listed once the UI build has ended (ui.yml, ui-late).
        # Derived from 46770836406 as above: three groups with a Mac beside the running build.
        moment = "2026-12-01T23:37:00Z"
        jobs = self.jobs(46770836406, moment)
        groups = [dict(job, status="in_progress", conclusion=None, started_at=moment, completed_at=None, steps=[],
                       runner_name="GitHub Actions 1")
                  for job in self.jobs(46770836406, "2026-12-01T23:38:30Z") if mac_queue.is_group(job)]
        self.assertEqual(mac_queue.waiting(jobs + groups[:3], when(moment)),
                         "UI build running, a group may follow on its Mac")
        # It asks for no Mac of its own beside the five (1 is the least the estimate says for a run ahead).
        self.assertEqual(mac_queue.wanted(jobs + groups[:3]), 1)

        def built(ended):
            return [dict(job, status="completed", conclusion="success", completed_at=ended)
                    if job["name"] == "UI build" else job for job in jobs]
        just = "2026-12-01T23:36:30Z"
        self.assertEqual(mac_queue.waiting(built(just) + groups[:3], when(moment)),
                         "UI build done, a group may follow on its Mac")
        late = dict(groups[3], status="queued", runner_name=None)
        self.assertEqual(mac_queue.waiting(built(just) + groups[:3] + [late], when(moment)), "1 Mac job(s) not started")
        self.assertEqual(mac_queue.waiting(built(just) + groups, when(moment)), "")
        # Three groups and none late (a change of tests only): nothing follows, so SETTLE seconds later the next may go.
        long_ago = "2026-12-01T23:30:00Z"
        self.assertEqual(mac_queue.waiting(built(long_ago) + groups[:3], when(moment)), "")
        # Two groups are never short of a late one, and TestFlight's UI flow has none.
        self.assertEqual(mac_queue.waiting(jobs + groups[:2], when(moment)), "")
        self.assertEqual(mac_queue.waiting(jobs + groups[:3], when(moment), release=True), "")


class CallsTests(unittest.TestCase):
    def test_calls_of_the_api_per_look(self):
        # The evening of 1.12. from 21:50 (place 3, 39 min): a full look reads three lists of runs (K2), the open
        # pull requests and the jobs of each active run of a Mac workflow (12 at the start); a light look once a
        # minute the jobs of the first run ahead (1); a full look every 10 looks and before the run goes. About two
        # a minute (83 in 39 min; 78 with two lists): three runs waiting at once take some 380 of the hour's 1,000,
        # and below RESERVE (500) left the queue lets its run go, counted (NeverBlocksTests).
        github = GitHub(evening, "2026-12-01T21:50:00Z")
        decide(github, 46752856472)
        calls = github.calls_per_look()
        self.assertEqual(calls[0], 12)
        self.assertEqual(sorted(set(calls[1:])), [1, 8, 9, 10])
        self.assertEqual(sum(calls), 83)
        self.assertLessEqual(sum(calls) / (github.clock() / 60), 2.2)
        self.assertEqual(github.paths[:4], ["actions/runs", "actions/runs", "actions/runs", "pulls"])


class EstimateTests(unittest.TestCase):
    def test_the_estimate_covered_what_happened(self):
        # 21:50 (46752856472, place 3): went after 39 min; 00:13:30 (a new run behind 46775196128): after 42 min, when
        # 46775196128's last group started (00:54:31).
        for moment, own, extra, waited in (("2026-12-01T21:50:00Z", 46752856472, [], 39),
                                           ("2026-12-02T00:13:30Z", NEW, [new_run("2026-12-02T00:13:30Z")], 42)):
            with self.subTest(moment=moment):
                github = GitHub(lambda at, extra=extra: evening(at, extra), moment)
                log, _, _ = decide(github, own)
                early, likely, late = map(int, re.search(r"earliest (\d+) min, likely (\d+) min, latest (\d+) min", log).groups())
                self.assertIn(f"MAC_QUEUE go after {waited} min", log)
                self.assertLessEqual(early, likely)
                self.assertLessEqual(likely, late)
                self.assertTrue(early <= waited <= late, (early, likely, late, waited))
        # With no run ahead nothing is estimated.
        self.assertEqual(mac_queue.estimate([], {}, when("2026-12-02T00:13:30Z")), (1, mac_queue.START_UP + 1, 2))


class ConstantsTests(unittest.TestCase):
    """mac_queue.py reads names and numbers that other files set; a renamed job or step would switch it off."""

    def read(self, name):
        with open(os.path.join(ROOT, ".github", "workflows", name), encoding="utf-8") as f:
            return f.read()

    def test_the_names_and_numbers_it_reads(self):
        self.assertEqual(mac_queue.GROUP.pattern, ui_evidence.JOB_NAME.pattern.replace("([0-9a-f]{12})", "[0-9a-f]{12}"))
        self.assertEqual(mac_queue.GROUPS_AT_ONCE, ui_evidence.MAC_GROUPS)
        # In a short hour the report of flaky_history.py stops first, then the queue, and what is left is more than
        # one verdict (ui_evidence.py) needs at most (K3; R2-M1: at the report's line the queue gave up in a busy hour).
        self.assertLess(ui_evidence.MAX_CALLS, mac_queue.RESERVE)
        self.assertLess(mac_queue.RESERVE, flaky_history.RESERVE)
        macs = sorted(os.path.basename(path) for path in glob.glob(os.path.join(ROOT, ".github", "workflows", "*.yml"))
                      if re.search(r"runs-on: *(xcode|macos)", self.read(os.path.basename(path))))
        # linux-upload.yml has a Mac for one step by hand, a few minutes, while no build is under way (E30-176): the queue does not
        # count it. mac_queue.py belongs to every UI group's fingerprint, and that step is not worth all groups anew.
        self.assertEqual(sorted((*mac_queue.MAC_WORKFLOWS, "linux-upload.yml")), macs)
        ui, testflight, stress = self.read("ui.yml"), self.read("testflight.yml"), self.read("ui-stress.yml")
        self.assertIn(f"name: {mac_queue.PLAN_JOBS[0]}\n", ui)
        self.assertIn(f"name: {mac_queue.PLAN_JOBS[1]}\n", testflight)
        self.assertIn(f"name: {mac_queue.PLAN_JOBS[2]}\n", stress)
        self.assertIn(f"- name: {mac_queue.PLAN_STEP}\n", ui)
        self.assertIn(f"- name: {mac_queue.QUEUE_STEP}", ui)
        self.assertIn("max-parallel: ${{ (inputs.release || (needs.plan.outputs.late_count != '' && "
                      "needs.plan.outputs.late_count != '0')) && 3 || 4 }}", ui)
        self.assertEqual(mac_queue.RELEASE_GROUPS_AT_ONCE, 3)
        self.assertIn("name: Mac proof (one test class)", self.read("mac-proof.yml"))
