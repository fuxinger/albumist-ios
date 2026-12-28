"""Decides whether the expensive (macOS) jobs have to run for this commit.

Writes `code=true|false`, `swift=true|false` and `base=<sha>` to $GITHUB_OUTPUT.

`code` is false only when every file that changed since the last *tested* commit is
documentation (`*.md` anywhere, or anything under `docs/`). The last tested commit is the
newest ancestor of HEAD on which a job of WORKFLOW whose name starts with JOB_PREFIX
succeeded (ran, not skipped); for a pull request HEAD is GitHub's merge commit, the one CI
tests. Comparing with that commit instead of the push's `before`
matters: when a code push's run is cancelled by a following docs-only push, the code has
never been tested, and the second run must test it.

Everything runs (`code=true`) when no tested ancestor is found, when the API or git fail,
and for every event other than push and pull_request (manual and scheduled runs). One more
`code=false`: a pull request whose merge commit changes only documentation against its base
(the first parent), whatever was tested before (rebuild stage S7, 30.11.2026).

And for a push to main in CI (A75, 1.12.2026: the same is not tested twice): `code=false` when
the merged pull request's UI run (ui.yml) has a green "UI verdict (full)" for a merge commit with
exactly this commit's tree, and that verdict checked the Mac results (its steps MAC_STEPS ran and
passed). Since 27.11. a ready pull request's full run tests everything CI's macOS job tests ("UI
build" and "Core and app tests hard (macOS)", test_workflows.py ReadyPullRequestTests), so running
it again on the same content after the merge tests nothing new. A documentation-only run's verdict
does not count (no Mac job ran; it stands on its base, which may be red or untested on main). When
main moved between that run and the merge ("Require branches to be up to date" is off), the trees
differ and the macOS job runs as before. Only runs from this repository count (not a fork's), only
the newest attempt's verdict, and of the head's full runs only the newest (a red one after a green
one is never passed over). A merge that changes .github/workflows/ci.yml runs the job (the full run
tested the content, not CI's new job). Any API or git failure runs the job. Such a commit on main also
counts as tested for a later push (find_base), so a following documentation-only merge is compared
with it and not with an older commit.

P2 (E30-33 (2), Fuchs 2.12.2026 "Ja, alle drei"): a tree that differs from that merge commit's only in
documentation counts as the same content too, when every differing file is under docs/ or a *.md in the
root, and none is read by a test of the macOS job (ui_groups.core_reads: the app's unit tests and the package
tests with a platform condition; the other package tests read their texts on Linux in this same CI run, job
core-linux). The case: documentation pull requests merged while a full run ran (PR #74, run 46866312711:
CLAUDE.md and two files under docs/; the macOS job then ran 47 min on main for nothing). The merge commit's
tree comes from the API (it may no longer be fetchable), this commit's from git; anything else, a file a test
reads, or any failure runs the job.

A184 (E30-123, Fuchs 23.12.2026): while the small gate of ui-groups.json holds, a push to main never runs the macOS job
(code=false).

Environment: GH_TOKEN, GITHUB_REPOSITORY, GITHUB_EVENT_NAME, GITHUB_EVENT_PATH, GITHUB_SHA,
GITHUB_RUN_ID, GITHUB_OUTPUT, WORKFLOW (file name, e.g. ci.yml), JOB_PREFIX.
"""
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request

API = os.environ.get("GITHUB_API_URL", "https://api.github.com")
REPO = os.environ["GITHUB_REPOSITORY"]
WORKFLOW = os.environ.get("WORKFLOW", "ci.yml")
JOB_PREFIX = os.environ.get("JOB_PREFIX", "iOS build and tests (macOS)")  # not ci.yml's ios-release
RUN_ID = int(os.environ.get("GITHUB_RUN_ID", "0") or 0)
MAX_RUNS_WITH_JOB_LOOKUP = 15
SWIFT_FILES = ("Package.swift", "Package.resolved", "App/project.yml")
# The merge check of a pull request (ui.yml) and the merge commit its run-name starts with.
UI_WORKFLOW, UI_VERDICT = "ui.yml", "UI verdict (full)"
MERGE = re.compile(r"^\[merge ([0-9a-f]{40})\]")
MAX_PULL_REQUEST_RUNS = 10
# The verdict's steps that check the Mac jobs (core-macos, the UI groups); a documentation-only
# run skips both (test_workflows.py MainSkipWorkflowTests).
MAC_STEPS = ("macOS core tests with hard time limits", "UI groups green for this app and test code")
# Only CI's macOS job tests what a pull request's full UI run tests (A75).
MAIN_SKIP_WORKFLOW = "ci.yml"
CI_WORKFLOW_FILE = ".github/workflows/ci.yml"


