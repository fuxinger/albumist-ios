import Foundation

/// One album of a plan as the preview lists it before anything changes
/// (Fuchs, 14.11.: the numbers alone did not say which albums Albumist would make).
public struct PlannedAlbumPreview: Hashable, Sendable, Identifiable {
    public var id: AlbumRef
    public var title: String
    /// Folder titles from the top, e.g. ["Albumist", "Länder"]. Empty at the top level.
    public var folderPath: [String]
    /// Distinct photos the plan adds to the album.
    public var addedCount: Int
    /// A new album (otherwise an existing album is extended).
    public var isNew: Bool
    /// The first photo the plan adds that suits a cover (`PreviewPicker.firstSuited`): never a
    /// sensitive document; `nil` when every photo is one.
    public var coverAssetID: AssetID?
    /// The suggestion the album comes from (first step that creates or fills it).
    public var sourceID: AlbumistID?
}

extension PlannedAlbumPreview {
    /// The folder the new albums lie in, from the top (U-04, decision Fuchs 29.11.2026: "In Fotos
    /// unter … › Reisen › 2024"): the deepest folder that holds every new album, so with albums in
    /// several folders the topmost one they share. Empty when there are none or they share none
    /// (then they are found under "Alben" itself). Albums the plan only extends do not count.
    public static func commonFolder(ofNew albums: [PlannedAlbumPreview]) -> [String] {
        let paths = albums.filter(\.isNew).map(\.folderPath)
        guard var common = paths.first else { return [] }
        for path in paths.dropFirst() {
            common = Array(zip(common, path).prefix { $0 == $1 }.map(\.0))
            if common.isEmpty { break }
        }
        return common
    }
}

extension ChangePlan {
    /// Every album the plan creates or extends, with its folder path. Albums follow `order`
    /// (suggestion ids, e.g. the order of the suggestions list) so the preview reads like the
    /// list the user chose from; albums without a place in `order` keep plan order at the end.
    /// `ranks`: how well each photo suits a cover (`PreviewRank`; missing ones are photos).
    public func albumPreview(inventory: CollectionInventory, order: [AlbumistID] = [],
                             ranks: [AssetID: PreviewRank] = [:]) -> [PlannedAlbumPreview] {
        var folders: [String: (title: String, parent: FolderRef)] = [:]
        var albums: [String: (title: String, parent: FolderRef)] = [:]
        var refs: [AlbumRef] = []
        var seen = Set<AlbumRef>()
        var added: [AlbumRef: [AssetID]] = [:]
        var source: [AlbumRef: AlbumistID] = [:]
        var inAlbum: [AlbumRef: Set<AssetID>] = [:]
        for step in steps {
            switch step.operation {
            case let .createFolder(key, title, parent):
                folders[key] = (title, parent)
            case let .createAlbum(key, title, parent):
                albums[key] = (title, parent)
                if seen.insert(.planned(key)).inserted { refs.append(.planned(key)) }
                if source[.planned(key)] == nil { source[.planned(key)] = step.sourceID }
            case let .addAssets(ref, ids):
                if seen.insert(ref).inserted { refs.append(ref) }
                if source[ref] == nil { source[ref] = step.sourceID }
                let own = inAlbum[ref] ?? []
                // Two suggestions for one album name a photo of both twice; it goes in once (Z826).
                added[ref, default: []].append(contentsOf: own.isEmpty ? ids : ids.filter { !own.contains($0) })
                inAlbum[ref, default: []].formUnion(ids)
            default:
                break
            }
        }

        func existingPath(_ id: CollectionID?) -> [String] {
            var titles: [String] = []
            var current = id
            // Bounded: a damaged inventory must never loop forever.
            while let c = current, let node = inventory[c], titles.count < 32 {
                titles.insert(node.title, at: 0)
                current = node.parentID
            }
            return titles
        }
        func path(_ folder: FolderRef, depth: Int = 0) -> [String] {
            switch folder {
            case .topLevel:
                return []
            case .existing(let id):
                return existingPath(id)
            case .planned(let key):
                guard let f = folders[key], depth < 32 else { return [] }
                return path(f.parent, depth: depth + 1) + [f.title]
            }
        }

        let rank = Dictionary(order.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
        let sorted = refs.enumerated().sorted { a, b in
            let ra = source[a.element].flatMap { rank[$0] } ?? Int.max
            let rb = source[b.element].flatMap { rank[$0] } ?? Int.max
            return (ra, a.offset) < (rb, b.offset)
        }.map(\.element)

        return sorted.map { ref in
            let ids = added[ref] ?? []
            let cover = PreviewPicker.firstSuited(ids, count: 1, ranks: ranks).first
            switch ref {
            case .planned(let key):
                let album = albums[key]
                return PlannedAlbumPreview(id: ref, title: album?.title ?? "", folderPath: album.map { path($0.parent) } ?? [],
                                           addedCount: Set(ids).count, isNew: true, coverAssetID: cover, sourceID: source[ref])
            case .existing(let id):
                let album = inventory[id]
                return PlannedAlbumPreview(id: ref, title: album?.title ?? "", folderPath: existingPath(album?.parentID),
                                           addedCount: Set(ids).count, isNew: false, coverAssetID: cover, sourceID: source[ref])
            }
        }
    }
}
