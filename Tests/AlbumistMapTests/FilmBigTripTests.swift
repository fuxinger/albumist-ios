import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Film review 4.12.2026, probe 5 (Fuchs 4.12.2026, 20:13): a big trip with 30 places. Main places land with a full photo
/// moment, side places pass with a postcard, every other place lies only on the line, which runs through it; no fixed
/// limit of places, a limited number of staged scenes, the trip not falsified, the flights no faster.
@Suite("Trip flight: the big trip with 30 places")
struct FilmBigTripTests {
    /// Test data, not a real trip: three weeks through Tuscany, 30 public towns in the trip's order, from Florence to
    /// Montepulciano; photos, favourites, the best photo's quality and the motifs' variety are made-up numbers. Siena
    /// weighs 1.34 times as much as Florence, the next main place (12.12.2026: with nine favourites in Florence it was
    /// 1.11, a close second, and the film rightly had no high point).
    static let places: [(name: String, place: FilmPlace)] = [
        ("Florenz", FilmPlace(coordinate: GeoCoordinate(latitude: 43.7696, longitude: 11.2558), photos: 260, favorites: 6, quality: 0.92, variety: 0.9)),
        ("Fiesole", FilmPlace(coordinate: GeoCoordinate(latitude: 43.8066, longitude: 11.2915), photos: 24, quality: 0.7, variety: 0.4)),
        ("Prato", FilmPlace(coordinate: GeoCoordinate(latitude: 43.8777, longitude: 11.1022), photos: 9, quality: 0.5, variety: 0.3)),
        ("Pistoia", FilmPlace(coordinate: GeoCoordinate(latitude: 43.9330, longitude: 10.9177), photos: 14, quality: 0.6, variety: 0.3)),
        ("Lucca", FilmPlace(coordinate: GeoCoordinate(latitude: 43.8429, longitude: 10.5027), photos: 48, favorites: 1, quality: 0.75, variety: 0.6)),
        ("Pisa", FilmPlace(coordinate: GeoCoordinate(latitude: 43.7228, longitude: 10.4017), photos: 36, quality: 0.7, variety: 0.5)),
        ("Vinci", FilmPlace(coordinate: GeoCoordinate(latitude: 43.7867, longitude: 10.9256), photos: 12, quality: 0.6, variety: 0.3)),
        ("San Miniato", FilmPlace(coordinate: GeoCoordinate(latitude: 43.6797, longitude: 10.8498), photos: 10, quality: 0.55, variety: 0.3)),
        ("Certaldo", FilmPlace(coordinate: GeoCoordinate(latitude: 43.5477, longitude: 11.0411), photos: 15, quality: 0.6, variety: 0.3)),
        ("Volterra", FilmPlace(coordinate: GeoCoordinate(latitude: 43.4022, longitude: 10.8606), photos: 52, favorites: 1, quality: 0.8, variety: 0.6)),
        ("San Gimignano", FilmPlace(coordinate: GeoCoordinate(latitude: 43.4677, longitude: 11.0432), photos: 140, favorites: 4, quality: 0.88, variety: 0.8)),
        ("Colle di Val d'Elsa", FilmPlace(coordinate: GeoCoordinate(latitude: 43.4229, longitude: 11.1252), photos: 11, quality: 0.5, variety: 0.3)),
        ("Monteriggioni", FilmPlace(coordinate: GeoCoordinate(latitude: 43.3896, longitude: 11.2234), photos: 30, quality: 0.7, variety: 0.4)),
        ("Castellina in Chianti", FilmPlace(coordinate: GeoCoordinate(latitude: 43.4706, longitude: 11.2866), photos: 55, favorites: 2, quality: 0.82,
                                            variety: 0.5)),
        ("Radda in Chianti", FilmPlace(coordinate: GeoCoordinate(latitude: 43.4869, longitude: 11.3745), photos: 20, quality: 0.6, variety: 0.4)),
        ("Gaiole in Chianti", FilmPlace(coordinate: GeoCoordinate(latitude: 43.4669, longitude: 11.4339), photos: 14, quality: 0.6, variety: 0.3)),
        ("Siena", FilmPlace(coordinate: GeoCoordinate(latitude: 43.3188, longitude: 11.3308), photos: 300, favorites: 12, quality: 0.95, variety: 0.9)),
        ("Asciano", FilmPlace(coordinate: GeoCoordinate(latitude: 43.2341, longitude: 11.5612), photos: 58, favorites: 2, quality: 0.85, variety: 0.5)),
        ("Buonconvento", FilmPlace(coordinate: GeoCoordinate(latitude: 43.1336, longitude: 11.4836), photos: 9, quality: 0.5, variety: 0.2)),
        ("Montalcino", FilmPlace(coordinate: GeoCoordinate(latitude: 43.0581, longitude: 11.4890), photos: 120, favorites: 3, quality: 0.9, variety: 0.7)),
        ("Sant'Antimo", FilmPlace(coordinate: GeoCoordinate(latitude: 43.0004, longitude: 11.5137), photos: 28, quality: 0.75, variety: 0.4)),
        ("Bagno Vignoni", FilmPlace(coordinate: GeoCoordinate(latitude: 43.0283, longitude: 11.6191), photos: 32, favorites: 1, quality: 0.7, variety: 0.4)),
        ("San Quirico d'Orcia", FilmPlace(coordinate: GeoCoordinate(latitude: 43.0583, longitude: 11.6047), photos: 62, favorites: 2, quality: 0.86,
                                          variety: 0.5)),
        ("Pienza", FilmPlace(coordinate: GeoCoordinate(latitude: 43.0767, longitude: 11.6779), photos: 150, favorites: 5, quality: 0.9, variety: 0.8)),
        ("Monticchiello", FilmPlace(coordinate: GeoCoordinate(latitude: 43.0700, longitude: 11.7234), photos: 54, favorites: 2, quality: 0.84,
                                    variety: 0.5)),
        ("Chianciano Terme", FilmPlace(coordinate: GeoCoordinate(latitude: 43.0603, longitude: 11.8295), photos: 8, quality: 0.5, variety: 0.2)),
        ("Chiusi", FilmPlace(coordinate: GeoCoordinate(latitude: 43.0167, longitude: 11.9497), photos: 16, quality: 0.6, variety: 0.3)),
        ("Castiglione del Lago", FilmPlace(coordinate: GeoCoordinate(latitude: 43.1269, longitude: 12.0497), photos: 34, quality: 0.72, variety: 0.5)),
        ("Cortona", FilmPlace(coordinate: GeoCoordinate(latitude: 43.2753, longitude: 11.9853), photos: 46, favorites: 1, quality: 0.78, variety: 0.6)),
        ("Montepulciano", FilmPlace(coordinate: GeoCoordinate(latitude: 43.0925, longitude: 11.7808), photos: 130, favorites: 4, quality: 0.9, variety: 0.7)),
    ]

