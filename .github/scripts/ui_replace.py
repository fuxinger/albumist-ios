#!/usr/bin/env python3
"""Replaces a UI group that GitHub gave no Mac once, in the same run (Z28; Fuchs 2.12.2026, 15:26: "Ja, kleine Lösung
bauen", E30-30).

GitHub cancels a job for which it found no Mac for a while and notes on it "The job was not acquired by Runner of type
hosted even after multiple attempts" (15 minutes as a rule, 70.6 once: 46724749468). Until now ui-requeue.yml started
such a job again only after its whole run had ended, about 30 minutes later: PR #74, run 46866312711, flow-full,
contrast and flow-other without a Mac 11:02:47-11:17:48 UTC, restarted at 11:48:20. This is ui.yml's job "UI groups
without a Mac (replace once, Z28)" (ui-watch). In the full run of a pull request it watches the group jobs of the jobs
ui and ui-late (contrast, since E30-121, 23.12.2026) in its own attempt; when GitHub cancels one of them without a Mac,
it hands exactly that group's entry of the plan's matrix to the job ui-replace, which runs the group at once in the same
run, with the same name, env and steps (YAML anchors, as ui-late). The rules, all failing closed (in doubt no replacement, and ui-requeue.yml restarts as before):

  1. Where: only the full run of a ready pull request of this repository, in the attempt in which its groups first
     start (ui.yml, the job's if: attempt 1, or a later one when the UI build got no Mac before; until 22.12.2026
     attempt 1 only, and run 51168494683 of PR #207, whose UI build got its Mac in attempt 2, lost flow-full and
     contrast there at 21:46 and 21:47 UTC; device ended red, so nothing restarted them either); never a TestFlight
     run (release), the daily build, CI, the nightly run, a draft, a fork, Dependabot or a run by hand. The repository
     variable UI_REPLACE_LOST=off switches it off (Settings > Secrets and variables > Actions > Variables).
  2. What: only the jobs of ui and ui-late, recognised by their exact name, which the plan's matrix gives
     ("UI <title> [<group> app <app> tests <tests>]", ui.yml). The UI build, core-macos and everything else stay with
     ui-requeue.yml.
  3. Lost: the job ended (cancelled, failure or timed out) without a runner and without a started step, and the
     annotations of its check run hold NOT_ACQUIRED and no cancel of the whole run (as requeue_no_runner.py reads it;
     read up to NOTE_READS times, a minute apart, in case GitHub writes its note a moment after the job ended).
  4. One wave: once a loss is seen, every group of the run that does not wait for a Mac any more (it runs, it ended or it
     was lost) or SETTLE seconds: then every group lost by then is replaced, once. A group lost later goes the old way
     (ui-requeue.yml after the run). The replacement is never watched: ui-replace starts only after this job ended.
  5. Its entry: the plan's own entry, byte for byte. The plan writes its matrix as json.dumps(..., separators=(",",
     ":")) (ui_evidence.plan); this script reads that text (PLAN_MATRIX), takes the entries of the lost groups and
     writes each one again the same way; an entry whose text is not found byte for byte in the plan's text is never
     handed on. So the replacement runs exactly the tests the plan gave the group, under the same fingerprints.
  6. Limits: it watches LIMIT seconds (72 min, more than GitHub's 70.6) from its start, reads at most MAX_CALLS times,
     and stops when fewer than RESERVE calls of the hour are left (mac_queue.RESERVE: the plans and verdicts of other
     runs keep theirs) or after GIVE_UP failed reads in a row. Each of these is a counted warning UI_REPLACE_UNCHECKED
     and no replacement, but for the time limit after a loss: then the groups lost by then are replaced as one wave
     (UI_LOST_REPLACED) and those still waiting for a Mac are named, not replaced.
  7. Never red: every path ends with exit 0 and the two outputs; a replacement or none is decided by `count`.

Outputs (GITHUB_OUTPUT): matrix ({"include": [...]}, the placeholder entry "none" when nothing is replaced: an empty
matrix is an error in GitHub) and count. Counted lines (log, job summary, a ::warning for each but NONE):
  UI_LOST_REPLACED <groups> run <id> attempt <n>: ...   groups GitHub gave no Mac, replaced once in this run
  UI_LOST_NONE run <id> attempt <n>: ...                no group of ui went without a Mac while it watched
  UI_REPLACE_UNCHECKED run <id> attempt <n>: ...        it could not watch to the end (API, budget, plan); no replacement
  UI_REPLACE_PROOF <group> run <id> attempt <n>: ...    the Mac proof by hand (input replace_proof), never a real loss

The Mac proof (ui.yml input replace_proof, runs by hand only): ui does not start, and this script hands the named
group to ui-replace as if GitHub had given it no Mac, after one read of the run's jobs (actions: read) and of one job's
annotations (checks: read), so the permissions are shown too.

Environment: GH_TOKEN (actions: read, checks: read), GITHUB_REPOSITORY, GITHUB_RUN_ID, GITHUB_RUN_ATTEMPT,
GITHUB_API_URL, PLAN_MATRIX and PLAN_LATE_MATRIX (needs.plan.outputs.matrix and late_matrix), UI_REPLACE_PROOF
(optional), GITHUB_OUTPUT, GITHUB_STEP_SUMMARY.
"""
from __future__ import annotations

