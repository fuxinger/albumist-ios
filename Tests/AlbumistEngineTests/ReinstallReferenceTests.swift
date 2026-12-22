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
}
