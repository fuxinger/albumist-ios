import AlbumistCore
import Testing

/// Reference cases for A173 (E30-108, Fuchs 22.12.2026): Albumist is deleted and installed again, and "Verlauf" and
/// "Rückgängig" are back without a question. Written from the rule alone, by someone who does not build it and did not
/// read its code (E30-51). S01 to S36 are the numbers in `sollwerte.md`, the hardest first. What the rule leaves open has
/// no test here; it is listed there.
@Suite("A173 reference: deleted and installed again")
struct ReinstallReferenceTests {
    typealias NewAlbum = ReinstallWorld.NewAlbum

    /// What the history is to say about one change. `photos` is nil where the rule does not fix the number.
    struct Line: Equatable {
        var change: AlbumistID
        var albums: [String]
        var photos: Int?

        init(_ change: AlbumistID, _ albums: [String], _ photos: Int?) {
            self.change = change
            self.albums = albums
            self.photos = photos
        }
    }

    func photos(_ range: Range<Int>) -> [Int] { Array(range) }

    /// Everything in Photos: every album with its photos, and every folder.
    func checkPhotos(_ world: ReinstallWorld, albums: [String: Set<Int>], folders: Set<String>, _ moment: String,
                     sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let foundAlbums = try await world.albums()
        let foundFolders = try await world.folders()
        #expect(foundAlbums == albums, "albums, \(moment)", sourceLocation: sourceLocation)
        #expect(foundFolders == folders, "folders, \(moment)", sourceLocation: sourceLocation)
    }

    /// Everything Albumist says: its history, newest first, and the albums it counts as made by itself.
    func checkAlbumist(_ world: ReinstallWorld, history: [Line], own: Set<String>, _ moment: String,
                       sourceLocation: SourceLocation = #_sourceLocation) async throws {
        var found: [Line] = []
        for (index, row) in try await world.history().enumerated() {
            let counted = index >= history.count || history[index].photos != nil
            found.append(Line(row.change, row.albums, counted ? row.photos : nil))
        }
        let foundOwn = try await world.ownAlbums()
        #expect(found == history, "history, \(moment)", sourceLocation: sourceLocation)
        #expect(foundOwn == own, "own albums, \(moment)", sourceLocation: sourceLocation)
    }

    /// Nothing of Albumist's is left: only `albums` and `folders` of the user's.
    func checkClean(_ world: ReinstallWorld, albums: [String: Set<Int>] = [:], folders: Set<String> = [], _ moment: String,
                    sourceLocation: SourceLocation = #_sourceLocation) async throws {
        try await checkPhotos(world, albums: albums, folders: folders, moment, sourceLocation: sourceLocation)
        try await checkAlbumist(world, history: [], own: [], moment, sourceLocation: sourceLocation)
    }

    func reinstall(_ world: ReinstallWorld) async throws {
        try await world.deleteApp()
        try await world.installAgain()
    }

    // MARK: Several changes, one album or one folder

    /// S01: The change that made the folders was taken back before the app was deleted; they stayed for the album of a
    /// second change. After the new installation that second undo leaves them empty: they go with it (E30-23), although
    /// the change that made them is long gone from the history.
    @Test func foldersOfAChangeTakenBackBeforeGoWithTheLastUndo() async throws {
        let world = try await ReinstallWorld()
        let first = try await world.make([NewAlbum("Rom", in: ["Reisen", "Italien"], photos(0..<10))])
        let second = try await world.make([NewAlbum("Florenz", in: ["Reisen", "Italien"], photos(10..<20))])
        try await world.undo(first)
        try await reinstall(world)
        try await checkPhotos(world, albums: ["Reisen/Italien/Florenz": Set(10..<20)], folders: ["Reisen", "Reisen/Italien"], "installed again")
        try await checkAlbumist(world, history: [Line(second, ["Florenz"], 10)], own: ["Reisen/Italien/Florenz"], "installed again")
        try await world.undo(second)
        try await checkClean(world, "both taken back")
    }

    /// S02: Two changes want photos 5 to 9 in "Rom" (P2-09). The older one, which put them in and made "Rom", was taken
    /// back before the app was deleted; they stayed for the newer one. After the new installation they still count as
    /// Albumist's: the newer one's undo takes them, and "Rom" and its folder go.
    @Test func photosAnEarlierUndoLeftForAnotherChangeGoWithThatChange() async throws {
        let world = try await ReinstallWorld()
        let older = try await world.make([NewAlbum("Rom", in: ["Reisen"], photos(0..<10))])
        let newer = try await world.add(photos(5..<15), to: "Reisen/Rom")
        try await world.undo(older)
        try await checkPhotos(world, albums: ["Reisen/Rom": Set(5..<15)], folders: ["Reisen"], "older taken back")
        try await reinstall(world)
        try await checkPhotos(world, albums: ["Reisen/Rom": Set(5..<15)], folders: ["Reisen"], "installed again")
        try await checkAlbumist(world, history: [Line(newer, ["Rom"], nil)], own: ["Reisen/Rom"], "installed again")
        try await world.undo(newer)
        try await checkClean(world, "both taken back")
    }

