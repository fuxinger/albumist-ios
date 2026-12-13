import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistCore

/// Apple's audit on the map (senior checks S-37, S-38, 1.12.2026): on iOS 26's see-through glass the sheet took the
/// blue of the sea and its grey text and "Alle Länder als Liste" fell below 4.5:1; at the accessibility text sizes
/// the pins' names ran over the screen's edge and the sheet's low height held only its title. What only the screen
/// shows is checked by Apple's audit in the UI tests (contrast group); this keeps the fixes in the source.
@Suite("World map sheet readable at every text size")
struct WorldMapSheetReadableSourceTests {
    @Test func theSheetIsSolidAndHigherAtTheLargestText() throws {
        let sheet = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapSheet.swift"))
        #expect(sheet.contains(".presentationBackground(Theme.background)"))
        #expect(sheet.contains(".presentationDetents([edgeHeight, lowHeight, .large], selection: height)"))
        #expect(sheet.contains(".presentationBackgroundInteraction(.enabled(upThrough: lowHeight))"))
        let stand = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapSheet+Stand.swift"))
        #expect(stand.contains("static func lowShare(accessibility: Bool) -> Double { accessibility ? 0.55 : 0.42 }"))
        #expect(sheet.contains(".fraction(CGFloat(Self.lowShare(accessibility: typeSize.isAccessibilitySize)))"))
        let row = try #require(AppSource.body(of: "private func tripRow", in: sheet))
        #expect(row.contains("WorldMapText.rowDetail(trip)"), "the trip's time once, not in its name and again under it")
    }

    /// Second check, 2.12.2026 (M3): the list said "Kyoto, Oktober 2024" once (I-14), but a tap on it opened the trip
    /// with "Oktober 2024 · 312 Fotos" under the same name; a place without a name of its own is called by the trip's.
    @Test func theTripAndItsPlacesSayTheTimeOnce() throws {
        let sheet = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapSheet.swift"))
        let trip = try #require(AppSource.body(of: "private func tripView", in: sheet))
        #expect(trip.contains("header(trip.title, WorldMapText.rowDetail(trip), closable: true)"))
        let place = try #require(AppSource.body(of: "private func placeView", in: sheet))
        #expect(place.contains("let name = WorldMapText.placeName(trip, index)"))
        #expect(place.contains("WorldMapText.rowDetail(title: name,") && place.contains("header(name, subtitle, closable: true)"))
        #expect(!sheet.contains("[WorldMapText.when(trip.geometry)"), "the time joined to the photos without a look at the name")
    }

    @Test func thePinsStopGrowingLikeTheMapsOwnNames() throws {
        let view = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapView.swift"))
        let pin = try #require(AppSource.body(of: ["struct WorldMapPin", "var body"], in: view))
        #expect(pin.contains(".dynamicTypeSize(...DynamicTypeSize.xxxLarge)"))
        #expect(pin.contains(".accessibilityShowsLargeContentViewer { Text(verbatim: shownName) }"))
    }
}

/// A69 (Fuchs 30.11.2026, "A und Kacheln in 1.0"): "Abspielen" in each trip's row, and the
/// atlas's tiles open the map. What the app only wires up is checked in its source here; the
/// taps themselves in `WorldMapUITests` (w2b, the atlas tile).
@Suite("World map from the list and the atlas")
struct WorldMapPlayFromListSourceTests {
    @Test func aTripThatPlaysHasItsOwnPlayButton() throws {
        let sheet = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapSheet.swift"), keepStrings: true)
        let row = try #require(AppSource.body(of: "private func tripRow", in: sheet))
        #expect(row.contains("let plays = data.film(trip).kind == .film"))
        #expect(row.contains("if plays {\n                rowPlayButton(trip, locked: purchases.filmBadge(data.freeFilm(trip)).isLocked)"))
        #expect(row.contains(".accessibilityIdentifier(\"worldmap.trip\")"))
        // The button itself, with the lock while the film waits for the full version (BEFUNDE Z150).
        let buttons = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapSheet+Play.swift"), keepStrings: true)
        let play = try #require(AppSource.body(of: "func rowPlayButton(_ trip: MapTrip, locked: Bool)", in: buttons))
        #expect(play.contains("onPlay(trip)"))
        #expect(play.contains("Label(\"Abspielen\", systemImage: locked ? \"lock.fill\" : \"play.fill\")"))
        #expect(play.contains(".accessibilityIdentifier(\"worldmap.trip.play\")"))
        // Two buttons side by side, not one inside the other; under each other at the large sizes.
        #expect(row.contains("typeSize.isAccessibilitySize ? AnyLayout(VStackLayout"))
        #expect(!row.contains("play.circle.fill"))
    }

    @Test func theTilesOpenTheMapOnlyWithTheOnlineSwitch() throws {
        let atlas = AppSource.code(try AppSource.read("App/Albumist/Views/Atlas.swift"), keepStrings: true)
        #expect(atlas.contains("openMap: model.settings.privacy.allowOnlineGeocoding ? { mapOpening = MapOpening(start: $0) } : nil"))
        #expect(atlas.contains("WorldMapView(start: opening.start)"))
        let content = try #require(AppSource.body(of: "struct AtlasContent", in: atlas))
        #expect(content.contains("opens: atlas.tripCount > 0\n"))
        #expect(content.contains("TileLink(start: .home, hint: \"Zeigt deine Reisen auf der Karte\", identifier: \"atlas.tile.trips\")"))
        #expect(content.contains("opens: atlas.firstTrip?.tripID.map {"))
        #expect(content.contains("TileLink(start: .trip($0), hint: \"Zeigt deine erste Reise auf der Karte\", identifier: \"atlas.tile.first\")"))
        #expect(content.contains("opens: longest?.tripID.map {"))
        #expect(content.contains("TileLink(start: .trip($0), hint: \"Zeigt diese Reise auf der Karte\", identifier: \"atlas.tile.longest\")"))
        // "Städte" stays a number (1.1).
        #expect(content.contains("tile(\"building.2.fill\", atlas.cityCount.formatted(), atlas.cityCount == 1 ? \"Stadt\" : \"Städte\")\n"))
        let tile = try #require(AppSource.body(of: "private func tile(", in: atlas))
        #expect(tile.contains("if let opens, let openMap {"))
        #expect(tile.contains(".accessibilityHint(Text(opens.hint))"))
        #expect(tile.contains("chevron: true"))
    }

    @Test func theMapOpensAtTheTrip() throws {
        let view = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapView.swift"), keepStrings: true)
        #expect(view.contains("var start: Start = .home"))
        #expect(view.contains("if case .trip(let id) = start, data.trip(id) != nil { perform(.showTrip(id)) }"))
        // After a film played from the list the map shows all trips again, as the sheet does.
        let stop = try #require(AppSource.body(of: "private func stopFilm", in: view))
        #expect(stop.contains("} else if selection == .home {"))
        #expect(stop.contains("showAll(animated: true)"))
    }
}
