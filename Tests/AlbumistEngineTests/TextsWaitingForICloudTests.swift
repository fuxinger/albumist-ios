import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// Screenshots whose original is only in iCloud, with loading allowed. After three evenings in a Wi-Fi without internet their text was never
/// read from the original again (BEFUNDE Z788): orders and tickets were missing in the albums and the search for good, and nothing said so.
@Suite("Texts that wait for iCloud", .timeLimit(.minutes(5)))
struct TextsWaitingForICloudTests {
    struct VisionFailed: Error {}

    /// While `offline` no original comes; then the small preview is read, or with `noPreview` nothing is there at all. Vision, or with
    /// `isFile` the file itself, fails on the originals of `broken`.
    final class CloudReader: ContentAnalyzing, @unchecked Sendable {
        let offline = Locked(true), asked = Locked<[AssetID]>([]), broken = Locked<Set<AssetID>>([]), isFile = Locked(false), noPreview: Bool
        /// Runs whenever an original is asked for, for example so that the clock goes on as in a Wi-Fi that hangs.
        let waits = Hook<@Sendable () -> Void>({})
        init(noPreview: Bool) { self.noPreview = noPreview }

        func analyzeContent(_ asset: AssetSnapshot, request: ContentAnalysisRequest) async throws -> ContentAnalysis {
            ContentAnalysis(labels: [LabelScore("food", 0.7)], source: .localPreview)
        }

        func recognizeText(_ asset: AssetSnapshot, allowNetwork: Bool) async throws -> TextAnalysis {
            if allowNetwork { asked.withLock { $0.append(asset.id) }; waits.now() }
            if allowNetwork, !offline.withLock({ $0 }), broken.withLock({ $0.contains(asset.id) }) {
                throw isFile.withLock { $0 } ? AnalysisError.unreadable : VisionFailed() as any Error
            }
            if allowNetwork, !offline.withLock({ $0 }) { return TextAnalysis(text: "Ihre Bestellung Lieferung", source: .original) }
            if noPreview { throw AnalysisError.originalNotAvailable }
            return TextAnalysis(text: "", source: .localPreview)
        }

        func takeAsked() -> [AssetID] { asked.withLock { asked in defer { asked = [] }; return asked } }
    }

    struct World {
        let store: AlbumistStore, text: CloudReader, clock = HeldClock(Fixture.date("2026-07-01 18:00")), conditions = FakeConditions()
        let pipeline: AnalysisPipeline

        init(count: Int, noPreview: Bool) throws {
            var lib = LibraryBuilder(), settings = OrganizationSettings()
            for day in 1...count { lib.photo(at: Fixture.date("2026-05-01 20:00").addingTimeInterval(Double(day) * 86_400), nil, subtypes: .screenshot) }
            settings.privacy.allowNetworkForAnalysis = true
            (store, text) = (try AlbumistStore(url: nil), CloudReader(noPreview: noPreview))
            pipeline = AnalysisPipeline(store: store, reader: InMemoryLibraryReader(assets: lib.assets), analyzer: text, geocoder: FakeGeocoder(),
                                        map: AnalysisReliabilityTests.map, conditions: conditions, settings: settings, calendar: Fixture.calendar,
                                        now: { [clock] in clock.now.withLock { $0 } })
        }

        /// A run `after` this much time; how many texts it says are read later.
        func run(after seconds: TimeInterval = 3_700) async throws -> Int {
            clock.now.withLock { $0 += seconds }
            let report = try await pipeline.run(mode: .refinement)
            #expect(report.isComplete)
            return report.textWaitingForOriginal
        }

        func read() async throws -> Int {
            try await store.results(TextResult.self, kind: "text").values.count { $0.text?.source == .original }
        }
    }

