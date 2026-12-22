import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistEngine
@testable import AlbumistStore
import AlbumistTestSupport

/// A173: cases the counter-test with built-in mistakes found untested, and those the reference cases name without a test
/// (sollwerte.md: a declined question, an app that dies while it takes back or fills an album of the user's).
@Suite("A173: what comes late, half, or in between")
struct AlbumMemoryGapTests {
    private typealias Album = ReinstallWorld.NewAlbum

    private func reinstall(_ world: ReinstallWorld) async throws {
        try await world.deleteApp()
        try await world.installAgain()
    }

    // MARK: Late

    /// One of two albums was missing when the change was taken back. Back again, it is not forgotten: what is left of the
    /// change stands in the history and can be taken back, also after another new installation.
    @Test(arguments: [false, true])
    func anAlbumMissingDuringTheUndoCanStillBeTakenBack(deletedInBetween: Bool) async throws {
        let world = try await ReinstallWorld()
        let change = try await world.make([Album("Rom", [1, 2, 3]), Album("Paris", [4, 5])])
        try await world.deleteApp()
        try await world.photosHides("Rom", true)
        try await world.installAgain()
        try await world.undo(change)
        #expect(try await world.history().isEmpty)
        try await world.photosHides("Rom", false)
        try await world.open()
        if deletedInBetween { try await reinstall(world) }
        #expect(try await world.albums() == ["Rom": [1, 2, 3]])
        #expect(try await world.ownAlbums() == ["Rom"])
        let rest = try #require(try await world.history().first)
        #expect(try await world.history().count == 1)
        #expect(rest.albums == ["Rom"] && rest.photos == 3)
        try await world.undo(rest.change)
        for _ in 0..<2 {
            #expect(try await world.albums().isEmpty)
            #expect(try await world.history().isEmpty)
            #expect(await world.memory.items.isEmpty)
            try await reinstall(world)
        }
    }

    /// Photos gave the album an id and made it; Albumist ended before it heard so, and was deleted.
    @Test func anAlbumPhotosMadeWhileTheAppEndedIsAlbumists() async throws {
        let world = try await ReinstallWorld()
        let change = try await world.makeInterrupted([Album("Rom", [1, 2, 3])], afterWrites: 0, at: .applied)
        #expect(try await world.albums() == ["Rom": []])
        try await reinstall(world)
        #expect(try await world.history().map(\.albums) == [["Rom"]])
        try await world.undo(change)
        #expect(try await world.albums().isEmpty)
        #expect(await world.memory.items.isEmpty)
    }

    /// The create of "Paris" got no answer, the user kept the change as it was, and the app is gone when "Paris" lands.
    @Test func anAlbumThatLandsAfterTheAppWasDeletedIsAlbumists() async throws {
        let world = try await ReinstallWorld()
        let rome = try await world.make([Album("Rom", [1, 2, 3])])
        var plan = try #require(try await world.store.plan(rome))
        plan.steps.append(PlanStep(id: "late", operation: .createAlbum(key: "paris", title: "Paris", parent: .topLevel), sourceID: AlbumistID("s"),
                                   state: .failed(reason: "no answer")))
        plan.record?.noteMaybeCreated("late-paris", key: "paris", at: Date())
        try await world.store.save(plan)
        try await world.open()
        try await world.deleteApp()
        await world.library.userEdit { $0.upsert(CollectionSnapshot(id: "late-paris", title: "Paris", kind: .userAlbum)) }
        try await world.installAgain()
        #expect(try await world.history().map(\.albums) == [["Paris", "Rom"]])
        #expect(try await world.ownAlbums() == ["Paris", "Rom"])
        try await world.undo(rome)
        #expect(try await world.albums().isEmpty)
    }

