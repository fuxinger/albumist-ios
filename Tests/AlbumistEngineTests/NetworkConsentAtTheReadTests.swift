import Foundation
import Synchronization
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistWorldMap
import AlbumistTestSupport

/// The user's network decisions hold right at the moment Albumist would use the network, also
/// after a wait (audit 9.12.2026):
/// - V-23: the text step decided a photo's iCloud download before it waited for a cooler iPhone;
///   switched off or off Wi-Fi meanwhile, the original was still downloaded.
/// - PRIV-11: the overnight refinement retried a refused place lookup after the consent to look
///   places up online was switched off.
@Suite("Network consent right before the read")
struct NetworkConsentAtTheReadTests {
    typealias Scripted = IncrementalAnalysisTests.ScriptedAnalyzer

    /// An iPhone that is too warm once: at the text step's first photo, right after its network
    /// was decided (`isOnWiFi`, only asked by the text step). While the run waits, `whileWaiting`
    /// runs (the user switches the consent off, or Wi-Fi goes).
    final class WarmOnce: AnalysisConditions, Sendable {
        let wifi = Locked(true)
        let armed = Locked(false)
        let waits = Locked(0)
        let whileWaiting = Locked<(@Sendable () async -> Void)?>(nil)

        func pauseReason() async -> PauseReason? { nil }

        func isOnWiFi() async -> Bool {
            if waits.withLock({ $0 }) == 0 { armed.withLock { $0 = true } }
            return wifi.withLock { $0 }
        }

        func pace() async -> AnalysisPace {
            let fire = armed.withLock { armed -> Bool in
                defer { armed = false }
                return armed
            }
            guard fire else { return .normal }
            if let hook = whileWaiting.withLock({ $0 }) { await hook() }
            waits.withLock { $0 += 1 }
            return .wait(.thermal)
        }
    }

    /// What the settings said at each read.
    final class Reads: Sendable {
        let values = Locked<[Bool]>([])
        func add(_ value: Bool) { values.withLock { $0.append(value) } }
        var all: [Bool] { values.withLock { $0 } }
    }

    final class Clock: Sendable {
        let value = Locked(Fixture.date("2026-07-01 12:00"))
        func advance(_ seconds: TimeInterval) { value.withLock { $0 += seconds } }
    }

    func settings(network: Bool) -> OrganizationSettings {
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        settings.privacy.allowNetworkForAnalysis = network
        return settings
    }

    func pipeline(store: AlbumistStore, assets: [AssetSnapshot], analyzer: Scripted, conditions: any AnalysisConditions,
                  network: Bool, clock: Clock = Clock()) -> AnalysisPipeline {
        AnalysisPipeline(
            store: store, reader: InMemoryLibraryReader(assets: assets), analyzer: analyzer, geocoder: FakeGeocoder(),
            map: IncrementalAnalysisTests.map, conditions: conditions, settings: settings(network: network),
            calendar: Fixture.calendar, time: ManualTime().source, batchSize: 10, now: { clock.value.withLock { $0 } }
        )
    }

    /// A screenshot only in iCloud, consent given, Wi-Fi on. The iPhone is warm at its turn, and
    /// while the run waits the user switches "Screenshots aus iCloud laden" off: it is read
    /// without the network (from the preview), no original is downloaded.
    @Test func consentSwitchedOffWhileTheIPhoneCoolsDownDownloadsNothing() async throws {
        let (assets, ids) = IncrementalAnalysisTests().screenshots(1)
        let analyzer = Scripted()
        analyzer.state.withLock {
            $0.cloudOnly = Set(ids)
            $0.original = [ids[0]: "Rechnung Betrag 42 Euro"]
        }
        let conditions = WarmOnce()
        let store = try AlbumistStore(url: nil)
        let pipeline = pipeline(store: store, assets: assets, analyzer: analyzer, conditions: conditions, network: true)
        let revoked = settings(network: false)
        conditions.whileWaiting.withLock { $0 = { await pipeline.update(settings: revoked) } }
        // What the pipeline's settings said at each read.
        let consentAtRead = Reads()
        analyzer.onText.withLock {
            $0 = { consentAtRead.add(await pipeline.settings.privacy.allowNetworkForAnalysis) }
        }
        _ = try await pipeline.run()
        #expect(conditions.waits.withLock { $0 } == 1)
        let calls = analyzer.state.withLock { $0.textCalls }
        #expect(calls.count == 1)
        #expect(calls.allSatisfy { !$0.1 }, "read without the network")
        #expect(consentAtRead.all == [false])
    }

