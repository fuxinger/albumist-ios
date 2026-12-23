import AlbumistCore
import Testing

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
