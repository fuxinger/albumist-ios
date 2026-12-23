import Foundation
import Synchronization
import Testing
@testable import AlbumistCore
import AlbumistWorldMap
import AlbumistTestSupport

/// "Orte online genauer bestimmen" switched off while a lookup waits (audit 9.12.2026, PRIV-11):
/// the consent is read right before every request to Apple, also after a wait for a free slot of
/// the throttle or after a refusal, so no coordinate leaves the iPhone after the switch. The cell
/// stays open (not cached, its photos wait), and no slot is taken for a request that is not made.
/// Before the fix the overnight refinement still sent the coordinate after its wait (1 request
/// after a slot wait, up to 3 retries after a refusal), and a run in the app sent one when the
/// switch came while the cache was read.
@Suite("Place lookup consent at the request")
struct PlaceConsentTests {
    static let map: OfflineWorldMap = PlaceResolutionTests.map

    /// The switch as the user sets it.
    final class Consent: Sendable {
        let state = Locked(true)
        var isOn: Bool { state.withLock { $0 } }
        func switchOff() { state.withLock { $0 = false } }
        func switchOn() { state.withLock { $0 = true } }
    }

    /// Records every request with whether the consent was on when it went out.
    final class SpyGeocoder: ReverseGeocoding, Sendable {
        let consent: Consent
        let inner: FakeGeocoder
        let log = Locked<[Bool]>([])
        let afterCall: @Sendable (Int) -> Void

        init(consent: Consent, failures: [GeocodingError] = [], afterCall: @escaping @Sendable (Int) -> Void = { _ in }) {
            self.consent = consent
            inner = FakeGeocoder(failures: failures)
            self.afterCall = afterCall
        }

        func reverseGeocode(_ coordinate: GeoCoordinate, in language: TitleLanguage) async throws -> PlaceComponents? {
            let count = log.withLock { $0.append(consent.isOn); return $0.count }
            afterCall(count)
            return try await inner.reverseGeocode(coordinate, in: language)
        }

        var calls: Int { log.withLock { $0.count } }
        var callsWithoutConsent: Int { log.withLock { $0.filter { !$0 }.count } }
    }

    /// What the lookup said about its wait: the time left, `nil` when it ended.
    final class WaitLog: Sendable {
        let values = Locked<[Duration?]>([])
        func add(_ left: Duration?) { values.withLock { $0.append(left) } }
        var all: [Duration?] { values.withLock { $0 } }
    }

    /// A cache that runs `onRead` when it is read (the user switches meanwhile).
    actor HookedCache: PlaceCaching {
        let inner = MemoryPlaceCache()
        private let onRead: @Sendable () -> Void
        init(onRead: @escaping @Sendable () -> Void) { self.onRead = onRead }
        func cachedPlace(cell: GeoCell) async throws -> PlaceComponents? {
            onRead()
            return try await inner.cachedPlace(cell: cell)
        }
        func cachePlace(_ components: PlaceComponents, cell: GeoCell, resolvedAt: Date) async throws {
            try await inner.cachePlace(components, cell: cell, resolvedAt: resolvedAt)
        }
    }

    func service(_ geocoder: SpyGeocoder, cache: any PlaceCaching = MemoryPlaceCache(), throttle: RequestThrottle = .apple,
                 time: ManualTime, log: RequestLog = RequestLog()) -> PlaceResolutionService {
        PlaceResolutionService(
            map: Self.map, geocoder: geocoder, cache: cache,
            policy: PlaceResolutionPolicy(deepestLevel: .locality, onlineAllowed: true, language: .german),
            throttle: throttle, time: time.source, requestLog: log
        )
    }

    /// Two photos in two cells of Italy (the map knows the country, the town needs Apple).
    let twoCells: [PlaceResolutionService.Request] = [
        .init(assetID: "a", coordinate: Fixture.Places.rome),
        .init(assetID: "b", coordinate: Fixture.Places.gardaLake),
    ]

    /// Overnight refinement: the second cell waits for a free slot (one lookup a minute here), and
    /// the user switches off during the wait (the card shows its countdown). Nothing more is sent,
    /// the wait ends within a slice instead of running down the minute, the countdown ends with it,
    /// and the throttle holds only the request that was made.
    @Test func switchedOffWhileWaitingForASlotSendsNothing() async throws {
        let consent = Consent()
        let geocoder = SpyGeocoder(consent: consent)
        let time = ManualTime()
        let log = RequestLog()
        let throttle = RequestThrottle(maxRequests: 1, window: .seconds(60))
        let cache = MemoryPlaceCache()
        let waits = WaitLog()
        let outcome = try await service(geocoder, cache: cache, throttle: throttle, time: time, log: log)
            .resolve(twoCells, refining: true, mayWait: true, onlineAllowed: { consent.isOn },
                     waiting: { left in
                         waits.add(left)
                         if left != nil { consent.switchOff() }
                     }, sink: { _ in })
        #expect(geocoder.calls == 1)
        #expect(geocoder.callsWithoutConsent == 0)
        // The cell that waited stays open: nothing cached for it, its photo waits for a later run.
        #expect(outcome.pendingOnline.count == 1)
        #expect(outcome.withoutCountry.isEmpty)
        #expect(await cache.cells.count == 1)
        #expect(outcome.onlineRequests == 1)
        #expect(!outcome.stoppedAsking)
        #expect(!outcome.stoppedBecauseThrottled)
        #expect(time.now.withLock { $0 } <= PlaceResolutionService.waitSlice)
        #expect(waits.all.last == .some(nil))
        #expect(log.count(at: time.now.withLock { $0 }, throttle) == 1)
    }

