import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// „Fotos am Flughafen nahe zu Hause auf Hin- und Rückweg gehören ins Reise-Album“ (Fuchs 17.12.2026, E30-91 R4).
/// Munich's airport is 29 km from the town, so its photos are photos at home (`Configuration.homeRadiusMeters`, 30 km).
@Suite("Trips: photos at the airport near home belong to the trip (E30-91 R4)")
struct TripHomeAirportTests {
    static let home = Fixture.Places.munichHome
    static let airport = GeoCoordinate(latitude: 48.3538, longitude: 11.7861)
    static let rome = GeoCoordinate(latitude: 41.9028, longitude: 12.4964)
    static let oslo = GeoCoordinate(latitude: 59.9139, longitude: 10.7522)
    static let salzburg = GeoCoordinate(latitude: 47.8095, longitude: 13.0550)

    /// Daily life in Munich in spring 2025, away from 9 to 20 May.
    struct World {
        var lib = LibraryBuilder()
        init(home: GeoCoordinate = TripHomeAirportTests.home) {
            _ = lib.daily(from: "2025-02-01", to: "2025-07-31", at: home, perDay: 2, hour: 9, skipping: [("2025-05-09", "2025-05-20")])
        }

        @discardableResult
        mutating func add(_ dates: [String], at place: GeoCoordinate) -> [AssetID] {
            dates.map { lib.photo(at: Fixture.date($0), place) }
        }

        func trips(_ corrections: TripCorrections = .init(), from first: String = "2025-05-09", to last: String = "2025-05-21") -> [Trip] {
            TripDetector(calendar: Fixture.calendar).detect(in: lib.assets, corrections: corrections)
                .filter { $0.end >= Fixture.date(first) && $0.start < Fixture.date(last) }
        }
    }

    static let threeDays = ["2025-05-10 10:00", "2025-05-10 15:00", "2025-05-11 11:00", "2025-05-11 20:00", "2025-05-12 09:00", "2025-05-12 16:00"]

    /// The evening flight on the 9th, Rome until the 12th, back at the airport the same evening: all in the album, its days
    /// from the first to the last of them. What the trip is does not change: its id, its place, its kind.
    @Test func theWayOutAndBackAreInTheAlbum() throws {
        var world = World()
        let rome = world.add(Self.threeDays, at: Self.rome)
        let before = try #require(world.trips().first)
        let out = world.add(["2025-05-09 17:10", "2025-05-09 17:40"], at: Self.airport), back = world.add(["2025-05-12 21:30"], at: Self.airport)
        let trips = world.trips()
        let trip = try #require(trips.first)
        #expect(trips.count == 1 && trip.albumAssetIDs == out + rome + back && trip.geotaggedAssetIDs == rome)
        #expect(trip.start == Fixture.date("2025-05-09 17:10") && trip.end == Fixture.date("2025-05-12 21:30"))
        #expect(trip.id == before.id && trip.kind == before.kind && trip.distinctStops == before.distinctStops)
        #expect(trip.centroid == before.centroid && before.homeAirport == nil)
        #expect(Set(trip.allAssetIDs) == Set(out + rome + back))
        // Stored and read again, also a trip of an earlier build.
        #expect(try JSONDecoder().decode(Trip.self, from: JSONEncoder().encode(trip)) == trip)
        #expect(try JSONDecoder().decode(Trip.self, from: JSONEncoder().encode(before)) == before)
    }

    /// Photos near an airport at home that say nothing about the trip stay everyday photos.
    @Test(arguments: [
        ("someone picked up, home again before the trip", ["2025-05-09 12:00"], ["2025-05-09 14:00"]),
        ("two days before the trip's first photo", ["2025-05-08 21:00"], []),
        ("sent from home twenty minutes before a photo in Rome", ["2025-05-10 09:40"], []),
    ])
    func aPhotoThatShowsNoWayStaysAtHome(name: String, atAirport: [String], atHome: [String]) throws {
        var world = World()
        let rome = world.add(Self.threeDays, at: Self.rome)
        world.add(atAirport, at: Self.airport)
        world.add(atHome, at: Self.home)
        #expect(world.trips().map(\.albumAssetIDs) == [rome], "\(name)")
    }

