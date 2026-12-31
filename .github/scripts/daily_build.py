"""Starts the daily TestFlight build for the owner (small gate) when there is something new to build
(the owner's decision 10 of 18.11.2026: a daily build with the small gate; the big gate stays for
testers and the App Store). Since the owner's decision of 19.11.2026 its upload runs by itself
once every gate of the run is green: each day the app changed, an internal build for the owner
reaches TestFlight without a click. For daily-build.yml: Linux, no secret.

  python3 .github/scripts/daily_build.py decide
      Writes start=true|false to $GITHUB_OUTPUT and why to the log and the job summary. true only
      when all of these hold:
        1. The upload is fenced in (upload_approval.py: the environment testflight-upload exists
           and only the branch main may use it; a private repository only when the owner set the
           repository variable UPLOAD_PRIVATE_PLAN_OK to true, see there).
        2. No TestFlight run is running or waiting (queued, waiting for a runner, in progress):
           a run holds the group "testflight" (testflight.yml) until its last job ends; a run
           started now would wait behind it and would replace a run that already waits there
           (GitHub keeps one waiting run).
        3. This app is not in TestFlight yet: no build-<number> tag (testflight.yml tags every
           uploaded build, and only those) is on a commit with this commit's app fingerprint
           (ui_groups.py: what goes into the app; docs, tests and the pipeline do not count). No
           new build, and no new question to the owner, while the app is unchanged. Also after an
           owner build (gate owner: uploaded on the owner's word, no new test in its run); then
           the answer says so, and whether the small gate runs once for that app is the owner's
           decision (second review of 2.12.2026, M2).
           A missing tag is not proof: a previous upload of this app or an upload whose result is unknown holds the
           order too. This includes owner runs, even though they never count as a test.
        4. No TestFlight run of exactly this commit, or of an earlier commit with the same app
           from which only documentation changed (*.md, docs/; as changes.py), got past its
           first job ("Upload setup", before 19.11. "Upload approval"), whatever its result: a red
           test is fixed in a new commit that changes code, tests or the pipeline, never re-run to
           green because a doc changed. A run that stopped in its first job (not set up yet, API
           down) tested nothing and does not count, nor does an owner build (its run name says so):
           it runs no test (second review of 2.12.2026, M2).
      Started by hand, testflight.yml can still build any commit with either gate.
      After the merge of a pull request with the label "build" (build-after-merge.yml, A221) somebody waits for this build:
      the reason why there is none is a warning on the run, and an API that does not answer makes it red.

  python3 .github/scripts/daily_build.py recheck
      In an automatic order, inside the TestFlight concurrency group: check condition 3 again on the commit actually built.

The workflow then starts testflight.yml on main with gate=small and automatic=true (gh workflow run, the
run's own token with actions: write; GitHub lets that token start workflow_dispatch runs).

Environment: GH_TOKEN, GITHUB_REPOSITORY, GITHUB_API_URL, GITHUB_OUTPUT, GITHUB_STEP_SUMMARY.
"""
from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
from functools import cache

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ui_evidence  # noqa: E402
import ui_groups  # noqa: E402
import upload_approval  # noqa: E402
import upload_mac  # noqa: E402

WORKFLOW = "testflight.yml"
# The event of build-after-merge.yml (test_workflows.py compares the two): somebody waits for that build.
MERGE_EVENT = "pull_request"
# The name of testflight.yml's first job (test_workflows.py checks it), and its name in runs of
# before 19.11.2026, which are still in the list.
CHECK_JOB = "Upload setup"
CHECK_JOBS = (CHECK_JOB, "Upload approval")
TAG = re.compile(r"^build-(\d+)$")
# An owner build (testflight.yml, gate owner: the owner's word of 2.12.2026, E30-36) runs no test
# job: its run name (run-name) and its tag message say so (second review of 2.12.2026, M2).
OWNER_RUN = "TestFlight owner build"
OWNER_TAG = "owner build (internal only, on the owner's word"


def build_tags(cwd: str = ui_groups.ROOT) -> dict[str, str]:
    """{tag: commit} of the build-<number> tags (one per uploaded build, testflight.yml)."""
    out = subprocess.run(["git", "for-each-ref", "--format=%(refname:short) %(objectname) %(*objectname)", "refs/tags/build-*"],
                         cwd=cwd, capture_output=True, text=True, check=True)
    tags = {}
    for line in out.stdout.splitlines():
        name, obj, *peeled = line.split()
        if TAG.match(name):
            tags[name] = peeled[0] if peeled else obj  # an annotated tag points at a tag object
    return tags


