import Foundation
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport
import Testing

/// Z644: "Rückgängig machen" on one album takes the folder along that Albumist made and that is empty then, as taking back the whole
/// change does (E30-23), and photos the user brings back from "Zuletzt gelöscht" are Albumist's again. Written from `sollwerte.md`
/// (A250, 3.1 to 3.33); the names say the case.
@Suite("Z644: taking back one album")
struct SingleUndoFolderTests {
    typealias NewAlbum = ReinstallWorld.NewAlbum
    typealias Line = ReinstallReferenceTests.Line
    let reference = ReinstallReferenceTests()
    static let rome = NewAlbum("Rom", in: ["Reisen", "Italien"], Array(0..<10))
    static let florence = NewAlbum("Florenz", in: ["Reisen", "Italien"], Array(10..<20))

    func check(_ world: ReinstallWorld, _ albums: [String: Set<Int>], folders: Set<String>, _ moment: String,
               sourceLocation: SourceLocation = #_sourceLocation) async throws {
        try await reference.checkPhotos(world, albums: albums, folders: folders, moment, sourceLocation: sourceLocation)
    }

    @Test("3.1, 3.18, 3.19: the folders go with their last album and come back with it, and all of it goes once more")
    func theFoldersGoAndComeBack() async throws {
        let world = try await ReinstallWorld()
        let trip = try await world.make([Self.rome])
        var removal = try #require(try await world.remove("Reisen/Italien/Rom"))
        try await check(world, [:], folders: [], "taken back")
        #expect(try await world.undoPlan(trip)?.steps.isEmpty == true, "nothing left of the change")
        for round in 0..<3 {
            try await world.undo(removal)
            try await check(world, ["Reisen/Italien/Rom": Set(0..<10)], folders: ["Reisen", "Reisen/Italien"], "back \(round)")
            #expect(try await world.ownAlbums() == ["Reisen/Italien/Rom"])
            removal = try #require(try await world.remove("Reisen/Italien/Rom"))
            try await check(world, [:], folders: [], "gone again \(round)")
        }
    }

    @Test("3.2, 3.4, 3.17, 3.20: what another album is in stays")
    func aFolderInUseStays() async throws {
        let world = try await ReinstallWorld()
        let trip = try await world.make([Self.rome, Self.florence, NewAlbum("Madrid", in: ["Reisen", "Spanien"], Array(20..<30))])
        let removal = try #require(try await world.remove("Reisen/Italien/Rom"))
        var left: [String: Set<Int>] = ["Reisen/Italien/Florenz": Set(10..<20), "Reisen/Spanien/Madrid": Set(20..<30)]
        try await check(world, left, folders: ["Reisen", "Reisen/Italien", "Reisen/Spanien"], "Rom taken back")
        // Back into the folder that is there, no second one.
        try await world.undo(removal)
        left["Reisen/Italien/Rom"] = Set(0..<10)
        try await check(world, left, folders: ["Reisen", "Reisen/Italien", "Reisen/Spanien"], "Rom back")
        try await world.remove("Reisen/Italien/Rom")
        try await world.remove("Reisen/Italien/Florenz")
        try await check(world, ["Reisen/Spanien/Madrid": Set(20..<30)], folders: ["Reisen", "Reisen/Spanien"], "Italien is empty")
        try await world.undo(trip)
        try await check(world, [:], folders: [], "all taken back")
    }

    @Test("3.3: a folder an earlier change made, which was taken back since")
    func aFolderOfAnotherChange() async throws {
        let world = try await ReinstallWorld()
        let first = try await world.make([Self.rome])
        _ = try await world.make([Self.florence])
        try await world.undo(first)
        try await check(world, ["Reisen/Italien/Florenz": Set(10..<20)], folders: ["Reisen", "Reisen/Italien"], "Rom taken back")
        try await world.remove("Reisen/Italien/Florenz")
        try await check(world, [:], folders: [], "Florenz taken back")
    }