    /// "Paris" landed, was recorded, and the user filled it. The undo of its change leaves it to them, and nothing offers to
    /// take it back again: not the history, not "Album entfernen", not after a new installation.
    @Test func aLateAlbumTheUserFilledIsLeftToThem() async throws {
        let world = try await ReinstallWorld()
        let rome = try await worldWithALateAlbum(world, filledWith: [9])
        try await world.undo(rome)
        for _ in 0..<2 {
            try await world.open()
            try await world.open()
            #expect(try await world.albums() == ["Paris": [9]])
            #expect(try await world.history().isEmpty)
            let inventory = try await world.library.currentInventory()
            for record in try await world.store.managedAlbums() {
                #expect(ManagedAlbumTracker().removalPlan(for: record, current: inventory).steps.isEmpty)
            }
            // Decided once: a further look at the albums finds nothing new, and nothing is stored again.
            let again = try await ManagedAlbumCheck(store: world.store, library: world.photosApp, pause: .zero).run(access: .full)
            #expect(!again.foundChanges)
            // Remembered as an album Albumist made, and by no change any more.
            #expect(await world.memory.items.keys.compactMap { AlbumMemoryEntry.parts(of: $0) }.map(\.change) == [nil])
            try await reinstall(world)
        }
    }

    /// The same, and the user empties it before Albumist looks again: nothing of theirs is in it, so it can be taken back like
    /// any empty album Albumist made.
    @Test(arguments: [false, true])
    func aLateAlbumEmptyAgainCanBeTakenBack(isInstalledAgain: Bool) async throws {
        let world = try await ReinstallWorld()
        try await world.undo(try await worldWithALateAlbum(world, filledWith: [9]))
        try await world.userTakesOut([9], of: "Paris")
        if isInstalledAgain { try await reinstall(world) } else { try await world.open() }
        let rest = try #require(try await world.history().first)
        #expect(try await world.history().map(\.albums) == [["Paris"]])
        try await world.undo(rest.change)
        #expect(try await world.albums().isEmpty)
        try await world.open()
        #expect(try await world.history().isEmpty)
        #expect(await world.memory.items.isEmpty)
    }

    /// One undo deleted the late album and failed at another step, a second one did the rest: nobody waits for it any more.
    @Test func aLateAlbumDeletedByAnUndoThatFailedElsewhereIsNotAwaited() async throws {
        let world = try await ReinstallWorld()
        let rome = try await worldWithALateAlbum(world)
        let plan = try #require(try await world.store.plan(rome)), undo = try #require(try await world.undoPlan(rome))
        var first = undo, second = undo
        first.status = .completedWithErrors
        first.steps = undo.steps.map { step in
            var step = step
            let isLate = if case .deleteCollection("late-paris", _) = step.operation { true } else { false }
            step.state = isLate ? .succeeded(createdID: nil, verifiedAt: Date()) : .failed(reason: "Photos refused")
            return step
        }
        #expect(first.steps.count == 2)
        second.id = AlbumistID("second")
        second.status = .completed
        second.steps = first.steps.filter { if case .failed = $0.state { true } else { false } }
        #expect(AlbumMemory(plans: [plan, second], records: [], undone: [rome]).late(of: plan).map(\.collection) == ["late-paris"])
        #expect(AlbumMemory(plans: [plan, first, second], records: [], undone: [rome]).late(of: plan).isEmpty)
    }

    /// "Rom", and "Paris" of the same change, which landed late and is recorded as Albumist's.
    private func worldWithALateAlbum(_ world: ReinstallWorld, filledWith photos: [Int] = []) async throws -> AlbumistID {
        let rome = try await world.make([Album("Rom", [1, 2, 3])])
        var plan = try #require(try await world.store.plan(rome))
        plan.steps.append(PlanStep(id: "late", operation: .createAlbum(key: "paris", title: "Paris", parent: .topLevel), sourceID: AlbumistID("s"),
                                   state: .failed(reason: "no answer")))
        plan.record?.noteMaybeCreated("late-paris", key: "paris", at: Date())
        try await world.store.save(plan)
        await world.library.userEdit { $0.upsert(CollectionSnapshot(id: "late-paris", title: "Paris", kind: .userAlbum)) }
        try await world.open()
        #expect(try await world.ownAlbums() == ["Paris", "Rom"])
        if !photos.isEmpty { try await world.userAdds(photos, to: "Paris") }
        return rome
    }