def owner_tags(cwd: str = ui_groups.ROOT) -> frozenset[str]:
    """The build-<number> tags of owner builds: annotated tags whose message says so (OWNER_TAG)."""
    out = subprocess.run(["git", "for-each-ref", "--format=%(refname:short)%00%(objecttype)%00%(contents)%00", "refs/tags/build-*"],
                         cwd=cwd, capture_output=True, text=True)
    fields = out.stdout.split("\0")
    return frozenset(name.strip() for name, kind, message in zip(fields[0::3], fields[1::3], fields[2::3])
                     if kind == "tag" and OWNER_TAG in message)


def is_owner_run(run: dict) -> bool:
    """Whether a TestFlight run is an owner build (its run name, testflight.yml run-name)."""
    return any((run.get(key) or "").startswith(OWNER_RUN) for key in ("display_title", "name"))


def is_docs(path: str) -> bool:
    """Documentation only, as changes.py counts it (that module needs the Actions environment)."""
    return path.endswith(".md") or path.startswith("docs/")


def docs_only_since(sha: str, head: str, cwd: str = ui_groups.ROOT) -> bool:
    """Whether every file that differs between sha and head is documentation; False when git
    cannot tell (a commit that is not in the checkout)."""
    out = subprocess.run(["git", "diff", "--name-only", "--no-renames", sha, head], cwd=cwd,
                         capture_output=True, text=True)
    return out.returncode == 0 and all(is_docs(p) for p in out.stdout.splitlines() if p)


def runs_of(call) -> list[dict]:
    """All retained runs, newest first: the missing tag may belong to a run on a later page."""
    path = f"actions/workflows/{WORKFLOW}/runs"
    answer = call(path, per_page=100, page=1)
    total = ui_evidence.listed_count(answer, WORKFLOW)
    found = {r["id"]: r for r in answer.get("workflow_runs", [])}
    page = 1
    while len(found) < total and answer.get("workflow_runs"):
        page += 1
        answer = call(path, per_page=100, page=page)
        found.update({r["id"]: r for r in answer.get("workflow_runs", [])})
    return ui_evidence.complete(found, total, WORKFLOW)


def got_past_the_check(call, run: dict) -> bool:
    """Whether a run's first job ("Upload setup", earlier "Upload approval") passed, so that the
    run went on to test."""
    jobs = call(f"actions/runs/{run['id']}/jobs", filter="all", per_page=100, page=1).get("jobs", [])
    return any(j.get("name") in CHECK_JOBS and j.get("conclusion") == "success" for j in jobs)


def upload_unclear(job: dict) -> bool:
    """A lost reply can hide a completed upload. A Linux handover says Apple had nothing at that point."""
    name = job.get("name")
    if name not in (*upload_mac.JOBS, upload_mac.LINUX):
        return False
    if not job.get("steps"):
        # A job cancelled before a runner came has runner_id 0 or none (runs 54, 93 and 106): it sent nothing.
        return job.get("conclusion") != "skipped" and (bool(job.get("runner_id")) or job.get("status") == "in_progress")
    if name == upload_mac.LINUX:
        return upload_mac.unclear([[job]]) or any(step.get("name") == upload_mac.SENDS and step.get("started_at") and not step.get("conclusion")
                                                  for step in job["steps"])
    return any(step.get("name") == upload_mac.UPLOAD_STEP and step.get("conclusion") != "skipped" for step in job["steps"])


def already_uploaded(app: str, tags: dict[str, str], app_of, owner_built: frozenset[str], runs: list[dict], jobs_of) -> str:
    """A reason not to order this app, both before dispatch and after waiting behind other builds."""
    for tag, sha in sorted(tags.items(), key=lambda t: -int(TAG.match(t[0]).group(1))):
        fingerprint = app_of(sha)
        if not fingerprint:
            return f"cannot read the app of {tag} ({sha[:7]})"
        if fingerprint == app:
            owner = (f"; {tag} is an owner build (uploaded on the owner's word, no new test in its run): whether the "
                     f"small gate runs once for this app is the owner's decision (start TestFlight by hand with the "
                     f"gate small)" if tag in owner_built else "")
            return f"this app is in TestFlight already: {tag} ({sha[:7]}) has the same app fingerprint{owner}"
    for run in runs:
        sha = run.get("head_sha") or ""
        if app_of(sha) not in (app, None):
            continue
        jobs = jobs_of(run)
        tag = f"build-{run['run_number']}"
        if upload_mac.uploaded(jobs) or any(j.get("name") == upload_mac.APPLE and j.get("conclusion") == "success" for j in jobs):
            return f"upload recorded without a matching {tag} ({sha[:7]}): check the tag before another build"
        if any(map(upload_unclear, jobs)):
            return f"upload of {tag} ({sha[:7]}) unresolved: check Apple and the tag before another build"
    return ""


