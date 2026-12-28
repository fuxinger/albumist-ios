import Foundation
import Testing
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// A173 with random histories: two iPhones where the same happens, on one Albumist is deleted and installed again every now and
/// then. "Rückgängig" has to do exactly the same on both: the reference is the app that was never deleted, so nothing here
/// repeats the rules of the memory. A failure names its seed; `ALBUMIST_REINSTALL_SEEDS=1000-1999` runs others.
@Suite("A173 campaign: deleted now and then or never, undo does the same")
struct ReinstallCampaignTests {
    struct Random: RandomNumberGenerator {
        var state: UInt64
        init(seed: Int) { state = UInt64(seed) &* 0xD1B5_4A32_D192_ED03 &+ 0x1D87_2B41 }
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func pick<T>(_ values: [T]) -> T { values[Int.random(in: 0..<values.count, using: &self)] }
        mutating func any<T>(_ values: [T]) -> T? { values.randomElement(using: &self) }
        mutating func photos(_ count: ClosedRange<Int>, of all: Int = 60) -> [Int] {
            Array((0..<all).shuffled(using: &self).prefix(Int.random(in: count, using: &self)))
        }
    }

    enum Act: CustomStringConvertible {
        case make([ReinstallWorld.NewAlbum]), interrupted([ReinstallWorld.NewAlbum], Int, HidingLibrary.Death), add([Int], String), undo(Int)
        /// "Album entfernen", and whether that is taken back at once: it does not come back after a new installation.
        case remove(String, isTakenBack: Bool)
        case userMakes(String, [String], [Int]), userAdds([Int], String), userTakesOut([Int], String), userRenames(String, String)
        case userMoves(String, String?), userDeletes(String), userDeletesPhotos([Int])
        /// "Album entfernen" right after the photos left the album, or "Rückgängig" anywhere, is cut off, and the app is deleted
        /// without having been opened again. Before that, the user puts photos into an album by hand.
        case removeCutOff(String, putBack: [Int]), undoCutOff(Int, Int, HidingLibrary.Death, putBack: [Int], into: String)
        /// The clock of the iPhone is put this many hours off: a later change can then carry an earlier time.
        case clock(Int)

        var description: String {
            switch self {
            case .make(let a): "make \(a.map { "\($0.folders)/\($0.title) \($0.photos.sorted())" })"
            case .interrupted(let a, let n, let death): "cut off after \(n) (\(death)) \(a.map { "\($0.folders)/\($0.title) \($0.photos.sorted())" })"
            case .add(let p, let path): "add \(p.sorted()) to \(path)"
            case .undo(let n): "undo #\(n)"
            case .remove(let path, let isTakenBack): "Album entfernen \(path)\(isTakenBack ? ", taken back" : "")"
            case .userMakes(let t, let f, let p): "user makes \(f)/\(t) \(p.sorted())"
            case .userAdds(let p, let path): "user adds \(p.sorted()) to \(path)"
            case .userTakesOut(let p, let path): "user takes \(p.sorted()) out of \(path)"
            case .userRenames(let path, let t): "user renames \(path) to \(t)"
            case .userMoves(let path, let f): "user moves \(path) to \(f ?? "the top")"
            case .userDeletes(let path): "user deletes \(path)"
            case .userDeletesPhotos(let p): "user deletes photos \(p.sorted())"
            case .removeCutOff(let path, let p): "Album entfernen \(path) cut off, user puts \(p.sorted()) in"
            case .undoCutOff(let n, let writes, let death, let p, let path):
                "undo #\(n) cut off after \(writes) (\(death)), user puts \(p.sorted()) into \(path)"
            case .clock(let hours): "clock \(hours) h off"
            }
        }

        /// The app is deleted at once, without having been opened again.
        var isCutOff: Bool {
            switch self {
            case .interrupted, .removeCutOff, .undoCutOff: true
            default: false
            }
        }
    }

