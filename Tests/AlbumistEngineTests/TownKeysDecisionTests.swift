import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistEngine
import AlbumistStore
import AlbumistTestSupport

/// Z375, what its check found (S1–S4): a town's suggestion the user rejected is not suggested again under another of the town's keys.
@Suite("A town keeps the key the user decided on (Z375)")
struct TownKeysDecisionTests {
    typealias Runs = TownKeysRunTests
    typealias Run = AlbumNameLanguageTests.Run

    static let boonLay = GeoCoordinate(latitude: 1.3200, longitude: 103.7000), northWest = GeoCoordinate(latitude: 1.4043, longitude: 103.7930)
    static let singapore = [Runs.marina, Runs.changi, boonLay, northWest].map { ($0, Runs.singapore) }
    static let basel = [(Runs.basel, Runs.baselTown), (Runs.altstadt, Runs.baselTown)]

    /// Rejects the album of the town with this key.
    @discardableResult
    static func reject(_ path: String, _ run: Run) async throws -> AlbumistID {
        let id = PlaceAlbums.id(ofPlace: PlaceKey(level: .locality, path: path))
        try await run.store.addOverride(UserOverride(scope: .source(id), decision: .rejectProposal))
        return id
    }

    /// One town of this country, its album dismissed, no other suggested.
    static func expectRejected(_ path: String, _ run: Run, _ code: String, _ name: String, _ comment: Comment,
                               sourceLocation: SourceLocation = #_sourceLocation) async throws {
        #expect(try await Runs.towns(run, code) == [path], comment, sourceLocation: sourceLocation)
        let snapshot = try #require(try await run.pipeline.latestProposals())
        let shown = snapshot.proposals.filter { $0.kind == .placeCollection(.locality) && $0.title.hasPrefix(name) }
        #expect(shown.isEmpty, comment, sourceLocation: sourceLocation)
        let id = PlaceAlbums.id(ofPlace: PlaceKey(level: .locality, path: path))
        #expect(snapshot.dismissed.contains { $0.id == id }, comment, sourceLocation: sourceLocation)
    }

    static func library(_ assets: [AssetSnapshot], store: AlbumistStore? = nil) throws -> Run {
        try AlbumNameLanguageTests.run(assets, geocoder: FakeGeocoder(answers: FakeGeocoder.defaultAnswers + singapore),
                                       levels: [.country, .administrativeArea, .locality], store: store)
    }

    /// The same with an analyzer that lets the user do something while the run looks at the images.
    static func library(_ assets: [AssetSnapshot], lookedAtBy analyzer: HookedAnalyzer) throws -> Run {
        let run = try library(assets)
        let pipeline = AnalysisPipeline(
            store: run.store, reader: run.reader, analyzer: analyzer, geocoder: FakeGeocoder(answers: FakeGeocoder.defaultAnswers + singapore),
            map: PipelineTests.map, conditions: FakeConditions(), settings: run.settings, calendar: Fixture.calendar, time: ManualTime().source,
            now: { Fixture.date("2026-11-18 06:00") }
        )
        return Run(store: run.store, reader: run.reader, pipeline: pipeline, settings: run.settings)
    }

    static func key(at place: GeoCoordinate) throws -> String {
        "sg/\(PlaceKey.normalize(try #require(PipelineTests.map.lookup(place).region).nameDE))/singapur"
    }

    /// 2025: 16 photos a day for two weeks in the centre. 2026: two weeks in other parts of the town.
    static func years() -> [AssetSnapshot] {
        var lib = LibraryBuilder()
        let weeks = [("2025-03-10", "2025-03-16"), ("2025-09-10", "2025-09-16"), ("2026-02-10", "2026-02-16"), ("2026-04-10", "2026-04-16")]
        let days = [(day: "2025-06-04", place: Runs.marina), (day: "2026-05-20", place: boonLay), (day: "2026-06-20", place: northWest)]
        _ = lib.daily(from: "2025-01-01", to: "2026-06-30", at: Fixture.Places.munichHome, perDay: 1, skipping: weeks + days.map { ($0.day, $0.day) })
        Runs.passing(days, &lib)
        for (week, place, perDay) in [(weeks[0], Runs.marina, 16), (weeks[1], Runs.marina, 16), (weeks[2], boonLay, 6), (weeks[3], northWest, 4)] {
            _ = lib.daily(from: week.0, to: week.1, at: place, perDay: perDay, hour: 10)
        }
        return lib.assets
    }

