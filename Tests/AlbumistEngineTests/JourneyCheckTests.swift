import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
@testable import AlbumistStore
import AlbumistTestSupport

/// What the independent check of A195 found (24.12.2026), each as it was shown there.
///
/// The time limits only end a run that hangs: with the whole suite beside them these tests take minutes on GitHub's machines, 580 s on a
/// Mac (nightly.yml 51746908886, 25.12.2026) and 50 s with eight tests at once.
@Suite("A195: findings of the check")
struct JourneyCheckTests {
    typealias World = JourneyReferenceTests.World
    typealias News = JourneyAheadTests.News

    /// How often Photos was asked (a class: `Locked` cannot be handed on).
    final class Asked: Sendable {
        let times = Locked(0)
    }

    /// Photos never says whether a photo is sharp; ends only when nobody waits any more, like `ThumbnailRequest`.
    static func silent(_ news: News, within limit: Duration, asked: Asked) -> JourneyRequest {
        var request = JourneyRequest(isSharp: { _ in
            asked.times.withLock { $0 += 1 }
            try? await Task.sleep(for: .seconds(3600))
            return false
        }, onNews: { new in news.all.withLock { $0.append(new) } })
        request.answersWithin = limit
        return request
    }

    // MARK: S1, Photos does not answer

    /// The whole run stood still, and only quitting Albumist helped.
    @Test(.timeLimit(.minutes(30))) func aPauseEndsTheQuestionToPhotos() async throws {
        let world = try World(JourneyLibrary.assets()), news = News(), asked = Asked(), control = AnalysisRunControl()
        let request = Self.silent(news, within: .seconds(3600), asked: asked)
        let run = Task { try await world.pipeline.run(control: control, journey: request) }
        while asked.times.withLock({ $0 }) == 0 { try await Task.sleep(for: .milliseconds(5)) }
        control.pause()
        let report = try await run.value
        #expect(report.pausedBecause == .userPaused)
        #expect(news.last?.isOver == true && news.last?.wasStopped == true && news.last?.journey == nil)
        // What was read stays read, and the next run ends as if there had been no journey. (The Pause may come in the places step, whose
        // report does not know of the search.)
        #expect(try await !world.store.results(ContentAnalysis.self, kind: "content", minimumVersion: 0).isEmpty)
        _ = try await world.pipeline.run()
        let kept = ["assets ", "analysis_results ", "text_plain "]
        func rows(_ all: [String: String]) -> [String: String] { all.filter { row in kept.contains { row.key.hasPrefix($0) } } }
        let differences = rows(try await world.store.everything()).differences(from: rows(try await JourneyReferenceTests.reference(.whole)))
        #expect(differences.isEmpty, "\(differences.count) rows, \(differences.prefix(3))")
    }

    /// Nobody taps Pause: the search ends by itself, and the analysis goes on to its end.
    @Test(.timeLimit(.minutes(30))) func withoutAnAnswerTheAnalysisGoesOn() async throws {
        let world = try World(JourneyLibrary.assets()), news = News(), asked = Asked()
        let report = try await world.pipeline.run(journey: Self.silent(news, within: .milliseconds(30), asked: asked))
        #expect(report.isComplete)
        #expect(news.last?.isOver == true && news.last?.wasStopped == true && news.last?.journey == nil)
        #expect(asked.times.withLock { $0 } <= 8, "goes on asking")
        let differences = try await world.store.everything().differences(from: try await JourneyReferenceTests.reference(.whole))
        #expect(differences.isEmpty, "\(differences.count) rows, \(differences.prefix(3))")
    }

    /// From the settings there is no run to pause: the show closes when it is told that nothing more comes.
    @Test(.timeLimit(.minutes(30))) func againWithoutAnAnswerOfPhotos() async throws {
        let world = try World(JourneyLibrary.assets()), news = News(), asked = Asked()
        _ = try await world.pipeline.run()
        await world.pipeline.journeyFromStoredResults(Self.silent(news, within: .milliseconds(30), asked: asked))
        #expect(news.last?.isOver == true && news.last?.journey == nil)
    }

    // MARK: M1, photos the recognition fails on

    /// 266 photos: a few at home and five holidays.
    static let small: [AssetSnapshot] = {
        var library = LibraryBuilder()
        library.daily(from: "2015-01-03", to: "2015-04-20", at: Fixture.Places.munichHome, perDay: 1, everyNthDay: 2, hour: 18)
        for trip in JourneyLibrary.holidays where ["2015", "2016", "2017", "2019", "2020"].contains(String(trip.from.prefix(4))) {
            library.daily(from: trip.from, to: trip.to, at: trip.place, perDay: 4, hour: 9)
        }
        return upright(library.assets)
    }()

    static func upright(_ assets: [AssetSnapshot]) -> [AssetSnapshot] {
        assets.map { asset in
            var asset = asset
            (asset.pixelWidth, asset.pixelHeight) = (3024, 4032)
            return asset
        }
    }