    /// S03: The same two changes, both still in the history when the app is deleted, taken back in either order, with one
    /// more new installation between the two undos.
    @Test(arguments: [true, false])
    func aPhotoTwoChangesWantStaysUntilBothAreTakenBack(olderFirst: Bool) async throws {
        let world = try await ReinstallWorld()
        let older = try await world.make([NewAlbum("Rom", in: ["Reisen"], photos(0..<10))])
        let newer = try await world.add(photos(5..<15), to: "Reisen/Rom")
        try await reinstall(world)
        try await checkPhotos(world, albums: ["Reisen/Rom": Set(0..<15)], folders: ["Reisen"], "installed again")
        try await checkAlbumist(world, history: [Line(newer, ["Rom"], 5), Line(older, ["Rom"], 10)], own: ["Reisen/Rom"], "installed again")

        try await world.undo(olderFirst ? older : newer)
        let left = olderFirst ? Set(5..<15) : Set(0..<10)
        let stillThere = olderFirst ? Line(newer, ["Rom"], nil) : Line(older, ["Rom"], 10)
        try await checkPhotos(world, albums: ["Reisen/Rom": left], folders: ["Reisen"], "one taken back")
        try await checkAlbumist(world, history: [stillThere], own: ["Reisen/Rom"], "one taken back")
        try await reinstall(world)
        try await checkPhotos(world, albums: ["Reisen/Rom": left], folders: ["Reisen"], "installed a second time")
        try await checkAlbumist(world, history: [stillThere], own: ["Reisen/Rom"], "installed a second time")

        try await world.undo(olderFirst ? newer : older)
        try await checkClean(world, "both taken back")
    }

    /// S04: The second change only added other photos to the album the first one made. Taking back the first one leaves
    /// the album with the second one's photos, still Albumist's own; the second undo then takes the album too.
    @Test func anAlbumOneChangeMadeAndAnotherFilledGoesWithTheLastOfThem() async throws {
        let world = try await ReinstallWorld()
        let made = try await world.make([NewAlbum("Rom", in: ["Reisen"], photos(0..<10))])
        let filled = try await world.add(photos(10..<16), to: "Reisen/Rom")
        try await reinstall(world)
        try await checkAlbumist(world, history: [Line(filled, ["Rom"], 6), Line(made, ["Rom"], 10)], own: ["Reisen/Rom"], "installed again")
        try await world.undo(made)
        try await checkPhotos(world, albums: ["Reisen/Rom": Set(10..<16)], folders: ["Reisen"], "the older taken back")
        try await checkAlbumist(world, history: [Line(filled, ["Rom"], 6)], own: ["Reisen/Rom"], "the older taken back")
        try await reinstall(world)
        try await checkAlbumist(world, history: [Line(filled, ["Rom"], 6)], own: ["Reisen/Rom"], "installed a second time")
        try await world.undo(filled)
        try await checkClean(world, "both taken back")
    }

    /// S05: The first undo kept "Rom" and "Reisen" for a photo of the user's, and that change is done with. After the new
    /// installation the user deletes "Rom" themselves, and the undo of a later change leaves "Reisen" empty: it is still
    /// known as a folder Albumist made, and goes.
    @Test func aFolderKeptForTheUsersPhotoIsStillAlbumistsLater() async throws {
        let world = try await ReinstallWorld()
        let rome = try await world.make([NewAlbum("Rom", in: ["Reisen"], photos(0..<10))])
        try await world.userAdds([50], to: "Reisen/Rom")
        try await world.undo(rome)
        try await checkClean(world, albums: ["Reisen/Rom": [50]], folders: ["Reisen"], "taken back, kept for the user's photo")
        try await reinstall(world)
        try await checkClean(world, albums: ["Reisen/Rom": [50]], folders: ["Reisen"], "installed again")

        let paris = try await world.make([NewAlbum("Paris", in: ["Reisen"], photos(10..<20))])
        try await world.userDeletes("Reisen/Rom")
        try await reinstall(world)
        try await checkPhotos(world, albums: ["Reisen/Paris": Set(10..<20)], folders: ["Reisen"], "installed a second time")
        try await checkAlbumist(world, history: [Line(paris, ["Paris"], 10)], own: ["Reisen/Paris"], "installed a second time")
        try await world.undo(paris)
        try await checkClean(world, "all taken back")
    }

    // MARK: Whose photo is it

