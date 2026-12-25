import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
@testable import AlbumistStore
import AlbumistTestSupport

/// A195: the photos of „Deine Zeitreise“ are looked at before all others, beside the places step. What the analysis finds, stores
/// and says stays what it is without the journey, whatever stops the search.
@Suite("A195: the journey's photos first")
struct JourneyAheadTests {
    typealias World = JourneyReferenceTests.World
    typealias Case = JourneyReferenceTests.Case

    /// What the app is told, in order.
    final class News: Sendable {
        let all = Locked<[JourneyNews]>([])
        var last: JourneyNews? { all.withLock { $0.last } }
        /// `sharp`: a photo's number the iPhone has large enough.
        func request(sharp: @escaping @Sendable (Int) -> Bool = { _ in true }, onAsk: (@Sendable () async -> Void)? = nil) -> JourneyRequest {
            JourneyRequest(isSharp: { photo in
                await onAsk?()
                return sharp(JourneyAnalyzer.number(photo.id))
            }, onNews: { new in self.all.withLock { $0.append(new) } })
        }
    }

    // MARK: The result stays

    @Test(arguments: Case.allCases)
    func theSameIsStoredWithAndWithout(_ which: Case) async throws {
        let news = News()
        let with = try await JourneyReferenceTests.stored(which, journey: news.request()), without = try await JourneyReferenceTests.reference(which)
        let differences = with.differences(from: without)
        #expect(differences.isEmpty, "\(which): \(differences.count) rows, \(differences.prefix(3))")
        #expect(news.last?.isOver == true)
        let found = news.all.withLock { $0.contains { $0.journey != nil } }
        // One year alone shows none; neither do a library without subjects (they came later), a year at home or an empty one.
        #expect(found == [.whole, .paused, .later, .young].contains(which), "\(which)")
    }

    @Test func everyPhotoIsLookedAtOnce() async throws {
        let world = try World(JourneyLibrary.assets()), news = News()
        let report = try await world.pipeline.run(journey: news.request())
        let looks = world.analyzer.looks.withLock { $0 }
        // A photo the search could not read is the image step's as always: only such ones are looked at twice.
        let twice = Dictionary(grouping: looks, by: \.self).filter { $0.value.count > 1 }.keys.map(JourneyAnalyzer.number)
        #expect(twice.allSatisfy { world.analyzer.inCloud($0) || world.analyzer.broken($0) }, "\(twice)")
        #expect(Set(looks).count == JourneyLibrary.assets().count)
        let journey = try #require(report.journey)
        #expect(twice.count == journey.failed)
        // The search counts in the report like the photos of the image step.
        let plain = try World(JourneyLibrary.assets())
        let without = try await plain.pipeline.run()
        #expect(report.contentAnalyzed == without.contentAnalyzed)
        #expect(report.utilityCheckFailed == without.utilityCheckFailed)
        #expect(without.journey == nil)
    }

    @Test func theJourneyShowsOnlyWhatMayBeShown() async throws {
        let world = try World(JourneyLibrary.assets()), news = News()
        let report = try await world.pipeline.run(journey: news.request())
        let journey = try #require(news.last?.journey)
        #expect(journey.isWorthwhile)
        #expect(journey.stops.map(\.year) == journey.stops.map(\.year).sorted())
        #expect(journey.stops.count == report.journey?.stops)
        // Only photos that may be shown, as the store knows them now.
        let results = try await world.store.results(ContentAnalysis.self, kind: "content", minimumVersion: 1)
        let photos = Dictionary(uniqueKeysWithValues: JourneyLibrary.assets().map { ($0.id, $0) })
        for photo in journey.stops.flatMap(\.photos) {
            #expect(JourneyScenery.shows(try #require(results[photo.id]), of: try #require(photos[photo.id])))
        }
    }

