import Foundation
import Testing
import AlbumistTestSupport

/// Which photos the map for laypeople shows where it picks a few (Fuchs' iPhone 30.11.2026: the
/// film showed a station's first three photos by time, and a trip's thumbnail was its first
/// photo, a screenshot or a card as well). The order is `TripPhotos.preview` (tested in
/// `TripPhotosTests`); this checks that the map's views take it. Read as source: the app builds
/// only on a Mac.
@Suite("World map photos")
struct WorldMapPhotosSourceTests {
    @Test func theFilmAndTheListShowTheBestPhotos() throws {
        let film = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/TripFlightView.swift"))
        #expect(film.contains("self.photos = film.stations.map { photos.best(ofPlaces: $0.placeIndices, limit: 1).first }"))
        #expect(!film.contains("photos(ofPlaces:"))

        let sheet = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapSheet.swift"))
        #expect(sheet.contains("data.photos(trip).preview.first"))
        #expect(!sheet.contains(".all.first"))
        #expect(sheet.contains("grid(photos.preview, all: photos.all)"))
        #expect(sheet.contains("grid(photos.shown(ofPlaces: [index]), all: own)"))

        let story = AppSource.code(try AppSource.read("App/Albumist/Map/World/PhotoStoryView.swift"))
        #expect(story.contains("let shown = Set(photos.preview)"))
        #expect(story.contains("for id in ids where shown.contains(id)"))
    }
}

/// The film "Durch deine Augen" in the app (Fuchs 2.12.2026: "Am besten dann gleich in die App"; "es ruckelt noch
/// etwas und 3D baut sich nicht schnell genug auf"). What it shows when is `TripFlight` and its clock `FilmTimeline`
/// (tested frame by frame on Linux); this checks, in the source, that the app plays exactly that: frame by frame with
/// the screen, waiting for Apple's map at each reveal, the line drawn by the map up to the film's share, the photos
/// only from the iPhone, the calm version with Reduce Motion, a pause in the background.
@Suite("World map film")
struct WorldMapFilmSourceTests {
    @Test func theFilmPlaysFrameByFrameAndWaitsForTheMap() throws {
        let player = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPlayer.swift"))
        let tick = try #require(AppSource.body(of: "fileprivate func tick", in: player))
        #expect(tick.contains("let now = link.targetTimestamp"))
        // What each frame shows comes from the film's clock and the hidden map together (`FilmPlayback`, played on
        // Linux against a slow map), given whether Apple's map has drawn the camera it was given last.
        #expect(tick.contains("let frame = playback.frame(at: now, drawn: map.isDrawnForView)"))
        #expect(tick.contains("show(frame, screenTime: now)"))
        // The report counts the frames from the film's start on, not while building the map holds the screen.
        #expect(tick.contains("if playback.isWarm {"))
        #expect(player.contains("link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)"))
        let map = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmMap.swift"))
        #expect(map.contains("view.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)"))
        #expect(map.contains("isDrawn = fullyRendered"))
        #expect(map.contains("renderer.strokeEnd = CGFloat(share)"))
        #expect(map.contains("view.isUserInteractionEnabled = false"))
        // The camera is set only when it moves, or the map never says it has drawn everything.
        #expect(map.contains("if let shown = shownCamera, Self.same(shown, camera) { return }"))
    }

    @Test func theFilmIsWorkedOutForThisScreenAndPausesInTheBackground() throws {
        let view = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/TripFlightView.swift"))
        #expect(view.contains("TripFlight(stops: stops, home: home, lens: FilmLens(width: size.width, height: size.height), calm: calm)"))
        #expect(view.contains("let size = screen, calm = reduceMotion, stops = request.stops, home = request.home"))
        #expect(view.contains("if scenePhase != .active { player?.pause() }"))
        #expect(view.contains(".onDisappear { player?.stop() }"))
        let world = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapView.swift"))
        #expect(world.contains("if playing == nil { map } else { Color.black }"))
        #expect(world.contains("TripFlightView(request: playing) {"))
    }

    @Test func thePhotosComeOnlyFromTheIPhone() throws {
        let pictures = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPictures.swift"))
        #expect(pictures.contains("await ThumbnailCache.shared.cover(for: id, pixels: pixels)"))
        #expect(!pictures.contains("isNetworkAccessAllowed"))
        #expect(pictures.contains("GenerateAttentionBasedSaliencyImageRequest()"))
    }
}

/// Apple's audit on the map (senior checks S-37, S-38, 1.12.2026): on iOS 26's see-through glass the sheet took the
/// blue of the sea and its grey text and "Alle Länder als Liste" fell below 4.5:1; at the accessibility text sizes
/// the pins' names ran over the screen's edge and the sheet's low height held only its title. What only the screen
/// shows is checked by Apple's audit in the UI tests (contrast group); this keeps the fixes in the source.
@Suite("World map sheet readable at every text size")
struct WorldMapSheetReadableSourceTests {
    @Test func theSheetIsSolidAndHigherAtTheLargestText() throws {
        let sheet = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapSheet.swift"))
        #expect(sheet.contains(".presentationBackground(Theme.background)"))
        #expect(sheet.contains(".presentationDetents([lowHeight, .large])"))
        #expect(sheet.contains(".presentationBackgroundInteraction(.enabled(upThrough: lowHeight))"))
        #expect(sheet.contains(".fraction(typeSize.isAccessibilitySize ? 0.55 : 0.42)"))
        let row = try #require(AppSource.body(of: "private func tripRow", in: sheet))
        #expect(row.contains("WorldMapText.rowDetail(trip)"), "the trip's time once, not in its name and again under it")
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
        #expect(row.contains("onPlay(trip)"))
        #expect(row.contains("Label(\"Abspielen\", systemImage: \"play.fill\")"))
        #expect(row.contains(".accessibilityIdentifier(\"worldmap.trip.play\")"))
        #expect(row.contains(".accessibilityIdentifier(\"worldmap.trip\")"))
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
