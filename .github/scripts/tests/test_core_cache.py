"""Swift's compile cache for the core tests on Linux (core_cache.py, T39): it may cost time, never a result, only the tests on Linux
use it, and every push to main is built without it."""
import contextlib
import io
import os
import shutil
import sys
import tempfile
import time
import unittest
from unittest import mock

import yaml

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import core_cache  # noqa: E402
import core_parts  # noqa: E402
import earlier_attempts  # noqa: E402
import test_workflows as tw  # noqa: E402

SLOWEST = 529  # s: the longest build of a part without the store, "core", 22 runs of CI up to 30.12.2026
READ = {"CORE_CACHE_READ": "true", "CORE_CACHE_RESTORED": "success"}
# As Swift 6.4.3 writes it on Linux (30.12.2026), colours and all; the paths are shortened.
MARK = "\x1b[1m<unknown>:0: \x1b[0m\x1b[0;1;34mremark: \x1b[0m\x1b[1m"
MISS = f"[35 / 46] Lib\n{MARK}cache miss for input file '/tiny/Lib/lib.swift': key 'llvmcas://8fe6'\n\x1b[0m\n[42 / 48] Lib\n"
HIT = (f"{MARK}cache hit for input file '/tiny/Lib/lib.swift': key 'llvmcas://8fe6'\n"
       f"\x1b[0m{MARK}replay output file '<cached-diagnostics>': id 'llvmcas://e572'\n"
       f"\x1b[0m{MARK}replay output file '/tiny/b/lib.o': id 'llvmcas://a936'\n\x1b[0m\n")


