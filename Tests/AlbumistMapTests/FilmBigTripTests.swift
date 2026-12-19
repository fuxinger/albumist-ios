import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistCore
@testable import AlbumistMap

/// Film review 4.12.2026, probe 5 (Fuchs 4.12.2026, 20:13): a big trip with 30 places. Main places land with a full photo
/// moment, side places pass with a postcard, every other place lies only on the line, which runs through it; no fixed
/// limit of places, a limited number of staged scenes, the trip not falsified, the flights no faster.
@Suite("Trip flight: the big trip with 30 places")
struct FilmBigTripTests {
    /// Test data, not a real trip (`BigTripSample`, the same trip the Mac proof plays): three weeks through Tuscany, 30
    /// public towns in the trip's order, from Florence to Montepulciano; photos, favourites, the best photo's quality and
    /// the motifs' variety are made-up numbers.
    static let places: [(name: String, place: FilmPlace)] = BigTripSample.places.map { sample in
        (name: sample.name, place: FilmPlace(coordinate: sample.coordinate, photos: sample.photos, favorites: sample.favorites,
                                             quality: sample.quality, variety: sample.variety))
    }

    static func name(_ place: Int) -> String { places[place].name }

    /// The film of the test trip as the proof records it: the chosen stops, the line through the other places, the
    /// combined film's beginning and ending, a pair at Pienza.
    static func film(lens: FilmLens = .phone) -> (choice: FilmChoice, flight: TripFlight) {
        let choice = FilmChoice.choose(places.map(\.place))
        // Each town at its height, as the app takes it from its photos.
        let stops = choice.stops.map { TripFlight.Stop(coordinate: places[$0].place.coordinate, height: BigTripSample.places[$0].height) }
        let vias = choice.vias.map { $0.map { places[$0].place.coordinate } }
        let pienza = choice.stops.firstIndex { name($0) == "Pienza" }
        let pairs = pienza.map { [$0: PhotoPair(first: 1.77, second: 1.77)] } ?? [:]
        // The words under each side place's postcard, as the app counts them: the place, and its day under it („Tag 18“).
        let lengths = Dictionary(uniqueKeysWithValues: choice.passing.map { stop in
            (stop, name(choice.stops[stop]).count + "Tag \(BigTripSample.places[choice.stops[stop]].day)".count)
        })
        let flight = TripFlight(stops: stops, home: nil, lens: lens, bloom: .tightBeats, pairs: pairs, opening: .signature, ending: .lightRun,
                                legLines: true, highlight: choice.highPoint, lineupPhotos: true, ride: true, passing: choice.passing,
                                postcardLengths: lengths, combined: true, vias: vias, edition: .journey)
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
            // On the ground at about the height the camera looks at (`TripFlightTests.lineNeverOutrunsTheCamera`): the
            // towns lie up to 605 m high.
            if let pen = frame.pen, let shot = lens.project(pen, height: frame.camera.aim, camera: frame.camera) {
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
    @Test("The camera keeps every limit: flights at most 0.5 screen heights and 2.2 a second, the dive as beginning A's, turns at most 12° a second")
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
        // v6 (Sprint B): the camera circles each landing a little (8.5°, the high point 18°), up to about 11° a second.
        #expect(legZoom <= 2.2 && diveZoom <= 4.2 && turn <= 12, "zoom \(legZoom), dive \(diveZoom), turn \(turn)")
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

    /// Second check of #120 (4.12.2026): told straight from stop to stop, a flight through places said „38 km“ for 204 km
    /// of way, and the test trip's lines came to 135 km where its closing titles in the Mac proof say 412 km
    /// (`BigTripSample.kilometers`: the way from place to place through all 30).
    @Test("Each flight's line tells its way through the places between its stops; together the closing titles' kilometres")
    func legWordsAlongTheWay() throws {
        let (choice, flight) = Self.film()
        func way(_ places: [Int]) -> Double {
            zip(places, places.dropFirst()).reduce(0) { $0 + GeoMath.distance(Self.places[$1.0].place.coordinate, Self.places[$1.1].place.coordinate) }
        }
        var told = 0.0
        for leg in choice.stops.indices.dropLast() {
            let meters = flight.legMeters(from: leg), through = way([choice.stops[leg]] + choice.vias[leg] + [choice.stops[leg + 1]])
            #expect(abs(meters - through) < 1, "flight \(leg): \(meters) m told, \(through) m of way")
            // Without places between its stops straight, as before (today's film has none).
            if choice.vias[leg].isEmpty { #expect(meters == GeoMath.distance(flight.stops[leg].coordinate, flight.stops[leg + 1].coordinate)) }
            told += meters
        }
        #expect(choice.vias.contains { $0.count >= 2 }, "no flight through places")
        #expect(choice.stops.first == 0 && choice.stops.last == Self.places.count - 1)
        #expect(Int((told / 1_000).rounded()) == BigTripSample.kilometers, "\(told / 1_000) km told, \(BigTripSample.kilometers) km at the end")
        #expect(flight.legMeters(from: choice.stops.count - 1) == 0 && flight.legMeters(from: -1) == 0)
        // From home (a public city about 80 km from the first stop), the leg from home comes first on the line: each
        // flight still tells its own way.
        let bologna = GeoCoordinate(latitude: 44.4949, longitude: 11.3426)
        let vias = choice.vias.map { $0.map { Self.places[$0].place.coordinate } }
        let fromHome = TripFlight(stops: flight.stops, home: bologna, legLines: true, vias: vias, edition: .journey)
        #expect(fromHome.home != nil && fromHome.route.legs.count == flight.stops.count + 1)
        for leg in choice.stops.indices.dropLast() { #expect(fromHome.legMeters(from: leg) == flight.legMeters(from: leg), "flight \(leg)") }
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
