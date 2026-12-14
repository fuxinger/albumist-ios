import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// K6 (`UndoCampaignTests`): the end each seed expects after the undo, and how the library differs from it.
extension UndoCampaignTests {
    struct Expected {
        var present: [CollectionID: CollectionSnapshot] = [:]
        /// Albums whose presence or photos cannot be judged (photos in `UserModel.unclear`).
        var loose: [CollectionID: Set<AssetID>] = [:]
    }

    /// The library before the change, right after it ran (or was cut off), and right before the undo.
    struct Moments {
        let before: CollectionInventory
        let after: CollectionInventory
        let edited: CollectionInventory
    }

    /// What differs from the expected end, in words: not explained (`unexplained`), the photos and collections the app
    /// names (`named`), and the known finding K6-1 (`known`).
    struct Differences {
        var unexplained: [String] = []
        var named = 0
        var known: [String] = []
    }

    // MARK: The expected end

    /// - Parameters:
    ///   - before: the library before the change; `after`: right after it ran (or was cut off); `edited`: right before the undo.
    static func expected(before: CollectionInventory, after: CollectionInventory, edited: CollectionInventory, model: UserModel) -> Expected {
        let moments = Moments(before: before, after: after, edited: edited)
        var result = Expected()
        expectTheUsers(moments, model, into: &result)
        // The user's own new albums and folders: as the user left them.
        for id in model.made where !model.deleted.contains(id) {
            if let c = edited[id] { result.present[id] = c }
        }
        expectAlbumistsAlbums(moments, model, into: &result)
        expectAlbumistsFolders(moments, model, into: &result)
        return result
    }

    /// The user's albums and folders from before.
    static func expectTheUsers(_ moments: Moments, _ model: UserModel, into result: inout Expected) {
        for (id, b) in moments.before.collections where !model.deleted.contains(id) {
            // Not in `edited` although the user did not delete it: the change deleted one of the user's (expected all the same).
            var e = b
            // A name or place the user gave back to what the change left is no change of theirs: Photos shows none.
            e.title = model.titles[id].flatMap { $0 == moments.after[id]?.title ? nil : $0 } ?? b.title
            if let parent = model.parents[id], parent != moments.after[id]?.parentID {
                e.parentID = parent
            } else if let old = b.parentID, moments.edited[old] == nil, let now = moments.edited[id] {
                e.parentID = now.parentID // Moved by Albumist out of a folder the user deleted since: no way back.
            }
            if b.kind == .userAlbum {
                var members = b.assetIDs
                for (asset, put) in model.choice[id] ?? [:] { if put { members.insert(asset) } else { members.remove(asset) } }
                e.assetIDs = members
                if let loose = model.unclear[id], !loose.isEmpty { result.loose[id] = loose }
            }
            result.present[id] = e
        }
    }

    /// Albumist's albums: only with the user's own photos in them.
    static func expectAlbumistsAlbums(_ moments: Moments, _ model: UserModel, into result: inout Expected) {
        for (id, a) in moments.after.collections where moments.before[id] == nil && a.kind != .folder && !model.deleted.contains(id) {
            guard let now = moments.edited[id] else { continue }
            let loose = model.unclear[id] ?? []
            let own = Set((model.choice[id] ?? [:]).filter { $0.value }.keys).subtracting(loose).intersection(now.assetIDs)
            if !loose.isEmpty { result.loose[id] = loose }
            guard !own.isEmpty else { continue }
            var e = now
            e.assetIDs = own
            result.present[id] = e
        }
    }

    /// Albumist's folders: only with something in them that stays (inner folders first).
    static func expectAlbumistsFolders(_ moments: Moments, _ model: UserModel, into result: inout Expected) {
        var folders = moments.after.collections.values.filter {
            moments.before[$0.id] == nil && $0.kind == .folder && !model.deleted.contains($0.id)
        }
        var changed = true
        while changed {
            changed = false
            for f in folders where result.present[f.id] == nil {
                guard let now = moments.edited[f.id] else { continue }
                if result.present.values.contains(where: { $0.parentID == f.id }) {
                    result.present[f.id] = now
                    changed = true
                }
            }
            folders.removeAll { result.present[$0.id] != nil }
        }
    }

    // MARK: The differences