import json
import os
import sys
import time
from typing import NamedTuple

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import earlier_attempts  # noqa: E402
import mac_queue  # noqa: E402

WATCH_JOB = mac_queue.REPLACE_WATCH  # ui.yml's job ui-watch (test_workflows.py checks the name)
WATCH_STEP = "Replace groups without a Mac (once, counted)"  # its step; machinery for earlier_attempts.py
REPLACE_JOB = "ui-replace"  # the job id (github.job): its artifacts carry ARTIFACT_SUFFIX (ui_evidence.kept_log)
ARTIFACT_SUFFIX = "-replacement"
SWITCH = "UI_REPLACE_LOST"  # repository variable; "off" switches the replacement off
NOT_ACQUIRED = "was not acquired by Runner"  # as requeue_no_runner.NOT_ACQUIRED
WHOLE_RUN_CANCELLED = ("The run was canceled by", "Canceling since a higher priority waiting request")
RED = ("failure", "cancelled", "timed_out")
POLL = 60  # seconds between two reads of the job list
# Seconds after the first loss for groups GitHub cancels a moment later: 75 s apart in run 51168494683, attempt 2 (22.12.2026).
SETTLE = 120
LIMIT = 72 * 60  # seconds of watching: more than GitHub's longest wait seen before "not acquired" (70.6 min)
MAX_CALLS = 100  # reads in all: about one a minute for LIMIT, and the annotations of the lost groups
RESERVE = mac_queue.RESERVE  # calls of the hour left for the plans and verdicts of other runs
GIVE_UP = 3  # failed reads in a row
NOTE_READS = 3  # reads of a job's annotations at most, one a minute, while GitHub's note is not there yet
COUNTED = "UI_LOST_REPLACED"
NONE = "UI_LOST_NONE"
UNCHECKED = "UI_REPLACE_UNCHECKED"
PROOF = "UI_REPLACE_PROOF"
PLACEHOLDER = {"include": [{"group": "none", "title": "none", "app": "0" * 12, "tests": "0" * 12}]}  # ui_evidence.matrix_of([])


class Outcome(NamedTuple):
    entries: tuple[dict, ...]  # the plan's entries handed on, in the plan's order
    line: str  # the counted line
    kind: str  # COUNTED, NONE, UNCHECKED or PROOF


def serialize(value) -> str:
    """As ui_evidence.plan writes the matrix: json.dumps with separators (",", ":")."""
    return json.dumps(value, separators=(",", ":"))


def job_name(entry: dict) -> str:
    """The name ui.yml gives the job of a matrix entry (jobs ui, ui-late and ui-replace)."""
    return f"UI {entry.get('title')} [{entry.get('group')} app {entry.get('app')} tests {entry.get('tests')}]"


def plan_legs(text: str) -> dict[str, dict]:
    """{job name: entry} of the plan's matrix text, in its order; the placeholder "none" left out. Raises ValueError
    when the text is no matrix or an entry is not found byte for byte in it (rule 5)."""
    matrix = json.loads(text)
    entries = matrix.get("include") if isinstance(matrix, dict) else None
    if not isinstance(entries, list) or not all(isinstance(e, dict) for e in entries):
        raise ValueError("the plan's matrix has no list of entries")
    legs = {}
    for entry in entries:
        if entry.get("group") == "none":
            continue
        if serialize(entry) not in text:
            raise ValueError(f"the entry of {entry.get('group')} is not written as the plan writes it")
        name = job_name(entry)
        if name in legs:
            raise ValueError(f"two entries give the job name {name}")
        legs[name] = entry
    return legs


def ran_a_step(job: dict) -> bool | None:
    """Whether a step of the job ran; None when the answer lists no steps (as requeue_no_runner.ran_a_step)."""
    steps = job.get("steps")
    if not isinstance(steps, list):
        return None
    return any(isinstance(s, dict) and s.get("started_at") and s.get("status") != "queued" for s in steps)


def messages(annotations) -> list[str]:
    return [a.get("message") or "" for a in annotations if isinstance(a, dict)] if isinstance(annotations, list) else []


