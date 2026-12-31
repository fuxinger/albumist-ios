"""Checks over all workflow files (plain text; PyYAML where it is installed, as on the runners).

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import glob
import itertools
import json
import os
import sys
import re
import shlex
import subprocess
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import mac_keep  # noqa: E402

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")
WORKFLOWS = sorted(glob.glob(os.path.join(ROOT, ".github", "workflows", "*.yml")))


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


try:
    import yaml
except ImportError:  # PyYAML is on the hosted runners; without it the plain reading below is used
    yaml = None

# An input name that skips something, and a line of workflow code that skips or forces: an
# input read ("inputs.force", "inputs.skip_ui"), the word force or forced on its own (not the
# "--force" flag of git, codesign or simctl), or "untested".
SKIP_INPUT = re.compile(r"(?i)force|skip|bypass|untested|emergency|no[-_]?tests?")
SKIP_MARK = re.compile(r"(?i)inputs\.\w*(?:force|skip)|inputs\[['\"]\w*(?:force|skip)|(?:vars|env|secrets)\.\w*(?:force|skip)"
                       r"|\b(?:force|skip)_\w+|(?<![-\w])forced?\b|untested")


def strip_comment(line):
    """The line without its YAML comment: "#" at the start or after a space, outside quotes."""
    quote = None
    for i, ch in enumerate(line):
        if quote:
            if ch == quote:
                quote = None
        elif ch in "\"'":
            quote = ch
        elif ch == "#" and (i == 0 or line[i - 1] in " \t"):
            return line[:i]
    return line


def workflow_inputs(text, plain=False):
    """Names of the workflow_dispatch and workflow_call inputs, in order. With PyYAML (and not
    plain) from the parsed file; otherwise by indentation: the keys right under "inputs:" of the
    top-level "on:"."""
    if yaml is not None and not plain:
        data = yaml.safe_load(text) or {}
        on = data.get("on", data.get(True))  # YAML 1.1 reads the key on as true
        names = []
        if isinstance(on, dict):
            for event in ("workflow_dispatch", "workflow_call"):
                spec = on.get(event)
                if isinstance(spec, dict) and isinstance(spec.get("inputs"), dict):
                    names += list(spec["inputs"])
        return names
    names, inside_on, inputs_at, child_at = [], False, None, None
    for raw in text.splitlines():
        line = strip_comment(raw).rstrip()
        if not line.strip():
            continue
        indent = len(line) - len(line.lstrip())
        if indent == 0:
            inside_on, inputs_at = line.startswith("on:"), None
            continue
        if not inside_on:
            continue
        if inputs_at is not None and indent <= inputs_at:
            inputs_at = None
        if line.strip() == "inputs:":
            inputs_at, child_at = indent, None
        elif inputs_at is not None:
            child_at = indent if child_at is None else child_at
            if indent == child_at:
                names.append(line.strip().split(":", 1)[0])
    return names


def job_blocks(text):
    """{job id: its lines without comments}, read by indentation from the top-level "jobs:"."""
    blocks, current = {}, None
    for raw in text.split("\njobs:\n", 1)[1].splitlines():
        line = strip_comment(raw).rstrip()
        found = re.match(r"^  ([A-Za-z0-9_-]+):$", line)
        if found:
            current = found.group(1)
            blocks[current] = []
        elif re.match(r"^\S", line):
            current = None  # another top-level key after the jobs
        elif current is not None:
            blocks[current].append(line)
    return {job: "\n".join(lines) for job, lines in blocks.items()}


def job_field(text, job, field):
    """A job's "if:" or "needs:" as one line (a list joined by ", ")."""
    if yaml is not None:
        value = (yaml.safe_load(text)["jobs"][job] or {}).get(field, "")
        value = ", ".join(value) if isinstance(value, list) else str(value)
    else:
        block = re.split(r"\n  [A-Za-z0-9_-]+:\n", text.split(f"\n  {job}:\n", 1)[1], maxsplit=1)[0]
        found = re.search(rf"\n    {field}: (?:>-\n)?(.*?)\n    [a-z-]+:", "\n" + block, re.S)
        value = found.group(1) if found else ""
    return " ".join(value.split())


class AptTests(unittest.TestCase):
    """19.11.2026: archive.ubuntu.com was unreachable, a bare apt-get waited 6-13 minutes and the
    core tests on main never ran. Every Ubuntu package goes through apt_install.sh (short
    timeouts, retries, a second mirror; see test_apt_install.py)."""

    def test_no_workflow_calls_apt_get_directly(self):
        found = 0
        for path in WORKFLOWS:
            text = "\n".join(strip_comment(line) for line in read(path).splitlines())
            with self.subTest(workflow=os.path.basename(path)):
                self.assertNotRegex(text, r"\bapt(?:-get)?\s+(?:update|install)\b")
            found += text.count(".github/scripts/apt_install.sh")
        self.assertGreaterEqual(found, 3)  # ci.yml, ui.yml, nightly.yml


class CacheTests(unittest.TestCase):
    """The owner's rule: no build cache for the app, and none that could ship stale code. Since T39 (30.12.2026) one place has one:
    CI's core tests on Linux of a pull request and of a push to main (core_cache.py; how it is used: test_core_cache.py). The full run
    before a merge (ui.yml) translates everything anew."""

    def test_only_the_core_tests_on_linux_use_a_cache(self):
        self.assertTrue(WORKFLOWS)
        found = []
        actions = glob.glob(os.path.join(ROOT, ".github", "actions", "*", "action.y*ml"))
        self.assertTrue(actions)
        for path in WORKFLOWS + actions:
            text = "\n".join(line.split("#", 1)[0].rstrip() for line in read(path).splitlines())
            name = os.path.basename(path)
            with self.subTest(workflow=name):
                self.assertNotRegex(text, r"\n\s+cache(?:-dependency-path)?: *\S")
                uses = re.findall(r"actions/cache([^@\s]*)@", text)
                if name == "ci.yml":
                    block = job_blocks(text)["core-linux-part"]
                    self.assertEqual(uses, re.findall(r"actions/cache([^@\s]*)@", block), "only in the job core-linux-part")
                    self.assertNotRegex(text.replace(block, ""), r"CORE_CACHE|core_cache")
                else:
                    self.assertNotRegex(text, r"CORE_CACHE|core_cache")
                found += [(name, use.lstrip("/")) for use in uses]
        self.assertEqual(sorted(found), [("ci.yml", "restore"), ("ci.yml", "save")])

    def test_no_checkout_of_another_ref(self):
        # CodeQL actions/cache-poisoning (PR #1, PR #7): nightly.yml checked out another ref
        # (needs.pick.outputs.sha) in the default branch's context. Every workflow tests the
        # commit it runs on; a checkout with "ref:" needs a reason (and persist-credentials:
        # false) before this test is changed.
        for path in WORKFLOWS:
            for step in re.split(r"\n\s+- ", read(path)):
                if "actions/checkout@" in step:
                    with self.subTest(workflow=os.path.basename(path)):
                        if os.path.basename(path) == "build-after-merge.yml":
                            # It judges what testflight.yml builds, main as it is then, and tests nothing (A221).
                            self.assertRegex(step, r"\n\s+ref: main\n(?:.*\n)*\s+persist-credentials: false\n")
                            continue
                        self.assertNotRegex(step, r"\n\s+ref:")


APPLE_SECRETS = ("ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_KEY_P8", "APPLE_TEAM_ID")
APPLE_SECRET = re.compile(r"secrets\.(%s)\b" % "|".join(APPLE_SECRETS))


class UploadApprovalTests(unittest.TestCase):
    """The upload job runs in the environment testflight-upload, which only the branch main may
    use; the four App Store Connect secrets are environment secrets there; nothing else can read
    them. Since the owner's decision of 19.11.2026 (it replaced decision 5 of 18.11.) the upload
    runs without a click once every gate is green."""

    def test_the_upload_job_runs_in_the_protected_environment(self):
        import sys
        sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
        import upload_approval
        text = read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))
        release = job_blocks(text)["release"]
        self.assertEqual(upload_approval.ENVIRONMENT, "testflight-upload")
        self.assertIn(f"\n    environment: {upload_approval.ENVIRONMENT}\n", release + "\n")
        if yaml is not None:
            self.assertEqual(yaml.safe_load(text)["jobs"]["release"]["environment"], upload_approval.ENVIRONMENT)
        # No other job of any workflow names this environment: no second door to its secrets
        # (pages.yml has its own, github-pages). release-again is the upload job on a second Mac, the same steps behind
        # the same gates (A209; test_upload_mac.py). probe is the one probe Fuchs allowed on 24.12.2026 (A221 b, E30-156):
        # by hand, on main, for internal testers only (test_linux_upload.py). release-linux is the upload job without a Mac, behind the
        # same gates, and apple asks Apple what became of the build (A221 c, E30-170; test_upload_mac.py).
        doors = (("testflight.yml", "release"), ("testflight.yml", "release-again"), ("testflight.yml", "release-linux"),
                 ("testflight.yml", "apple"), ("linux-upload.yml", "probe"),
                 # Switches the one right of E30-176 on at Apple, by hand and on main (test_linux_upload.py).
                 ("linux-upload.yml", "capability"))
        for path in WORKFLOWS:
            for job, block in job_blocks(read(path)).items():
                if (os.path.basename(path), job) not in doors:
                    with self.subTest(workflow=os.path.basename(path), job=job):
                        self.assertNotIn(upload_approval.ENVIRONMENT, block)

    def test_the_apple_secrets_are_named_only_in_the_upload_job(self):
        users = []
        for path in WORKFLOWS:
            text = read(path)
            name = os.path.basename(path)
            code = "\n".join(strip_comment(line) for line in text.splitlines())
            with self.subTest(workflow=name):
                # Not around the jobs (a workflow-level env reaches every job), never all secrets
                # at once (passed on to a called workflow, or as JSON), never by a computed name.
                self.assertNotRegex(code.split("\njobs:\n", 1)[0], APPLE_SECRET)
                self.assertNotRegex(code, r"secrets:\s*inherit|toJSON\(\s*secrets\s*\)|secrets\[")
            blocks = job_blocks(text)
            if yaml is not None:
                self.assertEqual(sorted(blocks), sorted(yaml.safe_load(text)["jobs"]), name)
            users += [(name, job, sorted(set(APPLE_SECRET.findall(block)))) for job, block in blocks.items()
                      if APPLE_SECRET.search(block)]
        self.assertEqual(sorted(users), [("linux-upload.yml", "capability", sorted(APPLE_SECRETS)),
                                         ("linux-upload.yml", "probe", sorted(APPLE_SECRETS)),
                                         ("testflight.yml", "apple", sorted(APPLE_SECRETS)),
                                         ("testflight.yml", "release", sorted(APPLE_SECRETS)),
                                         ("testflight.yml", "release-linux", sorted(APPLE_SECRETS))])
        # The key that signs without Xcode (A221 b) is named by the probe and by the upload from Linux alone.
        self.assertEqual([(os.path.basename(path), job) for path in WORKFLOWS for job, block in job_blocks(read(path)).items()
                          if "secrets.DISTRIBUTION_KEY" in block],
                         [("linux-upload.yml", "setup"), ("linux-upload.yml", "probe"), ("testflight.yml", "release-linux")])
        # YAML aliases bring steps into a job that its text does not show: the jobs as GitHub reads them. release-again runs
        # the upload job's own steps (A209).
        if yaml is not None:
            for path in WORKFLOWS:
                for job, spec in yaml.safe_load(read(path))["jobs"].items():
                    if APPLE_SECRET.search(json.dumps(spec)):
                        self.assertIn((os.path.basename(path), job), [
                            ("testflight.yml", "release"), ("testflight.yml", "release-again"), ("testflight.yml", "release-linux"),
                            ("testflight.yml", "apple"), ("linux-upload.yml", "probe"), ("linux-upload.yml", "capability")])
        # The jobs before the upload need none: the first one checks the environment instead.
        text = read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))
        self.assertIn("run: python3 .github/scripts/upload_approval.py check", job_blocks(text)["check"])

    def test_the_first_job_is_the_setup_check_the_daily_build_reads(self):
        import sys
        sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
        import daily_build
        text = read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))
        check = job_blocks(text)["check"]
        self.assertIn(f"\n    name: {daily_build.CHECK_JOB}\n", "\n" + check + "\n")
        self.assertIn("\n    if: github.ref == 'refs/heads/main'\n", "\n" + check + "\n")
        self.assertIn("ready: ${{ steps.setup.outputs.ready }}", check)
        self.assertIn("\n      - name: Upload setup checked\n        id: setup\n", "\n" + check)
        # A private repository needs the owner's word that his plan has environments there
        # (upload_approval.PLAN_VARIABLE); the daily build reads the same variable.
        variable = "UPLOAD_PRIVATE_PLAN_OK: ${{ vars.UPLOAD_PRIVATE_PLAN_OK }}"
        self.assertIn(variable, check.split("- name: Upload setup checked", 1)[1].split("\n      - ", 1)[0])
        daily = read(os.path.join(ROOT, ".github", "workflows", "daily-build.yml"))
        self.assertIn(variable, daily.split("run: python3 .github/scripts/daily_build.py decide", 1)[0].rsplit("\n      - ", 1)[1])
        # Runs of before 19.11. named the job "Upload approval"; the daily build reads both.
        self.assertEqual(daily_build.CHECK_JOBS, (daily_build.CHECK_JOB, "Upload approval"))
        # The secrets' presence is checked first in the upload job, without their values in a step.
        release = job_blocks(text)["release"]
        first = release.split("\n      - ", 2)[1]
        self.assertTrue(first.startswith("name: App Store Connect secrets present"), first[:60])
        self.assertNotRegex(first, r"\$\{\{\s*secrets\.\w+\s*\}\}")
        # After a UI red reported only in this run a re-run of this job is held (Earlier attempts): the
        # message says a new run helps then (second review of Build 53, round 2, N3).
        self.assertIn("then re-run this job (after a UI red reported only in this run start a new run instead", first)
        # "Re-run all jobs" on a run that uploaded stops in its first job, and a re-run of the
        # upload job alone stops at its start, before the archive (upload_approval.py
        # not-uploaded; the tag build-<run number> exists).
        step = "\n      - name: Not uploaded by this run yet\n"
        for job, before in (("check", "- name: Choose the gate"), ("release", "- name: Earlier attempts of this run"),
                            ("release-linux", "- name: Earlier attempts of this run")):
            with self.subTest(job=job):
                block = job_blocks(text)[job]
                self.assertIn(step, "\n" + block)
                own = block.split(step.strip("\n"), 1)[1].split("\n      - ", 1)[0]
                self.assertIn("run: python3 .github/scripts/upload_approval.py not-uploaded", own)
                self.assertIn("GH_TOKEN: ${{ github.token }}", own)
                self.assertLess(block.index(step.strip("\n")), block.index(before))
        import earlier_attempts
        self.assertIn("Not uploaded by this run yet", earlier_attempts.MACHINERY_STEPS)
        # "Was testen" is set in the job that asks for Apple's answer (A221 c), whoever uploaded: no other job sets it with the key.
        self.assertEqual([job for job, block in job_blocks(text).items() if "testflight_notes.py upload" in block],
                         ["apple"])


class FreshSimulatorTests(unittest.TestCase):
    """ci.yml's "Fresh simulator" waits like a UI pass: until the simulator answers quickly
    (ui_tests.py settle). Its old criterion, a 1-minute load under 3.5, never held on the hosted
    Macs (200-850 after the boot), so the step always waited its whole 5 min."""

    def step(self):
        text = read(os.path.join(ROOT, ".github", "workflows", "ci.yml"))
        return text.split("- name: Fresh simulator (erased and booted)\n", 1)[1].split("\n      - name: ", 1)[0]

    def test_it_waits_for_a_quick_simulator_not_for_the_load(self):
        step = self.step().split("        run: |\n", 1)[1]
        self.assertIn('python3 .github/scripts/ui_tests.py settle --udid "$UDID"', step)
        self.assertNotIn("3.5", step)
        self.assertNotIn("vm.loadavg", step)
        # The StoreKit log starts after the wait, as before.
        self.assertLess(step.index("ui_tests.py settle"), step.index("> storekit-live.log"))
        self.assertLess(step.index("bootstatus"), step.index("ui_tests.py settle"))


class TestFlightWiringTests(unittest.TestCase):
    """The upload waits for the UI gate (ui_evidence.py), which reads the group jobs' names."""

    def test_no_upload_starts_by_itself(self):
        # Fable P5-15: the old testflight.yml on main uploaded the old app state, untested, on
        # every push to main (16.11.: the website merge started one). TestFlight starts by
        # workflow_dispatch only, and no workflow that can read an App Store Connect key (named,
        # or all secrets passed on with "secrets: inherit") starts on a push or a pull request. A
        # schedule may read one (asc-feedback.yml fetches feedback with its own key; it uploads
        # nothing). The one workflow that starts TestFlight by itself is the daily build
        # (decision 10 of 18.11.2026): with the small gate, on main, and its upload still waits
        # for the owner's approval (UploadApprovalTests).
        starters = {}
        for path in WORKFLOWS:
            code = "\n".join(strip_comment(line) for line in read(path).splitlines())
            if re.search(r"testflight\.yml(?:/dispatches)?\b", code) and re.search(r"workflow run|/dispatches", code):
                starters[os.path.basename(path)] = code
        self.assertEqual(sorted(starters), ["build-after-merge.yml", "daily-build.yml"])
        for name, code in starters.items():
            with self.subTest(workflow=name):
                self.assertIn("gh workflow run testflight.yml --repo \"$GITHUB_REPOSITORY\" --ref main -f gate=small -f automatic=true\n", code)
                self.assertEqual(len(re.findall(r"workflow run", code)), 1)
                self.assertNotRegex(code, r"secrets[.\[]|secrets:\s*inherit")
        self.assertIn("if: github.ref == 'refs/heads/main'", starters["daily-build.yml"])
        trigger = read(os.path.join(ROOT, ".github", "workflows", "daily-build.yml")).split("\non:\n", 1)[1].split("\n\n", 1)[0]
        # A72 step 2 (1.12.2026): no schedule any more; conductor.yml starts it on time (ConductorTests).
        self.assertEqual(re.findall(r"^  ([a-z_]+):", trigger, re.M), ["workflow_dispatch"])
        for path in WORKFLOWS:
            text = read(path)
            if "secrets.ASC_" not in text and not re.search(r"secrets:\s*inherit", text):
                continue
            trigger = text.split("\non:\n", 1)[1].split("\n\n", 1)[0]
            events = re.findall(r"^  ([a-z_]+):", trigger, re.M)
            with self.subTest(workflow=os.path.basename(path)):
                if os.path.basename(path) in ("testflight.yml", "linux-upload.yml"):
                    self.assertEqual(events, ["workflow_dispatch"])
                else:
                    self.assertNotIn("push", events)
                    self.assertNotIn("pull_request", events)
                    self.assertNotIn("pull_request_target", events)

    def test_no_workflow_waits_for_an_event_that_github_blocks(self):
        # Since 2.12.2026 GitHub fails every run of pull_request_target in a public repository before its first job (28.12.2026:
        # "Build after a merge" never started after #277). No local check knows that: the file itself is right.
        for path in WORKFLOWS:
            with self.subTest(workflow=os.path.basename(path)):
                code = "\n".join(strip_comment(line) for line in read(path).splitlines())
                self.assertNotIn("pull_request_target", code)

    def test_only_the_merge_of_a_pull_request_with_the_label_starts_the_owners_build(self):
        # A221 (28.12.2026). Second check of the first version: a push trigger never came when a squash carried "[skip ci]" of one
        # of its commits, and two merges at once could both start the same app.
        path = os.path.join(ROOT, ".github", "workflows")
        text, daily = (read(os.path.join(path, name)) for name in ("build-after-merge.yml", "daily-build.yml"))
        import sys
        sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
        import daily_build
        trigger = text.split("\non:\n", 1)[1].split("\npermissions:", 1)[0].strip("\n")
        # The script warns after a merge only when it knows this event by its name.
        self.assertEqual(trigger, f"  {daily_build.MERGE_EVENT}:\n    types: [closed]\n    branches: [main]")
        rights = [re.findall(r"^( *)permissions:(.*)\n((?:\1  .+\n)*)", "\n".join(map(strip_comment, t.splitlines())), re.M) for t in (text, daily)]
        self.assertEqual(rights[0], rights[1])
        self.assertEqual([r[2].split() for r in rights[0]], [["contents:", "read"], ["contents:", "read", "actions:", "write"]])
        self.assertEqual(job_field(text, "start", "if").strip(),
                         "${{ github.event.pull_request.merged && contains(github.event.pull_request.labels.*.name, 'build') }}")
        # One after the other with the daily build; a pull request without the label has a group of its own and replaces nothing.
        self.assertIn("concurrency:\n  group: daily-build\n  cancel-in-progress: false\n", daily)
        self.assertNotIn("\nconcurrency:", text)
        self.assertIn("    concurrency:\n      group: >-\n"
                      "        ${{ github.event.pull_request.merged && contains(github.event.pull_request.labels.*.name, 'build')\n"
                      "        && 'daily-build' || format('build-after-merge-{0}', github.run_id) }}\n"
                      "      cancel-in-progress: false\n", text)
        # Nothing of the pull request is checked out or run, and none of its words reach a command.
        job = "\n".join(strip_comment(line) for line in text.split("\njobs:\n", 1)[1].splitlines())
        self.assertEqual(re.findall(r"^ +ref: (.+)$", job, re.M), ["main"])
        self.assertNotIn("github.event", job.split("    steps:\n", 1)[1])
        self.assertNotIn("head", job)
        # The same question and the same start as the daily build.
        steps = "      - name: Something new for TestFlight\n"
        self.assertEqual(text.split(steps, 1)[1].strip(), daily.split(steps, 1)[1].strip())

    def test_upload_needs_the_ui_gate(self):
        text = read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))
        self.assertIn("python3 .github/scripts/ui_evidence.py gate", text)
        release = text.split("\n  release:\n", 1)[1].split("\n  tag:\n", 1)[0]
        self.assertIn("needs: [check, tests, ui, ui-fast, stress, release-smoke, ui-gate, tsan, release-linux]", release)
        self.assertIn("needs.ui-gate.result == 'success'", release)

    def test_upload_needs_the_thread_sanitizer(self):
        # Owner's decision 16.11.2026: Thread Sanitizer before every upload (the core on Linux).
        text = read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))
        tsan = text.split("\n  tsan:\n", 1)[1].split("\n\n  ", 1)[0]
        self.assertIn("uses: ./.github/workflows/sanitize.yml", tsan)
        release = text.split("\n  release:\n", 1)[1].split("\n  tag:\n", 1)[0]
        self.assertIn("needs.tsan.result == 'success'", release)
        sanitize = read(os.path.join(ROOT, ".github", "workflows", "sanitize.yml"))
        self.assertNotIn("pull_request", sanitize)
        self.assertNotIn("push:", sanitize)
        self.assertIn("swift test --sanitize=thread", sanitize)
        self.assertIn("-enableThreadSanitizer YES", sanitize)
        nightly = read(os.path.join(ROOT, ".github", "workflows", "nightly.yml"))
        self.assertIn("uses: ./.github/workflows/sanitize.yml", nightly)

    def test_fast_gate_owner_switch_only_with_his_words(self):
        # The owner's switch (his decision of 2.12.2026, 19:03: "Bau sofort einen Schalter ein"; 19:05: only on
        # demand): only the fast gate's path check (fast_gate.py) yields, and only to his own words, read through env
        # (never written into the script) and checked by owner_gate.py words (at least 20 characters without the
        # spaces, their date; second review of 2.12.2026, K1; run in test_owner_gate.py). Every test still runs.
        text = read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))
        self.assertIn("owner_word", workflow_inputs(text))
        self.assertEqual(text.count("inputs.owner_word"), 2)
        self.assertIn("OWNER_WORD: ${{ inputs.owner_word }}", text)
        self.assertIn("run: python3 .github/scripts/owner_gate.py words", text)
        self.assertIn("OWNER_WORD: ${{ steps.words.outputs.words }}", text)
        self.assertIn('if [ -n "$OWNER_WORD" ]; then', text)
        self.assertIn("python3 .github/scripts/fast_gate.py check", text)
        self.assertEqual(job_field(text, "ui-fast", "if"),
                         "${{ needs.check.outputs.ready == 'true' && needs.check.outputs.gate == 'fast' }}")

    def test_owner_build_only_on_earlier_greens(self):
        # The owner build (his word of 2.12.2026, 19:10 and 19:11: "Die Prüfungen waren schon grün", "sofort"): no
        # test job runs, the gate needs his words, and the UI gate must find this app's full flow and its stress pass
        # of 10,000 photos green from an earlier run, and since the second review (S1, S2, E30-36) CI, TSan and the
        # Release smoke test green in an earlier TestFlight run of it and nothing of it red (owner_gate.py, its
        # behaviour in test_owner_gate.py); the build stays internal.
        text = read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))
        self.assertIn('the gate owner needs the owner\'s words in owner_word (at least 20 characters)', text)
        self.assertIn("python3 .github/scripts/owner_gate.py gate --groups flow-full --stress 10000-15", text)
        self.assertIn('if [ "$GATE" = fast ] || [ "$GATE" = small ] || [ "$GATE" = owner ]; then', text)
        for job in ("tests", "tsan", "release-smoke"):
            self.assertIn("needs.check.outputs.gate != 'owner'", job_field(text, job, "if"))
        self.assertIn("needs.ui-gate.result == 'success'", job_field(text, "release", "if"))

    def test_nothing_skips_the_tests_before_an_upload(self):
        # G5-02/G6-02: the owner decided on 17.11. to remove the emergency input "force", which
        # uploaded a TestFlight build without running any test. No workflow has an input or a
        # flag to skip tests or the gate, and every job before the upload runs on the results of
        # the one before it alone.
        for path in WORKFLOWS:
            text = read(path)
            code = "\n".join(strip_comment(line) for line in text.splitlines())
            with self.subTest(workflow=os.path.basename(path)):
                self.assertEqual([name for name in workflow_inputs(text) if SKIP_INPUT.search(name)], [])
                self.assertEqual([line.strip() for line in code.splitlines() if SKIP_MARK.search(line)], [])
        # Scripts: no flag that lets a run through without tests ("--forced" in earlier_attempts.py
        # and testflight_notes.py). ui_tests.py --skip names single tests that another group runs
        # (ui-groups.json); the UI gate needs every group green, or with --groups the groups of the
        # small gate (the daily build, decision 10 of 18.11.2026; checked below).
        for path in glob.glob(os.path.join(ROOT, ".github", "scripts", "*.py")):
            with self.subTest(script=os.path.basename(path)):
                flags = re.findall(r"add_argument\(\s*[\"']--([\w-]+)[\"']", read(path))
                self.assertEqual([f for f in flags if re.search(r"(?i)force|untested|skip[-_]?(?:tests?|gate)|no[-_]?tests?", f)], [])
        text = read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))
        # The owner build (gate owner, his word of 2.12.2026) runs no test job: it uploads an app whose full flow and
        # stress pass are green from an earlier run (test_owner_build_only_on_earlier_greens).
        self.assertEqual(job_field(text, "tests", "if"), "needs.check.outputs.ready == 'true' && needs.check.outputs.gate != 'owner'")
        # The UI flow waits for a green CI; the stress pass runs beside CI since A166 (22.12.2026), and only its upload
        # (jobs ui-gate and release, played through below) waits for both.
        self.assertEqual([need.strip() for need in job_field(text, "ui", "needs").strip("[]").split(",")], ["check", "tests"])
        self.assertEqual(job_field(text, "stress", "needs"), "check")
        # Three gates. Big and small (the owner's decision 10 of 18.11.2026) differ only in the UI
        # groups, and both have the stress pass (the owner's rule of 17.11. and decision 4). The
        # fast gate (the owner's decision of 26.11.2026) has the UI smoke test (job ui-fast)
        # instead of the UI flow and no stress pass; CI, Thread Sanitizer, the Release smoke test
        # and the UI gate it has like the others. Evaluated for every gate and every result: the
        # upload and the UI gate run only when exactly the jobs of that gate are green.
        # Without the job tests before it, it names itself what tests names: a ready check and not the owner gate.
        self.assertEqual(job_field(text, "stress", "if"),
                         "${{ needs.check.outputs.ready == 'true' && needs.check.outputs.gate != 'fast' && "
                         "needs.check.outputs.gate != 'owner' && needs.check.outputs.light != 'true' }}")
        self.assertEqual(job_field(text, "ui", "if"), "${{ needs.check.outputs.gate != 'fast' }}")
        self.assertEqual(job_field(text, "ui-fast", "if"),
                         "${{ needs.check.outputs.ready == 'true' && needs.check.outputs.gate == 'fast' }}")
        stress = job_blocks(text)["stress"]
        self.assertIn("photos: '10000'", stress)
        self.assertIn("minutes: '15'", stress)
        self.assertIn("smoke: true", job_blocks(text)["ui-fast"])
        self.assertIn("quick: false", job_blocks(text)["ui-fast"])
        always = ("tests", "release-smoke", "ui-gate", "tsan")
        need_of = {"big": ("ui", "stress"), "small": ("ui", "stress"), "fast": ("ui-fast",)}
        jobs = ("tests", "ui", "ui-fast", "stress", "release-smoke", "ui-gate", "tsan")
        # A red UI flow or UI smoke test is judged by the UI gate, which counts a red that .github/ui-report-only.json
        # covers as reported and blocks every other red (Build 53, 2.12.2026: run 46803029597 skipped its gate, so a
        # red that the list covered stopped the upload; Build53GateTests). Cancelled or skipped, nothing runs.
        judged = ("ui", "ui-fast")
        for job, own in (("ui-gate", ("tests",)), ("release", always)):
            rule = job_field(text, job, "if")
            self.assertTrue(rule.startswith("${{ ") and rule.endswith(" }}"), rule)
            expr = rule[4:-3]
            self.assertNotIn("inputs.", rule)
            for gate in ("big", "small", "fast"):
                for broken, outcome in [(None, "")] + [(j, o) for j in jobs for o in ("failure", "cancelled", "skipped")]:
                    with self.subTest(job=job, gate=gate, red=broken, outcome=outcome):
                        # The Mac way; the Linux way has the same gates (test_upload_mac.py).
                        needs = {"check": {"outputs": {"ready": "true", "gate": gate}}, "release-linux": {"result": "skipped"}}
                        for j in jobs:
                            needs[j] = {"result": outcome if j == broken else "success"}
                        # The jobs a gate does not have are skipped.
                        for j in ("ui", "stress") if gate == "fast" else ("ui-fast",):
                            if j != broken:
                                needs[j] = {"result": "skipped"}
                        required = set(own) | set(need_of[gate])
                        expected = (broken is None or broken not in required
                                    or (broken in judged and outcome == "failure"))
                        self.assertEqual(bool(gh_expr(expr.replace("!cancelled()", "true"), {"needs": needs})),
                                         expected)
        check = job_blocks(text)["check"]
        self.assertIn("GATE: ${{ inputs.gate || 'big' }}", check)
        self.assertIn("big) groups=\"$UI_GROUPS\"; checked=\"\" ;;", check)
        # E30-33 (1), P1: the UI flow runs only those of the small gate's groups without a green for exactly this
        # state ("auto" with their names); the gate checks both.
        # With the switch of A184 the groups of the small gate only (test_small_gate.py plays every gate through).
        self.assertIn("if [ -n \"$LIGHT_GROUPS\" ]; then SMALL_GATE_GROUPS=\"$LIGHT_GROUPS\"; light=true; fi\n"
                      "              groups=\"auto $SMALL_GATE_GROUPS\"; checked=\"$SMALL_GATE_GROUPS\" ;;", check)
        self.assertIn("fast) groups=\"\"; checked=\"\" ;;", check)
        self.assertIn("*) echo \"::error title=Gate::unknown gate $GATE (big, small, fast or owner)\"; exit 1 ;;", check)
        # The fast gate is refused for risky changes, in the check job before any Mac starts.
        self.assertIn("python3 .github/scripts/fast_gate.py check", check)
        self.assertIn("fetch-tags: true", check)
        self.assertIn("gate --smoke-only", job_blocks(text)["ui-gate"])

    def test_the_small_gate_is_flow_full_and_the_small_iphone(self):
        # docs/TESTFLIGHT.md ("Zwei Tore"): flow-full and contrast (since S5, 29.11., the
        # accessibility walk is image tests in CI's macOS job and Apple's audit one test in
        # contrast); both start after CI, the stress pass beside it (A166).
        # The gate checks both groups, whether the UI flow ran them or reused a green (P1).
        import json
        text = read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))
        small = re.search(r"\n          SMALL_GATE_GROUPS: (.+)\n", text).group(1).split()
        # undo: the tests that take albums back, until A184 (23.12.2026) in the group device and no part of this gate.
        self.assertEqual(small, ["flow-full", "undo", "contrast"])
        with open(os.path.join(ROOT, ".github", "ui-groups.json"), encoding="utf-8") as f:
            names = [g["group"] for g in json.load(f)["groups"]]
        self.assertLess(set(small), set(names))
        jobs = job_blocks(text)
        self.assertIn("groups: ${{ needs.check.outputs.ui_groups }}", jobs["ui"])
        self.assertIn("GATE_GROUPS: ${{ needs.check.outputs.gate_groups }}", jobs["ui-gate"])
        self.assertIn('python3 .github/scripts/ui_evidence.py gate --groups "$GATE_GROUPS"', jobs["ui-gate"])

    def test_the_skip_check_finds_force_and_nothing_else(self):
        # Second review of 51e72f3: harmless "--force" flags of other tools are no skip, a
        # re-added input is found by both ways of reading the inputs, "#" in quotes is no comment.
        for harmless in ("git push --force-with-lease origin HEAD", "codesign --force --sign - App.app",
                         "xcrun simctl io booted recordVideo --force out.mp4"):
            self.assertIsNone(SKIP_MARK.search(harmless), harmless)
        for skip in ("if: inputs.force", "if: ${{ !inputs.skip_ui }}", "FORCED: yes", "echo untested", "      force:",
                     "if: vars.FORCE_UPLOAD == 'true'", "if: env.SKIP_TESTS != '1'", "${{ inputs['skip_ui'] }}",
                     "run: SKIP_TESTS=1 make"):
            self.assertIsNotNone(SKIP_MARK.search(skip), skip)
        sample = ("name: X\n\non:\n  workflow_dispatch:\n\n    inputs:\n      # an emergency switch\n\n      force:\n"
                  "        type: boolean\n      ui_groups:\n        type: string\n  workflow_call:\n    inputs:\n"
                  "      skip_gate: {type: boolean}\n\njobs:\n  a:\n    runs-on: x\n")
        self.assertEqual(workflow_inputs(sample), ["force", "ui_groups", "skip_gate"])
        self.assertEqual(workflow_inputs(sample, plain=True), ["force", "ui_groups", "skip_gate"])
        for path in WORKFLOWS:
            with self.subTest(workflow=os.path.basename(path)):
                self.assertEqual(workflow_inputs(read(path), plain=True), workflow_inputs(read(path)))
        self.assertEqual(strip_comment('run: echo "a # b" \'c # d\' # note'), 'run: echo "a # b" \'c # d\' ')
        self.assertEqual(strip_comment("url: https://x.example/#anchor"), "url: https://x.example/#anchor")

    def test_ui_flow_plans_its_groups(self):
        text = read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))
        self.assertIn("python3 .github/scripts/ui_evidence.py plan", text)
        self.assertIn("matrix: ${{ fromJSON(needs.plan.outputs.matrix) }}", text)
        self.assertIn("- name: Plan the UI groups", text)

    def test_ui_flow_ends_in_a_verdict_and_quick_never_uploads(self):
        text = read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))
        verdict = text.split("\n  verdict:\n", 1)[1].split("\n  summary:\n", 1)[0]
        # The nightly run is never quick, also when started on time with the input night (A72).
        quick = "(!inputs.release && github.event_name != 'pull_request' && inputs.quick && !inputs.night)"
        draft = "(github.event_name == 'pull_request' && github.event.pull_request.draft)"
        # ci_gate.py and the merge look for "UI verdict (full)"; the gate runs also when no group
        # ran. Since stage 1 (26.11.2026) a ready pull request's run is full, a draft's the smoke test.
        # Since 27.11. the nightly run's verdict is "night" (ci_gate.py never takes it).
        self.assertIn(f"name: UI verdict (${{{{ {draft} && 'smoke' || ({quick} && 'quick' || "
                      f"((github.event_name == 'schedule' || inputs.night) && 'night' || 'full')) }}}})", verdict)
        # Runs also without a plan and is red then: a skipped required check counts as passed
        # (S7 second review 30.11.: a crashed plan or a Dependabot pull request merged untested).
        self.assertIn("if: ${{ !cancelled() && !inputs.release }}", verdict)
        self.assertNotIn("needs.plan.result == 'success'", verdict.split("steps:", 1)[0])
        plan_ran = verdict.split("- name: Plan ran", 1)[1].split("- name:", 1)[0]
        self.assertIn('[ "$PLAN" = success ] || {', plan_ran)
        self.assertIn("exit 1", plan_ran)
        self.assertLess(verdict.index("- name: Plan ran"), verdict.index("- name: macOS core tests with hard time limits"))
        self.assertIn("python3 .github/scripts/ui_evidence.py gate ${UI_QUICK:+--quick}", verdict)
        self.assertIn(f"UI_QUICK: ${{{{ {quick} && 'true' || '' }}}}", text)
        self.assertIn(f"UI_SMOKE: ${{{{ ({draft} || inputs.smoke) && 'true' || '' }}}}", text)
        self.assertIn("plan --groups \"$UI_GROUPS\" ${UI_QUICK:+--quick} ${UI_SMOKE:+--smoke}", text)
        # A draft's verdict checks the smoke test only; every other run checks the groups.
        self.assertIn("- name: Smoke test green (draft)", verdict)
        gate_step = verdict.split("- name: UI groups green for this app and test code\n", 1)[1]
        # Not for documentation only either (rebuild stage S7, DocsOnlyPullRequestTests).
        self.assertTrue(gate_step.startswith(f"        if: ${{{{ !{draft} && needs.plan.outputs.docs_only != 'true' }}}}\n"))
        # The hard macOS core tests belong to every full run, a ready pull request's too.
        core = text.split("\n  core-macos:\n", 1)[1].split("\n  build:\n", 1)[0]
        # Not where the plan says off: with the full gate at night (27.11.: large-library only), with the small gate in a
        # pull request's run (A184, ui_groups.Groups.core_here, test_small_gate.py).
        # A75 (1.12.2026): not when the plan reused its green for exactly its key.
        self.assertEqual(ReadyPullRequestTests.condition(text, "core-macos"),
                         f"needs.plan.result == 'success' && needs.plan.outputs.docs_only != 'true' && !inputs.release "
                         f"&& (!inputs.quick || inputs.night) && !{draft} "
                         f"&& needs.plan.outputs.core != 'reuse' && needs.plan.outputs.core != 'off'")
        self.assertIn("      ALBUMIST_TIMING: hard\n", core)
        self.assertIn("    types: [opened, synchronize, reopened, ready_for_review]\n", text)
        self.assertIn("TEST_RUNNER_ALBUMIST_UI_QUICK: ${{ matrix.quick && '1' || '' }}", text)
        testflight = read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))
        # Full, never --quick; the stress pass of 10,000 photos too (decision 20.11.2026, 17:20). The big gate
        # builds for testers and the App Store, so report-only entries need the owner's release (E30-15).
        self.assertIn('python3 .github/scripts/ui_evidence.py gate --stress 10000-15 --testers "${red[@]}"\n', testflight)
        self.assertIn('python3 .github/scripts/ui_evidence.py gate --groups "$GATE_GROUPS" "${stress[@]}" "${red[@]}"\n',
                      testflight)
        self.assertIn('stress=(--stress 10000-15)\n              if [ "$LIGHT" = true ]; then stress=(); fi', testflight)
        self.assertIn("      release: true\n      quick: false\n", testflight)

    def test_pull_request_runs_name_their_merge_commit(self):
        import sys
        sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
        import ui_evidence
        text = read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))
        self.assertIn("format('[merge {0}] {1}', github.sha, github.event.pull_request.title)", text)
        run = {"event": "pull_request", "display_title": "[merge " + "a" * 40 + "] Some PR", "head_sha": "b" * 40}
        self.assertEqual(ui_evidence.tested_sha(run), "a" * 40)

    def test_the_pass_deadline_and_the_evidence_follow_the_job_limit(self):
        import sys
        sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
        import ui_evidence
        text = read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))
        group = text.split("\n  ui:\n", 1)[1].split("\n  verdict:\n", 1)[0]
        limit = int(re.search(r"\n    timeout-minutes: (\d+)\n", group).group(1))
        self.assertEqual(limit, ui_evidence.GROUP_TIMEOUT_MINUTES)
        self.assertIn(f'--deadline "$((UI_JOB_START + ({limit} - 12) * 60))"', group)
        self.assertLess(group.index("UI_JOB_START=$(date +%s)"), group.index("- name: Run UI tests"))

    def test_ui_groups_keep_their_test_output(self):
        # Z13: the verdict reads build/ui-tests-out.txt when GitHub stored no job log. tee opens
        # the file at once, so build/ must exist before the pipeline (review of d659da90); the
        # upload is machinery, so a failed upload never blocks "Re-run failed jobs".
        import sys
        sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
        import earlier_attempts
        text = read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))
        run = text.split("- name: Run UI tests\n", 1)[1].split("\n      - name: ", 1)[0]
        self.assertIn("| tee build/ui-tests-out.txt", run)
        made = re.search(r"^\s*mkdir -p build$", run, re.M)
        self.assertIsNotNone(made, "build/ is made on a line of its own")
        self.assertLess(made.start(), run.index("| tee build/ui-tests-out.txt"))
        self.assertIn("status=${PIPESTATUS[0]}", run)
        upload = text.split("- name: Upload test output\n", 1)[1].split("\n      - name: ", 1)[0]
        self.assertIn("path: build/ui-tests-out.txt", upload)
        self.assertIn("if: always()", upload)
        self.assertIn("continue-on-error: true", upload)
        self.assertIn("name: ui-out-${{ matrix.group }}${{ github.job == 'ui-replace' && '-replacement' || '' }}"
                      "-attempt-${{ github.run_attempt }}", upload)
        self.assertTrue(earlier_attempts.is_machinery("Upload test output"))

    def test_ui_flow_checkouts_keep_no_token(self):
        for step in re.split(r"\n\s+- ", read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))):
            if "actions/checkout@" in step:
                with self.subTest(step=step[:80]):
                    self.assertIn("persist-credentials: false", step)

    def test_machinery_steps_exist(self):
        import sys
        sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
        import earlier_attempts
        names = set()
        for path in WORKFLOWS:
            names |= set(re.findall(r"\n\s+(?:- )?name: (.+)", read(path)))
        for step in earlier_attempts.MACHINERY_STEPS - {"Set up job", "Initialize containers", "Stop containers",
                                                         "Complete job"}:
            with self.subTest(step=step):
                self.assertIn(step, names)


