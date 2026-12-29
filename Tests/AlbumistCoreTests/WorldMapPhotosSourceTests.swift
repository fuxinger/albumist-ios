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
        let journey = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmRequest+Journey.swift"))
        #expect(journey.contains("FilmJourney(geometry: trip.geometry, photos: photos, choices: FilmPictures.choices)"))
        #expect(journey.contains("photos: journey.best,"))
        #expect(!request.contains("photos(ofPlaces:") && !film.contains("photos(ofPlaces:"))
        let pictures = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPictures.swift"))
        let load = try #require(AppSource.body(of: "private func load", in: pictures))
        #expect(load.contains("self.choice[stop] = index + 1") && load.contains("self.unanswered.insert(stop)"))

        let sheet = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapSheet.swift"))
        // The photo of the trip's card; for a trip without a suggestion the best of its own (`SuggestionCovers`).
        #expect(sheet.contains("data.cover(trip)"))
        let data = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapData.swift"))
        #expect(data.contains("covers[trip.id] ?? trip.geometry.places.lazy.compactMap(\\.coverCandidates.first).first"))
        #expect(!sheet.contains(".all.first"))
        #expect(sheet.contains("grid(photos.preview, all: photos.all)"))
        #expect(sheet.contains("grid(photos.shown(ofPlaces: [index]), all: own)"))

        // The photo story moves on by itself like the film: no screenshots or documents either (A70, E30-42).
        let story = AppSource.code(try AppSource.read("App/Albumist/Map/World/PhotoStoryView.swift"))
        // Nor unfit ones or two of the same (E30-117): which ones says `TripPhotos.story(ofPlaces:)` (`FilmUnfitTests`, `AlikePhotosTests`).
        #expect(story.contains("for id in photos.story(ofPlaces: Self.isWhole(trip, places) ? nil : places) {"))
        #expect(!story.contains("photos.preview") && !story.contains("photos.all") && !story.contains("photos.photos("))
    }

    /// Before the film the tap waits for the comparison of almost the same photos, a second at most (`AlikePhotos.inTime`, tested with
    /// Swift's shared pool held). Here: nothing around that wait needs the pool either, and Vision does not hold it (Z537).
    @Test func theTapNeedsNoThreadThatVisionHolds() throws {
        let finder = AppSource.code(try AppSource.read("App/Albumist/Map/World/AlikePhotosFinder.swift"))
        for way in ["static func inFilm(", "static func inStory(", "private static func measured("] { #expect(finder.contains("@MainActor \(way)")) }
        #expect(finder.contains("await AlikePhotos.inTime(limit) {"))
        #expect(finder.contains("Task.detached(priority: .utility) { WorldMapDiagnostics.store(alike: "))
        #expect(finder.contains("let work = Task.detached(executorPreference: threads, priority: .userInitiated) {"))
        #expect(finder.contains("private static let threads = OwnThreads("))
    }

    /// A photo only in iCloud without a preview never gets an answer: the second tap on the same film finds as many lacking as the first, and
    /// the third no longer waits the second for it (Z517, K4). Another trip in between begins anew: its prints are gone then.
    @Test func photosThatNeverAnswerHoldUpTwoTapsAtMost() throws {
        let data = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapData.swift"))
        let leaves = try #require(AppSource.body(of: "func leaveOutAlike(_ trip: MapTrip) async", in: data))
        let known = try #require(leaves.range(
            of: "let neverCome = !found.isLate && alikeMissing?.trip == trip.id && alikeMissing?.count == found.missing"))
        let kept = try #require(leaves.range(of: "alikeMissing = found.isLate ? nil : (trip.id, found.missing)"))
        #expect(leaves.contains("if found.isWhole || neverCome { alikeKnown.insert(trip.id) }"))
        #expect(leaves.contains("guard !alikeKnown.contains(trip.id) else { return }") && known.upperBound <= kept.lowerBound)
        #expect(data.contains("private var alikeMissing: (trip: AlbumistID, count: Int)?"))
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
        let tick = try #require(AppSource.body(of: "func tick(_ link: CADisplayLink)", in: player))
        // The film's clock is the screen's (only the test build's Mac proof may play it slower, `proofTime`).
        #expect(tick.contains("let screen = link.targetTimestamp") && tick.contains("let now = screen"))
        // What each frame shows comes from the film's clock and the hidden map together (`FilmPlayback`, played on
        // Linux against a slow map), given whether Apple's map has drawn the camera it was given last.
        #expect(tick.contains("var drawn = map.isDrawnForView"))
        // Beginning A starts once the paper's line has its place on the map (`FilmTimeline.longestReady`, played on
        // Linux; Mac run 47211920293: placed from the map's first picture, the line moved 6.7 points as the light drew it).
        // The combined film (film review 4.12.2026) also waits for its first photo, which opens it (`mayStart`). Today's
        // film starts at once, as main (E30-42).
        let worked = "let frame = playback.frame(at: now, drawn: drawn, ready: flight.edition == .today || mayStart, openAt: openFan,"
        #expect(tick.contains(worked))
        // Under its title it also waits for the pictures of its flights' ground (Fuchs 22.12.2026: „Von mir aus kann es auch
        // 10-15 Sekunden am Anfang vorladen“; at most `FilmTimeline.longestLoad`).
        #expect(tick.contains("grounds: flight.edition == .today || FilmSnapshotGround.shared.isComplete,")
                && tick.contains("isHeld: book.map { !$0.isAtCut } ?? false, ownGround: ownGround)"))
        let frames = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPlayer+Frame.swift"))
        let mayStart = try #require(AppSource.body(of: "var mayStart: Bool", in: frames))
        // Sprint A: the first photo may be the cold open's own; a photo the iPhone could not give does not hold the film.
        #expect(mayStart.contains("(flight.paperRoute == nil || map.paperRoute != nil) && (!flight.opensOnPhoto || coldPhotoAvailable || coldPhotoMissing)"))
        let available = try #require(AppSource.body(of: "var coldPhotoAvailable: Bool", in: frames))
        #expect(available.contains("if pictures.coldLarge != nil { return true }") && available.contains("return pictures.large[0] != nil"))
        // Under the cover the app measures where the map draws the stop the hidden map looks at (`FilmAim`, Mac proof
        // 2.12.2026: Apple aims at its own height of the ground); a changed aim is a new picture, not drawn yet.
        #expect(tick.contains("if drawn, readsMap(at: now) { drawn = false }"))
        let reads = try #require(AppSource.body(of: "func readsMap(", in: frames))
        #expect(reads.contains("if let stop = playback.stopToAim, let below = map.below(ofStop: stop) {"))
        #expect(reads.contains("if playback.measureAim(stop: stop, below: below, height: Double(map.view.bounds.height), at: now) {"))
        // Then the height of the ground along the roads, so the light lies on them (Z424, 22.12.2026).
        #expect(reads.contains("guard playback.isVisiting, map.readsRelief(at: now) else { return false }"))
        // While the map shows the film's camera, where it draws the point that camera looks at, read before the frame
        // is worked out: the next camera Apple gets keeps that point in the middle (`FilmFollow`, played on Linux
        // against a map that aims above or below its ground; the fifth recording: a stop arrived far above the middle).
        let focus = try #require(tick.range(of: "if let focus { playback.measureFocus(below: focus, height: Double(map.view.bounds.height)) }"))
        let frame = try #require(tick.range(of: worked))
        #expect(tick.contains("let focus = map.focusBelow()") && focus.upperBound <= frame.lowerBound)
        #expect(tick.contains("show(frame, screenTime: now)"))
        // The map gets the camera as Apple is to take it: the film's, lifted where Apple aims (`FilmPlayback.appleCamera`); on a ground of
        // its own (only in Fuchs' own builds, `OwnWorldSourceTests`) the film's own.
        #expect(player.contains("map.show(frame, camera: map.isOwn ? frame.camera : playback.appleCamera, time: playback.time)"))
        // The report counts the frames from the film's start on, not while building the map holds the screen.
        #expect(tick.contains("if playback.isWarm {"))
        #expect(player.contains("link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)"))
        let map = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmMap.swift"))
        #expect(map.contains("view.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)"))
        let show = try #require(AppSource.body(of: "func show(_ frame: FilmFrame, camera: FilmCamera, time: Double)", in: map))
        #expect(show.contains("show(camera)"), "the map gets the film's camera as Apple aims")
        // The invisible marker stands on the point the film's own camera looks at, not the one given to Apple.
        #expect(show.contains("let center = frame.camera.center"))
        let points = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmMap+Points.swift"))
        #expect(points.contains("guard !isOwn, let shownCamera, let marker = view.view(for: focus), marker.superview != nil else { return nil }"))
        #expect(map.contains("isDrawn = fullyRendered"))
        // The new film's line is a layer of its own over the map, drawn in every frame (Fable's idea 1 „Lichtlinie über
        // der Karte“, film demo 3.12.2026); today's film keeps the line MapKit draws, as main (E30-42, `FilmGroundLine`,
        // `FilmSwitchSourceTests`).
        let light = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmMap+Light.swift"))
        #expect(show.contains("if let ground { return showToday(frame, camera: camera, ground: ground) }"))
        #expect(show.contains("showLight(frame, camera: camera, time: time, now: now)") && !map.contains("MKPolylineRenderer"))
        #expect(light.contains("func showLight(_ frame: FilmFrame, camera: FilmCamera, time: Double, now: Double)") && !light.contains("MKPolylineRenderer"))
        #expect(map.contains("view.isUserInteractionEnabled = false"))
        // The camera is set only when it moves, or the map never says it has drawn everything.
        #expect(map.contains("if let shown = shownCamera, Self.same(shown, camera) { return }"))
    }

    /// The light line (Fable's idea 1, film demo 3.12.2026) goes exactly up to the film's share of each leg: through the
    /// markers along the way before it, and the point the film's line has reached (Fuchs 2.12.2026: „Der Orange Strich
    /// sollte nie schneller als die Kamera sein“; on Linux `TripFlightTests`, the line never ahead of the camera). Before
    /// it, MapKit drew the line, and the second check of 2.12.2026 (M2) tested the part of the map drawn again.
    @Test func theLineGrowsUpToTheFilmsShare() throws {
        let map = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmMap+Light.swift"))
        // Every leg the film's frame has a share of, each through `addLeg`.
        let show = try #require(AppSource.body(of: "func showLight(", in: map))
        #expect(show.contains("for index in frame.lineTips.indices where index < flight.route.legs.count && index < supports.shares.count {\n"
                              + "            addLeg(index, of: frame, camera: camera, now: now, to: &legs)\n        }"))
        let light = try #require(AppSource.body(of: "private func addLeg(", in: map))
        #expect(light.contains("let tip = frame.lineTips[index], opacity = frame.lineOpacities[index]"))
        #expect(light.contains("let spots = line(index, from: 0, to: tip, camera: camera, now: now)"))
        // Along Apple's road where there is one (Fuchs 22.12.2026), else straight through the markers before it.
        let road = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmMap+Road.swift"))
        let line = try #require(AppSource.body(of: "func line(", in: road))
        #expect(line.contains("return leg.roadShares(from: start, to: end, camera: hold?.camera ?? camera, lens: lens)"
                              + ".map { onScreen(road.point($0), share: $0) }"))
        #expect(line.contains("return [at(start)] + shares.filter { $0 > start && $0 < end }.map(at) + (end > start ? [at(end)] : [])"))
    }

    /// The eighth recording (2.12.2026): the wash around a meadow photo was black in its lower third. Drawn by Core Image
    /// on the Mac in `FilmPictureCutTests`; this keeps the app's wash darker by a share of each colour's light.
    @Test func theWashKeepsThePhotosColours() throws {
        let pictures = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPictureCut.swift"), keepStrings: true)
        let soft = try #require(AppSource.body(of: "nonisolated static func soft", in: pictures))
        #expect(soft.contains("\"CIExposureAdjust\""), "darker by a share of each colour's light")
        #expect(!soft.contains("kCIInputBrightnessKey"), "a brightness takes the same off every colour: the dark ones go black")
    }

    @Test func theFilmIsWorkedOutForThisScreenAndPausesInTheBackground() throws {
        let view = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/TripFlightView.swift"))
        // Sprint A: the film's plan comes from its profile (`FilmProfile.makeFlight`), for this screen.
        #expect(view.contains("let lens = FilmLens(width: size.width, height: size.height, below: below)"))
        #expect(view.contains("let filmed = book == nil ? resolved : resolved.withAlbum()"))
        #expect(view.contains("let flight = filmed.makeFlight(stops: stops, home: home, lens: lens, calm: calm, titles: titles,"))
        let profile = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmProfile.swift"))
        #expect(profile.contains("bloom: plan.bloom,") && profile.contains("pairs: plan.pairs,") && profile.contains("titles: titles,"))
        // Fable's idea 9: the whole trip above the closing titles, measured on a hidden copy of them before the film is
        // worked out (blind critique 3.12.2026, finding 1).
        #expect(view.contains(".task(id: FilmScreen(size: screen, titles: titlesTop)) { await prepare() }"))
        #expect(view.contains("onAgain: {}, onBand: { titlesTop = $0 })"))
        #expect(view.contains("let size = screen, calm = reduceMotion, stops = request.stops, home = request.home"))
        #expect(view.contains("if scenePhase != .active { player?.pause() }"))
        // The album beside it stops too (A185), and however it was closed, what only a film needs goes with it (Z618).
        let closed = view.filter { !$0.isWhitespace }
        #expect(closed.contains(".onDisappear{player?.stop()album.close()") && closed.contains("if!playsAgain{letGo()}}"))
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
        #expect(view.contains("FilmControls(player: player, pausedEarly: pausedEarly != nil, onEarlyPause: pauseEarly, onClose: close, sound: sound)"))
        let controlsFile = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmControlsView.swift"))
        let controls = try #require(AppSource.body(of: ["struct FilmControls", "var body"], in: controlsFile))
        #expect(controls.contains("pause(running: !pausedEarly, action: onEarlyPause)"))
        #expect(controls.contains("pause(running: player.isRunning)"))
        let prepare = try #require(AppSource.body(of: "private func prepare", in: view))
        #expect(prepare.contains("titleSince: titleSince + pausedEarlyFor"))
        #expect(prepare.contains("begin(made)"))
        #expect(try #require(AppSource.body(of: "private func begin(_ made: FilmPlayer)", in: view)).contains("made.pause(at: pausedEarly)"))
        let player = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPlayer.swift"))
        #expect(player.contains("playback.pause(at: now)") && player.contains("playback.resume(at: CACurrentMediaTime())"))
    }

    /// Second check, 2.12.2026 (M4, K3, K10, N1): the titles stop growing where they still fit the screen (drawn in each size
    /// by `ScreenImageTests.filmTitlesFitTheScreen` on the Mac), their band and the wash under a photo's name darken with
    /// Increase Contrast, and the paused film says "Fortsetzen" ("Resume"), not the "Weiter" ("Continue") of a step.
    @Test func theFilmsWordsStayReadable() throws {
        let titles = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmTitles.swift"))
        let card = try #require(AppSource.body(of: ["struct FilmTitleCard", "var body"], in: titles))
        // Sprint A: the titles grow with every size up to the largest (AX5); the end card scrolls.
        // N1: VoiceOver's frame is the words, set before the card spreads over the screen, and they keep clear of the
        // buttons at the top.
        let element = try #require(card.range(of: ".accessibilityElement(children: .ignore)"))
        let spread = try #require(card.range(of: ".frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)"))
        #expect(element.lowerBound < spread.lowerBound)
        #expect(card.contains(".padding(.vertical, FilmStyle.controlsClearance)"))
        let end = try #require(AppSource.body(of: ["struct FilmEndCard", "var body"], in: titles))
        #expect(end.contains("let band = contrast == .increased ? 0.85 : 0.7"))
        #expect(end.contains("let fade = typeSize.isAccessibilitySize ? FilmStyle.controlsClearance : 120"))
        #expect(end.contains(".padding(.top, fade)") && end.contains("FilmEndBand(fade: fade, opacity: band, cover: cover)"))
        // The magazine's finale (blind critique 4.12.2026): under the last photo the band reaches the screen's edge, as
        // there is no logo of Apple's to keep free; over the map it ends above the logo as before.
        let band = try #require(AppSource.body(of: ["private struct FilmEndBand", "var body"], in: titles))
        #expect(band.contains(".black.opacity(opacity * cover)") && band.contains(".offset(y: Self.below)"))
        let closing = try #require(AppSource.body(of: ["struct FilmClosingTitles", "var body"], in: titles))
        // The closing album covers the map too: in recording 51295351566 the band ended in a hard edge under the buttons.
        #expect(closing.contains("cover: player.isInAlbum ? 1 : player.lineup.finalPhoto"))
        #expect(end.contains("ScrollView { words }"))
        let style = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmStyle.swift"))
        #expect(style.contains("static let controlsClearance: CGFloat = 72"))
        let facts = try #require(AppSource.body(of: ["struct FilmFactsRow", "private func item"], in: titles))
        #expect(facts.contains("typeSize.isAccessibilitySize ? Font.title3 : Font.title"))
        #expect(facts.contains("FilmStyle.warmWhite.opacity(contrast == .increased ? 1 : 0.75)"))
        let view = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/TripFlightView.swift"))
        let layers = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPhotoLayers.swift"))
        let photo = try #require(AppSource.body(of: ["struct FilmPhotoContent", "var body"], in: layers))
        #expect(photo.contains("FilmScrim().opacity(scrim)"))
        let scrim = try #require(AppSource.body(of: ["struct FilmScrim", "var body"], in: layers))
        #expect(scrim.contains("increased ? 0.6 : 0.45") && scrim.contains("increased ? 0.8 : 0.7"))
        // Contrast audit 4.12.2026 ("Reykjavík" at the largest size, 64 % down, 0.49 of the wash, failed twice; main's fix
        // in PR #95, Z114): at the accessibility sizes the wash starts higher and is darker, at least 4.5:1 over a white
        // photo from 40 % down.
        #expect(scrim.contains("let stops = typeSize.isAccessibilitySize"))
        #expect(scrim.contains("Gradient.Stop(color: .clear, location: 0.1)"))
        #expect(scrim.contains("Gradient.Stop(color: .black.opacity(increased ? 0.7 : 0.55), location: 0.35)"))
        #expect(scrim.contains("Gradient.Stop(color: .black.opacity(increased ? 0.85 : 0.75), location: 0.6)"))
        #expect(style.contains("static let warmWhite = Color(red: 1.0, green: 0.95, blue: 0.88)"))
        let name = SRGB(red: 1.0, green: 0.95, blue: 0.88), white = SRGB(red: 1, green: 1, blue: 1)
        let black = SRGB(red: 0, green: 0, blue: 0)
        func onWhite(_ wash: Double) -> Double { Contrast.ratio(name, Contrast.over(black, opacity: wash, on: white)) }
        #expect(onWhite(0.55 + (0.40 - 0.35) / (0.6 - 0.35) * (0.75 - 0.55)) >= 4.5)
        #expect(onWhite(0.45 + (0.64 - 0.6) / (0.85 - 0.6) * (0.7 - 0.45)) < 4.5, "the failed place, before")
        let words = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmControlsView.swift"), keepStrings: true)
        let controls = try #require(AppSource.body(of: ["struct FilmControls", "private func pause"], in: words))
        #expect(controls.contains("Text(\"Fortsetzen\")") && !controls.contains("Text(\"Weiter\")"))
        // The buttons the cards keep clear of: 8 pt from the top, 44 pt grown at most to the largest normal size.
        let buttons = try #require(AppSource.body(of: ["struct FilmControls", "var body"], in: words))
        #expect(buttons.contains(".padding(.top, Theme.Spacing.s)") && buttons.contains(".dynamicTypeSize(...DynamicTypeSize.xxxLarge)"))
        #expect(words.contains("@ScaledMetric(relativeTo: .body) private var side: CGFloat = 44"))
        // That side is read where the buttons are given their size, so the cap sits around them as well (Mac run
        // 47196972110 at the largest text: about 125 points, over beginning A's top line): in the new film; today's film
        // keeps main's buttons (E30-42).
        #expect(view.filter { !$0.isWhitespace }.contains("letcontrols=FilmControls(player:player,pausedEarly:pausedEarly!=nil,"
                                                           + "onEarlyPause:pauseEarly,onClose:close,sound:sound)if(player?.flight.edition??edition)==.journey{"
                                                           + "controls.opacity(holdingInspect?0.18:1.0)"))
        #expect(view.filter { !$0.isWhitespace }.contains(".dynamicTypeSize(...DynamicTypeSize.xxxLarge)}else{controls}"))
    }

    /// Second check, 2.12.2026 (K2): VoiceOver says a place without a day as the place alone (not "Ort, "), and when
    /// "Nochmal" and "Fertig" come it moves to the closing titles, before the pause button goes.
    @Test func theFilmSpeaksEachPlaceAndItsEnd() throws {
        let player = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPlayer.swift"))
        let caption = try #require(AppSource.body(of: ["struct Caption", "var spoken"], in: player))
        #expect(caption.contains("([place, detail] + note).filter { !$0.isEmpty }"))
        let frames = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPlayer+Frame.swift"))
        let announce = try #require(AppSource.body(of: "func announce", in: frames))
        #expect(announce.contains("captions[photo.stop].spoken"))
        let layers = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPhotoLayers.swift"))
        let layer = try #require(AppSource.body(of: ["struct FilmPhotoLayer", "private func caption"], in: layers))
        #expect(layer.contains("player.captions[stop].spoken"))
        let titles = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmTitles.swift"))
        let end = try #require(AppSource.body(of: ["struct FilmEndCard", "var body"], in: titles))
        #expect(end.contains(".accessibilityFocused($titlesFocused)"))
        #expect(end.contains(".onChange(of: buttons >= 0.5)") && end.contains("if shown { titlesFocused = true }"))
    }

    /// Second check, 2.12.2026 (K9): what the Mac proof notes (where the camera looks, to five decimals), the map's
    /// helpers for it and the proof's own film are only in the test build; the app built for the iPhone has none of it.
    @Test func theProofsNotesAreOnlyInTheTestBuild() throws {
        let notes = ["FILM_", "log?(", "var log", "noteAim(", "note(", "logged", "noteMarker(", "marking", "FilmMarking",
                     "proofTime(", "proofSpeed", "notePlaces(", "onFrame", "FilmFadeMost", "loggedPaper", "drawingSince"]
        // The player's notes have a file of their own; what it does in each frame besides has another (`FilmPlayer+Frame`).
        let words = ["FilmPlayer": notes, "FilmPlayer+Notes": notes, "FilmPlayer+Frame": notes,
                     "TripFlightView": ["var log", "made.log", "var onFrame", "made.onFrame", "init(title:"],
                     "FilmMap": ["groundPoint(", "logoFrames(", "shownMoves", "drawnForProof", "lightNotes", "noteLight(", "lightHead",
                                 "largestLiftStep", "misreadLifts"],
                     "FilmMap+Light": ["lightNotes", "noteLight(", "lightHead"]]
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
        let cut = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPictureCut.swift"))
        #expect(cut.contains("GenerateAttentionBasedSaliencyImageRequest()"))
        #expect(!cut.contains("isNetworkAccessAllowed"))
    }
}