    /// S06: Photo 3 lies in "Rom" because Albumist put it there, and in "Paris" because the user did. That Albumist put
    /// it somewhere proves nothing about "Paris": the undo leaves it there, with the album and the folder.
    @Test func aPhotoAlbumistPutIntoOneAlbumIsTheUsersInAnother() async throws {
        let world = try await ReinstallWorld()
        let change = try await world.make([NewAlbum("Paris", in: ["Reisen"], photos(10..<20)),
                                           NewAlbum("Rom", in: ["Reisen"], photos(0..<10))])
        try await world.userAdds([3], to: "Reisen/Paris")
        try await reinstall(world)
        try await checkPhotos(world, albums: ["Reisen/Paris": Set(10..<20).union([3]), "Reisen/Rom": Set(0..<10)], folders: ["Reisen"],
                              "installed again")
        try await checkAlbumist(world, history: [Line(change, ["Paris", "Rom"], 20)], own: ["Reisen/Paris", "Reisen/Rom"], "installed again")
        try await world.undo(change)
        try await checkClean(world, albums: ["Reisen/Paris": [3]], folders: ["Reisen"], "taken back")
    }

    /// S07: The user put photo 20 into "Rom" by hand, then a second change wanted 20 and 21 there: it put in only 21.
    /// Whichever change is taken back first, 20 is the user's and stays, and so does "Rom" (an album with a photo of the
    /// user's is never deleted).
    @Test(arguments: [true, false])
    func aPhotoTheUserPutInFirstStaysTheirsWhenAChangeWantsItToo(olderFirst: Bool) async throws {
        let world = try await ReinstallWorld()
        let older = try await world.make([NewAlbum("Rom", in: ["Reisen"], photos(0..<10))])
        try await world.userAdds([20], to: "Reisen/Rom")
        let newer = try await world.add([20, 21], to: "Reisen/Rom")
        try await reinstall(world)
        try await checkPhotos(world, albums: ["Reisen/Rom": Set(0..<10).union([20, 21])], folders: ["Reisen"], "installed again")
        try await checkAlbumist(world, history: [Line(newer, ["Rom"], 1), Line(older, ["Rom"], 10)], own: ["Reisen/Rom"], "installed again")

        try await world.undo(olderFirst ? older : newer)
        try await checkPhotos(world, albums: ["Reisen/Rom": olderFirst ? [20, 21] : Set(0..<10).union([20])], folders: ["Reisen"],
                              "one taken back")
        try await checkAlbumist(world, history: [olderFirst ? Line(newer, ["Rom"], 1) : Line(older, ["Rom"], 10)], own: ["Reisen/Rom"],
                                "one taken back")
        try await reinstall(world)
        try await world.undo(olderFirst ? newer : older)
        try await checkClean(world, albums: ["Reisen/Rom": [20]], folders: ["Reisen"], "both taken back")
    }

    /// S08: A change put photo 12 into "Rom" and was taken back; then the user puts 12 in by hand. What the change that is
    /// gone once put in proves nothing any more: after the new installation 12 is the user's and stays.
    @Test func aPhotoOfAChangeTakenBackThatTheUserPutsInIsTheirs() async throws {
        let world = try await ReinstallWorld()
        let made = try await world.make([NewAlbum("Rom", photos(0..<10))])
        let filled = try await world.add(photos(10..<15), to: "Rom")
        try await world.undo(filled)
        try await world.userAdds([12], to: "Rom")
        try await reinstall(world)
        try await checkPhotos(world, albums: ["Rom": Set(0..<10).union([12])], folders: [], "installed again")
        try await checkAlbumist(world, history: [Line(made, ["Rom"], 10)], own: ["Rom"], "installed again")
        try await world.undo(made)
        try await checkClean(world, albums: ["Rom": [12]], "taken back")
    }

    /// S09: The user took photo 3 out of "Rom", Albumist saw that at its next start, and the user put it back by hand. It
    /// is theirs since then (as without a new installation), and stays.
    @Test func aPhotoTheUserTookOutAndPutBackIsTheirs() async throws {
        let world = try await ReinstallWorld()
        let change = try await world.make([NewAlbum("Rom", in: ["Reisen"], photos(0..<10))])
        try await world.userTakesOut([3], of: "Reisen/Rom")
        try await world.open()
        try await world.userAdds([3], to: "Reisen/Rom")
        try await world.open()
        try await reinstall(world)
        try await checkPhotos(world, albums: ["Reisen/Rom": Set(0..<10)], folders: ["Reisen"], "installed again")
        try await checkAlbumist(world, history: [Line(change, ["Rom"], nil)], own: ["Reisen/Rom"], "installed again")
        try await world.undo(change)
        try await checkClean(world, albums: ["Reisen/Rom": [3]], folders: ["Reisen"], "taken back")
    }

    enum Moment: String, CaseIterable, Sendable {
        case beforeDeleting, whileTheAppIsGone, afterInstallingAgain
    }

