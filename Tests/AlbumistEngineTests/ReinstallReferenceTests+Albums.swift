import AlbumistCore
import Testing

// MARK: - The user's own albums and folders

extension ReinstallReferenceTests {
    /// S11: Two changes added to the user's own "Familie", which held some of the wanted photos already. It never counts
    /// as Albumist's. The undos take out only what Albumist put in and nobody wants any more; what was in it before stays.
    @Test func theUsersOwnAlbumGetsBackWhatItHeldBefore() async throws {
        let world = try await ReinstallWorld()
        try await world.userMakes("Familie", [1, 2, 3, 90])
        let older = try await world.add([2, 3, 4, 5], to: "Familie")
        let newer = try await world.add([1, 5, 6], to: "Familie")
        try await reinstall(world)
        try await checkPhotos(world, albums: ["Familie": [1, 2, 3, 4, 5, 6, 90]], folders: [], "installed again")
        try await checkAlbumist(world, history: [Line(newer, ["Familie"], 1), Line(older, ["Familie"], 2)], own: [], "installed again")
        try await world.undo(older)
        try await checkPhotos(world, albums: ["Familie": [1, 2, 3, 5, 6, 90]], folders: [], "the older taken back")
        try await checkAlbumist(world, history: [Line(newer, ["Familie"], nil)], own: [], "the older taken back")
        try await reinstall(world)
        try await checkAlbumist(world, history: [Line(newer, ["Familie"], nil)], own: [], "installed a second time")
        try await world.undo(newer)
        try await checkClean(world, albums: ["Familie": [1, 2, 3, 90]], "both taken back")
    }

    /// S12: While the app is gone the user takes their own photos out of "Familie": only Albumist's are left in it. It is
    /// still the user's album: the undo empties it, but never deletes it.
    @Test func theUsersOwnAlbumStaysEvenWhenOnlyAlbumistsPhotosWereLeftInIt() async throws {
        let world = try await ReinstallWorld()
        try await world.userMakes("Familie", in: ["Privat"], [90, 91])
        let change = try await world.add(photos(0..<4), to: "Privat/Familie")
        try await world.deleteApp()
        try await world.userTakesOut([90, 91], of: "Privat/Familie")
        try await world.installAgain()
        try await checkPhotos(world, albums: ["Privat/Familie": Set(0..<4)], folders: ["Privat"], "installed again")
        try await checkAlbumist(world, history: [Line(change, ["Familie"], 4)], own: [], "installed again")
        try await world.undo(change)
        try await checkClean(world, albums: ["Privat/Familie": []], folders: ["Privat"], "taken back")
    }

    /// S13: While the app is gone the user deletes "Rom" and makes an album of their own with the same name, in the same
    /// folder, with the very same photos. It is not Albumist's: not in the history, not among its albums, untouched.
    @Test func anAlbumOfTheSameNamePlaceAndPhotosIsNotAlbumists() async throws {
        let world = try await ReinstallWorld()
        let change = try await world.make([NewAlbum("Paris", in: ["Reisen"], photos(10..<20)),
                                           NewAlbum("Rom", in: ["Reisen"], photos(0..<10))])
        try await world.deleteApp()
        try await world.userDeletes("Reisen/Rom")
        try await world.userMakes("Rom", in: ["Reisen"], photos(0..<10))
        try await world.installAgain()
        try await checkPhotos(world, albums: ["Reisen/Paris": Set(10..<20), "Reisen/Rom": Set(0..<10)], folders: ["Reisen"], "installed again")
        try await checkAlbumist(world, history: [Line(change, ["Paris"], 10)], own: ["Reisen/Paris"], "installed again")
        try await world.undo(change)
        try await checkClean(world, albums: ["Reisen/Rom": Set(0..<10)], folders: ["Reisen"], "taken back")
        try await reinstall(world)
        try await checkClean(world, albums: ["Reisen/Rom": Set(0..<10)], folders: ["Reisen"], "installed a second time")
    }

