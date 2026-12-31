#!/usr/bin/env python3
"""Makes the film box: a small Xcode project that holds only the trip film (A164, Fuchs 22.12.2026: "Kann man für den
Reise Film eine Ultra schnelle Strecke bauen?"), so a recording does not build the whole app and its tests.

Usage: python3 .github/scripts/film_box.py <folder>     then: cd <folder> && xcodegen generate

In the box: the app's film folder (App/Albumist/Map/World/Film) as it is, two files beside it, its depth model, the packages
AlbumistCore and AlbumistMap, the probes of App/AlbumistTests/FilmProof with their photos, and the PIECES the film uses of larger files of
the app, cut out of them here, so the box never shows another version than the app has. What a recording never uses has a
stand-in (.github/film-box). A piece that is not found stops the box with its name.

Only for recordings (mac-proof.yml, mode filmbox): no gate, never in an archive; App/project.yml does not know it.
"""
import glob
import json
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
APP = "App/Albumist/"
FILM = APP + "Map/World/Film"
# Read as they are.
WHOLE = [APP + "Map/World/FilmTexts.swift", APP + "Map/World/WorldMapDiagnostics.swift", APP + "Resources/Localizable.xcstrings",
         APP + "DesignSystem/PhotoLight/PhotoLightTexture.swift", APP + "Platform/ScreenAwake.swift",
         APP + "Platform/AddressSpace+Now.swift",
         APP + "Views/PhotoViewer/PhotoKitAnswer.swift",
         ".github/film-box/FilmBoxApp.swift", ".github/film-box/FilmBoxBook.swift", ".github/film-box/FilmBoxFilms.swift",
         ".github/film-box/FilmBoxLanden.swift", ".github/film-box/FilmBoxLook.swift", ".github/film-box/FilmBoxRoads.swift",
         ".github/film-box/FilmBoxStage.swift", ".github/film-box/FilmBoxStageWay.swift",
         ".github/film-box/FilmBoxStandIns.swift", ".github/film-box/FilmBoxWelt.swift",
         ".github/film-box/FilmBoxWeltAlbum.swift",
         # Our own landscape under the sample film (A244), without the page that loads it in the settings.
         APP + "OwnWorld/Core", APP + "OwnWorld/OwnWorld.swift", APP + "OwnWorld/OwnWorldView.swift", APP + "OwnWorld/OwnWorld+Film.swift",
         APP + "OwnWorld/OwnWorld+Exact.swift", APP + "OwnWorld/OwnWorldLandings.swift",
         APP + "OwnWorld/OwnWorldRequest.swift", APP + "OwnWorld/OwnWorldAlbum.swift"]
# The invented island in its place: the box never has the real one, whose maps are not in this repository.
ISLAND = ".github/film-box/insel"
# In the film's folder, but tied to the purchase and the app's screens: only its PIECES. The sound's listener reads the photo library:
# a stand-in (a recording has no sound).
LEFT_OUT = ["FilmStart.swift", "Sound/FilmSoundListener.swift"]
# (file, the type the piece stands in or None, the first line of each piece)
PIECES = [
    (FILM + "/FilmStart.swift", None, ["struct FilmRequest: Identifiable {", "struct FreeFilm {", "struct FilmWatching: Hashable {"]),
    (APP + "DesignSystem/Theme.swift", "enum Theme", ["    enum Spacing {"]),
    (APP + "DesignSystem/CoverLoader.swift", "enum CoverLoader",
     ["    nonisolated static func placement(imageSize: CGSize, focus: UnitPoint, filling size: CGSize) -> CGRect {"]),
    (APP + "Views/ThumbnailRequest.swift", "enum ThumbnailRequest",
     ["    static let sharpShare: CGFloat = 0.7", "    nonisolated static func isSharp(_ image: UIImage, for target: CGSize) -> Bool {"]),
    (APP + "Views/ThumbnailCache+Covers.swift", None, ["enum CoverFetch {", "extension UIImage {"]),
    (APP + "Map/World/WorldMapData.swift", "enum WorldMapText",
     ["    static func when(_ geometry: TripGeometry, short: Bool = false) -> String {", "    static func placeName(_ trip: MapTrip, _ index: Int) -> String {"]),
]
# The album's surfaces and the world's heights (A185).
BOOK = [APP + "Map/Resources/TravelBook" + name for name in ("Grain.jpg", "Heights.bin", "Leaves.jpg", "Paper.jpg", "Wood.jpg")]
# The photo swing's depth model, as App/project.yml has it.
MODEL = "App/Models/DepthAnythingV2SmallF16P6.mlpackage"
PROBES = "App/AlbumistTests/FilmProof"
# Other films, which bring the package's test helpers; the box plays one.
NOT_PROBES = ["FilmProofTests+BigTrip.swift", "FilmProofTests+Finale.swift"]
TEST_IMPORTS = re.compile(r"^(?:@testable import Albumist|import XCTest)$", re.M)