    /// S10: Whenever the user puts photos of their own into Albumist's album, they stay, the album and its folder with
    /// them, and only Albumist's photos leave. "Paris" beside it, without such a photo, goes.
    @Test(arguments: Moment.allCases)
    func theUsersPhotosKeepTheAlbumWheneverTheyCameIn(moment: Moment) async throws {
        let world = try await ReinstallWorld()
        let change = try await world.make([NewAlbum("Paris", in: ["Reisen"], photos(10..<20)),
                                           NewAlbum("Rom", in: ["Reisen"], photos(0..<10))])
        if moment == .beforeDeleting { try await world.userAdds([50, 51], to: "Reisen/Rom") }
        try await world.deleteApp()
        if moment == .whileTheAppIsGone { try await world.userAdds([50, 51], to: "Reisen/Rom") }
        try await world.installAgain()
        if moment == .afterInstallingAgain { try await world.userAdds([50, 51], to: "Reisen/Rom") }
        try await checkPhotos(world, albums: ["Reisen/Paris": Set(10..<20), "Reisen/Rom": Set(0..<10).union([50, 51])], folders: ["Reisen"],
                              "installed again")
        try await checkAlbumist(world, history: [Line(change, ["Paris", "Rom"], 20)], own: ["Reisen/Paris", "Reisen/Rom"], "installed again")
        try await world.undo(change)
        try await checkClean(world, albums: ["Reisen/Rom": [50, 51]], folders: ["Reisen"], "taken back")
        try await reinstall(world)
        try await checkClean(world, albums: ["Reisen/Rom": [50, 51]], folders: ["Reisen"], "installed a second time")
    }

    // MARK: The user's own albums and folders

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

// MARK: - What the history holds afterwards

extension ReinstallReferenceTests {
    /// S20: What was taken back, before the app was deleted or after it was installed again, never comes back into the
    /// history, over three new installations.
    @Test func changesTakenBackDoNotComeBack() async throws {
        let world = try await ReinstallWorld()
        let rome = try await world.make([NewAlbum("Rom", photos(0..<10))])
        let paris = try await world.make([NewAlbum("Paris", photos(10..<20))])
        let vienna = try await world.make([NewAlbum("Wien", photos(20..<30))])
        try await world.undo(paris)
        try await reinstall(world)
        try await checkPhotos(world, albums: ["Rom": Set(0..<10), "Wien": Set(20..<30)], folders: [], "installed again")
        try await checkAlbumist(world, history: [Line(vienna, ["Wien"], 10), Line(rome, ["Rom"], 10)], own: ["Rom", "Wien"], "installed again")
        try await world.undo(vienna)
        try await reinstall(world)
        try await checkPhotos(world, albums: ["Rom": Set(0..<10)], folders: [], "installed a second time")
        try await checkAlbumist(world, history: [Line(rome, ["Rom"], 10)], own: ["Rom"], "installed a second time")
        try await world.undo(rome)
        try await reinstall(world)
        try await checkClean(world, "installed a third time")
    }

    /// S21: The user deleted "Rom" before and "Paris" while the app was gone. The change that made only "Rom" is not in
    /// the history any more; the one that made "Paris" and "Wien" is, with "Wien" alone. Its undo takes "Wien" and the
    /// folder the first change had made.
    @Test func changesWhoseAlbumsTheUserDeletedAreGoneFromTheHistory() async throws {
        let world = try await ReinstallWorld()
        _ = try await world.make([NewAlbum("Rom", in: ["Reisen"], photos(0..<10))])
        let two = try await world.make([NewAlbum("Paris", in: ["Reisen"], photos(10..<20)),
                                        NewAlbum("Wien", in: ["Reisen"], photos(20..<27))])
        try await world.userDeletes("Reisen/Rom")
        try await world.deleteApp()
        try await world.userDeletes("Reisen/Paris")
        try await world.installAgain()
        try await checkPhotos(world, albums: ["Reisen/Wien": Set(20..<27)], folders: ["Reisen"], "installed again")
        try await checkAlbumist(world, history: [Line(two, ["Wien"], 7)], own: ["Reisen/Wien"], "installed again")
        try await world.undo(two)
        try await checkClean(world, "taken back")
    }

    /// S22: The user deleted the whole folder with everything in it. Nothing of it is in the history, nothing is made
    /// again. A new change makes the folder anew, and after one more new installation its undo leaves nothing behind.
    @Test func aFolderTheUserDeletedStaysDeletedAndCanBeMadeAnew() async throws {
        let world = try await ReinstallWorld()
        _ = try await world.make([NewAlbum("Rom", in: ["Reisen", "Italien"], photos(0..<10)),
                                  NewAlbum("Paris", in: ["Reisen"], photos(10..<20))])
        _ = try await world.add(photos(30..<35), to: "Reisen/Paris")
        try await world.deleteApp()
        try await world.userDeletes("Reisen")
        try await world.installAgain()
        try await checkClean(world, "installed again")
        let again = try await world.make([NewAlbum("Rom", in: ["Reisen", "Italien"], photos(0..<12))])
        try await reinstall(world)
        try await checkPhotos(world, albums: ["Reisen/Italien/Rom": Set(0..<12)], folders: ["Reisen", "Reisen/Italien"], "installed a second time")
        try await checkAlbumist(world, history: [Line(again, ["Rom"], 12)], own: ["Reisen/Italien/Rom"], "installed a second time")
        try await world.undo(again)
        try await checkClean(world, "taken back")
    }