def api(path, **params):
    url = f"{API}/repos/{REPO}/{path}"
    if params:
        url += "?" + urllib.parse.urlencode(params)
    request = urllib.request.Request(url, headers={
        "Authorization": f"Bearer {os.environ['GH_TOKEN']}",
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
    })
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.load(response)


def git(*args):
    return subprocess.run(["git", *args], capture_output=True, text=True)


def is_docs(path):
    return path.endswith(".md") or path.startswith("docs/")


def is_swift(path):
    return path.endswith(".swift") or path in SWIFT_FILES


def pull_request_docs_only(head):
    """The files a pull request's merge commit `head` changes against its base (its first
    parent), when every one is documentation; otherwise (code, nothing, or git failed) None.
    Since rebuild stage S7 (30.11.2026) ci.yml has no path filter on pull requests (required
    checks of main need its jobs on every pull request), so this keeps the macOS job off a
    documentation-only pull request even when no tested ancestor is found."""
    diff = git("diff", "--name-only", "--no-renames", f"{head}^1", head)
    if diff.returncode != 0:
        return None
    files = [f for f in diff.stdout.splitlines() if f]
    return files if files and all(is_docs(f) for f in files) else None


FETCHES = [0]


def has_commit(sha):
    if git("cat-file", "-e", f"{sha}^{{commit}}").returncode == 0:
        return True
    # A commit only reachable from a pull request ref or a deleted branch; a few at most.
    if FETCHES[0] >= 5:
        return False
    FETCHES[0] += 1
    git("fetch", "--quiet", "--filter=blob:none", "origin", sha)
    return git("cat-file", "-e", f"{sha}^{{commit}}").returncode == 0


def tested_job(run):
    jobs = api(f"actions/runs/{run['id']}/jobs", per_page=100).get("jobs", [])
    if any(j["name"].startswith(JOB_PREFIX) and j.get("conclusion") == "success" for j in jobs):
        return True
    # A75: a push to main whose macOS job was skipped counts when the merged pull request's full
    # UI run passed on exactly its tree (the same test as for HEAD in main()). Unreadable: not
    # tested, the search goes on to older runs (more runs, never fewer).
    skipped = any(j["name"].startswith(JOB_PREFIX) and j.get("conclusion") == "skipped" for j in jobs)
    if not (skipped and WORKFLOW == MAIN_SKIP_WORKFLOW and run.get("event") == "push" and run.get("head_branch") == "main"):
        return False
    try:
        return pull_request_tested(run["head_sha"]) is not None
    except (urllib.error.URLError, TimeoutError, KeyError, ValueError, TypeError) as error:
        print(f"CHANGES pull request run of {run['head_sha'][:7]} not readable ({error}): not counted as tested")
        return False


def changes_ci(sha):
    """Whether the commit changes CI's own workflow against its first parent (or git cannot say):
    the full UI run tested the content, not the new version of CI's macOS job (Zweitprüfung A75, k5)."""
    diff = git("diff", "--name-only", "--no-renames", f"{sha}^1", sha)
    return diff.returncode != 0 or CI_WORKFLOW_FILE in diff.stdout.splitlines()


def full_verdict(jobs):
    """The run's newest attempt has a finished full verdict (green or red); a draft's smoke run,
    a skipped or cancelled verdict says nothing about the content."""
    return any(job.get("name") == UI_VERDICT and job.get("conclusion") in ("success", "failure") for job in jobs)


def mac_verdict(jobs):
    """The jobs of a run's newest attempt hold a green full verdict that checked the Mac results:
    not a documentation-only one (no Mac job ran, its verdict rests on its base)."""
    for job in jobs:
        if job.get("name") == UI_VERDICT and job.get("conclusion") == "success":
            steps = {step.get("name"): step.get("conclusion") for step in job.get("steps") or []}
            return all(steps.get(name) == "success" for name in MAC_STEPS)
    return False


def tree_of(sha):
    out = git("rev-parse", f"{sha}^{{tree}}")
    return out.stdout.strip() if out.returncode == 0 else None


def is_plain_docs(path):
    """P2: documentation outside the app and the tests (docs/, a *.md in the root)."""
    return path.startswith("docs/") or ("/" not in path and path.endswith(".md"))


def local_entries(sha):
    """{path: (mode, object id)} of the files (and submodules) of a commit, from git; None when git fails."""
    out = git("ls-tree", "-r", "-z", "--full-tree", sha)
    if out.returncode != 0:
        return None
    entries = {}
    for entry in out.stdout.split("\0"):
        if entry:
            meta, path = entry.split("\t", 1)
            mode, kind, oid = meta.split()
            if kind in ("blob", "commit"):
                entries[path] = (mode, oid)
    return entries