    /// The same with Wi-Fi gone during the wait (mobile data not allowed for downloads).
    @Test func wiFiGoneWhileTheIPhoneCoolsDownDownloadsNothing() async throws {
        let (assets, ids) = IncrementalAnalysisTests().screenshots(1)
        let analyzer = Scripted()
        analyzer.state.withLock {
            $0.cloudOnly = Set(ids)
            $0.original = [ids[0]: "Rechnung Betrag 42 Euro"]
        }
        let conditions = WarmOnce()
        conditions.whileWaiting.withLock { $0 = { conditions.wifi.withLock { $0 = false } } }
        let store = try AlbumistStore(url: nil)
        _ = try await pipeline(store: store, assets: assets, analyzer: analyzer, conditions: conditions, network: true).run()
        #expect(conditions.waits.withLock { $0 } == 1)
        let calls = analyzer.state.withLock { $0.textCalls }
        #expect(calls.count == 1)
        #expect(calls.allSatisfy { !$0.1 }, "read without the network")
    }

    /// A screenshot read from its preview waits for its original. A later run may download it;
    /// switched off during the wait for a cooler iPhone, the photo is not read at all and keeps
    /// waiting, as when the consent is off from the start.
    @Test func aPhotoWaitingForItsOriginalKeepsWaitingWhenSwitchedOffMeanwhile() async throws {
        let (assets, ids) = IncrementalAnalysisTests().screenshots(1)
        let analyzer = Scripted()
        analyzer.state.withLock {
            $0.cloudOnly = Set(ids)
            $0.preview = [ids[0]: "Rechnvng"]
            $0.original = [ids[0]: "Rechnung Betrag 42 Euro"]
        }
        let store = try AlbumistStore(url: nil)
        let clock = Clock()
        // First run without consent: the preview is read.
        _ = try await pipeline(store: store, assets: assets, analyzer: analyzer, conditions: FakeConditions(), network: false, clock: clock).run()
        let before = try #require(try await store.result(TextResult.self, kind: "text", asset: ids[0]))
        #expect(before.text?.source == .localPreview)
        #expect(analyzer.state.withLock { $0.textCalls.count } == 1)

        // An hour later with consent: due for its original, but switched off while the iPhone cools down.
        clock.advance(3600)
        let conditions = WarmOnce()
        let pipeline = pipeline(store: store, assets: assets, analyzer: analyzer, conditions: conditions, network: true, clock: clock)
        let revoked = settings(network: false)
        conditions.whileWaiting.withLock { $0 = { await pipeline.update(settings: revoked) } }
        _ = try await pipeline.run()
        #expect(conditions.waits.withLock { $0 } == 1)
        #expect(analyzer.state.withLock { $0.textCalls.count } == 1, "not read again")
        let after = try #require(try await store.result(TextResult.self, kind: "text", asset: ids[0]))
        #expect(after == before)
        #expect(try await store.searchText("Betrag").isEmpty)
    }

    /// Overnight refinement through the pipeline: Apple refuses the first place lookup, and the
    /// user switches "Orte online genauer bestimmen" off right then. No retry goes out (before the
    /// fix: one more request 30 s later); the photos keep their country from the map.
    @Test func switchedOffDuringTheRefinementsRetrySendsNothing() async throws {
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2026-05-12", to: "2026-05-14", at: Fixture.Places.rome, perDay: 2)
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        settings.places.levels = [.country, .locality]
        let geocoder = IncrementalAnalysisTests.HookedGeocoder()
        geocoder.inner.failures = [.rateLimited(retryAfter: nil)]
        let store = try AlbumistStore(url: nil)
        let pipeline = AnalysisPipeline(
            store: store, reader: InMemoryLibraryReader(assets: lib.assets), analyzer: Scripted(),
            geocoder: geocoder, map: IncrementalAnalysisTests.map, conditions: FakeConditions(), settings: settings,
            calendar: Fixture.calendar, time: ManualTime().source
        )
        var off = settings
        off.privacy.allowOnlineGeocoding = false
        let revoked = off
        geocoder.onCall.withLock { $0 = { await pipeline.update(settings: revoked) } }
        _ = try await pipeline.run(mode: .refinement)
        #expect(geocoder.inner.calls.count == 1)
        let places = try await store.places()
        #expect(places.count == lib.assets.count)
        #expect(places.values.allSatisfy { $0.components.isoCountryCode == "IT" && $0.components.locality == nil })
    }
}
