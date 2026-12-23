import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// The road of a leg begins and ends where the film's line does, and there the camera lands: at the best photo or at the place itself
/// (`FilmLandings`). Second check of the film's roads, 23.12.2026: the road was asked for from photo to photo and dropped where one of
/// them was taken beside the place (Z473), and at a side place the film could not pass the camera jumped by up to 2.8 km (Z474).
@Suite("Trip film: the road ends where the camera lands")
struct FilmRoadLandingTests {
    /// What the app gives the film of a trip (`FilmJourneyProfile`).
    struct Wish {
        var stops: [TripFlight.Stop]
        var passing: Set<Int> = []
        var highlight: Int?
        var pairs: [Int: PhotoPair] = [:]

        var landings: FilmLandings { FilmLandings(stops, passing: passing, highlight: highlight, pairs: pairs, combined: true) }

        /// The film as the app makes it: the roads asked for first (`FilmRoads.between`), here answered with invented ones.
        func film(roads: Bool = true, seed: UInt64 = 5) -> TripFlight {
            let asks = roads ? FilmRoadAsk.all(landings, homes: []) : []
            let answers = Dictionary(uniqueKeysWithValues: asks.map { ask in
                (ask, InventedRoad.between(ask.from, ask.to, seed: seed &+ UInt64(ask.leg) &* 7_919, winding: 0.12))
            })
            return TripFlight(stops: stops, home: nil, lens: AppleMap.pro, calm: false, bloom: .tightBeats, pairs: pairs, opening: .signature,
                              ending: .lightRun, legLines: true, highlight: highlight, lineupPhotos: true, ride: true, passing: passing,
                              combined: true, beginning: .photoAndRide, roads: FilmRoadAsk.roads(answers, to: asks), edition: .journey)
        }
    }

    /// How far the camera goes from one moment to the next where one of its ways ends and the next begins, in heights of the picture on
    /// the ground, where that is farthest: within a way it glides.
    static func farthestJump(_ flight: TripFlight) -> (heights: Double, at: Double) {
        flight.shots.dropFirst().map(\.start).map { start in
            let before = flight.camera(at: start - 1e-4), after = flight.camera(at: start + 1e-4)
            return (GeoMath.distance(before.center, after.center) / (min(before.distance, after.distance) * FilmLens.extentPerDistance), start)
        }.max { $0.0 < $1.0 } ?? (0, 0)
    }

