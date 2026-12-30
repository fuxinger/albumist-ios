import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// The day the home is found another way (`HomeRule`, A249): someone begins to go to and fro between two places every week, or the app is
/// updated. The user changed nothing, so no album, and no trip they chose or named, becomes another one by it, and no card tells of it.
@Suite("Trips the user chose stay when the home is found another way")
struct HomeRuleChangeTests {
    private static let palma = GeoCoordinate(latitude: 39.57, longitude: 2.65), berlin = GeoCoordinate(latitude: 52.52, longitude: 13.4)
    private static let years = 2021...2024
    private let base = HomePipelineTests()

    /// Photos of holidays only, each year two weeks in Palma: four trips. Then `weeks` of work in Berlin with the weekends in Munich: Palma is
    /// a place with a quarter of the photo days again, as it was for everyone until 30.12.2026, and no stay there is a trip.
    private static func holidays(_ lib: inout LibraryBuilder, weeks: Int) {
        for year in years { lib.daily(from: "\(year)-06-05", to: "\(year)-06-18", at: palma, perDay: 6) }
        for day in 0..<weeks * 7 {
            let date = RecurringHolidayReferenceTests.day("2025-01-06", plus: day)
            lib.daily(from: date, to: date, at: day % 7 < 5 ? berlin : Fixture.Places.munichHome, perDay: 3)
        }
    }
    private func library(weeks: Int) -> [AssetSnapshot] {
        var lib = LibraryBuilder()
        Self.holidays(&lib, weeks: weeks)
        return lib.assets
    }
    /// The trips found as before.
    private func kept(_ s: HomePipelineTests.Setup) async throws -> Set<AlbumistID> {
        Set(try await s.store.value(TripsAsBefore.self, forKey: AnalysisPipeline.Key.tripsAsBefore)?.spans.keys.map(\.self) ?? [])
    }
    private func trips(_ s: HomePipelineTests.Setup) async throws -> [AlbumProposal] {
        try #require(try await s.pipeline.latestProposals()).proposals.filter { $0.kind == .trip }
            .sorted { $0.dateRange!.start < $1.dateRange!.start }
    }
    private func choose(_ ids: [AlbumistID], named names: [AlbumistID: String], _ s: HomePipelineTests.Setup) async throws {
        let chosen = Dictionary(uniqueKeysWithValues: ids.map { ($0, ProposalDecision.createNew(title: nil, folderPath: nil)) })
        try await s.store.setValue(chosen, forKey: AnalysisPipeline.Key.decisions)
        try await s.store.setValue(names, forKey: AnalysisPipeline.Key.titles)
    }

    /// Of the four trips the first has an album, the second a name, the third is chosen. Then the user begins to commute: the album, its record
    /// and those two trips stay exactly as they were, the fourth goes, and nothing is written to Photos. The commute ends: the same, and the
    /// weeks at work are trips. Its photos are deleted: all four trips are back, and nothing has to be held any more.
    @Test func whoeverBeginsToCommuteKeepsTheirTrips() async throws {
        let s = try base.setup { Self.holidays(&$0, weeks: 0) }
        _ = try await s.pipeline.run()
        let before = try await trips(s)
        #expect(before.count == 4)
        try #require(before.count == 4)
        #expect(try await s.pipeline.latestProposals()?.homeRule == .time)

        let album = CollectionID("album-palma"), photos = before[0].assetIDs
        let managed = ManagedAlbumState(albumID: album, sourceID: before[0].id, lastKnownTitle: "Palma", lastKnownParentID: nil,
                                        lastKnownMembers: photos, addedByAlbumist: photos, createdByAlbumist: true)
        try await s.store.saveManagedAlbums([managed])
        await s.reader.set(inventory: CollectionInventory([CollectionSnapshot(id: album, title: "Palma", assetIDs: photos)]))
        let albumsInPhotos = try await s.reader.currentInventory()
        try await choose([before[2].id], named: [before[1].id: "Unser Sommer", before[0].id: "Palma"], s)

        // Six weeks to and fro, a second run directly after it, and then the end of it: 14 weeks, and no photo since.
        for weeks in [3, 6, 6, 14] {
            await s.reader.set(assets: library(weeks: weeks))
            _ = try await s.pipeline.run()
            let now = try await trips(s), snapshot = try #require(try await s.pipeline.latestProposals())
            #expect(snapshot.homeRule == (weeks < 4 ? .time : .photoDays))
            #expect(before[1...2].allSatisfy { trip in now.contains { $0.id == trip.id && $0.assetIDs == trip.assetIDs } }, "\(weeks) weeks")
            #expect(try await s.reader.currentInventory() == albumsInPhotos)
            #expect(try await s.store.managedAlbums() == [managed])
        }
        #expect(try await s.pipeline.homeChangeNotice() == nil)
        #expect(try await s.store.planHistory().isEmpty)

        await s.reader.set(assets: library(weeks: 0))
        _ = try await s.pipeline.run()
        #expect(try await trips(s).map(\.assetIDs) == before.map(\.assetIDs))
        #expect(try await trips(s)[1...2].map(\.id) == before[1...2].map(\.id))
        #expect(try await s.pipeline.latestProposals()?.homeRule == .time)
        #expect(try await kept(s).isEmpty)
    }