    /// S23: Albums and folder renamed before and while the app was gone: the history gives the names they have in Photos
    /// today, sorted, and the undo finds the albums and the folder all the same. The user's "Familie", filled by a
    /// change, too.
    @Test func theHistoryGivesTodaysNames() async throws {
        let world = try await ReinstallWorld()
        try await world.userMakes("Familie", [90])
        let trips = try await world.make([NewAlbum("Paris", in: ["Reisen"], photos(10..<20)),
                                          NewAlbum("Rom", in: ["Reisen"], photos(0..<10))])
        let family = try await world.add([40, 41], to: "Familie")
        try await world.userRenames("Reisen/Paris", to: "Zu zweit in Paris")
        try await world.deleteApp()
        try await world.userRenames("Reisen/Rom", to: "Dolce Vita")
        try await world.userRenames("Reisen", to: "Unterwegs")
        try await world.userRenames("Familie", to: "Wir")
        try await world.installAgain()
        try await checkPhotos(world, albums: ["Unterwegs/Zu zweit in Paris": Set(10..<20), "Unterwegs/Dolce Vita": Set(0..<10), "Wir": [40, 41, 90]],
                              folders: ["Unterwegs"], "installed again")
        try await checkAlbumist(world, history: [Line(family, ["Wir"], 2), Line(trips, ["Dolce Vita", "Zu zweit in Paris"], 20)],
                                own: ["Unterwegs/Dolce Vita", "Unterwegs/Zu zweit in Paris"], "installed again")
        try await world.undo(trips)
        try await checkPhotos(world, albums: ["Wir": [40, 41, 90]], folders: [], "the trips taken back")
        try await checkAlbumist(world, history: [Line(family, ["Wir"], 2)], own: [], "the trips taken back")
        try await world.undo(family)
        try await checkClean(world, albums: ["Wir": [90]], "all taken back")
    }

    /// S24: The user took photos out of "Rom" while the app was gone, one of them wanted by two changes. They are not put
    /// back, the history counts what is still there, and both undos work.
    @Test func photosTheUserTookOutStayOut() async throws {
        let world = try await ReinstallWorld()
        let older = try await world.make([NewAlbum("Rom", in: ["Reisen"], photos(0..<10))])
        let newer = try await world.add(photos(5..<15), to: "Reisen/Rom")
        try await world.deleteApp()
        try await world.userTakesOut([0, 7, 12], of: "Reisen/Rom")
        try await world.installAgain()
        let left = Set(0..<15).subtracting([0, 7, 12])
        try await checkPhotos(world, albums: ["Reisen/Rom": left], folders: ["Reisen"], "installed again")
        try await checkAlbumist(world, history: [Line(newer, ["Rom"], 4), Line(older, ["Rom"], 8)], own: ["Reisen/Rom"], "installed again")
        try await world.open()
        try await checkPhotos(world, albums: ["Reisen/Rom": left], folders: ["Reisen"], "opened once more")
        try await world.undo(older)
        try await checkPhotos(world, albums: ["Reisen/Rom": left.intersection(5..<15)], folders: ["Reisen"], "the older taken back")
        try await world.undo(newer)
        try await checkClean(world, "both taken back")
    }

    /// S25: The user emptied "Rom" but left the album. It is still Albumist's and still in the history, with no photo, and
    /// the undo takes the empty album and its folder.
    @Test func anAlbumTheUserEmptiedCanStillBeTakenBack() async throws {
        let world = try await ReinstallWorld()
        let change = try await world.make([NewAlbum("Rom", in: ["Reisen"], photos(0..<10))])
        try await world.deleteApp()
        try await world.userTakesOut(photos(0..<10), of: "Reisen/Rom")
        try await world.installAgain()
        try await checkPhotos(world, albums: ["Reisen/Rom": []], folders: ["Reisen"], "installed again")
        try await checkAlbumist(world, history: [Line(change, ["Rom"], 0)], own: ["Reisen/Rom"], "installed again")
        try await world.undo(change)
        try await checkClean(world, "taken back")
    }

    /// S26: Photos deleted from the library, before and while the app was gone, are not counted any more and do not stand
    /// in the way of the undo. The user's own album stays with what is left of it.
    @Test func photosDeletedFromTheLibraryAreNotCounted() async throws {
        let world = try await ReinstallWorld()
        try await world.userMakes("Beste", [1, 5, 99])
        let change = try await world.make([NewAlbum("Rom", in: ["Reisen"], photos(0..<10))])
        try await world.userDeletesPhotos([0, 1])
        try await world.deleteApp()
        try await world.userDeletesPhotos([2, 3, 99])
        try await world.installAgain()
        try await checkPhotos(world, albums: ["Beste": [5], "Reisen/Rom": Set(4..<10)], folders: ["Reisen"], "installed again")
        try await checkAlbumist(world, history: [Line(change, ["Rom"], 6)], own: ["Reisen/Rom"], "installed again")
        try await world.undo(change)
        try await checkClean(world, albums: ["Beste": [5]], "taken back")
    }