    static func act(_ rng: inout Random, paths albums: [String], _ folders: [String], changes: [Int], step: Int) -> Act {
        func new(_ rng: inout Random) -> [ReinstallWorld.NewAlbum] {
            (0..<Int.random(in: 1...3, using: &rng)).map { n in
                ReinstallWorld.NewAlbum("\(rng.pick(["Rom", "Paris", "Wien"])) \(step)\(n)",
                                        in: rng.pick([[], ["Reisen"], ["Reisen", "Italien"], ["Orte"]]), rng.photos(1...12))
            }
        }
        let album = rng.any(albums), change = rng.any(changes), place = rng.any(albums + folders)
        // Each with its weight; what there is nothing for yet falls out.
        let choices: [(weight: Int, act: Act?)] = [
            (5, .make(new(&rng))),
            (1, .interrupted(new(&rng), Int.random(in: 0...6, using: &rng), rng.pick(HidingLibrary.Death.allCases))),
            (3, album.map { .add(rng.photos(1...14), $0) }),
            (5, change.map { .undo($0) }),
            (1, .userMakes("Mein \(step)", rng.pick([[], ["Reisen"], ["Reisen", "Italien"], ["Privat"]]), rng.photos(0...6))),
            (2, album.map { .userAdds(rng.photos(1...4), $0) }),
            (2, album.map { .userTakesOut(rng.photos(1...30), $0) }),
            (1, place.map { .userRenames($0, "Neu \(step)") }),
            (1, album.map { .userMoves($0, rng.any(folders)) }),
            (1, place.map { .userDeletes($0) }),
            (1, .userDeletesPhotos(rng.photos(1...3))),
            (1, album.map { .remove($0, isTakenBack: Int.random(in: 0..<3, using: &rng) == 0) }),
            (2, .clock(Int.random(in: -48...48, using: &rng))),
            (1, album.map { .removeCutOff($0, putBack: rng.photos(5...20)) }),
            // Not `.applied`: Photos did it, Albumist never heard. Only the app that was not deleted can look, so there the two may
            // differ: what is not confirmed is still open after a new installation.
            (2, change.flatMap { change in
                album.map { .undoCutOff(change, Int.random(in: 0...3, using: &rng), rng.pick([.before, .noted]), putBack: rng.photos(5...20), into: $0) }
            }),
        ]
        return rng.pick(choices.flatMap { choice in choice.act.map { Array(repeating: $0, count: choice.weight) } ?? [] })
    }

    /// Carries out `act`; returns the change it made.
    static func carryOut(_ act: Act, in world: ReinstallWorld, changes: [AlbumistID]) async throws -> AlbumistID? {
        switch act {
        case .make(let albums): return try await world.make(albums)
        case .interrupted(let albums, let writes, let death):
            return try await world.makeInterrupted(albums, afterWrites: writes, at: death)
        case .add(let photos, let path): return try await world.add(photos, to: path)
        case .undo(let index): try await world.undoIfOffered(changes[index])
        case .remove(let path, let isTakenBack):
            if let removal = try await world.remove(path), isTakenBack { try await world.undo(removal) }
        case .removeCutOff(let path, let photos):
            try await world.removeInterrupted(path)
            try await world.userPutsBack(photos, to: path)
        case .undoCutOff(let index, let writes, let death, let photos, let path):
            try await world.undoInterrupted(changes[index], afterWrites: writes, at: death)
            try await world.userPutsBack(photos, to: path)
        case .clock(let hours): await world.setClock(off: TimeInterval(hours) * 3600)
        default: try await carryOutByHand(act, in: world)
        }
        return nil
    }

    /// What the user does in Photos.
    private static func carryOutByHand(_ act: Act, in world: ReinstallWorld) async throws {
        switch act {
        case .userMakes(let title, let folders, let photos): try await world.userMakes(title, in: folders, photos)
        case .userAdds(let photos, let path): try await world.userAdds(photos, to: path)
        case .userTakesOut(let photos, let path): try await world.userTakesOut(photos, of: path)
        case .userRenames(let path, let title): try await world.userRenames(path, to: title)
        case .userMoves(let path, let folder): try await world.userMoves(path, to: folder)
        case .userDeletes(let path): try await world.userDeletes(path)
        case .userDeletesPhotos(let photos): try await world.userDeletesPhotos(photos)
        default: Issue.record("nobody carries out \(act)")
        }
    }

    /// What the undo of a change would do to albums, and to folders together with an album: an undo of folders alone is not
    /// offered after a new installation (the change did not change an album any more).
    static func undoes(_ world: ReinstallWorld, _ changes: [AlbumistID]) async throws -> [Int: Set<PlannedOperation>] {
        let inventory = try await world.library.currentInventory()
        var result: [Int: Set<PlannedOperation>] = [:]
        for (index, change) in changes.enumerated() {
            guard let steps = try await world.undoPlan(change)?.steps.map(\.operation) else { continue }
            let touchesAlbum = steps.contains { if case .deleteCollection(let id, _) = $0 { inventory[id]?.kind == .userAlbum } else { true } }
            if touchesAlbum { result[index] = Set(steps) }
        }
        return result
    }

    /// Whether the undos match. One difference is allowed: a photo of a change the user, or an undo that was cut off, had taken
    /// out before Albumist was deleted, and a later change put in again. The mark of a photo that is not in its album names nobody, so the first
    /// change has lost it, and the undo of the later one takes it out as it put it in; without the deletion it would stay for
    /// the first one.
    static func isSame(_ expected: Set<PlannedOperation>, _ found: Set<PlannedOperation>, takenOut: [CollectionID: Set<AssetID>],
                       added: [CollectionID: Set<AssetID>]) -> Bool {
        func split(_ steps: Set<PlannedOperation>) -> (rest: Set<PlannedOperation>, photos: [CollectionID: Set<AssetID>]) {
            var rest = steps, photos: [CollectionID: Set<AssetID>] = [:]
            for case .removeAssets(let album, let assets) in steps {
                rest.remove(.removeAssets(album: album, assets: assets))
                photos[album, default: []].formUnion(assets)
            }
            return (rest, photos)
        }
        let one = split(expected), other = split(found)
        return one.rest == other.rest && Set(one.photos.keys).union(other.photos.keys).allSatisfy { album in
            let here = one.photos[album] ?? [], there = other.photos[album] ?? []
            return here.isSubset(of: there)
                && there.subtracting(here).isSubset(of: (takenOut[album] ?? []).intersection(added[album] ?? []))
        }
    }