class NameTests(unittest.TestCase):
    SWIFT = "Swift version 6.4.3 (swift-6.4.3-RELEASE)\nTarget: x86_64-unknown-linux-gnu\n"

    def setUp(self):
        self.root = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.root)
        self.write("Package.swift", '.target(name: "Logic", path: "App/Logic", sources: ["a.swift"])')
        for name in ("Sources/Core/a.swift", "Tests/CoreTests/b.swift", "App/Logic/a.swift", "App/Views/c.swift", "docs/d.md"):
            self.write(name, name)

    def write(self, name, text):
        path = os.path.join(self.root, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as file:
            file.write(text)

    def key(self, part="map", swift=SWIFT):
        return core_cache.names(part, self.root, swift)[0]

    def test_the_name_changes_with_what_the_core_is_built_from(self):
        seen = [self.key()]
        self.write("App/Views/c.swift", "the app's own screens")
        self.write("docs/d.md", "a text")
        self.assertEqual(self.key(), seen[0])
        for name, text in (("Sources/Core/a.swift", "changed"), ("Tests/CoreTests/b.swift", "changed"), ("App/Logic/a.swift", "changed"),
                           ("Sources/Core/new.swift", ""), ("Package.swift", '.target(name: "Logic", path: "App/Logic")')):
            self.write(name, text)
            seen.append(self.key())
        with_it = self.key()
        os.rename(os.path.join(self.root, "Sources/Core/new.swift"), os.path.join(self.root, "Sources/Core/other.swift"))
        seen.append(self.key())
        self.assertEqual(len(set(seen)), len(seen))
        os.rename(os.path.join(self.root, "Sources/Core/other.swift"), os.path.join(self.root, "Sources/Core/new.swift"))
        self.assertEqual(self.key(), with_it)

    def test_each_part_machine_and_swift_has_a_store_of_its_own(self):
        with mock.patch.object(core_cache.platform, "machine", return_value="aarch64"):
            key, prefix = core_cache.names("engine", self.root, self.SWIFT)
        self.assertEqual(prefix, f"core-{core_cache.VERSION}-engine-aarch64-6.4.3-")
        self.assertTrue(key.startswith(prefix) and len(key) > len(prefix))
        self.assertNotEqual(self.key(), self.key(swift=self.SWIFT.replace("6.4.3", "6.4.4")))
        self.assertNotEqual(self.key(), self.key(part="core"))
        with self.assertRaises(SystemExit):
            self.key(swift="command not found")


class BuildTests(unittest.TestCase):
    def setUp(self):
        self.root = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.root)
        self.folder, self.output = os.path.join(self.root, "store"), os.path.join(self.root, "output")
        self.built = os.path.join(self.root, "build")
        self.seen = []  # (options, whether the store was there, whether the build folder was there)

    def build(self, env, first=MISS, status=0, second=0, seconds=60, script=None):
        """(exit status, what stands in the log); `first` is what the compiler writes in the build with the store."""
        script = script or f"import os, sys; os.makedirs({self.folder!r}, exist_ok=True); sys.stdout.write({first!r}); sys.exit({status})"

        def programs(run, options):
            self.seen.append((list(options), os.path.exists(os.path.join(self.folder, "old")), os.path.isdir(self.built)))
            os.makedirs(self.built, exist_ok=True)
            return run([sys.executable, "-c", script]) if options else second

        with contextlib.redirect_stdout(io.StringIO()) as out, mock.patch.object(core_cache, "BUILD_FOLDER", self.built):
            code = core_cache.build("map", self.folder, programs, seconds=seconds, env=dict(env, GITHUB_OUTPUT=self.output))
        return code, out.getvalue()

    def store(self):
        os.makedirs(self.folder)
        with open(os.path.join(self.folder, "old"), "wb") as file:
            file.write(b"x" * (3 << 20))

    def saved(self):
        return os.path.exists(self.output) and tw.read(self.output) == "save=true\n"

    def test_a_pull_request_reads_the_store_and_saves_what_it_added(self):
        self.store()
        code, log = self.build(READ, HIT + MISS + HIT)
        self.assertEqual((code, self.seen), (0, [(core_cache.options(self.folder), True, False)]))
        self.assertRegex(log, r"CORE_CACHE map: 2 of 3 compile jobs from the cache, \d+ s, 3 MB, read, saved\n")
        self.assertTrue(self.saved())
        # The log holds the build, not a line for every file.
        self.assertEqual(log.splitlines()[:-1], ["[35 / 46] Lib", "[42 / 48] Lib"])

    def test_nothing_is_saved_twice(self):
        self.store()
        self.assertEqual(self.build(READ, HIT)[0], 0)
        self.assertFalse(self.saved())
        self.assertIn(", not saved\n", self.build(dict(READ, CORE_CACHE_SAVED="true"))[1])
        self.assertFalse(self.saved())

    def test_a_compiler_that_names_no_job_is_said(self):
        self.assertIn("::warning title=CORE_CACHE::map: the compiler named no job", self.build(READ, "[1 / 1]\n")[1])
        self.assertFalse(self.saved())

    def test_main_reads_no_store(self):
        for env in ({}, {"CORE_CACHE_READ": "false", "CORE_CACHE_RESTORED": "success"}):
            self.store()
            code, log = self.build(env)
            self.assertEqual((code, self.seen.pop()[1]), (0, False))
            self.assertIn("started empty, saved", log)
            self.assertTrue(self.saved())
            shutil.rmtree(self.folder)
            os.remove(self.output)

    def test_a_store_that_did_not_arrive_whole_is_thrown_away(self):
        for ended in ("failure", "cancelled", "skipped", ""):
            self.store()
            self.assertEqual(self.build(dict(READ, CORE_CACHE_RESTORED=ended))[0], 0)
            self.assertFalse(self.seen.pop()[1], ended)
            shutil.rmtree(self.folder)

    def test_a_store_that_grew_too_large_is_not_read_again(self):
        self.store()
        with mock.patch.object(core_cache, "LIMIT_MB", 3):
            self.assertIn("3 MB, read, saved", self.build(READ)[1])
        os.remove(self.output)
        with mock.patch.object(core_cache, "LIMIT_MB", 2):
            self.assertIn("0 MB, started empty, saved", self.build(READ)[1])
            self.assertTrue(self.saved())

    def test_a_red_build_with_the_store_is_no_result(self):
        for second in (0, 1):  # a damaged store (30.12.2026: the compiler stops, exit 1 or a crash) and a fault of the code
            self.store()
            code, log = self.build(READ, HIT + "lib.swift:3:1: error: CAS error\n", status=1, second=second)
            self.assertEqual(code, second)
            self.assertEqual(self.seen, [(core_cache.options(self.folder), True, False), ([], False, False)])
            self.assertRegex(log, r"::warning title=CORE_CACHE_DROPPED::map: the build with the compile cache ended with 1 after \d+ s; ")
            self.assertFalse(self.saved() or os.path.exists(self.folder))
            self.seen.clear()
            shutil.rmtree(self.built)

    def test_a_build_with_the_store_that_hangs_is_stopped_with_its_helpers(self):
        self.store()
        alive = os.path.join(self.root, "alive")
        helper = f"import time; time.sleep(3); open({alive!r}, 'w')"
        script = f"import subprocess, sys, time; subprocess.Popen([sys.executable, '-c', {helper!r}]); time.sleep(60)"
        code, log = self.build(READ, script=script, seconds=1)
        self.assertEqual((code, len(self.seen)), (0, 2))
        self.assertIn("took longer than 1 s", log)
        time.sleep(3)
        self.assertFalse(os.path.exists(alive))

    def test_only_a_named_folder_turns_it_on(self):
        ran = []
        with mock.patch.object(core_cache, "build", lambda part, folder, programs: programs(
                lambda command: (ran.append(command), 0)[1], core_cache.options(folder))), \
             mock.patch.object(core_parts.subprocess, "call", lambda command: (ran.append(command), 0)[1]):
            for folder in ("", "/tmp/core-cache"):
                with mock.patch.dict(os.environ, CORE_CACHE=folder), mock.patch.object(
                        core_parts, "build", lambda part, run=core_parts.subprocess.call, options=(), real=core_parts.build: real(part, run, options)):
                    self.assertEqual(core_parts.main(["build", "map"]), 0)
        plain = ["swift", "build", "--target", "AlbumistMapTests-test-runner"]
        self.assertEqual(ran, [plain, plain + core_cache.options("/tmp/core-cache")])