    /// Everything that differs between the library and the expected end, in words; `remainder` may explain some of it.
    /// - Parameter unnoted: albums and folders the cut-off change made whose id its journal lacks (the write inside the
    ///   change failed): left behind and not named when the user renamed or moved them, or made one of the same name in the
    ///   same place, before the undo (finding K6-1, reported as a known issue).
    static func differences(_ actual: CollectionInventory, _ expected: Expected, remainder: UndoRemainder,
                            unnoted: Set<CollectionID> = []) -> Differences {
        let comparison = Comparison(actual: actual, expected: expected, adopted: Set(remainder.collections.map(\.id)), unnoted: unnoted)
        var namedPhotos: [CollectionID: Set<AssetID>] = [:]
        for p in remainder.photos { namedPhotos[p.album, default: []].formUnion(p.assets) }
        var found = Differences()
        for (id, e) in expected.present.sorted(by: { $0.key < $1.key }) {
            comparison.compare(id, e, named: namedPhotos[id] ?? [], into: &found)
        }
        // Left behind: albums and folders that should be gone.
        for (id, a) in actual.collections.sorted(by: { $0.key < $1.key }) where expected.present[id] == nil {
            comparison.judgeLeftBehind(id, a, into: &found)
        }
        // Named although not left: the app's words say more than is there.
        for c in remainder.collections where actual[c.id] == nil { found.unexplained.append("named but gone \(c.id.rawValue)") }
        return found
    }

    /// The library after the undo next to the expected end, with what the app names (`adopted`) and the ids the journal of
    /// a cut-off change lacks (`unnoted`).
    struct Comparison {
        let actual: CollectionInventory
        let expected: Expected
        let adopted: Set<CollectionID>
        let unnoted: Set<CollectionID>

        /// One that should be there: its name, folder, kind and photos (photos the app names are explained).
        func compare(_ id: CollectionID, _ e: CollectionSnapshot, named: Set<AssetID>, into found: inout Differences) {
            guard let a = actual[id] else { found.unexplained.append("missing \(id.rawValue) \"\(e.title)\""); return }
            if a.title != e.title { found.unexplained.append("title \(id.rawValue): \"\(a.title)\" expected \"\(e.title)\"") }
            if a.parentID != e.parentID {
                found.unexplained.append("folder \(id.rawValue): \(a.parentID?.rawValue ?? "top") expected \(e.parentID?.rawValue ?? "top")")
            }
            if a.kind != e.kind || a.capabilities != e.capabilities { found.unexplained.append("kind \(id.rawValue)") }
            let loose = expected.loose[id] ?? []
            let extra = a.assetIDs.subtracting(e.assetIDs).subtracting(loose)
            let missing = e.assetIDs.subtracting(a.assetIDs).subtracting(loose)
            let explained = extra.intersection(named)
            found.named += explained.count
            if !extra.subtracting(explained).isEmpty {
                found.unexplained.append("extra photos in \(id.rawValue): \(extra.subtracting(explained).map(\.rawValue).sorted())")
            }
            if !missing.isEmpty { found.unexplained.append("photos missing in \(id.rawValue): \(missing.map(\.rawValue).sorted())") }
        }

        /// One that should be gone: named by the app, holding only unclear photos, a folder holding only what is explained,
        /// the known finding K6-1, or a problem.
        func judgeLeftBehind(_ id: CollectionID, _ a: CollectionSnapshot, into found: inout Differences) {
            if adopted.contains(id) { found.named += 1; return }
            if let loose = expected.loose[id], a.kind != .folder, a.assetIDs.isSubset(of: loose) { return }
            // A folder that holds only what is explained (a named album, an album with unclear photos) may stay.
            if a.kind == .folder {
                let content = inside(id)
                let explainedInside = content.allSatisfy { c in
                    adopted.contains(c.id) || expected.present[c.id] == nil && expected.loose[c.id] != nil || isHolder(c.id)
                }
                if !content.isEmpty && explainedInside { return }
            }
            let words = "left behind \(id.rawValue) \"\(a.title)\" (\(a.kind.rawValue), \(a.assetIDs.count) photos)"
            if isUnnoted(id) { found.known.append(words) } else { found.unexplained.append(words) }
        }

        func inside(_ id: CollectionID) -> [CollectionSnapshot] { actual.collections.values.filter { $0.parentID == id } }

        /// Left behind because its id never reached the journal, or a folder holding only such.
        func isUnnoted(_ id: CollectionID) -> Bool {
            guard expected.present[id] == nil, let c = actual[id] else { return false }
            if unnoted.contains(id) { return true }
            guard c.kind == .folder else { return false }
            let content = inside(id)
            return !content.isEmpty && content.allSatisfy { isUnnoted($0.id) }
        }

        func isHolder(_ id: CollectionID) -> Bool {
            guard actual[id]?.kind == .folder, expected.present[id] == nil else { return false }
            let content = inside(id)
            return !content.isEmpty && content.allSatisfy { adopted.contains($0.id) || expected.loose[$0.id] != nil || isHolder($0.id) }
        }
    }
}
