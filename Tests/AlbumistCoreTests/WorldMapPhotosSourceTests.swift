import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistCore

/// Which photos the map for laypeople shows where it picks a few (Fuchs' iPhone 30.11.2026: the
/// film showed a station's first three photos by time, and a trip's thumbnail was its first
/// photo, a screenshot or a card as well). The order is `TripPhotos.preview` (tested in
/// `TripPhotosTests`); this checks that the map's views take it. Read as source: the app builds
/// only on a Mac.
@Suite("World map photos")
struct WorldMapPhotosSourceTests {
    @Test func theFilmAndTheListShowTheBestPhotos() throws {
        let film = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/TripFlightView.swift"))
        // The best first; the next when Photos no longer has one on the iPhone (second check 2.12.2026, K1).
        #expect(film.contains("self.photos = film.stations.map { photos.best(ofPlaces: $0.placeIndices, limit: FilmPictures.choices) }"))
        #expect(!film.contains("photos(ofPlaces:"))
        let pictures = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPictures.swift"))
        let load = try #require(AppSource.body(of: "private func load", in: pictures))
        #expect(load.contains("self.choice[stop] = index + 1") && load.contains("self.unanswered.insert(stop)"))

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
        // The film's clock is the screen's (only the test build's Mac proof may play it slower, `proofTime`).
        #expect(tick.contains("let screen = link.targetTimestamp") && tick.contains("let now = screen"))
        // What each frame shows comes from the film's clock and the hidden map together (`FilmPlayback`, played on
        // Linux against a slow map), given whether Apple's map has drawn the camera it was given last.
        #expect(tick.contains("var drawn = map.isDrawnForView"))
        // Beginning A starts once the paper's line has its place on the map (`FilmTimeline.longestReady`, played on
        // Linux; Mac run 47211920293: placed from the map's first picture, the line moved 6.7 points as the light drew it).
        // The combined film (film review 4.12.2026) also waits for its first photo, which opens it (`mayStart`).
        let worked = "let frame = playback.frame(at: now, drawn: drawn, ready: mayStart)"
        #expect(tick.contains(worked))
        let mayStart = try #require(AppSource.body(of: "fileprivate var mayStart: Bool", in: player))
        #expect(mayStart.contains("(flight.paperRoute == nil || map.paperRoute != nil) && (!flight.opensOnPhoto || pictures.large[0] != nil"))
        // Under the cover the app measures where the map draws the stop the hidden map looks at (`FilmAim`, Mac proof
        // 2.12.2026: Apple aims at its own height of the ground); a changed aim is a new picture, not drawn yet.
        #expect(tick.contains("if drawn, let stop = playback.stopToAim, let below = map.below(ofStop: stop) {"))
        #expect(tick.contains("if playback.measureAim(stop: stop, below: below, height: Double(map.view.bounds.height), at: now) {"))
        #expect(tick.contains("drawn = false"))
        // While the map shows the film's camera, where it draws the point that camera looks at, read before the frame
        // is worked out: the next camera Apple gets keeps that point in the middle (`FilmFollow`, played on Linux
        // against a map that aims above or below its ground; the fifth recording: a stop arrived far above the middle).
        let focus = try #require(tick.range(of: "if let focus { playback.measureFocus(below: focus, height: Double(map.view.bounds.height)) }"))
        let frame = try #require(tick.range(of: worked))
        #expect(tick.contains("let focus = map.focusBelow()") && focus.upperBound <= frame.lowerBound)
        #expect(tick.contains("show(frame, screenTime: now)"))
        // The map gets the camera as Apple is to take it: the film's, lifted where Apple aims (`FilmPlayback.appleCamera`).
        #expect(player.contains("map.show(frame, camera: playback.appleCamera, time: playback.time)"))
        // The report counts the frames from the film's start on, not while building the map holds the screen.
        #expect(tick.contains("if playback.isWarm {"))
        #expect(player.contains("link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)"))
        let map = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmMap.swift"))
        #expect(map.contains("view.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)"))
        let show = try #require(AppSource.body(of: "func show(_ frame: FilmFrame, camera: FilmCamera, time: Double)", in: map))
        #expect(show.contains("show(camera)"), "the map gets the film's camera as Apple aims")
        // The invisible marker stands on the point the film's own camera looks at, not the one given to Apple.
        #expect(show.contains("let center = frame.camera.center"))
        #expect(map.contains("guard let shownCamera, let marker = view.view(for: focus), marker.superview != nil else { return nil }"))
        #expect(map.contains("isDrawn = fullyRendered"))
        // The line is a layer of its own over the map, drawn in every frame (Fable's idea 1 „Lichtlinie über der Karte“,
        // film demo 3.12.2026), no longer a line MapKit draws.
        #expect(show.contains("showLight(frame, camera: camera, time: time, now: now)") && !map.contains("MKPolylineRenderer"))
        #expect(map.contains("view.isUserInteractionEnabled = false"))
        // The camera is set only when it moves, or the map never says it has drawn everything.
        #expect(map.contains("if let shown = shownCamera, Self.same(shown, camera) { return }"))
    }

