import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// Photos fail in a row: is it Vision, or are they the problem (`AnalysisPipeline.stillReads`)? In each of these states every run
/// stopped at the same photos as if Vision did not work, and there were no new suggestions (BEFUNDE Z619, the rest of Z538).
@Suite("Vision fails on photos in a row")
struct VisionQuestionTests {
    struct VisionFailed: Error {}

    final class Reader: ContentAnalyzing, @unchecked Sendable {
        /// Vision's error for these; `onlyLabels`: only where the labels are asked for.
        let broken = Locked<Set<AssetID>>([]), inCloud = Locked<Set<AssetID>>([]), onlyLabels = Locked(false)

        func analyzeContent(_ asset: AssetSnapshot, request: ContentAnalysisRequest) async throws -> ContentAnalysis {
            if inCloud.withLock({ $0.contains(asset.id) }) { throw AnalysisError.originalNotAvailable }
            if broken.withLock({ $0.contains(asset.id) }), !onlyLabels.withLock({ $0 }) || request.classify { throw VisionFailed() }
            return ContentAnalysis(labels: request.classify ? [LabelScore("food", 0.7)] : [], source: .localPreview, aestheticsScore: 0.4, isUtility: false)
        }

        func recognizeText(_ asset: AssetSnapshot, allowNetwork: Bool) async throws -> TextAnalysis { TextAnalysis(text: "", source: .original) }
    }

    struct World {
        let store: AlbumistStore, reader: InMemoryLibraryReader, vision = Reader(), pipeline: AnalysisPipeline
        let clock = HeldClock(Fixture.date("2026-07-01 12:00"))
        /// Oldest first.
        var photos: [AssetID] = []

        init(photos: Int, settings: OrganizationSettings = OrganizationSettings()) throws {
            var lib = LibraryBuilder()
            for number in 0..<photos {
                self.photos.append(lib.photo(at: Fixture.date("2026-01-01 12:00").addingTimeInterval(Double(number) * 40_000), Fixture.Places.munichHome))
            }
            (store, reader) = (try AlbumistStore(url: nil), InMemoryLibraryReader(assets: lib.assets))
            pipeline = AnalysisPipeline(
                store: store, reader: reader, analyzer: vision, geocoder: FakeGeocoder(), map: AnalysisReliabilityTests.map,
                conditions: FakeConditions(), settings: settings, calendar: Fixture.calendar, now: { [clock] in clock.now.withLock { $0 } })
        }

        /// The next run, two hours later; how many photos are still to look at after it.
        func run() async throws -> (report: AnalysisPipeline.Report, open: Int) {
            clock.now.withLock { $0 += 7_200 }
            let report = try await pipeline.run()
            return (report, try await store.countNeedingAnalysis(version: AnalysisPipeline.contentVersion, labelsVersion: AnalysisPipeline.labelsVersion))
        }
    }

    /// „Themen“ and „Dokumente“ switched on again, and the newest photos fail with their topics. They were read before, without them,
    /// so the question whether Vision still works went to just these photos.
    @Test(arguments: [4, 5, 8, 12]) func theNewestFailOnlyWithTheirTopics(_ count: Int) async throws {
        var settings = OrganizationSettings()
        settings.enabledAreas.subtract([.imageCategories, .documents])
        let world = try World(photos: 40, settings: settings)
        world.vision.onlyLabels.withLock { $0 = true }
        world.vision.broken.withLock { $0 = Set(world.photos.suffix(count)) }
        #expect(try await world.run().report.isComplete)
        settings.enabledAreas.formUnion([.imageCategories, .documents])
        _ = await world.pipeline.update(settings: settings)
        let first = try await world.run()
        #expect(first.report.isComplete && !first.report.analyzerUnavailable)
        #expect(first.open == count, "all others have their topics")
        for _ in 2...ContentAnalysis.maxFailedAttempts {
            let later = try await world.run()
            #expect(later.report.isComplete && !later.report.analyzerUnavailable)
        }
        #expect(try await world.run().open == 0, "tried a few times, then left alone")
        #expect(try await world.store.results(ContentAnalysis.self, kind: "content", minimumVersion: 0).values.allSatisfy { $0.failedAttempts == nil })
    }

    /// The newest photo Vision has read fails since then, and so do five new ones: one photo does not say that Vision is gone.
    @Test func thePhotoItAsksHasGoneBad() async throws {
        let world = try World(photos: 40), new = Set(world.photos.suffix(5)), all = await world.reader.assets
        await world.reader.set(assets: all.filter { !new.contains($0.id) })
        #expect(try await world.run().report.isComplete)
        world.vision.broken.withLock { $0 = Set(world.photos.suffix(6)) }
        await world.reader.set(assets: all)
        for _ in 1...ContentAnalysis.maxFailedAttempts {
            let (report, _) = try await world.run()
            #expect(report.isComplete && !report.analyzerUnavailable)
        }
        #expect(try await world.run().open == 0)
    }

    /// Every photo it has read is only in iCloud by now, and there is no network: nobody says that Vision fails. The run goes on, and
    /// nothing is counted against the five.
    @Test func allItHasReadAreInICloud() async throws {
        let world = try World(photos: 40), new = Set(world.photos.suffix(5)), all = await world.reader.assets
        await world.reader.set(assets: all.filter { !new.contains($0.id) })
        #expect(try await world.run().report.isComplete)
        world.vision.broken.withLock { $0 = new }
        world.vision.inCloud.withLock { $0 = Set(world.photos).subtracting(new) }
        await world.reader.set(assets: all)
        for _ in 1...4 {
            let (report, open) = try await world.run()
            #expect(report.isComplete && !report.analyzerUnavailable && open == 5)
        }
        // Home again: now it can ask, and the five are tried a few times.
        world.vision.inCloud.withLock { $0 = [] }
        for _ in 1...ContentAnalysis.maxFailedAttempts { #expect(try await world.run().report.isComplete) }
        #expect(try await world.run().open == 0)
    }

    /// Vision fails for every photo: the run ends, nothing is counted, and once it works again nothing is missing.
    @Test(arguments: [5, 6, 30]) func visionIsGone(_ new: Int) async throws {
        let world = try World(photos: 25 + new), late = Set(world.photos.suffix(new)), all = await world.reader.assets
        await world.reader.set(assets: all.filter { !late.contains($0.id) })
        #expect(try await world.run().report.isComplete)
        await world.reader.set(assets: all)
        world.vision.broken.withLock { $0 = Set(world.photos) }
        for _ in 1...3 {
            let (report, open) = try await world.run()
            #expect(report.analyzerUnavailable && !report.isComplete && open == new)
        }
        #expect(try await world.store.results(ContentAnalysis.self, kind: "content", minimumVersion: 0).values.allSatisfy { $0.failedAttempts == nil })
        world.vision.broken.withLock { $0 = [] }
        let (report, open) = try await world.run()
        #expect(report.isComplete && open == 0)
    }
}