def job_steps(text, job):
    """[(name, if, run)] of a job's steps, read by indentation (comments left out). A folded
    "if: >-" is joined into one line."""
    steps = []
    for chunk in re.split(r"\n      - ", "\n" + job_blocks(text)[job])[1:]:
        lines = chunk.splitlines()
        fields, i = {}, 0
        keyed = [(lines[0], 0)] + [(line[8:], n) for n, line in enumerate(lines[1:], 1)
                                   if line.startswith("        ") and not line.startswith("         ")]
        for line, n in keyed:
            found = re.match(r"([a-z-]+):(?: (.*))?$", line)
            if not found or found.group(1) in fields:
                continue
            value = (found.group(2) or "").strip()
            if value in (">-", ">", "|"):
                more = []
                for later in lines[n + 1:]:
                    if not later.strip():
                        continue  # an empty line, or a comment line of the script (left out)
                    if not later.startswith("          "):
                        break
                    more.append(later.strip())
                value = (" " if value.startswith(">") else "\n").join(more)
            fields[found.group(1)] = value
        steps.append((fields.get("name", ""), " ".join(fields.get("if", "").split()), fields.get("run", "")))
    return steps


class StringsExportTests(unittest.TestCase):
    """E30-33 (3), Fuchs 2.12.2026: the strings export for translation (no test, about 5.6 Mac minutes each) runs only
    in the daily build (testflight.yml calls ci.yml with release and, for the small gate, texts; the fast and the big gate
    export none since E30-121, 23.12.2026) or in a run of CI by hand, never on main, a draft or a pull request. The Texte strands take it from the daily build (docs/TESTFLIGHT.md, "Texte-Export")."""

    def test_only_the_daily_build_and_a_run_by_hand_export_the_strings(self):
        ci = read(os.path.join(ROOT, ".github", "workflows", "ci.yml"))
        conditions = {name: cond for name, cond, _ in job_steps(ci, "ios")
                      if name in ("Export strings for translation", "Upload strings")}
        self.assertEqual(len(conditions), 2)
        self.assertEqual(len(set(conditions.values())), 1, conditions)
        condition = conditions["Export strings for translation"]
        self.assertTrue(condition.startswith("success() && "), condition)
        expr = condition[len("success() && "):]

        def exports(event, inputs, udid="ABC"):
            return bool(gh_expr(expr, {"github": {"event_name": event}, "inputs": inputs,
                                       "steps": {"sim": {"outputs": {"udid": udid}}}}))
        self.assertTrue(exports("workflow_dispatch", {"release": True, "texts": True}))  # the daily build
        self.assertFalse(exports("workflow_dispatch", {"release": True, "texts": False}))  # a TestFlight run with another gate
        self.assertTrue(exports("workflow_dispatch", {}))  # CI by hand
        self.assertFalse(exports("push", {}))  # main
        self.assertFalse(exports("pull_request", {}))  # a draft's push
        self.assertFalse(exports("workflow_dispatch", {"release": True, "texts": True}, udid=""))  # no simulator: nothing was built
        caller = read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))
        self.assertRegex(caller, r"uses: \./\.github/workflows/ci\.yml\n(?:.*\n){0,6}?\s+release: true\n")
        texts = re.search(r"\n      texts: \$\{\{ (.*) \}\}\n", caller).group(1)
        for gate, wanted in (("small", True), ("fast", False), ("big", False)):
            self.assertEqual(bool(gh_expr(texts, {"needs": {"check": {"outputs": {"gate": gate}}}})), wanted, gate)


class CompileFirstTests(unittest.TestCase):
    """Tempo plan 20.11.: CI's Mac job compiles the app, its unit tests and the UI tests before
    the macOS core tests and the fresh simulator, so a compile error only the Mac finds is red
    within minutes (61e9b8c was red after 27 min). Every step stays."""

    def test_the_mac_job_builds_before_it_tests(self):
        ci = read(os.path.join(ROOT, ".github", "workflows", "ci.yml"))
        steps = job_steps(ci, "ios")
        names = [name for name, _, _ in steps]
        for name in ("Build app and its tests", "Build UI tests", "Core tests (macOS)",
                     "Fresh simulator (erased and booted)", "Build and test app", "Export strings for translation"):
            self.assertIn(name, names)
        order = [names.index(n) for n in ("Pick simulator", "Build app and its tests", "Build UI tests",
                                          "Core tests (macOS)", "Fresh simulator (erased and booted)", "Build and test app")]
        self.assertEqual(order, sorted(order))
        runs = {name: run for name, _, run in steps}
        first = runs["Build app and its tests"]
        self.assertRegex(first, r"xcodebuild build-for-testing\b")
        self.assertIn("-scheme Albumist\n", first.replace(" \\", ""))
        # The same build settings as the test step, so that one compiles nothing again.
        test = runs["Build and test app"]
        for setting in ("COMPILER_INDEX_STORE_ENABLE=NO", "CODE_SIGNING_ALLOWED=NO"):
            self.assertIn(setting, first)
            self.assertIn(setting, test)
            self.assertIn(setting, runs["Build UI tests"])
        # A failed build is red: no "|| true" after the build, and it is no machinery step.
        self.assertIn("exit 1", first)
        self.assertIn("tail -30 ../build-log.txt", first)
        # Second review of ci/tempo (S3): only the app build's failure stops the core tests and
        # the app tests, a failed "Build UI tests" does not.
        rules = {name: rule for name, rule, _ in steps}
        for name in ("Build the core and its tests (macOS)", "Fresh simulator (erased and booted)", "Build and test app"):
            with self.subTest(step=name):
                self.assertIn("!cancelled()", rules[name])
                self.assertIn("steps.appbuild.outcome == 'success'", rules[name])
        # The core tests run on the core's own build (A39 review), which follows the app build.
        self.assertIn("!cancelled()", rules["Core tests (macOS)"])
        self.assertIn("steps.corebuild.outcome == 'success'", rules["Core tests (macOS)"])
        # Z505 (23.12.2026): core tests that are red or were stopped must not keep the app's own tests from running (run
        # 51405948142). The job stays red through its core step: nothing lets that step's red pass.
        results = {"appbuild": "success", "corebuild": "success", "fresh": "success", "sim": "success"}
        for core, step in itertools.product(("success", "failure"), ("Fresh simulator (erased and booted)", "Build and test app",
                                                                     "Screen images in German")):
            with self.subTest(core=core, step=step):
                context = {"steps": {k: {"outcome": v, "outputs": {}} for k, v in dict(results, core=core).items()}}
                self.assertIs(bool(gh_expr(rules[step].strip("${} "), context)), True)
        core = job_blocks(ci)["ios"].split("\n      - name: Core tests (macOS)\n", 1)[1].split("\n      - name:", 1)[0]
        self.assertNotIn("continue-on-error", core)
        self.assertNotIn("|| true", core)
        self.assertIn("id: appbuild", ci)
        import importlib.util
        spec = importlib.util.spec_from_file_location(
            "earlier_attempts", os.path.join(ROOT, ".github", "scripts", "earlier_attempts.py"))
        earlier_attempts = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(earlier_attempts)
        self.assertFalse(earlier_attempts.is_machinery("Build app and its tests"))
        self.assertFalse(earlier_attempts.is_machinery("Build UI tests"))


class ScreenImageLanguageTests(unittest.TestCase):
    """S5 (29.11.2026): String(localized:) follows the run's language, not the view's locale, so
    the image tests draw the English variants in the English app test run and the German ones in
    a second pass in German. Both Mac jobs that run the app tests have both passes."""

    def test_both_languages_are_drawn_in_their_own_run(self):
        for workflow, job in (("ci.yml", "ios"), ("ui.yml", "core-macos")):
            text = read(os.path.join(ROOT, ".github", "workflows", workflow))
            runs = {name: (rule, run) for name, rule, run in job_steps(text, job)}
            with self.subTest(workflow=workflow):
                self.assertIn("TEST_RUNNER_ALBUMIST_SCREEN_LANGUAGE=en xcodebuild test \\", runs["Build and test app"][1])
                rule, german = runs["Screen images in German"]
                self.assertIn("TEST_RUNNER_ALBUMIST_SCREEN_LANGUAGE=de xcodebuild test-without-building", german)
                self.assertIn("-only-testing:AlbumistTests/ScreenImageTests", german)
                self.assertIn("-testLanguage de -testRegion DE", german)
                self.assertTrue(german.rstrip().endswith("exit $status"), "a red German pass is red")
                self.assertEqual(rule, runs["Build and test app"][0])
                self.assertNotIn("|| true", german)
                # A pass that ran no screen is red (second review of S5, round 1), and it has a
                # limit of its own inside the job's.
                # screen_pass.py, tested against real Mac output (test_screen_pass.py, A71).
                self.assertIn('python3 ../.github/scripts/screen_pass.py ../screen-images-de.txt --status "$status"\nstatus=$?', german)
                block = text.split("      - name: Screen images in German\n", 1)[1].split("\n      - name:", 1)[0]
                # One limit for both (23.12.2026: 15 in ui.yml stopped a slow Mac whose pictures were all right).
                self.assertRegex(block, rf"\n        timeout-minutes: {IosJobTimeLimitTests.LIMITS['Screen images in German']}\n")
        source = read(os.path.join(ROOT, "App", "AlbumistTests", "ScreenRendering.swift"))
        self.assertIn("all.filter { $0.english == (runLanguage == \"en\") }", source)
        tests = read(os.path.join(ROOT, "App", "AlbumistTests", "ScreenImageTests.swift"))
        self.assertIn("@Test(arguments: ScreenVariant.forThisRun)", tests)
        self.assertIn('ProcessInfo.processInfo.environment["ALBUMIST_SCREEN_LANGUAGE"]', tests)


class KnownRedTests(unittest.TestCase):
    """Tempo plan 20.11.: a group already red for this app and test code shows as a red check at
    minute one (ui.yml "UI known red"), the groups still run and the verdict decides as before."""

    def test_the_known_red_job(self):
        ui = read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))
        jobs = job_blocks(ui)
        self.assertIn("known-red", jobs)
        self.assertEqual(job_field(ui, "known-red", "needs").strip(), "plan")
        rule = job_field(ui, "known-red", "if")
        self.assertIn("needs.plan.outputs.known_red != ''", rule)
        self.assertIn("!inputs.release", rule)
        self.assertIn("known_red: ${{ steps.plan.outputs.known_red }}", jobs["plan"])
        steps = job_steps(ui, "known-red")
        self.assertEqual(len(steps), 1)
        self.assertTrue(steps[0][2].rstrip().endswith("exit 1"), "the job fails")
        # Nothing else waits for it: the groups and the verdict run as before.
        for job in ("build", "ui", "verdict", "summary"):
            with self.subTest(job=job):
                self.assertNotIn("known-red", job_field(ui, job, "needs"))
        # Its red is a verdict, not machinery: "Re-run failed jobs" does not hide it.
        import importlib.util
        spec = importlib.util.spec_from_file_location(
            "earlier_attempts", os.path.join(ROOT, ".github", "scripts", "earlier_attempts.py"))
        earlier_attempts = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(earlier_attempts)
        self.assertFalse(earlier_attempts.is_machinery(steps[0][0]))


class FullPassBeforeMergeTests(unittest.TestCase):
    """The owner's decision of 20.11.2026, 17:12: the full UI pass runs once before the merge, its
    verdict checks that the merge brings exactly the tested content, and TestFlight takes its
    greens by content (ui_evidence.py) instead of running the groups again."""

    def test_the_full_verdict_checks_the_merge_content(self):
        ui = read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))
        steps = job_steps(ui, "verdict")
        rules = {name: rule for name, rule, _ in steps}
        runs = {name: run for name, _, run in steps}
        merge = "Merge content same as this commit"
        self.assertIn(merge, rules)
        self.assertIn("python3 .github/scripts/ui_evidence.py merge-content --base origin/main", runs[merge])
        for part in ("github.event_name == 'workflow_dispatch'", "!inputs.quick", "github.ref != 'refs/heads/main'"):
            self.assertIn(part, rules[merge])
        # The gate itself is unchanged: full unless quick.
        self.assertIn("python3 .github/scripts/ui_evidence.py gate ${UI_QUICK:+--quick}",
                      runs["UI groups green for this app and test code"])
        # The checkout has main's history (merge-tree needs origin/main).
        self.assertIn("fetch-depth: 0", job_blocks(ui)["verdict"])

    def test_testflight_still_runs_and_gates_every_group(self):
        tf = read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))
        jobs = job_blocks(tf)
        # Groups "auto": only those without a full green for this content run; the gate checks
        # every group of the big gate, full (no --quick anywhere in the TestFlight run).
        self.assertIn("default: auto", tf)
        self.assertIn('python3 .github/scripts/ui_evidence.py gate --groups "$GATE_GROUPS"', jobs["ui-gate"])
        self.assertNotIn("--quick", tf)
        self.assertIn("stress", jobs)
        self.assertIn("release-smoke", jobs)


