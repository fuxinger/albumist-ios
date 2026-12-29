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
        #expect(try await s.pipeline.latestProposals()?.matches.values.contains { $0.albumID == album } == false)
    }
}