def not_acquired(annotations) -> bool:
    return any(NOT_ACQUIRED in message for message in messages(annotations))


def whole_run_cancel(annotations) -> str | None:
    return next((m for m in messages(annotations) if any(sign in m for sign in WHOLE_RUN_CANCELLED)), None)


def lost_leg(job: dict) -> bool:
    """A job GitHub ended before it had a runner: red, no runner, no started step (the steps listed)."""
    return (job.get("status") == "completed" and job.get("conclusion") in RED and not job.get("runner_id")
            and ran_a_step(job) is False)


def waits_for_a_mac(job: dict) -> bool:
    """Neither running nor ended: it has no Mac yet and may still be lost."""
    return job.get("status") not in ("in_progress", "completed")


def job_list(answer) -> list[dict] | None:
    """The jobs of the answer, or None when it is missing or holds only part of them."""
    jobs = answer.get("jobs") if isinstance(answer, dict) else None
    if not isinstance(jobs, list) or answer.get("total_count", 0) > len(jobs):
        return None
    return [job for job in jobs if isinstance(job, dict)]


def replaced(jobs: list[dict], lost: tuple[str, ...] | list[str]) -> tuple[str, ...]:
    """For requeue_no_runner.py: the names in `lost` (jobs GitHub gave no runner) of a group of which a second job of
    the same attempt (`jobs`) started a step: its replacement ran, so the lost job is done."""
    out = []
    for name in dict.fromkeys(lost):
        if mac_queue.GROUP.search(name or "") and any(j.get("name") == name and ran_a_step(j) is True for j in jobs):
            out.append(name)
    return tuple(out)


def wave(jobs: list[dict]) -> bool:
    """For requeue_no_runner.py: whether this attempt's jobs hold a replacement (a group's name twice, one of the two
    jobs lost): it counts against the limit of automatic starts per run
    (requeue_no_runner.LAST_ATTEMPT)."""
    names = [j.get("name") or "" for j in jobs]
    return any(lost_leg(j) and mac_queue.GROUP.search(j.get("name") or "") and names.count(j.get("name")) > 1
               for j in jobs)