    /// S1: rejected in the whole library, then „nur 2026“ with the town's smaller parts, then all years again.
    @Test func overOneYearAndBack() async throws {
        let assets = Self.years(), before2026 = Fixture.date("2026-01-01")
        let run = try Self.library(assets.filter { ($0.creationDate ?? .distantPast) < before2026 })
        #expect(try await run.pipeline.run().isComplete)
        let central = try Self.key(at: Runs.marina)
        try await Self.reject(central, run)
        await run.reader.set(assets: assets)
        #expect(try await run.pipeline.run(scope: .year(2026)).isComplete)
        try await Self.expectRejected(central, run, "SG", "Singapur", "only 2026")
        #expect(try await run.pipeline.run(scope: .all).isComplete)
        try await Self.expectRejected(central, run, "SG", "Singapur", "all years")
        try await run.pipeline.resetAnalysis()
        #expect(try await run.pipeline.run(scope: .year(2026)).isComplete)
        #expect(try await run.pipeline.run(scope: .all).isComplete)
        try await Self.expectRejected(central, run, "SG", "Singapur", "after a rebuild that began with 2026")
    }

    /// S1 with „Ausgewählte Fotos“: at first only the smaller parts are in view; they grow together without the centre.
    @Test func aSelectionThenAllPhotos() async throws {
        let assets = Self.years(), run = try Self.library(assets), start = Fixture.date("2026-01-01")
        #expect(try await run.pipeline.run().isComplete)
        let central = try Self.key(at: Runs.marina)
        try await Self.reject(central, run)
        try await run.pipeline.resetAnalysis()
        await run.reader.set(access: .limited)
        await run.reader.set(selection: Set(assets.filter { ($0.creationDate ?? .distantPast) >= start }.map(\.id)))
        #expect(try await run.pipeline.run().isComplete)
        await run.reader.set(access: .full)
        await run.reader.set(selection: nil)
        #expect(try await run.pipeline.run().isComplete)
        try await Self.expectRejected(central, run, "SG", "Singapur", "all photos")
        #expect(try await run.pipeline.run().isComplete)
        try await Self.expectRejected(central, run, "SG", "Singapur", "a second run")
    }

    /// S2: a safety copy of this version on a new iPhone, and photos of another part of the town, taken since, come first.
    @Test func aRestoreWithANewPartOfTheTown() async throws {
        let run = try Runs.run([(Runs.marina, 6), (Runs.changi, 4)], answers: Self.singapore)
        #expect(try await run.pipeline.run().isComplete)
        let key = try #require(try await Runs.towns(run, "SG").first)
        try await Self.reject(key, run)
        let backup = try await run.store.safetyBackup()
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2026-08-01", to: "2026-08-07", at: Self.boonLay, perDay: 20, hour: 10)
        let new = lib.assets.map { AssetSnapshot(id: AssetID("new-" + $0.id.rawValue), kind: .image, creationDate: $0.creationDate, location: $0.location,
                                                 pixelWidth: 4032, pixelHeight: 3024) }
        let fresh = try AlbumistStore(url: nil)
        #expect(try await fresh.restore(backup, includingLibraryState: true))
        let restored = try Self.library(new + (await run.reader.assets), store: fresh)
        #expect(try await restored.pipeline.run().isComplete)
        try await Self.expectRejected(key, restored, "SG", "Singapur", "restored")
        #expect(try await restored.pipeline.run().isComplete)
        try await Self.expectRejected(key, restored, "SG", "Singapur", "a second run")
    }

    /// The library as 933e9eb8 stored it: each part of a town under its own key.
    static func asBefore(_ run: Run) async throws {
        try await run.store.setPlaces(try await run.store.places().mapValues { place in
            var place = place
            place.components.localityKey = nil
            return place
        })
    }

    /// S3 and the update itself: „Basel“ under two keys, or under Apple's „BS“ alone. A rejected album stays rejected through the update,
    /// „Analyse neu aufbauen“ and a restore of a copy the version before made.
    @Test(arguments: [true, false]) func theUpdate(inTwoParts: Bool) async throws {
        let places = [(Runs.basel, 6), (inTwoParts ? Runs.altstadt : Runs.basel, 4)]
        let run = try Runs.run(places, answers: Self.basel)
        #expect(try await run.pipeline.run().isComplete)
        try await Self.asBefore(run)
        #expect(try await Runs.towns(run, "CH") == (inTwoParts ? ["ch/bs/basel", "ch/kanton-basel-stadt/basel"] : ["ch/bs/basel"]))
        try await Self.reject("ch/bs/basel", run)
        let backup = try await run.store.safetyBackup()

        #expect(try await run.pipeline.run().isComplete)
        try await Self.expectRejected("ch/bs/basel", run, "CH", "Basel", "updated")
        try await run.pipeline.resetAnalysis()
        #expect(try await run.pipeline.run().isComplete)
        try await Self.expectRejected("ch/bs/basel", run, "CH", "Basel", "rebuilt")

        let fresh = try AlbumistStore(url: nil)
        #expect(try await fresh.restore(backup, includingLibraryState: true))
        let restored = try AlbumNameLanguageTests.run(await run.reader.assets, geocoder: FakeGeocoder(answers: FakeGeocoder.defaultAnswers + Self.basel),
                                                      levels: [.country, .administrativeArea, .locality], store: fresh)
        #expect(try await restored.pipeline.run().isComplete)
        try await Self.expectRejected("ch/bs/basel", restored, "CH", "Basel", "a copy of the version before")
    }

