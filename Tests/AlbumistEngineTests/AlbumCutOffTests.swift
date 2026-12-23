import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// A173: the app ends in the middle of "Album entfernen" or "Rückgängig" and is deleted without having been opened again
/// (review of the rest, 22.12.2026). What the user puts back by hand is theirs, whatever the change had put in before.
@Suite("A173: cut off while photos leave an album")
struct AlbumCutOffTests {
    private typealias Album = ReinstallWorld.NewAlbum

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
        try await world.undoIfOffered(change)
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
        for change in [newer, change] { try await world.undoIfOffered(change) }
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
        try await world.undoIfOffered(change)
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
}