class HangLimitTests(unittest.TestCase):
    """20.11.2026: the core tests hung 30 min until the job's limit; every swift test step now runs
    under swift_test_watch.py, which names the tests still running before the step's limit."""

    def test_every_core_test_step_is_watched(self):
        ci = read(os.path.join(ROOT, ".github", "workflows", "ci.yml"))
        ui = read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))
        watched = 0
        for text, job in ((ci, "core-linux-part"), (ci, "ios"), (ui, "core-linux-part"), (ui, "core-macos")):
            for name, _, run in job_steps(text, job):
                if "swift test" not in run and "core_parts.py test" not in run:
                    continue
                with self.subTest(job=job, step=name):
                    self.assertIn("python3 .github/scripts/swift_test_watch.py --minutes", run)
                    minutes = float(re.search(r"--minutes (\d+(?:\.\d+)?)", run).group(1))
                    block = "\n" + text.split(f"- name: {name}\n", 1)[1].split("\n      - ", 1)[0]
                    limit = re.search(r"\n        timeout-minutes: (\d+)", block)
                    self.assertIsNotNone(limit, "the step has its own timeout-minutes")
                    # The watchdog reports (and gives the backtrace a minute) before GitHub kills.
                    self.assertLessEqual(minutes + 2, int(limit.group(1)))
                    watched += 1
        # ci: the parts of the core tests on Linux, the load test among them (core_parts.py), and macOS core; ui: the parts
        # (Linux, the merge gate). The macOS load test left core-macos with A100 1e (2.12.2026), the macOS core tests with
        # A176 (22.12.2026); both run on the Mac at night (nightly.yml), the core tests also before every upload (ci.yml,
        # called by testflight.yml).
        self.assertEqual(watched, 3)
        # 26.11.2026 (runs 45903536608, 45906029051): the Linux build is a step of its own, so the
        # watchdog times the tests alone and a slow build never stops tests that passed.
        for text, script in ((ci, "core_cache.py"), (ui, "core_parts.py")):  # T39: CI's build with the compiler's store
            steps = job_steps(text, "core-linux-part")
            names = [name for name, _, _ in steps]
            runs = dict((name, run) for name, _, run in steps)
            with self.subTest(file="ci" if text is ci else "ui"):
                self.assertEqual(runs["Build the core and its tests"], f'python3 .github/scripts/{script} build "$PART"')
                self.assertLess(names.index("Build the core and its tests"), names.index("Build and test"))
                self.assertTrue(runs["Build and test"].endswith(' -- python3 .github/scripts/core_parts.py test "$PART"'))
        # The same on the Mac (A39 review): the core's build before the watched tests.
        steps = job_steps(ci, "ios")
        build = [name for name, _, _ in steps].index("Build the core and its tests (macOS)")
        watched = [i for i, (_, _, run) in enumerate(steps) if "swift_test_watch.py" in run and "swift test" in run]
        self.assertTrue(watched and build < watched[0])
        self.assertIn("swift test --skip-build --parallel", steps[watched[0]][2])
        # The Linux container installs python3 for it.
        for text in (ci, ui):
            self.assertIn("apt_install.sh libsqlite3-dev python3", text)

    def test_the_nightly_load_tests_are_watched(self):
        # BEFUNDE Z72 (second review of A100 1e): since 1e the nightly run has the only load test on a Mac. A hang
        # there held the Mac until the job's 75 minutes and named no test; now the watchdog names it before the
        # step's own limit, and the step shows the time lines (TIMING_). The watchdog writes TEST_HANG and its ::error to
        # the step's own output, not to load.log (second review of 1d, K6), so the grep need not look for them.
        text = read(os.path.join(ROOT, ".github", "workflows", "nightly.yml"))
        for job, more in (("core-linux", "|twoThousandPhotosOneByOneAndSideBySide"), ("macos", "")):
            with self.subTest(job=job):
                run = dict((name, run) for name, _, run in job_steps(text, job))["Load tests"]
                self.assertIn("ALBUMIST_LOAD_TEST=1 python3 .github/scripts/swift_test_watch.py --minutes", run)
                # One test at a time (BEFUNDE Z287): their wall-clock limits assume an otherwise idle machine, and
                # side by side the catch-up was measured next to the journal's 100,000 photos every night.
                self.assertIn(f'swift test --skip-build --no-parallel --filter "LoadTests|JournalLoadTests{more}"', run)
                self.assertIn('grep -E "LOAD_|TIMING_|passed|failed|error"', run)
                self.assertIn("exit $status", run)
                minutes = float(re.search(r"--minutes (\d+(?:\.\d+)?)", run).group(1))
                block = "\n" + job_blocks(text)[job].split("- name: Load tests\n", 1)[1].split("\n      - ", 1)[0]
                limit = re.search(r"\n        timeout-minutes: (\d+)", block)
                self.assertIsNotNone(limit, "the step has its own timeout-minutes")
                self.assertLessEqual(minutes + 2, int(limit.group(1)))

    # Core tests behind a switch no workflow of this repository sets, and who sets it.
    RUN_ELSEWHERE = {
        "WorldExportTests": "Logs repository, a140/yfcc/app.py (real photo histories, Oracle)",
        "HomeWorldExportTests": "Research repository, kampagnen/referenz-v2-swift/zuhause.py",
        "AlbumWorldExportTests": "Research repository, kampagnen/referenz-v2-swift/alben.py (vergleiche.sh)",
        "BoundaryPanelExportTests": "Research repository, kampagnen/referenz-v2-swift/grenzfaelle.py (vergleiche.sh)",
        "LatePhotosExportTests": "Research repository, kampagnen/referenz-v2-swift/spaetfotos.py (vergleiche.sh)",
        "LifecycleExportTests": "Research repository, kampagnen/referenz-v2-swift/lebenszyklus.py (vergleiche.sh)",
        "EarthShapesDump": "by hand for scripts/earth/build_earth_mask.py: writes the globe's mask, checks nothing",
        "OutcomeExportTests": "Research repository, kampagnen/referenz-v2-swift/inhalte.py (vergleiche.sh)",
    }

    def test_every_core_test_behind_a_switch_runs_somewhere(self):
        # A176 (22.12.2026): three core tests had run in no workflow for days or months: two because nothing set their
        # switch, one because the step that set it filtered it out. A skipped test looks green in every report.
        steps = []  # (switch, the step's --filter or None)
        for path in WORKFLOWS:
            text = "\n".join(strip_comment(line) for line in read(path).split("\n")).replace("\\\n", " ")
            for match in re.finditer(r"\b(ALBUMIST_\w+)=(?!\s)[^\n]*?swift test([^\n]*)", text):
                found = re.search(r'--filter "([^"]+)"', match[2])
                steps.append((match[1], found and found[1]))
            steps += [(name, None) for name in re.findall(r"(?m)^\s+(ALBUMIST_\w+): ", text)]
        gated = {}
        for path in sorted(glob.glob(os.path.join(ROOT, "Tests", "**", "*.swift"), recursive=True)):
            source = read(path)
            for match in re.finditer(r"\.enabled\(if: (?!true\))", source):
                if re.search(r"#if os\(Linux\)\s+\.enabled\(if: true\)\s+#else\s+$", source[:match.start()]):
                    continue  # its switch is for the Mac only, every Linux run has it
                before = re.findall(r"(?m)^(?:struct|final class|class|extension|enum) (\w+)", source[:match.start()])
                after = re.search(r"\b(struct|class|extension|enum|func) (\w+)", source[match.start():])  # may stand on the switch's line
                name = after[2] if after[1] != "func" else f"{before[-1]}/{after[2]}"
                gated[name] = set(re.findall(r'environment\["(ALBUMIST_\w+)"\]', source))
        self.assertIn("CountsReferenceTests/aValueThatDependsOnAnAnswerIsUnmeasured", gated)
        self.assertIn("LoadTests", gated)
        for name, switches in gated.items():
            if name.split("/")[0] in self.RUN_ELSEWHERE:
                continue
            with self.subTest(name):
                self.assertTrue(any(switch in switches and (chosen is None or re.search(chosen, name)) for switch, chosen in steps),
                                f"no workflow runs {name} (switch {', '.join(sorted(switches))})")
        self.assertEqual(sorted(self.RUN_ELSEWHERE), sorted({name.split("/")[0] for name in gated} & set(self.RUN_ELSEWHERE)))

    def test_a_red_test_step_skips_nothing_of_the_nightly_mac_job(self):
        # BEFUNDE Z288 (nightly 49946572929, 17.12.2026): two broken load-test limits skipped the app's clean build
        # and tests (the step had no condition, so it ran only after green steps) and the upload of the logs (only
        # with build-log.txt, which that step writes): no clean app build for the night's commit, load.log lost.
        # Every test step runs after a red one (not when the run is cancelled, nor without a built core), and the
        # logs go up whatever ran.
        text = read(os.path.join(ROOT, ".github", "workflows", "nightly.yml"))
        conditions = dict((name, condition) for name, condition, _ in job_steps(text, "macos"))
        built = "${{ !cancelled() && steps.corebuild.outcome == 'success' }}"
        self.assertEqual(conditions["Load tests"], built)
        app = "${{ !cancelled() && !inputs.only_core }}"  # by hand on a branch without the app; at night always
        self.assertEqual(conditions["Build (no cache) and test app"], app)
        self.assertEqual(conditions["Upload logs"], "always()")
        upload = "\n" + job_blocks(text)["macos"].split("- name: Upload logs\n", 1)[1].split("\n      - ", 1)[0]
        self.assertNotIn("hashFiles", upload)
        self.assertIn("\n          if-no-files-found: ignore\n", upload)
        for log in ("build-log.txt", "build/core.log", "build/stress.log", "build/load.log"):
            self.assertIn(f"\n            {log}", upload)
        # Only the core build may stop the core's test steps; nothing else gates them on green steps before.
        tests = [(name, condition, run) for name, condition, run in job_steps(text, "macos")
                 if "swift test" in run or "xcodebuild test" in run]
        self.assertEqual(len(tests), 4)
        for name, condition, run in tests:
            with self.subTest(step=name):
                self.assertEqual(condition, app if "xcodebuild" in run else built)

    def test_the_nightly_stress_test_runs_alone_on_the_mac(self):
        # BEFUNDE Z148 (nightly 47958745539 on 8.12.2026, 48909784802 on 12.12.): the wall-clock limit "labels later"
        # failed twice on the Mac, each time while the 300-seed stress test ran in the same test process. Since then
        # the Mac job builds once, runs the core tests without the stress test (their limits hard), then the stress
        # test alone, watched, also after a red core test. No wall-clock limit is measured next to it.
        text = read(os.path.join(ROOT, ".github", "workflows", "nightly.yml"))
        steps = job_steps(text, "macos")
        names = [name for name, _, _ in steps]
        runs = [run for _, _, run in steps]
        build = names.index("Build the core and its tests")
        core = names.index("Core tests")
        stress = [i for i, name in enumerate(names) if name.startswith("Stress test with ")]
        self.assertEqual(len(stress), 1)
        stress = stress[0]
        self.assertEqual(runs[build], "swift build --build-tests")
        self.assertEqual([i for i, run in enumerate(runs) if "swift build" in run], [build])
        tests = [i for i, run in enumerate(runs) if "swift test" in run]
        self.assertEqual(tests, [core, stress, names.index("Load tests")])
        self.assertLess(build, core)
        for i in tests:
            with self.subTest(step=names[i]):
                self.assertIn("swift test --skip-build", runs[i])
                # Every pass either leaves the stress test out or names what it runs: never all tests at once.
                self.assertTrue("--skip RandomLibraryTests" in runs[i] or "--filter " in runs[i])
        self.assertIn("swift_test_watch.py --minutes 40 --log build/core.log -- \\\nswift test --skip-build --parallel --skip RandomLibraryTests",
                      runs[core])
        self.assertIn("swift test --skip-build --parallel --filter RandomLibraryTests", runs[stress])
        self.assertIn("python3 .github/scripts/swift_test_watch.py --minutes", runs[stress])
        self.assertIn("--log build/stress.log", runs[stress])
        # After a red core test it still runs; after a failed build there is nothing to run.
        self.assertEqual(steps[stress][1], "${{ !cancelled() && steps.corebuild.outcome == 'success' }}")
        minutes = float(re.search(r"--minutes (\d+(?:\.\d+)?)", runs[stress]).group(1))
        block = "\n" + job_blocks(text)["macos"].split(f"- name: {names[stress]}\n", 1)[1].split("\n      - ", 1)[0]
        limit = re.search(r"\n        timeout-minutes: (\d+)", block)
        self.assertIsNotNone(limit, "the step has its own timeout-minutes")
        self.assertLessEqual(minutes + 2, int(limit.group(1)))
        # Its log is read where the core log is: job summary, Kurzbefund, uploaded logs.
        macos = job_blocks(text)["macos"]
        self.assertIn("--swift-log build/core.log --swift-log build/stress.log", macos)
        self.assertIn("logs: build/core.log build/stress.log build/load.log build-log.txt", macos)
        self.assertIn("\n            build/stress.log\n", macos)
        # The filter names exactly the stress suite, which has no wall-clock limit of its own.
        suite = read(os.path.join(ROOT, "Tests", "AlbumistEngineTests", "RandomLibraryTests.swift"))
        self.assertIn('@Suite("Random libraries (final stress test)")\nstruct RandomLibraryTests {', suite)
        self.assertIn('environment["ALBUMIST_STRESS_SEEDS"]', suite)
        self.assertNotIn("TimingLimit", suite)
        named = []
        for folder, _, files in os.walk(os.path.join(ROOT, "Tests")):
            for name in files:
                if name.endswith(".swift"):
                    source = read(os.path.join(folder, name))
                    named += re.findall(r"\b(?:struct|class|enum|actor|func)\s+(\w*RandomLibraryTests\w*)", source)
        self.assertEqual(named, ["RandomLibraryTests"])

    def test_the_thread_sanitizer_times_its_tests_alone(self):
        # A39 (29.11.2026, TestFlight run 46262181663): the TSan step's 45 min counted the build too
        # and on a slow runner stopped tests that were all still moving. Its build is a step of its
        # own, the tests skip it, and the watchdog reports before the step's own limit.
        text = read(os.path.join(ROOT, ".github", "workflows", "sanitize.yml"))
        steps = job_steps(text, "linux")
        names = [name for name, _, _ in steps]
        runs = dict((name, run) for name, _, run in steps)
        build, tests = "Build the core and its tests with Thread Sanitizer", "Tests with Thread Sanitizer"
        # Optimised, but no release build: DEBUG code and testable imports stay (BEFUNDE Z444).
        self.assertIn("swift build --build-tests --sanitize=thread -Xswiftc -O -Xswiftc -enable-testing\n", runs[build] + "\n")
        self.assertNotRegex(runs[build] + runs[tests], r"-c release|--configuration")
        self.assertLess(names.index(build), names.index(tests))
        self.assertIn("swift test --sanitize=thread --skip-build --parallel", runs[tests])
        # A hang or crash must reach the report: nothing may swallow the tests' exit status.
        self.assertNotIn("|| true", runs[tests])
        report = "\n" + text.split("- name: Thread Sanitizer reports\n", 1)[1].split("\n      - ", 1)[0]
        self.assertNotIn("continue-on-error", report)
        minutes = float(re.search(r"--minutes (\d+)", runs[tests]).group(1))
        block = "\n" + text.split(f"- name: {tests}\n", 1)[1].split("\n      - ", 1)[0]
        limit = int(re.search(r"\n        timeout-minutes: (\d+)", block).group(1))
        self.assertLessEqual(minutes + 2, limit)
        job = int(re.search(r"\n    timeout-minutes: (\d+)", job_blocks(text)["linux"]).group(1))
        build_limit = int(re.search(r"\n        timeout-minutes: (\d+)",
                                    "\n" + text.split(f"- name: {build}\n", 1)[1].split("\n      - ", 1)[0]).group(1))
        self.assertLessEqual(build_limit + limit + 5, job, "setup, build and tests fit into the job's limit")

    @staticmethod
    def selected(select):
        """Whether `swift test <select>` runs a test: one of its --filter patterns (none: any) and no --skip pattern
        matches the test's name, anywhere in it."""
        words = select.split(" ")
        assert len(words) % 2 == 0 and set(words[::2]) <= {"--filter", "--skip"}, select
        pairs = list(zip(words[::2], words[1::2]))
        wanted = [pattern for option, pattern in pairs if option == "--filter"]
        skipped = [pattern for option, pattern in pairs if option == "--skip"]
        return lambda test: ((not wanted or any(re.search(p, test) for p in wanted))
                             and not any(re.search(p, test) for p in skipped))

    @staticmethod
    def types(folder):
        """The names of all types declared at the start of a line in the Swift files of a test target."""
        return {name for path in glob.glob(os.path.join(folder, "**", "*.swift"), recursive=True)
                for name in re.findall(r"(?m)^(?:@.* )?(?:public |private |fileprivate |final )*(?:struct|class|actor|enum) (\w+)",
                                       read(path))}

    @unittest.skipIf(yaml is None, "needs PyYAML")
    def test_the_thread_sanitizer_says_when_a_part_grows_long(self):
        # BEFUNDE Z402: the engine's part had grown from 17 to over 60 min unseen, until the watchdog stopped it before an
        # upload. From 30 min on (a slow runner takes twice as long) the step says so; the watchdog's status stays what the step ends with.
        text = read(os.path.join(ROOT, ".github", "workflows", "sanitize.yml"))
        steps = {step.get("name"): step for step in yaml.safe_load(text)["jobs"]["linux"]["steps"]}
        run = steps["Tests with Thread Sanitizer"]["run"]
        command = re.search(r"docker exec swift .*?\$SELECT\n", run, re.S).group(0)
        for seconds, status, warns in ((1740, 0, False), (1800, 0, True), (3600, 124, True), (60, 1, False)):
            with tempfile.TemporaryDirectory() as folder:
                output = os.path.join(folder, "output")
                stand_in = f"SECONDS={seconds}; (exit {status})\n"
                done = subprocess.run(["bash", "-e", "-c", run.replace(command, stand_in)], capture_output=True, text=True,
                                      env={**os.environ, "GITHUB_OUTPUT": output, "LOG": "tsan-engine.log", "SELECT": "--skip x"})
                self.assertEqual(done.returncode, status, done.stderr)
                self.assertEqual(read(output), f"status={status}\n")
                self.assertEqual("::warning title=Thread Sanitizer::tsan-engine.log: the tests took" in done.stdout, warns, done.stdout)
        # The build says so too (second review of Z444, K3), and one that fails still fails the step.
        run = steps["Build the core and its tests with Thread Sanitizer"]["run"]
        command = re.search(r"docker exec swift swift build .*\n", run).group(0)
        for seconds, status, warns in ((1740, 0, False), (1800, 0, True), (1800, 1, False)):
            done = subprocess.run(["bash", "-e", "-c", run.replace(command, f"SECONDS={seconds}; (exit {status})\n")],
                                  capture_output=True, text=True)
            self.assertEqual(done.returncode, status, done.stderr)
            self.assertEqual("::warning title=Thread Sanitizer::the build took" in done.stdout, warns, done.stdout)

    @unittest.skipIf(yaml is None, "needs PyYAML")
    def test_the_thread_sanitizer_parts_are_every_test(self):
        # BEFUNDE Z302 (17.12.2026): in one job the six test programs needed more than the watchdog's 60 min on a slow
        # runner, and the core's tests were cut off; so the engine's tests got a job of their own (Z402 and Z444 made it
        # four and seven until the build was optimised). Every test must be in exactly one part, also one of a suite or a
        # test target that comes later. Each part reports its own log, with the watchdog's exit status, and keeps its own
        # artifacts.
        text = read(os.path.join(ROOT, ".github", "workflows", "sanitize.yml"))
        job = yaml.safe_load(text)["jobs"]["linux"]
        self.assertEqual(job["name"], "Thread Sanitizer, ${{ matrix.part }} (Linux)")
        # Nothing else on the job: a continue-on-error or an if there would keep a red part from the upload's gate, a
        # second axis or an exclude would change the parts (second review of Z402, K1).
        self.assertEqual(sorted(job), ["if", "name", "runs-on", "steps", "strategy", "timeout-minutes"])
        self.assertEqual(job["if"], "${{ inputs.linux }}")  # on unless a caller says otherwise (nightly.yml, test_conductor.py)
        self.assertEqual((sorted(job["strategy"]), sorted(job["strategy"]["matrix"])), (["fail-fast", "matrix"], ["include"]))
        self.assertIs(job["strategy"]["fail-fast"], False)
        parts = job["strategy"]["matrix"]["include"]
        self.assertEqual(sorted(part["part"] for part in parts), ["all but the engine", "whole engine"])
        chosen = {part["part"]: self.selected(part["select"]) for part in parts}
        # No pattern that the shell would split or expand ($SELECT stands without quotes on purpose).
        for part in parts:
            self.assertNotRegex(part["select"], r"""[*?\[\]'"$`]""", part["part"])
            # Swift Testing looks for a pattern anywhere in "Module.Suite/test()/File.swift:12:6", the names below end
            # before the file: only a pattern that starts at the start means the same for both.
            for pattern in part["select"].split(" ")[1::2]:
                self.assertRegex(pattern, r"^\^Albumist\w+Tests\\\.", part["part"])
        # Every type of every test target, as Swift Testing names its tests ("Module.Suite/test()"), and one of each
        # target that nobody has written yet.
        targets = re.findall(r'testTarget\(\s*name: "(\w+)"', read(os.path.join(ROOT, "Package.swift")))
        self.assertIn("AlbumistCoreTests", targets)
        self.assertIn("AlbumistEngineTests", targets)
        self.assertIn("AlbumistMapTests", targets)
        suites = {target: self.types(os.path.join(ROOT, "Tests", target)) for target in targets}
        self.assertGreater(len(suites["AlbumistEngineTests"]), 100)
        self.assertGreater(len(suites["AlbumistCoreTests"]), 100)
        self.assertGreater(len(suites["AlbumistMapTests"]), 100)
        for target in [*targets, "ATargetThatComesLaterTests"]:
            for test in [f"{suite}/test()" for suite in suites.get(target, set()) | {"ASuiteThatComesLaterTests"}] + ["aTestWithoutASuite()"]:
                runs = [name for name, runs in chosen.items() if runs(f"{target}.{test}")]
                self.assertEqual(runs, ["whole engine" if target == "AlbumistEngineTests" else "all but the engine"], f"{target}.{test}")
        for key in ("log", "artifact", "kurzbefund"):
            self.assertEqual(len({part[key] for part in parts}), len(parts), key)
        # The part with the core's tests keeps the names from before the split (its log and artifact).
        core = next(part for part in parts if part["part"] == "all but the engine")
        self.assertEqual((core["log"], core["artifact"], core["kurzbefund"]), ("tsan-core.log", "tsan-core-log", "tsan-linux"))
        steps = {step.get("name"): step for step in job["steps"]}
        tests = steps["Tests with Thread Sanitizer"]
        self.assertEqual(tests["env"], {"SELECT": "${{ matrix.select }}", "LOG": "${{ matrix.log }}"})
        self.assertIn('--log "$LOG" --', tests["run"])
        self.assertIn("swift test --sanitize=thread --skip-build --parallel $SELECT\n", tests["run"])
        self.assertTrue(tests["run"].startswith("set +e\n"))
        self.assertIn('status=$?\necho "status=$status" >> "$GITHUB_OUTPUT"\n', tests["run"])
        self.assertTrue(tests["run"].endswith("exit $status\n"))
        report = steps["Thread Sanitizer reports"]
        self.assertEqual(report["if"], "${{ !cancelled() && steps.tests.outcome != 'skipped' }}")
        self.assertEqual(report["env"], {"TESTS": "${{ steps.tests.outcome }}", "STATUS": "${{ steps.tests.outputs.status }}",
                                         "LOG": "${{ matrix.log }}"})
        self.assertIn('sanitizer_report.py --tests "$TESTS" --status "$STATUS" "$LOG"', report["run"])
        upload = steps["Upload log"]["with"]
        self.assertEqual((upload["name"], upload["path"]), ("${{ matrix.artifact }}", "${{ matrix.log }}"))
        self.assertEqual(steps["Upload Kurzbefund (only when red)"]["with"]["logs"], "${{ matrix.log }}")


class DraftAndReadyTests(unittest.TestCase):
    """Stage 1 (26.11.2026), evaluated: which verdict, mode and hard core tests each kind of run
    gets (draft, ready pull request, by hand, by hand quick, from TestFlight)."""

    def setUp(self):
        self.text = read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))

    def expr(self, pattern):
        return re.search(pattern, self.text, re.M).group(1)

    def contexts(self):
        ready, draft = pr_context(), pr_context(draft=True)
        hand = dispatch_context("refs/heads/claude/x")
        hand_quick = dispatch_context("refs/heads/claude/x")
        hand_quick["inputs"] = {"quick": True}
        release = dispatch_context("refs/heads/main", "TestFlight", True, "workflow_call")
        return {"draft": draft, "ready": ready, "hand": hand, "hand quick": hand_quick, "release": release}

    def test_each_kind_of_run(self):
        verdict = self.expr(r"^    name: UI verdict \(\$\{\{ (.*) \}\}\)$")
        quick = self.expr(r"^  UI_QUICK: \$\{\{ (.*) \}\}$")
        smoke = self.expr(r"^  UI_SMOKE: \$\{\{ (.*) \}\}$")
        core_if = ReadyPullRequestTests.condition(self.text, "core-macos")
        expected = {  # verdict name, UI_QUICK, UI_SMOKE, core-macos runs (plan green)
            "draft": ("smoke", "", "true", False),
            "ready": ("full", "", "", True),
            "hand": ("full", "", "", True),
            "hand quick": ("quick", "true", "", False),
            "release": ("full", "", "", False),
        }
        for kind, ctx in self.contexts().items():
            with self.subTest(kind=kind):
                ctx = dict(ctx, needs={"plan": {"result": "success"}})
                got = (gh_expr(verdict, ctx), gh_expr(quick, ctx) or "", gh_expr(smoke, ctx) or "",
                       bool(gh_expr(core_if, ctx)))
                self.assertEqual(got, expected[kind])


class ReadyPullRequestTests(unittest.TestCase):
    """27.11.2026 evening (A31, coordinator's condition): CI's macOS job does not run on a pull
    request that is ready for review, only because the full UI run of that push tests everything
    it tests: the app's unit tests (AlbumistTests, StoreKit) and its build in "Core and app tests
    hard (macOS)", the UI tests' build in "UI build", the macOS core tests there too. Drafts, main,
    runs by hand and TestFlight keep CI's macOS job. A ready push asked for six Macs before (one
    more than the account has; run 46048374332, the late group waited 22 min)."""

    NOT_TESTS = {"Export strings for translation", "Upload strings", "Upload logs", "Job summary",
                 "Time limits reported", "StoreKit daemon log"}

    def setUp(self):
        self.ci = read(os.path.join(ROOT, ".github", "workflows", "ci.yml"))
        self.ui = read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))

    @staticmethod
    def condition(text, job):
        expr = job_field(text, job, "if").replace("${{", "").replace("}}", "")
        return expr.replace("!cancelled() &&", "").strip()

    def contexts(self):
        main = dispatch_context("refs/heads/main", "CI", event="push")
        hand = dispatch_context("refs/heads/claude/x", "CI")
        release = dispatch_context("refs/heads/main", "TestFlight", True, "workflow_call")
        release["inputs"]["mac"] = True  # ci.yml's default; false only in a light build (A184, test_small_gate.py)
        return {"draft": pr_context(draft=True), "ready": pr_context(), "main": main, "hand": hand,
                "release": release, "dependabot": pr_context(user="dependabot[bot]", draft=True)}

    def test_ci_mac_job_skips_only_ready_pull_requests(self):
        ios = self.condition(self.ci, "ios")
        expected = {"draft": True, "ready": False, "main": True, "hand": True, "release": False, "dependabot": False}
        green = {"changes": {"outputs": {"code": "true"}}, "lint": {"result": "success"},
                 "swiftlint": {"result": "success"}, "core-linux": {"result": "success"}}
        for kind, ctx in self.contexts().items():
            with self.subTest(kind=kind):
                self.assertEqual(bool(gh_expr(ios, dict(ctx, needs=green))), expected[kind])
                # Its twin runs in a TestFlight run and nowhere else (test_a_testflight_run_starts_the_mac_beside_linux).
                self.assertEqual(bool(gh_expr(self.condition(self.ci, "ios-release"), dict(ctx, needs=green))), kind == "release")
        # Wherever CI's macOS job is left out, the full UI run's macOS job runs, and the verdict
        # (the merge check) needs it green.
        # 22.12.2026: nor for a draft that needs no Mac (job mac-needed); an answer that is missing leaves it in.
        for needed, runs in (("false", False), ("true", True), ("", True)):
            with self.subTest(needed=needed):
                asked = dict(green, **{"mac-needed": {"outputs": {"needed": needed}}})
                self.assertEqual(bool(gh_expr(ios, dict(pr_context(draft=True), needs=asked))), runs)
        core = self.condition(self.ui, "core-macos")
        ready = dict(pr_context(), needs={"plan": {"result": "success"}})
        self.assertTrue(gh_expr(core, ready))
        self.assertIn("core-macos", job_field(self.ui, "verdict", "needs"))
        self.assertIn('[ "$CORE_MACOS" = success ]', job_blocks(self.ui)["verdict"])
        # Both workflows start on the same pushes of a pull request (code, not only Markdown).
        for text in (self.ci, self.ui):
            self.assertIn("  pull_request:\n", text)
        # No path filter on pull requests since rebuild stage S7 (30.11.2026): documentation-only
        # pull requests get the checks too, without a Mac (DocsOnlyPullRequestTests).
        for text in (self.ci, self.ui):
            self.assertNotIn("paths-ignore", text.split("  pull_request:\n", 1)[1].split("\n  workflow_dispatch:", 1)[0])

    def test_a_testflight_run_starts_the_mac_beside_linux(self):
        # E30-121 (23.12.2026): the Mac job of a TestFlight run waited 13.1 to 18.1 min for the Linux core tests.
        twin = self.condition(self.ci, "ios-release")
        release = self.contexts()["release"]
        self.assertEqual(job_field(self.ci, "ios-release", "needs"), "lint")
        self.assertTrue(gh_expr(twin, dict(release, needs={"lint": {"result": "success"}})))
        for lint in ("failure", "cancelled", "skipped"):
            with self.subTest(lint=lint):
                self.assertFalse(gh_expr(twin, dict(release, needs={"lint": {"result": lint}})))
        # The very same steps on the same Mac with the same limit, and a name that is no required check of main.
        jobs = yaml.safe_load(self.ci)["jobs"] if yaml else {}
        if jobs:
            for field in ("steps", "runs-on", "timeout-minutes"):
                self.assertEqual(jobs["ios-release"][field], jobs["ios"][field], field)
            self.assertEqual((jobs["ios"]["name"], jobs["ios-release"]["name"]),
                             ("iOS build and tests (macOS)", "iOS build and tests (macOS, TestFlight)"))
        self.assertIn("\n    steps: *ios-steps\n", self.ci)
        # Nothing of the steps may ask for a job only `ios` waits for.
        self.assertNotIn("needs.", "\n".join(rule + run for _, rule, run in job_steps(self.ci, "ios")))
        # The upload still needs both: the caller's job "Tests" is this whole workflow.
        testflight = read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))
        self.assertIn("tests", [need.strip() for need in job_field(testflight, "release", "needs").split(",")])
        self.assertIn("needs.tests.result == 'success'", job_field(testflight, "release", "if"))
        self.assertIn("release", self.contexts())
        # It runs there too, unless the owner's light build found it green before (A189); every other run ignores that input.
        core = self.condition(self.ci, "core-linux")
        for kind, ctx in self.contexts().items():
            for handed in (True, False):
                with self.subTest(kind=kind, core=handed):
                    inputs = dict(ctx.get("inputs") or {}, core=handed)
                    self.assertEqual(bool(gh_expr(core, dict(ctx, inputs=inputs))), kind != "release" or handed)
            if kind != "release":
                self.assertTrue(gh_expr(core, ctx), kind)  # a push or a pull request knows no such input

    def test_only_a_draft_asks_whether_it_still_needs_a_mac(self):
        # 22.12.2026 (mac_needed.py): CI asks after the Linux checks and before its Mac job, the smoke run in its plan.
        # Every other run never asks: a full run, main, a run by hand and TestFlight cannot leave a Mac out this way.
        self.assertIn("mac-needed", job_field(self.ci, "ios", "needs"))
        asks = self.condition(self.ci, "mac-needed")
        green = {"changes": {"outputs": {"code": "true"}}, "core-linux": {"result": "success"}}
        plan = {name: (rule, run) for name, rule, run in job_steps(self.ui, "plan")}
        rule = plan["Smoke test still needed?"][0].replace("${{", "").replace("}}", "").strip()
        code = {"docs": {"outputs": {"docs_only": "false"}}}
        for kind, ctx in self.contexts().items():
            with self.subTest(kind=kind):
                self.assertEqual(bool(gh_expr(asks, dict(ctx, needs=green))), kind in ("draft", "dependabot"))
                self.assertEqual(bool(gh_expr(rule, dict(ctx, steps=code))), kind in ("draft", "dependabot"))
        call = 'python3 .github/scripts/mac_needed.py --pr "$PR_NUMBER" --sha "$HEAD_SHA"'
        self.assertIn(call, plan["Smoke test still needed?"][1])
        self.assertIn(call, dict((name, run) for name, _, run in job_steps(self.ci, "mac-needed"))["Ask once more"])
        self.assertIn("ubuntu", job_field(self.ci, "mac-needed", "runs-on"))
        # A smoke run without a Mac plans no group, asks for no other check and says why in its verdict.
        for step in ("Plan the UI groups", "Linux checks of this commit"):
            self.assertIn("steps.draft.outputs.needed != 'false'", plan[step][0])
        verdict = {name: run for name, _, run in job_steps(self.ui, "verdict")}
        self.assertIn("$NO_MAC; no smoke test ran", verdict["Documentation only (no Mac job)"])

    def test_every_test_of_the_ci_mac_job_is_in_the_full_run(self):
        steps = job_steps(self.ci, "ios")
        core = {name: (rule, run) for name, rule, run in job_steps(self.ui, "core-macos")}
        build = "\n".join(run for _, _, run in job_steps(self.ui, "build"))
        full = "\n".join(run for _, run in core.values())
        linux = "\n".join(run for _, _, run in job_steps(self.ui, "core-linux-part"))
        covered = 0
        for name, _, run in steps:
            if not run or name in self.NOT_TESTS:
                continue
            with self.subTest(step=name):
                flat = run.replace("\\\n", " ")
                for action, scheme in re.findall(r"xcodebuild\s+([a-z-]+)\s.*?-scheme\s+(\S+)", flat, re.S):
                    where = build if scheme == "AlbumistUI" else full
                    self.assertRegex(where.replace("\\\n", " "), rf"xcodebuild\s+{action}\s[^\n]*?-scheme\s+{scheme}\b")
                    covered += 1
                for command in re.findall(r"swift test[^\n]*", run):
                    # The core tests: all of them on Linux in the same run since A176 (22.12.2026), in parts since 23.12.
                    # (test_core_parts.py: every test runs in exactly one part, and which parts the job has).
                    self.assertEqual(command, "swift test --skip-build --parallel")
                    self.assertIn('core_parts.py test "$PART"', linux)
                    covered += 1
        self.assertGreaterEqual(covered, 4)  # app build, UI build, core tests, app tests
        # A test action without "run:" would slip past the loop above: only checkout and uploads.
        actions = set(re.findall(r"\n\s+(?:- )?uses: ([\w./-]+)@", job_blocks(self.ci)["ios"]))
        self.assertEqual(actions, {"actions/checkout", "actions/upload-artifact"})
        # The app tests run exactly as in CI: the same erased and settled simulator (StoreKit,
        # CI 44383157858) and the same test command; only the step conditions differ.
        ci_runs = {name: run for name, _, run in steps}
        for name in ("Fresh simulator (erased and booted)", "Build and test app", "Build app and its tests", "App icon compiled"):
            with self.subTest(same=name):
                self.assertIn(name, core)
                self.assertEqual(core[name][1], ci_runs[name])
        # The strings export is the one step left out (no test; main's CI uploads it). The UI tests are built in the
        # UI build, the core tests run in core-linux (HardTimeLimitTests: with the hard limits, never re-run to green).
        left_out = {name for name, _, run in steps if run and name not in core and name not in self.NOT_TESTS}
        self.assertEqual(left_out, {"Build UI tests", "Build the core and its tests (macOS)", "Core tests (macOS)"})
        self.assertNotIn("swift test", full)
        self.assertNotIn("swift build", full)
        self.assertIn("ALBUMIST_TIMING: hard", job_blocks(self.ui)["core-macos"])
        # Second review 27.11.: a red load test does not hide the app tests (as in CI).
        for name in ("Fresh simulator (erased and booted)", "Build and test app"):
            with self.subTest(independent_of_load=name):
                self.assertNotIn("load", core[name][0])

    def test_a_red_core_or_app_test_is_never_re_run_to_green(self):
        # Second review 27.11.: "Re-run failed jobs" of core-macos must not make the verdict green.
        # Since A75 its name carries its key; the verdict names it exactly so.
        name = re.search(r"\n    name: (.*)\n", job_blocks(self.ui)["core-macos"]).group(1)
        self.assertEqual(name, "Core and app tests hard (macOS) [core app ${{ needs.plan.outputs.core_app }} "
                               "tests ${{ needs.plan.outputs.core_tests }}]")
        verdict = job_blocks(self.ui)["verdict"]
        self.assertIn(f"          CORE_JOB: {name}\n", verdict)
        self.assertIn('earlier_attempts.py --attempt "$ATTEMPT" --job "$CORE_JOB" "${answers[@]}"', verdict)
        self.assertIn("ATTEMPT: ${{ github.run_attempt }}", verdict)
        self.assertIn("/attempts/$n/jobs?per_page=100", verdict)


