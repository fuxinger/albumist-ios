import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// Text recognition fails on a few pictures, or on every one (BEFUNDE Z538). Five errors of Vision in a row ended the run as if it read
/// nothing any more, and nothing was counted against the pictures: five unreadable screenshots next to each other ended every run from
/// then on before the suggestions, so new photos brought none. Now a picture that was read before is asked first.
@Suite("Text that cannot be read")
struct TextFailureTests {
    struct VisionFailed: Error {}

    /// Reads every picture but `broken` (an error of Vision) and `cloud` (nothing of it on the iPhone). `quietAgain`: Photos does not
    /// answer for a picture it was asked for before, which only the question does (`AnalysisPipeline.stillReadsText`).
    final class TextReader: ContentAnalyzing, @unchecked Sendable {
        let broken = Hook<@Sendable (AssetID) -> Bool>({ _ in false })
        let cloud = Locked<Set<AssetID>>([]), quietAgain = Locked(false)
        let reads = Locked<[(id: AssetID, network: Bool)]>([])
        /// Before a picture is read: how often it was read before in this test.
        let onRead = Hook<@Sendable (AssetID, Int) async throws -> Void>({ _, _ in })

        func analyzeContent(_ asset: AssetSnapshot, request: ContentAnalysisRequest) async throws -> ContentAnalysis {
            ContentAnalysis(labels: [LabelScore("food", 0.7)], source: .localPreview)
        }

        func recognizeText(_ asset: AssetSnapshot, allowNetwork: Bool) async throws -> TextAnalysis {
            let before = reads.withLock { reads in
                defer { reads.append((asset.id, allowNetwork)) }
                return reads.count { $0.id == asset.id }
            }
            try await onRead.now(asset.id, before)
            await Task.yield()
            if before > 0, quietAgain.withLock({ $0 }) { throw PhotosNotResponding(lane: .read, what: "image", notSent: false) }
            if cloud.withLock({ $0.contains(asset.id) }) { throw AnalysisError.unreadable }
            if broken.now(asset.id) { throw VisionFailed() }
            return TextAnalysis(text: "Ihre Bestellung Lieferung", source: .original)
        }

        func count(_ id: AssetID) -> Int { reads.withLock { $0.count { $0.id == id } } }
    }

    struct World {
        let store: AlbumistStore, reader: InMemoryLibraryReader, text = TextReader(), pipeline: AnalysisPipeline
        let clock = HeldClock(Fixture.date("2026-07-01 12:00"))
        var photos: [AssetID] = [], screenshots: [AssetID] = []

        /// A photo a day at home in June and a screenshot a day in May. `lanes`: how many are read side by side. With one they come back
        /// in their order; with two a good one can come back after the bad one behind it, and then says itself that Vision still reads.
        init(photos: Int = 12, screenshots: Int = 12, network: Bool = false, lanes: Int = 2) throws {
            var lib = LibraryBuilder(), settings = OrganizationSettings()
            for day in 0..<photos {
                self.photos.append(lib.photo(at: Fixture.date("2026-06-01 12:00").addingTimeInterval(Double(day) * 86_400), Fixture.Places.munichHome))
            }
            for day in 0..<screenshots { self.screenshots.append(Self.screenshot(day, in: &lib)) }
            settings.privacy.allowNetworkForAnalysis = network
            (store, reader) = (try AlbumistStore(url: nil), InMemoryLibraryReader(assets: lib.assets))
            pipeline = AnalysisPipeline(
                store: store, reader: reader, analyzer: text, geocoder: FakeGeocoder(), map: AnalysisReliabilityTests.map,
                conditions: FakeConditions(), settings: settings, calendar: Fixture.calendar, textLanes: lanes,
                now: { [clock] in clock.now.withLock { $0 } })
        }

        static func screenshot(_ day: Int, in lib: inout LibraryBuilder) -> AssetID {
            lib.photo(at: Fixture.date("2026-05-01 20:00").addingTimeInterval(Double(day) * 86_400), nil, subtypes: .screenshot)
        }

        func breaks(_ ids: some Sequence<AssetID>) {
            let ids = Set(ids)
            text.broken.set { ids.contains($0) }
        }

