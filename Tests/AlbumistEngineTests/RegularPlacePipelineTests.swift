import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// The places Albumist finds by itself (`RegularPlace`, A274) through the analysis: someone lives in Munich, is in Hamburg every third weekend,
/// Friday to Monday, for a year and a half, and was in Rome once. Only in the owner's builds so far (E30-235).
@Suite("Places the user is regularly at, in the analysis")
struct RegularPlacePipelineTests {
    typealias Setup = HomePipelineTests.Setup
    private let base = HomePipelineTests()
    private static let weekends = (0..<25).map { RecurringHolidayReferenceTests.day("2025-06-06", plus: 21 * $0) }

    private static func life(_ lib: inout LibraryBuilder) {
        let visits = weekends.map { ($0, RecurringHolidayReferenceTests.day($0, plus: 3)) }
        lib.daily(from: "2025-01-01", to: "2026-11-10", at: Fixture.Places.munichHome, perDay: 2, hour: 18,
                  skipping: visits + [("2026-05-16", "2026-05-23")])
        for visit in visits { lib.daily(from: visit.0, to: visit.1, at: HomePipelineTests.hamburg, perDay: 8, hour: 9) }
        lib.daily(from: "2026-05-16", to: "2026-05-23", at: Fixture.Places.rome, perDay: 6, hour: 10)
    }
    private func start(_ store: AlbumistStore? = nil, finds: Bool = true, inventory: CollectionInventory = .init()) throws -> Setup {
        try base.setup(Self.life, inventory: inventory, store: store, findsRegularPlaces: finds)
    }
    private func trips(_ s: Setup) async throws -> [AlbumProposal] {
        try #require(try await s.pipeline.latestProposals()).proposals.filter { $0.kind == .trip }.sorted { $0.dateRange!.start < $1.dateRange!.start }
    }
    private func places(_ s: Setup) async throws -> [AlbumProposal] {
        try #require(try await s.pipeline.latestProposals()).proposals.filter { $0.kind == .frequentPlace }
    }
    private func regular(_ s: Setup) async throws -> [RegularPlace] { try await s.pipeline.recurringPlaceReport()?.regular ?? [] }

    /// The first analysis: one trip, an album of the visits, no question about them, and nothing to tell, for nobody saw it otherwise. The
    /// second is as the first.
    @Test func theFirstAnalysisFindsIt() async throws {
        let s = try start()
        for _ in 1...2 {
            _ = try await s.pipeline.run()
            #expect(try await trips(s).count == 1)
            let place = try #require(try await regular(s).first), album = try #require(try await places(s).first)
            #expect(GeoMath.distance(place.center, HomePipelineTests.hamburg) < 1_000)
            #expect(place.times.count == 1 && place.trips.isEmpty)
            #expect(album.id == RecurringPlaces.proposalID(for: place.id))
            #expect(album.assetIDs.count == Self.weekends.count * 4 * 8)
            #expect(try await s.pipeline.recurringPlaceReport()?.candidates.isEmpty == true)
            #expect(try await s.pipeline.homeChangeNotice() == nil)
        }
        // Nothing of it is a decision of the user.
        #expect(try await s.pipeline.recurringPlaceAnswers() == RecurringPlaceAnswers())
        #expect(try await !s.store.safetyBackup().values.contains { $0.key == "user.recurringPlaces" })
    }

    /// Short visits get no albums of their own today either: they are a habit, in one album of the town (E30-50). With the place found that stays so
    /// for those before its time, which alone would be trips now.
    @Test func shortVisitsStayInOneAlbum() async throws {
        let visits = [RecurringHolidayReferenceTests.day("2025-06-06", plus: -190), RecurringHolidayReferenceTests.day("2025-06-06", plus: -130),
                      RecurringHolidayReferenceTests.day("2025-06-06", plus: -70)] + Self.weekends
        func life(_ lib: inout LibraryBuilder) {
            let stays = visits.map { ($0, RecurringHolidayReferenceTests.day($0, plus: 2)) }
            lib.daily(from: "2024-10-01", to: "2026-11-10", at: Fixture.Places.munichHome, perDay: 2, hour: 18, skipping: stays)
            for stay in stays { lib.daily(from: stay.0, to: stay.1, at: HomePipelineTests.hamburg, perDay: 8, hour: 9) }
        }
        for finds in [false, true] {
            let s = try base.setup(life, findsRegularPlaces: finds)
            _ = try await s.pipeline.run()
            let all = try #require(try await s.pipeline.latestProposals()), there = all.proposals.filter { $0.title == "Hamburg" }
            #expect(try await trips(s).isEmpty)
            #expect(there.map(\.assetIDs.count) == [visits.count * 3 * 8])
            #expect(there.map { $0.kind == .frequentPlace } == [finds])
            // Those outside its times are trips of the detection, and the album stands for them.
            let times = try await regular(s).flatMap(\.times), outside = visits.filter { day in !times.contains { $0.contains(Fixture.date(day)) } }
            let beside = all.standIns.filter { $0.reason == .routineVisit }
            #expect(beside.count == outside.count && (finds ? 2...3 : 28...28).contains(outside.count))
            #expect(beside.allSatisfy { $0.suggestion == there.first?.id && $0.assetIDs.count == 3 * 8 })
        }
    }