def name_of(field, ctx):
    """The name of a job in a run with this context; `field` as it stands in the workflow."""
    return re.sub(r"\$\{\{ (.*?) \}\}", lambda found: str(gh_expr(found[1], ctx)), field)


def linux_name(name):
    """Whether the scripts that look for a red take a job of this name for the core tests on Linux."""
    sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
    import earlier_attempts
    return earlier_attempts.of_core_linux(name)


class HardTimeLimitTests(unittest.TestCase):
    """A176 (Fuchs 22.12.2026, 18:12Z: "Bau das aus was Linux machen kann"): the core tests of the merge gate run on Linux
    only (ui.yml core-linux), so its time limits are hard there, its job is never left out of a run that can be the merge gate, and a
    red in an earlier attempt stays red. The Mac keeps the same tests at night and before every upload."""

    LINUX, STEP = "Core tests (Linux)", "Core tests (Linux) green"
    FIXTURES = os.path.join(ROOT, ".github", "scripts", "tests", "fixtures")

    def setUp(self):
        self.ui = read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))
        self.verdict = {name: (rule, run) for name, rule, run in job_steps(self.ui, "verdict")}

    def timing(self, context, docs_only="false"):
        """ALBUMIST_TIMING of core-linux-part as GitHub sets it: the job's own value goes before the workflow's."""
        value = re.search(r"\n    env:\n(?:(?:      .*)?\n)*?      ALBUMIST_TIMING: \$\{\{ (.*) \}\}\n",
                          job_blocks(self.ui)["core-linux-part"]).group(1)
        return gh_expr(value, dict(context, needs={"plan": {"result": "success", "outputs": {"docs_only": docs_only}}}))

    def test_the_limits_are_hard_wherever_the_mac_job_ran_them(self):
        core = ReadyPullRequestTests.condition(self.ui, "core-macos")
        contexts = {"ready": pr_context(), "hand": dispatch_context("refs/heads/claude/x"), "main": dispatch_context("refs/heads/main"),
                    "quick": dict(dispatch_context("refs/heads/claude/x"), inputs={"quick": True}),
                    "schedule": dispatch_context("refs/heads/main", event="schedule")}
        for kind, context in contexts.items():
            for docs_only in ("false", "true"):
                with self.subTest(kind=kind, docs_only=docs_only):
                    needs = {"plan": {"result": "success", "outputs": {"docs_only": docs_only}}}
                    expected = "report" if kind == "ready" and docs_only == "true" else "hard"
                    self.assertEqual(self.timing(context, docs_only), expected)
                    if gh_expr(core, dict(context, needs=needs)):
                        self.assertEqual(self.timing(context, docs_only), "hard")
        # A plan that wrote no answer leaves them hard (TimingLimit: only "report" loosens).
        self.assertEqual(self.timing(pr_context(), docs_only=None), "hard")

    def test_the_job_runs_in_every_run_but_a_drafts(self):
        # GitHub counts a skipped required job as passed; the verdict takes only "success" of core-linux. A draft's run leaves it out
        # (Z719, 28.12.2026: 261 of 261 parts ran twice), and then nothing is called "Core tests (Linux)" there but CI's own.
        step = self.verdict[self.STEP][0]
        contexts = {"ready": pr_context(), "hand": dispatch_context("refs/heads/claude/x"), "main": dispatch_context("refs/heads/main"),
                    "quick": dict(dispatch_context("refs/heads/claude/x"), inputs={"quick": True}),
                    "night": dispatch_context("refs/heads/main", event="schedule")}
        verdict = job_field(self.ui, "verdict", "name")
        for kind, context in dict(contexts, draft=pr_context(draft=True)).items():
            with self.subTest(kind=kind):
                own = name_of(job_field(self.ui, "core-linux", "name"), context)
                full = gh_expr(re.fullmatch(r"UI verdict \(\$\{\{ (.*) \}\}\)", verdict).group(1), context)
                self.assertEqual(own == self.LINUX, kind != "draft")
                self.assertEqual(bool(gh_expr(step.strip()[3:-2], context)), kind != "draft")
                self.assertEqual(full == "smoke", kind == "draft")  # never the merge gate's verdict
        # Left out, GitHub shows a job under its plain name.
        self.assertFalse(linux_name(job_field(self.ui, "core-linux", "name")))
        for job in ("core-linux-part", "core-linux"):
            rule = ReadyPullRequestTests.condition(self.ui, job)
            self.assertFalse(gh_expr(rule, dict(pr_context(draft=True), needs={"plan": {"result": "success"}, "core-linux-part": {"result": "success"}})))
            for docs_only in ("false", "true"):
                for kind, context in contexts.items():
                    with self.subTest(job=job, kind=kind, docs_only=docs_only):
                        needs = {"plan": {"result": "success", "outputs": {"docs_only": docs_only, "core": "reuse"}},
                                 "core-linux-part": {"result": "failure"}}
                        self.assertTrue(gh_expr(rule, dict(context, needs=needs)))

    def test_ci_runs_them_for_every_push_of_a_draft(self):
        # What the draft's UI run leaves out (Z719): no filter by kind of event, branch or path, no condition on a draft, every part.
        ci = read(os.path.join(ROOT, ".github", "workflows", "ci.yml"))
        self.assertIn("\n  pull_request:\n  workflow_dispatch:\n", ci)
        self.assertTrue(gh_expr(job_field(ci, "core-linux-part", "if")[3:-2].strip(), pr_context(draft=True)))
        parts = [set(re.search(r"\n        part: \[(.*)\]\n", job_blocks(text)["core-linux-part"]).group(1).split(", ")) for text in (ci, self.ui)]
        self.assertEqual(parts[0] - parts[1], {"load"})
        self.assertEqual(parts[1] - parts[0], set())

    def test_the_merge_gate_reads_the_other_runs_of_its_commit(self):
        # Second review of A176, round 2 (A): a new run of the same commit must not hide a red of the hard limits.
        name = "Core tests (Linux) not red in another run of this commit"
        rule, run = self.verdict[name]
        self.assertEqual(run, 'python3 .github/scripts/linux_gate.py --sha "$HEAD_SHA" --other-runs "$GITHUB_RUN_ID"')
        block = re.split(r"\n      - ", job_blocks(self.ui)["verdict"].split("- name: " + name, 1)[1])[0]
        self.assertNotIn("continue-on-error", block)
        self.assertIn("HEAD_SHA: ${{ github.event.pull_request.head.sha || github.sha }}", block)
        hand = dispatch_context("refs/heads/claude/x")
        # In every verdict with the merge gate's name, documentation only too; a night on the same main judges itself alone.
        for kind, context, runs in (("ready", pr_context(), True), ("hand", hand, True), ("draft", pr_context(draft=True), False),
                                    ("quick", dict(hand, inputs={"quick": True}), False), ("night", dict(hand, inputs={"night": True}), False),
                                    ("schedule", dispatch_context("refs/heads/main", event="schedule"), False)):
            with self.subTest(kind=kind):
                verdict = re.search(r"\n    name: UI verdict \(\$\{\{ (.*) \}\}\)\n", job_blocks(self.ui)["verdict"]).group(1)
                self.assertEqual(gh_expr(verdict, dict(context, needs={"plan": {"result": "success", "outputs": {}}})) == "full", runs)
                self.assertEqual(bool(gh_expr(rule.replace("${{", "").replace("}}", ""), context)), runs)

    def judge(self, result, attempts, run_id=1):
        """The verdict's step as bash runs it, with GitHub's answers for the earlier attempts (None: no answer)."""
        with tempfile.TemporaryDirectory() as folder:
            for number, answer in enumerate(attempts, 1):
                if answer is not None:
                    with open(os.path.join(folder, f"answer-{number}.json"), "w", encoding="utf-8") as f:
                        json.dump(answer, f)
            stub = ('curl() { local url out; while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift;; http*) url="$1";; esac; '
                    'shift; done; url="${url#*/attempts/}"; cp "$ANSWERS/answer-${url%%/*}.json" "$out"; }\n')
            env = dict(os.environ, CORE_LINUX=result, ATTEMPT=str(len(attempts) + 1), GH_TOKEN="x", RUNNER_TEMP=folder,
                       ANSWERS=folder, GITHUB_API_URL="https://api", GITHUB_REPOSITORY="o/r", GITHUB_RUN_ID=str(run_id),
                       GITHUB_STEP_SUMMARY=os.path.join(folder, "summary"), GITHUB_OUTPUT=os.path.join(folder, "output"))
            return subprocess.run(["bash", "-e", "-c", stub + self.verdict[self.STEP][1]], env=env, cwd=ROOT,
                                  capture_output=True, text=True)

    @staticmethod
    def job(conclusion, failed=None, how="failure", start="2026-12-22T10:00:00Z", name="Core tests (Linux)"):
        """A job of core-linux with its real steps (ui.yml), `failed` ending `how`."""
        steps, over = [], False
        for step in ("Set up job", "Initialize containers", "Run actions/checkout@v7", "Install SQLite headers",
                     "Build the core and its tests", "Build and test", "Time limits reported", "Complete job"):
            end = how if step == failed else "skipped" if over else "success"
            if over and step == "Time limits reported":  # it always runs; python3 comes with "Install SQLite headers"
                end = "failure" if failed in ("Initialize containers", "Install SQLite headers") else "success"
            over = over or step == failed
            steps.append({"name": step, "status": "completed", "conclusion": end, "started_at": start})
        return {"name": name, "status": "completed", "conclusion": conclusion, "started_at": start, "runner_id": 5,
                "completed_at": start.replace("T10", "T11"), "steps": steps, "html_url": "https://example/job/1"}

    @staticmethod
    def attempts(*lists):
        """The answers of GitHub for attempts with these jobs."""
        return [{"total_count": len(jobs), "jobs": [dict(job, id=100 * number + i, run_id=1, run_attempt=number)
                                                    for i, job in enumerate(jobs)]} for number, jobs in enumerate(lists, 1)]

    def test_a_red_core_test_is_never_re_run_to_green(self):
        green = self.job("success", start="2026-12-22T12:00:00Z")
        not_green, red = "::error title=Core tests (Linux)::", "::error title=Red in attempt 1::Core tests (Linux)"
        again = "::warning title=Re-run after attempt 1::Core tests (Linux)"
        part = "Core tests, map (Linux)"
        summed = dict(self.job("failure"), steps=[{"name": "Every part of the core tests green", "status": "completed",
                                                   "conclusion": "failure", "started_at": "2026-12-22T10:30:00Z"}])
        cases = {
            "first attempt green": ("success", [], 0, "core-linux: success"),
            "first attempt red": ("failure", [], 1, not_green),
            "no runner, cancelled": ("cancelled", [], 1, not_green),
            "left out": ("skipped", [], 1, not_green),
            "carried over green": ("success", [[green]], 0, "core-linux: success"),
            "a red test, green in attempt 2": ("success", [[self.job("failure", "Build and test")]], 1, red),
            "a red test, green in attempt 3": ("success", [[self.job("failure", "Build and test")], [green]], 1, red),
            "a core that did not build": ("success", [[self.job("failure", "Build the core and its tests")]], 1, red),
            "stopped in the tests": ("success", [[self.job("cancelled", "Build and test", "cancelled")]], 1, red),
            "apt": ("success", [[self.job("failure", "Install SQLite headers")]], 0, again),
            "the container": ("success", [[self.job("failure", "Initialize containers")]], 0, again),
            "no runner before": ("success", [[dict(self.job("cancelled"), steps=[], runner_id=0)]], 0, again),
            "another job's red": ("success", [[green, self.job("failure", "Build and test", name="Other")]], 0,
                                  "core-linux: success"),
            # In parts since 23.12.2026: the red test stands in a part, the job of the name only sums them up.
            "a red test in a part": ("success", [[green, self.job("failure", "Build and test", name=part), summed]], 1,
                                     "::error title=Red in attempt 1::" + part),
            "a part without its download": ("success", [[self.job("failure", "Install SQLite headers", name=part), summed]], 0,
                                            "::warning title=Re-run after attempt 1::" + part),
        }
        for what, (result, lists, code, says) in cases.items():
            with self.subTest(what=what):
                done = self.judge(result, self.attempts(*lists))
                self.assertEqual(done.returncode, code, done.stdout + done.stderr)
                self.assertIn(says, done.stdout + done.stderr)
        done = self.judge("success", [None])
        self.assertEqual(done.returncode, 1)
        self.assertIn("the jobs of attempt 1 could not be read", done.stdout)

    def test_a_missing_download_can_be_re_run(self):
        # Second review of A176, M1: three real jobs stopped in their container or in apt, "Time limits reported" red after
        # it (no python3). Until then attempt 2 stayed red, and only a new full run on five Macs helped.
        with open(os.path.join(self.FIXTURES, "earlier", "core-linux-no-python.json"), encoding="utf-8") as f:
            jobs = json.load(f)["jobs"]
        self.assertEqual(len(jobs), 3)
        for job in jobs:
            with self.subTest(run=job["run_id"]):
                self.assertIn(("Time limits reported", "failure"), [(s["name"], s["conclusion"]) for s in job["steps"]])
                done = self.judge("success", [{"total_count": 1, "jobs": [job]}], job["run_id"])
                self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
                self.assertIn("::warning title=Re-run after attempt 1::Core tests (Linux)", done.stdout + done.stderr)

    def test_no_red_step_of_the_merge_gates_tests_is_let_through(self):
        # Second review of A176, K5: continue-on-error would turn a red test into a green job. Only steps that keep or
        # report something may have it.
        for job in ("core-linux-part", "core-linux", "core-macos", "build", "ui", "ui-late", "verdict"):
            block = job_blocks(self.ui)[job]
            with self.subTest(job=job):
                self.assertNotRegex(block, r"\n    continue-on-error:")
                for step in block.split("\n      - ")[1:]:
                    if "continue-on-error" in step:
                        self.assertRegex(step.split("\n", 1)[0], r"^(name: (Upload |Keep |Wait |Download the Kurzbefunde |Deprecated APIs |Test output kept )|uses: )")

    def test_a_real_red_run_stays_red(self):
        # Run 48251522500 (GitHub's own answer): "Core tests (Linux)" red in "Build and test", core-macos red in the step
        # that left it with A176. Neither goes away: the verdict's two checks still read both.
        with open(os.path.join(self.FIXTURES, "earlier", "ui-48251522500.json"), encoding="utf-8") as f:
            answer = json.load(f)["answers"]["actions/runs/48251522500/attempts/1/jobs"]
        done = self.judge("success", [answer], 48251522500)
        self.assertEqual(done.returncode, 1, done.stdout + done.stderr)
        self.assertIn("::error title=Red in attempt 1::Core tests (Linux)", done.stdout + done.stderr)
        sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
        import ui_evidence
        core = next(job for job in answer["jobs"] if job["name"].startswith("Core and app tests hard (macOS)"))
        self.assertEqual([s["name"] for s in core["steps"] if s["conclusion"] == "failure"], ["Core tests (macOS), hard limits"])
        self.assertEqual(ui_evidence.classify_core(core), "red")

    def test_the_mac_keeps_the_core_tests_at_night_and_before_every_upload(self):
        ci = read(os.path.join(ROOT, ".github", "workflows", "ci.yml"))
        nightly = read(os.path.join(ROOT, ".github", "workflows", "nightly.yml"))
        testflight = read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))
        before_upload = {name: (rule, run) for name, rule, run in job_steps(ci, "ios")}
        self.assertIn("swift test --skip-build --parallel", before_upload["Core tests (macOS)"][1])
        self.assertNotIn("inputs.release", before_upload["Core tests (macOS)"][0])
        self.assertIn("uses: ./.github/workflows/ci.yml", job_blocks(testflight)["tests"])
        at_night = {name: run for name, _, run in job_steps(nightly, "macos")}
        self.assertIn("swift test --skip-build --parallel", at_night["Core tests"])
        for text in (ci, nightly):
            self.assertNotRegex(text, r"ALBUMIST_TIMING: report")


class CoreReuseWorkflowTests(unittest.TestCase):
    """A75 (1.12.2026): core-macos runs unless the plan found its green for exactly its key and no
    red (ui_evidence.py plan --late writes core=reuse); the verdict then checks that green again
    (gate --core) and takes a skipped core-macos only after such a reuse."""

    def setUp(self):
        self.ui = read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))

    def env(self, key):
        return re.search(rf"^  {key}: \$\{{\{{ (.*) \}}\}}$", self.ui, re.M).group(1)

    def test_every_test_step_the_evidence_needs_is_a_step_of_core_macos(self):
        sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
        import ui_evidence
        names = [name for name, _, _ in job_steps(self.ui, "core-macos")]
        for step in ui_evidence.CORE_TEST_STEPS:
            with self.subTest(step=step):
                self.assertIn(step, names)

    def test_the_plan_decides_and_core_macos_follows(self):
        plan = job_blocks(self.ui)["plan"]
        for key in ("core", "core_app", "core_tests"):
            self.assertIn(f"      {key}: ${{{{ steps.plan.outputs.{key} }}}}\n", plan)
        self.assertIn("${UI_LATE:+--late}", plan)
        core = ReadyPullRequestTests.condition(self.ui, "core-macos")
        for decision, runs in (("reuse", False), ("run", True), (None, True)):
            with self.subTest(core=decision):
                needs = {"plan": {"result": "success", "outputs": {"core": decision} if decision else {}}}
                self.assertEqual(bool(gh_expr(core, dict(pr_context(), needs=needs))), runs)

    def test_the_verdict_takes_a_skip_only_after_a_reuse(self):
        step = next(run for name, _, run in job_steps(self.ui, "verdict") if name == "macOS core tests with hard time limits")
        cases = {("success", "run"): 0, ("success", ""): 0, ("skipped", "reuse"): 0, ("skipped", "run"): 1,
                 ("skipped", ""): 1, ("failure", "reuse"): 1, ("cancelled", "run"): 1}
        for (result, plan), code in cases.items():
            with self.subTest(core_macos=result, plan=plan):
                env = dict(os.environ, CORE_MACOS=result, CORE_PLAN=plan, ATTEMPT="1", CORE_JOB="x")
                done = subprocess.run(["bash", "-e", "-c", step], env=env, capture_output=True, text=True)
                self.assertEqual(done.returncode, code, done.stdout + done.stderr)
        gate = next(run for name, _, run in job_steps(self.ui, "verdict") if name == "UI groups green for this app and test code")
        self.assertIn("${UI_LATE:+--core}", gate)

    def test_the_gate_checks_core_macos_exactly_where_it_belongs_to_the_run(self):
        # UI_LATE (the plan's --late, the gate's --core) holds exactly where core-macos may run.
        late = self.env("UI_LATE")
        core = ReadyPullRequestTests.condition(self.ui, "core-macos")
        needs = {"plan": {"result": "success", "outputs": {}}}
        contexts = {"draft": pr_context(draft=True), "ready": pr_context(),
                    "hand": dispatch_context("refs/heads/claude/x"), "main": dispatch_context("refs/heads/main"),
                    "quick": dict(dispatch_context("refs/heads/claude/x"), inputs={"quick": True}),
                    "night": dict(dispatch_context("refs/heads/main"), inputs={"night": True}),
                    "schedule": dispatch_context("refs/heads/main", event="schedule"),
                    "release": dispatch_context("refs/heads/main", "TestFlight", True, "workflow_call")}
        for kind, ctx in contexts.items():
            with self.subTest(kind=kind):
                self.assertEqual(bool(gh_expr(late, ctx)), bool(gh_expr(core, dict(ctx, needs=needs))))


class NightInputTests(unittest.TestCase):
    """A72 (Fuchs 30.11.2026, "Ok"): GitHub starts the schedules 4-13 hours late (BEFUNDE Z29). The
    input night lets a workflow start the nightly UI run on time; it is then the same run as the
    scheduled one: verdict "night", never quick; its groups, and whether it has core-macos, are ui_evidence.py's to say
    (--night: large-library, with the small gate of A184 all, test_small_gate.py)."""

    def setUp(self):
        self.ui = read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))

    def expressions(self):
        env = lambda key: re.search(rf"^ +{key}: \$\{{\{{ (.*) \}}\}}$", self.ui, re.M).group(1)  # noqa: E731
        verdict = re.search(r"\n    name: UI verdict \(\$\{\{ (.*) \}\}\)\n", self.ui).group(1)
        core_step = next(rule for name, rule, _ in job_steps(self.ui, "verdict")
                         if name == "macOS core tests with hard time limits")
        return {"UI_NIGHT": env("UI_NIGHT"), "UI_LATE": env("UI_LATE"), "UI_QUICK": env("UI_QUICK"),
                "UI_GROUPS": env("UI_GROUPS"), "verdict": verdict,
                "core-macos": ReadyPullRequestTests.condition(self.ui, "core-macos"),
                "verdict core step": core_step.replace("${{", "").replace("}}", "")}

    def test_the_input(self):
        self.assertIn("night", workflow_inputs(self.ui))
        block = self.ui.split("\n      night:\n", 1)[1].split("\n  # testflight.yml", 1)[0]
        self.assertIn("        type: boolean\n        default: false", block)

    def test_a_night_started_by_hand_is_the_scheduled_run(self):
        needs = {"plan": {"result": "success", "outputs": {"docs_only": "false"}}}
        scheduled = dict(dispatch_context("refs/heads/main", event="schedule"), needs=needs)
        for inputs in ({"night": True}, {"night": True, "groups": "auto", "quick": True}):
            started = dict(dispatch_context("refs/heads/main"), inputs=inputs, needs=needs)
            for name, expr in self.expressions().items():
                with self.subTest(inputs=inputs, expression=name):
                    self.assertEqual(gh_expr(expr, started), gh_expr(expr, scheduled))
        self.assertEqual(gh_expr(self.expressions()["verdict"], scheduled), "night")
        # Any choice is overruled by --night (ui_evidence.plan and gate, test_small_gate.py).
        self.assertIn("${UI_NIGHT:+--night} ${UI_LATE:+--late}", self.ui)
        self.assertIn("${UI_NIGHT:+--night} ${UI_LATE:+--core}", self.ui)
        # Without it a run by hand stays what it was.
        hand = dict(dispatch_context("refs/heads/main"), inputs={"groups": "auto"}, needs=needs)
        self.assertEqual(gh_expr(self.expressions()["verdict"], hand), "full")
        self.assertEqual(gh_expr(self.expressions()["UI_GROUPS"], hand), "auto")

    def test_every_schedule_condition_knows_the_input(self):
        for number, line in enumerate(self.ui.splitlines(), 1):
            code = strip_comment(line)
            if "'schedule'" in code:
                with self.subTest(line=number):
                    self.assertIn("inputs.night", code)


class StressEveryNightTests(unittest.TestCase):
    """Rebuild stage 1 (the owner's decision of 26.11.2026): the 10,000-photo pass is no merge
    check any more; it runs before each TestFlight build and every night on main (Monday to
    Saturday small and reused when main has a green one, Sunday the full 50,000)."""

    def setUp(self):
        self.text = read(os.path.join(ROOT, ".github", "workflows", "ui-stress.yml"))

    def env_expr(self, key):
        return re.search(rf"^  {key}: \$\{{\{{ (.*) \}}\}}$", self.text, re.M).group(1)

    def context(self, schedule=None, photos=None, minutes=None, night=None):
        event = "schedule" if schedule else "workflow_dispatch"
        inputs = {key: value for key, value in (("photos", photos), ("minutes", minutes), ("night", night)) if value}
        return {"github": {"event_name": event, "event": {"schedule": schedule} if schedule else {},
                           "workflow": "UI stress", "run_id": 7, "ref": "refs/heads/main"},
                "inputs": inputs}

    def test_the_nights_and_their_sizes(self):
        # A72 step 2 (1.12.2026): conductor.yml starts the passes at night (input night) with the
        # sizes the two old schedules had; the expressions still know the schedules.
        self.assertNotIn("cron:", "\n".join(strip_comment(line) for line in self.text.splitlines()))
        photos, minutes = self.env_expr("STRESS_PHOTOS"), self.env_expr("STRESS_MINUTES")
        reuse = re.search(r"REUSE: \$\{\{ (.*) \}\}", self.text).group(1)
        group = concurrency_group(self.text)
        cases = {"schedule Sunday": (self.context("40 0 * * 0"), ("50000", "45", "", "stress-night")),
                 "schedule Mon-Sat": (self.context("40 0 * * 1-6"), ("10000", "15", "yes", "stress-night")),
                 "by hand": (self.context(), ("10000", "15", "yes", "stress-main")),
                 "by hand 50000": (self.context(photos="50000", minutes="45"), ("50000", "45", "yes", "stress-main")),
                 "clock Sunday": (self.context(photos="50000", minutes="45", night=True), ("50000", "45", "", "stress-night")),
                 "clock Mon-Sat": (self.context(photos="10000", minutes="15", night=True), ("10000", "15", "yes", "stress-night"))}
        for name, (ctx, expected) in cases.items():
            with self.subTest(name=name):
                self.assertEqual((gh_expr(photos, ctx), gh_expr(minutes, ctx), gh_expr(reuse, ctx), gh_expr(group, ctx)), expected)
        sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
        import conductor
        nights = {slot.days: dict(slot.inputs) for slot in conductor.TIMETABLE if slot.workflow == "ui-stress.yml"}
        self.assertEqual(nights, {(6,): {"night": "true", "photos": "50000", "minutes": "45"},
                                  (0, 1, 2, 3, 4, 5): {"night": "true", "photos": "10000", "minutes": "15"}})
        self.assertIn("night", workflow_inputs(self.text))

    def test_the_merge_needs_no_stress_pass(self):
        ui = read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))
        self.assertNotIn("UI stress verdict' and 'UI verdict (full)' must be green", ui)
        self.assertIn("The 10,000-photo stress pass is no longer a merge check", ui)