def read(path):
    with open(os.path.join(ROOT, path), encoding="utf-8") as f:
        return f.read()


def cut(text, first, path):
    """The declaration that begins with the line `first`, to the brace that closes it, and its line number."""
    lines = text.split("\n")
    places = [n for n, line in enumerate(lines) if line == first]
    if len(places) != 1:
        raise SystemExit(f"film_box: {path} has {len(places)} lines '{first.strip()}', expected one")
    start = places[0]
    if not first.endswith("{"):
        return first, start + 1
    indent = first[: len(first) - len(first.lstrip())]
    for end in range(start + 1, len(lines)):
        if lines[end] == indent + "}":
            return "\n".join(lines[start:end + 1]), start + 1
    raise SystemExit(f"film_box: {path}: '{first.strip()}' has no end")


def here(path, line):
    # The compiler names the app's own file, and #filePath finds the photos beside the probes.
    return f'#sourceLocation(file: "{os.path.join(ROOT, path)}", line: {line})\n'


def pieces():
    out = ["import SwiftUI", "import UIKit", "import AlbumistCore", "import AlbumistMap", ""]
    for path, holder, firsts in PIECES:
        text = read(path)
        if holder:
            out.append(holder + " {")
        for first in firsts:
            body, line = cut(text, first, path)
            out.append(here(path, line) + body + "\n#sourceLocation()")
        if holder:
            out.append("}")
    return "\n".join(out) + "\n"


def probe(path):
    return here(path, 1) + TEST_IMPORTS.sub("import Foundation", read(path))


def probes():
    paths = sorted(glob.glob(os.path.join(ROOT, PROBES, "FilmProof*.swift")))
    return [os.path.relpath(p, ROOT) for p in paths if os.path.basename(p) not in NOT_PROBES]


def project(folder):
    def rel(path):
        return os.path.relpath(os.path.join(ROOT, path), folder)

    settings = {"SWIFT_VERSION": "6.0", "SWIFT_STRICT_CONCURRENCY": "complete", "SWIFT_UPCOMING_FEATURE_EXISTENTIAL_ANY": True}
    target = {
        "type": "application", "platform": "iOS",
        "sources": [{"path": rel(FILM), "excludes": LEFT_OUT}, {"path": "Sources"}] + [{"path": rel(p)} for p in WHOLE]
        + [{"path": rel(p), "buildPhase": "resources"} for p in BOOK]
        + [{"path": rel(MODEL), "type": "file", "buildPhase": "sources"}, {"path": rel(ISLAND), "type": "folder", "buildPhase": "resources"}],
        "dependencies": [{"package": "AlbumistKit", "product": p} for p in ("AlbumistCore", "AlbumistMap")],
        "settings": {"base": {
            "PRODUCT_BUNDLE_IDENTIFIER": "app.albumist.filmbox", "TARGETED_DEVICE_FAMILY": "1", "GENERATE_INFOPLIST_FILE": True,
            "INFOPLIST_KEY_UILaunchScreen_Generation": True, "INFOPLIST_KEY_UIApplicationSceneManifest_Generation": True,
            "INFOPLIST_KEY_UISupportedInterfaceOrientations": "UIInterfaceOrientationPortrait",
            "ASSETCATALOG_COMPILER_APPICON_NAME": "", "SWIFT_EMIT_LOC_STRINGS": False, "ENABLE_PREVIEWS": False,
            # The sample film exists only in Fuchs' own builds (hidden-switches.json); the box is never shipped.
            "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "$(inherited) ALBUMIST_OWNER",
            "ENABLE_DEBUG_DYLIB": False, "DEBUG_INFORMATION_FORMAT": "dwarf", "COREML_CODEGEN_LANGUAGE": "None"}},
    }
    return {
        "name": "FilmBox",
        "options": {"bundleIdPrefix": "app.albumist", "deploymentTarget": {"iOS": "26.0"}, "developmentLanguage": "de"},
        "packages": {"AlbumistKit": {"path": os.path.relpath(ROOT, folder)}},
        "settings": {"base": settings},
        "targets": {"FilmBox": target},
        "schemes": {"FilmBox": {"build": {"targets": {"FilmBox": "all"}}}},
    }


def make(folder):
    folder = os.path.realpath(folder)
    sources = os.path.join(folder, "Sources")
    os.makedirs(sources, exist_ok=True)
    files = {"FilmBoxPieces.swift": pieces()}
    files.update({os.path.basename(p): probe(p) for p in probes()})
    for name, text in files.items():
        with open(os.path.join(sources, name), "w", encoding="utf-8") as f:
            f.write(text)
    # JSON is YAML: XcodeGen reads it as project.yml.
    with open(os.path.join(folder, "project.yml"), "w", encoding="utf-8") as f:
        json.dump(project(folder), f, indent=2)
    return sorted(files)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    print("FILM_BOX_MADE " + " ".join(make(sys.argv[1])))