    /// S27: The same photos in several albums: two of one change, one of another, one of the user's. The history counts
    /// each photo once per change, and an undo only touches the albums of its own change.
    @Test func theSamePhotoInSeveralAlbums() async throws {
        let world = try await ReinstallWorld()
        try await world.userMakes("Lieblinge", photos(3..<8))
        let trip = try await world.make([NewAlbum("Bestes aus Rom", in: ["Reisen"], photos(5..<15)),
                                         NewAlbum("Rom", in: ["Reisen"], photos(0..<10))])
        let winter = try await world.make([NewAlbum("Winter", photos(0..<8))])
        try await reinstall(world)
        try await checkPhotos(world, albums: ["Lieblinge": Set(3..<8), "Reisen/Bestes aus Rom": Set(5..<15), "Reisen/Rom": Set(0..<10),
                                              "Winter": Set(0..<8)], folders: ["Reisen"], "installed again")
        try await checkAlbumist(world, history: [Line(winter, ["Winter"], 8), Line(trip, ["Bestes aus Rom", "Rom"], 15)],
                                own: ["Reisen/Bestes aus Rom", "Reisen/Rom", "Winter"], "installed again")
        try await world.undo(trip)
        try await checkPhotos(world, albums: ["Lieblinge": Set(3..<8), "Winter": Set(0..<8)], folders: [], "the trip taken back")
        try await checkAlbumist(world, history: [Line(winter, ["Winter"], 8)], own: ["Winter"], "the trip taken back")
        try await world.undo(winter)
        try await checkClean(world, albums: ["Lieblinge": Set(3..<8)], "both taken back")
    }
}

// MARK: - Recognised later

extension ReinstallReferenceTests {
    /// S28: "Rom" is missing from everything Photos answers when the app is installed again, and still at the second new
    /// installation. It is not forgotten: at the first start that finds it, it is back, in its place in the history.
    @Test func anAlbumMissingForAWhileComesBackLater() async throws {
        let world = try await ReinstallWorld()
        let rome = try await world.make([NewAlbum("Rom", in: ["Reisen"], photos(0..<10))])
        let paris = try await world.make([NewAlbum("Paris", in: ["Reisen"], photos(10..<20))])
        try await world.deleteApp()
        try await world.photosHides("Reisen/Rom", true)
        try await world.installAgain()
        try await checkAlbumist(world, history: [Line(paris, ["Paris"], 10)], own: ["Reisen/Paris"], "installed again, Rom missing")
        try await world.open()
        try await checkAlbumist(world, history: [Line(paris, ["Paris"], 10)], own: ["Reisen/Paris"], "opened, Rom missing")
        try await reinstall(world)
        try await checkAlbumist(world, history: [Line(paris, ["Paris"], 10)], own: ["Reisen/Paris"], "installed a second time, Rom missing")

        try await world.photosHides("Reisen/Rom", false)
        try await world.open()
        try await checkPhotos(world, albums: ["Reisen/Paris": Set(10..<20), "Reisen/Rom": Set(0..<10)], folders: ["Reisen"], "Rom is there again")
        try await checkAlbumist(world, history: [Line(paris, ["Paris"], 10), Line(rome, ["Rom"], 10)], own: ["Reisen/Paris", "Reisen/Rom"],
                                "Rom is there again")
        try await world.undo(rome)
        try await checkPhotos(world, albums: ["Reisen/Paris": Set(10..<20)], folders: ["Reisen"], "Rom taken back")
        try await world.undo(paris)
        try await checkClean(world, "both taken back")
    }

    /// S29: "Rom" was missing for a while before the app was deleted, at two starts of the installed app. That does not
    /// wipe it from what outlives the app.
    @Test func anAlbumMissingBeforeTheAppWasDeletedIsNotForgotten() async throws {
        let world = try await ReinstallWorld()
        let rome = try await world.make([NewAlbum("Rom", in: ["Reisen"], photos(0..<10))])
        try await world.photosHides("Reisen/Rom", true)
        try await world.open()
        try await world.open()
        try await world.photosHides("Reisen/Rom", false)
        try await reinstall(world)
        try await checkPhotos(world, albums: ["Reisen/Rom": Set(0..<10)], folders: ["Reisen"], "installed again")
        try await checkAlbumist(world, history: [Line(rome, ["Rom"], 10)], own: ["Reisen/Rom"], "installed again")
        try await world.undo(rome)
        try await checkClean(world, "taken back")
    }