    /// Those trips stay as long as the user means them, also with an album: without the name, not chosen any more or put aside, they are what the
    /// analysis makes of them (`TripsAsBefore`).
    @Test func whatTheUserDoesNotChooseAnyMoreIsLetGo() async throws {
        let s = try base.setup { Self.holidays(&$0, weeks: 0) }
        _ = try await s.pipeline.run()
        let before = try await trips(s)
        try #require(before.count == 4)
        try await choose([before[0].id], named: [before[1].id: "Eins", before[2].id: "Zwei", before[3].id: "Drei"], s)
        await s.reader.set(assets: library(weeks: 8))
        _ = try await s.pipeline.run()
        #expect(try await kept(s) == Set(before.map(\.id)))
        #expect(AlbumistStore.automaticValues.contains(AnalysisPipeline.Key.tripsAsBefore), "no decision of the user: it never stops a restore")

        try await s.store.setValue([before[2].id: ProposalDecision.reject], forKey: AnalysisPipeline.Key.decisions)
        try await s.store.setValue([before[2].id: "Zwei", before[3].id: "Drei"], forKey: AnalysisPipeline.Key.titles)
        try await s.store.saveManagedAlbums([ManagedAlbumState(albumID: CollectionID("made"), sourceID: before[3].id, lastKnownTitle: "Drei",
                                                               lastKnownParentID: nil, lastKnownMembers: before[3].assetIDs,
                                                               addedByAlbumist: before[3].assetIDs, createdByAlbumist: true)])
        _ = try await s.pipeline.run()
        #expect(try await kept(s) == [before[3].id])
        let shown = Set(try await trips(s).map(\.id))
        #expect(shown.isDisjoint(with: before.prefix(3).map(\.id)) && shown.contains(before[3].id))
        try await s.store.addOverride(UserOverride(scope: .source(before[3].id), decision: .doNotRecreateAlbum))
        _ = try await s.pipeline.run()
        #expect(try await kept(s).isEmpty)
    }

    // MARK: The update

