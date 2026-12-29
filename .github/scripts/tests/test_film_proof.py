"""The trip film's probes (App/AlbumistTests/FilmProof): films with free photos (FOTOS.md) that the Mac proof plays and,
in its mode film, records (mac-proof.yml). They are in the app's unit test bundle, which CI (ci.yml), the UI runs
(ui.yml), the night (nightly.yml), the sanitizer (sanitize.yml) and TestFlight run whole (`xcodebuild test`, scheme
Albumist). There each one skips itself, as it plays minutes of film and records nothing: a probe runs only where
ALBUMIST_FILM_PROOF is "1", and only mac-proof.yml sets it (TEST_RUNNER_ALBUMIST_FILM_PROOF; xcodebuild hands the
TEST_RUNNER_ variables to the tests without the prefix, as with ALBUMIST_RELEASE_SMOKE in testflight.yml).

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import glob
import os
import re
import subprocess
import tempfile
import unittest

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")
FOLDER = os.path.join(ROOT, "App", "AlbumistTests", "FilmProof")
VARIABLE = "ALBUMIST_FILM_PROOF"
GUARD = "try FilmProofGate.require()"
SUITE_GATE = ".enabled(if: FilmProofGate.isOn)"
TYPE = re.compile(r"^(?:(?:public|private|fileprivate|internal|final) )*(?:struct|class|enum|actor|extension) \w+")


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


def ungated(source):
    """What of one Swift file of the probes would run outside the Mac proof: an XCTest method `test…()` whose first
    statement is not the gate (`FilmProofGate.require`), and, in a file with Swift Testing's `@Test`, a test at the top
    level or a type without the gate's trait on its `@Suite`."""
    found = []
    for match in re.finditer(r"\n *func (test\w*)\([^)]*\)[^{\n]*\{\n([^\n]*)", source):
        if match.group(2).strip() != GUARD:
            found.append(match.group(1))
    if "@Test" not in source:
        return found
    lines = source.splitlines()
    for number, line in enumerate(lines):
        if line.startswith("@Test"):
            found.append(f"@Test at the top level (line {number + 1})")
        if not TYPE.match(line):
            continue
        attributes = []
        for before in reversed(lines[:number]):
            if not before.startswith("@"):
                break
            attributes.append(before)
        if not any(a.startswith("@Suite(") and SUITE_GATE in a for a in attributes):
            found.append(line.strip())
    return found


def unscrubbed(run):
    """The lines of a step's script that print from the proof's log without leaving out Apple's camera values (a line
    that only finds line numbers in it, `cut -d: -f1`, prints none of it)."""
    found = []
    for line in run.replace("\\\n", " ").splitlines():
        printing = re.search(r"\b(grep|tail|sed -n)\b", line) and "cut -d: -f1" not in line
        if "proof-log.txt" in line and printing and ">" not in line.split("proof-log.txt")[0] and " apple=" not in line:
            found.append(line.strip())
    return found


SAVES_PHOTOS = re.compile(r"\bDemoLibrary\.(?:save|shared\.seed)\(|\bPHPhotoLibrary\.shared\(\)\.performChanges\b")
ASKS_FOR_ACCESS = re.compile(r"try #require\((?:PHPhotoLibrary\.authorizationStatus\(for: \.readWrite\)|access) == \.authorized\b")


def waits_for_photo_access(source):
    """Whether one Swift file of the app's tests puts photos into Photos and nowhere requires the access first. Without it
    Photos asks, nobody answers, and the test stands until the time limit (Z756: 41 Mac minutes, run 52419525810)."""
    code = re.sub(r"(?m)^\s*//.*$", "", source)
    return bool(SAVES_PHOTOS.search(code)) and not ASKS_FOR_ACCESS.search(code)


def setters(paths):
    """The files among `paths` that name the variable (a workflow or script that would let the probes run)."""
    return [path for path in paths if VARIABLE in read(path)]