    static func name(_ place: Int) -> String { places[place].name }

    /// The film of the test trip as the proof records it: the chosen stops, the line through the other places, the
    /// combined film's beginning and ending, a pair at Pienza.
    static func film(lens: FilmLens = .phone) -> (choice: FilmChoice, flight: TripFlight) {
        let choice = FilmChoice.choose(places.map(\.place))
        let stops = choice.stops.map { TripFlight.Stop(coordinate: places[$0].place.coordinate) }
        let vias = choice.vias.map { $0.map { places[$0].place.coordinate } }
        let pienza = choice.stops.firstIndex { name($0) == "Pienza" }
        let pairs = pienza.map { [$0: PhotoPair(first: 1.77, second: 1.77)] } ?? [:]
        let flight = TripFlight(stops: stops, home: nil, lens: lens, bloom: .tightBeats, pairs: pairs, opening: .signature, ending: .lightRun,
                                legLines: true, highlight: choice.highPoint, lineupPhotos: true, ride: true, passing: choice.passing,
                                combined: true, vias: vias)
        return (choice, flight)
    }

    @Test("Every place keeps its place: the stops and the places between them are all 30, in the trip's order")
    func noPlaceLost() {
        let choice = FilmChoice.choose(Self.places.map(\.place))
        var all: [Int] = []
        for (leg, stop) in choice.stops.enumerated() {
            all.append(stop)
            if leg < choice.vias.count { all += choice.vias[leg] }
        }
        #expect(all == Array(Self.places.indices))
        #expect(choice.vias.count == choice.stops.count - 1)
    }

