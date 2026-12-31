import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// What happens to an album made of a trip that is none any more, or another one, once the analysis knows the home better (A249):
/// nothing. Albumist changes no album by itself; the user keeps it or deletes it.
@Suite("Albums of trips that change with the home")
struct HomeRuleAlbumsTests {
    /// Z608: moved from Hamburg to Munich in February 2023, 18 days in Hamburg at the end of the year. Until the one rule about home
    /// the months in Munich before that visit were a trip.
    @Test func theAlbumOfATripThatIsNoneAnyMoreStaysUntouched() async throws {
        let tests = HomePipelineTests(), album = CollectionID("album-muenchen"), title = "München, Februar bis Dezember 2023"
        let visit = ("2023-12-20", "2024-01-06")
        var inHamburg: [AssetID] = [], months: [AssetID] = []
        let s = try tests.setup({ lib in
            lib.daily(from: "2021-01-01", to: "2023-02-15", at: HomePipelineTests.hamburg, perDay: 4, everyNthDay: 14)
            months = lib.daily(from: "2023-02-20", to: "2023-12-17", at: Fixture.Places.munichHome, perDay: 4, everyNthDay: 5)
            inHamburg = lib.daily(from: visit.0, to: visit.1, at: HomePipelineTests.hamburg, perDay: 4)
            lib.daily(from: "2024-01-09", to: "2026-06-01", at: Fixture.Places.munichHome, perDay: 4, everyNthDay: 5)
        }, inventory: CollectionInventory([CollectionSnapshot(id: album, title: title, assetIDs: Set(months))]))
        let managed = ManagedAlbumState(albumID: album, sourceID: AlbumistID("the trip of the version before"), lastKnownTitle: title,
                                        lastKnownParentID: nil, lastKnownMembers: Set(months), addedByAlbumist: Set(months), createdByAlbumist: true)
        try await s.store.saveManagedAlbums([managed])
        let albumsInPhotos = try await s.reader.currentInventory()

        _ = try await s.pipeline.run()
        let found = try #require(try await s.pipeline.latestProposals())
        #expect(found.proposals.filter { $0.kind == .trip }.map(\.assetIDs) == [Set(inHamburg)])
        // Nothing in Photos and no record of an album changed, and no plan was made or run.
        #expect(try await s.reader.currentInventory() == albumsInPhotos)
        #expect(try await s.store.managedAlbums() == [managed])
        #expect(try await s.store.planHistory().isEmpty)
        #expect(try await s.store.unfinishedPlans().isEmpty)
    }

    /// The same visit to Hamburg is a trip, and the album of the version before holds a part of it, more than it or exactly it: two runs in
    /// a row change nothing in Photos and no record, and both find the same trip (review, 30.12.2026).
    @Test(arguments: ["a part", "more", "the same"])
    func theAlbumOfATripThatIsAnotherOneNowStaysUntouched(holds: String) async throws {
        let tests = HomePipelineTests(), album = CollectionID("album-hamburg"), title = "Hamburg, Dezember 2023"
        var inHamburg: [AssetID] = [], months: [AssetID] = []
        let build: (inout LibraryBuilder) -> Void = { lib in
            lib.daily(from: "2021-01-01", to: "2023-02-15", at: HomePipelineTests.hamburg, perDay: 4, everyNthDay: 14)
            months = lib.daily(from: "2023-02-20", to: "2023-12-17", at: Fixture.Places.munichHome, perDay: 4, everyNthDay: 5)
            inHamburg = lib.daily(from: "2023-12-20", to: "2024-01-06", at: HomePipelineTests.hamburg, perDay: 4)
            lib.daily(from: "2024-01-09", to: "2026-06-01", at: Fixture.Places.munichHome, perDay: 4, everyNthDay: 5)
        }
        var once = LibraryBuilder()
        build(&once)
        let members = Set(holds == "a part" ? Array(inHamburg.prefix(20)) : holds == "more" ? inHamburg + months.suffix(30) : inHamburg)
        let s = try tests.setup(build, inventory: CollectionInventory([CollectionSnapshot(id: album, title: title, assetIDs: members)]))
        let managed = ManagedAlbumState(albumID: album, sourceID: AlbumistID("the trip of the version before"), lastKnownTitle: title,
                                        lastKnownParentID: nil, lastKnownMembers: members, addedByAlbumist: members, createdByAlbumist: true)
        try await s.store.saveManagedAlbums([managed])
        let albumsInPhotos = try await s.reader.currentInventory()
        for _ in 1...2 {
            _ = try await s.pipeline.run()
            let found = try #require(try await s.pipeline.latestProposals())
            #expect(found.proposals.filter { $0.kind == .trip }.map(\.assetIDs) == [Set(inHamburg)])
        }
        #expect(try await s.reader.currentInventory() == albumsInPhotos)
        #expect(try await s.store.managedAlbums() == [managed])
        #expect(try await s.store.planHistory().isEmpty)
        #expect(try await s.store.unfinishedPlans().isEmpty)
    }

    /// Work in Berlin during the week: every week there is a trip, and the user made an album of the third. Then they move there for good,
    /// and the weeks are no trips any more: the album stays as it is, however often the analysis runs.
    @Test(arguments: [(0, 20), (10, 0)])
    func theAlbumOfAWeekAtWorkStaysAfterTheMove(weeksThere: Int, trips: Int) async throws {
        let tests = HomePipelineTests(), album = CollectionID("album-berlin"), title = "Berlin, Januar 2025"
        var third: Set<AssetID> = []
        let build: (inout LibraryBuilder) -> Void = { lib in
            lib.daily(from: "2023-01-01", to: "2025-01-05", at: Fixture.Places.munichHome, perDay: 2, everyNthDay: 2)
            for week in 0..<20 + weeksThere {
                let day = { (offset: Int) in RecurringHolidayReferenceTests.day("2025-01-06", plus: week * 7 + offset) }
                let there = lib.daily(from: day(0), to: day(4), at: GeoCoordinate(latitude: 52.52, longitude: 13.4), perDay: 4)
                if week == 2 { third = Set(there) }
                lib.daily(from: day(5), to: day(6), at: week < 20 ? Fixture.Places.munichHome : GeoCoordinate(latitude: 52.52, longitude: 13.4), perDay: 4)
            }
        }
        var once = LibraryBuilder()
        build(&once)
        let s = try tests.setup(build, inventory: CollectionInventory([CollectionSnapshot(id: album, title: title, assetIDs: third)]))
        let managed = ManagedAlbumState(albumID: album, sourceID: AlbumistID("the trip of the third week"), lastKnownTitle: title,
                                        lastKnownParentID: nil, lastKnownMembers: third, addedByAlbumist: third, createdByAlbumist: true)
        try await s.store.saveManagedAlbums([managed])
        let albumsInPhotos = try await s.reader.currentInventory()
        for _ in 1...2 {
            _ = try await s.pipeline.run()
            let found = try #require(try await s.pipeline.latestProposals())
            #expect(found.proposals.count { $0.kind == .trip } == trips)
        }
        #expect(try await s.reader.currentInventory() == albumsInPhotos)
        #expect(try await s.store.managedAlbums() == [managed])
        #expect(try await s.store.planHistory().isEmpty)
        #expect(try await s.store.unfinishedPlans().isEmpty)
    }
}