    /// S14: While the app is gone the user swaps the names of Albumist's "Paris" and their own "Rom". Albumist's album is
    /// the one it made, whatever it is called now; the history gives today's name, and the undo takes that one.
    @Test func swappedNamesDoNotSwapTheAlbums() async throws {
        let world = try await ReinstallWorld()
        try await world.userMakes("Rom", photos(200..<205))
        let change = try await world.make([NewAlbum("Paris", photos(0..<10))])
        try await world.deleteApp()
        try await world.userRenames("Rom", to: "Zwischenname")
        try await world.userRenames("Paris", to: "Rom")
        try await world.userRenames("Zwischenname", to: "Paris")
        try await world.installAgain()
        try await checkPhotos(world, albums: ["Paris": Set(200..<205), "Rom": Set(0..<10)], folders: [], "installed again")
        try await checkAlbumist(world, history: [Line(change, ["Rom"], 10)], own: ["Rom"], "installed again")
        try await world.undo(change)
        try await checkClean(world, albums: ["Paris": Set(200..<205)], "taken back")
    }

    /// S15: "Reisen" is the user's own folder, "Italien" in it is Albumist's. The user's album in "Reisen" is gone by the
    /// time of the undo: "Italien" goes, "Reisen" stays although it is empty now, also after a second round.
    @Test func theUsersOwnFolderStaysEvenWhenItIsEmpty() async throws {
        let world = try await ReinstallWorld()
        try await world.userMakes("Familie", in: ["Reisen"], [90])
        let rome = try await world.make([NewAlbum("Rom", in: ["Reisen", "Italien"], photos(0..<10))])
        try await world.deleteApp()
        try await world.userDeletes("Reisen/Familie")
        try await world.installAgain()
        try await checkPhotos(world, albums: ["Reisen/Italien/Rom": Set(0..<10)], folders: ["Reisen", "Reisen/Italien"], "installed again")
        try await checkAlbumist(world, history: [Line(rome, ["Rom"], 10)], own: ["Reisen/Italien/Rom"], "installed again")
        try await world.undo(rome)
        try await checkClean(world, folders: ["Reisen"], "taken back")

        let paris = try await world.make([NewAlbum("Paris", in: ["Reisen", "Frankreich"], photos(10..<20))])
        try await reinstall(world)
        try await checkAlbumist(world, history: [Line(paris, ["Paris"], 10)], own: ["Reisen/Frankreich/Paris"], "installed a second time")
        try await world.undo(paris)
        try await checkClean(world, folders: ["Reisen"], "taken back again")
    }

    /// S16: The user put an album of their own into Albumist's folder "Italien" while the app was gone: "Italien" and
    /// "Reisen" stay around it. Once the user deleted it, the undo of a later change there takes both folders along.
    @Test func theUsersAlbumKeepsAlbumistsFoldersUntilItIsGone() async throws {
        let world = try await ReinstallWorld()
        let rome = try await world.make([NewAlbum("Rom", in: ["Reisen", "Italien"], photos(0..<10))])
        try await world.deleteApp()
        try await world.userMakes("Venedig", in: ["Reisen", "Italien"], [60, 61])
        try await world.installAgain()
        try await checkAlbumist(world, history: [Line(rome, ["Rom"], 10)], own: ["Reisen/Italien/Rom"], "installed again")
        try await world.undo(rome)
        try await checkClean(world, albums: ["Reisen/Italien/Venedig": [60, 61]], folders: ["Reisen", "Reisen/Italien"], "taken back")

        let florence = try await world.make([NewAlbum("Florenz", in: ["Reisen", "Italien"], photos(10..<20))])
        try await reinstall(world)
        try await world.userDeletes("Reisen/Italien/Venedig")
        try await checkPhotos(world, albums: ["Reisen/Italien/Florenz": Set(10..<20)], folders: ["Reisen", "Reisen/Italien"], "Venedig is gone")
        try await checkAlbumist(world, history: [Line(florence, ["Florenz"], 10)], own: ["Reisen/Italien/Florenz"], "Venedig is gone")
        try await world.undo(florence)
        try await checkClean(world, "all taken back")
    }
}

// MARK: - A change cut off in the middle

