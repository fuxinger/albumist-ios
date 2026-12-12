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
        let fields = try #require(AppSource.body(of: "struct FilmRequest: Identifiable", in: request)).filter { !$0.isWhitespace }
        #expect(fields.contains("varvias:[[GeoCoordinate]]=[]"))
        let view = AppSource.code(try AppSource.read(Self.film + "TripFlightView.swift"))
        let prepare = try #require(AppSource.body(of: "func prepare(", in: view)).filter { !$0.isWhitespace }
        #expect(prepare.contains("letvias=request.vias"))
        #expect(prepare.contains("combined:combined,longerCaptions:longerCaptions,beginning:beginning,vias:vias,edition:edition)"))
    }

    /// On the map: a dot at each place a leg's line has reached (`FilmRoute.Leg.viasReached`), where the map draws the line
    /// through it (each place is one of its leg's markers, `FilmLight.supports(through:samples:)`), as strongly as the leg.
    @Test func theLightLineShowsADotAtEveryPlaceItReached() throws {
        let map = AppSource.code(try AppSource.read(Self.film + "FilmMap+Light.swift"))
        let show = try #require(AppSource.body(of: "func showLight(", in: map))
        #expect(show.contains("light.show(dots: placeDots(frame, camera: camera, now: now, offset: offset))"))
        let dots = try #require(AppSource.body(of: "private func placeDots(", in: map))
        #expect(dots.contains("for index in frame.lineTips.indices where index < flight.route.legs.count && index < supports.shares.count {"))
        #expect(dots.contains("let reached = leg.viasReached(frame.lineTips[index])"))
        #expect(dots.contains("guard !reached.isEmpty, opacity > 0.001 else { continue }"))
        #expect(dots.contains("let lifts = FilmLight.lifted(supports.freshLifts(index, now: now), shares: shares)"))
        #expect(dots.contains("let lift = FilmLight.lift(at: share, lifts: lifts, shares: shares)"))
        #expect(dots.contains("guard let point = spot(leg.point(along: share), lift: lift, share: share, camera: camera),"))
        #expect(dots.contains("FilmLight.dotShows(point, width: width, height: height) else { continue }"))
        #expect(dots.contains("dots.add(CGPoint(x: point.x + offset.x, y: point.y + offset.y), opacity: opacity)"))
        let light = AppSource.code(try AppSource.read(Self.film + "FilmLight.swift"))
        let shown = try #require(AppSource.body(of: "func show(dots shown: FilmLightDots)", in: light))
        #expect(shown.contains("dots.path = Self.dotsPath(shown.solid)") && shown.contains("fadingDots.path = Self.dotsPath(shown.fading)"))
        #expect(shown.contains("fadingDots.opacity = Float(shown.fadingOpacity)"))
        // In the line's layers, so the photos' mask and the cut-out round Apple's logo keep them off as they keep the line;
        // over the line, under the light running along it at the end.
        let setup = try #require(AppSource.body(of: "override init(frame: CGRect)", in: light))
        let line = try #require(setup.range(of: "for part in [solid, fading] { part.add(to: lines) }"))
        let dot = try #require(setup.range(of: "lines.addSublayer(shape)"))
        let run = try #require(setup.range(of: "for part in [trailFaint, trail] { part.add(to: lines) }"))
        #expect(line.upperBound < dot.lowerBound && dot.upperBound < run.lowerBound)
        #expect(setup.contains("for shape in [dots, fadingDots] {"))
        // On the light drawn map as the line's dark core, so they read there as it does.
        let core = try #require(AppSource.body(of: "var darkCore: UIColor?", in: light))
        #expect(core.contains("for shape in [dots, fadingDots] { shape.fillColor = (darkCore ?? FilmStyle.warmLine).cgColor }"))
        let add = try #require(AppSource.body(of: ["struct FilmLightDots", "mutating func add("], in: light))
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
        #expect(layer.contains("@ScaledMetric(relativeTo: .headline) private var words: CGFloat = 56"))
        let card = try #require(AppSource.body(of: ["struct FilmPostcardLayer", "var body"], in: layer)).filter { !$0.isWhitespace }
        #expect(card.contains("letplace=lines.first{VStack(spacing:2){Text(verbatim:place).font(.headline).lineLimit(1).minimumScaleFactor(0.6)"
                              + "iflines.count>1{Text(verbatim:lines[1]).font(.subheadline).lineLimit(1)}}"))
        #expect(!card.contains("lineLimit(2)") && !card.contains("postcardWords"))
        let view = AppSource.code(try AppSource.read(Self.film + "TripFlightView.swift"))
        let prepare = try #require(AppSource.body(of: "func prepare(", in: view)).filter { !$0.isWhitespace }
        #expect(prepare.contains("letpostcards=journey?request.postcardLines(count:stops.count):[]"))
        #expect(prepare.contains("letpostcardLengths=Dictionary(uniqueKeysWithValues:passing.filter{postcards.indices.contains($0)}"
                                 + ".map{($0,postcards[$0].joined().count)})"))
        #expect(prepare.contains("passing:passing,postcardLengths:postcardLengths,combined:combined,"))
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