    /// What the version before left: trips found by its rule, and suggestions that say nothing of a rule.
    private func withTheVersionBefore(_ s: HomePipelineTests.Setup) async throws {
        await s.pipeline.setHomeRule(.photoDays)
        _ = try await s.pipeline.run()
        await s.pipeline.setHomeRule(nil)
        var old = try #require(try await s.pipeline.latestProposals())
        old.homeRule = nil
        try await s.store.setValue(old, forKey: AnalysisPipeline.Key.proposals)
    }
    /// What the self-check after a run finds broken.
    private func brokenRules(_ s: HomePipelineTests.Setup) async throws -> [SelfCheckKind] {
        let input = try #require(try await SelfCheckProbe.input(s.pipeline, settings: s.settings, managed: try await s.store.managedAlbums()))
        let record = try #require(await s.pipeline.selfCheck(afterRunOn: input, startedWith: s.settings, userState: nil, offeredEarly: false, build: "1"))
        return SelfCheck.afterRun.filter { !$0.isSuspicion && (record[$0].count ?? 0) > 0 }
    }
    private static let rome = GeoCoordinate(latitude: 41.9, longitude: 12.5)
    private struct Life { var months = Set<AssetID>(), holidays: [Set<AssetID>] = [], visit = Set<AssetID>() }
    /// Moved to Munich in February 2023, the next visit to Hamburg at Christmas (Z608): the version before made one trip of the months until then,
    /// with the holidays in Rome and Palma in it. `more`: another evening in Munich on every fourth of those days.
    private static func moved(_ lib: inout LibraryBuilder, more: Bool = false) -> Life {
        let munich = Fixture.Places.munichHome
        lib.daily(from: "2019-01-01", to: "2023-02-15", at: HomePipelineTests.hamburg, perDay: 4, everyNthDay: 14)
        var months = lib.daily(from: "2023-02-20", to: "2023-05-07", at: munich, perDay: 4, everyNthDay: 5)
        let inRome = lib.daily(from: "2023-05-10", to: "2023-05-17", at: rome, perDay: 8)
        months += lib.daily(from: "2023-05-20", to: "2023-08-03", at: munich, perDay: 4, everyNthDay: 5)
        let inPalma = lib.daily(from: "2023-08-06", to: "2023-08-16", at: palma, perDay: 8)
        months += lib.daily(from: "2023-08-20", to: "2023-12-17", at: munich, perDay: 4, everyNthDay: 5)
        let visit = lib.daily(from: "2023-12-20", to: "2024-01-06", at: HomePipelineTests.hamburg, perDay: 4)
        lib.daily(from: "2024-01-09", to: "2026-06-01", at: munich, perDay: 4, everyNthDay: 5)
        if more { months += lib.daily(from: "2023-09-01", to: "2023-11-01", at: munich, perDay: 2, everyNthDay: 20, hour: 20) }
        return Life(months: Set(months), holidays: [Set(inRome), Set(inPalma)], visit: Set(visit))
    }

    /// Named or chosen, the long trip of before stays whole and takes the photos added to its days; the holidays in it are not shown twice.
    /// Without the name it is what the analysis makes of it: the two holidays.
    @Test(arguments: [true, false]) func theUpdateKeepsThemToo(named: Bool) async throws {
        var life = Life()
        let s = try base.setup { life = Self.moved(&$0) }
        try await withTheVersionBefore(s)
        let whole = life.holidays.reduce(life.months) { $0.union($1) }
        #expect(try await trips(s).map(\.assetIDs) == [whole, life.visit])
        let long = try #require(try await trips(s).first)
        try await choose(named ? [] : [long.id], named: named ? [long.id: "Neue Wohnung"] : [:], s)
        for _ in 1...2 {
            _ = try await s.pipeline.run()
            let now = try await trips(s)
            #expect(now.map(\.assetIDs) == [whole, life.visit] && now.first?.id == long.id)
            #expect(try await s.pipeline.latestProposals()?.homeRule == .time)
            #expect(try await brokenRules(s).isEmpty)
        }
        var more = LibraryBuilder()
        let grown = Self.moved(&more, more: true)
        await s.reader.set(assets: more.assets)
        _ = try await s.pipeline.run()
        #expect(try await trips(s).first?.assetIDs == life.holidays.reduce(grown.months) { $0.union($1) })
        #expect(try await s.pipeline.homeChangeNotice() == nil)

        try await choose([], named: [:], s)
        _ = try await s.pipeline.run()
        #expect(try await trips(s).map(\.assetIDs) == life.holidays + [life.visit])
        #expect(try await kept(s).isEmpty)
    }

    /// Nothing said about the long trip, or „Nicht jetzt“: the holidays in it were never shown, so they are offered.
    @Test(arguments: [true, false]) func whatALongTripHidIsOffered(putAside: Bool) async throws {
        var life = Life()
        let s = try base.setup { life = Self.moved(&$0) }
        try await withTheVersionBefore(s)
        let long = try #require(try await trips(s).first)
        if putAside {
            try await s.store.addOverride(UserOverride.notNow(long))
            try await s.store.setValue([long.id: ProposalDecision.reject], forKey: AnalysisPipeline.Key.decisions)
        }
        for _ in 1...2 {
            _ = try await s.pipeline.run()
            #expect(try await trips(s).map(\.assetIDs) == life.holidays + [life.visit])
        }
    }

    /// A trip both rules find stays put aside.
    @Test func whatWasPutAsideStaysAway() async throws {
        let s = try base.setup { Self.summer(&$0) }
        try await withTheVersionBefore(s)
        let trip = try #require(try await palma(s).first)
        try await s.store.addOverride(UserOverride.notNow(trip))
        try await s.store.setValue([trip.id: ProposalDecision.reject], forKey: AnalysisPipeline.Key.decisions)
        for _ in 1...2 {
            _ = try await s.pipeline.run()
            #expect(try await palma(s).isEmpty)
            #expect(try await s.pipeline.latestProposals()?.dismissed.contains { $0.id == trip.id } == true)
        }
    }
}