    @Test("3.5, 3.6: something of the user's in it keeps it, also an empty album or folder", arguments: ["album", "folder"])
    func somethingOfTheUsersKeepsIt(kind: String) async throws {
        let world = try await ReinstallWorld()
        _ = try await world.make([Self.rome])
        if kind == "album" {
            try await world.userMakes("Oma", in: ["Reisen", "Italien"], [])
        } else {
            _ = try await world.library.createFolder(title: "Oma", parent: try await world.find("Reisen/Italien"))
        }
        try await world.remove("Reisen/Italien/Rom")
        let path = "Reisen/Italien/Oma"
        try await check(world, kind == "album" ? [path: []] : [:], folders: Set(["Reisen", "Reisen/Italien"] + (kind == "album" ? [] : [path])), kind)
    }

    @Test("3.8, 3.9: the user's own folders stay, also empty", arguments: [1, 2])
    func theUsersFoldersStay(count: Int) async throws {
        let world = try await ReinstallWorld()
        let own = Array(["Reisen", "Italien"].prefix(count))
        try await world.userMakes("Vorher", in: own, [])
        try await world.userDeletes((own + ["Vorher"]).joined(separator: "/"))
        _ = try await world.make([Self.rome])
        try await world.remove("Reisen/Italien/Rom")
        try await check(world, [:], folders: count == 1 ? ["Reisen"] : ["Reisen", "Reisen/Italien"], "\(count) of the user's")
    }

    @Test("3.10 to 3.12: renamed or moved by the user")
    func renamedOrMoved() async throws {
        var world = try await ReinstallWorld()
        _ = try await world.make([Self.rome])
        try await world.userRenames("Reisen/Italien", to: "Unser Italien")
        let removal = try #require(try await world.remove("Reisen/Unser Italien/Rom"))
        try await check(world, [:], folders: [], "renamed")
        try await world.undo(removal)
        try await check(world, ["Reisen/Unser Italien/Rom": Set(0..<10)], folders: ["Reisen", "Reisen/Unser Italien"], "back under the names it had")

        world = try await ReinstallWorld()
        _ = try await world.make([Self.rome])
        _ = try await world.library.createFolder(title: "Meine", parent: nil)
        try await world.userMoves("Reisen/Italien/Rom", to: "Meine")
        try await world.remove("Meine/Rom")
        try await check(world, [:], folders: ["Meine"], "the album moved")

        world = try await ReinstallWorld()
        _ = try await world.make([Self.rome])
        _ = try await world.library.createFolder(title: "Meine", parent: nil)
        try await world.userMoves("Reisen/Italien", to: "Meine")
        try await world.remove("Meine/Italien/Rom")
        try await check(world, [:], folders: ["Reisen", "Meine"], "the folder moved")
    }

    @Test("3.13, 3.14: the album stays, with its folders")
    func theAlbumStays() async throws {
        let world = try await ReinstallWorld()
        let trip = try await world.make([Self.rome])
        await world.library.setDeletionBehavior(.declined, times: 1)
        try await world.remove("Reisen/Italien/Rom")
        try await check(world, ["Reisen/Italien/Rom": Set(0..<10)], folders: ["Reisen", "Reisen/Italien"], "Nicht erlauben")
        #expect(try await world.history().last == ReinstallWorld.Row(change: trip, albums: ["Rom"], photos: 10))
        try await world.userAdds([50], to: "Reisen/Italien/Rom")
        try await world.remove("Reisen/Italien/Rom")
        try await check(world, ["Reisen/Italien/Rom": [50]], folders: ["Reisen", "Reisen/Italien"], "a photo of the user's")
    }

    @Test("3.21, 3.23: back into a folder of that name the user made since, without the photos deleted since")
    func backIntoTheUsersFolder() async throws {
        let world = try await ReinstallWorld()
        _ = try await world.make([Self.rome])
        let removal = try #require(try await world.remove("Reisen/Italien/Rom"))
        try await world.userMakes("Oma", in: ["Reisen"], [60])
        try await world.userDeletesPhotos([3])
        try await world.undo(removal)
        let photos = Set(0..<10).subtracting([3])
        try await check(world, ["Reisen/Italien/Rom": photos, "Reisen/Oma": [60]], folders: ["Reisen", "Reisen/Italien"], "back")
        try await world.userDeletes("Reisen/Oma")
        try await world.remove("Reisen/Italien/Rom")
        try await check(world, [:], folders: ["Reisen"], "the user's folder stays")
    }