    /// The photos that have left an album since `before`.
    static func photosGone(from before: [String: Set<Int>], in world: ReinstallWorld) async throws -> [CollectionID: Set<AssetID>] {
        var gone: [CollectionID: Set<AssetID>] = [:]
        for (path, now) in try await world.albums() {
            gone[try await world.find(path)] = Set((before[path] ?? []).subtracting(now).map(ReinstallWorld.photo))
        }
        return gone
    }

    static let seeds: ClosedRange<Int> = {
        let ends = ProcessInfo.processInfo.environment["ALBUMIST_REINSTALL_SEEDS"]?.split(separator: "-").compactMap { Int($0) } ?? []
        return ends.count == 2 && ends[0] <= ends[1] ? ends[0]...ends[1] : 0...59
    }()

    /// "Nur Erledigtes behalten" removes an album that got no photo, with a folder made for it (Z643). After a new installation nobody was asked,
    /// so it stays there until the undo or the user removes it: here the user does. False when an album with photos went.
    static func tidies(_ stays: ReinstallWorld, asIn goes: ReinstallWorld) async throws -> Bool {
        let left = try await stays.albums(), folders = try await stays.folders()
        try await stays.keepInterrupted()
        let kept = try await stays.albums(), foldersKept = try await stays.folders()
        for (path, photos) in left.sorted(by: { $0.key < $1.key }) where photos.isEmpty && kept[path] == nil { try await goes.userDeletes(path) }
        for path in folders.subtracting(foldersKept).sorted(by: >) { try await goes.userDeletes(path) }
        return left.allSatisfy { $0.value.isEmpty || kept[$0.key] != nil }
    }

    @Test func undoDoesTheSameWhetherTheAppWasDeletedOrNot() async throws {
        var reinstalled = 0, compared = 0, allowed = 0
        for seed in Self.seeds {
            var rng = Random(seed: seed)
            let stays = try await ReinstallWorld(photos: 60), goes = try await ReinstallWorld(photos: 60)
            var staying: [AlbumistID] = [], going: [AlbumistID] = []
            var story: [String] = [], undoable: [Int] = [], takenOut: [CollectionID: Set<AssetID>] = [:]
            for step in 0..<Int.random(in: 4...14, using: &rng) {
                let inventory = try await stays.albums()
                let act = Self.act(&rng, paths: inventory.keys.sorted(), try await stays.folders().sorted(), changes: undoable, step: step)
                story.append("\(act)")
                if case .userTakesOut(let photos, let path) = act, let numbers = inventory[path] {
                    let album = try await stays.find(path)
                    takenOut[album, default: []].formUnion(numbers.intersection(photos).map(ReinstallWorld.photo))
                }
                if let change = try await Self.carryOut(act, in: stays, changes: staying) { staying.append(change) }
                if case .undoCutOff = act { takenOut.merge(try await Self.photosGone(from: inventory, in: stays)) { $0.union($1) } }
                if let change = try await Self.carryOut(act, in: goes, changes: going) { going.append(change) }
                let isCutOff = act.isCutOff
                if isCutOff || Int.random(in: 0..<3, using: &rng) == 0 {
                    story.append(isCutOff ? "(deleted, installed again; the other keeps what was cut off)" : "(deleted, installed again)")
                    reinstalled += 1
                    try await goes.deleteApp()
                    try await goes.installAgain()
                    try await stays.open()
                    #expect(try await Self.tidies(stays, asIn: goes), "seed \(seed), step \(step): an album with photos went")
                }
                let expected = try await Self.undoes(stays, staying), found = try await Self.undoes(goes, going)
                compared += expected.count
                // Only what is the same on both is undone, so that both go on with the same albums.
                undoable = expected.keys.filter { expected[$0] == found[$0] }.sorted()
                var isUndoSame = true
                for index in staying.indices where isUndoSame && expected[index] != found[index] {
                    let added = try await stays.store.plan(staying[index])?.wantedMembers() ?? [:]
                    isUndoSame = Self.isSame(expected[index] ?? [], found[index] ?? [], takenOut: takenOut, added: added)
                    allowed += 1
                }
                let there = try await stays.albums(), here = try await goes.albums()
                let isSame = isUndoSame && there == here
                #expect(isSame, "seed \(seed), step \(step): \(story.joined(separator: "; ")); never deleted: \(expected); deleted: \(found)")
                if !isSame { break }
            }
        }
        #expect(reinstalled > Self.seeds.count && compared > Self.seeds.count, "\(reinstalled) installations, \(compared) undos")
        #expect(allowed * 50 < compared, "\(allowed) of \(compared) undos differ in photos taken out before")
    }
}
