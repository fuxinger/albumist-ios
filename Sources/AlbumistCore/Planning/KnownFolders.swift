import Foundation

/// Which folder in Photos a suggestion's folder path means (E30-128, BEFUNDE Z431 a). Albumist names its folders in the
/// language of album names, and folders in Photos keep their names: after a change of the language a new trip to Italy made
/// „Trips › Italy“ next to „Reisen › Italien“. A folder is known by its name in either language: the areas by `Labels`, the
/// countries by the offline map. The plan (`OrganizationPlanner`) and the suggestion's card (`ProposalOutcome`) both ask here.
///
/// A folder by the other language's name counts only when it holds an album Albumist made, a country's as well as an area's: „Places“,
/// „Documents“ or „Italy“ may well be the user's own, and „Georgia“ a state of the USA (second check of 23.12.2026, B-1).
public struct KnownFolders: Sendable {
    /// The albums Albumist made (`ManagedAlbumState.createdByAlbumist`).
    public var ownAlbums: Set<CollectionID>
    /// A country's name in either language → its German one.
    private var countries: [String: String] = [:]

    /// Without a map only the areas' folders are known by both names.
    public init(map: OfflineWorldMap? = nil, ownAlbums: Set<CollectionID> = []) {
        self.ownAlbums = ownAlbums
        readCountries(of: map)
    }

    public mutating func readCountries(of map: OfflineWorldMap?) {
        guard let map else { return }
        let names = map.regions.lazy.filter { $0.level == .country }.map { ($0.nameDE, $0.nameEN) }
        for (german, english) in Array(names) + DisputedAreas.all.map({ ($0.nameDE, $0.nameEN) }) {
            let known = countries[german] ?? countries[english] ?? german
            for name in [german, english] where countries[name] == nil { countries[name] = known }
        }
    }

    /// An area's folder in either language → its German name.
    private static let areas: [String: String] = Dictionary(OrganizationArea.allCases.flatMap { area in
        [Labels(.german), Labels(.english)].map { ($0.folder(for: area), Labels(.german).folder(for: area)) }
    }, uniquingKeysWith: { first, _ in first })

    /// The German name of an area's folder at the top (`level` 0, below the root folder) and of a country's folder below it;
    /// any other title is its own.
    func meaning(of title: String, level: Int) -> String {
        switch level {
        case 0: Self.areas[title] ?? title
        case 1: countries[title] ?? title
        default: title
        }
    }

    /// The folders in Photos that `path` (below the folder `root`, "" for none) names, from the top down as far as there are any.
    ///
    /// The path as it is named comes first, as ever. A way over names of the other language is taken only when more of the
    /// path is there already („Reisen › Italien“ before a „Trips“ without Italy), or, with as much of it, when it holds
    /// Albumist's albums and the other does not.
    func existing(_ path: [String], root: String, in inventory: CollectionInventory) -> [CollectionID] {
        let folders = inventory.folders, top = root.isEmpty ? 0 : 1, full = (root.isEmpty ? [] : [root]) + path
        func ways(from parent: CollectionID?, at index: Int) -> [[CollectionID]] {
            guard index < full.count else { return [[]] }
            let here = folders.filter { $0.parentID == parent }, meant = meaning(of: full[index], level: index - top)
            let named = here.first { $0.title == full[index] }.map { [$0.id] } ?? []
            let others = here.filter { $0.title != full[index] && meaning(of: $0.title, level: index - top) == meant }.map(\.id)
                .filter { holdsOwnAlbum($0, in: inventory) }
            let next = named + others
            return next.isEmpty ? [[]] : next.flatMap { id in ways(from: id, at: index + 1).map { [id] + $0 } }
        }
        let all = ways(from: nil, at: 0)
        guard all.count > 1 else { return all.first ?? [] }
        func rank(_ way: [CollectionID]) -> (Int, Int) {
            (way.count, way.count > top && holdsOwnAlbum(way[top], in: inventory) ? 1 : 0)
        }
        // The first of several alike: the names as they are come first.
        return all.dropFirst().reduce(all[0]) { rank($1) > rank($0) ? $1 : $0 }
    }

    /// Whether an album Albumist made lies in `folder`, at any depth.
    private func holdsOwnAlbum(_ folder: CollectionID, in inventory: CollectionInventory) -> Bool {
        ownAlbums.contains { album in
            var parent = inventory[album]?.parentID, steps = 0
            while let id = parent, steps < 64 {
                if id == folder { return true }
                parent = inventory[id]?.parentID
                steps += 1
            }
            return false
        }
    }

    /// The folders of `path` (with the root folder) that are not in Photos yet, from the top down: an album there makes them too.
    func missing(_ path: [String], root: String, in inventory: CollectionInventory) -> [String] {
        Array(((root.isEmpty ? [] : [root]) + path).dropFirst(existing(path, root: root, in: inventory).count))
    }

    /// `path` with the root folder first, as Photos will show it: the folders that are there by their own names, the rest as
    /// they will be made.
    func shown(_ path: [String], root: String, in inventory: CollectionInventory) -> [String] {
        let full = (root.isEmpty ? [] : [root]) + path
        let there = existing(path, root: root, in: inventory).compactMap { inventory[$0]?.title }
        return there + full.dropFirst(there.count)
    }
}
