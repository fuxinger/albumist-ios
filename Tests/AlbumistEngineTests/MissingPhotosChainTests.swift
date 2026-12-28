import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// BEFUNDE Z632 to the end: what the check of Albumist's albums and "Rückgängig machen" make of a list of Photos that was not whole.
@Suite("Albums after an incomplete list (Z632)")
struct MissingPhotosChainTests {
    struct Phone {
        let analysis: AnalysisReliabilityTests.Setup, library: InMemoryPhotoLibrary, check: ManagedAlbumCheck
        let made: ChangePlan, album: CollectionID

        /// "Rom" with ten of the 60 photos, made by Albumist and recorded.
        init() async throws {
            let analysis = try await MissingPhotosTests.analysed(), base = ManagedAlbumCheckTests()
            let library = InMemoryPhotoLibrary(assets: Set(analysis.photos))
            let plan = base.confirmed(OrganizationPlanner(rootFolderTitle: "", chunkSize: 50)
                .makePlan(from: [base.newAlbum("r", "Rom", Set(analysis.photos.prefix(10)))], inventory: try await library.currentInventory()))
            made = try await base.run(plan, in: analysis.store, library: library)
            try await base.finalize(made, in: analysis.store, library: library)
            album = try #require(try await analysis.store.managedAlbums().first).albumID
            (self.analysis, self.library) = (analysis, library)
            check = ManagedAlbumCheck(store: analysis.store, library: library, pause: .milliseconds(1))
        }

        /// Photos names neither these photos nor these albums; then a run and the check after it.
        func run(without photos: Set<AssetID>, albums: Set<CollectionID> = []) async throws -> ManagedAlbumCheck.Outcome {
            await analysis.reader.set(missingFromWholeRead: photos)
            await analysis.reader.set(missingFromFetchByID: photos)
            await library.setUnseen(photos: photos, albums: albums)
            _ = try await analysis.pipeline.run()
            return try await check.run(access: .full)
        }
    }

    /// Nothing at first, an hour later all but 14, among them the album's ten, then everything: the album is Albumist's as before, and
    /// "Rückgängig machen" takes all of it away.
    @Test func aListThatFillsAgainTakesNoPhotoFromAnAlbum() async throws {
        let phone = try await Phone(), photos = phone.analysis.photos
        #expect(try await phone.run(without: Set(photos), albums: [phone.album]).managedAlbums.count == 1)
        phone.analysis.clock.advance(3_600)
        _ = try await phone.run(without: Set(photos.prefix(14)))
        phone.analysis.clock.advance(3_600)
        await phone.analysis.reader.expireHistory()
        let outcome = try await phone.run(without: [])
        #expect(outcome.managedAlbums.first?.addedByAlbumist.count == 10)
        #expect(try await phone.analysis.store.overrides().isEmpty)
        let owned = Dictionary(uniqueKeysWithValues: outcome.managedAlbums.map { ($0.albumID, $0.addedByAlbumist) })
        #expect(UndoPlanner().undoPlan(for: phone.made, current: outcome.inventory, owned: owned).deletesCollections)
    }

    /// 20 other photos deleted yesterday, and today Photos names nothing for a moment: the album is not taken for deleted.
    @Test func nothingForAMomentADayAfterManyWereDeleted() async throws {
        let phone = try await Phone(), gone = Set(phone.analysis.photos.suffix(20))
        await phone.analysis.reader.set(assets: await phone.analysis.reader.assets.filter { !gone.contains($0.id) })
        await phone.library.userDeletesAssets(gone)
        _ = try await phone.analysis.pipeline.run()
        phone.analysis.clock.advance(25 * 3_600)
        _ = try await phone.run(without: Set(phone.analysis.photos), albums: [phone.album])
        phone.analysis.clock.advance(3_600)
        #expect(try await phone.run(without: []).managedAlbums.count == 1)
        #expect(try await phone.analysis.store.overrides().isEmpty)
    }

    /// Z643: the empty album goes with "Nur Erledigtes behalten", but Photos deletes it only later. That is no decision of the user.
    @Test func aLateDeletionOfTheEmptyAlbumIsNoDecision() async throws {
        let cut = try await InterruptionWaysOutTests().cutOffWithAnEmptyAlbum()
        await cut.app.library.setDeletionBehavior(.silentlyIgnored, times: 1)
        _ = try await cut.app.keep(cut.interrupted)
        await cut.app.library.userEdit { $0.remove(cut.rome) }
        _ = try await cut.app.check()
        #expect(try await cut.app.store.overrides().isEmpty)
    }

    /// An album the user emptied in Photos and deletes later was filled once: it is not suggested again (BEFUNDE Z672).
    @Test func anAlbumTheUserEmptiedAndDeletedIsADecision() async throws {
        let phone = try await Phone(), album = phone.album
        await phone.library.userEdit { inventory in
            guard var emptied = inventory[album] else { return }
            emptied.assetIDs = []
            inventory.upsert(emptied)
        }
        #expect(try await phone.check.run(access: .full).managedAlbums.map(\.lastKnownMembers) == [[]])
        await phone.library.userEdit { $0.remove(album) }
        #expect(try await phone.check.run(access: .full).managedAlbums.isEmpty)
        #expect(try await phone.analysis.store.overrides().contains { $0.decision == .doNotRecreateAlbum })
    }
}