    /// Round 2 of the check (N1): two entries decided on, the larger one's photos spread over several fields of the place search, the
    /// smaller one's in the field asked for first. The larger one's decision counts at the update, made anew and restored.
    @Test func ofTwoDecisionsTheLargerPartsCounts() async throws {
        var lib = LibraryBuilder()
        let weeks = [("2025-03-10", "2025-03-16"), ("2025-09-10", "2025-09-16"), ("2026-02-10", "2026-02-16"), ("2026-04-10", "2026-04-16")]
        let around = [(0.0, 0.0), (0.012, 0.012), (-0.012, 0.012), (0.012, -0.012)].map {
            GeoCoordinate(latitude: Runs.marina.latitude + $0.0, longitude: Runs.marina.longitude + $0.1)
        }
        let days = [(day: "2025-06-04", place: Runs.changi), (day: "2026-05-20", place: around[0])]
        _ = lib.daily(from: "2025-01-01", to: "2026-06-30", at: Fixture.Places.munichHome, perDay: 1, skipping: weeks + days.map { ($0.day, $0.day) })
        Runs.passing(days, &lib)
        for (week, place, perDay) in [(weeks[0], Runs.changi, 12), (weeks[1], around[0], 5), (weeks[1], around[1], 5), (weeks[2], around[2], 5),
                                      (weeks[3], around[3], 5)] {
            _ = lib.daily(from: week.0, to: week.1, at: place, perDay: perDay, hour: 10)
        }
        let geocoder = FakeGeocoder(answers: FakeGeocoder.defaultAnswers + (around + [Runs.changi]).map { ($0, Runs.singapore) })
        func make(_ store: AlbumistStore? = nil) throws -> Run {
            try AlbumNameLanguageTests.run(lib.assets, geocoder: geocoder, levels: [.country, .administrativeArea, .locality], store: store)
        }
        let run = try make(), larger = try Self.key(at: Runs.marina), smaller = try Self.key(at: Runs.changi)
        #expect(try await run.pipeline.run().isComplete)
        try await Self.asBefore(run)
        try await Self.reject(larger, run)
        try await run.store.setValue([PlaceAlbums.id(ofPlace: PlaceKey(level: .locality, path: smaller)): "Flughafen"],
                                     forKey: AnalysisPipeline.Key.titles)
        #expect(try await run.pipeline.run().isComplete)
        try await Self.expectRejected(larger, run, "SG", "Singapur", "updated")
        let backup = try await run.store.safetyBackup()
        try await run.pipeline.resetAnalysis()
        #expect(try await run.pipeline.run().isComplete)
        try await Self.expectRejected(larger, run, "SG", "Singapur", "rebuilt")
        let fresh = try AlbumistStore(url: nil)
        #expect(try await fresh.restore(backup, includingLibraryState: true))
        let restored = try make(fresh)
        #expect(try await restored.pipeline.run().isComplete)
        try await Self.expectRejected(larger, restored, "SG", "Singapur", "restored")
    }

    /// S4: only „Ausgewählte Fotos“ without the town at the first run after the update, all photos again later.
    @Test func outOfViewAtTheUpdate() async throws {
        let run = try Runs.run([(Runs.basel, 6), (Runs.basel, 6)], answers: Self.basel)
        #expect(try await run.pipeline.run().isComplete)
        try await Self.asBefore(run)
        try await Self.reject("ch/bs/basel", run)
        let munich = await run.reader.assets.filter { $0.location.map { GeoMath.distance($0, Fixture.Places.munichHome) < 50_000 } ?? false }
        await run.reader.set(access: .limited)
        await run.reader.set(selection: Set(munich.map(\.id)))
        #expect(try await run.pipeline.run().isComplete)
        await run.reader.set(access: .full)
        await run.reader.set(selection: nil)
        #expect(try await run.pipeline.run().isComplete)
        try await Self.expectRejected("ch/bs/basel", run, "CH", "Basel", "all photos again")
    }