    /// „Noch einmal ansehen“: from what is stored, without a look at any picture; a photo deleted since is not in it.
    @Test func againFromWhatIsStored() async throws {
        let world = try World(JourneyLibrary.assets()), news = News()
        _ = try await world.pipeline.run(journey: news.request())
        let first = try #require(news.last?.journey)
        let looks = world.analyzer.looks.withLock { $0.count }, before = try await world.store.everything()
        let again = News()
        await world.pipeline.journeyFromStoredResults(again.request())
        #expect(again.last?.isOver == true)
        #expect(again.last?.journey?.stops.map(\.year) == first.stops.map(\.year))
        #expect(world.analyzer.looks.withLock { $0.count } == looks)
        #expect(try await world.store.everything() == before)
        let gone = Set(first.stops[2].photos.map(\.id))
        await world.reader.set(assets: JourneyLibrary.assets().filter { !gone.contains($0.id) })
        _ = try await world.pipeline.run()
        let later = News()
        await world.pipeline.journeyFromStoredResults(later.request())
        let photos = Set(try #require(later.last?.journey).stops.flatMap(\.photos).map(\.id))
        #expect(!photos.isEmpty && photos.isDisjoint(with: gone))
        // An analysis rebuilt from nothing has none until it is done.
        try await world.pipeline.resetAnalysis()
        let none = News()
        await world.pipeline.journeyFromStoredResults(none.request())
        #expect(none.last?.journey == nil && none.last?.isOver == true)
    }

    // MARK: What is said

    @Test func theCountNeverGoesBackAndEndsAtAll() async throws {
        let world = try World(JourneyLibrary.assets()), news = News()
        let said = Locked<[AnalysisPipeline.Progress]>([])
        _ = try await world.pipeline.run(journey: news.request(), onProgress: { new in said.withLock { $0.append(new) } })
        let all = said.withLock { $0 }, count = JourneyLibrary.assets().count
        // Photos that cannot be read stay open, with the journey as without.
        let plain = try World(JourneyLibrary.assets()), saidWithout = Locked<AnalysisPipeline.Progress?>(nil)
        _ = try await plain.pipeline.run(onProgress: { new in if new.stage == .content { saidWithout.withLock { $0 = new } } })
        let images = all.filter { $0.stage == .content }
        #expect(images.map(\.completed) == images.map(\.completed).sorted())
        #expect(images.allSatisfy { $0.total == count && $0.completed <= count })
        #expect(images.last?.completed == saidWithout.withLock { $0?.completed })
        let shares = all.map { AnalysisPipeline.Progress.overall(stage: $0.stage, completed: $0.completed, total: $0.total) }
        #expect(zip(shares, shares.dropFirst()).allSatisfy { $0 <= $1 + 1e-9 })
        // The journey's own count too, and its years stay once it began.
        let journeys = news.all.withLock { $0 }
        #expect(journeys.map(\.looked) == journeys.map(\.looked).sorted())
        #expect(Set(journeys.compactMap { $0.journey?.stops.map(\.year) }).count == 1)
        #expect(journeys.filter(\.isOver).count == 1)
        #expect(journeys.last?.photosPerYear.values.reduce(0, +) == JourneyLibrary.assets().count { $0.creationDate != nil })
    }

    // MARK: What stops the search

    /// Paused at its first, tenth and sixtieth look: the run ends as at any Pause; the next one finds the same as without.
    @Test(arguments: [1, 10, 60])
    func pausedWhileSearching(_ look: Int) async throws {
        let world = try World(JourneyLibrary.assets()), news = News()
        let control = AnalysisRunControl()
        world.analyzer.onLook = { [unowned analyzer = world.analyzer] _ in if analyzer.looks.withLock({ $0.count }) >= look { control.pause() } }
        let first = try await world.pipeline.run(control: control, journey: news.request())
        #expect(first.pausedBecause == .userPaused)
        #expect(news.last?.isOver == true && news.last?.wasStopped == true)
        world.analyzer.onLook = nil
        let again = News()
        _ = try await world.pipeline.run(journey: again.request())
        #expect(again.last?.journey != nil)
        // A Pause among the town lookups leaves towns for a later run, as ever; the photos and what was seen on them are the same.
        try await expectSameAsWithout(world, .whole, tables: ["assets", "analysis_results", "text_plain"])
    }

    /// The app ended before the journey was shown: the next run shows the same one, without a second look at its photos.
    @Test func whatIsKnownIsNotLookedAtAgain() async throws {
        let world = try World(JourneyLibrary.assets()), news = News()
        _ = try await world.pipeline.run(journey: news.request())
        let looks = world.analyzer.looks.withLock { $0.count }
        let again = News()
        let report = try await world.pipeline.run(journey: again.request())
        #expect(again.last?.journey == news.last?.journey && again.last?.wasStopped == false)
        #expect(report.journey?.looked == 0)
        // Only the few photos that could not be read before may be asked for again.
        #expect(world.analyzer.looks.withLock { $0.count } - looks <= 40)
    }

    /// Vision fails for every photo: the search gives up after a few, and the run ends as it does without a journey.
    @Test func whenTheRecognitionFails() async throws {
        let world = try World(JourneyLibrary.assets()), news = News()
        let working = world.analyzer.broken
        world.analyzer.broken = { _ in true }
        world.analyzer.inCloud = { _ in false }
        let report = try await world.pipeline.run(journey: news.request())
        #expect(report.analyzerUnavailable)
        #expect(news.last?.journey == nil && news.last?.isOver == true && news.last?.looked == 0)
        // Not „there is none“: a later run may find one.
        #expect(news.last?.wasStopped == true)
        // Five in a row, and those in work beside them.
        #expect(try #require(report.journey).failed <= 2 * AnalysisPipeline.analyzerFailureLimit)
        #expect(try await world.store.results(ContentAnalysis.self, kind: "content", minimumVersion: 0).isEmpty)
        world.analyzer.broken = working
        world.analyzer.inCloud = { $0 % 97 == 13 }
        _ = try await world.pipeline.run()
        try await expectSameAsWithout(world, .whole)
    }

    /// A hot iPhone: no journey, and the image step waits and says so as always.
    @Test func whenTheIPhoneIsHot() async throws {
        let world = try World(JourneyLibrary.assets()), news = News()
        world.conditions.paces.withLock { $0 = Array(repeating: .wait(.thermal), count: 60) + [.normal] }
        let report = try await world.pipeline.run(journey: news.request())
        #expect(news.last?.isOver == true)
        #expect(report.isComplete)
        try await expectSameAsWithout(world, .whole)
    }

    /// Subjects are off: nothing says what a photo shows, so there is no journey, and nothing is looked at for one.
    @Test func withoutSubjectsThereIsNone() async throws {
        var settings = World.settings
        settings.enabledAreas.subtract([.imageCategories, .documents])
        let world = try World(JourneyLibrary.assets(), settings: settings), news = News()
        let report = try await world.pipeline.run(journey: news.request())
        #expect(news.last?.isOver == true && news.last?.journey == nil)
        #expect(report.journey?.looked == 0)
    }

    /// No photo is sharp on the iPhone (all only in iCloud): no journey, and what was read is kept.
    @Test func photosOnlyInTheCloudAreNotShown() async throws {
        let world = try World(JourneyLibrary.assets()), news = News()
        let report = try await world.pipeline.run(journey: news.request(sharp: { _ in false }))
        let journey = try #require(report.journey)
        #expect(news.last?.journey == nil)
        #expect(journey.stops == 0 && journey.shown > 0 && journey.onlyInCloud == journey.shown)
        try await expectSameAsWithout(world, .whole)
        // Some are: only those.
        let some = try World(JourneyLibrary.assets()), told = News()
        _ = try await some.pipeline.run(journey: told.request(sharp: { $0 % 2 == 0 }))
        let shown = try #require(told.last?.journey).stops.flatMap(\.photos)
        #expect(shown.allSatisfy { JourneyAnalyzer.number($0.id) % 2 == 0 })
    }

    /// Faces are switched on while the search runs: nothing that was read without them counts as done.
    @Test func settingsChangedMeanwhile() async throws {
        let world = try World(JourneyLibrary.assets()), news = News()
        var settings = World.settings
        settings.people.faceGroupingEnabled.toggle()
        settings.people.petGroupingEnabled.toggle()
        let changed = settings, asked = Locked(0)
        let report = try await world.pipeline.run(journey: news.request(onAsk: { [pipeline = world.pipeline] in
            guard asked.withLock({ $0 += 1; return $0 }) == 20 else { return }
            await pipeline.update(settings: changed)
        }))
        #expect(report.completedStages.contains(.content))
        let requests = world.analyzer.requests.withLock { $0 }
        let last = Dictionary(requests.map { ($0.0, $0.1) }, uniquingKeysWith: { _, new in new })
        let wanted = AnalysisPipeline.contentRequest(changed, labels: 1)
        // The photos stored before the change stay as they are, as in the image step; all others were asked for with faces.
        let old = last.filter { $0.value != wanted }, ahead = try #require(report.journey)
        #expect(old.count <= ahead.looked, "\(old.count) of \(ahead.looked)")
    }

    /// `tables`: only their rows.
    private func expectSameAsWithout(_ world: World, _ which: Case, tables: [String]? = nil) async throws {
        func kept(_ rows: [String: String]) -> [String: String] {
            rows.filter { row in tables?.contains { row.key.hasPrefix($0 + " ") } ?? true }
        }
        let differences = kept(try await world.store.everything())
            .differences(from: kept(try await JourneyReferenceTests.reference(which)))
        #expect(differences.isEmpty, "\(differences.count) rows, \(differences.prefix(3))")
    }
}
