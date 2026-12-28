import Foundation
import Testing
@testable import AlbumistCore
import AlbumistWorldMap
import AlbumistTestSupport

/// Z508: in which order the towns are asked for, when a run may not ask for all of them. Where the user lives comes first, then
/// photos without any town, and finer towns only after those.
@Suite("Z508: which towns come first")
struct PlaceOrderTests {
    typealias Request = PlaceResolutionService.Request

    /// `count` places in raster cells of their own, all in the middle of Germany (no border near).
    static func places(_ count: Int, row: Int) -> [GeoCoordinate] {
        (0..<count).map { GeoCoordinate(latitude: 50.0 + Double(row) * 0.1, longitude: 8.6 + Double($0) * 0.1) }
    }

    static func requests(_ places: [GeoCoordinate], _ name: String, photos: Int = 1, priority: Int = 0, hasTown: Bool = false,
                         isAskedAnew: Bool = false) -> [Request] {
        places.enumerated().flatMap { n, place in
            (0..<photos).map {
                Request(assetID: AssetID("\(name)-\(n)-\($0)"), coordinate: place, priority: priority, hasTown: hasTown, isAskedAnew: isAskedAnew)
            }
        }
    }

    /// The places asked for, in order, when only `limit` lookups are allowed.
    func asked(_ requests: [Request], first: [GeoCoordinate] = [], refining: Bool = false, anew: [GeoCoordinate] = [],
               limit: Int) async throws -> [GeoCoordinate] {
        let geocoder = FakeGeocoder()
        let policy = PlaceResolutionPolicy(deepestLevel: .locality, onlineAllowed: true, language: .german)
        let size = policy.cellMeters(refining: refining)
        var order = SeededRandom(seed: UInt64(requests.count * 31 + limit))
        _ = try await PlaceResolutionService(map: PlaceResolutionTests.map, geocoder: geocoder, cache: MemoryPlaceCache(), policy: policy,
                                             time: ManualTime().source)
            .resolve(requests.shuffled(using: &order), refining: refining, first: first.map { GeoCell($0, sizeMeters: size) },
                     askingAnew: Set(anew.map { GeoCell($0, sizeMeters: size) }), maxOnlineRequests: limit) { _ in }
        return geocoder.calls
    }

    @Test func theHomeComesBeforeEveryTrip() async throws {
        let home = Self.places(2, row: 0), trips = Self.places(8, row: 2)
        let all = Self.requests(trips, "trip", photos: 5, priority: 10) + Self.requests(home, "home", photos: 2)
        #expect(try await asked(all, first: [home[1]], limit: 1) == [home[1]])
        // Only that one cell: the rest of the town waits behind the trips, as before.
        #expect(try await !asked(all, first: [home[1]], limit: 9).contains(home[0]))
        // Two homes: in the order they are given.
        #expect(try await asked(all, first: [home[1], home[0]], limit: 3).prefix(2) == [home[1], home[0]])
        // No home known: trips first, as before.
        #expect(try await Set(asked(all, limit: 8)) == Set(trips))
    }

    /// The night iOS ends after a few lookups: a photo without a town never waits for a finer town of another.
    @Test func photosWithoutATownComeBeforeFinerTowns() async throws {
        let named = Self.places(12, row: 0), open = Self.places(6, row: 2), home = Self.places(1, row: 4)
        let all = Self.requests(named, "trip", photos: 5, priority: 10, hasTown: true) + Self.requests(open, "rest") + Self.requests(home, "home")
        let calls = try await asked(all, first: home, refining: true, limit: 9)
        #expect(calls.first == home[0])
        #expect(Set(calls.prefix(7)) == Set(open + home))
        #expect(Set(calls.suffix(2)).isSubset(of: named))
    }

    /// A home that has its town is not asked for a finer one before the others: that is no hurry.
    @Test func aNamedHomeIsNoHurry() async throws {
        let home = Self.places(1, row: 0), open = Self.places(3, row: 2), trips = Self.places(3, row: 4)
        let all = Self.requests(home, "home", photos: 9, hasTown: true) + Self.requests(open, "rest")
            + Self.requests(trips, "trip", priority: 10, hasTown: true)
        let calls = try await asked(all, first: home, refining: true, limit: 7)
        #expect(Set(calls.prefix(3)) == Set(open))
        #expect(Set(calls[3..<6]) == Set(trips))
        #expect(calls.last == home[0])
    }

    /// Trips, frequent places, the rest, big cells first, and those that have an answer already last (Z455): as before.
    @Test func theOrderOfTheRestIsWhatItWas() async throws {
        let spots = Self.places(5, row: 0)
        let all = Self.requests([spots[0]], "small") + Self.requests([spots[1]], "big", photos: 4) + Self.requests([spots[2]], "often", priority: 5)
            + Self.requests([spots[3]], "trip", priority: 10) + Self.requests([spots[4]], "anew", photos: 9, priority: 10, isAskedAnew: true)
        #expect(try await asked(all, anew: [spots[4]], limit: 5) == [spots[3], spots[2], spots[1], spots[0], spots[4]])
        // Asked anew stays last also at home: it has its name.
        #expect(try await asked(all, first: [spots[4]], anew: [spots[4]], limit: 5).last == spots[4])
    }
}