def api_entries(tree):
    """The same for a tree from the API; None when the answer is cut short (truncated)."""
    answer = api(f"git/trees/{tree}", recursive=1)
    if answer.get("truncated") or not isinstance(answer.get("tree"), list):
        return None
    return {e["path"]: (e["mode"], e["sha"]) for e in answer["tree"] if e.get("type") in ("blob", "commit")}


def mac_reads(head):
    """The files outside the app and the tests that a test of the macOS job reads at `head` (ui_groups.core_reads). It looks
    into every test file, and this job's checkout has no file contents: they are fetched together first (Z548)."""
    import ui_groups  # pylint: disable=import-outside-toplevel
    tree = ui_groups.GitTree(head, cwd=os.getcwd())
    tree.prefetch(path for path in tree.files() if ui_groups.is_core_test(path) and path.endswith(".swift"))
    return ui_groups.core_reads(tree)


def documentation_difference(tree, head):
    """P2: the files in which `head` differs from the tree `tree` when each is documentation that no test of the
    macOS job reads; None otherwise (also when nothing differs, or anything cannot be told)."""
    theirs, ours = api_entries(tree), local_entries(head)
    if theirs is None or ours is None:
        return None
    files = sorted(path for path in set(theirs) | set(ours) if theirs.get(path) != ours.get(path))
    if not files or not all(is_plain_docs(path) for path in files):
        return None
    try:
        read = mac_reads(head)
    except Exception as error:  # noqa: BLE001 - the job runs
        print(f"CHANGES which files the tests on the Mac read is not known ({error}): CI's macOS job runs")
        return None
    hit = [path for path in files if path in read]
    if hit:
        print(f"CHANGES {head[:7]} differs in documentation a test on the Mac reads ({', '.join(hit)}): CI's macOS job runs")
        return None
    return files


def pull_request_tested(head):
    """For a push to main: (pull request number, UI run) of the merged pull request whose newest
    full verdict passed for a merge commit with exactly `head`'s tree; None otherwise."""
    tree = tree_of(head)
    if not tree:
        return None
    if changes_ci(head):
        print(f"CHANGES {head[:7]} changes {CI_WORKFLOW_FILE} (or git cannot tell): CI's macOS job runs")
        return None
    for pull in api(f"commits/{head}/pulls"):
        same_repo = (pull.get("head", {}).get("repo") or {}).get("full_name") == REPO
        if not pull.get("merged_at") or pull.get("base", {}).get("ref") != "main" or not same_repo:
            continue
        runs = api(f"actions/workflows/{UI_WORKFLOW}/runs", event="pull_request", head_sha=pull["head"]["sha"],
                   status="completed", per_page=MAX_PULL_REQUEST_RUNS).get("workflow_runs", [])
        for run in runs:
            merge = MERGE.match(run.get("display_title") or "")
            if not merge or (run.get("head_repository") or {}).get("full_name") != REPO:
                continue
            jobs = api(f"actions/runs/{run['id']}/jobs", per_page=100).get("jobs", [])
            if not full_verdict(jobs):
                continue
            # Runs come newest first: the newest full verdict of this head decides, a green one
            # behind a red one does not count (Zweitprüfung A75, k6).
            if mac_verdict(jobs):
                tested = api(f"git/commits/{merge.group(1)}").get("tree", {}).get("sha")
                if tested == tree:
                    return pull["number"], run
                docs = documentation_difference(tested, head) if tested else None
                if docs:
                    print(f"CHANGES {head[:7]} differs from the tested merge commit {merge.group(1)[:7]} only in "
                          f"documentation no test on the Mac reads ({len(docs)}: {', '.join(docs[:10])}): the same content (P2)")
                    return pull["number"], run
            break
    return None


def small_gate(head):
    """A184: whether `head` holds the small gate (ui_groups.Groups.small); in doubt not, then the macOS job runs."""
    try:
        import ui_groups  # pylint: disable=import-outside-toplevel
        return ui_groups.Groups(ui_groups.GitTree(head, cwd=os.getcwd())).small
    except Exception as error:  # noqa: BLE001 - the job runs
        print(f"CHANGES the merge gate of {head[:7]} is not known ({error}): the usual check decides")
        return False


