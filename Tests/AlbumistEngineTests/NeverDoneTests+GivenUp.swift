import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// Photos given up as unreadable are named, each with its reason (Z490).
extension NeverDoneTests {
    /// Z490 (Fuchs, 23.12.2026): one photo stayed open for five weeks, and nothing said which one or why. Given up, the
    /// analysis is done and names it, with the reason: only in iCloud, or a file that cannot be read.
    @Test func aPhotoGivenUpIsNamedWithItsReason() async throws {
        var lib = LibraryBuilder()
        let ids = lib.daily(from: "2026-05-01", to: "2026-05-30", at: Fixture.Places.munichHome, perDay: 1)
        let damaged = ids[7]
        let analyzer = FailingAnalyzer(unreadable: [damaged], unreadableReads: .max)
        let clock = Clock()
        let w = try Self.world(lib.assets, analyzer: analyzer, now: { clock.now })
        func line(_ d: DerivedLibraryStatus) -> AnalysisDoneLine? {
            AnalysisDoneLine.make(photos: d.photos, analyzed: d.analyzed, givenUp: d.givenUp.count, later: 0, wentThrough: true)
        }
        for attempt in 1...ContentAnalysis.maxFailedAttempts {
            #expect(try await w.pipeline.run().isComplete)
            clock.advance(ContentAnalysis.retrySpacing)
            let d = try await w.derived()
            #expect(d.unreadable == 1)
            // Still tried: part way. Given up: done, with its check mark.
            let givenUp = attempt == ContentAnalysis.maxFailedAttempts
            #expect(d.givenUp.map(\.id) == (givenUp ? [damaged] : []), "after \(attempt) tries")
            #expect(line(d) == (givenUp ? .unreadable(photos: 1) : .partly(analyzed: 29, photos: 30)), "after \(attempt) tries")
        }
        let d = try await w.derived()
        #expect(d.givenUp.first?.onlyInCloud == false)
        #expect(d.givenUp.first?.date == lib.assets.first { $0.id == damaged }?.creationDate)

        // One given up by an earlier version has no reason: it is tried once more within a day, then once a week as before.
        var old = try #require(try await w.store.result(ContentAnalysis.self, kind: "content", asset: damaged))
        old.failedInCloud = nil
        try await w.store.saveResult(old, kind: "content", asset: damaged, version: AnalysisPipeline.contentVersion)
        let before = analyzer.reads(damaged)
        clock.advance(86_400)
        for _ in 1...3 {
            #expect(try await w.pipeline.run().isComplete)
            clock.advance(2 * 3_600)
        }
        #expect(analyzer.reads(damaged) == before + 1)
        #expect(try await w.derived().givenUp.first?.onlyInCloud == false)
    }

    /// A new iPhone loads its previews over days: given up while they were in iCloud, the photos are looked for every day, not after a week
    /// (finding Z659); a file that cannot be read once a week as before.
    @Test func whatIsOnlyInCloudIsTriedEveryDay() {
        let last = Fixture.date("2026-05-01 10:00")
        for (inCloud, days) in [(true, 1.0), (false, 7)] {
            var content = ContentAnalysis()
            (content.failedAttempts, content.lastAttempt, content.failedInCloud) = (ContentAnalysis.maxFailedAttempts, last, inCloud)
            #expect(!content.isGivenUpAndDueAgain(now: last.addingTimeInterval(days * 86_400 - 60)), "in iCloud \(inCloud)")
            #expect(content.isGivenUpAndDueAgain(now: last.addingTimeInterval(days * 86_400)), "in iCloud \(inCloud)")
            content.failedAttempts = 2
            #expect(!content.isGivenUpAndDueAgain(now: last.addingTimeInterval(30 * 86_400)))
        }
    }

    /// The same for photos whose picture is only in iCloud, newest first, and only those of the chosen year.
    @Test func photosOnlyInCloudAreNamedNewestFirst() async throws {
        var lib = LibraryBuilder()
        let ids = lib.daily(from: "2026-05-01", to: "2026-05-30", at: Fixture.Places.munichHome, perDay: 1)
        let earlier = lib.photo(at: Fixture.date("2025-05-02 10:00"), Fixture.Places.munichHome)
        let clock = Clock()
        let w = try Self.world(lib.assets, analyzer: CloudOnlyAnalyzer(cloud: [ids[3], ids[20], earlier]), now: { clock.now })
        for _ in 0..<ContentAnalysis.maxFailedAttempts {
            #expect(try await w.pipeline.run().isComplete)
            clock.advance(ContentAnalysis.retrySpacing)
        }
        let all = try await w.derived()
        #expect(all.givenUp.map(\.id) == [ids[20], ids[3], earlier])
        #expect(all.givenUp.allSatisfy { $0.onlyInCloud == true })
        let facts = try await w.pipeline.currentFacts()
        let contents = try await w.store.results(ContentAnalysis.self, kind: "content")
        let year = DerivedLibraryStatus.derive(
            facts: facts, snapshot: nil, settings: w.settings, overrides: OverrideSet([]), contents: contents, managed: [],
            inventory: try await w.store.loadInventory(), scope: .year(2026), calendar: Fixture.calendar)
        #expect(year.givenUp.map(\.id) == [ids[20], ids[3]] && year.unreadable == 2)
    }

    /// Photos without a picture on the iPhone, as `VisionAnalyzer` reports them.
    struct CloudOnlyAnalyzer: ContentAnalyzing {
        var cloud: Set<AssetID>
        func analyzeContent(_ asset: AssetSnapshot, request: ContentAnalysisRequest) async throws -> ContentAnalysis {
            if cloud.contains(asset.id) { throw AnalysisError.originalNotAvailable }
            return ContentAnalysis(labels: [], source: .localPreview)
        }
        func recognizeText(_ asset: AssetSnapshot, allowNetwork: Bool) async throws -> TextAnalysis {
            TextAnalysis(text: "", source: .original)
        }
    }
}
