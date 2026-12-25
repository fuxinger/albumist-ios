import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// Z538 in both steps at once, in a new library: the newest pictures cannot be looked at, some screenshots cannot be read, and some fail
/// in both. Each step asks other pictures whether Vision works, and the text step may ask one that the image step could look at.
@Suite("Vision fails on some pictures in both steps")
struct VisionFailsOnBothStepsTests {
    /// The image step fails on `looks`, the text step as `text` says.
    final class Reader: ContentAnalyzing, @unchecked Sendable {
        let text = TextFailureTests.TextReader(), looks: @Sendable (AssetID) -> Bool

        init(looks: @escaping @Sendable (AssetID) -> Bool) { self.looks = looks }

        func analyzeContent(_ asset: AssetSnapshot, request: ContentAnalysisRequest) async throws -> ContentAnalysis {
            if looks(asset.id) { throw TextFailureTests.VisionFailed() }
            return try await text.analyzeContent(asset, request: request)
        }

        func recognizeText(_ asset: AssetSnapshot, allowNetwork: Bool) async throws -> TextAnalysis {
            try await text.recognizeText(asset, allowNetwork: allowNetwork)
        }
    }

    /// `shared`: how many of the unreadable screenshots cannot be looked at either.
    @Test(arguments: [0, 2, 5]) func everyRunComesToItsSuggestions(_ shared: Int) async throws {
        let world = try TextFailureTests.World(photos: 30, screenshots: 5), clock = world.clock
        // The 12 newest photos of all, so no picture was looked at before them; no screenshot of this library can be read.
        let unseen = Set(world.photos.suffix(12) + world.screenshots.prefix(shared)), reader = Reader(looks: { unseen.contains($0) })
        let unread = Set(world.screenshots)
        reader.text.broken.withLock { $0 = { unread.contains($0) } }
        let pipeline = AnalysisPipeline(
            store: world.store, reader: world.reader, analyzer: reader, geocoder: FakeGeocoder(), map: AnalysisReliabilityTests.map,
            conditions: FakeConditions(), settings: OrganizationSettings(), calendar: Fixture.calendar, now: { clock.now.withLock { $0 } })
        var made: [Date] = []
        for run in 1...6 {
            let report = try await pipeline.run()
            #expect(report.isComplete && !report.analyzerUnavailable, "run \(run)")
            made.append(try #require(try await pipeline.latestProposals()?.generatedAt))
            world.later()
        }
        #expect(Set(made).count == 6 && made == made.sorted())
        // Tried a few times in each step, then left alone; every other photo has its result.
        #expect(try await world.store.countNeedingAnalysis(version: AnalysisPipeline.contentVersion, labelsVersion: AnalysisPipeline.labelsVersion) == 0)
        let content = try await world.store.results(ContentAnalysis.self, kind: "content", minimumVersion: 0)
        #expect(content.values.count { $0.failedAttempts != nil } == unseen.count && content.count == 35)
        #expect(world.screenshots.allSatisfy { reader.text.count($0) <= TextResult.maxRetries })
    }

    /// Vision fails for good: neither step counts anything, and once it works again nothing is missing.
    @Test func whenVisionFailsInBoth() async throws {
        let world = try TextFailureTests.World(photos: 30, screenshots: 5), clock = world.clock, down = Locked(true)
        let reader = Reader(looks: { _ in down.withLock { $0 } })
        reader.text.broken.withLock { $0 = { _ in down.withLock { $0 } } }
        let pipeline = AnalysisPipeline(
            store: world.store, reader: world.reader, analyzer: reader, geocoder: FakeGeocoder(), map: AnalysisReliabilityTests.map,
            conditions: FakeConditions(), settings: OrganizationSettings(), calendar: Fixture.calendar, now: { clock.now.withLock { $0 } })
        for _ in 1...3 {
            #expect(try await pipeline.run().analyzerUnavailable)
            world.later()
        }
        #expect(try await world.store.results(ContentAnalysis.self, kind: "content", minimumVersion: 0).isEmpty)
        #expect(try await world.texts().isEmpty)
        down.withLock { $0 = false }
        #expect(try await pipeline.run().isComplete)
        #expect(try await world.texts().values.count { $0.text != nil } == 5)
    }
}
