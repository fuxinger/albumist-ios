import Foundation
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport
import Testing

/// Z678: an album of Albumist's that Photos does not show for a while (iCloud Photos switched off and on again) and that is there
/// again under the same id is Albumist's as if it had never been missing. Written from `sollwerte.md` (A250, 1.1 to 1.33), which
/// someone wrote from the rules before this was built (E30-51); the names say the case.
@Suite("Z678: an album that was missing for a while")
struct MissingAlbumTests {
    typealias NewAlbum = ReinstallWorld.NewAlbum
    typealias Line = ReinstallReferenceTests.Line
    let reference = ReinstallReferenceTests()

    func photos(_ range: Range<Int>) -> [Int] { Array(range) }

    /// Albumist is opened while Photos does not show `paths`, then again once it does.
    func misses(_ paths: [String], in world: ReinstallWorld, starts: Int = 1) async throws {
        for path in paths { try await world.photosHides(path, true) }
        for _ in 0..<starts { try await world.open() }
        for path in paths { try await world.photosHides(path, false) }
        try await world.open()
    }

    func deletionsNoted(_ world: ReinstallWorld) async throws -> Int {
        try await world.store.overrides().count { $0.decision == .doNotRecreateAlbum }
    }

    @Test("1.1, 1.2: there again, once or several times", arguments: [1, 3])
    func theAlbumIsAlbumistsAgain(starts: Int) async throws {
        let world = try await ReinstallWorld()
        let rome = try await world.make([NewAlbum("Rom", in: ["Reisen"], photos(0..<10))])
        try await world.photosHides("Reisen/Rom", true)
        try await world.open()
        try await reference.checkAlbumist(world, history: [Line(rome, [], 0)], own: [], "Rom missing")
        #expect(try await deletionsNoted(world) == 1)
        try await world.photosHides("Reisen/Rom", false)
        for _ in 0..<2 {
            try await misses(["Reisen/Rom"], in: world, starts: starts)
            try await reference.checkPhotos(world, albums: ["Reisen/Rom": Set(0..<10)], folders: ["Reisen"], "there again")
            try await reference.checkAlbumist(world, history: [Line(rome, ["Rom"], 10)], own: ["Reisen/Rom"], "there again")
            #expect(try await world.store.overrides().isEmpty)
        }
        try await world.undo(rome)
        try await reference.checkClean(world, "taken back")
    }

    @Test("1.4, 1.5, 1.7: only some come back, and the change is taken back while one is missing")
    func onlySomeComeBack() async throws {
        let world = try await ReinstallWorld()
        let trips = try await world.make([NewAlbum("Rom", photos(0..<10)), NewAlbum("Paris", photos(10..<20)), NewAlbum("Wien", photos(20..<30))])
        for path in ["Rom", "Paris", "Wien"] { try await world.photosHides(path, true) }
        try await world.open()
        #expect(try await deletionsNoted(world) == 3)
        try await world.photosHides("Rom", false)
        try await world.open()
        try await reference.checkAlbumist(world, history: [Line(trips, ["Rom"], 10)], own: ["Rom"], "Rom there again")
        #expect(try await deletionsNoted(world) == 2)
        try await world.photosHides("Paris", false)
        try await world.open()
        try await reference.checkAlbumist(world, history: [Line(trips, ["Paris", "Rom"], 20)], own: ["Paris", "Rom"], "Paris there again")
        try await world.undo(trips)
        try await reference.checkClean(world, "taken back, Wien missing")

        try await world.photosHides("Wien", false)
        try await world.open()
        try await reference.checkPhotos(world, albums: ["Wien": Set(20..<30)], folders: [], "Wien there again")
        #expect(try await world.ownAlbums() == ["Wien"])
        let line = try #require(try await world.history().first)
        #expect(line.albums == ["Wien"] && line.photos == 10 && line.change != trips)
        #expect(try await deletionsNoted(world) == 0)
        for _ in 0..<2 {
            try await misses(["Wien"], in: world)
            #expect(try await world.history().map(\.change) == [line.change])
        }
        try await world.undo(line.change)
        try await reference.checkClean(world, "Wien taken back too")
    }