    /// The album list lacks the album, Photos has it when asked for it alone (W3): it is back at once.
    @Test func anAlbumOnlyTheListLacksIsBackAtOnce() async throws {
        let world = try await ReinstallWorld()
        let change = try await world.make([Album("Rom", [1, 2, 3]), Album("Paris", [4, 5])])
        let rome = try await world.find("Rom")
        try await world.deleteApp()
        await world.photosApp.hideInTheList(rome, true)
        try await world.installAgain()
        #expect(try await world.store.memoryState().waiting.isEmpty)
        await world.photosApp.hideInTheList(rome, false)
        #expect(try await world.history().map(\.albums) == [["Paris", "Rom"]])
        try await world.undo(change)
        #expect(try await world.albums().isEmpty)
    }

    // MARK: In between

    /// A change finishes while the memory is brought back: its album record is not written over.
    @Test func aChangeThatFinishesMeanwhileKeepsItsRecord() async throws {
        let world = try await ReinstallWorld()
        let rome = try await world.make([Album("Rom", [1, 2, 3])])
        try await world.deleteApp()
        try await world.userMakes("Wien", [7])
        let vienna = try await world.find("Wien"), store = await world.store
        let record = ManagedAlbumState(albumID: vienna, sourceID: AlbumistID("s"), lastKnownTitle: "Wien", lastKnownParentID: nil,
                                       lastKnownMembers: [ReinstallWorld.photo(7)], addedByAlbumist: [ReinstallWorld.photo(7)], createdByAlbumist: true)
        await world.photosApp.atTheNextList { try? await store.replaceManagedAlbums([record]) }
        #expect(await world.keeper.recall(access: .full))
        #expect(Set(try await store.managedAlbums().map(\.albumID)) == [vienna, try await world.find("Rom")])
        #expect(try await world.history().map(\.change) == [rome])
    }

    /// The copy of the decisions brought the change back (`AlbumsAside`) before the memory did: it is not filled a second time.
    @Test func aChangeTheCopyBroughtBackIsNotFilledTwice() async throws {
        let world = try await ReinstallWorld()
        try await world.userMakes("Familie", [20, 21])
        let change = try await world.add([6, 7], to: "Familie")
        let plan = try #require(try await world.store.plan(change)), records = try await world.store.managedAlbums()
        try await world.photosHides("Familie", true)
        try await reinstall(world)
        #expect(try await world.store.memoryState().waiting.count == 1)
        try await world.store.save(plan)
        try await world.store.replaceManagedAlbums(records)
        try await world.photosHides("Familie", false)
        try await world.open()
        #expect(try await world.store.memoryState().waiting.isEmpty)
        #expect(try await world.store.plan(change)?.steps == plan.steps)
        try await world.undo(change)
        #expect(try await world.albums() == ["Familie": [20, 21]])
    }

    // MARK: Half

    /// "Don't Allow" in the question of iOS: the albums stay, the change stays in the history, and goes later.
    @Test func aDeclinedUndoCanBeDoneAfterAnotherInstallation() async throws {
        let world = try await ReinstallWorld()
        let change = try await world.make([Album("Rom", in: ["Reisen"], [1, 2, 3])])
        try await reinstall(world)
        await world.library.setDeletionBehavior(.declined, times: 1)
        try await world.undo(change)
        #expect(try await world.albums().keys.sorted() == ["Reisen/Rom"])
        let left = try await world.history().map(\.albums)
        try await reinstall(world)
        #expect(try await world.history().map(\.albums) == left)
        let row = try #require(try await world.history().first)
        try await world.undo(row.change)
        #expect(try await world.albums().isEmpty)
        #expect(try await world.folders().isEmpty)
    }