    /// Over land no flight: the airport before three days in Salzburg, 115 km away.
    @Test func aTripTooNearForAFlightHasNone() {
        var world = World()
        world.add(["2025-05-09 17:10"], at: Self.airport)
        let salzburg = world.add(Self.threeDays, at: Self.salzburg)
        #expect(world.trips().map(\.albumAssetIDs) == [salzburg])
    }

    /// Who lives at the airport has photos there every day.
    @Test func whoLivesAtTheAirportHasNone() {
        var world = World(home: GeoCoordinate(latitude: 48.3440, longitude: 11.7700))
        world.add(["2025-05-09 17:10"], at: Self.airport)
        let rome = world.add(Self.threeDays, at: Self.rome)
        #expect(world.trips().map(\.albumAssetIDs) == [rome])
    }

    /// A second home next to the airport of its own town says nothing about the airport near the first (random library
    /// twoHomes 13018, 22.12.2026): the week in Munich, the weekend in Hamburg. The photos at Munich's airport were in no
    /// trip while one of the homes was at any airport.
    @Test func aSecondHomeAtAnotherAirportHidesNone() throws {
        let hamburg = GeoCoordinate(latitude: 53.6260, longitude: 9.9950)
        try #require(Airports.airport(at: hamburg) != nil && Airports.airport(at: Self.home) == nil)
        var world = World()
        world.lib = LibraryBuilder()
        for day in 0..<180 where !(94...101).contains(day) {   // from Monday 2025-02-03, away in the week of 2025-05-08
            let morning = Fixture.date("2025-02-03 09:00").addingTimeInterval(TimeInterval(day) * 86_400)
            for hours in [0.0, 11] { world.lib.photo(at: morning.addingTimeInterval(hours * 3_600), day % 7 < 4 ? Self.home : hamburg) }
        }
        let out = world.add(["2025-05-09 17:10", "2025-05-09 17:40"], at: Self.airport)
        let rome = world.add(Self.threeDays, at: Self.rome)
        let back = world.add(["2025-05-12 21:30"], at: Self.airport)
        #expect(world.trips().map(\.albumAssetIDs) == [out + rome + back])
    }

    /// A photo out of the window soon after take-off, 60 km from the airport, does not hide the flight.
    @Test func aPhotoSoonAfterTakeOffStillShowsTheWay() {
        var world = World()
        let out = world.add(["2025-05-10 05:50"], at: Self.airport)
        let window = world.add(["2025-05-10 07:05"], at: GeoCoordinate(latitude: 47.80, longitude: 11.65))
        let rome = world.add(Self.threeDays, at: Self.rome)
        #expect(world.trips().map(\.albumAssetIDs) == [out + window + rome])
    }

    /// Two trips with nothing but airport photos between them: each photo goes to the trip nearer in time.
    @Test func betweenTwoTripsEachPhotoGoesToTheNearerOne() {
        var world = World()
        let rome = world.add(Self.threeDays, at: Self.rome)
        let back = world.add(["2025-05-12 21:30"], at: Self.airport), out = world.add(["2025-05-14 06:10"], at: Self.airport)
        let oslo = world.add(["2025-05-14 11:00", "2025-05-14 15:00", "2025-05-15 10:00", "2025-05-15 12:00", "2025-05-16 11:00"], at: Self.oslo)
        #expect(world.trips().map(\.albumAssetIDs) == [rome + back, out + oslo])
    }

    /// The user's own changes win: the trip starts where they split it, and a photo they took out stays out.
    @Test func theUsersChangesWin() {
        var world = World()
        let out = world.add(["2025-05-09 17:10", "2025-05-09 17:40"], at: Self.airport)
        let rome = world.add(Self.threeDays, at: Self.rome)
        #expect(world.trips(TripCorrections().splitting(at: Fixture.date("2025-05-10"))).map(\.albumAssetIDs) == [rome])
        #expect(world.trips(TripCorrections(excludedAssets: [out[1]])).map(\.albumAssetIDs) == [[out[0]] + rome])
    }
}