    @Test("1.7, 1.28: two missing albums of a change taken back meanwhile stand in one line; also after a new installation", arguments: [false, true])
    func takenBackWhileBothAreMissing(isInstalledAgain: Bool) async throws {
        let world = try await ReinstallWorld()
        _ = try await world.make([NewAlbum("Wien", photos(20..<30))])
        let trips = try await world.make([NewAlbum("Rom", in: ["Reisen"], photos(0..<10)), NewAlbum("Paris", in: ["Reisen"], photos(10..<20)),
                                          NewAlbum("Bern", photos(30..<35))])
        for path in ["Reisen/Rom", "Reisen/Paris"] { try await world.photosHides(path, true) }
        try await world.open()
        try await world.undo(trips)
        #expect(try await world.ownAlbums() == ["Wien"])
        if isInstalledAgain { try await reference.reinstall(world) }
        for path in ["Reisen/Rom", "Reisen/Paris"] {
            try await world.photosHides(path, false)
            try await world.open()
        }
        try await reference.checkPhotos(world, albums: ["Reisen/Rom": Set(0..<10), "Reisen/Paris": Set(10..<20), "Wien": Set(20..<30)],
                                        folders: ["Reisen"], "there again")
        let lines = try await world.history()
        #expect(lines.map(\.albums) == [["Paris", "Rom"], ["Wien"]])
        #expect(try await world.ownAlbums() == ["Reisen/Paris", "Reisen/Rom", "Wien"])
        try await world.undo(lines[0].change)
        try await reference.checkPhotos(world, albums: ["Wien": Set(20..<30)], folders: [], "both taken back")
    }

    @Test("1.7, 1.28: taken back whole while one is missing, opened, and installed again")
    func takenBackThenInstalledAgain() async throws {
        let world = try await ReinstallWorld()
        let trips = try await world.make([NewAlbum("Rom", photos(0..<10)), NewAlbum("Bern", photos(30..<35))])
        try await world.photosHides("Rom", true)
        try await world.open()
        try await world.undo(trips)
        try await world.open()
        try await reference.reinstall(world)
        try await world.photosHides("Rom", false)
        try await world.open()
        #expect(try await world.ownAlbums() == ["Rom"])
        let line = try #require(try await world.history().first)
        try await world.undo(line.change)
        try await reference.checkClean(world, "taken back")
    }

    @Test("1.11: another change meanwhile")
    func anotherChangeMeanwhile() async throws {
        let world = try await ReinstallWorld()
        let rome = try await world.make([NewAlbum("Rom", photos(0..<10))])
        try await world.photosHides("Rom", true)
        try await world.open()
        let vienna = try await world.make([NewAlbum("Wien", photos(5..<15))])
        try await world.photosHides("Rom", false)
        try await world.open()
        try await reference.checkAlbumist(world, history: [Line(vienna, ["Wien"], 10), Line(rome, ["Rom"], 10)], own: ["Rom", "Wien"], "there again")
        try await world.undo(rome)
        try await reference.checkPhotos(world, albums: ["Wien": Set(5..<15)], folders: [], "Rom taken back")
        try await world.undo(vienna)
        try await reference.checkClean(world, "both taken back")
    }