class PhotoAccessTests(unittest.TestCase):
    """Z756: only the Mac proof's mode film gives the app photo access; in every other mode a test that needs it ends at once."""

    def test_every_test_that_saves_photos_requires_the_access(self):
        sources = sorted(glob.glob(os.path.join(ROOT, "App", "AlbumistTests", "**", "*.swift"), recursive=True))
        saving = [path for path in sources if SAVES_PHOTOS.search(read(path))]
        self.assertGreaterEqual(len(saving), 4)
        self.assertEqual([os.path.basename(path) for path in saving if waits_for_photo_access(read(path))], [])

    def test_a_probe_without_the_question_is_found(self):
        probe = "    static func pages() async throws {\n        try await DemoLibrary.save(items)\n    }\n"
        asks = "        try #require(PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized, \"why\")\n"
        self.assertTrue(waits_for_photo_access(probe))
        self.assertTrue(waits_for_photo_access("//" + asks + probe))
        self.assertFalse(waits_for_photo_access(asks + probe))
        self.assertTrue(waits_for_photo_access("try await PHPhotoLibrary.shared().performChanges {"))
        self.assertFalse(waits_for_photo_access("/// The photos made (`DemoLibrary.save`)\n"))


class FilmProofOnlyInTheMacProofTests(unittest.TestCase):

    def test_every_probe_skips_itself_outside_the_mac_proof(self):
        sources = sorted(glob.glob(os.path.join(FOLDER, "*.swift")))
        self.assertGreaterEqual(len(sources), 4)
        tests = 0
        for path in sources:
            source = read(path)
            tests += len(re.findall(r"\n *func test\w*\(", source)) + source.count("@Test")
            with self.subTest(file=os.path.basename(path)):
                self.assertEqual(ungated(source), [])
        # The 29 recorded films and probes, and the two checks of Apple's logo (P31) beside them.
        self.assertGreaterEqual(tests, 31)

    def test_the_gate_reads_the_variable_the_mac_proof_sets(self):
        gate = read(os.path.join(FOLDER, "FilmProofGate.swift"))
        self.assertIn(f'environment["{VARIABLE}"] == "1"', gate)
        self.assertIn("throw XCTSkip(", gate)
        proof = read(os.path.join(ROOT, ".github", "workflows", "mac-proof.yml"))
        job = proof.split("\n  proof:\n", 1)[1].split("\n  ui-proof:\n", 1)[0]
        head = job.split("\n    steps:\n", 1)[0] + "\n"
        self.assertRegex(head, rf"\n    env:\n(?:      [^\n]*\n)*      TEST_RUNNER_{VARIABLE}: '1'\n")

    def test_no_other_workflow_or_script_lets_them_run(self):
        paths = glob.glob(os.path.join(ROOT, ".github", "workflows", "*.yml"))
        paths += glob.glob(os.path.join(ROOT, ".github", "scripts", "*.py"))
        paths += glob.glob(os.path.join(ROOT, ".github", "actions", "*", "action.yml"))
        self.assertGreater(len(paths), 20)
        self.assertEqual([os.path.basename(p) for p in setters(paths)], ["mac-proof.yml"])
        # The app's own code never reads it: only the tests do.
        for path in glob.glob(os.path.join(ROOT, "App", "Albumist", "**", "*.swift"), recursive=True):
            with self.subTest(file=os.path.relpath(path, ROOT)):
                self.assertNotIn(VARIABLE, read(path))

    def test_red_cases_are_found(self):
        # An XCTest probe without the gate, and one with something before it.
        bare = "final class P: XCTestCase {\n    func testFilm() async throws {\n        try await play()\n    }\n}\n"
        late = "final class P: XCTestCase {\n    func testFilm() async throws {\n        let a = 1\n        " + GUARD + "\n    }\n}\n"
        gated = "final class P: XCTestCase {\n    func testFilm() async throws {\n        " + GUARD + "\n    }\n}\n"
        self.assertEqual(ungated("\n" + bare), ["testFilm"])
        self.assertEqual(ungated("\n" + late), ["testFilm"])
        self.assertEqual(ungated("\n" + gated), [])
        # A Swift Testing suite without the trait, a second type without it, and a test at the top level.
        suite = '@MainActor\n@Suite("Logo", ' + SUITE_GATE + ')\nstruct A {\n    @Test func a() {}\n}\n'
        self.assertEqual(ungated(suite), [])
        self.assertEqual(ungated('@MainActor\n@Suite("Logo")\nstruct A {\n    @Test func a() {}\n}\n'), ["struct A {"])
        self.assertEqual(ungated(suite + "struct B {\n    @Test func b() {}\n}\n"), ["struct B {"])
        self.assertEqual(ungated(suite + "@Test func c() {}\n"), ["@Test at the top level (line 6)"])
        # A workflow that sets the variable is named.
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "ci.yml")
            with open(path, "w", encoding="utf-8") as f:
                f.write(f"env:\n  TEST_RUNNER_{VARIABLE}: '1'\n")
            self.assertEqual(setters([path]), [path])


