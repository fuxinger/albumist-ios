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
            #expect(now.first { $0.id == before[1].id } == before[1] && now.first { $0.id == before[2].id } == before[2], "\(weeks) weeks")
            #expect(try await s.reader.currentInventory() == albumsInPhotos)
            #expect(try await s.store.managedAlbums() == [managed])
        }
        #expect(try await s.pipeline.homeChangeNotice() == nil)
        #expect(try await s.store.planHistory().isEmpty)

        await s.reader.set(assets: library(weeks: 0))
        _ = try await s.pipeline.run()
        #expect(try await trips(s).map(\.assetIDs) == before.map(\.assetIDs))
        #expect(try await s.pipeline.latestProposals()?.homeRule == .time)
        #expect(try await s.pipeline.heldSuggestions().isEmpty)
    }

    /// Those trips are held as long as the user means them: without the name, not chosen any more, put aside, or once there is an album of it
    /// (`HeldSuggestions`), they are what the analysis makes of them.
    @Test func whatTheUserDoesNotChooseAnyMoreIsLetGo() async throws {
        let s = try base.setup { Self.holidays(&$0, weeks: 0) }
        _ = try await s.pipeline.run()
        let before = try await trips(s)
        try #require(before.count == 4)
        try await choose([before[0].id], named: [before[1].id: "Eins", before[2].id: "Zwei", before[3].id: "Drei"], s)
        await s.reader.set(assets: library(weeks: 8))
        _ = try await s.pipeline.run()
        let held = try await s.pipeline.heldSuggestions()
        #expect(Set(held.map(\.id)) == Set(before.map(\.id)))

        try await s.store.setValue([before[2].id: ProposalDecision.reject], forKey: AnalysisPipeline.Key.decisions)
        try await s.store.setValue([before[2].id: "Zwei", before[3].id: "Drei"], forKey: AnalysisPipeline.Key.titles)
        try await s.store.saveManagedAlbums([ManagedAlbumState(albumID: CollectionID("made"), sourceID: before[3].id, lastKnownTitle: "Drei",
                                                               lastKnownParentID: nil, lastKnownMembers: before[3].assetIDs,
                                                               addedByAlbumist: before[3].assetIDs, createdByAlbumist: true)])
        _ = try await s.pipeline.run()
        #expect(try await s.pipeline.heldSuggestions().isEmpty)
        let shown = Set(try await trips(s).map(\.id))
        #expect(shown.isDisjoint(with: before.map(\.id)))
    }

    /// The first analysis after the update: suggestions of the version before say nothing of a rule. A trip the user named that is none any
    /// more stays (Z608: the months at the new home until a visit to the old town), and so does a chosen one with other days.
    @Test func theUpdateKeepsThemToo() async throws {
        var months: [AssetID] = [], visit: [AssetID] = []
        let s = try base.setup { lib in
            lib.daily(from: "2021-01-01", to: "2023-02-15", at: HomePipelineTests.hamburg, perDay: 4, everyNthDay: 14)
            months = lib.daily(from: "2023-02-20", to: "2023-12-17", at: Fixture.Places.munichHome, perDay: 4, everyNthDay: 5)
            visit = lib.daily(from: "2023-12-20", to: "2024-01-06", at: HomePipelineTests.hamburg, perDay: 4)
            lib.daily(from: "2024-01-09", to: "2026-06-01", at: Fixture.Places.munichHome, perDay: 4, everyNthDay: 5)
        }
        _ = try await s.pipeline.run()
        let new = try #require(try await trips(s).first)
        #expect(new.assetIDs == Set(visit))
        var old = try #require(try await s.pipeline.latestProposals()), gone = new, shorter = new
        gone.id = AlbumistID("the months in Munich")
        gone.assetIDs = Set(months)
        gone.dateRange = DateInterval(start: Fixture.date("2023-02-20"), end: Fixture.date("2023-12-17"))
        shorter.assetIDs = Set(visit.prefix(40))
        shorter.dateRange = DateInterval(start: Fixture.date("2023-12-20"), end: Fixture.date("2023-12-29"))
        old.proposals = old.proposals.filter { $0.id != new.id } + [gone, shorter]
        old.homeRule = nil
        try await s.store.setValue(old, forKey: AnalysisPipeline.Key.proposals)
        try await choose([new.id], named: [gone.id: "Neue Wohnung"], s)
        for _ in 1...2 {
            _ = try await s.pipeline.run()
            #expect(try await trips(s).map(\.assetIDs) == [Set(months), Set(visit.prefix(40))])
        }
        #expect(try await s.pipeline.homeChangeNotice() == nil)
    }

    /// A named trip that still goes on takes its new photos, also in the analysis that finds the home another way: held, it would miss them.
    @Test func aNamedTripThatStillGoesOnGrows() async throws {
        let days: (inout LibraryBuilder, String) -> Void = { lib, last in
            lib.daily(from: "2024-01-01", to: "2026-11-08", at: Fixture.Places.munichHome, perDay: 2, everyNthDay: 2)
            lib.daily(from: "2026-11-10", to: last, at: Self.palma, perDay: 6)
        }
        let s = try base.setup { days(&$0, "2026-11-14") }
        _ = try await s.pipeline.run()
        var old = try #require(try await s.pipeline.latestProposals())
        let named = try #require(try await trips(s).last)
        old.homeRule = nil
        old.generatedAt = Fixture.date("2026-11-15")
        try await s.store.setValue(old, forKey: AnalysisPipeline.Key.proposals)
        try await choose([], named: [named.id: "Mallorca"], s)
        var more = LibraryBuilder()
        days(&more, "2026-11-16")
        await s.reader.set(assets: more.assets)
        _ = try await s.pipeline.run()
        let now = try #require(try await trips(s).last)
        #expect(now.id == named.id && now.assetIDs.count == 42)
    }
}