    /// Overnight refinement: Apple refuses the first request (also how `SystemGeocoder` reports a
    /// network error while online), and the user switches off right then. No retry goes out, and
    /// the wait before it (30 s, or the `retryAfter` Apple names) ends at once.
    @Test(arguments: [nil, 300] as [Double?])
    func switchedOffAfterARefusalRetriesNothing(retryAfter: Double?) async throws {
        let consent = Consent()
        let geocoder = SpyGeocoder(consent: consent, failures: [.rateLimited(retryAfter: retryAfter)], afterCall: { _ in consent.switchOff() })
        let time = ManualTime()
        let outcome = try await service(geocoder, time: time)
            .resolve([.init(assetID: "a", coordinate: Fixture.Places.rome)], refining: true, mayWait: true,
                     onlineAllowed: { consent.isOn }, sink: { _ in })
        #expect(geocoder.calls == 1)
        #expect(geocoder.callsWithoutConsent == 0)
        #expect(outcome.pendingOnline == [AssetID("a")])
        #expect(!outcome.stoppedBecauseThrottled)
        #expect(time.now.withLock { $0 } == .zero)
    }

    /// A run in the app does not wait, but the cache is read between the cell's check and the
    /// request (the store may be busy): switched off then, nothing is sent either.
    @Test func switchedOffWhileTheCacheIsReadSendsNothing() async throws {
        let consent = Consent()
        let geocoder = SpyGeocoder(consent: consent)
        let cache = HookedCache { consent.switchOff() }
        let outcome = try await service(geocoder, cache: cache, time: ManualTime())
            .resolve(twoCells, mayWait: false, onlineAllowed: { consent.isOn }, sink: { _ in })
        #expect(geocoder.calls == 0)
        #expect(outcome.pendingOnline == [AssetID("a"), AssetID("b")])
        #expect(await cache.inner.cells.isEmpty)
    }

    /// The next run right after, with the consent on again, asks the cell left open (and waits
    /// for its slot as usual): the town comes, every request with the consent.
    @Test func theNextRunWithTheConsentOnAsksTheOpenCell() async throws {
        let consent = Consent()
        let geocoder = SpyGeocoder(consent: consent)
        let time = ManualTime()
        let log = RequestLog()
        let throttle = RequestThrottle(maxRequests: 1, window: .seconds(60))
        let cache = MemoryPlaceCache()
        let first = try await service(geocoder, cache: cache, throttle: throttle, time: time, log: log)
            .resolve(twoCells, refining: true, mayWait: true, onlineAllowed: { consent.isOn },
                     waiting: { left in if left != nil { consent.switchOff() } }, sink: { _ in })
        let open = twoCells.filter { first.pendingOnline.contains($0.assetID) }
        try #require(open.count == 1)

        consent.switchOn()
        let collector = ResultCollector()
        let second = try await service(geocoder, cache: cache, throttle: throttle, time: time, log: log)
            .resolve(open, refining: true, mayWait: true, onlineAllowed: { consent.isOn }, sink: { await collector.add($0) })
        #expect(geocoder.calls == 2)
        #expect(geocoder.callsWithoutConsent == 0)
        #expect(second.pendingOnline.isEmpty)
        #expect(await cache.cells.count == 2)
        #expect(await collector.places[open[0].assetID]?.components.locality != nil)
        // It waited for the minute of the first request, as the throttle says.
        #expect(time.now.withLock { $0 } >= .seconds(60))
    }

    /// Pause during the wait for a slot still ends the wait within a slice and stops asking, as
    /// before: nothing is sent, the cell waits.
    @Test func pauseWhileWaitingForASlotStopsAsking() async throws {
        let consent = Consent()
        let paused = Consent()
        paused.switchOff()
        let geocoder = SpyGeocoder(consent: consent)
        let time = ManualTime()
        let outcome = try await service(geocoder, throttle: RequestThrottle(maxRequests: 1, window: .seconds(60)), time: time)
            .resolve(twoCells, refining: true, mayWait: true, shouldStop: { paused.isOn }, onlineAllowed: { consent.isOn },
                     waiting: { left in if left != nil { paused.switchOn() } }, sink: { _ in })
        #expect(geocoder.calls == 1)
        #expect(outcome.stoppedAsking)
        #expect(outcome.pendingOnline.count == 1)
        #expect(time.now.withLock { $0 } <= PlaceResolutionService.waitSlice)
    }
}