    // MARK: Photos from "Zuletzt gelöscht"

    @Test("3.30, 3.32: deleted from the library and brought back, into the album: Albumist's again", arguments: [[3], Array(0..<10)])
    func broughtBackIntoTheAlbum(photos: [Int]) async throws {
        let world = try await ReinstallWorld()
        let trip = try await world.make([Self.rome])
        for round in 0..<2 {
            try await world.userDeletesPhotos(photos)
            for _ in 0..<2 { try await world.open() }
            #expect(try await world.albums() == ["Reisen/Italien/Rom": Set(0..<10).subtracting(photos)], "\(round)")
            #expect(try await world.store.overrides().isEmpty, "the user took none out of the album")
            #expect(try await world.store.managedAlbums().allSatisfy { $0.emptiedByUser == nil })
            try await world.userBringsBack(photos, to: "Reisen/Italien/Rom")
            for _ in 0..<2 { try await world.open() }
            try await reference.checkAlbumist(world, history: [Line(trip, ["Rom"], 10)], own: ["Reisen/Italien/Rom"], "back \(round)")
        }
        try await world.undo(trip)
        try await reference.checkClean(world, "taken back")
    }

    @Test("3.31, 3.33, 3.G1 to 3.G3: back only in the library, gone for good, taken out of the album, or never Albumist's")
    func theOtherWays() async throws {
        let world = try await ReinstallWorld()
        let trip = try await world.make([Self.rome]), path = "Reisen/Italien/Rom"
        try await world.userAdds([50], to: path)
        try await world.userTakesOut([1, 2], of: path)
        try await world.open()
        try await world.userDeletesPhotos([2, 3, 4, 5, 50])
        try await world.open()
        #expect(try await world.store.overrides().count == 2)
        // Taken out of the album before it was deleted: it stays taken out.
        try await world.userBringsBack([2, 3])
        try await world.userBringsBack([4, 50], to: path)
        try await world.open()
        #expect(try await world.albums() == [path: [0, 4, 6, 7, 8, 9, 50]], "nothing is put in by itself")
        #expect(try await Set(world.store.overrides().map(\.scope)) == Set(try await [1, 2].asyncMap {
            UserOverride.Scope.assetInAlbum(ReinstallWorld.photo($0), try await world.find(path))
        }))
        // Put in by hand now, they are the user's.
        try await world.userAdds([1, 3], to: path)
        try await world.open()
        try await world.undo(trip)
        try await check(world, [path: [1, 3, 50]], folders: ["Reisen", "Reisen/Italien"], "taken back")
    }

    /// Albumist still has the photo stored: until it is certain that it is gone, the album keeps it (Z632), and then it was deleted.
    @Test func firstUnseenThenGone() async throws {
        let world = try await ReinstallWorld()
        let trip = try await world.make([Self.rome])
        try await world.store.upsertAssets((0..<10).map { AssetSnapshot(id: ReinstallWorld.photo($0), creationDate: Date(timeIntervalSince1970: 0)) })
        try await world.userDeletesPhotos([3])
        try await world.open()
        #expect(try await world.store.managedAlbums().first?.lastKnownMembers.count == 10)
        try await world.store.removeAssets([ReinstallWorld.photo(3)])
        try await world.open()
        #expect(try await world.store.managedAlbums().first?.addedByAlbumist.count == 9)
        try await world.userBringsBack([3], to: "Reisen/Italien/Rom")
        try await world.open()
        try await world.undo(trip)
        try await reference.checkClean(world, "taken back")
    }
}

private extension Array where Element: Sendable {
    func asyncMap<T>(_ transform: (Element) async throws -> T) async throws -> [T] {
        var result: [T] = []
        for element in self { result.append(try await transform(element)) }
        return result
    }
}
