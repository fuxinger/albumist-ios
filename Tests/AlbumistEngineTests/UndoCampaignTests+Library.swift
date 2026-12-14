import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// K6 (`UndoCampaignTests`): the library before, the decisions, and the app's own steps (plan, finalize, undo).
extension UndoCampaignTests {
    // MARK: The library before

    static func library(_ rng: inout Random) -> (assets: [AssetID], before: CollectionInventory) {
        let count = Int.random(in: 20...240, using: &rng)
        let assets = (0..<count).map { AssetID("k6-\($0)") }
        var collections: [CollectionSnapshot] = []
        var folders: [CollectionID] = []
        let folderTitles = ["Reisen", "Italien", "Familie", "Albumist", "Orte", "Frankreich"]
        for i in 0..<Int.random(in: 0...4, using: &rng) {
            let parent: CollectionID? = folders.isEmpty || rng.chance(50) ? nil : rng.pick(folders)
            let id = CollectionID("uf-\(i)")
            collections.append(CollectionSnapshot(id: id, title: rng.pick(folderTitles)!, kind: .folder, parentID: parent))
            folders.append(id)
        }
        let albumTitles = ["Sommer", "Rom 2024", "Paris", "Mein Album", "Italien", "Wien, Mai 2025", "Hochzeit"]
        for i in 0..<Int.random(in: 0...7, using: &rng) {
            let roll = Int.random(in: 0..<10, using: &rng)
            let kind: CollectionKind = roll == 0 ? .smartAlbum : roll == 1 ? .restrictedAlbum : .userAlbum
            let parent: CollectionID? = kind != .userAlbum || folders.isEmpty || rng.chance(50) ? nil : rng.pick(folders)
            let members = Set(assets.shuffled(using: &rng).prefix(Int.random(in: 0...max(1, count / 3), using: &rng)))
            collections.append(CollectionSnapshot(id: CollectionID("ua-\(i)"), title: rng.pick(albumTitles)!, kind: kind,
                                                  capabilities: kind == .userAlbum ? .all : [], parentID: parent, assetIDs: members))
        }
        return (assets, withChildren(CollectionInventory(collections)))
    }

    /// `childIDs` of every folder from the `parentID`s (the in-memory library keeps both).
    static func withChildren(_ inventory: CollectionInventory) -> CollectionInventory {
        var result = inventory
        for folder in inventory.folders {
            var f = folder
            f.childIDs = inventory.collections.values.filter { $0.parentID == folder.id }.map(\.id).sorted()
            result.upsert(f)
        }
        return result
    }

    /// - Parameter renamesAndMoves: also "rename" and "move" an album of the user's, and a merge with a new name. The app's
    ///   screens of 1.0 make neither (`ProposalDecision.recommended`, `AlbumChoice`, `AppModel` merge with `title: nil`); the
    ///   planner and the undo still handle them (decisions stored earlier).
    static func decisions(_ rng: inout Random, assets: [AssetID], before: CollectionInventory, prefix: String = "k6-p",
                          renamesAndMoves: Bool = true) -> [ConfirmedProposal] {
        let paths: [[String]] = [[], ["Reisen"], ["Reisen", "Italien"], ["Orte"], ["Reisen", "Frankreich"], ["Familie"]]
        let titles = ["Rom 2024", "Paris", "Sommer", "Italien", "Wien, Mai 2025", "Ostsee"]
        let albums = before.albums.map(\.id)
        var structureTaken = Set<CollectionID>()
        var items: [ConfirmedProposal] = []
        for i in 0..<Int.random(in: 1...8, using: &rng) {
            let members = Set(assets.shuffled(using: &rng).prefix(Int.random(in: 1...max(1, assets.count / 4), using: &rng)))
            let proposal = AlbumProposal(id: AlbumistID("\(prefix)-\(i)"), kind: i % 2 == 0 ? .trip : .placeCollection(.locality),
                                         title: rng.chance(60) ? rng.pick(titles)! : "Vorschlag \(i)", folderPath: rng.pick(paths)!,
                                         assetIDs: members)
            let target = rng.pick(albums)
            let free = renamesAndMoves && target.map { !structureTaken.contains($0) } ?? false
            let decision: ProposalDecision
            switch Int.random(in: 0..<12, using: &rng) {
            case 0...4:
                decision = .createNew(title: rng.chance(30) ? rng.pick(titles) : nil, folderPath: rng.chance(30) ? rng.pick(paths) : nil)
            case 5 where target != nil, 6 where target != nil:
                decision = .extendExisting(target!)
            case 7 where free:
                structureTaken.insert(target!)
                decision = .renameExisting(target!, newTitle: rng.chance(30) ? rng.pick(titles)! : "Neu \(i)", extend: rng.chance(50))
            case 8 where free:
                structureTaken.insert(target!)
                decision = .moveExisting(target!, folderPath: rng.pick(paths)!, extend: rng.chance(50))
            case 9 where target != nil && (free || !renamesAndMoves):
                structureTaken.insert(target!)
                let sources = albums.filter { $0 != target }.shuffled(using: &rng).prefix(Int.random(in: 1...2, using: &rng))
                decision = .merge(target: rng.chance(80) ? target : nil, sources: Array(sources),
                                  title: renamesAndMoves && rng.chance(40) ? "Zusammen \(i)" : nil, folderPath: nil)
            case 10 where target != nil:
                decision = .keepExisting(target!)
            case 11:
                decision = .reject
            default:
                decision = .createNew(title: nil, folderPath: nil)
            }
            items.append(ConfirmedProposal(proposal: proposal, decision: decision))
        }
        return items
    }

    // MARK: The app's steps

    static func confirmed(_ plan: ChangePlan) -> ChangePlan {
        var p = plan
        p.confirmedAt = Date()
        p.status = .confirmed
        return p
    }

    /// What the app's finalization stores, in one transaction (as `ManagedAlbumCheckTests.finalize`).
    static func finalize(_ plan: ChangePlan, in store: AlbumistStore, library: InMemoryPhotoLibrary) async throws {
        var done = plan
        done.finalizedAt = Date()
        let states = ManagedAlbumTracker().record(plan, into: try await store.managedAlbums(), inventory: try await library.currentInventory())
        try await store.finalize(done, managedAlbums: states, values: [:])
    }

    /// `AppModel.undo`: the album check first, then the undo from the album records, the folders Albumist made, the photos
    /// other changes want and the earlier undos of the same change.
    static func appUndo(_ executed: ChangePlan, store: AlbumistStore, library: InMemoryPhotoLibrary) async throws -> ChangePlan {
        let checked = try await ManagedAlbumCheck(store: store, library: library, pause: .zero).run(access: .full)
        let plan = UndoPlanner().undoPlan(for: executed, albums: checked.managedAlbums, current: checked.inventory,
                                          foldersByAlbumist: try await store.collectionsMadeByAlbumist(),
                                          keptForOthers: try await store.keptForOthers(undoing: executed),
                                          earlierUndos: try await store.reverts(of: executed.id))
        return confirmed(plan)
    }
}
