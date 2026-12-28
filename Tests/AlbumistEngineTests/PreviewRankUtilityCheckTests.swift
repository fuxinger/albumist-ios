import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// Z200: when Vision's utility check fails (`CalculateImageAestheticsScoresRequest`), the labels
/// alone may miss a photographed letter. Such a look does not make the photo a known ordinary
/// photo: it ranks like one not looked at yet (`PreviewRank.unknown`: after every ordinary photo
/// for previews and covers, never the shared atlas image). Results stored before the flag was
/// kept stay as they were.
@Suite("Preview ranks: a look whose utility check failed (Z200)")
struct PreviewRankUtilityCheckTests {
    static let date = Date(timeIntervalSince1970: 1_750_000_000)

    /// The facts of one picture analysed as `content`, as the pipeline stores them.
    func facts(_ content: ContentAnalysis) -> AssetFacts {
        let asset = AssetSnapshot(id: "x", creationDate: Self.date)
        return FactsAssembler.assemble(assets: [asset], places: [:], contents: ["x": content], texts: [:],
                                       trips: [], frequentPlaces: [], groups: [], inventory: CollectionInventory([]))[0]
    }

    @Test func aLookWhoseUtilityCheckFailedIsNotAKnownPhoto() {
        // A photographed letter the labels missed ("document" below 0.5): an ordinary photo before Z200.
        let letter = ContentAnalysis(labels: [LabelScore("document", 0.3), LabelScore("table", 0.6)], utilityCheckFailed: true)
        #expect(!letter.isDocumentLike)
        #expect(!facts(letter).contentKnown)
        #expect(PreviewRank(facts(letter)) == .unknown)
        // What the labels do say still counts: a document label hides it as before.
        #expect(PreviewRank(facts(ContentAnalysis(labels: [LabelScore("document", 0.9)], utilityCheckFailed: true))) == .sensitive)
        // The check answered: as before.
        #expect(PreviewRank(facts(ContentAnalysis(labels: [LabelScore("lake", 0.9)], isUtility: false))) == .photo)
        #expect(PreviewRank(facts(ContentAnalysis(isUtility: true))) == .sensitive)
        // Stored before the flag was kept (no flag, no utility answer): stays an ordinary photo.
        let older = ContentAnalysis(labels: [LabelScore("lake", 0.9)])
        #expect(facts(older).contentKnown)
        #expect(PreviewRank(facts(older)) == .photo)
    }

    @Test func anOrdinaryPhotoComesFirstForCoversAndPreviews() {
        let letter = AssetSnapshot(id: "letter", creationDate: Self.date)
        let lake = AssetSnapshot(id: "lake", creationDate: Self.date.addingTimeInterval(60))
        let all = FactsAssembler.assemble(
            assets: [letter, lake], places: [:],
            contents: ["letter": ContentAnalysis(labels: [LabelScore("table", 0.6)], utilityCheckFailed: true),
                       "lake": ContentAnalysis(labels: [LabelScore("lake", 0.9)], isUtility: false)],
            texts: [:], trips: [], frequentPlaces: [], groups: [], inventory: CollectionInventory([]))
        let ranks = PreviewRank.ranks(of: all)
        #expect(ranks == ["letter": .unknown])
        #expect(PreviewPicker.firstSuited(["letter", "lake"], count: 1, ranks: ranks) == ["lake"])
    }

    /// Labels added later (`addingLabels`, "Themen" or "Dokumente" turned on): a look that answers
    /// decides what the first left open; a failed later check never undoes an answer.
    @Test func aLaterLookDecidesWhatTheFirstLeftOpen() {
        let failed = ContentAnalysis(utilityCheckFailed: true)
        let answered = ContentAnalysis(labels: [LabelScore("lake", 0.9)], isUtility: false)
        let failedAgain = ContentAnalysis(labels: [LabelScore("lake", 0.9)], utilityCheckFailed: true)
        #expect(failed.addingLabels(of: answered).utilityCheckFailed == nil)
        #expect(failed.addingLabels(of: answered).isUtility == false)
        #expect(failed.addingLabels(of: failedAgain).utilityCheckFailed == true)
        // Stored before the flag was kept, and the check fails in the new look: not known.
        #expect(ContentAnalysis().addingLabels(of: failedAgain).utilityCheckFailed == true)
        let first = ContentAnalysis(isUtility: true)
        #expect(first.addingLabels(of: failedAgain).utilityCheckFailed == nil)
        #expect(first.addingLabels(of: failedAgain).isUtility == true)
    }

