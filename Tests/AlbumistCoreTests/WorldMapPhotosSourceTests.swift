import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistCore

/// Which photos the map for laypeople shows where it picks a few (Fuchs' iPhone 30.11.2026: the
/// film showed a station's first three photos by time, and a trip's thumbnail was its first
/// photo, a screenshot or a card as well). The order is `TripPhotos.preview`, for the film and its photo story
/// `TripPhotos.film` without screenshots and documents (A70; both tested in `TripFilmTests`); this checks that the map's
/// views take them. Read as source: the app builds only on a Mac.
@Suite("World map photos")
struct WorldMapPhotosSourceTests {
    @Test func theFilmAndTheListShowTheBestPhotos() throws {
        // The film's request picks them (`FilmRequest`, with the free films' gate in FilmStart.swift); the film shows them.
        let request = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmStart.swift"))
        let film = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/TripFlightView.swift"))
        // The best first; the next when Photos no longer has one on the iPhone (second check 2.12.2026, K1).
        #expect(request.contains("self.photos = film.stations.map { photos.best(ofPlaces: $0.placeIndices, limit: FilmPictures.choices) }"))
        #expect(!request.contains("photos(ofPlaces:") && !film.contains("photos(ofPlaces:"))
        let pictures = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPictures.swift"))
        let load = try #require(AppSource.body(of: "private func load", in: pictures))
        #expect(load.contains("self.choice[stop] = index + 1") && load.contains("self.unanswered.insert(stop)"))

        let sheet = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapSheet.swift"))
        #expect(sheet.contains("data.photos(trip).preview.first"))
        #expect(!sheet.contains(".all.first"))
        #expect(sheet.contains("grid(photos.preview, all: photos.all)"))
        #expect(sheet.contains("grid(photos.shown(ofPlaces: [index]), all: own)"))

        // The photo story moves on by itself like the film: no screenshots or documents either (A70, E30-42).
        let story = AppSource.code(try AppSource.read("App/Albumist/Map/World/PhotoStoryView.swift"))
        #expect(story.contains("let shown = Set(photos.film)"))
        #expect(!story.contains("photos.preview"))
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
        #expect(tick.contains("var drawn = map.isDrawnForView"))
        #expect(tick.contains("let frame = playback.frame(at: now, drawn: drawn)"))
        // Under the cover the app measures where the map draws the stop the hidden map looks at (`FilmAim`, Mac proof
        // 2.12.2026: Apple aims at its own height of the ground); a changed aim is a new picture, not drawn yet.
        #expect(tick.contains("if drawn, let stop = playback.stopToAim, let below = map.below(ofStop: stop) {"))
        #expect(tick.contains("if playback.measureAim(stop: stop, below: below, height: Double(map.view.bounds.height), at: now) {"))
        #expect(tick.contains("drawn = false"))
        // While the map shows the film's camera, where it draws the point that camera looks at, read before the frame
        // is worked out: the next camera Apple gets keeps that point in the middle (`FilmFollow`, played on Linux
        // against a map that aims above or below its ground; the fifth recording: a stop arrived far above the middle).
        let focus = try #require(tick.range(of: "if let focus { playback.measureFocus(below: focus, height: Double(map.view.bounds.height)) }"))
        let worked = try #require(tick.range(of: "let frame = playback.frame(at: now, drawn: drawn)"))
        #expect(tick.contains("let focus = map.focusBelow()") && focus.upperBound <= worked.lowerBound)
        #expect(tick.contains("show(frame, screenTime: now)"))
        // The map gets the camera as Apple is to take it: the film's, lifted where Apple aims (`FilmPlayback.appleCamera`).
        #expect(player.contains("map.show(frame, camera: playback.appleCamera)"))
        // The report counts the frames from the film's start on, not while building the map holds the screen.
        #expect(tick.contains("if playback.isWarm {"))
        #expect(player.contains("link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)"))
        let map = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmMap.swift"))
        #expect(map.contains("view.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)"))
        let show = try #require(AppSource.body(of: "func show(_ frame: FilmFrame, camera: FilmCamera)", in: map))
        #expect(show.contains("show(camera)"), "the map gets the film's camera as Apple aims")
        // The invisible marker stands on the point the film's own camera looks at, not the one given to Apple.
        #expect(show.contains("let center = frame.camera.center"))
        #expect(map.contains("guard let shownCamera, let marker = view.view(for: focus), marker.superview != nil else { return nil }"))
        #expect(map.contains("isDrawn = fullyRendered"))
        #expect(map.contains("renderer.strokeEnd = CGFloat(share)"))
        #expect(map.contains("view.isUserInteractionEnabled = false"))
        // The camera is set only when it moves, or the map never says it has drawn everything.
        #expect(map.contains("if let shown = shownCamera, Self.same(shown, camera) { return }"))
    }

