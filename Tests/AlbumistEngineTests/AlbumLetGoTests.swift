import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistStore
import AlbumistTestSupport

/// A173: albums Albumist let go of ("Album entfernen", an undo) before it was deleted and installed again. What is in them is
/// the user's from then on, whatever the change that made them had put in; and what was taken back is Albumist's again.
@Suite("A173: albums Albumist let go of")
struct AlbumLetGoTests {
    private typealias Album = ReinstallWorld.NewAlbum

    private func reinstall(_ world: ReinstallWorld) async throws {
        try await world.deleteApp()
        try await world.installAgain()
    }

    /// The user took a photo of Albumist's out (or deleted it) and put one of their own in, then "Album entfernen", then
    /// photos of the change back in by hand. "Rückgängig" of the change leaves the album as they filled it.
    @Test(arguments: [false, true], [false, true])
    func anAlbumRemovedIsTheUsersFromThenOn(isUsersAlbum: Bool, isPhotoDeleted: Bool) async throws {
        let world = try await ReinstallWorld()
        if isUsersAlbum { try await world.userMakes("Rom", [50]) }
        let paris = try await world.make([Album("Paris", [20, 21])] + (isUsersAlbum ? [] : [Album("Rom", Array(0..<10))]))
        let change = isUsersAlbum ? try await world.add(Array(0..<10), to: "Rom") : paris
        if !isUsersAlbum { try await world.userAdds([50], to: "Rom") }
        if isPhotoDeleted { try await world.userDeletesPhotos([9]) } else { try await world.userTakesOut([9], of: "Rom") }
        try await world.open()
        #expect(try await world.remove("Rom") != nil)
        #expect(try await world.albums()["Rom"] == [50])
        try await world.userTakesOut([50], of: "Rom")
        try await world.userAdds([3, 4], to: "Rom")
        for _ in 0..<2 {
            try await reinstall(world)
            #expect(try await world.ownAlbums() == ["Paris"])
            #expect(try await world.store.managedAlbums().count == 1)
        }
        if try await world.undoPlan(change) != nil { try await world.undo(change) }
        #expect(try await world.albums()["Rom"] == [3, 4])
    }

    /// The same when an undo of the change took its photos out, but not all of it could be undone: it stays in the history.
    @Test(arguments: [false, true])
    func anAlbumAnUndoLeftIsTheUsersAlsoWhenTheRestIsStillOpen(isInstalledAgain: Bool) async throws {
        let world = try await ReinstallWorld()
        let change = try await world.make([Album("Rom", Array(0..<10)), Album("Paris", [20, 21])])
        try await world.userAdds([50], to: "Rom")
        try await world.userTakesOut([9], of: "Rom")
        await world.library.setDeletionBehavior(.declined, times: 1)
        try await world.undo(change)
        #expect(try await world.albums() == ["Rom": [50], "Paris": [20, 21]])
        try await world.userTakesOut([50], of: "Rom")
        try await world.userAdds([3, 9], to: "Rom")
        if isInstalledAgain { try await reinstall(world) }
        #expect(try await world.history().map(\.albums) == [["Paris", "Rom"]])
        try await world.undo(change)
        #expect(try await world.albums() == ["Rom": [3, 9]])
    }

    /// The clock of the iPhone was set back between the change and "Album entfernen" (Fable, round 2, N1): the removal carries
    /// the earlier time and still came later.
    @Test(arguments: [-3600.0, 0], [false, true])
    func anAlbumRemovedWithTheClockSetBackIsTheUsers(clock: TimeInterval, isInstalledAgain: Bool) async throws {
        let world = try await ReinstallWorld()
        let change = try await world.make([Album("Rom", Array(0..<10)), Album("Paris", [20, 21])])
        try await world.userAdds([50], to: "Rom")
        try await world.userTakesOut([9], of: "Rom")
        await world.setClock(off: clock)
        let removal = try #require(try await world.remove("Rom"))
        #expect(try await world.store.plan(removal)?.letGo == [try await world.find("Rom"): [change]])
        try await world.userTakesOut([50], of: "Rom")
        try await world.userAdds([3, 4], to: "Rom")
        if isInstalledAgain { try await reinstall(world) }
        #expect(try await world.ownAlbums() == ["Paris"])
        try await world.undo(change)
        #expect(try await world.albums() == ["Rom": [3, 4]])
    }