extension HomeRuleChangeTests {
    /// Two weeks in Palma, always at home in Munich: both rules find the same.
    private static func summer(_ lib: inout LibraryBuilder, to last: String = "2024-06-18", weeks: Int = 0, evenings: Bool = false) {
        lib.daily(from: "2023-01-01", to: "2024-12-31", at: Fixture.Places.munichHome, perDay: 2, everyNthDay: 2, skipping: [("2024-06-04", "2024-06-19")])
        lib.daily(from: "2024-06-05", to: last, at: palma, perDay: 10)
        if evenings { lib.daily(from: "2024-06-08", to: "2024-06-12", at: palma, perDay: 7, hour: 20) }
        for day in 0..<12 * 7 {
            let date = RecurringHolidayReferenceTests.day("2025-01-06", plus: day)
            lib.daily(from: date, to: date, at: day < weeks * 7 && day % 7 < 5 ? berlin : Fixture.Places.munichHome, perDay: 3)
        }
    }
    private func change(_ s: HomePipelineTests.Setup, _ build: (inout LibraryBuilder) -> Void) async throws {
        var lib = LibraryBuilder()
        build(&lib)
        await s.reader.set(assets: lib.assets)
        _ = try await s.pipeline.run()
    }
    private static func inPalma(_ assets: [AssetSnapshot]) -> [AssetID] {
        assets.filter { $0.usableLocation.map { GeoMath.distance($0, palma) < 30_000 } ?? false }.map(\.id)
    }
    private func palma(_ s: HomePipelineTests.Setup) async throws -> [AlbumProposal] {
        let there = Set(Self.inPalma(s.lib.assets))
        return try await trips(s).filter { !there.isDisjoint(with: $0.assetIDs) }
    }

    /// Where both rules find the same trip, the update changes nothing about it: it takes the days that came in the same run, loses what was
    /// deleted, grows later, and is split where the user splits it, right before the update or after it.
    @Test(arguments: ["named", "chosen"]) func aTripBothRulesFindGoesOnAsAlways(how: String) async throws {
        for (last, photos) in [("2024-06-18", 140), ("2024-06-14", 100)] {
            let s = try base.setup { Self.summer(&$0, to: "2024-06-16") }
            try await withTheVersionBefore(s)
            let trip = try #require(try await palma(s).first)
            #expect(trip.assetIDs.count == 120)
            try await choose(how == "named" ? [] : [trip.id], named: how == "named" ? [trip.id: "Mallorca"] : [:], s)
            try await change(s) { Self.summer(&$0, to: last) }
            #expect(try await palma(s).map(\.id) == [trip.id])
            #expect(try await palma(s).first?.assetIDs.count == photos)
            try await change(s) { Self.summer(&$0, to: last, evenings: true) }
            #expect(try await palma(s).first?.assetIDs.count == photos + 35)
            try await s.pipeline.setTripCorrections(TripCorrections().splitting(at: Fixture.date("2024-06-12 00:00")))
            _ = try await s.pipeline.run()
            #expect(try await palma(s).map(\.assetIDs.count) == [98, photos - 63])
        }
        let s = try base.setup { Self.summer(&$0) }
        try await withTheVersionBefore(s)
        let trip = try #require(try await palma(s).first)
        try await choose(how == "named" ? [] : [trip.id], named: how == "named" ? [trip.id: "Mallorca"] : [:], s)
        try await s.pipeline.setTripCorrections(TripCorrections().splitting(at: Fixture.date("2024-06-12 00:00")))
        for _ in 1...2 {
            _ = try await s.pipeline.run()
            #expect(try await palma(s).map(\.assetIDs.count) == [70, 70])
        }
    }

    // MARK: More of the library in the run that begins with the commute