    /// The app dies during "Rückgängig" and is deleted: what is still there can be taken back, and nothing of the user's goes.
    @Test(arguments: [0, 1, 2], HidingLibrary.Death.allCases)
    func anUndoCutOffCanBeFinishedAfterANewInstallation(afterWrites: Int, death: HidingLibrary.Death) async throws {
        let world = try await ReinstallWorld()
        try await world.userMakes("Familie", [20, 21])
        let change = try await world.make([Album("Rom", in: ["Reisen"], [1, 2, 3]), Album("Paris", [4, 5])])
        let added = try await world.add([6, 7], to: "Familie")
        try await reinstall(world)
        try await world.undoInterrupted(change, afterWrites: afterWrites, at: death)
        try await reinstall(world)
        for row in try await world.history() where row.change != added { try await world.undo(row.change) }
        #expect(try await world.albums() == ["Familie": [6, 7, 20, 21]])
        try await world.undoInterrupted(added, afterWrites: 0, at: death)
        try await reinstall(world)
        for row in try await world.history() { try await world.undo(row.change) }
        #expect(try await world.albums() == ["Familie": [20, 21]])
        #expect(try await world.folders().isEmpty)
        #expect(try await world.history().isEmpty)
    }

    /// The app dies while it puts photos into an album of the user's: whose they are is not certain, so they stay (as without
    /// a new installation, P2-01), and the album does in any case.
    @Test(arguments: HidingLibrary.Death.allCases)
    func photosNobodyConfirmedStayInTheUsersAlbum(death: HidingLibrary.Death) async throws {
        let world = try await ReinstallWorld()
        try await world.userMakes("Familie", [20, 21])
        _ = try await world.addInterrupted([6, 7], to: "Familie", afterWrites: 0, at: death)
        let there = try await world.albums()
        try await reinstall(world)
        #expect(try await world.history().isEmpty)
        #expect(try await world.store.managedAlbums().isEmpty)
        #expect(try await world.albums() == there)
    }
}

// MARK: - Beside

extension AlbumMemoryGapTests {
    /// A folder found by its name after an interruption may be the user's: it is not remembered, so no undo deletes it.
    @Test func aFolderFoundByItsNameIsNotRemembered() async throws {
        let world = try await ReinstallWorld()
        let rome = try await world.make([Album("Rom", in: ["Reisen"], [1, 2, 3])])
        var plan = try #require(try await world.store.plan(rome))
        let folder = try await world.find("Reisen")
        plan.record?.adoptedKeys = Set(plan.resolvedKeys.filter { $0.value == folder }.keys)
        #expect(plan.record?.adoptedKeys.count == 1)
        try await world.store.save(plan)
        try await world.open()
        #expect(await world.memory.items.keys.sorted() == [AlbumMemoryEntry.account(rome, try await world.find("Reisen/Rom"))])
        try await reinstall(world)
        try await world.undo(rome)
        #expect(try await world.albums().isEmpty)
        #expect(try await world.folders() == ["Reisen"])
    }

    /// "Erneut versuchen" fills an album its first run made: it counts once toward the free albums, also when both are back.
    @Test func aRetryStillCountsWithItsFirstRun() async throws {
        let world = try await ReinstallWorld()
        let first = try await world.make([Album("Rom", [1, 2, 3])])
        let retry = try await world.add([4, 5], to: "Rom")
        let rome = try await world.find("Rom")
        var plan = try #require(try await world.store.plan(retry))
        plan.retries = first
        plan.albumsFromRetriedPlan = [rome]
        try await world.store.save(plan)
        try await world.open()
        try await reinstall(world)
        #expect(try await world.store.plan(first)?.freeAlbums(applied: true).albums == [rome.rawValue])
        #expect(try await world.store.plan(retry)?.freeAlbums(applied: true).albums.isEmpty == true)
        #expect(try await world.store.plan(retry)?.retries == first)
    }

    /// The user put Albumist's album into a folder of their own: it is still Albumist's, and only Albumist's folder goes along.
    @Test func anAlbumTheUserMovedIsStillAlbumists() async throws {
        let world = try await ReinstallWorld()
        let change = try await world.make([Album("Rom", in: ["Reisen"], [1, 2, 3])])
        try await world.userMakes("Oma", in: ["Privat"], [30])
        try await world.deleteApp()
        try await world.userMoves("Reisen/Rom", to: "Privat")
        try await world.installAgain()
        #expect(try await world.ownAlbums() == ["Privat/Rom"])
        try await world.undo(change)
        #expect(try await world.albums() == ["Privat/Oma": [30]])
        #expect(try await world.folders() == ["Privat"])
    }
}
