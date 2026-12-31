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
LARGEST = 1259  # MB: the largest store after one change of the core, "core", 206 jobs of CI on 30.12.2026
READ = {"CORE_CACHE_LOADED": "success", "CORE_CACHE_FOUND": "core-1-map-x", "CORE_CACHE_READ": "true", "CORE_CACHE_SAVE": "true"}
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

        def note(command):
            self.assertEqual(command[:4], ["swift", "build", "--target", "AlbumistMapTests-test-runner"])
            self.seen.append((command[4:], os.path.exists(os.path.join(self.folder, "old")), os.path.isdir(self.built)))
            os.makedirs(self.built, exist_ok=True)

        class Compiler(core_cache.Quiet):
            def __call__(self, command):
                note(command)
                return super().__call__([sys.executable, "-c", script])

        with contextlib.redirect_stdout(io.StringIO()) as out, mock.patch.object(core_cache, "BUILD_FOLDER", self.built), \
             mock.patch.object(core_cache, "Quiet", Compiler):
            code = core_cache.build("map", self.folder, lambda command: (note(command), second)[1], seconds, dict(env, GITHUB_OUTPUT=self.output))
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
        self.assertRegex(log, r"CORE_CACHE map: 2 of 3 compile jobs from the cache, \d+ s, 3 MB, read, to be saved\n")
        self.assertTrue(self.saved())
        # The log holds the build, not a line for every file.
        self.assertEqual(log.splitlines()[:-1], ["[35 / 46] Lib", "[42 / 48] Lib"])

    def test_nothing_is_saved_twice(self):
        self.store()
        self.assertEqual(self.build(READ, HIT)[0], 0)
        self.assertFalse(self.saved())
        for others in ("false", ""):  # it is there under exactly this name
            self.assertIn(", not saved\n", self.build(dict(READ, CORE_CACHE_SAVE=others))[1])
        self.assertFalse(self.saved())

    def test_a_compiler_that_names_no_job_is_said(self):
        self.assertIn("::warning title=CORE_CACHE::map: the compiler named no job", self.build(READ, "[1 / 1]\n")[1])
        self.assertFalse(self.saved())

    def test_main_reads_no_store(self):
        for env in (dict(READ, CORE_CACHE_READ="false"), dict(READ, CORE_CACHE_READ="false", CORE_CACHE_FOUND="")):
            self.store()
            code, log = self.build(env)
            self.assertEqual((code, self.seen.pop()[1]), (0, False))
            self.assertIn("started empty, to be saved", log)
            self.assertTrue(self.saved())
            shutil.rmtree(self.folder)
            os.remove(self.output)

    def test_a_store_that_did_not_arrive_whole_is_thrown_away(self):
        # The action only warns then, and its step is green: it names no store (second check, M2).
        self.store()
        code, log = self.build(dict(READ, CORE_CACHE_FOUND=""))
        self.assertEqual((code, self.seen), (0, [(core_cache.options(self.folder), False, False)]))
        self.assertIn("started empty, to be saved", log)

    def test_without_an_end_of_the_loading_there_is_no_store(self):
        # Stopped by its time limit, the loading may still write into the folder while the build runs.
        for ended in ("failure", "cancelled", "skipped", None):
            env = {name: value for name, value in dict(READ, CORE_CACHE_LOADED=ended).items() if value}
            for status in (0, 1):
                code, log = self.build(env, second=status)
                self.assertEqual((code, self.seen.pop()[0], self.seen), (status, [], []))
                self.assertIn(f"loading it ended with {ended or 'nothing'}, built without it", log)
        self.assertFalse(self.saved())

    def test_a_store_that_grew_too_large_is_not_read_again(self):
        self.store()
        with mock.patch.object(core_cache, "LIMIT_MB", 3):
            self.assertIn("3 MB, read, to be saved", self.build(READ)[1])
        os.remove(self.output)
        with mock.patch.object(core_cache, "LIMIT_MB", 2):
            self.assertIn("0 MB, started empty, to be saved", self.build(READ)[1])
            self.assertTrue(self.saved())

    def test_the_store_of_exactly_these_sources_is_read_at_any_size(self):
        # Z799: thrown away for its size, it was built again at every push, and nothing smaller was saved under a name that exists.
        with mock.patch.object(core_cache, "LIMIT_MB", 2):
            for others in ("false", ""):
                self.store()
                log = self.build(dict(READ, CORE_CACHE_SAVE=others), HIT)[1]
                self.assertRegex(log, r"1 of 1 compile jobs from the cache, \d+ s, 3 MB, read, not saved")
                shutil.rmtree(self.folder)
            for env in (dict(READ, CORE_CACHE_READ="false"), dict(READ, CORE_CACHE_FOUND="")):  # on main, or arrived in half: never
                self.store()
                self.assertIn("started empty", self.build(dict(env, CORE_CACHE_SAVE="false"))[1])
                shutil.rmtree(self.folder)

    def test_a_store_has_room_for_a_change_of_the_core(self):
        self.assertGreater(core_cache.LIMIT_MB, LARGEST)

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
        # It writes into the build folder all the time, in a process group of its own as Swift's compilers (second check, M1).
        helper = (f"import os, time\nfor n in range(30):\n    os.makedirs({self.built!r}, exist_ok=True)\n"
                  f"    open(os.path.join({self.built!r}, str(n)), 'w').close()\n    time.sleep(0.1)\nopen({alive!r}, 'w')")
        script = f"import subprocess, sys, time; subprocess.Popen([sys.executable, '-c', {helper!r}], process_group=0); time.sleep(60)"
        code, log = self.build(READ, script=script, seconds=1)
        self.assertEqual(self.seen[1], ([], False, False))  # nothing is left, and nothing comes back
        self.assertEqual((code, len(self.seen)), (0, 2))
        self.assertIn("took longer than 1 s", log)
        time.sleep(3)
        self.assertFalse(os.path.exists(alive))

    def test_a_build_that_ends_at_the_last_moment_counts_as_stopped(self):
        self.store()
        with mock.patch.object(core_cache.Quiet, "__call__", lambda run, command: setattr(run, "late", True) or 0):
            code, log = self.build(READ, second=1)
        self.assertEqual((code, self.seen[1:]), (1, [([], False, False)]))
        self.assertIn("took longer than 60 s", log)

    def test_the_errors_of_the_compiler_stay_in_the_log(self):
        self.store()
        error = "\x1b[1m/a/lib.swift:3:1: \x1b[0m\x1b[0;1;31merror: \x1b[0m\x1b[1mcannot convert value\n"
        self.assertIn(error, self.build(READ, HIT + error, status=1)[1])

    def test_a_red_program_is_red(self):
        # The second of the six programs of "core", in the build with the store and then in the one that decides.
        ran = []

        def swift(command):
            ran.append(command)
            return 3 if "AlbumistStoreTests-test-runner" in command else 0
        with contextlib.redirect_stdout(io.StringIO()), mock.patch.object(core_cache, "BUILD_FOLDER", self.built), \
             mock.patch.object(core_cache.Quiet, "__call__", lambda run, command: swift(command)):
            self.assertEqual(core_cache.build("core", self.folder, swift, env=READ), 3)
        self.assertEqual([len(command) for command in ran], [14, 14, 4, 4])

    def test_only_a_named_folder_turns_it_on(self):
        for folder, wanted in (("", ["core_parts", "map"]), ("/tmp/core-cache", ["core_cache", "map", "/tmp/core-cache"])):
            with mock.patch.dict(os.environ, CORE_CACHE=folder), \
                 mock.patch.object(core_parts, "build", lambda part: ["core_parts", part]), \
                 mock.patch.object(core_cache, "build", lambda part, where: ["core_cache", part, where]):
                self.assertEqual(core_cache.main(["build", "map"]), wanted)
        with contextlib.redirect_stderr(io.StringIO()):
            for wrong in ([], ["build"], ["build", "nothing"], ["key", ""]):
                self.assertEqual(core_cache.main(wrong), 2)