    /// The light line (Fable's idea 1, film demo 3.12.2026) goes exactly up to the film's share of each leg: through the
    /// markers along the way before it, and the point the film's line has reached (Fuchs 2.12.2026: „Der Orange Strich
    /// sollte nie schneller als die Kamera sein“; on Linux `TripFlightTests`, the line never ahead of the camera). Before
    /// it, MapKit drew the line, and the second check of 2.12.2026 (M2) tested the part of the map drawn again.
    @Test func theLineGrowsUpToTheFilmsShare() throws {
        let map = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmMap.swift"))
        let light = try #require(AppSource.body(of: "fileprivate func showLight(", in: map))
        #expect(light.contains("let tip = frame.lineTips[index], opacity = frame.lineOpacities[index]"))
        #expect(light.contains("for (marker, share) in shares.enumerated() where share < tip {"))
        #expect(light.contains("spots.append(spot(leg.point(along: tip), lift: tipLift, share: tip, camera: camera))"))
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
        #expect(view.contains("TripFlight(stops: stops, home: home, lens: FilmLens(width: size.width, height: size.height), calm: calm,"))
        #expect(view.contains("bloom: bloom, pairs: pairs, opening: opening, ending: ending, titles: titles, legLines: legLines,"))
        // Fable's idea 9: the whole trip above the closing titles, measured on a hidden copy of them before the film is
        // worked out (blind critique 3.12.2026, finding 1).
        #expect(view.contains(".task(id: FilmScreen(size: screen, titles: titlesTop)) { await prepare() }"))
        #expect(view.contains("onAgain: {}, onBand: { titlesTop = $0 })"))
        #expect(view.contains("let size = screen, calm = reduceMotion, stops = request.stops, home = request.home, bloom = request.bloom"))
        #expect(view.contains("if scenePhase != .active { player?.pause() }"))
        #expect(view.contains(".onDisappear { player?.stop() }"))
        let world = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapView.swift"))
        #expect(world.contains("if playing == nil { map } else { Color.black }"))
        #expect(world.contains("TripFlightView(request: playing) {"))
    }