    /// `count` photos of the holiday that begins at `from`, none beside another.
    static func some(_ count: Int, of assets: [AssetSnapshot], from: String, days: Double) -> Set<Int> {
        let begin = Fixture.date(from)
        let trip = assets.filter { $0.location != nil && $0.creationDate.map { $0 >= begin && $0 < begin + days * 86_400 } ?? false }
            .sorted { $0.creationDate! > $1.creationDate! }
        return Set(stride(from: 2, to: trip.count, by: 5).prefix(count).map { JourneyAnalyzer.number(trip[$0].id) })
    }

    /// The good photos beside them are read first, so they are left in a row: that is not Vision failing.
    @Test(arguments: ["2015-05-02", "2016-04-11", "2017-02-03", "2020-10-03", "all"])
    func unreadablePhotosLeftInARow(_ which: String) async throws {
        // Every tenth photo of the whole library, or five of one holiday.
        let bad = which == "all" ? Set(Self.small.map { JourneyAnalyzer.number($0.id) }.filter { $0 % 10 == 3 })
            : Self.some(5, of: Self.small, from: which, days: 20)
        #expect(bad.count >= 4)
        var stored: [Bool: [String: String]] = [:]
        for journey in [false, true] {
            let world = try World(Self.small), news = News()
            (world.analyzer.inCloud, world.analyzer.broken) = ({ _ in false }, { bad.contains($0) })
            for run in 1...2 {
                let report = try await world.pipeline.run(journey: journey ? news.request() : nil)
                #expect(report.isComplete && !report.analyzerUnavailable, "\(which), journey \(journey), run \(run)")
                world.clock.now.withLock { $0 += 7200 }
            }
            let tries = try await world.store.results(ContentAnalysis.self, kind: "content", minimumVersion: 0).values.compactMap(\.failedAttempts)
            #expect(tries == Array(repeating: 2, count: bad.count), "journey \(journey): \(tries)")
            stored[journey] = try await world.store.everything()
        }
        let differences = try #require(stored[true]).differences(from: try #require(stored[false]))
        #expect(differences.isEmpty, "\(differences.count) rows, \(differences.prefix(3))")
    }

    /// Z538, before A195 too: five such photos in a library that is read otherwise. Every later run ended as if Vision did not work, so new
    /// photos brought no suggestions any more.
    @Test func fiveUnreadablePhotosDoNotStopLaterRuns() async throws {
        let assets = JourneyLibrary.assets(), world = try World(assets), bad = Self.some(5, of: assets, from: "2021-07-10", days: 10)
        (world.analyzer.inCloud, world.analyzer.broken) = ({ _ in false }, { bad.contains($0) })
        #expect(try await world.pipeline.run().isComplete)
        let first = try #require(try await world.pipeline.latestProposals()?.generatedAt)
        for _ in 1..<ContentAnalysis.maxFailedAttempts {
            world.clock.now.withLock { $0 += 7200 }
            let next = try await world.pipeline.run()
            #expect(next.isComplete && !next.analyzerUnavailable)
        }
        #expect(try #require(try await world.pipeline.latestProposals()?.generatedAt) > first)
        // Tried a few times, then given up like any unreadable photo: nothing is left open.
        #expect(try await world.store.countNeedingAnalysis(version: AnalysisPipeline.contentVersion, labelsVersion: AnalysisPipeline.labelsVersion) == 0)
    }

    /// The very first run begins with five or more such photos: no photo was read yet that could say whether Vision works. Every run ended there.
    @Test(arguments: [5, 12]) func theFirstPhotosOfAllAreUnreadable(_ count: Int) async throws {
        let newest = Set(Self.small.sorted { $0.creationDate! > $1.creationDate! }.prefix(count).map { JourneyAnalyzer.number($0.id) })
        let world = try World(Self.small)
        (world.analyzer.inCloud, world.analyzer.broken) = ({ _ in false }, { newest.contains($0) })
        for run in 1...2 {
            let report = try await world.pipeline.run()
            #expect(report.isComplete && !report.analyzerUnavailable, "run \(run)")
            world.clock.now.withLock { $0 += 7200 }
        }
        let tries = try await world.store.results(ContentAnalysis.self, kind: "content", minimumVersion: 0).values.compactMap(\.failedAttempts)
        #expect(tries == Array(repeating: 2, count: count), "\(tries)")
    }

    /// Vision fails from the first photo on: a few more are asked, not the whole library, and nothing is counted against any of them.
    @Test func visionFailsFromTheStart() async throws {
        let world = try World(Self.small)
        (world.analyzer.inCloud, world.analyzer.broken) = ({ _ in false }, { _ in true })
        let report = try await world.pipeline.run()
        #expect(report.analyzerUnavailable && !report.isComplete)
        #expect(world.analyzer.looks.withLock { $0.count } < 30)
        #expect(try await world.store.results(ContentAnalysis.self, kind: "content", minimumVersion: 0).isEmpty)
        world.analyzer.broken = { _ in false }
        #expect(try await world.pipeline.run().isComplete)
    }