    /// The last photos of Albumist's went with the undo of another change, right after the user took out those of the first one.
    @Test func anAlbumLetGoWithAnotherChangeIsTheUsers() async throws {
        let world = try await ReinstallWorld()
        let first = try await world.make([Album("Rom", [9]), Album("Paris", [20, 21])])
        let second = try await world.add([1, 2], to: "Rom")
        try await world.userTakesOut([9], of: "Rom")
        try await world.userAdds([50], to: "Rom")
        try await world.undo(second)
        #expect(try await world.albums()["Rom"] == [50])
        try await world.userTakesOut([50], of: "Rom")
        try await world.userAdds([9], to: "Rom")
        try await reinstall(world)
        try await world.undo(first)
        #expect(try await world.albums() == ["Rom": [9]])
    }

    /// Empty in the end, the album Albumist made still goes with the undo, as in the app that was never deleted.
    @Test(arguments: [false, true])
    func anEmptyAlbumLetGoStillGoesWithTheUndo(isInstalledAgain: Bool) async throws {
        let world = try await ReinstallWorld()
        let change = try await world.make([Album("Rom", Array(0..<10)), Album("Paris", [20, 21])])
        try await world.userAdds([50], to: "Rom")
        try await world.remove("Rom")
        try await world.userTakesOut([50], of: "Rom")
        if isInstalledAgain { try await reinstall(world) }
        try await world.undo(change)
        #expect(try await world.albums().isEmpty)
    }