class StressBeforeMergeTests(unittest.TestCase):
    """The owner's decision of 20.11.2026, 17:20: the stress pass runs once before the merge, and
    TestFlight takes its green by content; without one it runs there as before."""

    def test_the_stress_workflow_plans_names_and_judges_its_pass(self):
        text = read(os.path.join(ROOT, ".github", "workflows", "ui-stress.yml"))
        jobs = job_blocks(text)
        self.assertEqual(list(jobs)[:3], ["plan", "stress", "verdict"])
        plan = {n: r for n, _, r in job_steps(text, "plan")}["Key of this pass and whether it runs"]
        self.assertIn('ui_evidence.py stress-plan --photos "$STRESS_PHOTOS" --minutes "$STRESS_MINUTES" ${REUSE:+--reuse}', plan)
        # The weekly full pass never reuses; the nightly small one does (stage 1, 26.11.2026).
        self.assertIn("REUSE: ${{ !(github.event.schedule == '40 0 * * 0' || (inputs.night && inputs.photos == '50000')) && 'yes' || '' }}",
                      jobs["plan"])
        self.assertIn("fetch-depth: 0", jobs["plan"])
        # The key in the job's name, where the gate and later plans find it.
        self.assertIn("[${{ needs.plan.outputs.group }} app ${{ needs.plan.outputs.app }} tests ${{ needs.plan.outputs.tests }}]",
                      jobs["stress"])
        self.assertEqual(job_field(text, "stress", "if").strip(), "${{ needs.plan.outputs.run == 'true' }}")
        verdict = {n: r for n, _, r in job_steps(text, "verdict")}["Stress pass green for this app and test code"]
        self.assertIn('ui_evidence.py gate --stress "${STRESS_PHOTOS}-${STRESS_MINUTES}" --stress-only', verdict)
        self.assertIn("!inputs.release", job_field(text, "verdict", "if"))
        self.assertIn("name: UI stress verdict", jobs["verdict"])

    def test_testflight_checks_the_stress_pass_by_content(self):
        tf = read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))
        jobs = job_blocks(tf)
        gate = "\n".join(r for _, _, r in job_steps(tf, "ui-gate"))
        # Big and small gate, and the owner build (his word of 2.12.2026: the earlier green stress pass of this app).
        self.assertEqual(gate.count("--stress 10000-15"), 3)
        # Still called in every run with the small pass; the upload still needs it green
        # (a pass skipped for a green one by content leaves the called workflow green).
        self.assertIn("photos: '10000'", jobs["stress"])
        # The called workflow's plan reads earlier runs: the caller grants it.
        self.assertIn("actions: read", jobs["stress"])
        self.assertIn("checks: read", jobs["stress"])
        self.assertIn("minutes: '15'", jobs["stress"])
        self.assertIn("needs.stress.result == 'success'", job_field(tf, "release", "if"))
        self.assertIn("needs.release-smoke.result == 'success'", job_field(tf, "release", "if"))


class EnvironmentRetryTests(unittest.TestCase):
    """Rule 17.11.: an environment retry is counted and fixed at its cause, never hidden. The
    retries that exist are narrow (exact signatures, ui_tests.py INFRA; a boot that did not come
    up; an apt mirror) and each one shows in the check's annotations, not only in the log."""

    def test_the_ci_boot_retry_is_an_annotation(self):
        ci = read(os.path.join(ROOT, ".github", "workflows", "ci.yml"))
        step = ci.split("- name: Fresh simulator (erased and booted)\n", 1)[1].split("\n      - name: ", 1)[0]
        self.assertIn("for attempt in 1 2 3; do", step)
        self.assertIn("::warning title=Environment retry (simulator boot)::", step)
        self.assertIn('[ "$attempt" = 3 ] && { echo "simulator did not boot (3 attempts)"; exit 1; }', step)


class BootWaitTests(unittest.TestCase):
    """BEFUNDE Z18 (30.11.2026, UI run 46326316635): a boot hung its 900 s and the job's wait step
    gave up after the same 900 s, so the boot's retries never came to run. Every wait outlasts all
    attempts, and every attempt has a limit of its own."""

    def test_the_wait_steps_outlast_every_boot_attempt(self):
        sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
        import ui_tests
        for name in ("ui.yml", "testflight.yml", "ui-stress.yml"):
            text = read(os.path.join(ROOT, ".github", "workflows", name))
            loops = re.findall(r"for _ in \$\(seq 1 (\d+)\); do \[ -f sim-ready \] && break; sleep (\d+); done", text)
            self.assertEqual(len(loops), 1, name)
            count, pause = map(int, loops[0])
            self.assertGreaterEqual(count * pause, ui_tests.BOOT_WAIT_MIN_S, name)

    def test_the_fresh_simulator_steps_bound_each_attempt(self):
        sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
        import ui_tests
        for name in ("ci.yml", "ui.yml"):
            text = read(os.path.join(ROOT, ".github", "workflows", name))
            step = text.split("- name: Fresh simulator (erased and booted)\n", 1)[1].split("\n      - name: ", 1)[0]
            limit = f"perl -e 'alarm shift; exec @ARGV' {ui_tests.BOOTSTATUS_LIMIT_S} xcrun simctl bootstatus"
            self.assertIn(limit, step, name)
            self.assertNotIn("\n            xcrun simctl bootstatus", step, name)
            minutes = int(re.search(r"\n        timeout-minutes: (\d+)\n", step).group(1))
            # Three attempts with their pauses, then up to 5 min of settle.
            self.assertGreaterEqual(minutes * 60, 3 * (ui_tests.BOOTSTATUS_LIMIT_S + 15) + 300, name)


class ReleaseSkipTests(unittest.TestCase):
    """In a TestFlight run (release) CI's Mac job leaves out a step only when ui.yml, called in
    the same run right after it, builds the same thing itself (coordinator's rule for C4: no
    step whose product nobody else makes is dropped)."""

    def test_a_step_left_out_in_release_is_built_by_the_ui_flow(self):
        ci = read(os.path.join(ROOT, ".github", "workflows", "ci.yml"))
        ui = read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))
        build = "\n".join(run for _, _, run in job_steps(ui, "build"))
        # (The strings export is no test and has a switch of its own: StringsExportTests.)
        left_out = [(name, run) for name, rule, run in job_steps(ci, "ios") if "!inputs.release" in rule.replace(" ", "")
                    and "inputs.texts" not in rule]
        self.assertEqual([name for name, _ in left_out], ["Build UI tests"])
        for name, run in left_out:
            with self.subTest(step=name):
                actions = re.findall(r"xcodebuild\s+(?:\\\s*)?([a-z-]+)", run)
                schemes = re.findall(r"-scheme\s+(\S+)", run)
                self.assertTrue(actions and schemes, "the step builds something with xcodebuild")
                for action in actions:
                    self.assertRegex(build, rf"xcodebuild\s+(?:\\\s*)?{action}\b")
                for scheme in schemes:
                    self.assertRegex(build, rf"-scheme\s+{re.escape(scheme)}\b")
        # ui.yml's build runs in release mode (Linux core tests skipped there) and the TestFlight
        # run calls the UI flow after CI.
        # Since 27.11. the build does not wait for the Linux core tests (9.5 min); the verdict
        # needs them green instead.
        self.assertNotIn("core-linux", job_field(ui, "build", "needs"))
        self.assertIn("core-linux", job_field(ui, "verdict", "needs"))
        self.assertIn('[ "$CORE_LINUX" = success ]', job_blocks(ui)["verdict"])
        tf = read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))
        self.assertIn("tests", [need.strip() for need in job_field(tf, "ui", "needs").split(",")])
        self.assertIn("release: true", job_blocks(tf)["ui"])

    def test_the_step_reader(self):
        text = ("on: push\njobs:\n  a:\n    steps:\n      - name: One\n        if: x && !inputs.release\n        run: |\n"
                "          xcodebuild build-for-testing -scheme S\n      - uses: actions/checkout@v1\n      - name: Two\n"
                "        run: echo\n")
        self.assertEqual([(n, r) for n, r, _ in job_steps(text, "a")], [("One", "x && !inputs.release"), ("", ""), ("Two", "")])
        # A comment line inside a script does not end it.
        text = "on: push\njobs:\n  a:\n    steps:\n      - name: One\n        run: |\n          a\n          # note\n          b\n"
        self.assertEqual(job_steps(text, "a")[0][2], "a\nb")


class ReleaseSmokeTests(unittest.TestCase):
    """Review P5-03: every UI test ran a Debug build with -AlbumistUITest switches, and the Release
    build that is uploaded was never started before the upload (the archive and the manual
    Appetize job were the only Release builds). One UI test now runs on a Release build in every
    TestFlight run, beside the UI flow and the stress pass, and the upload needs it green."""

    def test_the_uploaded_configuration_is_ui_tested_first(self):
        text = read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))
        jobs = job_blocks(text)
        self.assertIn("release-smoke", jobs)
        smoke = jobs["release-smoke"]
        steps = {name: run for name, _, run in job_steps(text, "release-smoke")}
        build = steps["Build for testing (Release)"]
        self.assertRegex(build, r"xcodebuild build-for-testing\b")
        self.assertIn("-scheme AlbumistUI", build)
        self.assertIn("-configuration Release", build)
        self.assertIn("Release-iphonesimulator/Albumist.app", build)
        run = steps["Run UI tests"]
        self.assertIn("--only ReleaseSmokeUITests", run)
        self.assertIn("TEST_RUNNER_ALBUMIST_RELEASE_SMOKE: '1'", smoke)
        # A skipped test is no pass (the test skips itself without the variable).
        self.assertIn("Test Case '-[AlbumistUITests.ReleaseSmokeUITests test1_ReleaseBuildOnboardsAnalysesAndApplies]' passed", run)
        # Beside CI, the UI flow and the stress pass (since 26.11.2026, fast gate): it needs the
        # check only; a red CI still blocks the upload.
        self.assertEqual([n.strip() for n in job_field(text, "release-smoke", "needs").split(",")], ["check"])
        # Not in the owner build (his word of 2.12.2026), which runs no test job.
        self.assertEqual(job_field(text, "release-smoke", "if"),
                         "${{ needs.check.outputs.ready == 'true' && needs.check.outputs.gate != 'owner' "
                         "&& needs.check.outputs.light != 'true' }}")
        # The upload needs it green, with either gate (but a light build of the owner's, A184: test_small_gate.py).
        self.assertIn("release-smoke", [n.strip() for n in job_field(text, "release", "needs").split(",")])
        self.assertIn("needs.release-smoke.result == 'success'", job_field(text, "release", "if"))
        # Its repeats and flaky tests are counted with the others (flaky_history.RECORD).
        self.assertIn("name: ui-flaky-release-smoke-attempt-${{ github.run_attempt }}", smoke)
        self.assertIn("release-smoke", [n.strip() for n in job_field(text, "flaky", "needs").split(",")])

    def test_the_simulator_boots_after_the_release_build_not_beside_it(self):
        # 4.12.2026: on the 3-core, 7 GB Mac the Release build took 7.5 and 9 minutes alone (Mac proofs 47430968826,
        # 47431488657), 27 beside the booting simulator (Mac proof 47432657893: load 300-600, memory full), 22-29 in
        # the seven TestFlight runs before, and over 75 in run 47415575827, where the job's limit stopped it and
        # nothing was uploaded.
        text = read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))
        names = [name for name, _, _ in job_steps(text, "release-smoke")]
        build, boot = names.index("Build for testing (Release)"), names.index("Boot simulator (in the background)")
        self.assertLess(build, boot)
        self.assertLess(boot, names.index("Wait for the simulator"))
        self.assertLess(names.index("Wait for the simulator"), names.index("Run UI tests"))
        # E30-121 (23.12.2026): the stress pass and the night's speed tests too (their build took 8.5-12.5 min beside the
        # boot, 3.1-4.4 alone in ui.yml's UI build).
        for workflow, job, tests in (("ui-stress.yml", "stress", "Stress run"), ("nightly.yml", "speed", "Speed tests")):
            with self.subTest(workflow=workflow):
                names = [name for name, _, _ in job_steps(read(os.path.join(ROOT, ".github", "workflows", workflow)), job)]
                order = [names.index(name) for name in ("Install XcodeGen", "Build for testing",
                                                        "Boot simulator (in the background)", "Wait for the simulator", tests)]
                self.assertEqual(order, sorted(order))

    def test_a_testflight_run_never_needs_more_than_five_macs(self):
        # Second review of C7: the account runs five Macs at once. After CI's Mac job (the UI flow
        # waits for it), a TestFlight run has the UI groups (max-parallel in release mode), the
        # stress pass and the smoke test at the same time; the UI build job runs before the groups.
        # Since E30-121 (23.12.2026) CI's Mac job starts with those two instead of after the Linux tests: still three.
        ui = read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))
        found = re.search(r"\n      max-parallel: \$\{\{ \(inputs\.release \|\| .*\) && (\d) \|\| (\d) \}\}\n", ui)
        self.assertIsNotNone(found, "ui.yml: max-parallel ${{ (inputs.release || a late group) && N || 4 }}")
        in_release, otherwise = int(found.group(1)), int(found.group(2))
        # Outside TestFlight four groups (27.11.): with CI's Mac job five, the account's limit; three while a group
        # follows on the UI build's Mac (FullRunQueueWiringTests, test_the_groups_at_once_and_the_build_name).
        self.assertEqual(otherwise, 4)
        tf = read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))
        # After CI: the groups, the stress pass and the Release smoke test (both start with CI,
        # since A166, 22.12.2026, and 26.11., and may still run). During CI at most three: CI's Mac
        # job, the Release smoke test and the stress pass or, with the fast gate, the UI smoke test
        # (one Mac; the UI flow and the stress pass skip).
        after_ci = [job for job in ("stress", "release-smoke")
                    if set(n.strip() for n in job_field(tf, job, "needs").split(",")) & {"tests", "check"}]
        self.assertEqual(after_ci, ["stress", "release-smoke"])
        self.assertLessEqual(in_release + len(after_ci), 5)
        self.assertEqual([n.strip() for n in job_field(tf, "ui-fast", "needs").split(",")], ["check"])

    def test_the_smoke_test_runs_only_there_and_as_a_user_would(self):
        path = os.path.join(ROOT, "App", "AlbumistUITests", "ReleaseSmokeUITests.swift")
        swift = read(path)
        self.assertIn('environment["ALBUMIST_RELEASE_SMOKE"] == "1"', swift)
        self.assertIn("throw XCTSkip(", swift)
        self.assertIn("func test1_ReleaseBuildOnboardsAnalysesAndApplies()", swift)
        # No test switch of the app: a Release build ignores them, and the test must not lean on one.
        self.assertNotIn('"-AlbumistUITest', swift)
        # Nor on what only UI runs draw (Z581, night run 51698181425): the marker of the analysis at rest is not in a
        # Release build, so there the test reads the line in the settings.
        views = read(os.path.join(ROOT, "App", "Albumist", "Views", "LibraryStatusSection.swift"))
        marker = views[views.index("struct AnalysisAtRestMarker"):]
        self.assertIn("if UITestSupport.isRunning", marker[:marker.index('"analysis.atRest"')])
        analysis = read(os.path.join(ROOT, "App", "AlbumistUITests", "UITestScreens+Analysis.swift"))
        self.assertIn('static let readsSettings = ProcessInfo.processInfo.environment["ALBUMIST_RELEASE_SMOKE"] == "1"', analysis)
        idle = analysis[analysis.index("static func isIdle("):]
        self.assertIn("(readsSettings && restsInSettings(app))", idle[:idle.index("\n        }\n")])
        self.assertIn("UITestScreens.Analysis.counts(app", swift)
        for name in ("ui.yml", "ui-stress.yml", "ci.yml"):
            with self.subTest(workflow=name):
                self.assertNotIn("ALBUMIST_RELEASE_SMOKE", read(os.path.join(ROOT, ".github", "workflows", name)))


class DocsOnlyPullRequestTests(unittest.TestCase):
    """Rebuild stage S7 (30.11.2026): every pull request gets "UI verdict (full)" (and CI's checks),
    so they can be required checks of main; a pull request of documentation only gets them
    green within minutes and starts no Mac job (ui_evidence.py docs-only, changes.py)."""

    # The Macs of A186 and A248 (mac_keep.MACS) start only with the plan's output keep: test_mac_keep.py, test_a_run_goes_one_way_or_the_other.
    MAC_JOBS = ("core-macos", "build", "ui", "ui-late", "ui-replace", *mac_keep.MACS)

    def setUp(self):
        self.ci = read(os.path.join(ROOT, ".github", "workflows", "ci.yml"))
        self.ui = read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))
        self.supersede = read(os.path.join(ROOT, ".github", "workflows", "ui-supersede.yml"))

    @staticmethod
    def on_pull_request(text):
        return "\n".join(strip_comment(line) for line in text.split("\n  pull_request:\n", 1)[1].splitlines()[:6])

    def test_no_path_filter_on_pull_requests(self):
        for name, text in (("ci", self.ci), ("ui", self.ui), ("ui-supersede", self.supersede)):
            with self.subTest(workflow=name):
                self.assertNotIn("paths", self.on_pull_request(text).split("\n  workflow")[0].split("\npermissions")[0])

    def test_the_plan_asks_first_and_only_on_pull_requests(self):
        steps = {name: (rule, run) for name, rule, run in job_steps(self.ui, "plan")}
        rule, run = steps["Documentation only?"]
        self.assertIn("github.event_name == 'pull_request'", rule)
        self.assertIn("ui_evidence.py docs-only --base HEAD^1 --head HEAD", run)
        self.assertIn("steps.docs.outputs.docs_only != 'true'", steps["Plan the UI groups"][0])
        self.assertIn("docs_only: ${{ (steps.docs.outputs.docs_only == 'true' || steps.draft.outputs.needed == 'false') "
                      "&& 'true' || 'false' }}", job_blocks(self.ui)["plan"])
        names = [name for name, _, _ in job_steps(self.ui, "plan")]
        self.assertLess(names.index("Documentation only?"), names.index("Plan the UI groups"))

    def test_no_mac_job_for_documentation_only(self):
        for kind, draft in (("ready", False), ("draft", True)):
            needs = {"plan": {"result": "success", "outputs": {"docs_only": "true", "count": "",
                                                               "late_count": "", "matrix": ""}},
                     "build": {"result": "skipped"}}
            ctx = dict(pr_context(draft=draft), needs=needs)
            for job in ("core-macos", "build"):
                with self.subTest(kind=kind, job=job):
                    self.assertIn("xcode", job_field(self.ui, job, "runs-on"))
                    expr = ReadyPullRequestTests.condition(self.ui, job)
                    self.assertFalse(gh_expr(expr, ctx))
                    # The same pull request with code: the job runs as before (core-macos when ready).
                    code = dict(ctx, needs=dict(needs, plan={"result": "success", "outputs": {"docs_only": "false",
                                                                                             "count": "3"}}))
                    self.assertEqual(bool(gh_expr(expr, code)), job == "build" or not draft)
        # The groups of ui need the Linux job build-started (BAU-LISTE B3: they boot while the build runs), which runs
        # under the build's own rule and only when ui has a group (first_group): no Mac job for documentation either.
        # ui-replace (Z28) also needs ui-watch green, which needs the build: no build, no replacement.
        for job, needed in (("ui", "build-started"), ("ui-late", "build"), ("ui-replace", "build")):
            with self.subTest(job=job):
                self.assertIn(needed, job_field(self.ui, job, "needs"))
                self.assertIn(f"needs.{needed}.result == 'success'", job_field(self.ui, job, "if"))
        expr = ReadyPullRequestTests.condition(self.ui, "build-started").replace(
            "fromJSON(needs.plan.outputs.matrix).include[0].group", "first_group")
        for kind, draft in (("ready", False), ("draft", True)):
            with self.subTest(job="build-started", kind=kind):
                self.assertIn("ubuntu", job_field(self.ui, "build-started", "runs-on"))
                docs = {"plan": {"result": "success", "outputs": {"docs_only": "true", "count": ""}}}
                self.assertFalse(gh_expr(expr, dict(pr_context(draft=draft), needs=docs, first_group=None)))
                code = {"plan": {"result": "success", "outputs": {"docs_only": "false", "count": "3"}}}
                self.assertTrue(gh_expr(expr, dict(pr_context(draft=draft), needs=code, first_group="flow-other")))
                self.assertFalse(gh_expr(expr, dict(pr_context(draft=draft), needs=code, first_group="none")))
        # Every other job that runs on a Mac is one of these (a new Mac job must say what it does here).
        macs = [job for job in job_blocks(self.ui) if "xcode" in job_field(self.ui, job, "runs-on")]
        self.assertEqual(sorted(macs), sorted(self.MAC_JOBS))

    def test_the_verdict_is_green_on_the_linux_tests_alone(self):
        steps = job_steps(self.ui, "verdict")
        by_name = {name: rule for name, rule, _ in steps}
        self.assertIn("needs.plan.outputs.docs_only == 'true'", by_name["Documentation only (no Mac job)"])
        self.assertNotIn("docs_only", by_name["Core tests (Linux) green"])  # documentation or not
        for name in ("macOS core tests with hard time limits", "Smoke test green (draft)",
                     "Test output kept by the groups", "UI groups green for this app and test code"):
            with self.subTest(step=name):
                self.assertIn("needs.plan.outputs.docs_only != 'true'", by_name[name])
        # The verdict runs (and is named "full" on a ready pull request) also when no Mac job ran.
        self.assertNotIn("docs_only", job_field(self.ui, "verdict", "if"))
        self.assertIn("ubuntu", job_field(self.ui, "verdict", "runs-on"))

    def test_ci_keeps_its_mac_job_off_through_changes(self):
        self.assertIn("needs.changes.outputs.code != 'false'", job_field(self.ci, "ios", "if"))
        with open(os.path.join(ROOT, ".github", "scripts", "changes.py"), encoding="utf-8") as f:
            self.assertIn('pull_request_docs_only(head) if event_name == "pull_request"', f.read())


class MainSkipWorkflowTests(unittest.TestCase):
    """A75 (1.12.2026): changes.py skips CI's macOS job on main only for a tree whose merged pull
    request passed a full UI run that checked the Mac jobs. What it reads from ui.yml (run-name,
    verdict name, the verdict's Mac steps) must stay as it is there, or the skip would match
    nothing (more runs, never fewer) or, worse, a documentation-only verdict."""

    def setUp(self):
        self.ci = read(os.path.join(ROOT, ".github", "workflows", "ci.yml"))
        self.ui = read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))
        self.changes_yml = read(os.path.join(ROOT, ".github", "workflows", "changes.yml"))
        sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
        os.environ.setdefault("GITHUB_REPOSITORY", "owner/repo")
        import changes
        self.changes = changes

    def test_the_merge_commit_is_read_from_the_run_name(self):
        self.assertIn("format('[merge {0}] {1}', github.sha, github.event.pull_request.title)", self.ui)
        found = self.changes.MERGE.match(f"[merge {'ab' * 20}] A pull request")
        self.assertEqual(found.group(1), "ab" * 20)
        self.assertIsNone(self.changes.MERGE.match(f"Re: [merge {'ab' * 20}] A pull request"))

    def test_the_verdict_and_its_mac_steps_are_those_of_ui_yml(self):
        name = job_field(self.ui, "verdict", "name")
        self.assertEqual(self.changes.UI_VERDICT, "UI verdict (full)")
        self.assertTrue(name.startswith("UI verdict (${{") and "'full'" in name, name)
        rules = {step: rule for step, rule, _ in job_steps(self.ui, "verdict")}
        draft = "!(github.event_name == 'pull_request' && github.event.pull_request.draft)"
        for step in self.changes.MAC_STEPS:
            with self.subTest(step=step):
                # Skipped in a documentation-only run and in a draft's: neither verdict counts.
                self.assertIn("needs.plan.outputs.docs_only != 'true'", rules[step])
                self.assertIn(draft, rules[step])

    def test_only_cis_mac_job_is_skipped_this_way(self):
        self.assertEqual(self.changes.MAIN_SKIP_WORKFLOW, "ci.yml")
        self.assertIn("default: ci.yml", self.changes_yml)
        self.assertNotIn("with:", job_blocks(self.ci)["changes"])  # CI's own runs count as tested
        self.assertIn("needs.changes.outputs.code != 'false'", job_field(self.ci, "ios", "if"))


class LateGroupConditionTests(unittest.TestCase):
    """Which of ui, ui-late and the summary run, by the plan's two matrices (A74, 30.11.2026; second
    review of A73 and A74, K1: these conditions had no test). Since A74 a pull request's run plans
    every group into the matrix of ui (late_count 0): ui-late must stay off then, or it would start
    the placeholder group "none" on a Mac. With only groups after core-macos (MAC_GROUPS 0 in
    test_ui_evidence.py) ui must stay off, and the summary must still collect ui-late's records."""

    def setUp(self):
        self.ui = read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))

    def condition(self, job):
        """The job's if: for gh_expr, which knows no functions: the run is not cancelled (always()
        and !cancelled() true), and the first group of ui's matrix is given as first_group."""
        expr = job_field(self.ui, job, "if").replace("${{", "").replace("}}", "").strip()
        for function, value in (("!cancelled()", "true"), ("always()", "true"),
                                ("fromJSON(needs.plan.outputs.matrix).include[0].group", "first_group")):
            expr = expr.replace(function, value)
        self.assertIsNone(re.search(r"\w\(", expr), expr)
        return expr

    def test_ui_ui_late_and_summary_by_the_plan(self):
        hand = dispatch_context("refs/heads/claude/x")
        testflight = dispatch_context("refs/heads/main", "TestFlight", True, "workflow_call")
        # kind: (context, ui's first group, late_count, result of build, of build-started, ui, ui-late) -> runs ui,
        # ui-late, summary. Since BAU-LISTE B3 ui needs build-started (green once the build has a Mac): a build red
        # after it had a Mac still starts the groups, which stop red in their step "Wait for the UI build".
        cases = {
            "pull request (all four groups in ui)": (pr_context(), "flow-other", "0", "success", "success", "success",
                                                     "skipped", (True, False, True)),
            "by hand with large-library": (hand, "large-library", "1", "success", "success", "success", "success",
                                           (True, True, True)),
            "only groups after core-macos": (hand, "none", "1", "success", "skipped", "skipped", "success",
                                             (False, True, True)),
            "every group green already (no build)": (pr_context(), "none", "0", "skipped", "skipped", "skipped",
                                                     "skipped", (False, False, False)),
            "UI build red after it had a Mac": (pr_context(), "flow-other", "0", "failure", "success", "failure",
                                                "skipped", (True, False, True)),
            "UI build without a Mac": (pr_context(), "flow-other", "0", "failure", "failure", "skipped", "skipped",
                                       (False, False, False)),
            "documentation only": (pr_context(), None, "", "skipped", "skipped", "skipped", "skipped",
                                   (False, False, False)),
            "TestFlight (no late groups, no summary)": (testflight, "large-library", "0", "success", "success", "success",
                                                        "skipped", (True, False, False)),
        }
        for kind, (ctx, first, late, build, started, ui, ui_late, runs) in cases.items():
            with self.subTest(kind=kind):
                # ui-replace (Z28) is skipped in all of these: no group went without a Mac. kept (A186) too: no run kept one.
                needs = {"plan": {"result": "success", "outputs": {"late_count": late}}, "build": {"result": build},
                         "build-started": {"result": started}, "ui": {"result": ui}, "ui-late": {"result": ui_late},
                         "ui-replace": {"result": "skipped"}, "kept": {"result": "skipped"}}
                context = dict(ctx, needs=needs, first_group=first)
                self.assertEqual(tuple(bool(gh_expr(self.condition(job), context)) for job in ("ui", "ui-late", "summary")),
                                 runs)