    /// Three evenings without internet, then one with it: all are read, and until then the sheet "Analyse" says that they come later.
    @Test(arguments: [false, true])
    func afterThreeEveningsWithoutInternet(noPreview: Bool) async throws {
        let w = try World(count: 4, noPreview: noPreview)
        for _ in 0..<3 { #expect(try await w.run() == 4) }
        // Tried as often as others: from now on once a day, and said.
        _ = w.text.takeAsked()
        #expect(try await w.run() == 4 && w.text.takeAsked().isEmpty)
        #expect(try await w.run(after: 86_400) == 4 && w.text.takeAsked().count == 4)
        w.text.offline.withLock { $0 = false }
        #expect(try await w.run() == 4 && w.text.takeAsked().isEmpty)
        #expect(try await w.run(after: 86_400) == 0)
        #expect(try await w.read() == 4)
        // Read is read.
        _ = w.text.takeAsked()
        #expect(try await w.run(after: 7 * 86_400) == 0 && w.text.takeAsked().isEmpty)
    }

    /// Weeks in a Wi-Fi without internet: each day only a few are asked for, never the same ones first, so no night is spent on time limits.
    @Test func manyThatDoNotComeCostLittle() async throws {
        let w = try World(count: 12, noPreview: false), limit = AnalysisPipeline.analyzerFailureLimit
        for _ in 0..<3 { _ = try await w.run() }
        var asked: Set<AssetID> = []
        for _ in 0..<3 {
            _ = w.text.takeAsked()
            #expect(try await w.run(after: 86_400) == 12)
            let today = w.text.takeAsked()
            #expect(today.count == limit)
            asked.formUnion(today)
        }
        #expect(asked.count == 12)
        w.text.offline.withLock { $0 = false }
        #expect(try await w.run(after: 86_400) == 0)
        #expect(try await w.read() == 12)
    }

    /// One original never comes: after two weeks it is asked for once a week, and the start page no longer says for good that the rest
    /// comes later (as Z490 for photos). When it comes, it is read.
    @Test(arguments: [false, true])
    func oneThatNeverComes(noPreview: Bool) async throws {
        let w = try World(count: 1, noPreview: noPreview)
        for _ in 0..<3 { _ = try await w.run() }
        var later = 0, asked = 0
        for _ in 0..<60 {
            _ = w.text.takeAsked()
            later += try await w.run(after: 86_400)
            asked += w.text.takeAsked().count
        }
        #expect(later == TextResult.maxDailyRetries - TextResult.maxRetries - 1 && (16...18).contains(asked), "later \(later), asked \(asked)")
        w.text.offline.withLock { $0 = false }
        #expect(try await w.run(after: 7 * 86_400) == 0)
        #expect(try await w.read() == 1)
    }

    /// At last the originals come, and cannot be read: not loaded anew each night, and not said to come later. A few a week are asked for.
    @Test(arguments: [false, true])
    func originalsThatCannotBeRead(isFile: Bool) async throws {
        let w = try World(count: 9, noPreview: false), good = AssetID("asset-000008")
        for _ in 0..<3 { _ = try await w.run() }
        w.text.offline.withLock { $0 = false }
        w.text.isFile.withLock { $0 = isFile }
        w.text.broken.withLock { $0 = Set((1...9).map { AssetID(String(format: "asset-%06d", $0)) }).subtracting([good]) }
        var asked: [Int] = [], later = 0
        for _ in 0..<9 {
            _ = w.text.takeAsked()
            later = try await w.run(after: 86_400)
            asked.append(w.text.takeAsked().count)
        }
        #expect(later == 0 && asked.allSatisfy { $0 <= 6 } && asked.reduce(0, +) <= 20, "later \(later), asked \(asked)")
        #expect(try await w.read() == 1)
    }

    /// Without Wi-Fi nothing is asked for, and every run says what waits, not only the first one (BEFUNDE Z800). With Wi-Fi all are read.
    @Test(arguments: [false, true])
    func withoutWiFi(noPreview: Bool) async throws {
        let w = try World(count: 4, noPreview: noPreview)
        w.text.offline.withLock { $0 = false }
        w.conditions.set(pauseAfterChecks: nil, wifi: false)
        for _ in 0..<5 { #expect(try await w.run(after: 86_400) == 4) }
        #expect(w.text.takeAsked().isEmpty)
        w.conditions.set(pauseAfterChecks: nil, wifi: true)
        #expect(try await w.run() == 0)
        #expect(try await w.read() == 4)
    }

    /// A Wi-Fi that hangs: each original runs into its time limit of three minutes. One run waits ten minutes for them, not ten hours before
    /// its final suggestions (BEFUNDE Z800); the others are read from their preview and wait for the next run. When iCloud answers, all are read.
    @Test(arguments: [false, true])
    func inAWiFiThatHangs(noPreview: Bool) async throws {
        let w = try World(count: 60, noPreview: noPreview)
        w.text.waits.set { [clock = w.clock] in clock.now.withLock { $0 += 180 } }
        for _ in 0..<5 {
            #expect(try await w.run() == 60)
            #expect(w.text.takeAsked().count == 4)
        }
        w.text.offline.withLock { $0 = false }
        #expect(try await w.run(after: 86_400) == 0)
        #expect(try await w.read() == 60)
    }

    /// Originals that come now and then: the run goes on, however long it takes.
    @Test func inASlowWiFi() async throws {
        let w = try World(count: 20, noPreview: false)
        w.text.offline.withLock { $0 = false }
        w.text.waits.set { [clock = w.clock] in clock.now.withLock { $0 += 170 } }
        #expect(try await w.run() == 0)
        #expect(try await w.read() == 20)
    }

    /// Results from before this was kept, and pictures that are here but cannot be read: as before.
    @Test func whatIsLate() {
        let now = Date(timeIntervalSinceReferenceDate: 0), day = ContentAnalysis.inCloudRetrySpacing
        let preview = TextAnalysis(text: "", source: .localPreview)
        let late = TextResult(text: preview, retries: 3, lastAttempt: now)
        #expect(late.isLate && !late.shouldRetry(networkAllowed: true, now: now + day - 1) && late.shouldRetry(networkAllowed: true, now: now + day))
        #expect(!late.shouldRetry(networkAllowed: false, now: now + 9 * day))
        #expect(!TextResult(text: preview, retries: 2, lastAttempt: now).isLate && TextResult(text: preview, retries: 2, lastAttempt: now).isReadLater)
        #expect(late.isReadLater && TextResult(waitingForOriginal: true).isReadLater && TextResult().failedAgain(isMissing: true, at: now).isReadLater)
        #expect(!TextResult().isReadLater && !TextResult().failedAgain(isMissing: false, at: now).isReadLater)
        #expect(!TextResult(text: TextAnalysis(text: "Hallo", source: .original)).isReadLater)
        // After two weeks once a week, no longer said; the same at once for an original that came and cannot be read.
        let old = TextResult(text: preview, retries: TextResult.maxDailyRetries, lastAttempt: now), came = late.failedAgain(isMissing: false, at: now)
        for rare in [old, came] {
            #expect(!rare.isLate && !rare.isReadLater && rare.comesLast && !rare.shouldRetry(networkAllowed: true, now: now + 7 * day - 1))
            #expect(rare.shouldRetry(networkAllowed: true, now: now + 7 * day) && !rare.shouldRetry(networkAllowed: false, now: now + 7 * day))
        }
        #expect(came.failedInCloud == false && came.retries == 4 && TextResult().failedAgain(isMissing: false, at: now).failedInCloud == nil)
        #expect(late.failedAgain(isMissing: true, at: now).isLate && came.failedAgain(isMissing: true, at: now).isLate)
        let unreadable = TextResult(retries: 3, lastAttempt: now)
        #expect(!unreadable.isLate && !unreadable.shouldRetry(networkAllowed: true, now: now + 99 * day))
        #expect(!TextResult(text: TextAnalysis(text: "Hallo", source: .original)).shouldRetry(networkAllowed: true, now: now + 99 * day))
    }
}