    /// "Album entfernen" was taken back, so the photos are Albumist's again. The album is then missing for a while.
    @Test func aRemovalTakenBackIsNotRemembered() async throws {
        let world = try await ReinstallWorld()
        let change = try await world.make([Album("Rom", Array(0..<10)), Album("Paris", [20, 21])])
        try await world.userAdds([50], to: "Rom")
        try await world.undo(try #require(try await world.remove("Rom")))
        #expect(try await world.albums()["Rom"]?.count == 11)
        try await world.photosHides("Rom", true)
        for _ in 0..<2 { try await world.open() }
        try await world.photosHides("Rom", false)
        try await reinstall(world)
        #expect(try await world.history().map(\.albums) == [["Paris", "Rom"]])
        try await world.undo(change)
        #expect(try await world.albums() == ["Rom": [50]])
    }

    /// After "Album entfernen" a later change puts some of the photos in again: they are that one's alone, and its undo takes
    /// them out, whether Albumist was deleted in between or not, and whether the clock was set back in between or not (N1 of the
    /// second round: the later change then carries the earlier time).
    @Test(arguments: [-3600.0, 0], [false, true])
    func photosALaterChangePutInAgainAreThatOnes(clock: TimeInterval, isInstalledAgain: Bool) async throws {
        let world = try await ReinstallWorld()
        let older = try await world.make([Album("Rom", Array(0..<10))])
        try await world.userAdds([50], to: "Rom")
        try await world.remove("Rom")
        await world.setClock(off: clock)
        let newer = try await world.add([0, 1, 2], to: "Rom")
        if isInstalledAgain { try await reinstall(world) }
        #expect(try await world.undoPlan(older)?.steps.isEmpty != false)
        #expect(try await world.history().filter { $0.photos > 0 && $0.change != older }.map(\.change) == [newer])
        try await world.undo(newer)
        #expect(try await world.albums() == ["Rom": [50]])
    }

    /// An undo that could not do everything is no removal: its change still wants the photos a later one put in again, so they
    /// stay until both are taken back, whether Albumist was deleted in between or not.
    @Test(arguments: [false, true])
    func aChangeTakenBackInPartStillWantsItsPhotos(isInstalledAgain: Bool) async throws {
        let world = try await ReinstallWorld()
        let older = try await world.make([Album("Rom", Array(0..<10)), Album("Paris", [20, 21])])
        try await world.userAdds([50], to: "Rom")
        await world.library.setDeletionBehavior(.declined, times: 1)
        try await world.undo(older)
        #expect(try await world.albums() == ["Rom": [50], "Paris": [20, 21]])
        let newer = try await world.add([0, 1, 2], to: "Rom")
        if isInstalledAgain { try await reinstall(world) }
        #expect(try await world.undoPlan(newer)?.steps.isEmpty == true)
        try await world.undo(older)
        #expect(try await world.albums() == ["Rom": [0, 1, 2, 50]])
        try await world.undo(newer)
        #expect(try await world.albums() == ["Rom": [50]])
    }

    /// Photos put everything back when "Album entfernen" was taken back, but answered with an error (N2 of the second round): the
    /// photos are those of the first change again, and its undo takes them out.
    @Test(arguments: [false, true])
    func photosPutBackDespiteAnErrorAreAlbumistsAgain(isInstalledAgain: Bool) async throws {
        let world = try await ReinstallWorld()
        let change = try await world.make([Album("Rom", Array(0..<10)), Album("Paris", [20, 21])])
        try await world.userAdds([50], to: "Rom")
        let removal = try #require(try await world.remove("Rom"))
        await world.library.setFailAfterWrites(0, afterApplying: true)
        try await world.undo(removal)
        await world.library.setFailAfterWrites(nil)
        #expect(try await world.store.reverts(of: removal).map(\.status) == [.completedWithErrors])
        #expect(try await world.albums()["Rom"]?.count == 11)
        if isInstalledAgain { try await reinstall(world) }
        try await world.undo(change)
        #expect(try await world.albums() == ["Rom": [50]])
    }

    /// The app ends right after Photos took the photos out for "Album entfernen", and is deleted without having been opened again
    /// (N3 of the second round).
    @Test(arguments: [false, true])
    func anAlbumRemovedRightBeforeTheAppEndedIsTheUsers(isInstalledAgain: Bool) async throws {
        let world = try await ReinstallWorld()
        let change = try await world.make([Album("Rom", Array(0..<10)), Album("Paris", [20, 21])])
        try await world.userAdds([50], to: "Rom")
        try await world.userTakesOut([9], of: "Rom")
        try await world.open()
        try await world.removeInterrupted("Rom")
        #expect(try await world.albums()["Rom"] == [50])
        if !isInstalledAgain { try await world.open() }
        try await world.userTakesOut([50], of: "Rom")
        try await world.userAdds([3, 4], to: "Rom")
        if isInstalledAgain { try await reinstall(world) }
        try await world.undo(change)
        #expect(try await world.albums() == ["Rom": [3, 4]])
    }

    /// Removed twice, the second time with the clock set back: what stood for the album by then is let go of as well.
    @Test func anAlbumRemovedTwiceWithTheClockSetBackIsTheUsers() async throws {
        let world = try await ReinstallWorld()
        _ = try await world.make([Album("Rom", Array(0..<10))])
        try await world.userAdds([50], to: "Rom")
        try await world.remove("Rom")
        await world.setClock(off: -3600)
        let newer = try await world.add([11, 12], to: "Rom")
        try await world.userTakesOut([12], of: "Rom")
        await world.setClock(off: -7200)
        try await world.remove("Rom")
        try await world.userAdds([12], to: "Rom")
        try await reinstall(world)
        #expect(try await world.ownAlbums().isEmpty)
        if try await world.undoPlan(newer) != nil { try await world.undo(newer) }
        #expect(try await world.albums() == ["Rom": [12, 50]])
    }

    /// Should the records hold a photo that no change names any more after "Album entfernen", the memory keeps it all the same.
    @Test func aPhotoNoChangeNamesAnyMoreIsNotForgotten() async throws {
        let world = try await ReinstallWorld()
        let change = try await world.make([Album("Rom", [0, 1])])
        try await world.userAdds([50], to: "Rom")
        let removal = try #require(try await world.remove("Rom")), rome = try await world.find("Rom"), photo = ReinstallWorld.photo(0)
        let plans = try await world.store.plans([change, removal])
        let record = ManagedAlbumState(albumID: rome, sourceID: AlbumistID("s"), lastKnownTitle: "Rom", lastKnownParentID: nil, lastKnownMembers: [photo],
                                       addedByAlbumist: [photo], createdByAlbumist: true)
        let unnamed = AlbumMemory(plans: plans, records: [record], undone: []).unnamed(besides: plans)
        #expect(unnamed.map { $0.added.matching([photo], in: rome) } == [[photo]])
    }

    /// Photos refused to take "Album entfernen" back: it still holds, and what the user puts in later is theirs.
    @Test(arguments: [false, true])
    func aRemovalThatCouldNotBeTakenBackStillHolds(isInstalledAgain: Bool) async throws {
        let world = try await ReinstallWorld()
        let change = try await world.make([Album("Rom", Array(0..<10)), Album("Paris", [20, 21])])
        try await world.userAdds([50], to: "Rom")
        try await world.userTakesOut([9], of: "Rom")
        let removal = try #require(try await world.remove("Rom"))
        await world.library.setFailAfterWrites(0)
        try await world.undo(removal)
        await world.library.setFailAfterWrites(nil)
        #expect(try await world.albums()["Rom"] == [50])
        try await world.userAdds([3, 9], to: "Rom")
        if isInstalledAgain { try await reinstall(world) }
        try await world.undo(change)
        #expect(try await world.albums() == ["Rom": [3, 9, 50]])
    }

    /// Albumist put photos in again after "Album entfernen", and then Photos does not show the album for a while. Also when the
    /// clock was set back in between, so that the later change carries the earlier time.
    @Test(arguments: [-3600.0, 0])
    func anAlbumFilledAgainIsNotForgottenWhileItIsMissing(clock: TimeInterval) async throws {
        let world = try await ReinstallWorld()
        _ = try await world.make([Album("Rom", Array(0..<10))])
        try await world.userAdds([50], to: "Rom")
        try await world.remove("Rom")
        await world.setClock(off: clock)
        let newer = try await world.add([11, 12], to: "Rom")
        try await world.photosHides("Rom", true)
        for _ in 0..<2 { try await world.open() }
        try await world.photosHides("Rom", false)
        try await reinstall(world)
        try await world.undo(newer)
        #expect(try await world.albums() == ["Rom": [50]])
    }

    /// The undo of "Album entfernen" made the album anew, so no change stands for it. Removed once more, with a photo of the
    /// user's in it, it is theirs.
    @Test func anAlbumMadeAnewAndRemovedAgainIsTheUsers() async throws {
        let world = try await ReinstallWorld()
        _ = try await world.make([Album("Rom", [1, 2, 3])])
        try await world.undo(try #require(try await world.remove("Rom")))
        try await world.userAdds([50], to: "Rom")
        try await world.userTakesOut([1], of: "Rom")
        #expect(try await world.remove("Rom") != nil)
        #expect(try await world.albums() == ["Rom": [50]])
        try await world.userAdds([1, 2], to: "Rom")
        for _ in 0..<2 {
            #expect(try await world.ownAlbums().isEmpty)
            #expect(try await world.store.managedAlbums().isEmpty)
            try await reinstall(world)
        }
    }

    /// The album list is stored twice for one change (the app ended in between): what it let go of stays known.
    @Test func resultsStoredASecondTimeKeepWhatWasLetGo() async throws {
        let world = try await ReinstallWorld()
        let change = try await world.make([Album("Rom", [1, 2])])
        try await world.userAdds([50], to: "Rom")
        let rome = try await world.find("Rom"), removal = try #require(try await world.remove("Rom"))
        var plan = try #require(try await world.store.plan(removal))
        #expect(plan.letGo == [rome: [change]])
        plan.letGo = nil
        try await world.store.finalize(plan, managedAlbums: try await world.store.managedAlbums(), values: [:])
        #expect(try await world.store.plan(removal)?.letGo == [rome: [change]])
    }

    // MARK: Cut off

    /// The app ends right after Photos took the photos out, before the results are stored, and is deleted without having been
    /// opened again (review of the rest, 22.12.2026): what the user puts back by hand is theirs, before the new installation or
    /// after it, also when the clock was set back in between.
    @Test(arguments: [false, true], [(false, 0.0), (true, 0), (false, -7200), (true, -7200)])
    func aRemovalCutOffLeavesTheAlbumToTheUser(isUsersAlbum: Bool, back: (isInstalledFirst: Bool, clock: TimeInterval)) async throws {
        let world = try await ReinstallWorld()
        if isUsersAlbum { try await world.userMakes("Rom", [50]) }
        let paris = try await world.make([Album("Paris", [20, 21])] + (isUsersAlbum ? [] : [Album("Rom", [1, 2, 3])]))
        let change = isUsersAlbum ? try await world.add([1, 2, 3], to: "Rom") : paris
        if !isUsersAlbum { try await world.userAdds([50], to: "Rom") }
        try await world.open()
        await world.setClock(off: back.clock)
        try await world.removeInterrupted("Rom")
        try await world.deleteApp()
        if !back.isInstalledFirst { try await world.userAdds([2], to: "Rom") }
        try await world.installAgain()
        if back.isInstalledFirst { try await world.userAdds([2], to: "Rom") }
        try await world.open()
        #expect(try await world.remove("Rom") == nil)
        if try await world.undoPlan(change) != nil { try await world.undo(change) }
        #expect(try await world.albums()["Rom"] == [2, 50])
    }

    /// The same for the second "Album entfernen" of an album, which a later change had put a photo in again.
    @Test(arguments: [false, true], [-7200.0, 0])
    func aSecondRemovalCutOffLeavesTheAlbumToTheUser(isInstalledFirst: Bool, clock: TimeInterval) async throws {
        let world = try await ReinstallWorld()
        let change = try await world.make([Album("Rom", Array(0..<8)), Album("Paris", [20, 21])])
        try await world.userAdds([50], to: "Rom")
        try await world.remove("Rom")
        let newer = try await world.add([8], to: "Rom")
        await world.setClock(off: clock)
        try await world.removeInterrupted("Rom")
        try await world.deleteApp()
        if !isInstalledFirst { try await world.userAdds([3, 8], to: "Rom") }
        try await world.installAgain()
        if isInstalledFirst { try await world.userAdds([3, 8], to: "Rom") }
        try await world.open()
        #expect(try await world.remove("Rom") == nil)
        for change in [newer, change] where try await world.undoPlan(change) != nil { try await world.undo(change) }
        #expect(try await world.albums() == ["Rom": [3, 8, 50]])
    }

    /// The same for "Rückgängig" that was cut off: what it had taken out already is not taken out a second time.
    @Test(arguments: [false, true], [false, true])
    func anUndoCutOffLeavesTheAlbumToTheUser(isUsersAlbum: Bool, isInstalledFirst: Bool) async throws {
        let world = try await ReinstallWorld()
        if isUsersAlbum { try await world.userMakes("Rom", [50]) }
        let paris = try await world.make([Album("Paris", [20, 21])] + (isUsersAlbum ? [] : [Album("Rom", [1, 2, 3])]))
        let change = isUsersAlbum ? try await world.add([1, 2, 3], to: "Rom") : paris
        if !isUsersAlbum { try await world.userAdds([50], to: "Rom") }
        try await world.open()
        try await world.undoInterrupted(change, afterWrites: 1)
        #expect(try await world.albums()["Rom"] == [50])
        try await world.deleteApp()
        if !isInstalledFirst { try await world.userAdds([2], to: "Rom") }
        try await world.installAgain()
        if isInstalledFirst { try await world.userAdds([2], to: "Rom") }
        try await world.open()
        #expect(try await world.remove("Rom") == nil)
        if try await world.undoPlan(change) != nil { try await world.undo(change) }
        #expect(try await world.albums() == (isUsersAlbum ? ["Rom": [2, 50], "Paris": [20, 21]] : ["Rom": [2, 50]]))
    }

    /// An album "Rückgängig" was to delete and kept, because the user had put a photo in meanwhile: what left it is noted on the step
    /// of the deletion, and counts as taken out, too, but not while Photos has not confirmed it.
    @Test(arguments: [false, true])
    func anAlbumKeptInsteadOfDeletedIsLetGo(isConfirmed: Bool) async throws {
        let rome = CollectionID("album-1"), photos: [AssetID] = [ReinstallWorld.photo(1), ReinstallWorld.photo(2)]
        var undo = ChangePlan(id: AlbumistID("undo"), createdAt: Date(), confirmedAt: Date(), status: .running, baseline: [:],
                              baselineCollectionIDs: [], steps: [PlanStep(id: "delete", operation: .deleteCollection(rome, title: "Rom"), sourceID: nil)],
                              conflicts: [], notes: [], resolvedKeys: [:])
        undo.record = ExecutionRecord()
        undo.record?.begin("delete", photos)
        if isConfirmed { undo.record?.settle("delete", photos) }
        #expect(undo.takenOut == (isConfirmed ? [rome: Set(photos)] : [:]))
        let record = ManagedAlbumState(albumID: rome, sourceID: AlbumistID("suggestion"), lastKnownTitle: "Rom", lastKnownParentID: nil,
                                       lastKnownMembers: Set(photos), addedByAlbumist: Set(photos), createdByAlbumist: true)
        let unnamed = AlbumMemory(plans: [undo], records: [record], undone: []).unnamed(besides: [undo])
        #expect(unnamed.map { $0.added.matching(Set(photos), in: rome) } == (isConfirmed ? [] : [Set(photos)]))
        undo.steps[0].state = .succeeded(createdID: nil, verifiedAt: Date())
        #expect(undo.takenOut.isEmpty)
    }

    // MARK: Late

    /// Photos made the folder only after Albumist was deleted: it still goes with the undo of its change.
    @Test(arguments: [false, true])
    func aFolderThatLandsLateGoesWithTheUndo(isDeletedBefore: Bool) async throws {
        let world = try await ReinstallWorld()
        let change = try await world.make([Album("Rom", [1, 2, 3])])
        var plan = try #require(try await world.store.plan(change))
        plan.steps.append(PlanStep(id: "late", operation: .createFolder(key: "reisen", title: "Reisen", parent: .topLevel), sourceID: AlbumistID("s"),
                                   state: .failed(reason: "no answer")))
        plan.record?.noteMaybeCreated("late-folder", key: "reisen", at: Date())
        try await world.store.save(plan)
        try await world.open()
        if isDeletedBefore { try await world.deleteApp() }
        await world.library.userEdit { $0.upsert(CollectionSnapshot(id: "late-folder", title: "Reisen", kind: .folder)) }
        if isDeletedBefore { try await world.installAgain() } else { try await world.open() }
        try await world.undo(change)
        #expect(try await world.albums().isEmpty)
        #expect(try await world.folders().isEmpty)
    }
}