class ReplacementWiringTests(unittest.TestCase):
    """Z28 (Fuchs 2.12.2026, 15:26, E30-30; .github/scripts/ui_replace.py): which runs get the watcher ui-watch and
    the replacement ui-replace, what they need, and what waits for them. ERGEBNIS-Z28.md 4: only the full run of a
    pull request, never with inputs.release (TestFlight, the daily build), never the nightly run, CI or a run by
    hand (but the Mac proof); only groups, one wave; verdict and summary wait; a switch; own artifact names; the
    watcher's rights and time limit. The conditions are evaluated as in LateGroupConditionTests."""

    # ui's condition before Z28 (since BAU-LISTE B3 the groups need build-started, green once the build has a Mac).
    OLD_UI = ("!cancelled() && needs.build-started.result == 'success' && "
              "fromJSON(needs.plan.outputs.matrix).include[0].group != 'none'")

    def setUp(self):
        self.ui = read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))
        self.testflight = read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))
        sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
        import ui_evidence
        import ui_replace
        self.ui_evidence, self.ui_replace = ui_evidence, ui_replace

    def condition(self, job, cancelled=False, expr=None):
        """The job's if: for gh_expr: !cancelled() and always() as the run is (not) cancelled, the first group of
        ui's matrix as first_group."""
        expr = (expr or job_field(self.ui, job, "if")).replace("${{", "").replace("}}", "").strip()
        for function, value in (("!cancelled()", "false" if cancelled else "true"), ("always()", "true"),
                                ("fromJSON(needs.plan.outputs.matrix).include[0].group", "first_group")):
            expr = expr.replace(function, value)
        self.assertIsNone(re.search(r"\w\(", expr), expr)
        return expr

    @staticmethod
    def contexts():
        """kind: (context, whether ui-watch runs there when its UI build is green)."""
        hand = dispatch_context("refs/heads/claude/x")
        proof = dict(hand, inputs={"replace_proof": "contrast", "groups": "contrast", "quick": True})
        return {
            "ready pull request": (pr_context(), True),
            "draft (smoke test)": (pr_context(draft=True), False),
            "pull request from a fork": (pr_context(fork=True), False),
            "TestFlight and its daily build (release)": (dispatch_context("refs/heads/main", "TestFlight", True,
                                                                          "workflow_call"), False),
            "by hand": (hand, False),
            "by hand, quick": (dict(hand, inputs={"quick": True}), False),
            "night (schedule)": (dispatch_context("refs/heads/main", event="schedule"), False),
            "night (input night)": (dict(hand, inputs={"night": True}), False),
            "Mac proof by hand (input replace_proof)": (proof, True),
        }

    @staticmethod
    def context(ctx, build="success", first="flow-other", attempt="1", switch=None, plan="success", watch=None,
                started=None, groups_from="1"):
        github = dict(ctx["github"], run_attempt=attempt, job="ui-watch")
        # build-started (B3) as the build: green once it has a Mac, so here green or not with it, unless `started`.
        # `groups_from`: the attempt in which it was green, so in which the groups first started; a restart keeps it.
        needs = {"plan": {"result": plan, "outputs": {}}, "build": {"result": build},
                 "build-started": {"result": started or build, "outputs": {"attempt": groups_from}}}
        if watch is not None:
            needs["ui-watch"] = watch
        return dict(ctx, github=github, needs=needs, first_group=first, vars={} if switch is None else {"UI_REPLACE_LOST": switch})

    def test_the_watcher_only_in_the_full_run_of_a_pull_request(self):
        watch = self.condition("ui-watch")
        for kind, (ctx, runs) in self.contexts().items():
            with self.subTest(kind=kind):
                self.assertEqual(bool(gh_expr(watch, self.context(ctx))), runs)
        ready = self.contexts()["ready pull request"][0]
        proof = self.contexts()["Mac proof by hand (input replace_proof)"][0]
        cases = {
            # #75 (46848285102): the UI build got no Mac; no group ran, nothing to replace (ui-requeue.yml restarts).
            "UI build without a Mac": (dict(build="cancelled"), False),
            "UI build red": (dict(build="failure"), False),
            # Second review B3, K1: "UI build has a Mac" red (API unreadable, its runner lost) and the build green: no
            # group started; the watcher would read for 72 min and hold the verdict.
            "UI build has a Mac red, the build green": (dict(started="failure"), False),
            "UI build has a Mac cancelled, the build green": (dict(started="cancelled"), False),
            "documentation only, every group green already, Dependabot (no plan)": (dict(build="skipped"), False),
            "Dependabot": (dict(build="skipped", plan="skipped"), False),
            "every group after the UI build (ui-late)": (dict(first="none"), False),
            "attempt 2 (a restart of single groups by ui-requeue.yml or by hand)": (dict(attempt="2"), False),
            # 51168494683 (22.12.2026): the UI build got no Mac in attempt 1, so the groups first started in attempt 2.
            "attempt 2, the groups' first": (dict(attempt="2", groups_from="2"), True),
            "attempt 3 after it": (dict(attempt="3", groups_from="2"), False),
            "attempt 2, the UI build without a Mac again": (dict(attempt="2", groups_from="", build="cancelled"), False),
            "switched off": (dict(switch="off"), False),
            "switch set otherwise": (dict(switch="on"), True),
        }
        for kind, (change, runs) in cases.items():
            with self.subTest(kind=kind):
                self.assertEqual(bool(gh_expr(watch, self.context(ready, **change))), runs)
        self.assertFalse(gh_expr(watch, self.context(proof, switch="off")))
        # A run cancelled as a whole (ui-supersede.yml after a newer push, by hand): no watch.
        self.assertFalse(gh_expr(self.condition("ui-watch", cancelled=True), self.context(ready)))

    def test_the_replacement_only_after_the_watcher_named_groups(self):
        replace = self.condition("ui-replace")
        ready = self.contexts()["ready pull request"][0]
        green = {"result": "success", "outputs": {"count": "3", "matrix": "{}"}}
        self.assertTrue(gh_expr(replace, self.context(ready, watch=green)))
        self.assertTrue(gh_expr(replace, self.context(ready, watch=green, attempt="2", groups_from="2")))
        for kind, (change, watch) in {
            "nothing replaced": ({}, dict(green, outputs={"count": "0"})),
            "no output (the step failed)": ({}, dict(green, outputs={"count": ""})),
            "watcher skipped": ({}, {"result": "skipped", "outputs": {}}),
            "watcher red": ({}, {"result": "failure", "outputs": {"count": "3"}}),
            "watcher cancelled": ({}, {"result": "cancelled", "outputs": {"count": "3"}}),
            "attempt 2": ({"attempt": "2"}, green),
            "attempt 3 after a replacement in attempt 2": ({"attempt": "3", "groups_from": "2"}, green),
            "UI build not green": ({"build": "cancelled"}, green),
        }.items():
            with self.subTest(kind=kind):
                self.assertFalse(gh_expr(replace, self.context(ready, watch=watch, **change)))
        self.assertFalse(gh_expr(self.condition("ui-replace", cancelled=True), self.context(ready, watch=green)))

    def test_the_groups_job_is_unchanged_but_in_the_mac_proof(self):
        ui, old = self.condition("ui"), self.condition("ui", expr=self.OLD_UI)
        for kind, (ctx, _) in self.contexts().items():
            for build in ("success", "cancelled"):
                with self.subTest(kind=kind, build=build):
                    context = self.context(ctx, build=build)
                    proof = kind.startswith("Mac proof")
                    self.assertEqual(bool(gh_expr(ui, context)), False if proof else bool(gh_expr(old, context)))

    def test_verdict_and_summary_wait_for_the_replacement(self):
        self.assertEqual(job_field(self.ui, "ui-watch", "needs"), "plan, build, build-started")
        self.assertEqual(job_field(self.ui, "ui-replace", "needs"), "plan, build, build-started, ui-watch")
        # The attempt they compare is the one that ran build-started: its step writes GitHub's own number.
        started = job_blocks(self.ui)["build-started"]
        self.assertIn("      attempt: ${{ steps.started.outputs.attempt }}\n", started)
        self.assertIn('        id: started\n        run: echo "attempt=$GITHUB_RUN_ATTEMPT" >> "$GITHUB_OUTPUT"', started)
        verdict = job_field(self.ui, "verdict", "needs").split(", ")
        self.assertEqual(sorted(verdict), sorted(["plan", "build", "ui", "ui-late", "ui-watch", "ui-replace", "kept",
                                                  "core-macos", "core-linux"]))
        self.assertIn("ui-replace", job_field(self.ui, "summary", "needs").split(", "))
        summary = self.condition("summary")
        skipped = {"result": "skipped"}
        for kind, (results, runs) in {
            "the Mac proof (ui skipped, ui-replace ran)": (("skipped", "skipped", "success"), True),
            "a pull request with a replacement": (("failure", "skipped", "success"), True),
            "nothing ran": (("skipped", "skipped", "skipped"), False),
        }.items():
            with self.subTest(kind=kind):
                needs = {job: {"result": result} for job, result in zip(("ui", "ui-late", "ui-replace", "kept"), (*results, "skipped"))}
                self.assertEqual(bool(gh_expr(summary, dict(pr_context(), needs=needs))), runs)
        testflight = dispatch_context("refs/heads/main", "TestFlight", True, "workflow_call")
        needs = {"ui": {"result": "success"}, "ui-late": skipped, "ui-replace": skipped}
        self.assertFalse(gh_expr(summary, dict(testflight, needs=needs)))

    def test_the_replacement_is_the_groups_job_with_the_watchers_matrix(self):
        block = job_blocks(self.ui)["ui-replace"]
        self.assertIn("    env: *ui-env\n", block + "\n")
        self.assertIn("    steps: *ui-steps", block)
        self.assertEqual(job_field(self.ui, "ui-replace", "name"), job_field(self.ui, "ui", "name"))
        self.assertEqual(job_field(self.ui, "ui-replace", "runs-on"), job_field(self.ui, "ui", "runs-on"))
        self.assertIn("matrix: ${{ fromJSON(needs.ui-watch.outputs.matrix) }}", block)
        self.assertIn("matrix: ${{ fromJSON(needs.plan.outputs.matrix) }}", job_blocks(self.ui)["ui"])
        self.assertIn("fail-fast: false", block)
        # At most the groups that got no Mac, never more at once than the full run's groups (no cap, E30-32).
        self.assertIn(f"max-parallel: {self.ui_evidence.MAC_GROUPS}\n", block + "\n")
        if yaml is not None:
            jobs = yaml.safe_load(self.ui)["jobs"]
            for key in ("env", "steps", "timeout-minutes", "runs-on", "name"):
                with self.subTest(key=key):
                    self.assertEqual(jobs["ui-replace"][key], jobs["ui"][key])
            self.assertEqual(jobs["ui-replace"]["timeout-minutes"], self.ui_evidence.GROUP_TIMEOUT_MINUTES)

    def test_a_skipped_replacement_does_not_read_its_matrix(self):
        # Skipped ui-watch (every run but a ready pull request's): empty outputs, so ui-replace's matrix would be
        # fromJSON(''). GitHub does not read the matrix of a job its if: skips: the documentation-only run
        # 46559118344 (fixtures/a100-queue) skipped ui and ui-late while the plan's matrix outputs were empty (its step
        # "Plan the UI groups" skipped) and ended green.
        with open(os.path.join(ROOT, ".github", "scripts", "tests", "fixtures", "a100-queue", "docs-only-46559118344.json"),
                  encoding="utf-8") as f:
            doc = json.load(f)
        listed = doc["jobs"]["46559118344"]
        listed = listed["jobs"] if isinstance(listed, dict) else listed
        self.assertEqual(doc["workflow_runs"][0]["conclusion"], "success")
        plan = next(job for job in listed if job["name"] == "UI plan (which groups run)")
        self.assertEqual(next(s for s in plan["steps"] if s["name"] == "Plan the UI groups")["conclusion"], "skipped")
        groups = [job for job in listed if job["name"].startswith("UI ${{ matrix.title }}")]
        self.assertEqual([(job["status"], job["conclusion"]) for job in groups], [("completed", "skipped")] * 2)
        self.assertIn("matrix: ${{ steps.plan.outputs.matrix }}", job_blocks(self.ui)["plan"])
        self.assertIn("matrix: ${{ fromJSON(needs.plan.outputs.matrix) }}", job_blocks(self.ui)["ui"])
        self.assertIn("matrix: ${{ fromJSON(needs.plan.outputs.late_matrix) }}", job_blocks(self.ui)["ui-late"])
        self.assertIn("needs.ui-watch.outputs.count != ''", job_field(self.ui, "ui-replace", "if"))

    def test_own_artifact_names(self):
        steps = job_blocks(self.ui)["ui"]
        suffix = "${{ github.job == 'ui-replace' && '-replacement' || '' }}"
        for name in ("ui-out-${{ matrix.group }}%s-attempt-${{ github.run_attempt }}" % suffix,
                     "ui-results-${{ matrix.group }}%s" % suffix,
                     "ui-flaky-${{ matrix.group }}%s-attempt-${{ github.run_attempt }}" % suffix):
            with self.subTest(name=name):
                self.assertIn(f"name: {name}\n", steps + "\n")
        expr = suffix.replace("${{", "").replace("}}", "").strip()
        self.assertEqual(gh_expr(expr, {"github": {"job": "ui"}}), "")
        self.assertEqual(gh_expr(expr, {"github": {"job": "ui-replace"}}), self.ui_evidence.REPLACEMENT_SUFFIX)
        self.assertEqual(self.ui_replace.ARTIFACT_SUFFIX, self.ui_evidence.REPLACEMENT_SUFFIX)
        # The verdict and the summary download them by pattern.
        self.assertIn("pattern: ui-out-*", job_blocks(self.ui)["verdict"])
        self.assertIn("pattern: ui-flaky-*", job_blocks(self.ui)["summary"])

    def test_the_watcher_reads_only_and_outlasts_githubs_wait(self):
        block = job_blocks(self.ui)["ui-watch"]
        self.assertIn("ubuntu", job_field(self.ui, "ui-watch", "runs-on"))
        if yaml is not None:
            job = yaml.safe_load(self.ui)["jobs"]["ui-watch"]
            self.assertEqual(job["permissions"], {"contents": "read", "actions": "read", "checks": "read"})
            self.assertEqual(job["outputs"], {"matrix": "${{ steps.watch.outputs.matrix }}",
                                              "count": "${{ steps.watch.outputs.count }}"})
            step = next(s for s in job["steps"] if s.get("name") == self.ui_replace.WATCH_STEP)
            self.assertEqual(step["id"], "watch")
            self.assertIs(step["continue-on-error"], True)
            self.assertEqual(step["run"], "python3 .github/scripts/ui_replace.py")
            self.assertEqual(step["env"]["PLAN_MATRIX"], "${{ needs.plan.outputs.matrix }}")
            self.assertEqual(step["env"]["PLAN_LATE_MATRIX"], "${{ needs.plan.outputs.late_matrix }}")
            self.assertEqual(step["env"]["GH_TOKEN"], "${{ github.token }}")
            self.assertIn("inputs.replace_proof", step["env"]["UI_REPLACE_PROOF"])
            checkout = job["steps"][0]
            # GitHub's longest wait seen before "not acquired": 70.6 min (46724749468). The step outlasts the
            # script's limit with its last reads; checkout and step fit in the job.
            limit = self.ui_replace.LIMIT + self.ui_replace.POLL + self.ui_replace.SETTLE
            self.assertGreater(job["timeout-minutes"], 70.6)
            self.assertGreaterEqual(step["timeout-minutes"] * 60, limit + 120)
            self.assertLess(step["timeout-minutes"] + checkout["timeout-minutes"], job["timeout-minutes"])
        self.assertIn("permissions:", block)
        self.assertNotIn("write", block)
        # testflight.yml calls ui.yml: it grants what ui-watch asks for (CalledWorkflowPermissionTests checks all).
        calls = [b for b in job_blocks(self.testflight).values() if "uses: ./.github/workflows/ui.yml" in b]
        for call in calls:
            self.assertIn("actions: read", call)
            self.assertIn("checks: read", call)

    def test_the_proof_input_is_by_hand_only(self):
        if yaml is None:
            self.skipTest("PyYAML is missing (it is on the hosted runners)")
        on = yaml.safe_load(self.ui).get("on", yaml.safe_load(self.ui).get(True))
        self.assertIn("replace_proof", on["workflow_dispatch"]["inputs"])
        self.assertEqual(on["workflow_dispatch"]["inputs"]["replace_proof"]["default"], "")
        self.assertNotIn("replace_proof", on["workflow_call"]["inputs"])
        self.assertIsNone(SKIP_INPUT.search("replace_proof"))


class LinuxGateWiringTests(unittest.TestCase):
    """A71 (Fuchs 30.11.2026: "rote Läufe sollten vermieden werden. Zumindest die langen"): a pull
    request whose Linux checks are red on its head commit starts no Mac (linux_gate.py, step "Linux
    checks of this commit" of the plan job). Second review of A71, B3: a slip in this wiring (a
    missing permission, a renamed CI job, a step after a Mac job) would switch the gate off
    silently, since it lets every unreadable or unknown case through."""

    MAC_JOBS = DocsOnlyPullRequestTests.MAC_JOBS
    STEP = "Linux checks of this commit"
    AGAIN = "Linux checks of this commit again (after the Mac queue)"

    def setUp(self):
        self.ci = read(os.path.join(ROOT, ".github", "workflows", "ci.yml"))
        self.ui = read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))
        self.testflight = read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))

    def step_text(self):
        """The gate step as written in the plan job (comments left out)."""
        return job_blocks(self.ui)["plan"].split(f"- name: {self.STEP}\n", 1)[1].split("\n      - ", 1)[0]

    def test_a_full_run_by_hand_stops_at_red_core_tests_of_its_commit(self):
        # Second review of A176, M3: its verdict is "UI verdict (full)" too, and the hard time limits are on Linux now.
        text = self.step_text()
        self.assertNotIn("continue-on-error", text)
        expr = re.search(r"if: \$\{\{ (.*) \}\}", text).group(1)
        env = dict(re.findall(r"          ([A-Z_]+): \$\{\{ (.*) \}\}", text))

        def step(event="workflow_dispatch", **inputs):
            context = dispatch_context("refs/heads/claude/x", event=event) if event != "pull_request" else pr_context()
            context["inputs"], context["steps"] = inputs, {"docs": {"outputs": {}}, "draft": {"outputs": {}}}
            return bool(gh_expr(expr, context)), gh_expr(env["BY_HAND"], context)
        for inputs in ({}, {"quick": False, "night": False, "release": False}):
            self.assertEqual(step(**inputs), (True, "true"))
        self.assertEqual(step("pull_request"), (True, ""))
        for left_out in ({"quick": True}, {"night": True}, {"release": True}, {"event": "schedule"}):
            with self.subTest(left_out=left_out):
                self.assertFalse(step(**left_out)[0])
        self.assertEqual(env["HEAD_SHA"], "github.event.pull_request.head.sha || github.sha")
        self.assertIn('linux_gate.py --sha "$HEAD_SHA" ${BY_HAND:+--wait 0 --core-only}\n', text + "\n")

    def test_a_full_hand_start_rechecks_linux_after_the_queue(self):
        from test_linux_gate import linux_gate, only
        rules = {name: rule[4:-3] for name, rule, _ in job_steps(self.ui, "plan")}
        full = dispatch_context("refs/heads/claude/x")
        full["inputs"] = {"quick": False, "night": False, "release": False}
        red = dict(only("be07af56", linux_gate.CORE)[0], name="Core tests, load (Linux)")
        pending = dict(red, status="in_progress", conclusion=None)
        self.assertTrue(gh_expr(rules[self.STEP], full))
        self.assertEqual(linux_gate.gate(lambda: [pending], wait=0)[0], 0)
        for outcome in ("success", "failure", "skipped"):
            with self.subTest(queue=outcome):
                ctx = dict(full, steps={"queue": {"outcome": outcome}})
                checked = gh_expr(rules[self.AGAIN], ctx)
                status = linux_gate.gate(lambda: [red], wait=0)[0] if checked else 0
                self.assertEqual(status, 0 if outcome == "skipped" else 1)
        for other in ("quick", "night", "release"):
            self.assertFalse(gh_expr(rules[self.AGAIN], dict(full, inputs={other: True}, steps={"queue": {"outcome": "success"}})))

    def test_the_gate_runs_after_the_plan_and_before_every_mac_job(self):
        names = [name for name, _, _ in job_steps(self.ui, "plan")]
        # B2: after the plan, whose minute covers most of the wait for the quick checks; then the
        # Mac queue (A100: a run with red Linux checks never takes a turn) and the same check once
        # more, without waiting (second review of A100 step 2, M2: the queue may wait 90 min, long
        # enough for the core tests to end red).
        self.assertEqual(names[-3], self.STEP)
        self.assertTrue(names[-2].startswith("Mac queue"), names[-2])
        self.assertEqual(names[-1], self.AGAIN)
        self.assertLess(names.index("Plan the UI groups"), names.index(self.STEP))
        # Its failure fails the plan job, and no Mac job starts without a plan job that passed.
        runs = dict((name, run) for name, _, run in job_steps(self.ui, "plan"))
        self.assertIn("python3 .github/scripts/linux_gate.py --sha \"$HEAD_SHA\"", runs[self.STEP])
        self.assertEqual(runs[self.AGAIN], 'python3 .github/scripts/linux_gate.py --sha "$HEAD_SHA" --wait 0 ${BY_HAND:+--core-only}')
        again = job_blocks(self.ui)["plan"].split(f"- name: {self.AGAIN}\n", 1)[1].split("\n      - ", 1)[0]
        self.assertNotIn("continue-on-error", again)  # a red there fails the plan job
        self.assertIn("HEAD_SHA: ${{ github.event.pull_request.head.sha || github.sha }}", again)
        self.assertIn("BY_HAND: ${{ github.event_name == 'workflow_dispatch' && 'true' || '' }}", again)
        rounds = dict(zip(("again", "third", "fourth"), mac_keep.ROUNDS))
        later = {f"mac-{n}-{word}": f"needs.{job}.outputs.{key} == 'true'" for word, job in rounds.items() for n, key in ((1, "first"), (2, "second"))}
        for job in ("build", "core-macos", *mac_keep.MACS):
            with self.subTest(job=job):
                self.assertIn("plan", job_field(self.ui, job, "needs"))
                self.assertIn(later.get(job, "needs.plan.result == 'success'"), job_field(self.ui, job, "if"))
        self.assertIn("needs.plan.result == 'success'", job_field(self.ui, "mac-more", "if"))
        # The groups of ui need build-started (BAU-LISTE B3), which needs the plan passed like build; ui-late the build.
        self.assertIn("plan", job_field(self.ui, "build-started", "needs"))
        self.assertIn("needs.plan.result == 'success'", job_field(self.ui, "build-started", "if"))
        for job, needed in (("ui", "build-started"), ("ui-late", "build"), ("ui-replace", "build")):
            with self.subTest(job=job):
                self.assertIn(f"needs.{needed}.result == 'success'", job_field(self.ui, job, "if"))
        macs = [job for job in job_blocks(self.ui) if "xcode" in job_field(self.ui, job, "runs-on")]
        self.assertEqual(sorted(macs), sorted(self.MAC_JOBS))

    def test_the_gate_runs_on_every_pull_request_with_code_only(self):
        rules = dict((name, rule.replace("${{", "").replace("}}", "")) for name, rule, _ in job_steps(self.ui, "plan"))
        code = {"docs": {"outputs": {"docs_only": "false"}}}
        cases = {"draft": (pr_context(draft=True), code, True), "ready": (pr_context(), code, True),
                 "documentation only": (pr_context(), {"docs": {"outputs": {"docs_only": "true"}}}, False),
                 "night": (dispatch_context("refs/heads/main", event="schedule"), {}, False),
                 "TestFlight": (dispatch_context("refs/heads/main", "TestFlight", True, "workflow_call"), {}, False)}
        for kind, (ctx, steps, runs) in cases.items():
            with self.subTest(kind=kind):
                self.assertEqual(bool(gh_expr(rules[self.STEP], dict(ctx, steps=steps))), runs)
                # Again after the queue: only where the queue step ran (a draft's smoke test has none).
                for outcome in ("success", "failure", "skipped"):
                    queued = dict(steps, queue={"outcome": outcome})
                    self.assertEqual(bool(gh_expr(rules[self.AGAIN], dict(ctx, steps=queued))), runs and outcome != "skipped")

    def test_the_gate_reads_the_head_commit_with_checks_read(self):
        step = self.step_text()
        self.assertIn("HEAD_SHA: ${{ github.event.pull_request.head.sha || github.sha }}", step)
        self.assertIn("GH_TOKEN: ${{ github.token }}", step)
        self.assertIn("checks: read", job_blocks(self.ui)["plan"])
        # testflight.yml calls ui.yml: a called workflow gets no more than its caller grants.
        calls = [block for block in job_blocks(self.testflight).values() if "uses: ./.github/workflows/ui.yml" in block]
        self.assertEqual(len(calls), 2)
        for block in calls:
            self.assertIn("checks: read", block)

    def test_the_gate_knows_the_linux_jobs_of_ci_by_name(self):
        sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
        import linux_gate
        names = {job: job_field(self.ci, job, "name") for job in ("lint", "swiftlint", "core-linux")}
        self.assertEqual(sorted(linux_gate.LINUX), sorted(names.values()))
        self.assertEqual(sorted(linux_gate.QUICK), sorted([names["lint"], names["swiftlint"]]))
        # ui.yml's own core tests carry the same name: their newest run counts too (linux_gate.newest).
        self.assertEqual(name_of(job_field(self.ui, "core-linux", "name"), pr_context()), names["core-linux"])

    def test_the_verdict_says_why_the_plan_failed(self):
        run = dict((name, run) for name, _, run in job_steps(self.ui, "verdict"))["Plan ran"]
        self.assertIn("red Linux checks of this commit (A71)", run)
        # Z178 (PR #120, run 49021404304): the plan job's checkout timed out, and the verdict named red Linux checks
        # that had never run. The text names the failed step, whatever it was.
        self.assertIn("see the plan job's failed step", run)
        self.assertIn("or its machinery such as the checkout (Z178)", run)

    def test_ci_mac_job_waits_for_swiftlint(self):
        # A71: CI's own Mac job (drafts, main, by hand) starts only after SwiftLint passed too; a
        # TestFlight run has no SwiftLint job, and its Mac job (ios-release) does not ask for it.
        self.assertIn("swiftlint", job_field(self.ci, "ios", "needs"))
        ios = ReadyPullRequestTests.condition(self.ci, "ios")
        needs = {"changes": {"outputs": {"code": "true"}}, "lint": {"result": "success"},
                 "core-linux": {"result": "success"}}
        contexts = ReadyPullRequestTests().contexts()
        for kind in ("draft", "main", "hand"):
            with self.subTest(kind=kind):
                red = dict(needs, swiftlint={"result": "failure"})
                self.assertFalse(gh_expr(ios, dict(contexts[kind], needs=red)))
        skipped = dict(needs, swiftlint={"result": "skipped"})
        self.assertFalse(gh_expr(ios, dict(contexts["main"], needs=skipped)))
        self.assertEqual(job_field(self.ci, "ios-release", "needs"), "lint")

def gh_expr(expr, ctx):
    """Evaluates the small part of GitHub's expression language the concurrency groups and job
    conditions use: names with dots (missing = None), 'strings', numbers, format(), fromJSON(),
    ==, !=, !, &&, ||, parentheses. && and || return an operand and stop early, as in GitHub
    (the operand they skip is read but not evaluated: fromJSON('') there is no error)."""
    tokens = re.findall(r"'(?:[^']|'')*'|&&|\|\||==|!=|!|\(|\)|,|[A-Za-z_][\w.\-\[\]']*|\d+", expr)
    pos, skipped = [0], [0]

    def peek():
        return tokens[pos[0]] if pos[0] < len(tokens) else None

    def take():
        pos[0] += 1
        return tokens[pos[0] - 1]

    def primary():
        tok = take()
        if tok == "(":
            value = either()
            assert take() == ")"
            return value
        if tok == "!":
            return not primary()
        if tok.startswith("'"):
            return tok[1:-1].replace("''", "'")
        if tok in ("true", "false"):
            return tok == "true"
        if tok.isdigit():
            return int(tok)
        if tok == "format":
            assert take() == "("
            args = [either()]
            while peek() == ",":
                take()
                args.append(either())
            assert take() == ")"
            return None if skipped[0] else args[0].format(*args[1:])
        if tok == "fromJSON":
            assert take() == "("
            value = either()
            assert take() == ")"
            return None if skipped[0] else json.loads(value)
        value = ctx
        for part in tok.split("."):
            value = value.get(part) if isinstance(value, dict) else None
        return value

    def compare():
        left = primary()
        while peek() in ("==", "!="):
            op, right = take(), primary()
            left = (left == right) if op == "==" else (left != right)
        return left

    def later(parse, skip):
        skipped[0] += skip
        try:
            return parse()
        finally:
            skipped[0] -= skip

    def both():
        left = compare()
        while peek() == "&&":
            take()
            right = later(compare, not left)
            left = right if left else left
        return left

    def either():
        left = both()
        while peek() == "||":
            take()
            right = later(both, bool(left))
            left = left if left else right
        return left

    return either()


def concurrency_group(text):
    found = re.search(r"\nconcurrency:\n  group: >-\n((?:    .*\n)+)", text)
    return " ".join(strip_comment(line) for line in found.group(1).split("\n")).replace("${{", "").replace("}}", "")


def pr_context(user="someone", fork=False, draft=False):
    return {"github": {"event_name": "pull_request", "workflow": "UI flow", "run_id": 7,
                       "ref": "refs/pull/8/merge",
                       "event": {"pull_request": {"user": {"login": user}, "head": {"repo": {"fork": fork}},
                                                  "draft": draft, "number": 8}}},
            "inputs": {}}


def dispatch_context(ref, workflow="UI flow", release=False, event="workflow_dispatch"):
    return {"github": {"event_name": event, "workflow": workflow, "run_id": 7, "ref": ref, "event": {}},
            "inputs": {"release": release} if release else {}}


class MacQueueTests(unittest.TestCase):
    """19.11.2026: the stress pass dispatched on main after PR #9 waited in "mac-queue"; Dependabot
    rebased PR #8 and its UI run joined the queue and replaced the waiting pass (GitHub keeps one
    waiting run per group). Runs on main have a queue of their own now, and a Dependabot pull
    request uses no Mac until someone starts its UI run by hand before the merge."""

    def setUp(self):
        self.ui = read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))
        self.stress = read(os.path.join(ROOT, ".github", "workflows", "ui-stress.yml"))
        self.ci = read(os.path.join(ROOT, ".github", "workflows", "ci.yml"))

    def test_main_has_its_own_queue(self):
        for name, text in (("ui", self.ui), ("ui-stress", self.stress)):
            group = concurrency_group(text)
            with self.subTest(workflow=name):
                self.assertEqual(gh_expr(group, dispatch_context("refs/heads/main")),
                                 "stress-main" if name == "ui-stress" else "mac-queue-main")
                # 26.11.2026: a group per branch and kind; no run of another strand or kind can
                # replace a waiting one (GitHub keeps one waiting run per group).
                self.assertEqual(gh_expr(group, dispatch_context("refs/heads/feature")),
                                 "stress-branch-refs/heads/feature" if name == "ui-stress" else "ui-branch-refs/heads/feature")

    def test_no_pull_request_joins_the_queue_of_main(self):
        group = concurrency_group(self.ui)
        # Each pull request its own group (26.11.2026): another strand's run never replaces it.
        self.assertEqual(gh_expr(group, pr_context()), "ui-pr-8")
        # A draft's smoke test never waits in (and never replaces a run of) the Mac queue.
        self.assertEqual(gh_expr(group, pr_context(draft=True)), "ui-smoke-8")
        self.assertEqual(gh_expr(group, pr_context(draft=True, fork=True)), "ui-fork")
        self.assertEqual(gh_expr(group, pr_context(fork=True)), "ui-fork")
        self.assertEqual(gh_expr(group, pr_context(user="dependabot[bot]")), "ui-dependabot")

    def test_testflight_and_the_weekly_pass_keep_their_own_groups(self):
        self.assertEqual(gh_expr(concurrency_group(self.ui), dispatch_context("refs/heads/main", "TestFlight", True, "workflow_call")),
                         "testflight-ui-7")
        group = concurrency_group(self.stress)
        self.assertEqual(gh_expr(group, dispatch_context("refs/heads/main", "TestFlight", True, "workflow_call")),
                         "testflight-stress-7")
        self.assertEqual(gh_expr(group, dispatch_context("refs/heads/main", "UI stress", event="schedule")), "stress-night")

    def test_a_dependabot_pull_request_starts_no_mac(self):
        bot, person = pr_context(user="dependabot[bot]"), pr_context()
        plan_if = job_field(self.ui, "plan", "if")
        self.assertTrue(plan_if, "the UI plan needs a condition for Dependabot")
        self.assertFalse(gh_expr(plan_if.replace("${{", "").replace("}}", ""), bot))
        self.assertTrue(gh_expr(plan_if.replace("${{", "").replace("}}", ""), person))
        self.assertTrue(gh_expr(plan_if.replace("${{", "").replace("}}", ""), dispatch_context("refs/heads/dependabot/x")))
        for job in ("core-linux-part", "core-linux", "build", "ui", "verdict"):
            with self.subTest(job=job):
                self.assertIn("plan", job_field(self.ui, job, "needs"))
        self.assertIn("github.event.pull_request.user.login != 'dependabot[bot]'", job_field(self.ci, "ios", "if"))

    def test_the_evaluator(self):
        self.assertEqual(gh_expr("a.b == 'x' && 'yes' || 'no'", {"a": {"b": "x"}}), "yes")
        self.assertEqual(gh_expr("a.b == 'x' && 'yes' || 'no'", {"a": {"b": "y"}}), "no")
        self.assertEqual(gh_expr("!a && format('q-{0}', n)", {"n": 3}), "q-3")