def find_base(head, branch):
    """Newest commit that is an ancestor of (or equal to) head and was tested."""
    seen = set()
    lookups = 0
    queries = [{"branch": branch}] if branch else []
    queries.append({})  # any branch, e.g. main's last tested commit for a new branch
    for query in queries:
        runs = api(f"actions/workflows/{WORKFLOW}/runs", status="completed", per_page=50, **query)
        for run in runs.get("workflow_runs", []):
            sha = run["head_sha"]
            if run["id"] == RUN_ID or run["id"] in seen:
                continue
            seen.add(run["id"])
            if not has_commit(sha):
                continue
            if sha != head and git("merge-base", "--is-ancestor", sha, head).returncode != 0:
                continue
            if lookups >= MAX_RUNS_WITH_JOB_LOOKUP:
                return None
            lookups += 1
            if tested_job(run):
                return sha
    return None


def main():
    event_name = os.environ.get("GITHUB_EVENT_NAME", "")
    event = {}
    if os.environ.get("GITHUB_EVENT_PATH"):
        with open(os.environ["GITHUB_EVENT_PATH"], encoding="utf-8") as f:
            event = json.load(f)
    # What CI tests: the pushed commit, or for a pull request the merge commit GitHub made
    # (GITHUB_SHA). Diffing up to the merge commit also counts code that arrived on the base
    # branch; when the base is already part of the PR branch its tree equals the PR head's.
    head = os.environ["GITHUB_SHA"]
    branch = (event.get("pull_request") or {}).get("head", {}).get("ref") or os.environ.get("GITHUB_REF_NAME", "")

    result = {"code": "true", "swift": "true", "base": ""}
    docs = pull_request_docs_only(head) if event_name == "pull_request" else None
    tested = None
    to_main = event_name == "push" and os.environ.get("GITHUB_REF") == "refs/heads/main" and WORKFLOW == MAIN_SKIP_WORKFLOW
    small = to_main and small_gate(head)
    if to_main and not small:
        try:
            tested = pull_request_tested(head)
        except (urllib.error.URLError, TimeoutError, KeyError, ValueError, TypeError) as error:
            print(f"CHANGES pull request run not readable ({error}): the usual check decides")
    if event_name not in ("push", "pull_request"):
        reason = f"{event_name} run: everything runs"
    elif tested:
        number, run = tested
        result = {"code": "false", "swift": "false", "base": head}
        reason = (f"pull request #{number} passed its full UI run {run['id']} ({run.get('html_url', '')}) on a merge "
                  f"commit with this tree (or one that differs only in documentation no test on the Mac reads, P2); "
                  f"the macOS job would test the same content again")
    elif small:
        result = {"code": "false", "swift": "false", "base": head}
        reason = ("the small gate of ui-groups.json holds (A184, E30-123): what this macOS job tests runs once a night on main "
                  "and before every build for testers")
    elif docs:
        parent = git("rev-parse", f"{head}^1").stdout.strip()
        result = {"code": "false", "swift": "false", "base": parent}
        reason = (f"the pull request changes documentation only ({len(docs)} files against its base "
                  f"{parent[:7]}, the merge commit's first parent)")
    else:
        try:
            base = find_base(head, branch)
        except (urllib.error.URLError, TimeoutError, KeyError, ValueError, TypeError) as error:
            base, reason = None, f"could not look up earlier runs ({error}): everything runs"
        else:
            reason = f"no tested ancestor found for {head[:7]}: everything runs"
        if base:
            diff = git("diff", "--name-only", "--no-renames", base, head)
            if diff.returncode != 0:
                reason = f"git diff {base[:7]}..{head[:7]} failed: everything runs"
            else:
                files = [f for f in diff.stdout.splitlines() if f]
                code = [f for f in files if not is_docs(f)]
                result = {
                    "code": "true" if code else "false",
                    "swift": "true" if any(is_swift(f) for f in files) else "false",
                    "base": base,
                }
                reason = (f"{len(files)} files changed since {base[:7]}, the last commit where "
                          f"'{JOB_PREFIX}' passed; {len(code)} of them are not documentation")
                for f in files[:40]:
                    print(f"  {'docs ' if is_docs(f) else 'code '} {f}")
    print(f"CHANGES code={result['code']} swift={result['swift']}: {reason}")
    if small:
        print(f"::notice title=At night::{reason}; no macOS job after the merge.")
    elif tested:
        print(f"::notice title=Tested before the merge::{reason}; macOS jobs are skipped (A75).")
    elif result["code"] == "false":
        print(f"::notice title=Docs only::Only documentation changed since {result['base'][:7]}; "
              "macOS jobs are skipped.")
    with open(os.environ.get("GITHUB_OUTPUT", os.devnull), "a", encoding="utf-8") as out:
        for key, value in result.items():
            out.write(f"{key}={value}\n")


if __name__ == "__main__":
    sys.exit(main())