    /// In every other build nothing changes, also not on a store in which the places were found.
    @Test func withoutTheSwitchNothingChanges() async throws {
        let s = try start(finds: false)
        _ = try await s.pipeline.run()
        let before = try await trips(s)
        #expect(before.count == Self.weekends.count + 1)
        #expect(try await s.pipeline.recurringPlaceReport()?.regular == nil)
        #expect(try await s.pipeline.recurringPlaceReport()?.candidates.count == 1)

        let owner = try start(s.store)
        _ = try await owner.pipeline.run()
        #expect(try await trips(owner).count == 1)
        let back = try start(s.store, finds: false)
        _ = try await back.pipeline.run()
        #expect(try await trips(back).map(\.assetIDs) == before.map(\.assetIDs))
        #expect(try await back.pipeline.recurringPlaceReport()?.regular == nil)
    }

    /// The update: the trips are there, one with an album, one chosen, one named. The album, its record, and those three trips stay as they are, the
    /// others go, and the start page says so and names the place, once.
    @Test func anUpdateLeavesWhatTheUserDecided() async throws {
        let old = try start(finds: false)
        _ = try await old.pipeline.run()
        let before = try await trips(old), chosen = before[4], named = before[20], made = before[9]
        let album = CollectionID("album-hamburg")
        let managed = ManagedAlbumState(albumID: album, sourceID: made.id, lastKnownTitle: "Hamburg", lastKnownParentID: nil,
                                        lastKnownMembers: made.assetIDs, addedByAlbumist: made.assetIDs, createdByAlbumist: true)
        try await old.store.saveManagedAlbums([managed])
        try await old.store.setValue([chosen.id: ProposalDecision.createNew(title: nil, folderPath: nil)], forKey: AnalysisPipeline.Key.decisions)
        try await old.store.setValue([named.id: "Hafengeburtstag"], forKey: AnalysisPipeline.Key.titles)

        let s = try start(old.store, inventory: CollectionInventory([CollectionSnapshot(id: album, title: "Hamburg", assetIDs: made.assetIDs)]))
        let albums = try await s.reader.currentInventory()
        for _ in 1...2 {
            _ = try await s.pipeline.run()
            let now = try await trips(s)
            #expect(now.count == 4)
            for trip in [chosen, named, made] { #expect(now.contains { $0.id == trip.id && $0.assetIDs == trip.assetIDs }) }
            #expect(try await s.reader.currentInventory() == albums)
            #expect(try await s.store.managedAlbums() == [managed])
            let notice = try #require(try await s.pipeline.homeChangeNotice()), found = try await regular(s)
            #expect(notice.foundPlaces == found.map(\.id) && found.count == 1)
            #expect(notice.removed == before.count - 4)
            #expect(found.first?.trips.count == 3)
        }
        #expect(try await s.store.planHistory().isEmpty)
        // "OK": said once.
        try await s.pipeline.dismissHomeChangeNotice()
        _ = try await s.pipeline.run()
        #expect(try await s.pipeline.homeChangeNotice() == nil)

        // The analysis is built up again: the same trips.
        try await s.pipeline.resetAnalysis()
        _ = try await s.pipeline.run()
        #expect(Set(try await trips(s).map(\.assetIDs)).isSuperset(of: [chosen.assetIDs, named.assetIDs, made.assetIDs]))
        #expect(try await trips(s).count == 4)
        // Not chosen any more, and the album taken back: suggestions as before, not gone.
        try await s.store.setValue([AlbumistID: ProposalDecision](), forKey: AnalysisPipeline.Key.decisions)
        try await s.store.saveManagedAlbums([])
        await s.reader.set(inventory: .init())
        for _ in 1...2 {
            _ = try await s.pipeline.run()
            #expect(try await trips(s).filter { [chosen.assetIDs, made.assetIDs].contains($0.assetIDs) }.count == 2)
        }
        // „Nicht jetzt“: a visit like the others, in the album of the place.
        try await s.store.addOverride(.notNow(chosen))
        _ = try await s.pipeline.run()
        #expect(try await trips(s).count == 3)
        #expect(try await places(s).first?.assetIDs.isSuperset(of: chosen.assetIDs) == true)
    }

    /// „Nein, das sind Reisen“ brings the trips back at once, without an analysis, and stays; taken back, it is as Albumist found it.
    @Test func oneTapTakesItBack() async throws {
        let old = try start(finds: false)
        _ = try await old.pipeline.run()
        let before = try await trips(old), s = try start(old.store)
        _ = try await s.pipeline.run()
        let center = try #require(try await regular(s).first).center
        let no = RecurringPlaceAnswers().answering(false, at: center, name: "Hamburg", date: .now)
        for (answers, wanted) in [(no, before.map(\.assetIDs)), (RecurringPlaceAnswers(), try await trips(s).map(\.assetIDs))] {
            try await s.pipeline.setRecurringPlaceAnswers(answers)
            let notice = try await s.pipeline.resuggest()
            // The user changed it: the card is that of a change in „Dein Zuhause“.
            #expect(notice?.foundPlaces == nil)
            #expect(try await trips(s).map(\.assetIDs) == wanted)
            _ = try await s.pipeline.run()
            #expect(try await trips(s).map(\.assetIDs) == wanted)
            #expect(try await regular(s).count == 1)
        }
    }

    /// After a run the self-check finds nothing broken.
    @Test func theSelfCheckAgrees() async throws {
        let s = try start()
        _ = try await s.pipeline.run()
        let input = try #require(try await SelfCheckProbe.input(s.pipeline, settings: s.settings, managed: []))
        let record = try #require(await s.pipeline.selfCheck(afterRunOn: input, startedWith: s.settings, userState: nil, offeredEarly: false, build: "1"))
        #expect(SelfCheck.afterRun.filter { !$0.isSuspicion && (record[$0].count ?? 0) > 0 }.isEmpty)
    }
}
