import Foundation
import Testing
import AlbumistTestSupport

/// A43 (Fuchs approved the draft "Deine Welt" on 29.11.2026): the map for laypeople is in every
/// build, the App Store build included, and the measuring page of wave 0 is gone. App Review runs
/// its builds in the sandbox like TestFlight, so a test page left behind a TestFlight check would
/// be seen by the reviewer. Read as source: the app builds only on a Mac.
@Suite("World map in the release build")
struct WorldMapReleaseSourceTests {
    static let appFolder = "App/Albumist"

    /// No gate, no measuring page, no camera probe and no "Messwerte" anywhere in the app.
    @Test func theAppHasNoTestPageOfTheMap() throws {
        let files = AppSource.swiftFiles(under: Self.appFolder)
        #expect(files.count > 50)
        for path in files {
            let code = AppSource.code(try AppSource.read(path), keepStrings: true)
            for gone in ["MapPrototypeGate", "MapPrototypeView", "mapPrototypeEntry", "CameraProbe", "worldmap.measure",
                         "\"Messwerte\"", "-AlbumistUITestMapPrototype", "AppTransaction"] {
                #expect(!code.contains(gone), "\(path): \(gone)")
            }
        }
    }

    /// The start page's tile opens the globe with one tap (E30-111), the globe Apple's map with one more, and the list of countries stays
    /// one tap away on the map: the passport opens with it (E30-109). The globe is a page of the start page's stack, not a cover the
    /// tile presents: the tile goes away for a moment during a run and would take it along.
    @Test func deineWeltOpensTheGlobeAndTheGlobeTheMap() throws {
        let tile = AppSource.code(try AppSource.read("App/Albumist/Views/Start/StartWorldTile.swift"), keepStrings: true)
        #expect(tile.contains("Text(\"Deine Welt\")"))
        #expect(tile.contains("WorldTile(title: Text(\"Weltkugel\"), hint: Text(\"Öffnet die Weltkugel\")"))
        #expect(tile.contains("Navigator.push(.world(WorldEntry(zoom: zoom)), on: navigator)"))
        // With the switch off only the passport stands there, whose map is on the iPhone.
        let map = try #require(AppSource.body(of: "if model.settings.privacy.allowOnlineGeocoding", in: tile))
        #expect(map.contains("\"startPage.map\"") && !map.contains("\"startPage.passport\"") && tile.contains("\"startPage.passport\""))
        #expect(!tile.contains("fullScreenCover"))

        let screen = try AppSource.read("App/Albumist/Map/Earth/EarthScreen.swift"), code = AppSource.code(screen, keepStrings: true)
        #expect(code.contains(".fullScreenCover(item: $map, onDismiss: mapClosed)") && code.contains("WorldMapView(onCountryList:"))
        let closed = try #require(AppSource.body(of: "private func mapClosed", in: screen))
        #expect(closed.contains("Navigator.push(.passport(PassportEntry(listsCountries: true)), on: navigator)"))

        let sheet = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapSheet.swift"), keepStrings: true)
        #expect(sheet.contains("\"worldmap.countryList\""))
        #expect(sheet.contains("Alle Länder als Liste"))
    }

    /// The map loads its map images from Apple: it follows the switch "Orte online genauer bestimmen" (docs/PRIVACY.md). With it off the
    /// globe, the one way to it, has no tile (above), and no other screen shows the map.
    @Test func theMapFollowsTheSwitchForOnlinePlaces() throws {
        let opened = try AppSource.swiftFiles(under: Self.appFolder).filter {
            AppSource.code(try AppSource.read($0), keepStrings: true).contains("WorldMapView(")
        }
        #expect(opened == ["App/Albumist/Map/Earth/EarthScreen.swift"])
        let pushed = try AppSource.swiftFiles(under: Self.appFolder).filter {
            AppSource.code(try AppSource.read($0), keepStrings: true).contains(".world(WorldEntry(")
        }
        #expect(pushed == ["App/Albumist/Views/Start/StartWorldTile.swift"])
        let privacy = try AppSource.read("docs/PRIVACY.md")
        #expect(privacy.contains("Apples Karte („Deine Welt“)"))
        #expect(privacy.contains("Die Karte folgt demselben Schalter"))
        // Honest about what the map images tell (second review of A43): the part shown is mostly
        // around the user's trips.
        #expect(privacy.contains("meist um deine Reiseziele"))
    }
}
