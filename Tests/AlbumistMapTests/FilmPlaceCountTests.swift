import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// „Orte“ at the film's beginning are the trip's places, as many as its closing titles, the start page and the trip say. The photos taken on
/// the way between two of them lead its line, but they are no places: a trip to 3 places with three photos on each way counted up to
/// „33 Orte“, with a dot at every one (second check of 23.12.2026; until then only trips whose lines ran through real places were tested).
@Suite("Trip film: how many places it counts")
struct FilmPlaceCountTests {
    typealias World = MapSummaryTests.World

    struct Town {
        let name: String
        let at: GeoCoordinate
        let day: Int
        var photos = 12
    }

    /// A trip through `towns` with `between` photos on each way, filmed as the app does it (`FilmJourneyProfile.directed`), along invented
    /// roads or straight.
    struct Trip {
        let film: FilmExactPlaceTests.Film
        let ownFacts: [AssetFacts]
        let flight: TripFlight

        init(_ towns: [Town], between: Int, roads: Bool) throws {
            var world = World(homeUntil2024: World.hamburg)
            let id = AlbumistID("tour")
            var photos: [AssetFacts] = []
            for (index, town) in towns.enumerated() {
                let day = String(format: "2023-10-%02d", town.day)
                photos += MapFixture.burst(town.name, count: town.photos, at: town.at, day: day, hour: 9, country: "IT", town: town.name)
                guard index + 1 < towns.count else { continue }
                let next = towns[index + 1].at
                for step in 0..<between {
                    let share = Double(step + 1) / Double(between + 1)
                    let place = MapFixture.at(town.at.latitude + (next.latitude - town.at.latitude) * share + 0.03 * sin(share * .pi),
                                              town.at.longitude + (next.longitude - town.at.longitude) * share)
                    photos += MapFixture.burst("way\(index)-\(step)", count: 1, at: place, day: day, hour: 13, country: "IT", town: nil)
                }
            }
            let members = MapFixture.members(photos, of: id)
            world.facts += members
            world.trips.append(MapFixture.trip(id, members))
            ownFacts = members
            film = try FilmExactPlaceTests.Film(id, of: world.input())
            let direction = film.journey.direction, stops = film.stops
            let ways = roads ? zip(stops, stops.dropFirst()).enumerated().map { InventedRoad.between($1.0.coordinate, $1.1.coordinate, seed: UInt64($0)) } : []
            flight = TripFlight(stops: stops, home: nil, lens: AppleMap.pro, bloom: FilmDirection.bloom, pairs: film.journey.pairs,
                                opening: FilmDirection.opening, ending: FilmDirection.ending, legLines: true, highlight: direction.highlight,
                                lineupPhotos: true, ride: true, passing: direction.passing, combined: true, beginning: FilmDirection.beginning,
                                vias: film.vias, places: film.journey.vias(geometry: film.geometry), roads: ways, edition: .journey)
        }

        /// The numbers under the paper, one after the other.
        var counted: [Int] {
            var counted: [Int] = []
            for time in stride(from: flight.start, through: 0, by: 1.0 / 30) {
                if let opening = flight.frame(at: time).opening, opening.count > 0.5, counted.last != opening.places { counted.append(opening.places) }
            }
            return counted
        }

        /// The dots on the map's line once all of it is drawn.
        var dots: [GeoCoordinate] {
            let end = flight.frame(at: flight.duration)
            return zip(flight.route.legs, end.lineTips).flatMap { leg, tip in leg.placesReached(tip).map { leg.point(along: $0) } }
        }
    }

    static let three = [Town(name: "Florenz", at: MapFixture.at(43.7700, 11.2500), day: 13), Town(name: "Siena", at: MapFixture.at(43.3200, 11.3300), day: 14),
                        Town(name: "Arezzo", at: MapFixture.at(43.4600, 11.8800), day: 15)]

    @Test("Photos on the way are no places: 3 towns stay 3, on the paper and as dots", arguments: [0, 3, 8, 20], [false, true])
    func photosOnTheWay(between: Int, roads: Bool) throws {
        let trip = try Trip(Self.three, between: between, roads: roads), direction = trip.film.journey.direction
        // The photos do lead the line, else this tests nothing.
        #expect(trip.film.line.isEmpty == (between == 0) && trip.film.stops.count == 3)
        #expect(direction.placeCount == 3)
        #expect(trip.counted.last == direction.placeCount && trip.counted == trip.counted.sorted(), "counted \(trip.counted)")
        #expect(FilmJourney.countedPlaces(geometry: trip.film.geometry, ownFacts: trip.ownFacts, choices: 3).count == direction.placeCount)
        #expect(trip.dots.isEmpty && trip.flight.paperRoute?.viasReached(1) == [])
    }

    @Test("A big trip counts the places it only passes, each once and with a dot beside it, however many photos lie on the way",
          arguments: [0, 2, 9], [false, true])
    func placesPassed(between: Int, roads: Bool) throws {
        // A round through 16 towns, some 30 km apart, a few of them with many photos.
        let towns = (0..<16).map { index -> Town in
            let turn = Double(index) / 16 * 2 * .pi
            let place = MapFixture.at(43.3 + 0.7 * sin(turn), 11.4 + 0.9 * cos(turn))
            return Town(name: "Ort \(index)", at: place, day: index + 5, photos: index % 3 == 0 ? 24 : 5)
        }
        let trip = try Trip(towns, between: between, roads: roads), direction = trip.film.journey.direction
        let passed = trip.film.journey.vias(geometry: trip.film.geometry).flatMap { $0 }
        #expect(!passed.isEmpty && direction.placeCount == direction.stops.count + passed.count)
        #expect(trip.counted.last == direction.placeCount && trip.counted == trip.counted.sorted(), "counted \(trip.counted)")
        #expect(trip.dots.count == passed.count)
        // An invented road swings out to its side by up to a sixth of its length.
        for (dot, place) in zip(trip.dots, passed) {
            #expect(GeoMath.distance(dot, place) < (roads ? 25_000 : between == 0 ? 200 : 4_000), "\(dot) for \(place)")
        }
    }

    @Test("The nearest point of a leg: exactly at a place it runs through, going on from the last, also over the date line")
    func nearestPoint() {
        let from = GeoCoordinate(latitude: -17, longitude: 177), to = GeoCoordinate(latitude: -14, longitude: -172)
        let via = GeoCoordinate(latitude: -16.5, longitude: 179.8)
        let leg = FilmRoute([from, to], vias: [[via]]).legs[0]
        #expect(leg.placeShares == leg.viaShares && abs(leg.nearest(to: via) - leg.viaShares[0]) < 1e-6)
        #expect(abs(leg.nearest(to: leg.point(along: 0.8)) - 0.8) < 1e-3 && leg.nearest(to: from, from: 0.4) == 0.4)
        // Over the date line the end is 1 up to rounding, not to the last bit: 188° and -172° are taken apart by `remainder`
        // (up to 3e-15 off in 42 of 180 such legs on Linux, and in this one on a Mac; `placesReached` allows 1e-9).
        #expect(abs(leg.nearest(to: to) - 1) < 1e-9)
        // Two places at the same spot count twice, and one before the last stays where the light already is.
        let twice = FilmRoute([from, to], vias: [[via]], places: [[via, via, from]]).legs[0].placeShares
        #expect(twice.count == 3 && twice == twice.sorted())
    }
}