    @Test("1.14, 1.15, 1.17, 1.20: the user changed it on another device meanwhile")
    func theUserChangedItMeanwhile() async throws {
        let world = try await ReinstallWorld()
        let rome = try await world.make([NewAlbum("Rom", in: ["Reisen"], photos(0..<10))])
        let id = try await world.find("Reisen/Rom")
        try await world.photosHides("Reisen/Rom", true)
        try await world.open()
        try await world.userTakesOut([3], of: "Reisen/Rom")
        try await world.userAdds([50], to: "Reisen/Rom")
        try await world.userRenames("Reisen/Rom", to: "Rom mit Oma")
        try await world.userMakes("Meins", in: ["Meine"], [])
        try await world.userMoves("Reisen/Rom mit Oma", to: "Meine")
        try await world.photosHides("Meine/Rom mit Oma", false)
        try await world.open()
        // The history of a change this database carried out keeps the name the album got (`PlanReceipt`), missing or not.
        try await reference.checkAlbumist(world, history: [Line(rome, ["Rom"], 9)], own: ["Meine/Rom mit Oma"], "there again")
        #expect(try await world.store.overrides().map(\.scope) == [.assetInAlbum(ReinstallWorld.photo(3), id)], "3 was taken out, and only that is noted")
        try await world.undo(rome)
        let albums = try await world.albums()
        #expect(albums == ["Meine/Rom mit Oma": [50], "Meine/Meins": []])
        #expect(try await world.ownAlbums().isEmpty)
    }

    @Test("1.18: there again without a photo")
    func thereAgainWithoutAPhoto() async throws {
        let world = try await ReinstallWorld()
        let rome = try await world.make([NewAlbum("Rom", photos(0..<10))])
        try await world.photosHides("Rom", true)
        try await world.open()
        try await world.userTakesOut(photos(0..<10), of: "Rom")
        try await world.photosHides("Rom", false)
        try await world.open()
        try await reference.checkPhotos(world, albums: ["Rom": []], folders: [], "there again")
        #expect(try await world.ownAlbums() == ["Rom"])
        try await world.undo(rome)
        try await reference.checkClean(world, "taken back")
    }

    @Test("1.19: there again before some of its photos are (iCloud loads)")
    func thereAgainBeforeItsPhotos() async throws {
        let world = try await ReinstallWorld()
        let rome = try await world.make([NewAlbum("Rom", photos(0..<10))])
        try await world.photosHides("Rom", true)
        try await world.open()
        try await world.userDeletesPhotos(photos(4..<10))
        try await world.photosHides("Rom", false)
        try await world.open()
        try await reference.checkAlbumist(world, history: [Line(rome, ["Rom"], 4)], own: ["Rom"], "the album only")
        #expect(try await world.store.overrides().isEmpty, "nobody took 4 to 9 out")
        try await world.userBringsBack(photos(4..<10), to: "Rom")
        try await world.open()
        try await reference.checkAlbumist(world, history: [Line(rome, ["Rom"], 10)], own: ["Rom"], "all of them")
        try await world.undo(rome)
        try await reference.checkClean(world, "taken back")
    }

    @Test("1.21: an album of the user's that Albumist added photos to")
    func anAlbumOfTheUsers() async throws {
        let world = try await ReinstallWorld()
        try await world.userMakes("Familie", [90, 91])
        let family = try await world.add(photos(0..<4), to: "Familie")
        try await misses(["Familie"], in: world)
        try await reference.checkAlbumist(world, history: [Line(family, ["Familie"], 4)], own: [], "there again")
        #expect(try await world.store.overrides().isEmpty)
        try await world.undo(family)
        try await reference.checkPhotos(world, albums: ["Familie": [90, 91]], folders: [], "taken back")
    }

    @Test("1.22: missing with its folder")
    func missingWithItsFolder() async throws {
        let world = try await ReinstallWorld()
        let rome = try await world.make([NewAlbum("Rom", in: ["Reisen"], photos(0..<10))])
        try await misses(["Reisen/Rom", "Reisen"], in: world)
        try await reference.checkAlbumist(world, history: [Line(rome, ["Rom"], 10)], own: ["Reisen/Rom"], "there again")
        try await world.undo(rome)
        try await reference.checkClean(world, "taken back")
    }