class WorkflowTests(unittest.TestCase):
    """The owner's rule: only the tests on Linux, never the app (CacheTests in test_workflows.py looks at every other job)."""

    def setUp(self):
        self.jobs = {name: yaml.safe_load(tw.read(os.path.join(tw.ROOT, ".github", "workflows", name)))["jobs"]["core-linux-part"]
                     for name in ("ci.yml", "ui.yml")}

    def folder(self, name, event, release=False):
        return tw.gh_expr(self.jobs[name]["env"]["CORE_CACHE"], {"github": {"event_name": event}, "inputs": {"release": release}})

    def test_who_has_a_store(self):
        for name, events in (("ci.yml", {"pull_request", "push"}), ("ui.yml", {"pull_request"})):
            for event in ("pull_request", "push", "workflow_dispatch", "schedule", "workflow_run"):
                self.assertEqual(self.folder(name, event), "/tmp/core-cache" if event in events else "", (name, event))
                self.assertEqual(self.folder(name, event, release=True), "", (name, event))  # a TestFlight run

    def test_the_steps(self):
        for name, job in self.jobs.items():
            with self.subTest(workflow=name):
                steps = [step.get("name", step.get("uses", "")) for step in job["steps"]]
                of = {step.get("name"): step for step in job["steps"]}
                label, load, build = (of[n] for n in ("Download the compile cache, its name", "Download the compile cache",
                                                      "Build the core and its tests"))
                self.assertLess(steps.index(label["name"]), steps.index(load["name"]))
                self.assertEqual(steps.index(load["name"]) + 1, steps.index(build["name"]))
                self.assertIn(" zstd", of["Install SQLite headers"]["run"])
                self.assertIn('core_cache.py key "$PART"', label["run"])
                for step in (label, load):
                    # Neither a missing store nor GitHub's service for it can make the tests red.
                    self.assertTrue(step["continue-on-error"])
                    self.assertIn("env.CORE_CACHE != ''", step["if"])
                    self.assertTrue(earlier_attempts.is_machinery(step["name"]))
                self.assertLessEqual(load["timeout-minutes"], 2)
                self.assertEqual({k: v for k, v in load["with"].items() if k != "lookup-only"},
                                 {"path": "${{ env.CORE_CACHE }}", "key": "${{ steps.cache.outputs.key }}",
                                  "restore-keys": "${{ steps.cache.outputs.prefix }}"})
                self.assertEqual(build["env"], {"CORE_CACHE_READ": "${{ github.event_name == 'pull_request' }}",
                                                "CORE_CACHE_RESTORED": "${{ steps.restored.outcome }}",
                                                "CORE_CACHE_SAVED": "${{ steps.restored.outputs.cache-hit }}"})
                # Only a build that hangs is stopped, and the one without the store has room after it.
                self.assertGreater(core_cache.SECONDS, 1.1 * SLOWEST)
                self.assertGreater(build["timeout-minutes"] * 60, core_cache.SECONDS + 1.1 * SLOWEST)
                self.assertEqual("Upload the compile cache" in of, name == "ci.yml")
        ci = {step.get("name"): step for step in self.jobs["ci.yml"]["steps"]}
        self.assertEqual(ci["Download the compile cache"]["with"]["lookup-only"], "${{ github.event_name != 'pull_request' }}")
        save = ci["Upload the compile cache"]
        self.assertEqual((save["if"], save["continue-on-error"]), ("${{ steps.build.outputs.save == 'true' }}", True))
        self.assertEqual(save["with"], {"path": "${{ env.CORE_CACHE }}", "key": "${{ steps.cache.outputs.key }}"})


if __name__ == "__main__":
    unittest.main()
