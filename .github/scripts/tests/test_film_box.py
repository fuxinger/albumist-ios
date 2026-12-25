"""The film box (film_box.py, mac-proof.yml, mode filmbox; A164, 22.12.2026): a small app with only the trip film, for
recordings. Checked here on Linux, before a Mac builds it: every piece it cuts out of the app's files is found whole, its
sources are Swift's to read, the app's own project does not know it, and the recording leaves the Mac only encrypted.

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import json
import os
import re
import sys
import tempfile
import unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
import film_box  # noqa: E402


def read(path):
    with open(os.path.join(ROOT, path), encoding="utf-8") as f:
        return f.read()


class FilmBoxTests(unittest.TestCase):

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = os.path.realpath(folder.name)
        self.names = film_box.make(self.folder)
        with open(os.path.join(self.folder, "project.yml"), encoding="utf-8") as f:
            self.project = json.load(f)

    def made(self, name):
        with open(os.path.join(self.folder, "Sources", name), encoding="utf-8") as f:
            return f.read()

    def test_the_pieces_are_the_apps_own_and_whole(self):
        pieces = self.made("FilmBoxPieces.swift")
        for path, _, firsts in film_box.PIECES:
            for first in firsts:
                with self.subTest(piece=first.strip()):
                    body, line = film_box.cut(read(path), first, path)
                    self.assertIn(body, read(path))
                    self.assertIn(body, pieces)
                    self.assertEqual(body.count("{"), body.count("}"))
                    self.assertEqual(read(path).split("\n")[line - 1], first)

    def test_a_piece_that_is_gone_or_there_twice_stops_the_box_with_its_name(self):
        for text in ("struct Other {\n}\n", "struct FreeFilm {\n}\nstruct FreeFilm {\n}\n", "struct FreeFilm {\n"):
            with self.subTest(text=text), self.assertRaises(SystemExit) as stopped:
                film_box.cut(text, "struct FreeFilm {", "A.swift")
            self.assertIn("struct FreeFilm", str(stopped.exception))

    def test_the_probe_is_the_mac_proofs_own_without_xctest(self):
        self.assertIn("FilmProofTests+Combined.swift", self.names)
        for name in self.names:
            text = self.made(name)
            with self.subTest(file=name):
                self.assertNotRegex(text, r"(?m)^(import XCTest|@testable import|import Testing|import AlbumistTestSupport)")
        combined = self.made("FilmProofTests+Combined.swift")
        original = read("App/AlbumistTests/FilmProof/FilmProofTests+Combined.swift")
        self.assertEqual(combined.split("\n")[8:], original.split("\n")[7:])
        self.assertTrue(combined.startswith(f'#sourceLocation(file: "{ROOT}/App/AlbumistTests/FilmProof/FilmProofTests+Combined.swift", line: 1)\n'))
        # What the probes ask of XCTest has a stand-in.
        stand_ins = read(".github/film-box/FilmBoxStandIns.swift")
        for name in self.names:
            for word in set(re.findall(r"\bXCT\w+", re.sub(r"//[^\n]*", "", self.made(name)))):
                with self.subTest(file=name, word=word):
                    self.assertRegex(stand_ins, rf"(func|class|struct) {word}\b")
        self.assertIn("func testGesamtfilmSatellit()", combined)
        self.assertIn("FilmProofTests().testGesamtfilmSatellit()", read(".github/film-box/FilmBoxApp.swift"))

    def test_the_project_holds_only_the_film_and_every_path_exists(self):
        target = self.project["targets"]["FilmBox"]
        for source in target["sources"]:
            with self.subTest(path=source["path"]):
                self.assertTrue(os.path.exists(os.path.join(self.folder, source["path"])))
        self.assertEqual([d["product"] for d in target["dependencies"]], ["AlbumistCore", "AlbumistMap"])
        self.assertEqual(target["settings"]["base"]["PRODUCT_BUNDLE_IDENTIFIER"], "app.albumist.filmbox")
        # The app's project, and so every build and archive of the app, never names it.
        self.assertNotRegex(read("App/project.yml"), r"(?i)film-?box")
        for name in os.listdir(os.path.join(ROOT, ".github", "workflows")):
            if name != "mac-proof.yml":
                with self.subTest(workflow=name):
                    self.assertNotRegex(read(".github/workflows/" + name), r"(?i)film[-_]?box")

    def test_what_the_film_asks_of_the_apps_sound_has_a_stand_in(self):
        # E30-146: the film's sound stands in the film's folder; the audio session and the photo library do not.
        stand_ins = read(".github/film-box/FilmBoxStandIns.swift")
        sound = os.path.join(ROOT, film_box.FILM, "Sound")
        code = "".join(read(os.path.join(sound, name)) for name in os.listdir(sound) if "Sound/" + name not in film_box.LEFT_OUT)
        code = re.sub(r"//.*", "", code)
        for holder in ("LiveAudio", "FilmSoundListener"):
            names = set(re.findall(holder + r"\.(\w+)", code))
            self.assertTrue(names, holder)
            body = stand_ins.split("enum " + holder + " {", 1)[1].split("\n}", 1)[0]
            for name in names:
                with self.subTest(name=f"{holder}.{name}"):
                    self.assertRegex(body, rf"(?:func|let|var) {name}\b")

    def test_app_and_box_ship_the_film_s_own_depth_model_with_its_license(self):
        import hashlib
        import yaml
        maker = read(film_box.FILM + "/FilmSwingMaker.swift")
        name = re.search(r'static let modelName = "(\w+)"', maker).group(1)
        self.assertEqual(film_box.MODEL, f"App/Models/{name}.mlpackage")
        app = yaml.safe_load(read("App/project.yml"))["targets"]["Albumist"]
        entries = {source["path"]: source for source in app["sources"]}
        # Compiled as one package, not copied file by file, and no code made for it (it would not pass strict concurrency).
        for sources, path, settings in (
            (entries, f"Models/{name}.mlpackage", app["settings"]["base"]),
            ({s["path"]: s for s in self.project["targets"]["FilmBox"]["sources"]}, os.path.relpath(os.path.join(ROOT, film_box.MODEL), self.folder),
             self.project["targets"]["FilmBox"]["settings"]["base"]),
        ):
            with self.subTest(path=path):
                self.assertEqual((sources[path]["type"], sources[path]["buildPhase"]), ("file", "sources"))
                self.assertEqual(settings["COREML_CODEGEN_LANGUAGE"], "None")
        self.assertEqual(entries["Models/LICENSE-DepthAnythingV2.txt"]["buildPhase"], "resources")
        self.assertIn("Version 2.0, January 2004", read("App/Models/LICENSE-DepthAnythingV2.txt"))
        # Apple's files as they are on huggingface.co/apple/coreml-depth-anything-v2-small, revision
        # cfef6f6f2a70783dedc0bfae40cecbc2052285d3 (compared on 22 photos of our own on Linux, 22.12.2026).
        expected = {
            "Manifest.json": "70e469c0359c89851bde4cdc1d89bf13fa06d4fccd8907b9b5f744e548ecaadf",
            "Data/com.apple.CoreML/model.mlmodel": "ee53b8f7e1682a66857b5a3d54cf04a97d89a98cf7b5979b5d726aaf9c24ad70",
            "Data/com.apple.CoreML/weights/weight.bin": "3e9bcccc9e35ae6f9759551f481a3b77226510bd74536e059ee9780dda618381",
        }
        folder = os.path.join(ROOT, film_box.MODEL)
        found = {}
        for at, _, files in os.walk(folder):
            for file in files:
                path = os.path.join(at, file)
                with open(path, "rb") as f:
                    found[os.path.relpath(path, folder)] = hashlib.sha256(f.read()).hexdigest()
        self.assertEqual(found, expected)

    def test_the_recording_leaves_the_mac_only_encrypted_and_without_apples_values(self):
        import yaml
        job = yaml.safe_load(read(".github/workflows/mac-proof.yml"))["jobs"]["film-box"]
        self.assertEqual(job["if"], "${{ !cancelled() && inputs.mode == 'filmbox' }}")
        self.assertNotIn("permissions", job)
        steps = {step.get("name", ""): step for step in job["steps"]}
        seal = steps["Encrypt the recording and the marks"]["run"]
        self.assertIn("openssl pkeyutl -encrypt -pubin -inkey .github/station-proof-key.pem", seal)
        self.assertEqual(re.findall(r'-out "\$OUT/([^"]+)"', seal), ["$2.enc", "$2.key.enc"])
        keep = steps["Keep them as a short-lived attachment of this run"]["with"]
        self.assertEqual((keep["path"], keep["retention-days"]), ("${{ runner.temp }}/proof-out", 5))
        for name, step in steps.items():
            for line in step.get("run", "").replace("\\\n", " ").splitlines():
                if re.search(r"\b(grep -E|tail)\b.*film-log\.txt", line) and "> marks.txt" not in line:
                    with self.subTest(step=name, line=line.strip()):
                        self.assertIn(" apple=", line)

    def test_every_mode_makes_the_small_iphone(self):
        """No Mac has the small iPhone: the film box looked for it among the ready ones and ended after 40 seconds (run 51519692826)."""
        import yaml
        jobs = yaml.safe_load(read(".github/workflows/mac-proof.yml"))["jobs"]
        for job, name in (("proof", "Pick simulator"), ("film-box", "Choose the simulator")):
            with self.subTest(job=job):
                run = next(step["run"] for step in jobs[job]["steps"] if step.get("name") == name)
                self.assertRegex(run, r'if \[ "\$ROLE" = small \]; then(\n\s*#.*)?\n\s*UDID=\$\(python3 \.github/scripts/ui_tests\.py pick --device se\)')


if __name__ == "__main__":
    unittest.main()