        /// Five more screenshots after the others.
        func addFive() async -> [AssetID] {
            var lib = LibraryBuilder()
            for day in 20..<25 { _ = Self.screenshot(day, in: &lib) }
            let new = lib.assets.map { asset in
                var asset = asset
                asset.id = AssetID("new-\(asset.id.rawValue)")
                return asset
            }
            await reader.set(assets: await reader.assets + new)
            return new.map(\.id)
        }

        func texts() async throws -> [AssetID: TextResult] { try await store.results(TextResult.self, kind: "text") }
        func later() { clock.now.withLock { $0 += TextResult.retrySpacing } }
    }

    /// Five unreadable screenshots side by side, wherever they are among the others: every run comes to its suggestions. They are tried
    /// a few times, hours apart, and then left alone, as one alone always was.
    @Test(arguments: [0, 4, 7])
    func fiveUnreadablePicturesDoNotStopTheRuns(from first: Int) async throws {
        let w = try World(), bad = w.screenshots[first..<(first + 5)]
        w.breaks(bad)
        var made: [Date] = []
        for run in 1...5 {
            let report = try await w.pipeline.run()
            #expect(report.isComplete && !report.analyzerUnavailable, "run \(run)")
            made.append(try #require(try await w.pipeline.latestProposals()?.generatedAt))
            w.later()
        }
        #expect(made == made.sorted() && Set(made).count == 5)
        #expect(bad.map(w.text.count) == Array(repeating: TextResult.maxRetries, count: 5))
        let texts = try await w.texts()
        #expect(texts.count == 12 && texts.values.count { $0.text != nil } == 7)
    }

    /// Fewer than five, and no picture after them to say that Vision works: they were read again in every run, forever.
    @Test(arguments: [1, 3])
    func theLastPicturesOfTheRunAreCountedToo(_ count: Int) async throws {
        let w = try World(), bad = w.screenshots.suffix(count)
        w.breaks(bad)
        for _ in 0..<3 { #expect(try await w.pipeline.run().isComplete) }
        #expect(bad.map(w.text.count) == Array(repeating: 1, count: count))
        for _ in 0..<4 {
            w.later()
            #expect(try await w.pipeline.run().isComplete)
        }
        #expect(bad.map(w.text.count) == Array(repeating: TextResult.maxRetries, count: count))
    }

    /// No picture was ever read: a photo without text is asked, and nothing of it is kept.
    @Test func whereNoTextWasEverReadAPhotoIsAsked() async throws {
        let w = try World(screenshots: 5)
        w.breaks(w.screenshots)
        let report = try await w.pipeline.run()
        #expect(report.isComplete && !report.analyzerUnavailable && report.textRecognized == 0)
        #expect(w.photos.map(w.text.count).reduce(0, +) == 1)
        #expect(Set(try await w.texts().keys) == Set(w.screenshots))
        #expect(try await w.store.indexedTexts().isEmpty)
    }

    /// Vision reads nothing, from the first picture on or from the seventh: the run ends as before, and nothing is counted.
    @Test(arguments: [0, 6])
    func whenVisionReadsNothingTheRunEnds(after good: Int) async throws {
        let w = try World()
        w.text.broken.set { [unowned text = w.text] _ in text.reads.withLock { $0.count } > good }
        let report = try await w.pipeline.run()
        #expect(report.analyzerUnavailable && report.pausedBecause == .timeBudget)
        #expect(try await w.texts().values.allSatisfy { $0.retries == nil && $0.text != nil })
        #expect(w.text.reads.withLock { $0.count } <= good + AnalysisPipeline.analyzerFailureLimit + 5)
        w.breaks([])
        let next = try await w.pipeline.run()
        #expect(next.isComplete)
        #expect(try await w.texts().count == 12)
    }

    /// The pictures read before may be only in iCloud by now, which says nothing of Vision: the next one is asked. Never with the network.
    @Test(arguments: [false, true])
    func picturesOnlyInTheCloudSayNothing(network: Bool) async throws {
        let w = try World(screenshots: 6, network: network)
        #expect(try await w.pipeline.run().isComplete)
        w.text.cloud.withLock { $0 = Set(w.screenshots.dropFirst()) }
        w.breaks(await w.addFive())
        w.later()
        let report = try await w.pipeline.run()
        #expect(report.isComplete && !report.analyzerUnavailable)
        let asked = w.text.reads.withLock { $0 }.dropFirst(6).filter { w.screenshots.contains($0.id) }
        #expect(asked.last?.id == w.screenshots[0] && asked.allSatisfy { !$0.network })
    }

    /// None of the pictures that could tell is on the iPhone, a new one that still loads its photos: nobody can say whether Vision reads.
    /// Every run stopped there, before the suggestions, until one of them had come (BEFUNDE Z787). Now it goes on, and nothing is counted
    /// against the five; once one can say it, they are.
    @Test(arguments: [0, 6])
    func whereNobodyCanSayItTheRunGoesOn(readBefore: Int) async throws {
        let w = try World(screenshots: max(readBefore, 5))
        if readBefore > 0 { #expect(try await w.pipeline.run().isComplete) }
        let bad = readBefore > 0 ? await w.addFive() : w.screenshots
        w.breaks(bad)
        w.text.cloud.withLock { $0 = Set(w.photos + w.screenshots).subtracting(bad) }
        for run in 1...4 {
            w.later()
            let report = try await w.pipeline.run()
            #expect(report.isComplete && !report.analyzerUnavailable, "run \(run)")
            #expect(try await w.texts().keys.allSatisfy { !bad.contains($0) })
        }
        w.text.cloud.withLock { $0 = [] }
        w.later()
        #expect(try await w.pipeline.run().isComplete)
        let texts = try await w.texts()
        #expect(bad.allSatisfy { texts[$0]?.retries == 1 })
    }

    /// A Pause while it is asked whether Vision still reads is a Pause: nothing is counted, and the next run goes on.
    @Test(.timeLimit(.minutes(5))) func aPauseDuringTheQuestion() async throws {
        let w = try World(lanes: 1), control = AnalysisRunControl(), bad = w.screenshots.suffix(5)
        w.breaks(bad)
        // Only the question reads a picture a second time. The answer does not come before the Pause is seen: a read that has just
        // succeeded is an answer, and what failed is then counted, Pause or not.
        w.text.onRead.set { _, before in
            guard before > 0 else { return }
            control.pause()
            try await Task.sleep(for: .seconds(3_600))
        }
        let report = try await w.pipeline.run(control: control)
        #expect(control.isPaused && report.pausedBecause == .userPaused && !report.analyzerUnavailable)
        #expect(try await w.texts().values.allSatisfy { $0.retries == nil })
        w.text.onRead.set { _, _ in }
        #expect(try await w.pipeline.run().isComplete)
    }

    /// Photos does not answer the question: in the middle the run ends with that error, as for any picture; at the end the last pictures
    /// just wait for the next run.
    @Test(arguments: [(5, true), (2, false)])
    func photosDoesNotAnswerTheQuestion(_ count: Int, ends: Bool) async throws {
        let w = try World(lanes: 1)
        w.breaks(w.screenshots.suffix(count))
        w.text.quietAgain.withLock { $0 = true }
        if ends {
            await #expect(throws: PhotosNotResponding.self) { try await w.pipeline.run() }
        } else {
            #expect(try await w.pipeline.run().isComplete)
        }
        #expect(try await w.texts().count == 12 - count)
        w.text.quietAgain.withLock { $0 = false }
        #expect(try await w.pipeline.run().isComplete)
        #expect(try await w.texts().count == 12)
    }

    /// Two are read side by side, and the last good one comes back after the first of the five bad ones. It says that Vision reads: that
    /// bad one is counted, only four are left in a row, and nobody is asked before the end. The run is complete, and none is lost.
    @Test(.timeLimit(.minutes(10))) func aGoodPictureThatComesBackLateIsTheAnswer() async throws {
        let w = try World(lanes: 2), bad = w.screenshots.suffix(5), good = w.screenshots[6]
        w.breaks(bad)
        w.text.quietAgain.withLock { $0 = true }
        // The good one comes back once the first bad one has, which makes room for the second; the second only after the good one,
        // which makes room for the third.
        let backAfter = [good: w.screenshots[8], w.screenshots[8]: w.screenshots[9]], text = w.text
        text.onRead.set { id, _ in
            guard let other = backAfter[id] else { return }
            while text.count(other) == 0 { try await Task.sleep(for: .milliseconds(1)) }
        }
        #expect(try await w.pipeline.run().isComplete)
        let texts = try await w.texts()
        #expect(texts.count == 8 && texts[w.screenshots[7]]?.retries == 1)
        w.text.quietAgain.withLock { $0 = false }
        #expect(try await w.pipeline.run().isComplete)
        #expect(try await w.texts().count == 12)
    }
}