    /// V1 of its last check: a run finds more photos at the airport, so the town's key turns; meanwhile the user decides on the town the
    /// screen still shows. It counts in this run, and the town does not stand there twice (early suggestions keep what is decided).
    @Test(arguments: [false, true], [false, true]) func decidedWhileARunLooksAtTheImages(rejects: Bool, early: Bool) async throws {
        var lib = LibraryBuilder()
        let weeks = [("2025-03-10", "2025-03-16"), ("2025-09-10", "2025-09-16"), ("2026-02-10", "2026-02-16"), ("2026-04-10", "2026-04-16")]
        let days = [(day: "2026-05-20", place: Runs.marina)]
        _ = lib.daily(from: "2025-01-01", to: "2026-06-30", at: Fixture.Places.munichHome, perDay: 1, skipping: weeks + days.map { ($0.day, $0.day) })
        Runs.passing(days, &lib)
        for (week, place, perDay) in [(weeks[0], Runs.marina, 6), (weeks[1], Runs.marina, 6), (weeks[2], Runs.changi, 8)] {
            _ = lib.daily(from: week.0, to: week.1, at: place, perDay: perDay, hour: 10)
        }
        let analyzer = HookedAnalyzer(), run = try Self.library(lib.assets, lookedAtBy: analyzer), central = try Self.key(at: Runs.marina)
        #expect(try await run.pipeline.run().isComplete)
        #expect(try await Runs.towns(run, "SG") == [central])
        if early, var snapshot = try await run.pipeline.latestProposals() {
            snapshot.isEarly = true
            try await run.store.setValue(snapshot, forKey: AnalysisPipeline.Key.proposals)
        }
        _ = lib.daily(from: weeks[3].0, to: weeks[3].1, at: Runs.changi, perDay: 9, hour: 10)
        await run.reader.set(assets: lib.assets)
        let id = PlaceAlbums.id(ofPlace: PlaceKey(level: .locality, path: central))
        analyzer.state.withLock {
            $0 = .init(armed: true) {
                do {
                    if rejects { try await Self.reject(central, run) } else {
                        try await run.store.setValue([id: ProposalDecision.createNew(title: nil, folderPath: nil)], forKey: AnalysisPipeline.Key.decisions)
                    }
                } catch { Issue.record(error) }
            }
        }
        #expect(try await run.pipeline.run().isComplete)
        #expect(!analyzer.state.withLock { $0.armed })
        #expect(try await Runs.towns(run, "SG") == [central])
        let shown = try #require(try await run.pipeline.latestProposals()).proposals
            .filter { $0.kind == .placeCollection(.locality) && $0.title.hasPrefix("Singapur") }
        #expect(shown.map(\.id) == (rejects ? [] : [id]))
    }

    /// Everything of the user's that hangs on a suggestion counts, not only a rejection.
    @Test func whatCountsAsDecided() async throws {
        let run = try Runs.run([(Runs.marina, 1)], answers: Self.singapore)
        let ids = (0..<7).map { AlbumistID("s\($0)") }, photo = AssetID("p"), album = CollectionID("a")
        try await run.store.setValue([ids[0]: "Mein Name", AlbumistID("empty"): " "], forKey: AnalysisPipeline.Key.titles)
        try await run.store.setValue([ids[1]: ProposalDecision.reject, AlbumistID("open"): .undecided], forKey: AnalysisPipeline.Key.decisions)
        try await run.store.addOverride(UserOverride(scope: .source(ids[2]), decision: .rejectProposal))
        try await run.store.addOverride(UserOverride(scope: .assetInSource(photo, ids[3]), decision: .neverAdd))
        try await run.store.addOverride(UserOverride(scope: .albumForSource(album, ids[4]), decision: .notMatchingAlbum))
        try await run.store.addOverride(UserOverride(scope: .asset(photo), decision: .ignoreAsset))
        var state = ManagedAlbumState(albumID: album, sourceID: ids[5], lastKnownTitle: "A", lastKnownParentID: nil, lastKnownMembers: [],
                                      addedByAlbumist: [], createdByAlbumist: true)
        state.otherSourceIDs = [ids[6]]
        try await run.store.saveManagedAlbums([state])
        #expect(try await run.pipeline.decidedSuggestions() == Set(ids[0...6]))
    }
}