    /// A selection of 50 of 140 photos, then all of them; or the library of a new iPhone that still loads. The weeks to and fro come with it.
    @Test(arguments: ["named", "chosen"], [0, 12]) func aHalfTripIsNotKept(how: String, weeks: Int) async throws {
        let s = try base.setup { Self.summer(&$0, weeks: weeks) }
        let there = Self.inPalma(s.lib.assets)
        await s.reader.set(selection: Set(there[30..<80]))
        await s.reader.set(access: .limited)
        _ = try await s.pipeline.run()
        let half = try #require(try await trips(s).first)
        #expect(half.assetIDs.count == 50)
        try await choose(how == "named" ? [] : [half.id], named: how == "named" ? [half.id: "Mallorca"] : [:], s)
        await s.reader.set(selection: nil)
        await s.reader.set(access: .full)
        for _ in 1...2 {
            _ = try await s.pipeline.run()
            let whole = try await palma(s)
            #expect(whole.map(\.assetIDs) == [Set(there)] && whole.first?.id == half.id)
            #expect(try await s.pipeline.latestProposals()?.homeRule == (weeks == 0 ? .time : .photoDays))
        }

        let new = try base.setup { Self.summer(&$0, to: "2024-06-10") }
        await new.reader.set(assets: new.lib.assets.filter { $0.creationDate! < Fixture.date("2025-01-01") })
        _ = try await new.pipeline.run()
        let first = try #require(try await palma(new).first)
        #expect(first.assetIDs.count == 60)
        try await choose(how == "named" ? [] : [first.id], named: how == "named" ? [first.id: "Mallorca"] : [:], new)
        try await change(new) { Self.summer(&$0, weeks: weeks) }
        #expect(try await palma(new).map(\.assetIDs.count) == [140])
    }

    /// Another year than theirs, or trips switched off: they are not shown, and there again afterwards.
    @Test func whileTheyAreNotShownTheyAreKept() async throws {
        let s = try base.setup { Self.holidays(&$0, weeks: 0) }
        _ = try await s.pipeline.run()
        let before = try await trips(s), kept = [before[1], before[2]]
        try await choose([before[2].id], named: [before[1].id: "Unser Sommer"], s)
        await s.reader.set(assets: library(weeks: 8))
        func shown() async throws -> [AlbumProposal] { try await trips(s).filter { [before[1].id, before[2].id].contains($0.id) } }
        _ = try await s.pipeline.run()
        #expect(try await shown().map(\.assetIDs) == kept.map(\.assetIDs))
        _ = try await s.pipeline.run(scope: .year(2025))
        #expect(try await shown().isEmpty)
        _ = try await s.pipeline.run(scope: .year(2022))
        #expect(try await shown().map(\.assetIDs) == [before[1].assetIDs])
        _ = try await s.pipeline.run()
        #expect(try await shown().map(\.assetIDs) == kept.map(\.assetIDs))
        var without = s.settings
        without.enabledAreas.remove(.trips)
        await s.pipeline.update(settings: without)
        _ = try await s.pipeline.run()
        #expect(try await trips(s).isEmpty)
        await s.pipeline.update(settings: s.settings)
        _ = try await s.pipeline.run()
        #expect(try await shown().map(\.assetIDs) == kept.map(\.assetIDs))
    }

    /// With photos set aside under „Ausgewählte Fotos“, the weeks to and fro among them, the trips are there, and also with all of them again.
    @Test func whilePhotosAreSetAsideTheyStayAsTheyWere() async throws {
        let s = try base.setup { Self.holidays(&$0, weeks: 0) }
        _ = try await s.pipeline.run()
        let before = try await trips(s)
        try await choose([before[2].id], named: [before[1].id: "Unser Sommer"], s)
        await s.reader.set(assets: library(weeks: 8))
        _ = try await s.pipeline.run()
        #expect(try await trips(s).filter { [before[1].id, before[2].id].contains($0.id) }.map(\.assetIDs) == [before[1].assetIDs, before[2].assetIDs])
        let shared = before[1].assetIDs.union(before[2].assetIDs).union(before[3].assetIDs)
        await s.reader.set(selection: shared)
        await s.reader.set(access: .limited)
        for _ in 1...2 {
            _ = try await s.pipeline.run()
            #expect(try await trips(s).map(\.assetIDs) == before.dropFirst().map(\.assetIDs))
        }
        await s.reader.set(selection: nil)
        await s.reader.set(access: .full)
        _ = try await s.pipeline.run()
        #expect(try await trips(s).filter { [before[1].id, before[2].id].contains($0.id) }.map(\.assetIDs) == [before[1].assetIDs, before[2].assetIDs])
    }
}