class MacProofFilmModeTests(unittest.TestCase):
    """mac-proof.yml, mode film (film review 4.12.2026): the probes recorded on the simulator. Fuchs' decision 12 of
    that day: the recording and the marks (they hold Apple's camera values, " apple=…") leave the Mac only encrypted,
    as an attachment GitHub deletes after five days, never in the branch; the public log and a red proof's Kurzbefund
    are without Apple's values. Modes unit and ui stay as they were."""

    FILM_STEPS = ("Build, record and run the proof", "Trim and compress the recording", "Encrypt the recording and the marks",
                  "Keep them as a short-lived attachment of this run")

    def setUp(self):
        import yaml
        self.text = read(os.path.join(ROOT, ".github", "workflows", "mac-proof.yml"))
        self.data = yaml.safe_load(self.text)
        self.steps = {step.get("name", ""): step for step in self.data["jobs"]["proof"]["steps"]}

    def test_the_recording_runs_only_in_mode_film(self):
        for name in self.FILM_STEPS:
            with self.subTest(step=name):
                self.assertIn("inputs.mode == 'film'", self.steps[name]["if"])
        self.assertEqual(self.steps["Build and run the proof"]["if"], "${{ inputs.mode != 'film' }}")
        self.assertEqual(self.data["jobs"]["proof"]["if"],
                         "${{ !cancelled() && (inputs.mode || 'unit') != 'ui' && inputs.mode != 'filmbox' && inputs.mode != 'keychain' "
                         "&& inputs.mode != 'archive' && inputs.mode != 'test-archive' }}")
        self.assertEqual(self.data["jobs"]["ui-proof"]["if"], "${{ !cancelled() && inputs.mode == 'ui' }}")
        self.assertEqual(self.data["jobs"]["proof"]["timeout-minutes"], 
                         "${{ inputs.mode == 'film' && 120 || inputs.fetch_runtime == 'true' && 60 || inputs.german == 'false' && 25 || 40 }}")
        record = self.steps["Build, record and run the proof"]["run"]
        self.assertIn('xcrun simctl io "$UDID" recordVideo', record)
        self.assertIn("-testLanguage de -testRegion DE", record)

    def test_it_leaves_the_mac_only_encrypted_and_short_lived(self):
        self.assertEqual(self.data["permissions"], {"contents": "read"})
        for word in ("git push", "git commit", "git add", "contents: write"):
            with self.subTest(word=word):
                self.assertNotIn(word, self.text)
        seal = self.steps["Encrypt the recording and the marks"]["run"]
        self.assertIn("openssl pkeyutl -encrypt -pubin -inkey .github/station-proof-key.pem", seal)
        self.assertIn('OUT="$RUNNER_TEMP/proof-out"', seal)
        self.assertIn("rm -f station.mov station.mp4 marks.txt", seal)
        # Only sealed files are written where the attachment is taken from.
        writes = re.findall(r'-out "\$OUT/([^"]+)"', seal)
        self.assertEqual(writes, ["$2.enc", "$2.key.enc"])
        keep = self.steps["Keep them as a short-lived attachment of this run"]
        self.assertEqual(keep["with"]["path"], "${{ runner.temp }}/proof-out")
        self.assertEqual(keep["with"]["retention-days"], 5)
        key = read(os.path.join(ROOT, ".github", "station-proof-key.pem"))
        self.assertTrue(key.startswith("-----BEGIN PUBLIC KEY-----\n"))
        self.assertNotIn("PRIVATE", key)

    def test_the_mac_does_not_encode_a_recording_it_can_pass_on(self):
        """22.12.2026: ffmpeg's installation and the encoding took 9 of 25 Mac minutes (run 50904982543)."""
        run = self.steps["Trim and compress the recording"]["run"]
        with tempfile.TemporaryDirectory() as folder:
            for name, body in (("stat", 'echo "$FAKE_BYTES"'), ("ffmpeg", 'echo small > station.mp4'), ("ffprobe", "echo probe"),
                               ("brew", "exit 1")):
                path = os.path.join(folder, name)
                with open(path, "w", encoding="utf-8") as tool:
                    tool.write("#!/bin/bash\n" + body + "\n")
                os.chmod(path, 0o755)
            for size, kept in ((400_000_000, "recording"), (1_500_000_001, "small")):
                with self.subTest(size=size), open(os.path.join(folder, "station.mov"), "w", encoding="utf-8") as movie:
                    movie.write("recording\n")
                    movie.close()
                    env = {**os.environ, "PATH": folder + os.pathsep + os.environ["PATH"], "FAKE_BYTES": str(size)}
                    subprocess.run(["bash", "-e", "-c", run], cwd=folder, env=env, check=True, capture_output=True)
                    self.assertEqual(read(os.path.join(folder, "station.mp4")).strip(), kept)

    def test_the_public_log_is_without_apples_camera_values(self):
        for name in ("Build and run the proof", "Build, record and run the proof", "Minutes and result"):
            with self.subTest(step=name):
                self.assertEqual(unscrubbed(self.steps[name]["run"]), [])
        # Red case: the film's grep of the marks without the sed.
        record = self.steps["Build, record and run the proof"]["run"]
        bare = re.sub(r"\\\n *\| sed -E 's/ apple=\[\^ \]\*//g' \| head -400", " | head -400", record, count=1)
        self.assertNotEqual(bare, record)
        self.assertEqual(len(unscrubbed(bare)), 1)
        self.assertEqual(self.steps["Upload Kurzbefund (only when red)"]["with"]["logs"], "proof-log-public.txt")
        names = list(self.steps)
        self.assertLess(names.index("Keep Apple's camera values out of the log"), names.index("Upload Kurzbefund (only when red)"))
        step = self.steps["Keep Apple's camera values out of the log"]
        self.assertEqual(step["if"], "always()")
        # The step's own script on a FILM_CAM line in the film's format (FilmPlayer: plan=…, apple=…, drawn=…).
        line = "STATION_PROOF FILM_CAM t=1.20 plan=43.09250,11.78080,2000,60.0,10.0 apple=43.09251,11.78079,1998,59.9,10.1 drawn=1"
        with tempfile.TemporaryDirectory() as folder:
            with open(os.path.join(folder, "proof-log.txt"), "w", encoding="utf-8") as f:
                f.write(line + "\nTest Suite 'All tests' passed\n")
            import subprocess
            done = subprocess.run(["bash", "-eo", "pipefail", "-c", step["run"]], cwd=folder, capture_output=True, text=True)
            self.assertEqual(done.returncode, 0, done.stderr)
            public = read(os.path.join(folder, "proof-log-public.txt"))
            self.assertNotIn("apple=", public)
            self.assertIn("FILM_CAM t=1.20 plan=43.09250,11.78080,2000,60.0,10.0 drawn=1", public)
            # The raw log stays for the sealed marks.
            self.assertIn("apple=43.09251", read(os.path.join(folder, "proof-log.txt")))
            # Red case: no log, no copy, no error.
            os.remove(os.path.join(folder, "proof-log.txt"))
            os.remove(os.path.join(folder, "proof-log-public.txt"))
            done = subprocess.run(["bash", "-eo", "pipefail", "-c", step["run"]], cwd=folder, capture_output=True, text=True)
            self.assertEqual(done.returncode, 0, done.stderr)
            self.assertFalse(os.path.exists(os.path.join(folder, "proof-log-public.txt")))

    def test_lanes_and_devices(self):
        inputs = self.data[True]["workflow_dispatch"]["inputs"]
        self.assertEqual((inputs["lane"]["default"], inputs["role"]["default"], inputs["mode"]["default"]), ("a", "default", "unit"))
        # GitHub takes up to 25 inputs (changelog 4.12.2025).
        self.assertLessEqual(len(inputs), 25)
        group = self.data["concurrency"]["group"]
        for part in ("inputs.mode", "inputs.only_testing", "inputs.role", "inputs.lane"):
            with self.subTest(part=part):
                self.assertIn(part, group)
        pick = self.steps["Pick simulator"]["run"]
        self.assertIn('if [ "$ROLE" = small ]; then', pick)
        self.assertIn("python3 .github/scripts/ui_tests.py pick --device se", pick)
        self.assertIn('pick_simulator.py --role "$ROLE"', pick)
        self.assertEqual(self.data["env"]["ROLE"], "${{ inputs.role || 'default' }}")
        # Inputs reach the scripts through env only (GitHub's hardening rule, as in mode ui, K7).
        for name, step in self.steps.items():
            with self.subTest(step=name):
                self.assertNotIn("inputs.", step.get("run", ""))


if __name__ == "__main__":
    unittest.main()