    @Test("Six main places land, the first and the last among them; four side places, never two in a row, never at the ends")
    func mainAndSidePlaces() {
        let choice = FilmChoice.choose(Self.places.map(\.place))
        let landings = choice.stops.indices.filter { !choice.passing.contains($0) }.map { Self.name(choice.stops[$0]) }
        let sides = choice.passing.sorted().map { Self.name(choice.stops[$0]) }
        #expect(landings == ["Florenz", "San Gimignano", "Siena", "Montalcino", "Pienza", "Montepulciano"])
        #expect(sides == ["Castellina in Chianti", "Asciano", "San Quirico d'Orcia", "Monticchiello"])
        #expect(!choice.passing.contains(0) && !choice.passing.contains(choice.stops.count - 1))
        #expect(!choice.passing.contains { choice.passing.contains($0 + 1) })
        // Twenty places only on the line, in the legs between.
        #expect(choice.vias.map(\.count).reduce(0, +) == 20)
    }

    @Test("The high point only where one main place clearly weighs most: Siena here; a close second, none")
    func highPoint() throws {
        let choice = FilmChoice.choose(Self.places.map(\.place))
        #expect(Self.name(choice.stops[try #require(choice.highPoint)]) == "Siena")
        // Florence as good as Siena: no high point.
        var even = Self.places.map(\.place)
        even[0] = FilmPlace(coordinate: even[0].coordinate, photos: 300, favorites: 12, quality: 0.95, variety: 0.9)
        #expect(FilmChoice.choose(even).highPoint == nil)
        // Not by the photos alone: Siena's photos with no favourite and weak photos weigh less than Florence's.
        var plain = Self.places.map(\.place)
        plain[16] = FilmPlace(coordinate: plain[16].coordinate, photos: 300, favorites: 0, quality: 0.3, variety: 0.2)
        let other = FilmChoice.choose(plain)
        #expect(other.highPoint.map { Self.name(other.stops[$0]) } != "Siena")
    }

    @Test("A small trip lands everywhere as before; a side place the film cannot pass lies only on the line")
    func smallAndUnpassable() {
        let few = Array(Self.places.prefix(5).map(\.place))
        let small = FilmChoice.choose(few)
        #expect(small.stops == [0, 1, 2, 3, 4] && small.passing.isEmpty && small.vias.allSatisfy(\.isEmpty))
        let none = FilmChoice.choose(Self.places.map(\.place)) { _, _ in false }
        #expect(none.passing.isEmpty && none.stops.count == FilmChoice.mostLandings)
        #expect(none.vias.map(\.count).reduce(0, +) == 24)
    }

    @Test("The line runs through every place between the stops, and the paper counts all 30 with a dot for each")
    func lineThroughEveryPlace() throws {
        let (choice, flight) = Self.film()
        for (leg, places) in choice.vias.enumerated() {
            let route = flight.route.legs[leg]
            #expect(route.vias.count == places.count)
            for (via, share) in zip(route.vias, route.viaShares) {
                #expect(GeoMath.distance(route.point(along: share), via) < 150, "\(via) off its leg")
            }
        }
        let paper = try #require(flight.paperRoute)
        #expect(paper.vias.count == 20 && paper.stops.count == 10)
        #expect(paper.places(1) == 30 && paper.reached(1) == 10)
        let end = try #require(flight.openingFrame(at: -0.5))
        #expect(end.places == 30 && end.reached == 10)
    }