    /// Second check 2.12.2026, M2: the part of the map drawn again as the line grows is worked out from the line's own
    /// points, across the date line too (`FilmRoute.Leg.stretch`, `TripFlightTests.lineStretchOverTheDateLine`).
    @Test func theLineGrowsWhereItIsDrawn() throws {
        let map = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmMap.swift"))
        let grown = try #require(AppSource.body(of: "static func grown(", in: map))
        #expect(grown.contains("leg.stretch(from: from, to: to)") && !grown.contains("point(along:"), "\(grown)")
    }

    /// The eighth recording (2.12.2026): the wash around a meadow photo was black in its lower third. Drawn by Core Image
    /// on the Mac in `FilmPictureCutTests`; this keeps the app's wash darker by a share of each colour's light.
    @Test func theWashKeepsThePhotosColours() throws {
        let pictures = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPictures.swift"), keepStrings: true)
        let soft = try #require(AppSource.body(of: "nonisolated static func soft", in: pictures))
        #expect(soft.contains("\"CIExposureAdjust\""), "darker by a share of each colour's light")
        #expect(!soft.contains("kCIInputBrightnessKey"), "a brightness takes the same off every colour: the dark ones go black")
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

    /// Second check, 2.12.2026 (K11): "Nochmal" for a trip that is gone or no film any more (a new analysis meanwhile)
    /// goes back to the map instead of leaving the film's last picture standing still; a trip that plays goes through the
    /// free films' gate again (`FilmGateSourceTests.theMapsFilmsAskTheGate`).
    @Test func againWithoutTheTripGoesBackToTheMap() throws {
        let world = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapView.swift"))
        #expect(world.contains(
            "if let id = playing.tripID, let trip = data.trip(id), data.film(trip).kind == .film { play(trip, through: filmsAgain) } else { stopFilm() }"))
    }

    /// Acceptance list point 14: Anhalten and Schließen are there from the tap on. In the fourth recording the pause
    /// button came only once the film was worked out; paused before, the film starts paused (`FilmTimeline`, tested on
    /// Linux: the pause does not count toward the title card).
    @Test func theFilmCanBePausedFromTheTapOn() throws {
        let view = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/TripFlightView.swift"))
        #expect(view.contains("FilmControls(player: player, pausedEarly: pausedEarly != nil, onEarlyPause: pauseEarly, onClose: close)"))
        let controls = try #require(AppSource.body(of: ["struct FilmControls", "var body"], in: view))
        #expect(controls.contains("pause(running: !pausedEarly, action: onEarlyPause)"))
        #expect(controls.contains("pause(running: player.isRunning)"))
        let prepare = try #require(AppSource.body(of: "private func prepare", in: view))
        #expect(prepare.contains("titleSince: titleSince + pausedEarlyFor"))
        #expect(prepare.contains("made.pause(at: pausedEarly)"))
        let player = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPlayer.swift"))
        #expect(player.contains("playback.pause(at: now)") && player.contains("playback.resume(at: CACurrentMediaTime())"))
    }

    /// Second check, 2.12.2026 (M4, K3, K10, N1): the titles stop growing where they still fit the screen (drawn in each size
    /// by `ScreenImageTests.filmTitlesFitTheScreen` on the Mac), their band and the wash under a photo's name darken with
    /// Increase Contrast, and the paused film says "Fortsetzen" ("Resume"), not the "Weiter" ("Continue") of a step.
    @Test func theFilmsWordsStayReadable() throws {
        let titles = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmTitles.swift"))
        let card = try #require(AppSource.body(of: ["struct FilmTitleCard", "var body"], in: titles))
        #expect(card.contains(".dynamicTypeSize(...FilmStyle.largestType)"))
        // N1: VoiceOver's frame is the words, set before the card spreads over the screen, and they keep clear of the
        // buttons at the top.
        let element = try #require(card.range(of: ".accessibilityElement(children: .ignore)"))
        let spread = try #require(card.range(of: ".frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)"))
        #expect(element.lowerBound < spread.lowerBound)
        #expect(card.contains(".padding(.vertical, FilmStyle.controlsClearance)"))
        let end = try #require(AppSource.body(of: ["struct FilmEndCard", "var body"], in: titles))
        #expect(end.contains(".dynamicTypeSize(...FilmStyle.largestType)"))
        #expect(end.contains("let band = contrast == .increased ? 0.85 : 0.7"))
        #expect(end.contains("let fade = typeSize.isAccessibilitySize ? FilmStyle.controlsClearance : 120"))
        #expect(end.contains(".padding(.top, fade)") && end.contains("FilmEndBand(fade: fade, opacity: band)"))
        #expect(end.contains("ScrollView { words }"))
        let map = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmMap.swift"))
        #expect(map.contains("static let largestType = DynamicTypeSize.accessibility1"))
        #expect(map.contains("static let controlsClearance: CGFloat = 72"))
        let facts = try #require(AppSource.body(of: ["struct FilmFactsRow", "private func item"], in: titles))
        #expect(facts.contains("typeSize.isAccessibilitySize ? Font.title3 : Font.title"))
        #expect(facts.contains("FilmStyle.warmWhite.opacity(contrast == .increased ? 1 : 0.75)"))
        let view = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/TripFlightView.swift"))
        let photo = try #require(AppSource.body(of: ["struct FilmPhotoContent", "var body"], in: view))
        #expect(photo.contains("increased ? 0.6 : 0.45") && photo.contains("increased ? 0.8 : 0.7"))
        // Contrast audit 4.12.2026 ("Reykjavík" at the largest size, 64 % down, 0.49 of the wash, failed twice): at the
        // accessibility sizes the wash starts higher and is darker, at least 4.5:1 over a white photo from 40 % down.
        #expect(photo.contains("let stops = typeSize.isAccessibilitySize"))
        #expect(photo.contains("Gradient.Stop(color: .clear, location: 0.1)"))
        #expect(photo.contains("Gradient.Stop(color: .black.opacity(increased ? 0.7 : 0.55), location: 0.35)"))
        #expect(photo.contains("Gradient.Stop(color: .black.opacity(increased ? 0.85 : 0.75), location: 0.6)"))
        #expect(map.contains("static let warmWhite = Color(red: 1.0, green: 0.95, blue: 0.88)"))
        let name = SRGB(red: 1.0, green: 0.95, blue: 0.88), white = SRGB(red: 1, green: 1, blue: 1)
        let black = SRGB(red: 0, green: 0, blue: 0)
        func onWhite(_ wash: Double) -> Double { Contrast.ratio(name, Contrast.over(black, opacity: wash, on: white)) }
        #expect(onWhite(0.55 + (0.40 - 0.35) / (0.6 - 0.35) * (0.75 - 0.55)) >= 4.5)
        #expect(onWhite(0.45 + (0.64 - 0.6) / (0.85 - 0.6) * (0.7 - 0.45)) < 4.5, "the failed place, before")
        let words = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/TripFlightView.swift"), keepStrings: true)
        let controls = try #require(AppSource.body(of: ["struct FilmControls", "private func pause"], in: words))
        #expect(controls.contains("Text(\"Fortsetzen\")") && !controls.contains("Text(\"Weiter\")"))
        // The buttons the cards keep clear of: 8 pt from the top, 44 pt grown at most to the largest normal size.
        let buttons = try #require(AppSource.body(of: ["struct FilmControls", "var body"], in: view))
        #expect(buttons.contains(".padding(.top, Theme.Spacing.s)") && buttons.contains(".dynamicTypeSize(...DynamicTypeSize.xxxLarge)"))
        #expect(view.contains("@ScaledMetric(relativeTo: .body) private var side: CGFloat = 44"))
    }

    /// Second check, 2.12.2026 (K2): VoiceOver says a place without a day as the place alone (not "Ort, "), and when
    /// "Nochmal" and "Fertig" come it moves to the closing titles, before the pause button goes.
    @Test func theFilmSpeaksEachPlaceAndItsEnd() throws {
        let player = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPlayer.swift"))
        let caption = try #require(AppSource.body(of: ["struct Caption", "var spoken"], in: player))
        #expect(caption.contains("detail.isEmpty ? place :"))
        let announce = try #require(AppSource.body(of: "private func announce", in: player))
        #expect(announce.contains("captions[photo.stop].spoken"))
        let view = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/TripFlightView.swift"))
        let layer = try #require(AppSource.body(of: ["struct FilmPhotoLayer", "private func caption"], in: view))
        #expect(layer.contains("player.captions[stop].spoken"))
        let titles = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmTitles.swift"))
        let end = try #require(AppSource.body(of: ["struct FilmEndCard", "var body"], in: titles))
        #expect(end.contains(".accessibilityFocused($titlesFocused)"))
        #expect(end.contains(".onChange(of: buttons >= 0.5)") && end.contains("if shown { titlesFocused = true }"))
    }

    /// Second check, 2.12.2026 (K9): what the Mac proof notes (where the camera looks, to five decimals), the map's
    /// helpers for it and the proof's own film are only in the test build; the app built for the iPhone has none of it.
    @Test func theProofsNotesAreOnlyInTheTestBuild() throws {
        let words = ["FilmPlayer": ["FILM_", "log?(", "var log", "noteAim(", "note(", "logged", "noteMarker(", "marking", "FilmMarking"],
                     "TripFlightView": ["var log", "made.log", "init(title:"],
                     "FilmMap": ["groundPoint(", "logoFrames(", "shownMoves"]]
        var found = 0
        for (file, words) in words {
            let source = try AppSource.read("App/Albumist/Map/World/Film/\(file).swift")
            let debug = ReleaseBuildDiagnosticCallsTests.debugOnlyLines(source)
            for (index, line) in AppSource.code(source, keepStrings: true).components(separatedBy: "\n").enumerated() {
                for word in words where line.contains(word) {
                    found += 1
                    #expect(debug.contains(index + 1), "\(file):\(index + 1): \(word) outside #if DEBUG")
                }
            }
        }
        #expect(found >= 20)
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
