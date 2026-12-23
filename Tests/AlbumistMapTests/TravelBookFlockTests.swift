import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Which photos the closing album comes apart into (`TravelBookFlock`).
@Suite("Reisealbum: the photos that fly away")
struct TravelBookFlockTests {
    static let florence = GeoCoordinate(latitude: 43.77, longitude: 11.25)

    static func trip(_ name: String, _ year: Int, _ count: Int, moves: Set<Int> = []) -> TravelBookTrip {
        TravelBookPagesTests.trip(name, year, count, moves: moves)
    }

    @Test("Never more than 64 small and five large photos, none twice, most of them this trip's, some of every other trip", arguments: [0, 1, 3, 40, 400])
    func howMany(count: Int) {
        let own = Self.trip("own", 2025, count), others = (0..<6).map { Self.trip("trip\($0)", 2010 + $0, 30) }
        let flock = TravelBookFlock(trip: own, others: others, place: nil)
        #expect(flock.small.count == 64 && Set(flock.small).count == 64 && flock.big.count == 5 && Set(flock.big).count == 5)
        #expect(flock.small.filter(own.photos.contains).count == min(count, 40))
        #expect(others.allSatisfy { other in flock.small.contains { other.photos.contains($0) } })
        #expect(flock.big.filter(own.photos.contains).count == min(count, 3))
    }

    @Test("A library with one trip of one photo, and with none, still says goodbye")
    func almostNothing() {
        let one = TravelBookFlock(trip: Self.trip("own", 2025, 1), others: [], place: Self.florence)
        #expect(one.small == [AssetID("own-0")] && one.big == [AssetID("own-0")])
        let none = TravelBookFlock(trip: Self.trip("own", 2025, 0), others: [Self.trip("own", 2025, 4)], place: nil)
        #expect(none.small.isEmpty && none.big.isEmpty && none.evening == nil, "the trip itself is no other trip")
        let alone = TravelBookFlock(trip: Self.trip("own", 2025, 90), others: [], place: nil)
        #expect(alone.small.count == 64 && alone.big.count == 5)
    }

    @Test("What moves comes close first: videos and Live Photos of this trip and of another")
    func movingFirst() {
        let own = Self.trip("own", 2025, 30, moves: [4, 9, 21]), still = Self.trip("still", 2024, 9), other = Self.trip("other", 2020, 9, moves: [3])
        let flock = TravelBookFlock(trip: own, others: [still, other], place: nil)
        #expect(flock.big.prefix(3) == [AssetID("own-4"), AssetID("other-3"), AssetID("own-9")] && flock.big.contains(AssetID("own-21")))
    }

    private struct Shot {
        var hour: Double, keywords: Set<String>, aspect: Double

        init(_ hour: Double, _ keywords: Set<String>, _ aspect: Double) { (self.hour, self.keywords, self.aspect) = (hour, keywords, aspect) }
    }

    @Test("The evening photo is this trip's: a sunset the analysis saw, else a sky while the sun stood low, wide before upright; else none")
    func evening() {
        func trip(_ looks: [Shot]) -> TravelBookTrip {
            var made = Self.trip("own", 2025, looks.count)
            for (photo, look) in zip(made.photos, looks) {
                // 3 June 2025 in Florence: the sun sets at 18:50 UTC.
                let taken = Date(timeIntervalSince1970: 1_748_908_800 + look.hour * 3_600)
                made.looks[photo] = PhotoPair.Look(taken: taken, keywords: look.keywords, aspect: look.aspect)
            }
            return made
        }
        func chosen(_ looks: [Shot], place: GeoCoordinate? = Self.florence) -> AssetID? {
            TravelBookFlock(trip: trip(looks), others: [], place: place).evening
        }
        #expect(chosen([Shot(11, ["sky"], 1.5), Shot(12, ["sunset_sunrise"], 0.75), Shot(19, ["sunset_sunrise"], 1.5)]) == AssetID("own-2"))
        #expect(chosen([Shot(11, ["sky"], 1.5), Shot(12, ["sunset_sunrise"], 0.75)]) == AssetID("own-1"), "an upright one is better than none")
        #expect(chosen([Shot(11, ["sky"], 1.5), Shot(18.7, ["people"], 1.5), Shot(18.7, ["sky", "people"], 1.33)]) == AssetID("own-2"))
        #expect(chosen([Shot(11, ["sky"], 1.5), Shot(18.7, ["people"], 1.5)]) == nil && chosen([Shot(18.7, ["sky"], 1.5)], place: nil) == nil)
        #expect(chosen([Shot(19, ["sunset_sunrise"], 5)]) == nil, "a panorama does not fill the sky")
        let other = Self.trip("other", 2020, 3)
        #expect(TravelBookFlock(trip: Self.trip("own", 2025, 3), others: [other], place: Self.florence).evening == nil)
    }
}