    @Test func storedResultsKeepTheFlagAndOlderOnesReadWithout() throws {
        let failed = ContentAnalysis(labels: [LabelScore("lake", 0.9)], utilityCheckFailed: true)
        #expect(try JSONDecoder().decode(ContentAnalysis.self, from: JSONEncoder().encode(failed)) == failed)
        // Without the flag nothing new is written: a result of an older version (no such key) reads as before.
        let older = try JSONEncoder().encode(ContentAnalysis(isUtility: false))
        #expect(String(bytes: older, encoding: .utf8)?.contains("utilityCheckFailed") == false)
        let read = try JSONDecoder().decode(ContentAnalysis.self, from: older)
        #expect(read.utilityCheckFailed == nil && read.isUtility == false)
    }
}

/// Z200 in a run: a photo whose utility check failed is left out of "Gerade angesehen" (it may be
/// a letter the labels missed), its result keeps the flag, and the run and the stored results
/// count it for the diagnostic report (how often the check fails on an iPhone).
@Suite("Analysis: a failed utility check in a run (Z200)")
struct UtilityCheckRunTests {
    /// Fails the utility check for the photos named "unsure…"; the others are ordinary photos.
    struct Analyzer: ContentAnalyzing {
        let base = FakeContentAnalyzer()

        func analyzeContent(_ asset: AssetSnapshot, request: ContentAnalysisRequest) async throws -> ContentAnalysis {
            var result = try await base.analyzeContent(asset, request: request)
            if asset.id.rawValue.hasPrefix("unsure") {
                result.utilityCheckFailed = true
            } else {
                result.isUtility = false
            }
            return result
        }

        func recognizeText(_ asset: AssetSnapshot, allowNetwork: Bool) async throws -> TextAnalysis {
            try await base.recognizeText(asset, allowNetwork: allowNetwork)
        }
    }

    @Test func aPhotoWhoseCheckFailedIsNotShownAsLookedAtAndIsCounted() async throws {
        let start = Date(timeIntervalSince1970: 1_750_000_000)
        let assets = (0..<12).map { i in
            AssetSnapshot(id: AssetID(i.isMultiple(of: 3) ? "unsure\(i)" : "photo\(i)"),
                          creationDate: start.addingTimeInterval(Double(i) * 60))
        }
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        let store = try AlbumistStore(url: nil)
        let pipeline = AnalysisPipeline(
            store: store, reader: InMemoryLibraryReader(assets: assets), analyzer: Analyzer(),
            geocoder: FakeGeocoder(), map: EmptyLibraryPipelineTests.map, conditions: FakeConditions(), settings: settings,
            calendar: Fixture.calendar, time: ManualTime().source)
        let seen = Locked<[AssetID]>([])
        let report = try await pipeline.run(onProgress: { progress in seen.withLock { $0 += progress.recent } })
        let recent = seen.withLock { $0 }
        #expect(!recent.isEmpty)
        #expect(recent.allSatisfy { $0.rawValue.hasPrefix("photo") }, "\(recent)")
        #expect(report.utilityCheckFailed == 4)
        let stored = try await store.analyzedResults(ContentAnalysis.self, kind: "content",
                                                     version: AnalysisPipeline.contentVersion, of: assets.map(\.id))
        #expect(Set(stored.filter { $0.value.utilityCheckFailed == true }.keys) == ["unsure0", "unsure3", "unsure6", "unsure9"])
        // A second run looks at nothing again and counts 0; the stored total still says 4 (second review, M1).
        #expect(try await pipeline.run().utilityCheckFailed == 0)
        let status = DerivedLibraryStatus.derive(
            facts: try await pipeline.currentFacts(), snapshot: try await pipeline.latestProposals(), settings: settings,
            overrides: OverrideSet(try await store.overrides()), contents: try await store.results(ContentAnalysis.self, kind: "content"),
            managed: [], inventory: try await store.loadInventory(), scope: .all, calendar: Fixture.calendar)
        #expect(status.analyzed == 12 && status.utilityUnknown == 4)
    }
}
