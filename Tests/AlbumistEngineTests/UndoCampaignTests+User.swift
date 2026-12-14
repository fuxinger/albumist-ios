import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// K6 (`UndoCampaignTests`): the user in Photos between a change and its undo.
extension UndoCampaignTests {
    /// What the user's changes work on: the library, the store for the album check (nil: no album check), every photo,
    /// and per album the photos Albumist's change put there.
    struct UserScene {
        let library: InMemoryPhotoLibrary
        let store: AlbumistStore?
        let assets: [AssetID]
        let albumistAdded: [CollectionID: Set<AssetID>]
    }

    /// Per album: the photos that are there after the change and were not before.
    static func albumistAdded(before: CollectionInventory, after: CollectionInventory) -> [CollectionID: Set<AssetID>] {
        var added: [CollectionID: Set<AssetID>] = [:]
        for (id, a) in after.collections where a.kind != .folder {
            let extra = a.assetIDs.subtracting(before[id]?.assetIDs ?? [])
            if !extra.isEmpty { added[id] = extra }
        }
        return added
    }

    static func move(_ id: CollectionID, to parent: CollectionID?, in inv: inout CollectionInventory) {
        guard var c = inv[id] else { return }
        if let old = c.parentID, var p = inv[old] { p.childIDs.removeAll { $0 == id }; inv.upsert(p) }
        c.parentID = parent
        inv.upsert(c)
        if let parent, var p = inv[parent] { p.childIDs.append(id); inv.upsert(p) }
    }

    /// Like Photos: a folder goes with everything in it.
    static func delete(_ id: CollectionID, in inv: inout CollectionInventory) -> Set<CollectionID> {
        guard let c = inv[id] else { return [] }
        if let parent = c.parentID, var p = inv[parent] { p.childIDs.removeAll { $0 == id }; inv.upsert(p) }
        var gone: Set<CollectionID> = []
        var doomed = [id]
        while let next = doomed.popLast() {
            doomed.append(contentsOf: inv.collections.values.filter { $0.parentID == next }.map(\.id))
            inv.remove(next)
            gone.insert(next)
        }
        return gone
    }

    /// `count` random changes in Photos, each one of: photos out, in or back; rename; move; delete; a new album of the
    /// user's; the album check (only with a store).
    static func userEdits(_ rng: inout Random, count: Int, scene: UserScene, model: inout UserModel) async throws {
        for _ in 0..<count {
            var inv = try await scene.library.currentInventory()
            let roll = Int.random(in: 0..<13, using: &rng)
            guard roll < 12 else {
                // The album check runs (the overview refreshed): what the user took out is seen as taken out.
                guard let store = scene.store else { continue }
                _ = try await ManagedAlbumCheck(store: store, library: scene.library, pause: .zero).run(access: .full)
                model.takenOutUnseen = [:]
                model.edits.append("check")
                continue
            }
            guard edit(roll, &rng, inv: &inv, scene: scene, model: &model) else { continue }
            let changed = inv
            await scene.library.userEdit { $0 = changed }
        }
    }

    /// One change of the user's on `inv`; false when it found nothing to change (Photos is not touched then).
    static func edit(_ roll: Int, _ rng: inout Random, inv: inout CollectionInventory, scene: UserScene, model: inout UserModel) -> Bool {
        switch roll {
        case 0, 1: takeOut(&rng, inv: &inv, scene: scene, model: &model)
        case 2, 3: putIn(&rng, inv: &inv, scene: scene, model: &model)
        case 4: rename(&rng, inv: &inv, model: &model)
        case 5, 6: moveAlbum(&rng, inv: &inv, model: &model)
        case 7: deleteOne(&rng, inv: &inv, model: &model)
        case 8, 9: makeOwn(&rng, inv: &inv, scene: scene, model: &model)
        default: putBack(&rng, inv: &inv, model: &model)
        }
    }

    /// The albums the user can change: their own and the ones Albumist made.
    static func editable(_ inv: CollectionInventory) -> [CollectionSnapshot] { inv.albums.filter { $0.kind == .userAlbum } }

    static func takeOut(_ rng: inout Random, inv: inout CollectionInventory, scene: UserScene, model: inout UserModel) -> Bool {
        guard let album = rng.pick(editable(inv)), !album.assetIDs.isEmpty else { return false }
        // Sorted first: a set's order changes from launch to launch, the same seed takes the same photos out.
        let out = Set(album.assetIDs.sorted().shuffled(using: &rng).prefix(Int.random(in: 1...3, using: &rng)))
        var a = album
        a.assetIDs.subtract(out)
        inv.upsert(a)
        for asset in out {
            model.choice[album.id, default: [:]][asset] = false
            if scene.albumistAdded[album.id]?.contains(asset) == true { model.takenOutUnseen[album.id, default: []].insert(asset) }
        }
        model.edits.append("out \(album.id.rawValue) \(out.map(\.rawValue).sorted())")
        return true
    }

