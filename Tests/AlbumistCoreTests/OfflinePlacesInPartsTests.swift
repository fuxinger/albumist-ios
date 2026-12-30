import Foundation
import Testing
@testable import AlbumistCore
import AlbumistWorldMap
import AlbumistTestSupport

/// Offline places (from a review of the place resolution): places saved in parts of 2,000.
@Suite("Offline places in parts")
struct OfflinePlacesInPartsTests {
    static let map: OfflineWorldMap = try! WorldMapResource.load()

    func requests(_ place: GeoCoordinate, count: Int, prefix: String) -> [PlaceResolutionService.Request] {
        (0..<count).map { i in
            .init(assetID: AssetID("\(prefix)-\(i)"), coordinate: Fixture.jitter(place, seed: i, meters: 300), priority: 0)
        }
    }

    func service(level: PlaceLevel, geocoder: FakeGeocoder?) -> PlaceResolutionService {
        PlaceResolutionService(
            map: Self.map, geocoder: geocoder, cache: MemoryPlaceCache(),
            policy: PlaceResolutionPolicy(deepestLevel: level, onlineAllowed: true, language: .german),
            throttle: .apple, time: ManualTime().source
        )
    }

    /// Default settings (trips on, so towns): each photo is one resolved place. The country
    /// saved early from the map is subtracted when the town comes (`offlineOnly[$0] != nil`),
    /// but `offlineOnly` now holds only the last part: the earlier parts count twice.
    @Test func eachPlaceCountedOnceAtTownLevel() async throws {
        let n = 2 * PlaceResolutionService.offlineChunk + 500
        let outcome = try await service(level: .locality, geocoder: FakeGeocoder())
            .resolve(requests(Fixture.Places.rome, count: n, prefix: "r")) { _ in }
        #expect(outcome.resolved == n, "resolved \(outcome.resolved) for \(n) photos")
    }

    /// The stress run (default settings, offline): "0 von 50.233 Orten" for a minute. At town
    /// level every request needs the online lookup, so the parts save countries but the count
    /// stays at 0 until the loop ends; offline it stays 0 for the whole step.
    @Test func countMovesDuringTheMapPassAtTownLevel() async throws {
        // Adapted with the fix: the count of places stays honest (no town is final before its
        // lookup, so it stays 0 offline); what moves is the pass's own "geprüft" count.
        actor Log { var counts: [Int] = []; var final: [Int] = []; func add(_ n: Int) { counts.append(n) }; func addFinal(_ n: Int) { final.append(n) } }
        let log = Log()
        let n = 2 * PlaceResolutionService.offlineChunk + 500
        _ = try await service(level: .locality, geocoder: FakeGeocoder(failures: [.offline]))
            .resolve(requests(Fixture.Places.rome, count: n, prefix: "r"), progress: { await log.addFinal($0) },
                     checked: { await log.add($0) }) { _ in }
        let counts = await log.counts
        #expect(Set(counts).count > 1, "counts while the map pass ran: \(counts)")
        #expect(counts == counts.sorted() && counts.last == n)
        #expect(await log.final.allSatisfy { $0 == 0 }, "places counted before their town was known")
    }

    /// BEFUNDE Z695: photos whose towns are still open go straight to the lookups, but the cell of each takes a look at the map first, 5 s
    /// for 50,000 of them. That is counted too, and a Pause in the middle only puts it off: the next run ends as one without.
    @Test func openTownsAreCountedAndPausedAsWell() async throws {
        let n = 3 * PlaceResolutionService.offlineChunk + 500
        // Near the Vatican: each photo's cell depends on the border.
        let open = requests(Fixture.Places.rome, count: n, prefix: "r").map {
            PlaceResolutionService.Request(assetID: $0.assetID, coordinate: $0.coordinate, hasCountry: true)
        }
        let counts = Locked<[Int]>([]), places = Locked<[AssetID: PlaceComponents]>([:])
        func run(_ geocoder: FakeGeocoder, pausedAt count: Int? = nil) async throws -> PlaceResolutionService.Outcome {
            counts.withLock { $0 = [] }
            places.withLock { $0 = [:] }
            return try await service(level: .locality, geocoder: geocoder).resolve(
                open,
                checked: { count in
                    #expect(geocoder.calls.isEmpty, "asked before all were looked at")
                    counts.withLock { $0.append(count) }
                },
                paused: { counts.withLock { $0.last == count } },
                sink: { found in places.withLock { $0.merge(found.mapValues(\.components)) { $1 } } }
            )
        }
        let whole = try await run(FakeGeocoder()), named = places.withLock { $0 }, seen = counts.withLock { $0 }
        #expect(seen.starts(with: stride(from: PlaceResolutionService.looksUntilSaid, through: n, by: PlaceResolutionService.looksUntilSaid)))
        #expect(seen == seen.sorted() && seen.last == n)
        #expect(named.count == n && whole.pendingOnline.isEmpty)

        let geocoder = FakeGeocoder(), stopped = try await run(geocoder, pausedAt: 2_000)
        #expect(counts.withLock { $0 } == Array(stride(from: PlaceResolutionService.looksUntilSaid, through: 2_000, by: PlaceResolutionService.looksUntilSaid)))
        #expect(places.withLock { $0.isEmpty } && geocoder.calls.isEmpty)
        #expect(stopped.pendingOnline == Set(open.map(\.assetID)) && !stopped.reachedAll)
        let after = try await run(geocoder)
        #expect(places.withLock { $0 } == named && after.onlineRequests == whole.onlineRequests)
    }

    /// Stopped in the middle, the count goes on where it stood, and it moves while the photos before are looked at beside the others. With
    /// a handful of new photos among many it begins anew instead of standing. Either way another number comes after at most 400 looks at
    /// the map: with 1,000 the card stood still for 14 s (BEFUNDE Z758, 10,187 photos and 47 with no country, as photos at sea).
    @Test(arguments: [(3_000, 100, 3_000), (3_000, 3, 100), (3_000, 10, 3_000), (10_187, 47, 10_187), (10_187, 33, 100)])
    func openTownsBesideNewPhotosAreCounted(_ before: Int, new: Int, first: Int) async throws {
        let all = requests(Fixture.Places.rome, count: before + new, prefix: "r").enumerated().map { index, photo in
            PlaceResolutionService.Request(assetID: photo.assetID, coordinate: photo.coordinate, hasCountry: index < before)
        }
        let counts = Locked<[Int]>([]), places = Locked<Set<AssetID>>([])
        _ = try await service(level: .locality, geocoder: FakeGeocoder()).resolve(
            all, checked: { count in counts.withLock { $0.append(count) } }, sink: { found in places.withLock { $0.formUnion(found.keys) } }
        )
        let seen = counts.withLock { $0 }
        #expect(try #require(seen.first) - first < 10 && seen.last == all.count && seen == seen.sorted(), "\(seen)")
        #expect(Set(seen).count >= all.count / 400, "\(seen)")
        #expect(places.withLock { $0.count } == all.count)
    }
}