class WorkflowTests(unittest.TestCase):
    """The owner's rule: only the tests on Linux, never the app (CacheTests in test_workflows.py looks at every other job)."""

    def setUp(self):
        self.job = yaml.safe_load(tw.read(os.path.join(tw.ROOT, ".github", "workflows", "ci.yml")))["jobs"]["core-linux-part"]

    def test_who_has_a_store(self):
        for event in ("pull_request", "push", "workflow_dispatch", "schedule", "workflow_run"):
            for release in (False, True):  # True: a TestFlight run
                folder = tw.gh_expr(self.job["env"]["CORE_CACHE"], {"github": {"event_name": event}, "inputs": {"release": release}})
                self.assertEqual(folder, "/tmp/core-cache" if event in ("pull_request", "push") and not release else "", (event, release))

    def test_the_steps(self):
        steps = [step.get("name", step.get("uses", "")) for step in self.job["steps"]]
        of = {step.get("name"): step for step in self.job["steps"]}
        label, load, build, save = (of[n] for n in ("Download the compile cache, its name", "Download the compile cache",
                                                    "Build the core and its tests", "Upload the compile cache"))
        at = steps.index(label["name"])
        self.assertEqual(steps[at:at + 5], [step["name"] for step in (label, load, build, save)] + ["Build and test"])
        self.assertIn(" zstd", of["Install SQLite headers"]["run"])
        self.assertIn('core_cache.py key "$PART"', label["run"])
        for step in (label, load, save):
            # Neither a missing store nor GitHub's service for it can make the tests red.
            self.assertTrue(step["continue-on-error"])
            self.assertTrue(earlier_attempts.is_machinery(step["name"]))
        for step in (label, load):
            self.assertIn("env.CORE_CACHE != ''", step["if"])
        self.assertEqual((load["timeout-minutes"], save["timeout-minutes"]), (2, 3))
        name = {"path": "${{ env.CORE_CACHE }}", "key": "${{ steps.cache.outputs.key }}"}
        self.assertEqual(load["with"], dict(name, **{"restore-keys": "${{ steps.cache.outputs.prefix }}",
                                                     "lookup-only": "${{ github.event_name != 'pull_request' }}"}))
        self.assertEqual((save["if"], save["with"]), ("${{ steps.build.outputs.save == 'true' }}", name))
        self.assertEqual(build["env"], {"CORE_CACHE_READ": "${{ github.event_name == 'pull_request' }}",
                                        "CORE_CACHE_LOADED": "${{ steps.restored.outcome }}",
                                        "CORE_CACHE_FOUND": "${{ steps.restored.outputs.cache-matched-key }}",
                                        "CORE_CACHE_SAVE": "${{ steps.restored.outputs.cache-hit != 'true' }}"})
        self.assertEqual([of[n].get("id") for n in (label["name"], load["name"], build["name"])], ["cache", "restored", "build"])
        # Only a build that hangs is stopped, and the one without the store has room after it.
        self.assertGreater(core_cache.SECONDS, 1.1 * SLOWEST)
        self.assertGreater(build["timeout-minutes"] * 60, core_cache.SECONDS + 1.1 * SLOWEST)


if __name__ == "__main__":
    unittest.main()
