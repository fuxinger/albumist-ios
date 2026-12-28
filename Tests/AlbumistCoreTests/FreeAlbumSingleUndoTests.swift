import AlbumistTestSupport
import Foundation
import Testing
@testable import AlbumistCore

/// "Rückgängig machen" on one album (`ManagedAlbumTracker.removalPlan`) takes back no plan, so its free album stayed used although the
/// album was gone; over the history it came back (BEFUNDE Z641). Here the count follows the steps of `AppModel.settleFreeAlbums`.
@Suite("Free albums after Rückgängig on one album (Z641)")
struct FreeAlbumSingleUndoTests {
    typealias Base = TwoPlansOneAlbumTests

    final class App {
        let world: Base.World
        var ledger = FreeAlbumLedger()

        init(_ library: InMemoryPhotoLibrary) { world = Base.World(library: library) }

        /// As `AppModel.settleFreeAlbums`, twice: a crash runs it again.
        @discardableResult
        func run(_ plan: ChangePlan) async throws -> ChangePlan {
            let before = world.states, done = try await world.run(plan), inventory = try await world.library.currentInventory()
            for _ in 0..<2 {
                if done.reverts == nil {
                    ledger.record(plan: done.id, use: done.freeAlbums(applied: true))
                } else if done.status == .completed, let executed = world.plans.first(where: { $0.id == done.reverts }) {
                    ledger.giveBack(plan: executed.id, albums: executed.freeAlbumUse(applied: true))
                }
                if let original = done.reverts { ledger.takeAgain(done, undoing: original) }
                ledger.letGo(of: ManagedAlbumTracker().ended(by: done, in: before, inventory: inventory), by: done.id)
            }
            // The keychain's copy and the settings': one stored and read again, the other as before the letting go.
            let stored = try JSONDecoder().decode(FreeAlbumLedger.self, from: JSONEncoder().encode(ledger))
            #expect(stored == ledger && stored.merged(with: ledger) == ledger)
            return done
        }

        func make(_ proposals: [ConfirmedProposal]) async throws -> ChangePlan {
            let planner = OrganizationPlanner(rootFolderTitle: "", chunkSize: 50)
            return try await run(planner.makePlan(from: proposals, inventory: try await world.library.currentInventory()))
        }

        func removal(of title: String) async throws -> ChangePlan {
            let state = try #require(world.states.first { $0.lastKnownTitle == title })
            return ManagedAlbumTracker().removalPlan(for: state, current: try await world.library.currentInventory())
        }

        func album(_ title: String) async throws -> CollectionID? { try await world.library.currentInventory().albums.first { $0.title == title }?.id }
    }

    let base = Base()

    @Test func theAlbumGivesItsPlaceBack() async throws {
        let app = App(InMemoryPhotoLibrary(assets: base.allAssets))
        let made = try await app.make([base.newAlbum("r", "Rom", ids("a", 0..<10)), base.newAlbum("w", "Wien", ids("a", 10..<20))])
        #expect(app.ledger.used == 2)
        try await app.run(app.removal(of: "Rom"))
        #expect(try await app.album("Rom") == nil)
        #expect(app.ledger.used == 1)
        // The first change counted once more after a crash, or taken back over the history: "Rom" is not given back twice.
        #expect(!app.ledger.record(plan: made.id, use: made.freeAlbums(applied: true)) && app.ledger.used == 1)
        try await app.run(app.world.undoPlan(made))
        #expect(app.ledger.used == 0)
    }

    /// Taken back, the album is there again and counts again: nobody gets albums for nothing that way.
    @Test func takenBackItCountsAgain() async throws {
        let app = App(InMemoryPhotoLibrary(assets: base.allAssets))
        _ = try await app.make([base.newAlbum("r", "Rom", ids("a", 0..<10))])
        for _ in 0..<2 {
            let removal = try await app.run(app.removal(of: "Rom"))
            #expect(app.ledger.used == 0)
            try await app.run(app.world.undoPlan(removal))
            let back = try #require(try await app.album("Rom"))
            #expect(app.ledger.used == 1)
            let more = base.extend("r", back, ids("a", 0..<12))
            #expect(app.ledger.cost(of: FreeAlbumUse(albums: [back.rawValue])) == 0)
            _ = try await app.make([more])
            #expect(app.ledger.used == 1)
        }
    }

    /// The user's own album that Albumist added to stays; without Albumist's photos it costs nothing, and counts once added to again.
    @Test func theUsersOwnAlbumStays() async throws {
        let app = App(InMemoryPhotoLibrary(assets: base.allAssets, collections: [CollectionSnapshot(id: "mine", title: "Rom", assetIDs: ids("a", 50..<53))]))
        _ = try await app.make([base.extend("r", "mine", ids("a", 0..<10))])
        #expect(app.ledger.used == 1)
        let removal = try await app.run(app.removal(of: "Rom"))
        #expect(try await app.world.members("mine") == ids("a", 50..<53))
        #expect(app.ledger.used == 0)
        _ = try await app.make([base.extend("r", "mine", ids("a", 0..<4))])
        #expect(app.ledger.used == 1)
        // The removal settled once more after a later change: that one's album stays counted.
        app.ledger.letGo(of: ["mine"], by: removal.id)
        #expect(app.ledger.used == 1)
    }

    /// Two changes filled the album: letting go of it alone gives back its one place, both changes taken back later no second one.
    @Test func anAlbumOfTwoChanges() async throws {
        let app = App(InMemoryPhotoLibrary(assets: base.allAssets))
        let first = try await app.make([base.newAlbum("r", "Rom", ids("a", 0..<10)), base.newAlbum("w", "Wien", ids("a", 10..<20))])
        let rome = try #require(try await app.album("Rom"))
        let second = try await app.make([base.extend("s", rome, ids("a", 0..<15))])
        #expect(app.ledger.used == 2)
        try await app.run(app.removal(of: "Rom"))
        #expect(app.ledger.used == 1)
        app.ledger.giveBack(plan: second.id, albums: 1)
        #expect(app.ledger.used == 1)
        app.ledger.giveBack(plan: first.id, albums: 2)
        #expect(app.ledger.used == 0)
    }

    /// "Nicht erlauben" in iOS's question: the album is there, and so is its place in the count.
    @Test func declinedNothingIsGivenBack() async throws {
        let library = InMemoryPhotoLibrary(assets: base.allAssets), app = App(library)
        _ = try await app.make([base.newAlbum("r", "Rom", ids("a", 0..<10))])
        await library.setDeletionBehavior(.declined, times: 1)
        try await app.run(app.removal(of: "Rom"))
        #expect(try await app.album("Rom") != nil)
        #expect(app.ledger.used == 1)
    }

    /// The copy that missed the letting go (the app ended between its two writes) does not bring the place's use back, and a copy an
    /// older build wrote reads as before.
    @Test func neitherCopyBringsItBack() async throws {
        let app = App(InMemoryPhotoLibrary(assets: base.allAssets))
        let made = try await app.make([base.newAlbum("r", "Rom", ids("a", 0..<10))]), before = app.ledger
        try await app.run(app.removal(of: "Rom"))
        #expect(app.ledger.merged(with: before).used == 0 && before.merged(with: app.ledger).used == 0)
        let old = try JSONDecoder().decode(FreeAlbumLedger.self, from: JSONEncoder().encode(before))
        #expect(old == before && old.used == 1 && !old.letsGo(made.id))
    }
}