    @Test("1.25: „Nicht jetzt“ stays, with what was said while the album was missing")
    func whatTheUserSaidStays() async throws {
        let world = try await ReinstallWorld()
        _ = try await world.make([NewAlbum("Rom", photos(0..<10))])
        let source = try #require(try await world.store.managedAlbums().first?.sourceID)
        let before = UserOverride(scope: .source(source), decision: .rejectProposal, createdAt: Date(timeIntervalSince1970: 1))
        try await world.store.changeOverrides(adding: [before])
        try await world.photosHides("Rom", true)
        try await world.open()
        let noted = try #require(try await world.store.overrides().first { $0.decision == .doNotRecreateAlbum })
        // What followed from the album being gone goes with it (Z703): another part of the trip.
        let part = UserOverride(scope: .source(AlbumistID("part")), decision: .rejectProposal, createdAt: Date(timeIntervalSince1970: 2), partOf: noted.id)
        let meanwhile = UserOverride(scope: .source(AlbumistID("other")), decision: .rejectProposal, createdAt: Date(timeIntervalSince1970: 3))
        try await world.store.changeOverrides(adding: [part, meanwhile])
        try await world.photosHides("Rom", false)
        try await world.open()
        #expect(try await world.store.overrides().map(\.id) == [before.id, meanwhile.id])
    }

    @Test("1.28, 1.29: deleted and installed again while it is missing, and after")
    func installedAgain() async throws {
        let world = try await ReinstallWorld()
        let rome = try await world.make([NewAlbum("Rom", in: ["Reisen"], photos(0..<10))])
        try await world.photosHides("Reisen/Rom", true)
        try await world.open()
        try await reference.reinstall(world)
        try await world.open()
        try await reference.checkAlbumist(world, history: [], own: [], "installed again, Rom missing")
        try await world.photosHides("Reisen/Rom", false)
        try await world.open()
        for moment in ["there again", "missing and there again", "installed once more"] {
            try await reference.checkAlbumist(world, history: [Line(rome, ["Rom"], 10)], own: ["Reisen/Rom"], moment)
            if moment == "there again" { try await misses(["Reisen/Rom"], in: world) } else { try await reference.reinstall(world) }
        }
        try await world.undo(rome)
        try await reference.checkClean(world, "taken back")
    }

}

// MARK: What stays as it is

extension MissingAlbumTests {
    @Test("1.30, 1.31: nothing is decided without full access", arguments: [LibraryAccess.limited, .denied])
    func withoutFullAccess(access: LibraryAccess) async throws {
        let world = try await ReinstallWorld()
        let rome = try await world.make([NewAlbum("Rom", photos(0..<10))])
        try await world.photosHides("Rom", true)
        try await world.open(access: access)
        #expect(try await world.store.managedAlbums().count == 1)
        try await world.open()
        #expect(try await world.store.managedAlbums().isEmpty)
        try await world.photosHides("Rom", false)
        try await world.open(access: access)
        #expect(try await world.store.managedAlbums().isEmpty)
        try await world.open()
        try await reference.checkAlbumist(world, history: [Line(rome, ["Rom"], 10)], own: ["Rom"], "full access")
    }

    // MARK: Nothing may change here

    @Test("1.G1, 1.G2: really deleted, and another album of that name made by the user")
    func reallyDeleted() async throws {
        let world = try await ReinstallWorld()
        let rome = try await world.make([NewAlbum("Rom", in: ["Reisen"], photos(0..<10))])
        try await world.userDeletes("Reisen/Rom")
        for _ in 0..<10 { try await world.open() }
        #expect(try await deletionsNoted(world) == 1)
        try await world.userMakes("Rom", in: ["Reisen"], photos(0..<10))
        for _ in 0..<3 { try await world.open() }
        #expect(try await deletionsNoted(world) == 1)
        try await reference.checkAlbumist(world, history: [Line(rome, [], 0)], own: [], "the user's own")
        try await world.undoIfOffered(rome)
        try await reference.checkPhotos(world, albums: ["Reisen/Rom": Set(0..<10)], folders: ["Reisen"], "taken back")
    }

