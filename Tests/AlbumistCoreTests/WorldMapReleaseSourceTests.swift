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

    /// The start page's tile names the map and opens it with one tap; the start page presents it (not the tile, which goes away for
    /// a moment during a run), and the list of countries stays one tap away on the map: the passport opens with it (E30-109).
    @Test func deineWeltOpensTheMapFromTheStartPage() throws {
        let tile = AppSource.code(try AppSource.read("App/Albumist/Views/Start/StartWorldTile.swift"), keepStrings: true)
        #expect(tile.contains("Text(\"Deine Welt\")"))
        #expect(tile.contains("WorldTile(title: Text(\"Karte\"), hint: Text(\"Öffnet die Karte\")") && tile.contains("action: onOpen)"))
        // With the switch off only the passport stands there, whose map is on the iPhone.
        let map = try #require(AppSource.body(of: "if model.settings.privacy.allowOnlineGeocoding", in: tile))
        #expect(map.contains("\"startPage.map\"") && !map.contains("\"startPage.passport\"") && tile.contains("\"startPage.passport\""))
        #expect(!tile.contains("fullScreenCover"))

        let overview = try AppSource.read("App/Albumist/Views/OverviewView.swift")
        let page = AppSource.code(try #require(AppSource.body(of: ["struct OverviewView", "var body: some View"], in: overview)))
        #expect(page.contains("openMap: openMap"))
        #expect(page.contains(".fullScreenCover(isPresented: $showMap"))
        #expect(page.contains("WorldMapView(onCountryList:"))
        #expect(page.contains("onDismiss: mapClosed"))
        let closed = try #require(AppSource.body(of: "private func mapClosed", in: overview))
        #expect(closed.contains("Navigator.push(.passport(PassportEntry(listsCountries: true)), on: navigator)"))

        let sheet = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapSheet.swift"), keepStrings: true)
        #expect(sheet.contains("\"worldmap.countryList\""))
        #expect(sheet.contains("Alle Länder als Liste"))
    }

    /// The map loads its map images from Apple: it follows the switch "Orte online genauer
    /// bestimmen" (docs/PRIVACY.md). With it off, the passport opens with its map on the iPhone.
    @Test func theMapFollowsTheSwitchForOnlinePlaces() throws {
        let overview = try AppSource.read("App/Albumist/Views/OverviewView.swift")
        let open = AppSource.code(try #require(AppSource.body(of: ["struct OverviewView", "private func openMap()"], in: overview)))
        let squeezed = open.filter { !$0.isWhitespace }
        #expect(squeezed == "{ifmodel.settings.privacy.allowOnlineGeocoding{showMap=true}else{Navigator.push(.passport(PassportEntry()),on:navigator)}}", "\(open)")
        let privacy = try AppSource.read("docs/PRIVACY.md")
        #expect(privacy.contains("Apples Karte („Deine Welt“)"))
        #expect(privacy.contains("Die Karte folgt demselben Schalter"))
        // Honest about what the map images tell (second review of A43): the part shown is mostly
        // around the user's trips.
        #expect(privacy.contains("meist um deine Reiseziele"))
    }
}