    /// The photos asked once more may be only in iCloud by now, which says nothing of Vision: others are asked (second check, N2).
    @Test func thePhotosAskedAgainAreOnlyInTheCloud() async throws {
        let byDate = Self.small.sorted { $0.creationDate! < $1.creationDate! }.map { JourneyAnalyzer.number($0.id) }
        let bad = Set(byDate[40..<46]), gone = Locked<Set<Int>>([])
        let world = try World(Self.small)
        (world.analyzer.inCloud, world.analyzer.broken) = ({ n in gone.withLock { $0.contains(n) } }, { bad.contains($0) })
        #expect(try await world.pipeline.run().isComplete)
        // Three at either end of the library are gone from the iPhone since.
        gone.withLock { $0 = Set(byDate.prefix(3) + byDate.suffix(3)) }
        world.clock.now.withLock { $0 += 7200 }
        let next = try await world.pipeline.run()
        #expect(next.isComplete && !next.analyzerUnavailable)
    }

    /// Vision fails for good after the first photos: the run ends as before, and nothing is counted against the photos.
    @Test func whenVisionStopsWorkingInTheMiddle() async throws {
        let world = try World(Self.small)
        world.analyzer.inCloud = { _ in false }
        world.analyzer.broken = { [unowned analyzer = world.analyzer] _ in analyzer.looks.withLock { $0.count } > 100 }
        let report = try await world.pipeline.run()
        #expect(report.analyzerUnavailable && !report.isComplete)
        let results = try await world.store.results(ContentAnalysis.self, kind: "content", minimumVersion: 0)
        #expect(results.values.allSatisfy { $0.failedAttempts == nil })
        world.analyzer.broken = { _ in false }
        #expect(try await world.pipeline.run().isComplete)
    }

    /// A Pause while it is asked whether Vision still works is a Pause, not a failure of Vision.
    @Test(.timeLimit(.minutes(10))) func aPauseWhileVisionIsAskedAgain() async throws {
        let world = try World(Self.small), control = AnalysisRunControl(), seen = Locked<Set<AssetID>>([])
        let bad = Set(Self.small.sorted { $0.creationDate! < $1.creationDate! }.prefix(5).map { JourneyAnalyzer.number($0.id) })
        (world.analyzer.inCloud, world.analyzer.broken) = ({ _ in false }, { bad.contains($0) })
        // A second look at a photo is the question.
        world.analyzer.onLook = { id in if !seen.withLock({ $0.insert(id).inserted }) { control.pause() } }
        let report = try await world.pipeline.run(control: control)
        #expect(!report.analyzerUnavailable && control.isPaused && report.pausedBecause == .userPaused)
        world.analyzer.onLook = nil
        #expect(try await world.pipeline.run().isComplete)
    }

    // MARK: M2 and M3, sure trips

    /// Hardly any photos at home: Albumist knows no home, and days in one's own town look like trips.
    @Test func withoutAHomeThereIsNoJourney() async throws {
        var library = LibraryBuilder()
        for year in [2018, 2019] { library.daily(from: "\(year)-05-04", to: "\(year)-05-05", at: Fixture.Places.munichHome, perDay: 20, hour: 9) }
        for (year, trip) in zip([2021, 2022, 2023], JourneyLibrary.holidays) {
            library.daily(from: "\(year)-08-01", to: "\(year)-08-07", at: trip.place, perDay: 9, hour: 9)
        }
        let world = try World(Self.upright(library.assets)), news = News()
        let report = try await world.pipeline.run(journey: news.request())
        #expect(try await world.pipeline.detectedHome() == nil)
        #expect(report.isComplete && report.journey?.years == 0)
        #expect(news.last?.isOver == true && news.last?.journey == nil && news.last?.wasStopped == false)
        // „Kein Zuhause“: the user knows better.
        let nomad = try World(Self.upright(library.assets)), shown = News()
        try await nomad.pipeline.setHomeSettings(HomeSettings(mode: .none))
        let every = try await nomad.pipeline.run(journey: shown.request())
        #expect(every.journey?.years == 5 && shown.last?.journey != nil)
    }

    /// Lived in Madrid until 2019 and in Munich since: weekends near Madrid then were no trips to another country.
    @Test func daysNearAFormerHomeAreNoJourney() async throws {
        var library = LibraryBuilder()
        let madrid = GeoCoordinate(latitude: 40.4168, longitude: -3.7038), toledo = GeoCoordinate(latitude: 39.8628, longitude: -4.0273)
        let weekends = [("2014-05-09", "2014-05-11"), ("2015-05-08", "2015-05-10"), ("2016-05-06", "2016-05-08"), ("2017-05-05", "2017-05-07")]
        library.daily(from: "2013-01-03", to: "2019-06-20", at: madrid, perDay: 1, everyNthDay: 3, hour: 18, skipping: weekends)
        library.daily(from: "2019-07-01", to: "2026-02-20", at: Fixture.Places.munichHome, perDay: 1, everyNthDay: 3, hour: 18)
        for weekend in weekends { library.daily(from: weekend.0, to: weekend.1, at: toledo, perDay: 14, hour: 9) }
        let world = try World(Self.upright(library.assets)), news = News()
        let report = try await world.pipeline.run(journey: news.request())
        #expect(try await world.pipeline.detectedHome()?.since != nil)
        #expect(report.journey?.years == 0 && news.last?.journey == nil)
    }
}
