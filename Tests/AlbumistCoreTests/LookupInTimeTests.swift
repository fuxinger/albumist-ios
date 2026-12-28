import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Z508 (check of 23.12.2026, M2): Apple's geocoder may stay silent for long, and nothing that waits for it may stand still.
@Suite("Z508: a lookup without an answer ends in time")
struct LookupInTimeTests {
    static let place = GeoCoordinate(latitude: 50.0, longitude: 8.6)

    /// Silent for good, and deaf to a cancelled task, like Apple's. Whoever waited for its answer would hang until the time limit of the test:
    /// no clock is read, because beside the whole suite even a test that does not wait may take a minute.
    final class Silent: ReverseGeocoding, Sendable {
        let asked = Locked(0)
        private let kept = Locked<[CheckedContinuation<Void, Never>]>([])
        func reverseGeocode(_ coordinate: GeoCoordinate, in language: TitleLanguage) async throws -> PlaceComponents? {
            asked.withLock { $0 += 1 }
            await withCheckedContinuation { answer in kept.withLock { $0.append(answer) } }
            return PlaceComponents(isoCountryCode: "DE", country: "Germany", locality: "Zu spät")
        }
    }

    func resolve(_ geocoder: Silent, limit: Duration, shouldStop: (@Sendable () async -> Bool)? = nil) async throws -> PlaceResolutionService.Outcome {
        let policy = PlaceResolutionPolicy(deepestLevel: .locality, onlineAllowed: true, language: .german)
        let service = PlaceResolutionService(map: PlaceResolutionTests.map, geocoder: geocoder, cache: MemoryPlaceCache(), policy: policy,
                                             time: ManualTime().source, lookup: LookupInTime(limit: limit))
        let requests = PlaceOrderTests.requests(PlaceOrderTests.places(5, row: 0), "p")
        return try await service.resolve(requests, shouldStop: shouldStop) { _ in }
    }

    /// As offline: the next lookup would only be silent as well, so a run is not held once for each of its places.
    @Test(.timeLimit(.minutes(10))) func silentForTooLongIsOffline() async throws {
        let geocoder = Silent()
        let outcome = try await resolve(geocoder, limit: .milliseconds(600))
        #expect(outcome.stoppedBecauseOffline && outcome.onlineRequests == 1 && geocoder.asked.withLock { $0 } == 1)
        #expect(outcome.pendingOnline.count == 5 && outcome.asked.isEmpty)
    }

    /// "Pause", or whoever waits: at once, not after the answer.
    @Test(.timeLimit(.minutes(10))) func stopsWhileItWaits() async throws {
        let geocoder = Silent()
        let outcome = try await resolve(geocoder, limit: .seconds(3600)) { geocoder.asked.withLock { $0 } > 0 }
        #expect(outcome.stoppedAsking && !outcome.stoppedBecauseOffline && geocoder.asked.withLock { $0 } == 1)
        #expect(outcome.pendingOnline.count == 5)
    }

    @Test func theAppWaitsNoLongerThanTwentySeconds() { #expect(LookupInTime().limit == .seconds(20)) }
}
