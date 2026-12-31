"""The film box (film_box.py, mac-proof.yml, mode filmbox; A164, 22.12.2026): a small app with only the trip film, for
recordings. Checked here on Linux, before a Mac builds it: every piece it cuts out of the app's files is found whole, its
sources are Swift's to read, the app's own project does not know it, and the recording leaves the Mac only encrypted.

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import glob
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


def bare(path):
    """A Swift file's code: no comments, and of its strings only what stands in `\\(…)`."""
    with open(path, encoding="utf-8") as f:
        text = re.sub(r"/\*.*?\*/", "", f.read(), flags=re.S)
    inside = re.sub(r'"(?:\\.|[^"\\\n])*"', lambda m: " ".join(re.findall(r"\\\(([^)]*)\)", m[0])), text)
    return re.sub(r"//[^\n]*", "", inside)


def missing(box, package, app):
    """What the box's files use of the app without having it, each (file, name): the app's types, what the app adds to other types, and
    what its stand-ins lack of the types they stand in for."""
    kind = r"(?:class|struct|enum|actor|protocol|typealias|associatedtype)"
    here = list(box.values()) + list(package.values())
    types = {name for text in here for name in re.findall(rf"\b{kind}\s+(\w+)", text)}
    members = {name for text in here for name in re.findall(r"\b(?:func|var|let|case)\s+(\w+)", text)}
    app_types, added, own = set(), set(), {}
    for text in app.values():
        app_types |= set(re.findall(rf"(?m)^(?:@\w+\s+)*(?:(?:nonisolated|final|public|indirect)\s+)*{kind}\s+(\w+)", text))
        for name, body in re.findall(r"(?ms)^(?:@MainActor |nonisolated )*extension (\w+)[^\n]*\n(.*?)^\}", text):
            new = set(re.findall(r"(?m)^    (?:(?:@\w+|static|nonisolated|mutating|final) )*(?:func|var|let) (\w+)", body))
            added |= new
            own.setdefault(name, set()).update(new)
    added -= members | {"disablesAnimations"}  # SwiftUI's own as well (`Transaction`)
    found = []
    for path, text in box.items():
        name = os.path.basename(path)
        found += [(name, word) for word in set(re.findall(r"\b[A-Z]\w+", text)) & app_types - types]
        found += [(name, word) for word in set(re.findall(r"\.(\w+)", text)) & added]
        # What a type calls of itself without a dot, though the file that adds it is not in the box (`tellFlight()`).
        of = set(re.findall(rf"(?m)^(?:@?\w+ )*(?:{kind}|extension) (\w+)", text))
        asks = set(re.findall(r"(?<![.\w])(?<!func )(\w+)\(", text))
        found += [(name, word) for word in asks & set().union(*(own.get(t, set()) for t in of)) - members]
    stand_ins = next(text for path, text in box.items() if path.endswith("FilmBoxStandIns.swift"))
    for name, body in re.findall(r"(?ms)^(?:final )?(?:class|enum) (\w+) \{\n(.*?)^\}", stand_ins):
        has = set(re.findall(r"\b(?:func|var|let|case|struct|enum) (\w+)", body))
        for path, text in box.items():
            used = set(re.findall(rf"\b{name}(?:\.shared)?\.(\w+)", text)) - {"shared", "self"}
            found += [(os.path.basename(path), f"{name}.{word}") for word in used - has]
    return sorted(found)


def hidden(files):
    """What a file uses of a type from another file though it is private there, each (file, Type.name). Only the Mac builds the film box, and it
    stopped there after 13 minutes: `AddressSpace.list()` had become private (#319, run 52751796696, 30.12.2026)."""
    kept, open_ = {}, set()
    for path, text in files.items():
        names = set(re.findall(r"(?m)^(?:@?\w+ )*(?:class|struct|enum|actor|extension) (\w+)", text))
        for line in re.findall(r"(?m)^ {4}(\S[^\n]*)", text):
            found = re.match(r"((?:@\w+ |\w+(?:\(set\))? )*?)(?:func|var|let|case) (\w+)", line)
            if not found:
                continue
            for name in names:
                if re.search(r"\b(?:private|fileprivate) ", found[1]):
                    kept.setdefault((name, found[2]), set()).add(path)
                else:
                    open_.add((name, found[2]))
    return sorted((os.path.basename(path), f"{name}.{word}") for path, text in files.items()
                  for name, word in set(re.findall(r"\b([A-Z]\w+)\.(\w+)", text))
                  if (name, word) in kept and (name, word) not in open_ and path not in kept[name, word])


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

    def test_the_box_has_every_name_of_the_app_it_uses(self):
        # Run 52264650117 (28.12.2026): the film had come to use three names of the app that the box did not have. It could not be
        # built for four days, and only a Mac said so, after nine minutes.
        box = self.swift()
        package = {p: bare(p) for p in glob.glob(os.path.join(ROOT, "Sources", "Albumist*", "**", "*.swift"), recursive=True)}
        app = {p: bare(p) for p in glob.glob(os.path.join(ROOT, "App", "Albumist", "**", "*.swift"), recursive=True) if p not in box}
        self.assertGreater(len(box), 90)
        self.assertGreater(len(app), 200)
        self.assertEqual(missing(box, package, app), [])
        # It sees what was missing then.
        stand_ins = os.path.join(ROOT, ".github", "film-box", "FilmBoxStandIns.swift")
        pieces = os.path.join(self.folder, "Sources", "FilmBoxPieces.swift")
        without = {**box, stand_ins: box[stand_ins].replace("enum EarthRenderer", "enum A").replace("func film(appears", "func a("),
                   pieces: box[pieces].replace("var bytesInMemory", "var a")}
        self.assertEqual({name for _, name in missing(without, package, app)}, {"EarthRenderer", "AppStateReporter.film", "bytesInMemory"})
        # And what a type calls of itself: run 52790934022 (30.12.2026) stopped after 12 minutes at `tellFlight()`, whose file was not in the box.
        exact = os.path.join(ROOT, "App", "Albumist", "OwnWorld", "OwnWorld+Exact.swift")
        less = {p: text for p, text in box.items() if p != exact}
        self.assertIn(("OwnWorld.swift", "tellFlight"), missing(less, package, {**app, exact: box[exact]}))
        # And nothing it uses is private where it is written.
        self.assertEqual(hidden({**box, **package}), [])
        welt = os.path.join(ROOT, ".github", "film-box", "FilmBoxWelt.swift")
        self.assertEqual(hidden({**box, **package, welt: box[welt] + "\nlet a = AddressSpace.list()"}), [("FilmBoxWelt.swift", "AddressSpace.list")])

    def swift(self):
        """Every Swift file the box compiles, without its comments and strings."""
        files = []
        for source in self.project["targets"]["FilmBox"]["sources"]:
            path = os.path.normpath(os.path.join(self.folder, source["path"]))
            left_out = {os.path.join(path, name) for name in source.get("excludes", [])}
            found = [path] if os.path.isfile(path) else glob.glob(os.path.join(path, "**", "*.swift"), recursive=True)
            files += [p for p in found if p.endswith(".swift") and p not in left_out]
        return {p: bare(p) for p in files}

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
        self.assertEqual(job["if"], "${{ !cancelled() && inputs.mode == 'filmbox' && "
                                    "(inputs.waits == 'true' || needs.places.outputs.film == 'success') }}")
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