    @Test("The camera follows the line through the places: its end in the middle, the ground no faster than in any flight")
    func followsTheLine() throws {
        let (_, flight) = Self.film()
        let lens = flight.lens
        var farthest = 0.0
        var t = 0.0
        while t < flight.duration {
            let frame = flight.frame(at: t)
            if let pen = frame.pen, let shot = lens.project(pen, camera: frame.camera) {
                // While a flight grows its line (not the side places' turn), the pen stays near the middle.
                farthest = max(farthest, hypot(shot.x - lens.width / 2, shot.y - lens.height / 2))
            }
            t += 0.1
        }
        #expect(farthest < lens.height * 0.25, "the line's end \(farthest) points off the middle")
        for shot in flight.shots {
            guard case .flight(let leg) = shot.shot else { continue }
            #expect(leg.fastestGround(lens: lens) <= TripFlight.trackGround + 0.02)
        }
    }

    /// The camera limits of every film (`TripFlightCombinedTests.limits`). 12.12.2026: the legs through places ran the
    /// ground at up to 1.9 screen heights a second, three cruises of this film of ten stops at up to 0.57, and the flight
    /// to a side place turned at 8.1° a second (`FilmPlanner.keepLimits`).
    @Test("The camera keeps every limit: flights at most 0.5 screen heights and 2.2 a second, the dive as beginning A's, turns 8°")
    func limits() throws {
        let (_, flight) = Self.film()
        let descent = try #require(flight.openingDescent)
        let rise = try #require(TripFlightTests.flights(flight).first { $0.role == .rise })
        var before: FilmCamera?
        var legZoom = 0.0, diveZoom = 0.0, turn = 0.0
        for (t, frame) in TripFlightTests.frames(flight) where t < rise.start {
            guard frame.mapShows else { before = nil; continue }
            let camera = frame.camera
            if let before {
                let view = camera.distance * FilmLens.extentPerDistance
                #expect(GeoMath.distance(before.center, camera.center) < 0.05 * view, "the picture jumps at \(t) s")
                let zoom = abs(log(camera.distance / before.distance)) * 60
                if descent.contains(t) { diveZoom = max(diveZoom, zoom) } else { legZoom = max(legZoom, zoom) }
                turn = max(turn, abs(FilmCamera.turn(from: before.heading, to: camera.heading)) * 60)
            }
            #expect(camera.pitch <= FilmLens.maximumPitch(at: camera.distance) - 1, "tilt over the cap at \(t) s")
            before = camera
        }
        #expect(legZoom <= 2.2 && diveZoom <= 4.2 && turn <= 8, "zoom \(legZoom), dive \(diveZoom), turn \(turn)")
        for leg in TripFlightTests.flights(flight) where leg.role != .rise {
            let fastest = leg.fastestGround(lens: flight.lens, rate: 60)
            #expect(fastest <= TripFlightCruiseTests.fastestGround, "\(leg.role) at \(leg.start) s: ground \(fastest)")
        }
    }

    /// 12.12.2026: evenly along the whole way, the line cut each place's corner by up to half a step (Pisa 328 m off).
    @Test("Each place between the stops is a point of the line, at its share of the way")
    func placesArePointsOfTheLine() {
        let (choice, flight) = Self.film()
        for (leg, places) in choice.vias.enumerated() where !places.isEmpty {
            let route = flight.route.legs[leg]
            #expect(route.viaShares == route.viaShares.sorted() && route.viaShares.allSatisfy { $0 > 0 && $0 < 1 })
            for (via, share) in zip(route.vias, route.viaShares) {
                #expect(GeoMath.distance(route.point(along: share), via) < 1, "\(via) off its leg")
                #expect(route.points.contains(via), "\(via) no point of its leg")
            }
        }
    }

    @Test("About two minutes, the whole line in the last picture")
    func lengthAndFinale() throws {
        let (choice, flight) = Self.film()
        #expect(flight.endButtonsTime > 100 && flight.endButtonsTime < 140, "\(flight.endButtonsTime) s to the buttons")
        let last = flight.camera(at: flight.duration)
        for place in Self.places.map(\.place.coordinate) {
            #expect(flight.lens.shows(place, height: 0, camera: last, margin: 0), "\(place) not in the last picture")
        }
        #expect(choice.stops.count == 10)
    }
}