    /// Checks `wish`'s film: a road on each leg asked for, its ends where the line and the camera land, and no jump.
    static func check(_ wish: Wish, _ label: String) -> TripFlight {
        let flight = wish.film(), landings = wish.landings, legs = flight.route.legs
        #expect(flight.stops == landings.stops && flight.passing == landings.passing, "\(label): the film lands where it asked")
        for ask in FilmRoadAsk.all(landings, homes: []) { #expect(legs[ask.leg].road != nil, "\(label): leg \(ask.leg) lost its road") }
        for (index, leg) in legs.enumerated() {
            #expect(leg.from == flight.stops[index].coordinate && leg.to == flight.stops[index + 1].coordinate, "\(label): leg \(index)")
        }
        for index in flight.stops.indices where !flight.passing.contains(index) {
            let camera = flight.camera(at: flight.visits[index].arrival)
            #expect(GeoMath.distance(camera.center, flight.stops[index].coordinate) < 1, "\(label): stop \(index)")
        }
        let jump = farthestJump(flight)
        #expect(jump.heights < 0.05, "\(label): the camera jumps by \(jump.heights) heights of the picture at \(jump.at) s")
        return flight
    }

    @Test("Wherever beside its place the best photo was taken, the road stays on the line")
    func photosBesideThePlaces() {
        let a = GeoCoordinate(latitude: 43, longitude: 11), plane = AzimuthalEquidistantProjection(center: a)
        for (aside, length) in [(1_000.0, 10_000.0), (1_500, 15_000), (2_500, 25_000), (3_500, 60_000), (5_500, 200_000)] {
            for sights in [[false, false], [true, false], [false, true], [true, true]] {
                var stops = [0.0, length].map { x in
                    TripFlight.Stop(coordinate: plane.unproject(x: x, y: 0), height: 100, leadCoordinate: plane.unproject(x: x, y: aside))
                }
                for (index, sight) in sights.enumerated() { stops[index].showsSight = sight }
                let flight = Self.check(Wish(stops: stops), "\(Int(aside)) m beside, \(Int(length)) m on, sights \(sights)")
                #expect(flight.route.legs.allSatisfy { $0.road != nil })
            }
        }
    }

    /// Random trips whose side places the film is asked to pass (as `PruefSechs` and `PruefSieben` of the second check, 5 of 30 and 1 of 180
    /// of them jumped): `freely` any place, else as the app chooses them (`FilmDirection`).
    @Test("At a side place the film cannot pass, the camera lands without a jump", arguments: [true, false])
    func sidePlacesItCannotPass(freely: Bool) {
        var random = SplitMix64(seed: freely ? 31 : 8), landedAnyway = 0, passed = 0
        func number(_ from: Double, _ to: Double) -> Double { from + (to - from) * random.nextUnit() }
        for round in 0..<(freely ? 40 : 300) {
            let base = freely ? GeoCoordinate(latitude: number(-50, 65), longitude: number(-179, 179)) : GeoCoordinate(latitude: 43, longitude: 11)
            let plane = AzimuthalEquidistantProjection(center: base), count = freely ? 4 + round % 4 : 5 + round % 4
            var at = (x: 0.0, y: 0.0), heading = number(0, 2 * .pi), wish = Wish(stops: []), photos: [Int] = []
            for index in 0..<count {
                heading += freely ? number(-.pi, .pi) : number(-1.2, 1.2)
                let away = exp(number(log(freely ? 8_000 : 4_000), log(freely ? 120_000 : 15_000)))
                at = (at.x + away * cos(heading), at.y + away * sin(heading))
                let side = number(0, 2 * .pi), aside = number(0, freely ? 3_000 : 6_000)
                wish.stops.append(TripFlight.Stop(coordinate: plane.unproject(x: at.x, y: at.y), height: number(0, 900),
                                                  leadCoordinate: plane.unproject(x: at.x + aside * cos(side), y: at.y + aside * sin(side)),
                                                  showsSight: random.nextUnit() < 0.5))
                photos.append(Int(number(3, 60)))
                if freely, index > 0, index < count - 1, random.nextUnit() < 0.5 { wish.passing.insert(index) }
            }
            wish.highlight = count - 2
            if !freely {
                let places = wish.stops.map(\.coordinate)
                wish.passing = TripFlight.sidePlaces(photos: photos, keep: [count - 2]).filter { TripFlight.canPass(places, at: $0) }
            }
            // The whole film only where the camera lands at a side place with a sight; `FilmRoadFilmTests` flies over the others.
            guard wish.passing.subtracting(wish.landings.passing).contains(where: { wish.stops[$0].showsSight }) else { continue }
            let flight = Self.check(wish, "round \(round), side places \(wish.passing.sorted())")
            landedAnyway += 1
            passed += flight.passing.count
        }
        print("FILM_SIDE_PLACES \(freely ? "any" : "as the app"): \(landedAnyway) films land at one with a sight, and pass \(passed) others")
        #expect(landedAnyway >= 5, "only \(landedAnyway) films")
    }

    @Test("What stops the film from passing a place is settled before the roads are asked for")
    func settledBefore() {
        let plane = AzimuthalEquidistantProjection(center: GeoCoordinate(latitude: 43, longitude: 11))
        func stop(_ x: Double, _ y: Double, photo: (Double, Double)? = nil, sight: Bool = false) -> TripFlight.Stop {
            TripFlight.Stop(coordinate: plane.unproject(x: x, y: y), leadCoordinate: photo.map { plane.unproject(x: $0.0, y: $0.1) }, showsSight: sight)
        }
        let far = [stop(0, 0), stop(30_000, 0, photo: (31_000, 2_000), sight: true), stop(60_000, 0), stop(90_000, 0), stop(120_000, 0)]
        // Passed: the line runs through the place. Landed at, whatever the reason: it ends at the photo.
        #expect(FilmLandings(far, passing: [1]).passing == [1] && FilmLandings(far, passing: [1]).stops == far)
        let photo = far[1].focusCoordinate
        #expect(FilmLandings(far).stops[1].coordinate == photo)
        #expect(FilmLandings(far, passing: [1], highlight: 1).passing.isEmpty && FilmLandings(far, passing: [1], highlight: 1).stops[1].coordinate == photo)
        #expect(FilmLandings(far, passing: [1], pairs: [1: PhotoPair(first: 1.5, second: 1.5)]).stops[1].coordinate == photo)
        #expect(FilmLandings(far, passing: [1], wholeFirst: 1).stops[1].coordinate == photo)
        // The one after a passed one is not passed too.
        #expect(FilmLandings(far, passing: [1, 2, 3]).passing == [1, 3])
        // Its neighbour moves to its own photo, right beside it: too near to pass it.
        var near = far
        near[2] = stop(60_000, 0, photo: (30_400, 0), sight: true)
        #expect(FilmLandings(near, passing: [1]).passing.isEmpty && FilmLandings(near, passing: [1]).stops[1].coordinate == photo)
        #expect(FilmLandings([], passing: [1]).passing.isEmpty && FilmLandings([], passing: [1]).stops.isEmpty)
    }
}