def watch(text: str, run_id: int, attempt: int, api, clock=time.monotonic, sleep=time.sleep, proof: str = "",
          limit: int = LIMIT, late: str = "") -> Outcome:
    """The rules of the module docstring, reading through `api` (mac_queue.Api: counted, raises mac_queue.Budget)."""
    where = f"run {run_id} attempt {attempt}"

    def unchecked(why: str) -> Outcome:
        return Outcome((), f"{UNCHECKED} {where}: {why}; no replacement, a group without a Mac goes the old way "
                           "(ui-requeue.yml after the run)", UNCHECKED)

    try:
        legs, later = plan_legs(text), plan_legs(late) if late else {}
        if set(legs) & set(later):
            raise ValueError(f"a group is in both matrices: {', '.join(sorted(set(legs) & set(later)))}")
        legs.update(later)
    except (ValueError, TypeError, AttributeError) as error:  # json.JSONDecodeError is a ValueError
        return unchecked(f"the plan's matrix is not readable ({error})")
    if not legs:
        return Outcome((), f"{NONE} {where}: the plan gave the job ui no group", NONE)
    path = f"actions/runs/{run_id}/attempts/{attempt}/jobs"
    if proof:
        chosen = [entry for entry in legs.values() if entry.get("group") == proof]
        if not chosen:
            return unchecked(f"the proof's group {proof} is not in the plan's matrix ({', '.join(e['group'] for e in legs.values())})")
        try:
            jobs = job_list(api(path, per_page=100)) or []
            done = next((j for j in jobs if j.get("status") == "completed" and j.get("id")), None)
            notes = api(f"check-runs/{done['id']}/annotations", per_page=100) if done else None
        except Exception as error:  # noqa: BLE001 - the proof shows the reads; it never replaces without them
            return unchecked(f"the proof could not read the run ({type(error).__name__}: {error})")
        read = f"{len(jobs)} jobs read" + (f", {len(messages(notes))} annotation(s) of {done['name']} read" if done else "")
        return Outcome(tuple(chosen), f"{PROOF} {proof} {where}: counted as without a Mac by hand (input replace_proof), "
                                      f"not by GitHub; {read}", PROOF)
    start, first, failures = clock(), None, 0
    lost, reads, other = {}, {}, {}
    waiting = list(legs)
    while True:
        try:
            jobs = job_list(api(path, per_page=100))
            if jobs is None:
                raise ValueError("the job list of this attempt is missing or incomplete")
            mine = {name: [j for j in jobs if j.get("name") == name] for name in legs}
            for name, found in mine.items():
                for job in found:
                    key = job.get("id")
                    if name in lost or not lost_leg(job) or reads.get(key, 0) >= NOTE_READS:
                        continue
                    # GitHub may write the note a moment after the job ended: read again (NOTE_READS times at most).
                    notes = api(f"check-runs/{key}/annotations", per_page=100)
                    reads[key] = reads.get(key, 0) + 1
                    cancel = whole_run_cancel(notes)
                    if cancel:
                        return Outcome((), f"{NONE} {where}: the run was cancelled as a whole ({name}: \"{cancel}\")", NONE)
                    if not_acquired(notes):
                        lost[name] = job
                        other.pop(name, None)
                        first = clock() if first is None else first
                    else:
                        other[name] = job
            failures = 0
            waiting = [name for name, found in mine.items() if not found or any(waits_for_a_mac(j) for j in found)]
            unsure = [name for name, job in other.items() if reads.get(job.get("id"), 0) < NOTE_READS]
            if lost and (not (waiting or unsure) or clock() - first >= SETTLE):
                break
            if not lost and not waiting and not unsure:
                ended = (f"; ended without a runner and without GitHub's note, not replaced: {'; '.join(other)}"
                         if other else "")
                return Outcome((), f"{NONE} {where}: every group of the job ui got a Mac or ended with one "
                                   f"({len(legs)} watched, {(clock() - start) / 60:.0f} min){ended}", NONE)
        except mac_queue.Budget as error:
            return unchecked(f"API budget ({error})")
        except Exception as error:  # noqa: BLE001 - an unclear answer is no loss
            failures += 1
            if failures >= GIVE_UP:
                return unchecked(f"{failures} reads in a row failed ({type(error).__name__}: {error})")
        if clock() - start >= limit:
            if lost:
                break
            return unchecked(f"no group went without a Mac in {limit // 60} min, still waiting for one: "
                             f"{'; '.join(waiting) or 'none'} (GitHub's longest wait seen was 70.6 min)")
        sleep(POLL)
    chosen = tuple(legs[name] for name in legs if name in lost)
    groups = " ".join(entry["group"] for entry in chosen)
    ids = ", ".join(str(lost[name].get("id")) for name in legs if name in lost)
    late = f"; still waiting for a Mac then, not replaced: {'; '.join(waiting)}" if waiting else ""
    return Outcome(chosen, f"{COUNTED} {groups} {where}: GitHub gave no Mac (jobs {ids}, \"{NOT_ACQUIRED}\"); "
                           f"replaced once in this run (job ui-replace){late}", COUNTED)


def outputs(outcome: Outcome) -> tuple[str, int]:
    """(the matrix text, count) for GITHUB_OUTPUT; the placeholder when nothing is replaced."""
    if not outcome.entries:
        return serialize(PLACEHOLDER), 0
    return serialize({"include": list(outcome.entries)}), len(outcome.entries)


def main(env=os.environ, get=mac_queue.http_get, clock=time.monotonic, sleep=time.sleep) -> int:
    run_id, attempt = env.get("GITHUB_RUN_ID", "0"), env.get("GITHUB_RUN_ATTEMPT", "1")
    try:
        api = mac_queue.Api(get, max_calls=MAX_CALLS, reserve=RESERVE)
        outcome = watch(env.get("PLAN_MATRIX", ""), int(run_id), int(attempt), api, clock, sleep,
                        env.get("UI_REPLACE_PROOF", "").strip(), late=env.get("PLAN_LATE_MATRIX", ""))
        calls = f" ({api.calls} API calls, {'unknown' if api.left is None else api.left} of the hour left)"
    except Exception as error:  # noqa: BLE001 - never red, never a replacement in doubt
        outcome = Outcome((), f"{UNCHECKED} run {run_id} attempt {attempt}: failed ({type(error).__name__}: {error}); "
                              "no replacement", UNCHECKED)
        calls = ""
    matrix, count = outputs(outcome)
    line = outcome.line + calls
    print(line, flush=True)
    if outcome.kind == COUNTED:
        print(earlier_attempts.command("warning", "UI groups without a Mac replaced (counted)", line))
    elif outcome.kind in (UNCHECKED, PROOF):
        print(earlier_attempts.command("warning", "UI replacement (counted)", line))
    mac_queue.write(env.get("GITHUB_OUTPUT"), [f"matrix={matrix}", f"count={count}"])
    mac_queue.write(env.get("GITHUB_STEP_SUMMARY"), ["### UI groups without a Mac (Z28)", "", line])
    return 0


if __name__ == "__main__":
    sys.exit(main())
