import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistCore

/// Film review 4.12.2026, probe 5 („große Reise mit 30 Orten“; Fuchs 4.12.2026, 20:13: „weitere Orte nur in der
/// Routenlinie und in der Übersicht“) in the app, read from its source as the rest of `WorldMapFilmSourceTests` (the app
/// is not built on Linux; the logic is tested in `FilmBigTripTests`): the request hands the places between the stops to
/// the film, the light line over the map and the paper show a small dot at each place they reached, the paper counts all
/// of them, and the Mac proof plays the Linux tests' trip (`BigTripSample`) with free photos.
extension WorldMapFilmSourceTests {
    static let film = "App/Albumist/Map/World/Film/"

    @Test func theBigTripsPlacesReachTheFilm() throws {
        let request = AppSource.code(try AppSource.read(Self.film + "FilmStart.swift"))
        // Sprint A: the request keeps the new film's plan (`FilmJourneyProfile`), which hands its places to the flight.
        let fields = try #require(AppSource.body(of: "struct FilmRequest: Identifiable", in: request)).filter { !$0.isWhitespace }
        #expect(fields.contains("varvias:[[GeoCoordinate]]{get{journeyDraft.vias}"))
        let profile = AppSource.code(try AppSource.read(Self.film + "FilmProfile.swift")).filter { !$0.isWhitespace }
        #expect(profile.contains("varvias:[[GeoCoordinate]]=[]") && profile.contains("vias:journey.vias(geometry:geometry),"))
        // The photos on the way lead the line, they are no places (23.12.2026: „33 Orte“ on a trip to 3).
        #expect(profile.contains("places:journey.vias(geometry:geometry),") && profile.contains("made.vias=journey.routeWaypoints(")
                && !profile.contains("made.places="))
        #expect(profile.contains("beginning:plan.beginning,vias:plan.vias,places:plan.places,roads:roads,edition:.journey)"))
    }

    /// Apple's map is asked for the roads between the points the film lands at, worked out from the same wishes as the film itself
    /// (Z473, Z474), through places of photos only, never through points of the smooth line (Z470), and with both homes (Z469).
    /// What that means is tested in `FilmRoadLandingTests`, `FilmRoadTests` and `FilmExactPlaceTests`.
    @Test func theRoadsAreAskedForWhereTheFilmLands() throws {
        func code(_ file: String) throws -> String { AppSource.code(try AppSource.read(Self.film + file)).filter { !$0.isWhitespace } }
        let profile = try code("FilmProfile.swift")
        #expect(profile.contains("made.seen=journey.seenOnTheWay(geometry:geometry,photos:photos)"))
        #expect(profile.contains("FilmLandings(stops,passing:passing,highlight:highlight,pairs:pairs,wholeFirst:wholeFirst,combined:combined)"))
        let flight = try #require(profile.range(of: "case.journey(letplan):returnTripFlight(")).upperBound
        for wish in ["passing:plan.passing,", "highlight:plan.highlight,", "pairs:plan.pairs,", "wholeFirst:plan.wholeFirst,", "combined:plan.combined,"] {
            #expect(profile[flight...].contains(wish), "the film is made from another wish than its landings: \(wish)")
        }
        let view = try code("TripFlightView.swift")
        #expect(view.contains("letlandings=journey&&!calm?plan?.landings(enrichedStops):nil"
                              + "letroads=ifletown=request.ownRoads{own}else{awaitFilmRoads.between(landings,seen:plan?.seen??[],homes:request.homes)"))
        #expect(view.contains("Task.detached(priority:.userInitiated){[stops=enrichedStops]in"))
        let roads = try code("FilmRoads.swift")
        #expect(roads.contains("guardisOn,!Task.isCancelled,letlandingselse{return[]}letasks=FilmRoadAsk.all(landings,seen:seen,homes:homes)"))
        #expect(try code("FilmRequest+Journey.swift").contains("self.homes=homes"))
    }

    /// On the map: a dot at each place a leg's line has reached (`FilmRoute.Leg.placesReached`), where the map draws the line
    /// through it (each place is one of its leg's markers, `FilmLight.supports(through:samples:)`), as strongly as the leg.
    @Test func theLightLineShowsADotAtEveryPlaceItReached() throws {
        let map = AppSource.code(try AppSource.read(Self.film + "FilmMap+Light.swift"))
        let show = try #require(AppSource.body(of: "func showLight(", in: map))
        #expect(show.contains("let dots = placeDots(frame, camera: camera, now: now, offset: offset)") && show.contains("dots: dots,"))
        let dots = try #require(AppSource.body(of: "private func placeDots(", in: map))
        #expect(dots.contains("for index in frame.lineTips.indices where index < flight.route.legs.count && index < supports.shares.count {"))
        #expect(dots.contains("let reached = leg.placesReached(frame.lineTips[index])"))
        #expect(dots.contains("guard !reached.isEmpty, opacity > 0.001 else { continue }"))
        #expect(dots.contains("guard let point = linePoint(index, along: along, camera: camera, now: now),"))
        // On the road where the line follows one (Fuchs 22.12.2026), else straight between the markers.
        let road = AppSource.code(try AppSource.read(Self.film + "FilmMap+Road.swift"))
        let onLine = try #require(AppSource.body(of: "func linePoint(", in: road))
        #expect(onLine.contains("if let road = road(index, camera: camera, now: now) { return onScreen(road.point(along), share: along) }"))
        #expect(onLine.contains("lifts = FilmLight.lifted(supports.freshLifts(index, now: now), shares: shares)"))
        #expect(onLine.contains("return spot(flight.route.legs[index].point(along: along), "
                                + "lift: FilmLight.lift(at: along, lifts: lifts, shares: shares), share: along,"))
        #expect(dots.contains("FilmLight.dotShows(point, width: width, height: height) else { continue }"))
        #expect(dots.contains("dots.add(CGPoint(x: point.x + offset.x, y: point.y + offset.y), opacity: opacity)"))
        let light = AppSource.code(try AppSource.read(Self.film + "FilmLight.swift"))
        // Sprint B: the light is drawn with Metal (`FilmLight`); the dots are kept from the last frame that had them and
        // drawn solid and fading, as strongly as their leg.
        #expect(light.contains("if dots != nil { cachedDots = activeDots }"))
        #expect(light.contains("let activeDots = dots ?? cachedDots") && light.contains("for pt in activeDots.solid {"))
        #expect(light.contains("if !activeDots.fading.isEmpty, activeDots.fadingOpacity > 0.001 {") && light.contains("for pt in activeDots.fading {"))
        // On the light drawn map as the line's dark core, so they read there as it does.
        #expect(light.contains("let dotFillColor = darkCore ?? FilmStyle.warmLine"))
        let parts = AppSource.code(try AppSource.read(Self.film + "FilmLightParts.swift"))
        let add = try #require(AppSource.body(of: ["struct FilmLightDots", "mutating func add("], in: parts))
        #expect(add.contains("if opacity >= 0.999 {") && add.contains("fadingOpacity = max(fadingOpacity, opacity)"))
    }

    /// On the paper: a small dot at each place the line ran through (`FilmPaperRoute.viasReached`), under the stops' dots,
    /// and „Orte“ counting every place the light reached (`FilmOpeningFrame.places`), up to all 30.
    @Test func thePaperDrawsAndCountsEveryPlace() throws {
        let card = AppSource.code(try AppSource.read(Self.film + "FilmOpeningCard.swift"))
        #expect(card.contains("FilmPlacesCount(count: frame?.places ?? 0, ink: ink, increased: increased)"))
        #expect(!card.contains("FilmPlacesCount(count: frame?.reached"))
        let line = try #require(AppSource.body(of: ["private struct FilmPaperLine", "var body"], in: card))
        let vias = try #require(line.range(of: "Self.drawVias(route.viasReached(frame.drawn).map { shown(route.points[$0]) }, line: line, in: &context)"))
        let stops = try #require(line.range(of: "for (stop, index) in route.stops.prefix(frame.reached).enumerated() {"))
        #expect(vias.upperBound < stops.lowerBound)
        let draw = try #require(AppSource.body(of: "private static func drawVias(", in: card))
        #expect(draw.contains("context.fill(Path(ellipseIn: dot.insetBy(dx: -1.5, dy: -1.5)), with: .color(FilmStyle.paper))"))
        #expect(draw.contains("context.fill(Path(ellipseIn: dot), with: .color(line))"))
    }

    /// The Mac proof plays the big trip only there (`FilmProofGate`), as the combined film on the drawn map, from the
    /// Linux tests' trip; every photo it plays lies next to it and is listed with its free licence (`FOTOS.md`).
    /// Second check of #120 (4.12.2026): in one line a long name broke the postcard's words as „Castellina in Chianti ·
    /// Tag“ over a lonely „18“, and they stood 1.0 s, 30 characters a second. The postcard shows the place on one line and
    /// its day on the next, and the film knows their characters (`TripFlight.passCard(letters:)`, tested on Linux in
    /// `TripFlightPassTests.wordsStandLongEnough`); VoiceOver still hears them in one. Only in the new film.
    @Test func thePostcardShowsThePlaceOverItsDay() throws {
        let texts = AppSource.code(try AppSource.read("App/Albumist/Map/World/FilmTexts.swift"), keepStrings: true)
        let lines = try #require(AppSource.body(of: "static func postcardLines(place: String, day: Int?) -> [String]", in: texts))
        #expect(lines.contains("[place] + (day.map { [String(localized: \"Tag \\($0)\")] } ?? [])"))
        let spoken = try #require(AppSource.body(of: "static func postcard(place: String, day: Int?) -> String", in: texts))
        #expect(spoken.contains("postcardLines(place: place, day: day).joined(separator: \" · \")"))
        let layer = AppSource.code(try AppSource.read(Self.film + "FilmPostcardLayer.swift"))
        // Sprint A: the place takes up to two lines in the editorial type, its day one line under it.
        #expect(layer.contains("@ScaledMetric(relativeTo: .headline) private var placeSize: CGFloat = 17"))
        let card = try #require(AppSource.body(of: ["struct FilmPostcardLayer", "var body"], in: layer)).filter { !$0.isWhitespace }
        #expect(card.contains("Text(verbatim:place).font(FilmStyle.editorialFont(size:placeSize,weight:.semibold)).lineLimit(2).minimumScaleFactor(0.55)"))
        #expect(card.contains("iflines.count>1{Text(verbatim:lines[1])") && !card.contains("postcardWords"))
        let view = AppSource.code(try AppSource.read(Self.film + "TripFlightView.swift"))
        let prepare = try #require(AppSource.body(of: "func prepare(", in: view)).filter { !$0.isWhitespace }
        #expect(prepare.contains("letpostcards=journey?request.postcardLines(count:stops.count):[]"))
        #expect(prepare.contains("letpostcardLengths=Dictionary(uniqueKeysWithValues:passing.filter{postcards.indices.contains($0)}"
                                 + ".map{($0,postcards[$0].joined().count)})"))
        #expect(prepare.contains("letpassing=plan?.passing??[]"))
        #expect(prepare.contains("postcardLengths:postcardLengths,accessibilityText:accessibilityText,roads:roads)"))
        #expect(prepare.contains("postcardWords:journey?request.postcardWords(flight):[],postcardLines:postcards,"))
    }

    @Test func theMacProofPlaysTheBigTrip() throws {
        let path = "App/AlbumistTests/FilmProof/"
        let proof = AppSource.code(try AppSource.read(path + "FilmProofTests+BigTrip.swift"), keepStrings: true)
        let test = try #require(AppSource.body(of: "func testGrosseReise() async throws", in: proof))
        #expect(test.drop { $0 == "{" || $0.isWhitespace }.hasPrefix("try FilmProofGate.require()\n"))
        #expect(test.contains("FilmMap.drawnForProof = true") && test.contains("defer { FilmMap.drawnForProof = false }"))
        #expect(test.contains("let places = BigTripSample.places") && test.contains("let choice = FilmChoice.choose(places.map {"))
        #expect(test.contains("request.vias = choice.vias.map { $0.map { places[$0].coordinate } }"))
        #expect(test.contains("request.passing = choice.passing") && test.contains("request.highlight = high"))
        #expect(test.contains("request.combined = true") && test.contains("request.ride = true"))
        #expect(test.contains("FilmFacts(days: BigTripSample.days, places: places.count, photos: BigTripSample.photos,"))
        #expect(test.contains("try await play(request, label: \"grosse-reise\", clock: true)"))
        let fotos = try AppSource.read(path + "FOTOS.md")
        let names = ["florenz", "san-gimignano", "castellina", "siena", "asciano", "montalcino", "san-quirico", "san-quirico-zypressen",
                     "monticchiello", "montepulciano", "pienza"]
        for name in names {
            #expect(proof.contains("\"\(name)\""), "\(name) is not in the probe")
            #expect(FileManager.default.fileExists(atPath: AppSource.root.appendingPathComponent(path + name + ".jpg").path), "\(name).jpg")
            let row = fotos.split(separator: "\n").first { $0.hasPrefix("| \(name).jpg |") }
            #expect(row.map { $0.contains("| CC0 |") && $0.contains("https://commons.wikimedia.org/wiki/File:") } == true, "\(name) in FOTOS.md")
        }
    }
}