class LightCheckoutTests(unittest.TestCase):
    """The repository's history holds 6.7 GB of old test photos and pictures: a job that needs every commit takes them
    without the large files (BEFUNDE Z364, 22.12.2026: the plan's checkout 78 → 7 seconds, same plan and verdict)."""

    def test_every_checkout_with_the_whole_history_leaves_the_large_files_out(self):
        heavy, light = [], 0
        for path in WORKFLOWS:
            text = "\n".join(strip_comment(line) for line in read(path).splitlines())
            for step in re.split(r"\n(?= +- )", text):
                if "uses: actions/checkout@" not in step or "fetch-depth: 0" not in step:
                    continue
                # A sparse checkout takes no file contents at all (actions/checkout: --filter=blob:none).
                if re.search(r"\n +(filter: blob:limit=1m|sparse-checkout: )", step):
                    light += 1
                else:
                    heavy.append(f"{os.path.basename(path)}: {step.strip().splitlines()[0]}")
        self.assertEqual(heavy, [])
        self.assertGreaterEqual(light, 8)


class PinnedActionTests(unittest.TestCase):
    """Every action runs at a fixed commit, not a tag its owner can move (ChatGPT's pipeline
    review 27.11. found four floating tags in pages.yml)."""

    def test_every_action_is_pinned_to_a_commit(self):
        floating = []
        for path in WORKFLOWS:
            for number, line in enumerate(read(path).splitlines(), 1):
                found = re.search(r"\buses:\s*([^\s#]+)", strip_comment(line))
                if not found or found.group(1).startswith("./"):
                    continue
                if not re.search(r"@[0-9a-f]{40}$", found.group(1)):
                    floating.append(f"{os.path.basename(path)}:{number} {found.group(1)}")
        self.assertEqual(floating, [])



class FullRunQueueWiringTests(unittest.TestCase):
    """A100 step 2 (Fuchs 2.12.2026): full UI runs take the Macs one after another, each with all five
    (E30-32: the cap of three is gone; mac_queue.py, step "Mac queue" of the plan job). A slip here would
    let runs pass each other again, or hold a run that has no Mac job; mac_queue.py itself lets every
    unreadable case through."""

    def setUp(self):
        sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
        import mac_queue
        self.mac_queue = mac_queue
        self.ui = read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))
        self.testflight = read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))

    def step(self, prefix):
        """The text of the plan job's step whose name starts with `prefix` (comments left out)."""
        chunks = re.split(r"\n      - ", "\n" + job_blocks(self.ui)["plan"])[1:]
        return next(chunk for chunk in chunks if chunk.startswith(f"name: {prefix}"))

    def field(self, chunk, name):
        found = re.search(rf"^(?:        )?{name}: (?:>-\n)?(.*?)(?=\n        [a-zA-Z_-]+:|\Z)", chunk, re.S | re.M)
        return " ".join(found.group(1).split()) if found else ""

    def expr(self, text):
        return text.replace("${{", "").replace("}}", "").strip()

    def env(self, name, ctx):
        """A variable of the workflow's env, evaluated as GitHub would for `ctx`."""
        found = re.search(rf"\n  {name}: (.*)\n", self.ui)
        return gh_expr(self.expr(found.group(1)), ctx)

    def contexts(self):
        hand = dispatch_context("refs/heads/claude/x")
        testflight = dispatch_context("refs/heads/main", "TestFlight", True, "workflow_call")
        fast = dict(testflight, inputs={"release": True, "smoke": True})
        night = dict(dispatch_context("refs/heads/main"), inputs={"night": True})
        quick = dict(hand, inputs={"quick": True})
        code, docs = {"docs": {"outputs": {"docs_only": "false"}}}, {"docs": {"outputs": {"docs_only": "true"}}}

        def plan(count, core):
            return {"plan": {"outputs": {"count": count, "core": core}}}
        # kind: (context, steps) -> (the step runs, --release)
        return {
            "ready pull request": (pr_context(), dict(code, **plan("4", "run")), (True, False)),
            "ready, core-macos reused": (pr_context(), dict(code, **plan("4", "reuse")), (True, False)),
            "ready, only core-macos": (pr_context(), dict(code, **plan("0", "run")), (True, False)),
            "ready, no Mac job": (pr_context(), dict(code, **plan("0", "reuse")), (False, False)),
            "draft's smoke test": (pr_context(draft=True), dict(code, **plan("1", "")), (False, False)),
            "documentation only": (pr_context(), docs, (False, False)),
            "fork (its own concurrency group, still a full run)": (pr_context(fork=True), dict(code, **plan("4", "run")),
                                                                    (True, False)),
            "by hand": (hand, plan("5", "run"), (True, False)),
            "by hand, quick": (quick, plan("4", ""), (True, False)),
            "nightly (by the conductor)": (night, plan("1", ""), (False, False)),
            "nightly (schedule)": (dispatch_context("refs/heads/main", event="schedule"), plan("1", ""), (False, False)),
            "TestFlight's UI flow": (testflight, plan("3", ""), (True, True)),
            "TestFlight's fast gate": (fast, plan("1", ""), (False, False)),
        }

    def test_the_queue_is_in_the_plan_job_and_never_fails_it(self):
        names = [name for name, _, _ in job_steps(self.ui, "plan")]
        self.assertTrue(names[-2].startswith(self.mac_queue.QUEUE_STEP + " ("), names[-2])
        self.assertEqual(names[-3], "Linux checks of this commit")  # a red Linux check never takes a turn
        # After the wait the Linux checks once more (LinuxGateWiringTests; second review, M2).
        self.assertEqual(names[-1], "Linux checks of this commit again (after the Mac queue)")
        # A runner lost or a cancel while it waits tests nothing: machinery for a re-run of
        # TestFlight's upload (earlier_attempts.py; second review, M1).
        import earlier_attempts
        self.assertIn(names[-2], earlier_attempts.MACHINERY_STEPS)
        step = self.step(self.mac_queue.QUEUE_STEP)
        self.assertEqual(self.field(step, "id"), "queue")
        self.assertEqual(self.field(step, "continue-on-error"), "true")
        self.assertEqual(self.field(step, "run"),
                         "python3 .github/scripts/mac_queue.py ${MAC_QUEUE_RELEASE:+--release}")
        self.assertIn("GH_TOKEN: ${{ github.token }}", step)
        # Every Mac job needs the plan job, so none starts before the step has let the run go.
        for job in ("build", "core-macos"):
            with self.subTest(job=job):
                self.assertIn("plan", job_field(self.ui, job, "needs"))
        for job in ("ui", "ui-late"):
            with self.subTest(job=job):
                self.assertIn("build", job_field(self.ui, job, "needs"))

    def test_which_runs_take_their_turn(self):
        rule = self.expr(self.field(self.step(self.mac_queue.QUEUE_STEP), "if"))
        step = self.step(self.mac_queue.QUEUE_STEP)
        release_env = self.expr(re.search(r"MAC_QUEUE_RELEASE: (.*)", step).group(1))
        self.assertNotIn("MAC_QUEUE_CORE", step)  # E30-32: no cap, so core-macos changes nothing
        for kind, (ctx, steps, (runs, release)) in self.contexts().items():
            with self.subTest(kind=kind):
                env = {"UI_LATE": self.env("UI_LATE", ctx)}
                context = dict(ctx, steps=steps, env=env)
                self.assertEqual(bool(gh_expr(rule, context)), runs)
                if runs:
                    self.assertEqual(bool(gh_expr(release_env, context)), release)

    def test_the_groups_at_once_and_the_build_name(self):
        # E30-32 (Fuchs 2.12.2026): no cap any more, so the plan has no outputs for it and the build's name is fixed.
        self.assertNotIn("steps.queue.outputs", self.ui)
        self.assertNotIn("needs.plan.outputs.macs", self.ui)
        self.assertNotIn("max_parallel", self.ui)
        parallel = self.expr(re.search(r"\n      max-parallel: (.*)\n", job_blocks(self.ui)["ui"]).group(1))
        self.assertEqual(job_field(self.ui, "build", "name"), "UI build")
        hand, testflight = dispatch_context("refs/heads/claude/x"), dispatch_context("refs/heads/main", "TestFlight", True,
                                                                                     "workflow_call")
        for late, at_once in (("0", 4), ("", 4), ("1", 3)):
            with self.subTest(late=late):
                needs = {"plan": {"outputs": {"late_count": late}}}
                self.assertEqual(gh_expr(parallel, dict(hand, needs=needs)), at_once)
                # With the late group, one at a time, never more than the queue expects.
                self.assertEqual(at_once + (late == "1"), self.mac_queue.GROUPS_AT_ONCE)
                self.assertEqual(gh_expr(parallel, dict(testflight, needs=needs)), self.mac_queue.RELEASE_GROUPS_AT_ONCE)
        # Other runs read the groups at once from the build's name (mac_queue.BUILD): plain now, and with the cap
        # in it for a run from before E30-32 that still runs.
        self.assertIsNone(self.mac_queue.BUILD.match("UI build").group(2))
        self.assertEqual(self.mac_queue.BUILD.match("UI build (at most 3 Macs, 2 groups at once)").group(2), "2")

    def test_time_limits_and_permissions(self):
        # Every step of the plan job has a limit of its own (second review of A100 step 2, K8: before A100 the
        # job's 10 min ended a hang in the checkout; now the job has the queue's time).
        chunks = re.split(r"\n      - ", "\n" + job_blocks(self.ui)["plan"])[1:]
        limit = {}
        for chunk in chunks:
            name = re.match(r"(?:name|uses): (.*)", chunk).group(1)
            limit[name] = int(self.field(chunk, "timeout-minutes") or 0)
        self.assertNotIn(0, limit.values(), limit)
        self.assertEqual(len(limit), 7)
        self.assertEqual(limit["Plan the UI groups"], 10)  # the job's limit before A100, each
        self.assertEqual(limit["Linux checks of this commit"], 10)
        queue = next(name for name in limit if name.startswith(self.mac_queue.QUEUE_STEP))
        # The queue step ends by itself first: its wait, a last look and the start of the script.
        self.assertGreaterEqual(limit[queue] * 60,
                                self.mac_queue.LIMIT + self.mac_queue.GRACE + 2 * self.mac_queue.READ_TIMEOUT)
        # The job never ends before its steps' limits (and 5 min for the runner).
        self.assertGreaterEqual(int(job_field(self.ui, "plan", "timeout-minutes")), sum(limit.values()) + 5)
        plan = job_blocks(self.ui)["plan"]
        for permission in ("actions: read", "pull-requests: read"):
            with self.subTest(permission=permission):
                self.assertIn(permission, plan)
                calls = [block for block in job_blocks(self.testflight).values() if "uses: ./.github/workflows/ui.yml" in block]
                self.assertEqual(len(calls), 2)
                for block in calls:
                    self.assertIn(permission, block)

    def test_the_evaluator_stops_early_as_github_does(self):
        self.assertEqual(gh_expr("a && fromJSON(a) || 4", {"a": ""}), 4)
        self.assertEqual(gh_expr("a && fromJSON(a) || 4", {"a": "2"}), 2)
        self.assertEqual(gh_expr("b || fromJSON(a)", {"a": "", "b": 3}), 3)
        with self.assertRaises(ValueError):
            gh_expr("fromJSON(a)", {"a": ""})


class CalledWorkflowPermissionTests(unittest.TestCase):
    """A called workflow (`uses: ./.github/workflows/x.yml`) may never ask for more permissions
    than its caller grants, also for a job that is skipped there: else GitHub refuses the whole run
    before a job starts. Checked along every chain (testflight.yml > ci.yml > changes.yml; A75
    added pull-requests: read, Zweitprüfung A75, k3)."""

    LEVEL = {"none": 0, "read": 1, "write": 2}

    def setUp(self):
        if yaml is None:
            self.skipTest("PyYAML is missing (it is on the hosted runners)")
        folder = os.path.join(ROOT, ".github", "workflows")
        self.flows = {os.path.basename(p): yaml.safe_load(read(p)) for p in glob.glob(os.path.join(folder, "*.yml"))}

    def granted(self, flow, job):
        perms = job.get("permissions", flow.get("permissions"))
        if perms is None or perms == "write-all":
            return None  # the repository's default token: everything this repository allows
        if perms == "read-all":
            return {"*": 1}
        return {name: self.LEVEL[str(level)] for name, level in (perms or {}).items()}

    def asked(self, name, seen=()):
        """What the jobs of a called workflow ask for, nested calls included."""
        flow, asked = self.flows[name], {}
        for job in (flow.get("jobs") or {}).values():
            uses = str(job.get("uses", ""))
            wanted = self.granted(flow, job) or {}
            if uses.startswith("./.github/workflows/") and uses not in seen:
                for perm, level in self.asked(os.path.basename(uses), seen + (uses,)).items():
                    wanted[perm] = max(wanted.get(perm, 0), level)
            for perm, level in wanted.items():
                asked[perm] = max(asked.get(perm, 0), level)
        return asked

    def test_every_caller_grants_what_its_called_workflow_asks_for(self):
        chains = 0
        for name, flow in self.flows.items():
            for job_id, job in (flow.get("jobs") or {}).items():
                uses = str(job.get("uses", ""))
                if not uses.startswith("./.github/workflows/"):
                    continue
                grants = self.granted(flow, job)
                if grants is None:
                    continue
                chains += 1
                for perm, level in self.asked(os.path.basename(uses)).items():
                    with self.subTest(caller=f"{name} {job_id}", called=uses, permission=perm):
                        self.assertGreaterEqual(max(grants.get(perm, 0), grants.get("*", 0)), level)
        self.assertGreaterEqual(chains, 5)

    def test_the_changes_job_may_read_pull_requests(self):
        self.assertEqual(self.asked("changes.yml").get("pull-requests"), 1)



class NoIndexTests(unittest.TestCase):
    """Xcode writes an index for its editor beside every Debug build. No job reads it but the look for unused code (Periphery), so
    every other Debug build leaves it out (A188): ui.yml, nightly.yml and ui-stress.yml still wrote it until 29.12.2026. It changes
    only the time of a build, never what is compiled; a Release build writes none."""

    def test_only_the_look_for_unused_code_writes_an_index(self):
        found = {}
        for path in sorted(glob.glob(os.path.join(ROOT, ".github", "workflows", "*.yml"))):
            for job, body in (yaml.safe_load(read(path)).get("jobs") or {}).items():
                for step in body.get("steps") or []:
                    # Each call up to the log it writes to, comments left out.
                    run = re.sub(r"(?m)^\s*#.*$", "", step.get("run") or "").replace("\\\n", " ")
                    for call in re.findall(r"xcodebuild\s+(?:build|build-for-testing|test) [^\n>]*", run):
                        if "SETTINGS" in call:  # mac-proof.yml names them in a list above the call
                            call += " ".join(re.findall(r"\bSETTINGS=\(([^)]*)\)", run))
                        if "Release" not in call:
                            found.setdefault(os.path.basename(path), []).append((job, re.findall(r"COMPILER_INDEX_STORE_ENABLE=(\w+)", call)))
        self.assertEqual({value[0] if len(value) == 1 else tuple(value) for _, value in found.pop("code-checks.yml")}, {"YES"})
        for name in ("ci.yml", "mac-proof.yml", "nightly.yml", "sanitize.yml", "ui-stress.yml", "ui.yml"):
            self.assertIn(name, found)
        for name, calls in found.items():
            for job, value in calls:
                with self.subTest(workflow=name, job=job):
                    self.assertEqual(value, ["NO"])


class ReleaseBuildBeforeTheMergeTests(unittest.TestCase):
    """Z185 (13.12.2026): main ebec0db did not build in Release (TestFlight run 49062033169, CityDayFilmView.swift line 30:
    "error: type 'FilmPlayer' has no member 'proofSpeed'", a name only the Debug build has), because every run before the
    merge built Debug only. core-macos builds the app and its UI tests as TestFlight's Release smoke test does, as its
    last step, and its green counts only with that step (ui_evidence.CORE_TEST_STEPS). Second review Z185: M1 (the
    simulator build, which failed that day, compiles the simulator-only code too), M2 (alone), M3 (every word)."""

    STEP = "Build for testing (Release, as in TestFlight)"
    # Words of core-macos's call that TestFlight's lacks: they change where the build goes or only its speed (no index
    # for an editor), never what is compiled. Anything else must be the same, word for word.
    OWN_WORDS = ("COMPILER_INDEX_STORE_ENABLE=NO",)

    def setUp(self):
        self.ui = read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))
        self.steps = job_steps(self.ui, "core-macos")
        self.names = [name for name, _, _ in self.steps]
        self.run = self.steps[self.names.index(self.STEP)][2] if self.STEP in self.names else ""

    @classmethod
    def words(cls, run, log):
        """The words of the xcodebuild call in `run` up to its redirect into `log`, as the shell reads them (quotes,
        line continuations), without -derivedDataPath and its folder and without OWN_WORDS."""
        call = "xcodebuild " + run.split("xcodebuild ", 1)[1].split(f"> {log}", 1)[0]
        words = shlex.split(call.replace("\\\n", " "))
        kept, skip = [], False
        for word in words:
            if skip:
                skip = False
            elif word == "-derivedDataPath":
                skip = True
            elif word not in cls.OWN_WORDS:
                kept.append(word)
        return kept

    def test_core_macos_builds_as_testflights_release_smoke_test_does(self):
        self.assertIn(self.STEP, self.names)
        tf = read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))
        smoke = dict((name, run) for name, _, run in job_steps(tf, "release-smoke"))["Build for testing (Release)"]
        ours, theirs = self.words(self.run, "../release-build-log.txt"), self.words(smoke, "../build-log.txt")
        self.assertEqual(ours[:2], ["xcodebuild", "build-for-testing"])
        self.assertEqual(ours, theirs)
        for setting in ("-configuration Release", "-destination generic/platform=iOS Simulator", "-scheme AlbumistUI"):
            with self.subTest(setting=setting):
                flag, value = setting.split(" ", 1)
                self.assertEqual(ours[ours.index(flag) + 1], value)
        self.assertIn("-derivedDataPath ../build/release-dd", self.run)  # its own, not the Debug build's

    def test_the_step_fails_with_the_build_and_cleans_up(self):
        _, condition, run = self.steps[self.names.index(self.STEP)]
        self.assertEqual(condition, "${{ !cancelled() && steps.appbuild.outcome == 'success' }}")
        self.assertIn("status=$?", run)
        self.assertIn('grep -aE "error:|\\*\\* " ../release-build-log.txt', run)
        self.assertIn("Release-iphonesimulator/Albumist.app", run)  # the Release app is in its products
        self.assertIn("rm -rf ../build/release-dd", run)
        self.assertTrue(run.rstrip().endswith("exit $status"))
        self.assertIn('echo "RELEASE_BUILD $(( $(date +%s) - started )) s, status $status"', run)  # its minutes, measured
        core = job_blocks(self.ui)["core-macos"]
        self.assertRegex(core, r"- name: Build for testing \(Release, as in TestFlight\)\n(?:(?:        .*)?\n)*?        id: releasebuild\n")

    def test_it_runs_last_and_alone(self):
        # After every step that measures time (app tests, screen images), and with the simulator shut down:
        # beside a booting simulator the same build took 27 instead of 7.5 min (testflight.yml).
        for earlier in ("Build app and its tests", "Fresh simulator (erased and booted)", "Build and test app",
                        "Screen images in German"):
            with self.subTest(step=earlier):
                self.assertLess(self.names.index(earlier), self.names.index(self.STEP))
        sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
        import ui_evidence
        later = self.names[self.names.index(self.STEP) + 1:]
        self.assertEqual([n for n in later if n in ui_evidence.CORE_TEST_STEPS], [])
        self.assertNotIn("&", self.run.replace("2>&1", "").replace("&&", ""))
        shutdown = self.run.index('xcrun simctl shutdown "${{ steps.sim.outputs.udid }}"')
        self.assertLess(shutdown, self.run.index("xcodebuild "))

    def test_the_evidence_needs_it_and_a_red_is_no_machinery(self):
        sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
        import earlier_attempts
        import ui_evidence
        self.assertEqual(ui_evidence.RELEASE_BUILD_STEP, self.STEP)
        self.assertIn(self.STEP, ui_evidence.CORE_TEST_STEPS)
        self.assertFalse(earlier_attempts.is_machinery(self.STEP))

    def test_its_log_is_kept_and_explained(self):
        core = job_blocks(self.ui)["core-macos"]
        self.assertRegex(core, r"logs: build-log\.txt screen-images-de\.txt release-build-log\.txt\n")
        upload = core.split("name: core-app-macos-log", 1)[1]
        self.assertIn("            release-build-log.txt\n", upload)


class CoreTimeLimitTests(unittest.TestCase):
    """ui_evidence.classify_core reads a core-macos job that ran into its time limit as a hang
    (red); the number must be the job's own (Zweitprüfung A75, S1)."""

    def test_the_core_jobs_time_limit_is_the_one_the_scripts_know(self):
        sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
        import ui_evidence
        ui = read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))
        self.assertEqual(str(job_field(ui, "core-macos", "timeout-minutes")), str(ui_evidence.CORE_TIMEOUT_MINUTES))
        # The job says it as its first step, whatever happens to it later (core_time_limit).
        steps = [name for name, _, _ in job_steps(ui, "core-macos")]
        said = [ui_evidence.CORE_LIMIT_STEP.fullmatch(name or "") for name in steps]
        self.assertEqual([found and int(found[1]) for found in said if found], [ui_evidence.CORE_TIMEOUT_MINUTES])
        self.assertTrue(said[0])


class IosJobTimeLimitTests(unittest.TestCase):
    """Z261 (16.12.2026): Build 76 ran into the iOS job's old 50 minutes in its last step after 49 minutes of
    green work. The job then got 75 (longest green job since 1.12.2026 + 50 %), and every long step a limit
    of its own (at least its longest + 50 %), so a hang stops in its step and not only at the job's limit. Z590 (28.12.2026):
    145, the core tests, the app's tests and the German pictures with them; E30-215 (29.12.2026): 150, a runtime the image lacks. A new limit changes this table and its entry
    "Zeitgrenze gelockert" in docs/IMPROVEMENTS.md (time_limit_rule.py)."""

    LIMITS = {
        "Build app and its tests": 10,
        "Build UI tests": 5,
        "Build the core and its tests (macOS)": 15,
        "Core tests (macOS)": 38,
        "Fresh simulator (erased and booted)": 30,
        "Build and test app": 50,
        "Screen images in German": 35,
        "Export strings for translation": 15,
    }

    def setUp(self):
        self.ci = read(os.path.join(ROOT, ".github", "workflows", "ci.yml"))
        self.ios = job_blocks(self.ci)["ios"]

    def test_the_job_has_its_limit(self):
        self.assertRegex(self.ios, r"\n    timeout-minutes: 150\n")
        # Its twin in a TestFlight run runs the same steps.
        self.assertRegex(job_blocks(self.ci)["ios-release"], r"\n    timeout-minutes: 150\n")

    def test_the_core_tests_on_the_mac_run_eight_at_once_as_at_night(self):
        # Z589: with all 1,278 at once an analysis of seconds took 350 s, close to the tests' own limits of 5 and 10 min.
        width = '\n          SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH: "8"\n'
        nightly = read(os.path.join(ROOT, ".github", "workflows", "nightly.yml"))
        for text, name in ((self.ci, "Core tests (macOS)"), (nightly, "Core tests")):
            with self.subTest(step=name):
                steps = text.split(f"\n      - name: {name}\n")[1:]
                self.assertTrue(any(width in s.split("\n      - name:", 1)[0] for s in steps))

    def test_every_long_step_has_its_own_limit(self):
        for name, limit in self.LIMITS.items():
            with self.subTest(step=name):
                self.assertIn(f"\n      - name: {name}\n", self.ios)
                step = self.ios.split(f"\n      - name: {name}\n", 1)[1].split("\n      - name:", 1)[0]
                self.assertRegex(step, rf"\n        timeout-minutes: {limit}\n")


class ConductorTests(unittest.TestCase):
    """A72 step 2 (1.12.2026): conductor.yml is the clock that starts the night runs on time
    (conductor.py; Z29: schedules 4.4 to 12.8 hours late, Z43: on 1.12. some never started). A
    chain of Linux runs, one at a time; no secret, no Mac. The night workflows have no schedule."""

    def setUp(self):
        self.text = read(os.path.join(ROOT, ".github", "workflows", "conductor.yml"))
        self.code = "\n".join(strip_comment(line) for line in self.text.splitlines())
        sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
        import conductor
        self.conductor = conductor

    def test_its_triggers(self):
        trigger = self.code.split("\non:\n", 1)[1].split("\npermissions:", 1)[0]
        self.assertEqual(re.findall(r"^  ([a-z_]+):", trigger, re.M), ["push", "schedule", "workflow_dispatch"])
        self.assertIn("  push:\n    branches: [main]\n", trigger)
        crons = re.findall(r"cron: '([^']+)'", trigger)
        self.assertEqual(len(crons), 1)
        minute, *rest = crons[0].split()
        self.assertEqual(rest, ["*", "*", "*", "*"])
        self.assertTrue(minute.isdigit() and 5 <= int(minute) <= 55, crons[0])
        self.assertEqual(workflow_inputs(self.text), ["since"])

    def test_one_run_at_a_time_and_only_on_main(self):
        block = self.code.split("\nconcurrency:\n", 1)[1].split("\njobs:", 1)[0]
        self.assertIn("  cancel-in-progress: false", block)
        group = re.search(r"group: \$\{\{ (.*) \}\}", block).group(1)
        self.assertEqual(gh_expr(group, dispatch_context("refs/heads/main", "Conductor")), "conductor")
        # R2 K4: a run by hand on another branch never replaces main's waiting successor.
        self.assertEqual(gh_expr(group, dispatch_context("refs/heads/x", "Conductor")), "conductor-refs/heads/x")
        self.assertEqual(sorted(job_blocks(self.text)), ["clock"])
        self.assertEqual(job_field(self.text, "clock", "if").strip(), "github.ref == 'refs/heads/main'")
        self.assertIn("ubuntu", job_field(self.text, "clock", "runs-on"))

    def test_no_secret_and_only_what_it_needs(self):
        self.assertIn("\npermissions: {}\n", self.code)
        job = job_blocks(self.text)["clock"]
        # checks and pull-requests: only read, for the night runs that got no Mac (requeue_no_runner.sweep, E30-113).
        self.assertIn("    permissions:\n      contents: read\n      actions: write\n      checks: read\n"
                      "      pull-requests: read\n    steps:", job)
        self.assertNotRegex(self.code, r"secrets[.\[]|secrets:\s*inherit")
        self.assertIn("persist-credentials: false", job)

    def test_time_limits_fit_the_hop(self):
        job = int(job_field(self.text, "clock", "timeout-minutes"))
        step = int(re.search(r"id: clock\n        timeout-minutes: (\d+)\n", self.code).group(1))
        hop = self.conductor.HOP_MINUTES
        self.assertTrue(hop + 10 <= step < job <= 360, (hop, step, job))

    def test_the_hand_over(self):
        steps = {name: (rule, body) for name, rule, body in job_steps(self.text, "clock")}
        self.assertEqual(list(steps), ["Ask for the next run now", "", "Start each night run at its time", "Hand over to the next run"])
        # Second review R1 (1): the successor is asked for at the start (no checkout needed), so a
        # run that dies on the way still has one waiting.
        first = steps["Ask for the next run now"][1]
        self.assertIn('timeout 60 gh workflow run conductor.yml --repo "$GITHUB_REPOSITORY" --ref main -f since="$planned"', first)
        self.assertIn(f"+{self.conductor.HOP_MINUTES} minutes", first)
        self.assertIn('date +%s > "$RUNNER_TEMP/conductor-started"', first)
        rule, body = steps["Hand over to the next run"]
        # Also after a red or timed-out clock step, never after a cancel (that is how to stop it).
        self.assertEqual(rule.replace("${{", "").replace("}}", "").strip(), "!cancelled()")
        self.assertIn('gh workflow run conductor.yml --repo "$GITHUB_REPOSITORY" --ref main -f since="$SINCE"', body)
        # R1 (2): never within 15 minutes of the job's start (no runs back to back).
        self.assertIn("wait=$((started + 900 - $(date +%s)))", body)
        self.assertIn("SINCE: ${{ steps.clock.outputs.since }}", self.text)
        clock = steps["Start each night run at its time"][1]
        self.assertIn('python3 .github/scripts/conductor.py run --since "$SINCE"', clock)

    def test_every_slot_can_be_started_and_has_no_schedule_of_its_own(self):
        for slot in self.conductor.TIMETABLE:
            with self.subTest(workflow=slot.workflow, days=slot.days):
                text = read(os.path.join(ROOT, ".github", "workflows", slot.workflow))
                code = "\n".join(strip_comment(line) for line in text.splitlines())
                trigger = code.split("\non:\n", 1)[1].split("\npermissions:", 1)[0].split("\nenv:", 1)[0]
                self.assertIn("  workflow_dispatch:", trigger)
                self.assertNotIn("cron:", trigger)
                self.assertNotIn("  schedule:", trigger)
                dispatch = (yaml.safe_load(text).get("on", yaml.safe_load(text).get(True))["workflow_dispatch"] or {}).get("inputs", {}) \
                    if yaml is not None else None
                for name, value in slot.inputs:
                    if dispatch is not None:
                        self.assertIn(name, dispatch)
                        if dispatch[name].get("type") == "boolean":
                            self.assertIn(value, ("true", "false"))
                    else:
                        self.assertIn(name, workflow_inputs(text, plain=True))

    def test_no_mac_workflow_waits_for_a_schedule(self):
        # Only Linux work may still wait for GitHub's late schedules (asc-feedback.yml), and the
        # clock itself (its schedule only restarts a broken chain).
        scheduled = []
        for path in WORKFLOWS:
            code = "\n".join(strip_comment(line) for line in read(path).splitlines())
            if re.search(r"^  schedule:", code.split("\njobs:", 1)[0], re.M):
                scheduled.append(os.path.basename(path))
                if os.path.basename(path) != "conductor.yml":
                    self.assertNotRegex(code, r"runs-on: .*(macos|xcode)", path)
        self.assertEqual(sorted(scheduled), ["asc-feedback.yml", "conductor.yml"])