    @Test("1.G3: an album that only stayed for a photo of the user's stays theirs")
    func anAlbumLeftToTheUser() async throws {
        let world = try await ReinstallWorld()
        let rome = try await world.make([NewAlbum("Rom", photos(0..<10))])
        try await world.userAdds([50], to: "Rom")
        try await world.undo(rome)
        try await misses(["Rom"], in: world)
        try await reference.checkPhotos(world, albums: ["Rom": [50]], folders: [], "there again")
        try await reference.checkAlbumist(world, history: [], own: [], "there again")
    }

    @Test("1.G6: a photo the user took out and put back is theirs")
    func aPhotoTheUserPutBack() async throws {
        let world = try await ReinstallWorld()
        let rome = try await world.make([NewAlbum("Rom", photos(0..<10))])
        try await world.userTakesOut([3], of: "Rom")
        try await world.open()
        try await world.userAdds([3], to: "Rom")
        try await world.open()
        try await misses(["Rom"], in: world)
        try await world.undo(rome)
        try await reference.checkPhotos(world, albums: ["Rom": [3]], folders: [], "taken back")
    }

}

// MARK: Random histories

extension MissingAlbumTests {
    /// The main rule with random histories (`ReinstallCampaignTests`): two iPhones where the same happens; on one, albums are missing
    /// now and then while Albumist is opened, and are there again. All else is the same: albums, folders, what is Albumist's, the
    /// history, every "Rückgängig" and what the user said.
    @Test func missingNowAndThenChangesNothing() async throws {
        var missed = 0, compared = 0
        for seed in ReinstallCampaignTests.seeds {
            var rng = ReinstallCampaignTests.Random(seed: seed)
            let stays = try await ReinstallWorld(photos: 60), goes = try await ReinstallWorld(photos: 60)
            var staying: [AlbumistID] = [], going: [AlbumistID] = [], story: [String] = [], undoable: [Int] = []
            for step in 0..<Int.random(in: 4...14, using: &rng) {
                let act = ReinstallCampaignTests.act(&rng, paths: try await stays.albums().keys.sorted(), try await stays.folders().sorted(),
                                                     changes: undoable, step: step)
                // What is cut off waits for the user, and the check leaves its albums alone until then.
                if act.isCutOff { continue }
                story.append("\(act)")
                if let change = try await ReinstallCampaignTests.carryOut(act, in: stays, changes: staying) { staying.append(change) }
                if let change = try await ReinstallCampaignTests.carryOut(act, in: goes, changes: going) { going.append(change) }
                try await stays.open()
                try await goes.open()
                let paths = try await goes.albums().keys.sorted().filter { _ in Int.random(in: 0..<3, using: &rng) == 0 }
                if !paths.isEmpty {
                    story.append("(missing: \(paths))")
                    missed += paths.count
                    try await misses(paths, in: goes)
                }
                let expected = try await ReinstallCampaignTests.undoes(stays, staying), found = try await ReinstallCampaignTests.undoes(goes, going)
                compared += expected.count
                undoable = expected.keys.sorted()
                let here = try await Self.picture(of: stays), there = try await Self.picture(of: goes)
                let isSame = expected == found && here == there
                #expect(isSame, "seed \(seed), step \(step): \(story.joined(separator: "; "))")
                if !isSame { break }
            }
        }
        #expect(missed > ReinstallCampaignTests.seeds.count && compared > ReinstallCampaignTests.seeds.count, "\(missed) missing, \(compared) undos")
    }

    private struct Picture: Equatable {
        var albums: [String: Set<Int>], folders: Set<String>, own: Set<String>, history: [[String]], counts: [Int], said: Set<String>
    }

    private static func picture(of world: ReinstallWorld) async throws -> Picture {
        let rows = try await world.history()
        return Picture(albums: try await world.albums(), folders: try await world.folders(), own: try await world.ownAlbums(),
                       history: rows.map(\.albums), counts: rows.map(\.photos),
                       said: Set(try await world.store.overrides().map { "\($0.scope) \($0.decision)" }))
    }
}
