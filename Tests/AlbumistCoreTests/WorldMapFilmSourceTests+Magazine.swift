import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistCore

/// Fable's version 2 „Reisemagazin“ and its finale in the app (film demo 3.12.2026): beginning B, the lines in the
/// flights, the line in the photos' tones, the photo row at the end and the first photo standing whole, read from the
/// app's source as the rest of `WorldMapFilmSourceTests` (the app is not built on Linux).
extension WorldMapFilmSourceTests {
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
        // Sprint A: with Reduce Motion the film has no plan of the new film (`FilmProfile.resolved`), so the title card shows.
        #expect(squeezed.contains("letactivePlan=request.resolvedProfile(reduceMotion:reduceMotion).journeyPlan"))
        #expect(squeezed.contains("elseifactivePlan?.opening==.midst,(player?.flight.opening??.midst)==.midst{"
                                  + "FilmMidstCard(request:request,player:player)"))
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
        let stage = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmStage.swift")).filter { !$0.isWhitespace }
        let profile = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmProfile.swift")).filter { !$0.isWhitespace }
        #expect(profile.contains("titles:titles,legLines:plan.legLines,highlight:plan.highlight,lineupPhotos:plan.lineupPhotos,"
                                 + "wholeFirst:plan.wholeFirst,ride:plan.ride,passing:plan.passing,postcardLengths:postcardLengths,"
                                 + "combined:plan.combined,longerCaptions:plan.combined&&accessibilityText,beginning:plan.beginning,"
                                 + "vias:plan.vias,places:plan.places,roads:roads,edition:.journey)"))
        #expect(view.contains("captions:request.shownCaptions(flight),jumpWords:request.jumpWords(flight),legWords:request.legWords(flight),"))
        // The new film's line only (E30-42).
        #expect(stage.contains("FilmCaption(player:player)ifjourney{FilmLegLineView(player:player)"))
        // The film's request words the captions; it lives with the free films' gate (FilmStart.swift).
        let start = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmStart.swift"))
        let request = start.filter { !$0.isWhitespace }
        #expect(request.contains("shown[high].detail=FilmTexts.mostPhotos"))
        // The way as the line runs, through the places between the stops (second check of #120; tested on Linux in
        // `FilmBigTripTests.legWordsAlongTheWay`), not straight from stop to stop.
        let words = try #require(AppSource.body(of: "func legWords(_ flight: TripFlight) -> [String]", in: start)).filter { !$0.isWhitespace }
        #expect(words.contains("FilmTexts.leg(days:gap(from:from,to:from+1),day:day,meters:flight.legMeters(from:from))"))
        #expect(!words.contains("GeoMath"))
        let line = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmLegLineView.swift"))
        let body = try #require(AppSource.body(of: ["struct FilmLegLineView", "var body"], in: line))
        #expect(body.contains(".accessibilityHidden(true)") && body.contains(".allowsHitTesting(false)"))
        // Sprint A: the line grows with every text size and takes two lines where one does not hold it.
        #expect(body.contains(".lineLimit(2)"))
        #expect(body.contains("increased ? FilmStyle.veilInkIncreased : FilmStyle.veilInk"))
        let player = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPlayer.swift"))
        let frames = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPlayer+Frame.swift"))
        let speak = try #require(AppSource.body(of: "func speakLeg", in: frames))
        #expect(speak.contains("UIAccessibility.post(notification: .announcement, argument: legWords[line.from])"))
        #expect(player.contains("speakLeg(frame.legLine)"))
    }

    /// Fable's version 2 („Reiseflug zu Ort 2; die Linie nimmt den Farbton des nächsten Fotos an“): the app reads each
    /// photo's tone as it cuts it (`FilmTone.hue`, tested on Linux) and the line's glow goes over to it in the flight
    /// (`TripFlight.lineTone`), only where the film asks for it.
    @Test func theLineTakesThePhotosTone() throws {
        let pictures = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPictures.swift"))
        let cut = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPictureCut.swift"))
        #expect(cut.contains("return drawn ? FilmTone.hue(rgba: pixels) : nil") && pictures.contains("if let hue = cut.hue { hues[stop] = hue }"))
        let map = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmMap+Light.swift"))
        let tint = try #require(AppSource.body(of: "private func lineTint(time: Double)", in: map))
        #expect(tint.contains("guard tonesLine, let tone = flight.lineTone(at: time) else { return nil }"))
        #expect(map.filter { !$0.isWhitespace }.contains("feet:running?feet():[],tint:lineTint(time:time),"))
        let light = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmLight.swift"))
        #expect(light.contains("let glowTone = tint ?? FilmStyle.warmLine"))
        let view = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/TripFlightView.swift"))
        let request = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmStart.swift"))
        #expect(view.contains("let tonesLine = plan?.lineTones == true") && view.contains("made.map.tonesLine = tonesLine"))
        #expect(request.contains("var lineTones: Bool {"))
        // Only then is each photo's tone read (E30-42: today's film reads none, as main).
        #expect(view.contains("passing: flight.passing, readsTones: tonesLine,"))
        #expect(cut.contains("let readHue = tone ? hue(large) : nil") && pictures.contains("tone: readsTones,"))
    }

    /// Fable's version 2, its finale („die Fotos … lösen sich und reihen sich über dem Abspann …; das Schlussfoto liegt
    /// hell dahinter“): each photo leaves its stem from exactly where the map shows it, the row and the last photo lie
    /// between the map and the closing titles, and the last photo is kept for it.
    @Test func theFinaleLinesThePhotosUp() throws {
        let markers = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmMarkers.swift"))
        let stop = try #require(AppSource.body(of: "func show(\n        _ marker: FilmMarker,\n        photo image: UIImage?,\n        standing: FilmStand,",
                                               in: markers))
        // The combined film's row fades its photos in (film review 4.12.2026): the stem fades as its photo goes.
        #expect(stop.contains("let photoAlpha = away ? stemShows : (1 - nodeShare)"))
        #expect(stop.contains("photo.isHidden = marker.kind != .photo || photoAlpha <= 0.01"))
        let points = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmMap+Points.swift"))
        let standing = try #require(AppSource.body(of: "func standingPhoto(_ index: Int) -> FilmStand?", in: points))
        #expect(standing.contains("view.convert(marker.photoFrame, from: marker)"))
        // The new film only (E30-42): `showJourney`, after the map has its frame.
        let player = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPlayer.swift"))
        let shown = try #require(AppSource.body(of: "private func show(_ frame: FilmFrame, screenTime: Double?)", in: player))
        let mapShown = try #require(shown.range(of: "map.show(frame, camera: map.isOwn ? frame.camera : playback.appleCamera, time: playback.time)"))
        let parts = try #require(shown.range(of: "if flight.edition == .journey { showJourney(frame, screenTime: screenTime) }"))
        #expect(mapShown.upperBound <= parts.lowerBound)
        let journey = try #require(AppSource.body(of: "private func showJourney(_ frame: FilmFrame, screenTime: Double?)", in: player))
        #expect(journey.contains("lineup.update(frame, flight: flight, map: map, time: playback.time)"))
        // The last photo is kept for the finale (`FilmPlayer.keptStops`, Sprint A: with the lineup's photos).
        let frames = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPlayer+Frame.swift"))
        #expect(frames.contains("pictures.keep(Self.keptStops(") && frames.contains("lineupPhotos: flight.lineupPhotos,"))
        let stage = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmStage.swift")).filter { !$0.isWhitespace }
        #expect(stage.contains("FilmBackdropLayer(player:player)ifjourney{FilmFinalPhotoLayer(player:player)FilmNameScrim(player:player)"))
        #expect(stage.contains("FilmSecondLayer(player:player).ignoresSafeArea()FilmPostcardLayer(player:player).ignoresSafeArea()"
                              + "FilmLineupLayer(player:player)}TravelBookFarewellLayer(player:player)FilmCoverLayer(motion:player.motion)"))
        let profile = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmProfile.swift")).filter { !$0.isWhitespace }
        #expect(profile.contains("highlight:plan.highlight,lineupPhotos:plan.lineupPhotos,wholeFirst:plan.wholeFirst,ride:plan.ride,"))
        // Probe „Streiflicht“: the postcard never takes a tap and VoiceOver hears it as an announcement, not as an element.
        let postcard = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPostcardLayer.swift"))
        let card = try #require(AppSource.body(of: ["struct FilmPostcardLayer", "var body"], in: postcard))
        #expect(card.contains(".accessibilityHidden(true)") && card.contains(".allowsHitTesting(false)"))
        #expect(frames.contains("UIAccessibility.post(notification: .announcement, argument: postcardWords[card.stop])"))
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
        #expect(pictures.contains("let needsWhole = pairs[stop]?.form == .stacked || stop == wholeFirst || passing.contains(stop) || showcases[stop] != nil"))
        // Also for a photo that swings on its card (Fuchs 22.12.2026).
        #expect(pictures.contains("whole: needsWhole || swings ? wholePixels : nil,"))
        let view = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/TripFlightView.swift"))
        let layers = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmPhotoLayers.swift"))
        let layer = try #require(AppSource.body(of: ["struct FilmPhotoLayer", "var body"], in: layers)).filter { !$0.isWhitespace }
        #expect(layer.contains("}elseifphoto.whole>0,player.flight.wholeFirst==photo.stop,letwhole=player.pictures.whole[photo.stop]{"
                               + "wholeFirst(photo,whole:whole,screen:proxy.size)}"))
        let whole = try #require(AppSource.body(of: "private func wholeFirst(_ photo: FilmPhoto, whole: UIImage, screen: CGSize)", in: layers))
        #expect(whole.contains("FilmPhoto.frame(growth: photo.growth, lift: photo.lift, whole: photo.whole, aspect: aspect"))
        #expect(whole.contains("share: photo.whole,") && whole.contains("scale: 1 + (photo.scale - 1) * (1 - photo.whole),"))
        let request = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmStart.swift"))
        #expect(view.contains("wholeFirst: flight.wholeFirst,") && request.contains("var wholeFirst: Int? {"))
        let proof = AppSource.code(try AppSource.read("App/AlbumistTests/FilmProof/FilmProofTests.swift"))
        #expect(proof.contains("request.wholeFirst = story ? 0 : nil"))
    }
}