    /// S30: While "Rom" is still missing, the user already makes a new album with Albumist. Then "Rom" is there again: its
    /// change takes its place below the newer one, and one more new installation changes nothing.
    @Test func aNewChangeBeforeAMissingAlbumIsBack() async throws {
        let world = try await ReinstallWorld()
        let rome = try await world.make([NewAlbum("Rom", photos(0..<10))])
        try await world.deleteApp()
        try await world.photosHides("Rom", true)
        try await world.installAgain()
        try await checkAlbumist(world, history: [], own: [], "installed again, Rom missing")
        let vienna = try await world.make([NewAlbum("Wien", photos(5..<15))])
        try await world.photosHides("Rom", false)
        try await world.open()
        let both = [Line(vienna, ["Wien"], 10), Line(rome, ["Rom"], 10)]
        try await checkPhotos(world, albums: ["Rom": Set(0..<10), "Wien": Set(5..<15)], folders: [], "Rom is there again")
        try await checkAlbumist(world, history: both, own: ["Rom", "Wien"], "Rom is there again")
        try await reinstall(world)
        try await checkAlbumist(world, history: both, own: ["Rom", "Wien"], "installed a second time")
        try await world.undo(rome)
        try await checkPhotos(world, albums: ["Wien": Set(5..<15)], folders: [], "Rom taken back")
        try await checkAlbumist(world, history: [Line(vienna, ["Wien"], 10)], own: ["Wien"], "Rom taken back")
        try await world.undo(vienna)
        try await checkClean(world, "both taken back")
    }

    /// S31: Without full access nothing is recognised yet and nothing is lost. The user goes on in Photos meanwhile; at the
    /// first start with full access the history says how it is by then.
    @Test(arguments: [LibraryAccess.notDetermined, .limited, .denied, .restricted])
    func recognitionWaitsForFullAccess(access: LibraryAccess) async throws {
        let world = try await ReinstallWorld()
        try await world.userMakes("Familie", [90])
        let trips = try await world.make([NewAlbum("Paris", in: ["Reisen"], photos(10..<20)),
                                          NewAlbum("Rom", in: ["Reisen"], photos(0..<10))])
        let family = try await world.add([40, 41], to: "Familie")
        try await world.deleteApp()
        try await world.installAgain(access: access)
        try await checkAlbumist(world, history: [], own: [], "installed again without full access")
        try await world.userDeletes("Reisen/Paris")
        try await world.userRenames("Reisen/Rom", to: "Roma")
        try await world.open(access: access)
        try await checkAlbumist(world, history: [], own: [], "opened without full access")
        try await world.open(access: .full)
        try await checkPhotos(world, albums: ["Familie": [40, 41, 90], "Reisen/Roma": Set(0..<10)], folders: ["Reisen"], "full access")
        try await checkAlbumist(world, history: [Line(family, ["Familie"], 2), Line(trips, ["Roma"], 10)], own: ["Reisen/Roma"], "full access")
        try await world.undo(trips)
        try await world.undo(family)
        try await checkClean(world, albums: ["Familie": [90]], "both taken back")
    }

    /// S32: Deleted again before full access was ever given, twice; and full access taken away for one start later on. The
    /// next installation with full access still finds everything.
    @Test func nothingIsForgottenWithoutFullAccess() async throws {
        let world = try await ReinstallWorld()
        let rome = try await world.make([NewAlbum("Rom", in: ["Reisen"], photos(0..<10))])
        try await world.deleteApp()
        try await world.installAgain(access: .limited)
        try await world.deleteApp()
        try await world.installAgain(access: .denied)
        try await world.deleteApp()
        try await world.installAgain(access: .full)
        try await checkPhotos(world, albums: ["Reisen/Rom": Set(0..<10)], folders: ["Reisen"], "full access")
        try await checkAlbumist(world, history: [Line(rome, ["Rom"], 10)], own: ["Reisen/Rom"], "full access")
        try await world.open(access: .limited)
        try await reinstall(world)
        try await checkAlbumist(world, history: [Line(rome, ["Rom"], 10)], own: ["Reisen/Rom"], "installed after a start with limited access")
        try await world.undo(rome)
        try await checkClean(world, "taken back")
    }
}

// MARK: - Again and again

extension ReinstallReferenceTests {
    /// S33: A long life: a change, a new installation, a further change to the same album, a new installation, a third
    /// change, a new installation. The history has all three, newest first, and each undo takes only its own.
    @Test func changesBeforeAndAfterNewInstallationsStandTogether() async throws {
        let world = try await ReinstallWorld()
        let rome = try await world.make([NewAlbum("Rom", in: ["Reisen"], photos(0..<10))])
        try await reinstall(world)
        let more = try await world.add(photos(10..<15), to: "Reisen/Rom")
        try await reinstall(world)
        let paris = try await world.make([NewAlbum("Paris", in: ["Reisen"], photos(20..<30))])
        try await reinstall(world)
        try await checkPhotos(world, albums: ["Reisen/Paris": Set(20..<30), "Reisen/Rom": Set(0..<15)], folders: ["Reisen"], "installed three times")
        try await checkAlbumist(world, history: [Line(paris, ["Paris"], 10), Line(more, ["Rom"], 5), Line(rome, ["Rom"], 10)],
                                own: ["Reisen/Paris", "Reisen/Rom"], "installed three times")
        try await world.undo(more)
        try await reinstall(world)
        try await checkPhotos(world, albums: ["Reisen/Paris": Set(20..<30), "Reisen/Rom": Set(0..<10)], folders: ["Reisen"], "one taken back")
        try await checkAlbumist(world, history: [Line(paris, ["Paris"], 10), Line(rome, ["Rom"], 10)], own: ["Reisen/Paris", "Reisen/Rom"],
                                "one taken back")
        try await world.undo(rome)
        try await checkPhotos(world, albums: ["Reisen/Paris": Set(20..<30)], folders: ["Reisen"], "two taken back")
        try await reinstall(world)
        try await world.undo(paris)
        try await checkClean(world, "all taken back")
    }