    /// Second check, 2.12.2026 (K11): "Nochmal" for a trip that is gone or no film any more (a new analysis meanwhile)
    /// goes back to the map instead of leaving the film's last picture standing still.
    @Test func againWithoutTheTripGoesBackToTheMap() throws {
        let world = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapView.swift"))
        #expect(world.contains("if let id = playing.tripID, let trip = data.trip(id), data.film(trip).kind == .film { play(trip) } else { stopFilm() }"))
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
        #expect(end.contains(".padding(.top, fade)") && end.contains("FilmEndBand(fade: fade, opacity: band, cover: cover)"))
        // The magazine's finale (blind critique 4.12.2026): under the last photo the band reaches the screen's edge, as
        // there is no logo of Apple's to keep free; over the map it ends above the logo as before.
        let band = try #require(AppSource.body(of: ["private struct FilmEndBand", "var body"], in: titles))
        #expect(band.contains(".black.opacity(opacity * cover)") && band.contains(".offset(y: Self.below)"))
        let closing = try #require(AppSource.body(of: ["struct FilmClosingTitles", "var body"], in: titles))
        #expect(closing.contains("cover: player.lineup.finalPhoto"))
        #expect(end.contains("ScrollView { words }"))
        let map = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmMap.swift"))
        #expect(map.contains("static let largestType = DynamicTypeSize.accessibility1"))
        #expect(map.contains("static let controlsClearance: CGFloat = 72"))
        let facts = try #require(AppSource.body(of: ["struct FilmFactsRow", "private func item"], in: titles))
        #expect(facts.contains("typeSize.isAccessibilitySize ? Font.title3 : Font.title"))
        #expect(facts.contains("FilmStyle.warmWhite.opacity(contrast == .increased ? 1 : 0.75)"))
        let view = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/TripFlightView.swift"))
        let photo = try #require(AppSource.body(of: ["struct FilmPhotoContent", "var body"], in: view))
        #expect(photo.contains("FilmScrim().opacity(scrim)"))
        let scrim = try #require(AppSource.body(of: ["struct FilmScrim", "var body"], in: view))
        #expect(scrim.contains("increased ? 0.6 : 0.45") && scrim.contains("increased ? 0.8 : 0.7"))
        // Contrast audit 4.12.2026 ("Reykjavík" at the largest size, 64 % down, 0.49 of the wash, failed twice; main's fix
        // in PR #95, Z114): at the accessibility sizes the wash starts higher and is darker, at least 4.5:1 over a white
        // photo from 40 % down.
        #expect(scrim.contains("let stops = typeSize.isAccessibilitySize"))
        #expect(scrim.contains("Gradient.Stop(color: .clear, location: 0.1)"))
        #expect(scrim.contains("Gradient.Stop(color: .black.opacity(increased ? 0.7 : 0.55), location: 0.35)"))
        #expect(scrim.contains("Gradient.Stop(color: .black.opacity(increased ? 0.85 : 0.75), location: 0.6)"))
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
        // That side is read where the buttons are given their size, so the cap sits around them as well (Mac run
        // 47196972110 at the largest text: about 125 points, over beginning A's top line).
        #expect(view.filter { !$0.isWhitespace }.contains("FilmControls(player:player,pausedEarly:pausedEarly!=nil,onEarlyPause:pauseEarly,"
                                                           + "onClose:close).dynamicTypeSize(...DynamicTypeSize.xxxLarge)"))
    }

    /// Fable's beginning B „Mitten hinein“ (version 2 „Reisemagazin“): VoiceOver hears the trip's name, time and numbers
    /// as one, the words grow only up to the film's largest size (set where the card is shown, so its `@ScaledMetric`
    /// reads it), they are darker with Increase Contrast, and with Reduce Motion the title card shows instead.
    @Test func beginningBSpeaksAndStaysReadable() throws {
        let midst = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmMidstCard.swift"))
        let card = try #require(AppSource.body(of: ["struct FilmMidstCard", "var body"], in: midst))
        #expect(card.contains(".accessibilityElement(children: .ignore)") && card.contains(".allowsHitTesting(false)"))
        #expect(card.contains("FilmTexts.spokenTitle(name: parts.name, when: parts.when, facts: request.facts)"))
        #expect(card.contains("increased ? FilmStyle.veilInkIncreased : FilmStyle.veilInk"))
        let view = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/TripFlightView.swift"))
        let squeezed = view.filter { !$0.isWhitespace }
        #expect(squeezed.contains("elseifrequest.opening==.midst,!reduceMotion,(player?.flight.opening??.midst)==.midst{"
                                  + "FilmMidstCard(request:request,player:player).dynamicTypeSize(...FilmStyle.largestType)"))
    }

    /// Fable's version 2 „Reisemagazin“ (idea 8: „Im Flug steht unten klein …“; „VoiceOver spricht dieselbe Zeile“): the
    /// line in a flight is worded from the trip's own days and way, VoiceOver hears it, and it keeps readable with larger
    /// text and increased contrast; at the high point the caption says why it is one.
    @Test func theFlightLinesSpeakAndStayReadable() throws {
        let texts = AppSource.code(try AppSource.read("App/Albumist/Map/World/FilmTexts.swift"), keepStrings: true)
        let leg = try #require(AppSource.body(of: "static func leg(days: Int?, day: Int?, meters: Double)", in: texts)).filter { !$0.isWhitespace }
        #expect(leg.contains("guardletdays,days>0else{returnString(localized:\"\\(distance)weiter\")}"))
        #expect(leg.contains("ifdays==1,letday{returnString(localized:\"Tag\\(day)\")+\"·\"+distance}"))
        #expect(leg.contains("returnjump(days:days,meters:meters)"))
        let view = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/TripFlightView.swift")).filter { !$0.isWhitespace }
        #expect(view.contains("titles:titles,legLines:legLines,highlight:highlight,lineupPhotos:lineupPhotos,wholeFirst:wholeFirst,ride:ride,passing:passing,"
                              + "combined:combined,longerCaptions:longerCaptions,beginning:beginning)"))
        #expect(view.contains("captions:request.shownCaptions(flight),jumpWords:request.jumpWords(flight),legWords:request.legWords(flight),"))
        #expect(view.contains("FilmCaption(player:player)FilmLegLineView(player:player)"))
        #expect(view.contains("shown[high].detail=FilmTexts.mostPhotos"))
        let line = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmLegLineView.swift"))
        let body = try #require(AppSource.body(of: ["struct FilmLegLineView", "var body"], in: line))
        #expect(body.contains(".accessibilityHidden(true)") && body.contains(".allowsHitTesting(false)"))
        #expect(body.contains(".dynamicTypeSize(...FilmStyle.largestType)") && body.contains(".lineLimit(1)"))
        #expect(body.contains("increased ? FilmStyle.veilInkIncreased : FilmStyle.veilInk"))
        let player = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPlayer.swift"))
        let speak = try #require(AppSource.body(of: "fileprivate func speakLeg", in: player))
        #expect(speak.contains("UIAccessibility.post(notification: .announcement, argument: legWords[line.from])"))
        #expect(player.contains("speakLeg(frame.legLine)"))
    }

    /// Fable's version 2 („Reiseflug zu Ort 2; die Linie nimmt den Farbton des nächsten Fotos an“): the app reads each
    /// photo's tone as it cuts it (`FilmTone.hue`, tested on Linux) and the line's glow goes over to it in the flight
    /// (`TripFlight.lineTone`), only where the film asks for it.
    @Test func theLineTakesThePhotosTone() throws {
        let pictures = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPictures.swift"))
        #expect(pictures.contains("return drawn ? FilmTone.hue(rgba: pixels) : nil") && pictures.contains("if let hue = cut.hue { hues[stop] = hue }"))
        let map = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmMap.swift"))
        let tint = try #require(AppSource.body(of: "private func lineTint(time: Double)", in: map))
        #expect(tint.contains("guard tonesLine, let tone = flight.lineTone(at: time) else { return nil }"))
        #expect(map.contains("feet: running ? feet() : [], tint: lineTint(time: time), hot: hot)"))
        let light = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmLight.swift"))
        #expect(light.contains("solid.tint(tint ?? FilmStyle.warmLine)"))
        let view = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/TripFlightView.swift"))
        #expect(view.contains("made.map.tonesLine = request.lineTones") && view.contains("var lineTones = false"))
    }

    /// Fable's version 2, its finale („die Fotos … lösen sich und reihen sich über dem Abspann …; das Schlussfoto liegt
    /// hell dahinter“): each photo leaves its stem from exactly where the map shows it, the row and the last photo lie
    /// between the map and the closing titles, and the last photo is kept for it.
    @Test func theFinaleLinesThePhotosUp() throws {
        let markers = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmMarkers.swift"))
        let stop = try #require(AppSource.body(of: "func show(_ marker: FilmMarker, photo image: UIImage?, standing: FilmStand, away: Bool = false, "
                                               + "stemShows: Double = 1)", in: markers))
        // The combined film's row fades its photos in (film review 4.12.2026): the stem fades as its photo goes.
        #expect(stop.contains("photo.isHidden = marker.kind != .photo || away") && stop.contains("|| length < 1 || (away && stemShows <= 0)"))
        let map = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmMap.swift"))
        let standing = try #require(AppSource.body(of: "func standingPhoto(_ index: Int) -> FilmStand?", in: map))
        #expect(standing.contains("view.convert(marker.photoFrame, from: marker)"))
        let player = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPlayer.swift"))
        #expect(player.contains("map.show(frame, camera: playback.appleCamera, time: playback.time)\n        lineup.update(frame, flight: flight, map: map)"))
        #expect(player.contains("pictures.keep(next == flight.visits.count && flight.lineupPhotos ? [next - 1] : [next, next + 1])"))
        let view = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/TripFlightView.swift")).filter { !$0.isWhitespace }
        #expect(view.contains(".accessibilityHidden(true)FilmFinalPhotoLayer(player:player)FilmNameScrim(player:player)"))
        #expect(view.contains("FilmSecondLayer(player:player).ignoresSafeArea()FilmPostcardLayer(player:player).ignoresSafeArea()"
                              + "FilmLineupLayer(player:player)FilmStyle.cover"))
        #expect(view.contains("highlight:highlight,lineupPhotos:lineupPhotos,wholeFirst:wholeFirst,ride:ride,passing:passing,combined:combined,"
                              + "longerCaptions:longerCaptions,beginning:beginning)"))
        // Probe „Streiflicht“: the postcard never takes a tap and VoiceOver hears it as an announcement, not as an element.
        let postcard = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPostcardLayer.swift"))
        let card = try #require(AppSource.body(of: ["struct FilmPostcardLayer", "var body"], in: postcard))
        #expect(card.contains(".accessibilityHidden(true)") && card.contains(".allowsHitTesting(false)"))
        #expect(player.contains("UIAccessibility.post(notification: .announcement, argument: postcardWords[card.stop])"))
        let layer = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmLineupLayer.swift"))
        for name in ["struct FilmLineupLayer", "struct FilmFinalPhotoLayer"] {
            let body = try #require(AppSource.body(of: [name, "var body"], in: layer))
            #expect(body.contains(".accessibilityHidden(true)") && body.contains(".allowsHitTesting(false)"), "\(name)")
        }
    }

    /// Fable's version 2, Ort 1 („das Foto steht erst ganz auf seinem Farbton, dann füllt es das Bild“): the first stop's
    /// whole photo is cut with it, it shows whole while its share says so (`FilmPhoto.whole`, tested on Linux) and
    /// filling the screen it is every other photo again; only where the film asks for it.
    @Test func theFirstPhotoStandsWholeFirst() throws {
        let pictures = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPictures.swift"))
        #expect(pictures.contains("let longest: CGFloat? = pairs[stop]?.form == .stacked || stop == wholeFirst || passing.contains(stop) ? wholePixels : nil"))
        let view = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/TripFlightView.swift"))
        let layer = try #require(AppSource.body(of: ["private struct FilmPhotoLayer", "var body"], in: view)).filter { !$0.isWhitespace }
        #expect(layer.contains("}elseifphoto.whole>0,letwhole=player.pictures.whole[photo.stop]{wholeFirst(photo,whole:whole,screen:proxy.size)}"
                               + "else{single(photo,screen:proxy.size)}"))
        let whole = try #require(AppSource.body(of: "private func wholeFirst(_ photo: FilmPhoto, whole: UIImage, screen: CGSize)", in: view))
        #expect(whole.contains("FilmPhoto.frame(growth: photo.growth, lift: photo.lift, whole: photo.whole, aspect: aspect"))
        #expect(whole.contains("share: photo.whole, scale: 1 + (photo.scale - 1) * (1 - photo.whole)"))
        #expect(view.contains("pairs: flight.pairs, wholeFirst: flight.wholeFirst,") && view.contains("var wholeFirst: Int?"))
        let proof = AppSource.code(try AppSource.read("App/AlbumistTests/FilmProof/FilmProofTests.swift"))
        #expect(proof.contains("request.wholeFirst = story ? 0 : nil"))
    }

    /// Second check, 2.12.2026 (K2): VoiceOver says a place without a day as the place alone (not "Ort, "), and when
    /// "Nochmal" and "Fertig" come it moves to the closing titles, before the pause button goes.
    @Test func theFilmSpeaksEachPlaceAndItsEnd() throws {
        let player = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPlayer.swift"))
        let caption = try #require(AppSource.body(of: ["struct Caption", "var spoken"], in: player))
        #expect(caption.contains("([place, detail] + note).filter { !$0.isEmpty }"))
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
        let words = ["FilmPlayer": ["FILM_", "log?(", "var log", "noteAim(", "note(", "logged", "noteMarker(", "marking", "FilmMarking",
                                    "proofTime(", "proofSpeed", "notePlaces(", "onFrame", "FilmFadeMost", "loggedPaper", "drawingSince"],
                     "TripFlightView": ["var log", "made.log", "var onFrame", "made.onFrame", "init(title:"],
                     "FilmMap": ["groundPoint(", "logoFrames(", "shownMoves", "drawnForProof", "lightNotes", "noteLight(", "lightHead",
                                 "largestLiftStep", "misreadLifts"]]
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
        #expect(sheet.contains(".presentationDetents([lowHeight, .large], selection: height)"))
        #expect(sheet.contains(".presentationBackgroundInteraction(.enabled(upThrough: lowHeight))"))
        #expect(sheet.contains(".fraction(typeSize.isAccessibilitySize ? 0.55 : 0.42)"))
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