def already_tested(head: str, app: str, runs: list[dict], app_of, passed_check, docs_only) -> str:
    """A reason not to test this commit again: a red test is never re-run to green, nor by an order that waited behind it."""
    for r in runs:
        if is_owner_run(r):
            continue  # an owner build tested nothing (M2)
        sha = r.get("head_sha") or ""
        same = sha == head
        # The cheap local checks first; passed_check asks the API.
        if not (same or (app_of(sha) == app and docs_only(sha))) or not passed_check(r):
            continue
        what = "exactly this commit" if same else f"this app on {sha[:7]} (only documentation changed since)"
        return (f"TestFlight run {r.get('run_number')} tested {what} already "
                f"({r.get('conclusion')}): a red test is fixed in a new commit that changes code, tests or "
                f"the pipeline, never re-run to green; "
                f"start TestFlight by hand to build it anyway ({r.get('html_url', '')})")
    return ""


def decide(head: str, app: str, runs: list[dict], tags: dict[str, str], setup: tuple[list, list, list],
           app_of, passed_check, docs_only=lambda sha: False, owner_built: frozenset[str] = frozenset(), *, jobs_of) -> tuple[bool, str]:
    """(start, why). app_of(sha) -> app fingerprint or None; passed_check(run) -> bool;
    docs_only(sha) -> whether only documentation changed from sha to head; owner_built: the tags of
    owner builds (owner_tags). jobs_of(run) reads all attempts for evidence of an upload."""
    problems = setup[0]
    if problems:
        return False, (f"{'; '.join(problems)}: the daily build starts once the upload environment is set up "
                       f"({upload_approval.SETUP})")
    active = [r for r in runs if r.get("status") != "completed"]
    if active:
        r = active[0]
        what = "waits" if r.get("status") in ("waiting", "queued", "pending", "requested") else r.get("status")
        return False, (f"TestFlight run {r.get('run_number')} ({r.get('head_sha', '')[:7]}) {what}: no second run is "
                       f"started behind it ({r.get('html_url', '')})")
    if reason := already_uploaded(app, tags, app_of, owner_built, runs, jobs_of):
        return False, reason
    if reason := already_tested(head, app, runs, app_of, passed_check, docs_only):
        return False, reason
    return True, f"new app {app[:ui_groups.SHORT]} on {head[:7]}: starting TestFlight with the small gate"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("command", choices=["decide", "recheck"])
    args = parser.parse_args(argv)
    head = subprocess.run(["git", "rev-parse", "HEAD"], cwd=ui_groups.ROOT, capture_output=True,
                          text=True, check=True).stdout.strip()
    app = ui_groups.app_fingerprint(ui_groups.GitTree(head))
    # The upload check and the question about earlier tests share one view of a run.
    call = cache(ui_evidence.counted(ui_evidence.api))

    def jobs_of(run):
        return ui_evidence.job_list(call, run)

    if args.command == "recheck":
        try:
            others = [run for run in runs_of(call) if str(run["id"]) != os.environ["GITHUB_RUN_ID"]]
            app_of = ui_evidence.Verifier().app
            reason = (already_uploaded(app, build_tags(), app_of, owner_tags(), others, jobs_of)
                      or already_tested(head, app, others, app_of, lambda run: got_past_the_check(call, run), lambda sha: docs_only_since(sha, head)))
        except ui_evidence.ApiError as error:
            reason = f"cannot verify earlier uploads ({error})"
        if reason:
            print(upload_approval.command("error", "Automatic build stopped", reason))
            return 1
        return 0
    asked, unread = os.environ.get("GITHUB_EVENT_NAME") == MERGE_EVENT, False
    try:
        environment = upload_approval.fetch()
        public = upload_approval.fetch_public()
        branches = upload_approval.branches_of(environment)
        runs = runs_of(call)
    except (upload_approval.ApiError, ui_evidence.ApiError) as error:
        start, why, unread = False, f"GitHub API did not answer ({error}); no daily build today, or start it by hand", True
    else:
        verifier = ui_evidence.Verifier()
        try:
            start, why = decide(head, app, runs, build_tags(), upload_approval.review(environment, public, branches,
                                                                             upload_approval.private_plan_ok()),
                                verifier.app,
                                lambda run: got_past_the_check(call, run), lambda sha: docs_only_since(sha, head),
                                owner_built=owner_tags(), jobs_of=jobs_of)
        except ui_evidence.ApiError as error:
            start, why, unread = False, f"GitHub API did not answer ({error}); no daily build today, or start it by hand", True
    print(f"DAILY_BUILD {'start' if start else 'no build'}: {why}")
    if asked and not start:
        print(f"::{'error' if unread else 'warning'} title=No build after this merge::{why}")
    with open(os.environ.get("GITHUB_STEP_SUMMARY", os.devnull), "a", encoding="utf-8") as out:
        out.write(f"### Daily build: {'started (small gate)' if start else 'not started'}\n\n{why}\n")
    with open(os.environ.get("GITHUB_OUTPUT", os.devnull), "a", encoding="utf-8") as out:
        out.write(f"start={'true' if start else 'false'}\n")
    return 1 if asked and unread else 0


if __name__ == "__main__":
    sys.exit(main())