    /// S34: "Rückgängig" as the first thing after the new installation, then a new "Rom" in the same place with some of the
    /// same photos. Only the new change is remembered from then on; a photo of the old "Rom" the user puts into the new
    /// one by hand is the user's.
    @Test func theSameAlbumMadeAnewAfterTheUndo() async throws {
        let world = try await ReinstallWorld()
        let old = try await world.make([NewAlbum("Rom", in: ["Reisen"], photos(0..<10))])
        try await reinstall(world)
        try await world.undo(old)
        try await checkClean(world, "taken back right after installing")
        let new = try await world.make([NewAlbum("Rom", in: ["Reisen"], photos(5..<20))])
        try await world.userAdds([2], to: "Reisen/Rom")
        try await reinstall(world)
        try await checkPhotos(world, albums: ["Reisen/Rom": Set(5..<20).union([2])], folders: ["Reisen"], "installed a second time")
        try await checkAlbumist(world, history: [Line(new, ["Rom"], 15)], own: ["Reisen/Rom"], "installed a second time")
        try await world.undo(new)
        try await checkClean(world, albums: ["Reisen/Rom": [2]], folders: ["Reisen"], "the new one taken back")
    }

    /// S35: Nothing by Albumist, or the same found again and again: albums of the user's never become Albumist's, and
    /// further starts and installations neither double nor lose anything.
    @Test func furtherStartsNeitherDoubleNorLoseAnything() async throws {
        let world = try await ReinstallWorld()
        try await world.userMakes("Rom", in: ["Reisen"], photos(0..<10))
        try await reinstall(world)
        try await checkClean(world, albums: ["Reisen/Rom": Set(0..<10)], folders: ["Reisen"], "nothing by Albumist yet")
        let paris = try await world.make([NewAlbum("Paris", in: ["Reisen"], photos(0..<20))])
        for round in 1...3 {
            try await reinstall(world)
            try await world.open()
            try await world.open()
            try await checkPhotos(world, albums: ["Reisen/Paris": Set(0..<20), "Reisen/Rom": Set(0..<10)], folders: ["Reisen"], "round \(round)")
            try await checkAlbumist(world, history: [Line(paris, ["Paris"], 20)], own: ["Reisen/Paris"], "round \(round)")
        }
        try await world.undo(paris)
        try await checkClean(world, albums: ["Reisen/Rom": Set(0..<10)], folders: ["Reisen"], "taken back")
    }

    /// S36: A large library: 60 albums with 6,000 photos in one change and 2,000 more photos in "Alles" in another.
    /// Nothing is cut short in what outlives the app: every album, every photo, and the undo of both leaves nothing.
    @Test func aLargeLibraryComesBackWhole() async throws {
        let world = try await ReinstallWorld(photos: 8_000)
        let titles = (0..<60).map { "Reise \($0 + 10)" }
        let trips = try await world.make(titles.enumerated().map { index, title in
            NewAlbum(title, in: ["Reisen", "Land \(index % 6)"], photos(index * 100..<(index + 1) * 100))
        })
        let all = try await world.make([NewAlbum("Alles", photos(6_000..<8_000))])
        let before = try await world.albums()
        let folders = try await world.folders()
        #expect(before.count == 61)
        #expect(folders.count == 7)
        try await reinstall(world)
        try await checkPhotos(world, albums: before, folders: folders, "installed again")
        try await checkAlbumist(world, history: [Line(all, ["Alles"], 2_000), Line(trips, titles, 6_000)], own: Set(before.keys), "installed again")
        try await world.undo(trips)
        try await checkPhotos(world, albums: ["Alles": Set(6_000..<8_000)], folders: [], "the trips taken back")
        try await world.undo(all)
        try await checkClean(world, "all taken back")
    }
}