    static func putIn(_ rng: inout Random, inv: inout CollectionInventory, scene: UserScene, model: inout UserModel) -> Bool {
        guard let album = rng.pick(editable(inv)) else { return false }
        let candidates = scene.assets.filter { !album.assetIDs.contains($0) }
        guard !candidates.isEmpty else { return false }
        let put = Set(candidates.shuffled(using: &rng).prefix(Int.random(in: 1...3, using: &rng)))
        var a = album
        a.assetIDs.formUnion(put)
        inv.upsert(a)
        for asset in put {
            model.choice[album.id, default: [:]][asset] = true
            if model.takenOutUnseen[album.id]?.contains(asset) == true { model.unclear[album.id, default: []].insert(asset) }
        }
        model.edits.append("in \(album.id.rawValue) \(put.map(\.rawValue).sorted())")
        return true
    }

    static func rename(_ rng: inout Random, inv: inout CollectionInventory, model: inout UserModel) -> Bool {
        guard let c = rng.pick(editable(inv) + inv.folders) else { return false }
        let title = rng.chance(30) ? "Sommer" : "Umbenannt \(Int.random(in: 0..<100, using: &rng))"
        guard title != c.title else { return false } // the same name again changes nothing in Photos
        var renamed = c
        renamed.title = title
        inv.upsert(renamed)
        model.titles[c.id] = title
        model.edits.append("rename \(c.id.rawValue) → \(title)")
        return true
    }

    static func moveAlbum(_ rng: inout Random, inv: inout CollectionInventory, model: inout UserModel) -> Bool {
        guard let album = rng.pick(editable(inv)) else { return false }
        let target: CollectionID? = rng.chance(30) ? nil : rng.pick(inv.folders)?.id
        guard target != album.parentID else { return false }
        move(album.id, to: target, in: &inv)
        model.parents[album.id] = .some(target)
        model.edits.append("move \(album.id.rawValue) → \(target?.rawValue ?? "top")")
        return true
    }

    static func deleteOne(_ rng: inout Random, inv: inout CollectionInventory, model: inout UserModel) -> Bool {
        guard let c = rng.pick(inv.collections.values.sorted { $0.id < $1.id }), c.kind == .userAlbum || c.kind == .folder else {
            return false
        }
        let gone = delete(c.id, in: &inv)
        model.deleted.formUnion(gone)
        model.edits.append("delete \(c.id.rawValue) (\(gone.count))")
        return true
    }

    /// A new album of the user's, at the top or in a folder (also one of Albumist's).
    static func makeOwn(_ rng: inout Random, inv: inout CollectionInventory, scene: UserScene, model: inout UserModel) -> Bool {
        let parent: CollectionID? = rng.chance(30) ? nil : rng.pick(inv.folders)?.id
        let number = model.made.count
        let id = CollectionID("user-new-\(number)")
        let members = Set(scene.assets.shuffled(using: &rng).prefix(Int.random(in: 0...3, using: &rng)))
        inv.upsert(CollectionSnapshot(id: id, title: rng.chance(30) ? "Rom 2024" : "Eigenes \(number + 1)", parentID: nil, assetIDs: members))
        move(id, to: parent, in: &inv)
        model.made.insert(id)
        model.edits.append("new \(id.rawValue) in \(parent?.rawValue ?? "top") with \(members.count)")
        return true
    }

    /// A photo the user took out goes back into the same album (theirs now, if the album check saw it out).
    static func putBack(_ rng: inout Random, inv: inout CollectionInventory, model: inout UserModel) -> Bool {
        let taken = editable(inv).compactMap { album -> (CollectionSnapshot, [AssetID])? in
            let out = (model.choice[album.id] ?? [:]).filter { !$0.value && !album.assetIDs.contains($0.key) }.map(\.key)
            return out.isEmpty ? nil : (album, out.sorted())
        }
        guard let (album, out) = rng.pick(taken) else { return false }
        let back = Set(out.shuffled(using: &rng).prefix(Int.random(in: 1...out.count, using: &rng)))
        var a = album
        a.assetIDs.formUnion(back)
        inv.upsert(a)
        for asset in back {
            model.choice[album.id, default: [:]][asset] = true
            if model.takenOutUnseen[album.id]?.contains(asset) == true { model.unclear[album.id, default: []].insert(asset) }
        }
        model.edits.append("back \(album.id.rawValue) \(back.map(\.rawValue).sorted())")
        return true
    }
}