class Build53GateTests(unittest.TestCase):
    """Build 53 (TestFlight daily build, small gate, run 46803029597, 2.12.2026): flow-full was red only by a text that
    .github/ui-report-only.json listed (Z38), and testflight.yml skipped its UI gate and so the upload, as the UI flow
    had a red job. The job conditions evaluated with that run's real job results (fixtures/b53, GitHub's answers): the
    gate runs now and decides (test_ui_evidence.py, Build53Tests: green with the entry, red without it); the upload
    needs the gate. A cancelled UI flow still stops both."""

    def setUp(self):
        with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "b53", "testflight-46803029597.json"),
                  encoding="utf-8") as f:
            self.jobs = json.load(f)["jobs"]
        self.text = read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))

    def result(self, name):
        """A job's result as `needs` gives it: a called workflow's (its jobs are "<name> / ...") is failure when one of
        its jobs failed, cancelled when one was cancelled, else success; skipped when none ran. Not shown by a real
        run (second review round 1, K2): which of the two GitHub gives for a called workflow with a job that got no
        runner. Both are safe: cancelled skips the gate and the upload; failure lets the gate judge strictly
        (--ui-red: that group has no green of this run, test_ui_evidence.py, UiRedGateTests, "no runner")."""
        jobs = [j for j in self.jobs if j["name"] == name or j["name"].startswith(name + " / ")]
        conclusions = {j["conclusion"] for j in jobs}
        for result in ("failure", "cancelled"):
            if result in conclusions:
                return result
        return "success" if conclusions - {"skipped"} else "skipped"

    def needs(self, **override):
        names = {"tests": "Tests", "ui": "UI flow", "ui-fast": "UI smoke test (fast gate)", "stress": "Stress pass",
                 "tsan": "Thread Sanitizer", "release-smoke": "Release build smoke test (UI)"}
        needs = {job: {"result": self.result(name)} for job, name in names.items()}
        needs["check"] = {"outputs": {"ready": "true", "gate": "small"}}
        needs["ui-gate"], needs["release-linux"] = {"result": "success"}, {"result": "skipped"}
        for job, result in override.items():
            needs[job.replace("_", "-")] = {"result": result}
        return needs

    def runs(self, job, needs):
        rule = job_field(self.text, job, "if")
        return bool(gh_expr(rule[4:-3].replace("!cancelled()", "true"), {"needs": needs}))

    def test_the_real_results_of_build_53(self):
        self.assertEqual({job: n["result"] for job, n in self.needs().items() if job not in ("check", "ui-gate", "release-linux")},
                         {"tests": "success", "ui": "failure", "ui-fast": "skipped", "stress": "success",
                          "tsan": "success", "release-smoke": "success"})
        # The gate runs (it was skipped) and judges flow-full's red; the upload follows the gate.
        self.assertTrue(self.runs("ui-gate", self.needs()))
        self.assertTrue(self.runs("release", self.needs(ui_gate="success")))
        self.assertFalse(self.runs("release", self.needs(ui_gate="failure")))
        self.assertFalse(self.runs("release", self.needs(ui_gate="skipped")))
        # Cancelled or skipped UI flow, or a red stress pass (it has no report-only list): no gate, no upload.
        for override in ({"ui": "cancelled"}, {"ui": "skipped"}, {"stress": "failure"}, {"tests": "failure"}):
            with self.subTest(**override):
                self.assertFalse(self.runs("ui-gate", self.needs(**override)))
                self.assertFalse(self.runs("release", self.needs(**override)))

    def test_a_red_or_stopped_linux_test_beside_a_green_mac_job_stops_the_upload(self):
        """E30-121 (23.12.2026): in a TestFlight run CI's Mac job starts beside the Linux core tests, not after their
        green. The upload asks for the whole called workflow "Tests" as before. The real run of build 53 with the Mac
        job's name of today: green uploads; each job of "Tests" red, stopped or without a machine never does, with the
        Mac job green beside it, under every gate that runs tests."""
        old, mac = "Tests / iOS build and tests (macOS)", "Tests / iOS build and tests (macOS, TestFlight)"
        real = [dict(job, name=mac if job["name"] == old else job["name"]) for job in self.jobs]
        self.assertEqual([job["conclusion"] for job in real if job["name"] == mac], ["success"])

        def uploads(jobs, gate):
            self.jobs = jobs
            needs = self.needs(ui="success", ui_fast="success", stress="success")
            needs["check"] = {"result": "success", "outputs": {"ready": "true", "gate": gate}}
            # The gate job's own result: it only passes when it ran.
            needs["ui-gate"] = {"result": "success" if self.runs("ui-gate", needs) else "skipped"}
            return needs["tests"]["result"], needs["ui-gate"]["result"], self.runs("release", needs)

        for gate in ("small", "big", "fast"):
            self.assertEqual(uploads(real, gate), ("success", "success", True), gate)
            for name in ("Tests / Core tests (Linux)", "Tests / App rules and strings", mac):
                for conclusion in ("failure", "cancelled"):
                    with self.subTest(gate=gate, job=name, conclusion=conclusion):
                        changed = [dict(job, conclusion=conclusion) if job["name"] == name else job for job in real]
                        self.assertNotEqual(changed, real)
                        self.assertEqual(uploads(changed, gate), (conclusion, "skipped", False))
        # No other job of testflight.yml that uploads or tags runs without that green.
        blocks = job_blocks(self.text)
        self.assertEqual([job for job, block in blocks.items() if "altool" in block or "exportArchive" in block
                          or "linux_upload.py send" in block], ["release-linux", "release"])

    def test_a_testflight_run_skips_none_of_its_tests(self):
        """Second check of E30-121 (23.12.2026, medium 1): a skipped job is the one state the upload does not see, the
        called workflow "Tests" is green with it. So the conditions of every job of ci.yml, evaluated as in a TestFlight
        run: these three run, and nothing there may swallow a red. Only a light build of the owner's hands over mac: false
        (A184; test_small_gate.py plays every gate through)."""
        if yaml is None:
            self.skipTest("PyYAML is not installed")
        ci = read(os.path.join(ROOT, ".github", "workflows", "ci.yml"))
        jobs = yaml.safe_load(ci)["jobs"]
        for event in ("workflow_dispatch", "schedule", "push"):
            context = {"github": {"event_name": event, "workflow": "TestFlight", "run_id": 7, "ref": "refs/heads/main",
                                  "event": {}}, "inputs": {"release": True, "texts": False, "mac": True, "core": True}}
            state, runs = {}, []
            for job, fields in jobs.items():  # in the file each job follows those it needs
                needs = fields.get("needs") or []
                needs = [needs] if isinstance(needs, str) else needs
                green = all(state[need] == "success" for need in needs)
                rule = str(fields.get("if", "")).replace("${{", "").replace("}}", "").strip()
                if rule.startswith("!cancelled()"):
                    rule = rule.replace("!cancelled()", "true", 1)
                    green = True  # a condition with a status function decides alone
                started = green and (not rule or bool(gh_expr(rule, dict(context, needs={
                    need: {"result": state[need], "outputs": {}} for need in needs}))))
                state[job] = "success" if started else "skipped"
                runs += [job] if started else []
            self.assertEqual(sorted(runs), ["core-linux", "core-linux-part", "ios-release", "lint"], event)
        for job in ("lint", "core-linux-part", "core-linux", "ios", "ios-release"):
            self.assertNotIn("continue-on-error", jobs[job], job)
            swallowed = [step.get("name", step.get("uses")) for step in jobs[job]["steps"] if step.get("continue-on-error")]
            self.assertEqual([name for name in swallowed if not name.startswith(("Upload ", "Download "))], [], job)
        self.assertEqual([jobs["lint"].get(field) for field in ("if", "needs")], [None, None])
        self.assertEqual([jobs["core-linux-part"].get(field) for field in ("if", "needs")], ["${{ !inputs.release || inputs.core }}", None])
        self.assertEqual([jobs["core-linux"].get(field) for field in ("if", "needs")],
                         ["${{ !cancelled() && (!inputs.release || inputs.core) }}", "core-linux-part"])
        # Whoever calls CI without a word about it gets everything.
        called = yaml.safe_load(ci)[True]["workflow_call"]["inputs"]
        self.assertEqual({name: called[name]["default"] for name in ("mac", "core")}, {"mac": True, "core": True})

    def test_the_mac_job_is_found_by_its_full_name(self):
        """E30-121: its twin of a TestFlight run is skipped everywhere else; read as the Mac job it would let a red one on
        main count as tested before the merge (changes.py)."""
        names = [name for name in re.findall(r"(?m)^    name: (iOS build and tests .*)$",
                                             read(os.path.join(ROOT, ".github", "workflows", "ci.yml")))]
        prefix = re.search(r"(?ms)^      job-prefix:.*?^        default: ([^\n]*)$",
                           read(os.path.join(ROOT, ".github", "workflows", "changes.yml"))).group(1)
        self.assertEqual([name for name in names if name.startswith(prefix)], ["iOS build and tests (macOS)"])
        self.assertEqual(len(names), 2)
        for script in ("changes.py", "ci_gate.py"):
            self.assertIn(f'"{prefix}"', read(os.path.join(ROOT, ".github", "scripts", script)))

    def gate_command(self, **env):
        """The gate step's own shell lines, run with `env`; python3 is a stand-in that prints its arguments."""
        import textwrap
        step = re.split(r"\n  [A-Za-z0-9_-]+:\n", self.text.split("      - name: UI groups green for this app and test code\n", 1)[1], maxsplit=1)[0]
        lines = textwrap.dedent(step.split("        run: |\n", 1)[1])
        out = subprocess.run(["bash", "-eo", "pipefail", "-c", "python3() { printf '%s|' \"$@\"; echo; }\n" + lines],
                             env=dict({"GATE": "", "GATE_GROUPS": "", "LIGHT": "", "UI_RESULT": "", "UI_FAST_RESULT": "",
                                       "PATH": os.environ["PATH"]}, **env),
                             capture_output=True, text=True, check=True).stdout
        return out.strip()

    def test_the_tag_says_which_red_was_reported_only(self):
        """Second review round 1, M2: after "(red, reported only)" the tag message said "... green". The tag step's own
        shell lines run here; gh is a stand-in (no tag yet, it prints what it would create)."""
        import textwrap
        step = re.split(r"\n  [A-Za-z0-9_-]+:\n", self.text.split("      - name: Tag build-${{ github.run_number }}\n", 1)[1], maxsplit=1)[0]
        lines = textwrap.dedent(step.split("        run: |\n", 1)[1])
        stub = 'gh() { case "$*" in *git/ref/tags/*) return 1 ;; *) echo "gh $*" ;; esac; }\n'

        def message(gate, ui_gate):
            out = subprocess.run(["bash", "-eo", "pipefail", "-c", stub + lines],
                                 env={"GATE": gate, "UI_GATE": ui_gate, "TAG": "build-53", "GITHUB_RUN_NUMBER": "53",
                                      "GITHUB_SHA": "a" * 40, "GITHUB_RUN_ID": "1", "GITHUB_RUN_ATTEMPT": "1",
                                      "GITHUB_REPOSITORY": "o/r", "GITHUB_STEP_SUMMARY": os.devnull, "PATH": os.environ["PATH"]},
                                 capture_output=True, text=True, check=True).stdout
            return out.split("Tagged aaaaaaa as build-53: ", 1)[1].strip()

        reported = "UI groups (full, only flow-full contrast, stress pass 10000-15): flow-full here (red, reported only); contrast here"
        self.assertTrue(message("small", reported).endswith(
            "the UI groups of the small gate and the stress pass green, except the reds reported only above "
            "(.github/ui-report-only.json)"))
        self.assertTrue(message("big", reported).endswith("CI, UI flow and stress pass green, except the reds reported only "
                                                          "above (.github/ui-report-only.json)"))
        green = reported.replace(" (red, reported only)", "")
        self.assertTrue(message("small", green).endswith("the UI groups of the small gate and the stress pass green"))

    def test_the_gate_is_strict_after_a_red_ui_flow(self):
        """Second review round 1, S1: after a red UI flow the gate gets --ui-red with the name of the job that ran the
        flow (its jobs are "<name> / ...", ui_evidence.ui_flow_check reads them); after a green one it does not."""
        gate = ".github/scripts/ui_evidence.py|gate|"
        small = {"GATE": "small", "GATE_GROUPS": "flow-full contrast"}
        for env, command in (
                (dict(small, UI_RESULT="failure"), gate + "--groups|flow-full contrast|--stress|10000-15|--ui-red|UI flow|"),
                (dict(small, UI_RESULT="success"), gate + "--groups|flow-full contrast|--stress|10000-15|"),
                ({"GATE": "big", "UI_RESULT": "failure"}, gate + "--stress|10000-15|--testers|--ui-red|UI flow|"),
                ({"GATE": "big", "UI_RESULT": "success"}, gate + "--stress|10000-15|--testers|"),
                ({"GATE": "fast", "UI_FAST_RESULT": "failure", "UI_RESULT": "skipped"},
                 gate + "--smoke-only|--ui-red|UI smoke test (fast gate)|"),
                ({"GATE": "fast", "UI_FAST_RESULT": "success", "UI_RESULT": "failure"}, gate + "--smoke-only|")):
            with self.subTest(**env):
                self.assertEqual(self.gate_command(**env), command)
        # The names are those of the jobs that call ui.yml, and the step reads their results.
        self.assertEqual(job_field(self.text, "ui", "name"), "UI flow")
        self.assertEqual(job_field(self.text, "ui-fast", "name"), "UI smoke test (fast gate)")
        self.assertIn("          UI_RESULT: ${{ needs.ui.result }}\n          UI_FAST_RESULT: ${{ needs.ui-fast.result }}\n",
                      self.text)
        # A job without a runner makes this gate red now; ui-requeue.yml restarts the run with it, as the gate is a
        # job that only judges (second review round 1, M1 a; test_requeue_no_runner.py).
        sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
        import requeue_no_runner
        self.assertEqual(job_field(self.text, "ui-gate", "name"), requeue_no_runner.TESTFLIGHT_UI_GATE)
        self.assertIn(requeue_no_runner.TESTFLIGHT_UI_GATE,
                      requeue_no_runner.WATCHED[".github/workflows/testflight.yml"].verdicts)


class UploadGateAgainTests(unittest.TestCase):
    """Z128 (audit C-FND06-05): the upload job runs the UI gate once more right before the upload, with the gate step's
    own lines and inputs. Build 65 (7.12.2026, run 47719549258) uploaded nine minutes after its gate (01:29:32 UTC, upload
    01:38:08) while the clock's stress pass of the same key (47723915218) still ran until 01:34:16."""

    GATE, AGAIN = "UI groups green for this app and test code", "UI gate again right before the upload"

    def setUp(self):
        self.text = read(os.path.join(ROOT, ".github", "workflows", "testflight.yml"))

    def replay(self, name, **env):
        """A step's own shell lines run with `env`; python3 is a stand-in that prints its arguments."""
        import textwrap
        step = self.text.split(f"      - name: {name}\n", 1)[1]
        lines = textwrap.dedent(re.split(r"\n      - |\n  [A-Za-z0-9_-]+:\n", step.split("        run: |\n", 1)[1])[0])
        out = subprocess.run(["bash", "-eo", "pipefail", "-c", "python3() { printf '%s|' \"$@\"; echo; }\n" + lines],
                             env=dict({"GATE": "", "GATE_GROUPS": "", "LIGHT": "", "UI_RESULT": "", "UI_FAST_RESULT": "",
                                       "PATH": os.environ["PATH"]}, **env),
                             capture_output=True, text=True, check=True).stdout
        return out.strip()

    def test_the_same_lines_and_inputs_as_the_gate(self):
        gate = {n: r for n, _, r in job_steps(self.text, "ui-gate")}[self.GATE]
        again = {n: r for n, _, r in job_steps(self.text, "release")}[self.AGAIN]
        self.assertEqual(again, gate)
        self.assertEqual({n: r for n, _, r in job_steps(self.text, "release-linux")}[self.AGAIN], gate)  # A221 c
        self.assertIn("ui_evidence.py gate", again)
        for env in ({"GATE": "small", "GATE_GROUPS": "flow-full contrast", "UI_RESULT": "failure"},
                    {"GATE": "small", "GATE_GROUPS": "flow-full contrast", "UI_RESULT": "success"},
                    {"GATE": "small", "GATE_GROUPS": "flow-full undo", "LIGHT": "true", "UI_RESULT": "failure"},
                    {"GATE": "big", "UI_RESULT": "success"}, {"GATE": "big", "UI_RESULT": "failure"},
                    {"GATE": "fast", "UI_FAST_RESULT": "failure"}, {"GATE": "owner"}):
            with self.subTest(**env):
                self.assertTrue(self.replay(self.AGAIN, **env))
                self.assertEqual(self.replay(self.AGAIN, **env), self.replay(self.GATE, **env))
        self.assertEqual(self.replay(self.AGAIN, GATE="owner"),
                         ".github/scripts/owner_gate.py|gate|--groups|flow-full|--stress|10000-15|")
        if yaml is not None:
            jobs = yaml.safe_load(self.text)["jobs"]
            env_of = {job: next(s for s in jobs[job]["steps"] if s.get("name") == name)["env"]
                      for job, name in (("ui-gate", self.GATE), ("release", self.AGAIN), ("release-linux", self.AGAIN))}
            self.assertEqual(env_of["release"], env_of["ui-gate"])
            self.assertEqual(env_of["release-linux"], env_of["ui-gate"])
            self.assertEqual(jobs["release-linux"]["permissions"], jobs["ui-gate"]["permissions"])
            self.assertEqual(sorted(env_of["release"]), ["GATE", "GATE_GROUPS", "GH_TOKEN", "LIGHT", "OWNER_ACCEPTS",
                                                          "UI_FAST_RESULT", "UI_RESULT"])
            # The upload job reads what the gate reads, and nothing more is written.
            self.assertEqual(jobs["release"]["permissions"], jobs["ui-gate"]["permissions"])
            self.assertEqual(jobs["release"]["permissions"], {"contents": "read", "actions": "read", "checks": "read"})
        # Every result it reads is one the upload job waits for.
        needs = [n.strip() for n in job_field(self.text, "release", "needs").split(",")]
        self.assertTrue({"check", "ui", "ui-fast", "ui-gate"} <= set(needs), needs)

    def test_right_before_the_key_and_the_upload(self):
        steps = job_steps(self.text, "release")
        names = [n for n, _, _ in steps]
        order = [names.index(n) for n in ("Archive of the tested commit", self.AGAIN, "App Store Connect key",
                                          "Upload only to Fuchs when the app sends", "Upload to TestFlight")]
        self.assertEqual(order, sorted(order))
        self.assertEqual(order[1] + 1, order[2])  # nothing between it and the key, then only the testers, then the upload
        self.assertEqual(order[2:], list(range(order[2], order[2] + 3)))
        # No condition but that the upload is this Mac's (A209; the gate, the key and the upload ask for the same), and no
        # continue-on-error: a red or a failure stops the job before the key is on disk.
        self.assertEqual({steps[n][1] for n in order}, {"${{ steps.take.outputs.mine == 'true' }}", "${{ steps.still.outputs.mine == 'true' }}"})
        self.assertEqual({steps[n][1] for n in order[1:]}, {"${{ steps.still.outputs.mine == 'true' }}"})
        own = self.text.split(f"      - name: {self.AGAIN}\n", 1)[1].split("\n      - name: ", 1)[0]
        own_code = "\n".join(strip_comment(line) for line in own.splitlines())
        self.assertNotIn("continue-on-error", own_code)
        self.assertNotRegex(own_code, r"secrets\.")
        # Second review K1: a GitHub that does not answer holds the Mac at most 10 minutes (the gate job took 72 s).
        self.assertIn("        timeout-minutes: 10\n", own_code + "\n")

    def test_a_re_run_hides_nothing(self):
        # Like the gate, it decides from the recorded results alone: a re-run of the upload job finds a red again.
        sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
        import earlier_attempts
        self.assertIn(self.GATE, earlier_attempts.MACHINERY_STEPS)
        self.assertIn(self.AGAIN, earlier_attempts.MACHINERY_STEPS)


class MacProofUnitTests(unittest.TestCase):
    """mac-proof.yml, mode unit: several classes run in one test process, in English and in German. Only so it shows what one class does to
    the next (28.12.2026: a page opened by one test cost the purchase tests after it their test session, Mac proof 52301634833)."""

    def test_every_named_class_is_run_in_both_languages(self):
        step = read(os.path.join(ROOT, ".github", "workflows", "mac-proof.yml")).split("          within() {", 1)[1].split("\n      - name:", 1)[0]
        script = step.split("          cd App\n", 1)[1].split("          cd ..\n", 1)[0]
        script = re.sub(r"\$\{\{.*?\}\}", "ID", script)
        # The step as it stands, with a `within` that writes down what it was asked to run.
        with tempfile.TemporaryDirectory() as folder:
            os.mkdir(os.path.join(folder, "App"))
            run = subprocess.run(["bash", "-c", 'within() { printf "%s\\n" "$@" "--"; }\n' + script], cwd=os.path.join(folder, "App"),
                                 env=dict(os.environ, ONLY_TESTING="AlbumistTests/A AlbumistTests/B/c()", GERMAN="true"), capture_output=True, text=True)
            self.assertEqual((run.returncode, run.stderr), (0, ""))
            with open(os.path.join(folder, "proof-log.txt")) as log:
                passes = log.read().split("\n--\n")
        self.assertEqual(len(passes), 3)
        for words in passes[:2]:
            self.assertEqual([w for w in words.splitlines() if w.startswith("-only")], ["-only-testing:AlbumistTests/A", "-only-testing:AlbumistTests/B/c()"])
        self.assertIn("-testLanguage\nde", passes[1])


class MacProofUiTests(unittest.TestCase):
    """mac-proof.yml, mode ui (A100 plan, 2.12.2026): the Mac proof of a UI group's
    machinery. From the review of 2.12. (M1, K5-K7): its pipes fail their step, a wrong
    only_testing stops it before the Mac works, inputs reach its scripts through env only, and
    the tests leave the second sample its minutes."""

    def setUp(self):
        self.text = read(os.path.join(ROOT, ".github", "workflows", "mac-proof.yml"))
        self.job = "\n" + job_blocks(self.text)["ui-proof"] + "\n"
        self.steps = {name: (cond, run) for name, cond, run in job_steps(self.text, "ui-proof")}

    def expression(self, pattern, control):
        value = re.search(pattern, self.job).group(1).strip()
        self.assertTrue(value.startswith("${{") and value.endswith("}}"), value)
        return gh_expr(value[3:-2], {"inputs": {"control": control}})

    @staticmethod
    def bash(script, **env):
        done = subprocess.run(["bash", "--noprofile", "--norc", "-eo", "pipefail", "-c", script],
                              env={**os.environ, **env}, capture_output=True, text=True)
        return done.returncode

    def test_its_pipes_fail_their_step(self):
        # M1: without "shell: bash" GitHub runs "bash -e {0}", no pipefail, and a second boot
        # that failed in front of tee left its step green.
        self.assertIn("\n    defaults:\n      run:\n        shell: bash\n", self.job)
        control = self.steps["Second sample (erased, booted again, watched)"][1]
        self.assertRegex(control, r"boot --udid \"\$UDID\" --out build/control \| tee control-boot.log \\\n"
                                  r"\|\| \{ echo \"SIM_CONTROL [^\n]*; exit 1; \}")
        self.assertIn("SIM_CONTROL", self.steps["Minutes and result"][1])
        self.assertEqual(self.bash("false | tee /dev/null; echo still here"), 1)

    def test_the_tests_run_also_when_the_watch_failed(self):
        self.assertEqual(self.steps["Run the UI tests"][0], "${{ !cancelled() && steps.ready.outcome == 'success' }}")
        self.assertIn("\n        id: ready\n", self.job)

    def test_a_wrong_only_testing_stops_it_before_the_mac_works(self):
        # K5: only_testing's default is a unit test class of mode unit; in mode ui it ran nothing.
        script = self.steps["Select pinned Xcode"][1].split("python3 .github/scripts/toolchain.py")[0]
        with tempfile.TemporaryDirectory() as folder:
            env = os.path.join(folder, "env")
            for only, code in (("", 1), ("   ", 1), ("AlbumistTests/ScreenImageTests", 1),
                               ("DeviceConditionUITests/test03_X AlbumistUITests/Y", 1),
                               ("DeviceConditionUITests/test03_X DeviceConditionUITests/test10_Y", 0)):
                with self.subTest(only=only):
                    self.assertEqual(self.bash(script, ONLY=only, PRODUCTS_RUN="46848285102", GITHUB_ENV=env), code)
            self.assertEqual(self.bash(script, ONLY="DeviceConditionUITests/test10_Y", PRODUCTS_RUN="", GITHUB_ENV=env), 1)
            # Review round 2 (R2-K2): START is written before any check can fail, so "Minutes and
            # result" counts from it.
            with open(env, encoding="utf-8") as f:
                self.assertRegex(f.read(), r"^START=\d+\nUI_JOB_START=\d+\n")

    def test_inputs_reach_its_scripts_through_env_only(self):
        # K7: GitHub's hardening rule; an input inside a script is text the shell runs.
        for name, (_, run) in self.steps.items():
            self.assertNotIn("${{", run, name)

    def test_the_tests_leave_the_second_sample_its_minutes(self):
        # K6: boot, quiet-host and 4 min watched once more took up to 13 min after the tests.
        for control, job, spare in (("true", 65, 13), ("false", 50, 0)):
            with self.subTest(control=control):
                self.assertEqual(self.expression(r"\n    timeout-minutes: (.*)\n", control), job)
                self.assertEqual(self.expression(r"\n      JOB_MINUTES: (.*)\n", control), job)
                self.assertEqual(self.expression(r"\n      CONTROL_MINUTES: (.*)\n", control), spare)
        self.assertIn('--deadline "$((UI_JOB_START + (JOB_MINUTES - 12 - CONTROL_MINUTES) * 60))"',
                      self.steps["Run the UI tests"][1])
        self.assertIn("\n        timeout-minutes: 20\n", self.job.split("Second sample (erased", 1)[1])

    def test_no_second_sample_without_the_first(self):
        cond = self.steps["Second sample (erased, booted again, watched)"][0]
        self.assertIn("steps.products.outcome == 'success'", cond)
        self.assertIn("\n        id: products\n", self.job)



def jobs_running(text, script):
    """The job ids whose steps run `script`, shared steps included (`steps: &name` in one job, `steps: *name` in others,
    as ui-late and ui-replace take the steps of ui)."""
    blocks, anchors = job_blocks(text), {}
    for block in blocks.values():
        found = re.search(r"\n    steps: &([A-Za-z0-9_-]+)\n", "\n" + block)
        if found:
            anchors[found.group(1)] = script in block.split(found.group(0).strip(), 1)[1]
    running = []
    for job, block in blocks.items():
        alias = re.search(r"\n    steps: \*([A-Za-z0-9_-]+)", "\n" + block)
        if script in block or (alias and anchors.get(alias.group(1))):
            running.append(job)
    return running


class BuildWaitTests(unittest.TestCase):
    """BAU-LISTE B3 (2.12.2026): the groups boot while the UI build runs and read this run's jobs with the run's token
    (wait_build.py). ui.yml grants only contents: read at the top, so every job that runs it needs actions: read of its
    own; without it GitHub refuses the read (403), the wait reads again until its limit (60 min) and the group ends red
    without a test. Z28's ui-replace runs the same steps as ui (YAML alias) and so needs it too."""

    def setUp(self):
        self.ui = read(os.path.join(ROOT, ".github", "workflows", "ui.yml"))

    def test_every_job_that_waits_for_the_build_may_read_the_jobs_of_the_run(self):
        waiting = jobs_running(self.ui, "wait_build.py")
        self.assertEqual(sorted(waiting), ["build-started", "ui", "ui-late", "ui-replace"])
        top = self.ui.split("\njobs:\n", 1)[0]
        self.assertRegex(top, r"\npermissions:\n  contents: read\n")
        self.assertNotIn("actions:", top)
        granted = r"\n    permissions:\n(?:      [a-z-]+: [a-z]+\n)*      actions: read\n"
        for job in waiting:
            with self.subTest(job=job):
                self.assertRegex("\n" + job_blocks(self.ui)[job] + "\n", granted)
        # Red case: ui-replace as Z28 first wrote it (no permissions of its own) is found.
        # A blank line and a line with text are told apart by their first character, so each line matches only one way
        # (CodeQL py/redos, Z108: "    \n" matched both ways before).
        bare = re.sub(r"(\n  ui-replace:\n(?:[ \t]*\n|    [ \t]*[^ \t\n][^\n]*\n)*?)    permissions:\n      contents: read\n      actions: read\n",
                      r"\1", self.ui, count=1)
        self.assertNotEqual(bare, self.ui)
        self.assertNotRegex("\n" + job_blocks(bare)["ui-replace"] + "\n", granted)

    def test_the_two_waits_and_where_they_run(self):
        self.assertIn("python3 .github/scripts/wait_build.py started", job_blocks(self.ui)["build-started"])
        self.assertIn("ubuntu", job_field(self.ui, "build-started", "runs-on"))
        shared = job_blocks(self.ui)["ui"]
        self.assertIn("python3 .github/scripts/wait_build.py done", shared)
        # The wait comes after the background boot and before the build products are downloaded.
        self.assertLess(shared.index("Boot simulator (in the background)"), shared.index("Wait for the UI build"))
        self.assertLess(shared.index("Wait for the UI build"), shared.index("Download build products"))

    def test_the_upload_names_the_wait_steps_as_they_are(self):
        # earlier_attempts.py counts both waits as machinery (no test ran), by name: a renamed step must fail here.
        sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
        import earlier_attempts
        for job, step in (("ui", "Wait for the UI build"), ("build-started", "Wait until the UI build has a Mac")):
            with self.subTest(step=step):
                self.assertIn(f"      - name: {step}\n", job_blocks(self.ui)[job])
                self.assertIn(step, earlier_attempts.MACHINERY_STEPS)


if __name__ == "__main__":
    unittest.main()