extension ReinstallReferenceTests {
    /// S17: The app dies in the middle of a change, after a write to Photos nobody could note down any more, and is
    /// deleted without being opened again. Whatever is in Photos by then is Albumist's: it is in the history under
    /// today's names, and the undo leaves nothing behind. (2 writes: folder and one album; 5: everything was written.)
    @Test(arguments: [2, 3, 4, 5])
    func aChangeCutOffInTheMiddleCanBeTakenBack(afterWrites: Int) async throws {
        let world = try await ReinstallWorld()
        try await world.userMakes("Familie", [90, 91])
        let change = try await world.makeInterrupted([NewAlbum("Paris", in: ["Reisen"], photos(10..<20)),
                                                      NewAlbum("Rom", in: ["Reisen"], photos(0..<10))], afterWrites: afterWrites)
        let left = try await world.albums()
        let made = left.filter { $0.key != "Familie" }
        try #require(!made.isEmpty, "at least one album was made before the app died")
        let names = made.keys.map { String($0.dropFirst("Reisen/".count)) }.sorted()
        let count = made.values.reduce(into: Set<Int>()) { $0.formUnion($1) }.count

        try await reinstall(world)
        try await checkPhotos(world, albums: left, folders: ["Reisen"], "installed again")
        try await checkAlbumist(world, history: [Line(change, names, count)], own: Set(made.keys), "installed again")
        try await world.undo(change)
        try await checkClean(world, albums: ["Familie": [90, 91]], "taken back")
        try await reinstall(world)
        try await checkClean(world, albums: ["Familie": [90, 91]], "installed a second time")
    }

    /// S18: The app died right after it made the folder "Reisen", before any album. After the new installation another
    /// change uses the folder, and its undo leaves it empty: Albumist made it, so it goes (E30-23).
    @Test func aFolderOfAChangeCutOffGoesWithTheUndoOfALaterChange() async throws {
        let world = try await ReinstallWorld()
        _ = try await world.makeInterrupted([NewAlbum("Rom", in: ["Reisen"], photos(0..<10))], afterWrites: 1)
        try #require(try await world.albums().isEmpty)
        try #require(try await world.folders() == ["Reisen"])
        try await reinstall(world)
        let florence = try await world.make([NewAlbum("Florenz", in: ["Reisen"], photos(10..<20))])
        try await checkPhotos(world, albums: ["Reisen/Florenz": Set(10..<20)], folders: ["Reisen"], "a later change")
        let own = try await world.ownAlbums()
        #expect(own == ["Reisen/Florenz"])
        let newest = try await world.history().first?.change
        #expect(newest == florence)
        try await world.undo(florence)
        try await checkPhotos(world, albums: [:], folders: [], "taken back")
        let ownLeft = try await world.ownAlbums()
        #expect(ownLeft.isEmpty)
    }

    /// S19: A finished change, then one cut off in the same folder, then two new installations in a row. Both are in the
    /// history, the newer one first; taken back in the order they were made, the last undo takes the folder along.
    @Test func aFinishedChangeAndOneCutOffBothComeBack() async throws {
        let world = try await ReinstallWorld()
        let rome = try await world.make([NewAlbum("Rom", in: ["Reisen"], photos(0..<10))])
        let cut = try await world.makeInterrupted([NewAlbum("Paris", in: ["Reisen"], photos(10..<20)),
                                                   NewAlbum("Wien", in: ["Reisen"], photos(20..<30))], afterWrites: 3)
        let left = try await world.albums()
        let made = left.filter { $0.key != "Reisen/Rom" }
        try #require(!made.isEmpty)
        let names = made.keys.map { String($0.dropFirst("Reisen/".count)) }.sorted()
        let count = made.values.reduce(into: Set<Int>()) { $0.formUnion($1) }.count

        try await reinstall(world)
        try await reinstall(world)
        try await checkPhotos(world, albums: left, folders: ["Reisen"], "installed twice")
        try await checkAlbumist(world, history: [Line(cut, names, count), Line(rome, ["Rom"], 10)], own: Set(left.keys), "installed twice")
        try await world.undo(rome)
        try await checkPhotos(world, albums: made, folders: ["Reisen"], "the finished one taken back")
        try await checkAlbumist(world, history: [Line(cut, names, count)], own: Set(made.keys), "the finished one taken back")
        try await world.undo(cut)
        try await checkClean(world, "both taken back")
    }
}
