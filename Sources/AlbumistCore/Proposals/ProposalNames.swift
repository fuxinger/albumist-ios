import Foundation

// MARK: One name, one album (I-11)

extension ProposalEngine {
    /// The levels whose names tell two suggestions of one name apart, broadest first: two towns
    /// called "Neustadt" by their region, two places the user is often at in one town by their
    /// quarter.
    static let distinguishingLevels: [PlaceLevel] = [.country, .administrativeArea, .subAdministrativeArea, .subLocality]

    /// Where each of `facts` was taken (`AssetFacts.gpsPlace`) for `distinctTitles`, worked out
    /// at the first question only: suggestions ask only when two share a name.
    public static func lazyPlaces(of facts: [AssetFacts]) -> (AssetID) -> PlaceComponents? {
        var places: [AssetID: PlaceComponents]?
        return { id in
            if places == nil { places = Dictionary(facts.compactMap { f in f.gpsPlace.map { (f.id, $0) } }, uniquingKeysWith: { first, _ in first }) }
            return places?[id]
        }
    }

    /// Never two suggestions of one area under one name (Fuchs' iPhone 2.12.2026, I-11). Rule 3
    /// of `curated` takes the same photos under one name for one album; what is left are
    /// different photos under one name: a region and its capital, two towns called "Neustadt",
    /// two places the user is often at in one town. Place albums of different levels are told
    /// apart by their level ("Salzburg (Region)", "Salzburg (Stadt)", `Labels.placeLevel`; second
    /// check of A101, M-1: the city was "Salzburg 2", also as its album's name in Photos), others
    /// by the first of `distinguishingLevels` where each has a name of its own ("Neustadt
    /// (Hessen)", "München (Schwabing)"); where none does, the one with most photos keeps the name
    /// and the others are numbered, as unnamed places are ("Häufiger Ort in München 2"). Order and
    /// ids stay, so the user's decisions stay with their suggestions; a second pass changes
    /// nothing.
    /// - Parameter keeping: suggestions whose name stays (chosen by the user before a change in
    ///   "Dein Zuhause", `HeldSuggestions`): the others of their name get their level or a number.
    public static func distinctTitles(_ proposals: [AlbumProposal], keeping: Set<AlbumistID> = [], labels: Labels,
                                      placeOf: (AssetID) -> PlaceComponents?) -> [AlbumProposal] {
        func key(_ title: String, _ area: OrganizationArea) -> String { "\(area.rawValue)|\(AlbumTitle.normalized(title))" }
        let groups = Dictionary(grouping: proposals.indices) { key(proposals[$0].title, proposals[$0].kind.area) }.values
            .filter { $0.count > 1 }.sorted { $0[0] < $1[0] }
        guard !groups.isEmpty else { return proposals }
        var result = proposals
        var taken = Set(proposals.map { key($0.title, $0.kind.area) })
        for indices in groups {
            let title = proposals[indices[0]].title, area = proposals[indices[0]].kind.area
            if let words = levelWords(indices.map { proposals[$0] }, labels: labels) {
                // The ones the user chose keep their names; the others say their level.
                let renamed = indices.indices.filter { !keeping.contains(proposals[indices[$0]].id) }
                    .map { (index: indices[$0], title: "\(title) (\(words[$0]))") }
                if renamed.allSatisfy({ !taken.contains(key($0.title, area)) }) {
                    for name in renamed { result[name.index].title = name.title }
                    taken.formUnion(renamed.map { key($0.title, area) })
                    continue
                }
            }
            if !indices.contains(where: { keeping.contains(proposals[$0].id) }),
               let names = distinguishingNames(indices.map { proposals[$0] }, title: title, placeOf: placeOf) {
                let renamed = names.map { "\(title) (\($0))" }
                if renamed.allSatisfy({ !taken.contains(key($0, area)) }) {
                    for (index, name) in zip(indices, renamed) { result[index].title = name }
                    taken.formUnion(renamed.map { key($0, area) })
                    continue
                }
            }
            var number = 2
            for index in keepingTheName(indices, of: proposals, keeping: keeping).dropFirst() where !keeping.contains(proposals[index].id) {
                while taken.contains(key("\(title) \(number)", area)) { number += 1 }
                result[index].title = "\(title) \(number)"
                taken.insert(key(result[index].title, area))
            }
        }
        return result
    }

    /// `indices` of one name, the one that keeps it first: the user's own, then the one with most
    /// photos, then by id.
    static func keepingTheName(_ indices: [Int], of proposals: [AlbumProposal], keeping: Set<AlbumistID>) -> [Int] {
        indices.sorted { a, b in
            let (pa, pb) = (proposals[a], proposals[b])
            let (ka, kb) = (keeping.contains(pa.id), keeping.contains(pb.id))
            if ka != kb { return ka }
            if pa.assetIDs.count != pb.assetIDs.count { return pa.assetIDs.count > pb.assetIDs.count }
            return pa.id.rawValue < pb.id.rawValue
        }
    }

    /// For place albums of one name at different levels, each one's level word
    /// (`Labels.placeLevel`); nil unless every one is a place album with a word of its own.
    static func levelWords(_ proposals: [AlbumProposal], labels: Labels) -> [String]? {
        let words = proposals.compactMap { p -> String? in
            guard case .placeCollection(let level) = p.kind else { return nil }
            return labels.placeLevel(level)
        }
        guard words.count == proposals.count, Set(words.map(AlbumTitle.normalized)).count == words.count else { return nil }
        return words
    }

    /// For each suggestion, the name its photos have most at the first level where every one
    /// has a name, all different and none the shared title itself; nil where no level does.
    static func distinguishingNames(_ proposals: [AlbumProposal], title: String, placeOf: (AssetID) -> PlaceComponents?) -> [String]? {
        let shared = AlbumTitle.normalized(title)
        for level in distinguishingLevels {
            var names: [String] = []
            for p in proposals {
                var counts: [String: Int] = [:]
                for id in p.assetIDs {
                    if let name = placeOf(id)?.name(at: level), !name.isEmpty { counts[name, default: 0] += 1 }
                }
                guard let most = counts.max(by: { ($0.value, $1.key) < ($1.value, $0.key) })?.key else { break }
                names.append(most)
            }
            let normalized = Set(names.map(AlbumTitle.normalized))
            if names.count == proposals.count, normalized.count == names.count, !normalized.contains(shared) { return names }
        }
        return nil
    }
}

extension Suggestions {
    /// `ProposalEngine.distinctTitles` over the shown and the set-aside suggestions together.
    public mutating func distinguishTitles(keeping: Set<AlbumistID> = [], labels: Labels, placeOf: (AssetID) -> PlaceComponents?) {
        let all = ProposalEngine.distinctTitles(open + dismissed, keeping: keeping, labels: labels, placeOf: placeOf)
        open = Array(all.prefix(open.count))
        dismissed = Array(all.dropFirst(open.count))
    }
}

// MARK: A trip through the home country (E30-171)

extension ProposalEngine {
    /// A name of two towns is at most this long; else it is the main town alone.
    static let homeTownsLength = 24

    /// The name of a trip through the user's own country, whose name says nothing to them („Deutschland, Juni“; Fuchs 28.12.2026, E30-171,
    /// BEFUNDE Z611): the town with at least two thirds of the photos; else the two towns with the most, in the order they were
    /// visited, of as many photos the earlier one. „Freiburg im Breisgau & Baden-Baden“ is too long and becomes „Freiburg &
    /// Baden-Baden“. Only photos whose town is known count; nil while that is less than half of them: the region or country names it.
    static func homeTowns(_ places: [PlaceComponents]) -> String? {
        let towns = rankedTowns(places), known = towns.reduce(0) { $0 + $1.count }
        guard let main = towns.first, known * 2 >= places.count else { return nil }
        let two = towns.prefix(2).sorted { $0.first < $1.first }.map(\.name)
        guard main.count * 3 < known * 2, saidOnce(two).count == 2 else { return main.name }
        // Shortened, two towns can be one name: „Neustadt & Neustadt“ says less than the main town.
        for names in [two, two.map(shortTown)] where saidOnce(names).count == 2 {
            let name = names.joined(separator: " & ")
            if name.count <= homeTownsLength { return name }
        }
        return main.name
    }

    /// „Freiburg im Breisgau“ as people say it. Only German names add where the town lies with words of their own.
    static func shortTown(_ name: String) -> String {
        let words = name.split(separator: " ")
        guard let cut = words.dropFirst().firstIndex(where: { ["am", "an", "auf", "bei", "im", "in", "ob", "vor"].contains($0) }) else { return name }
        return words[..<cut].joined(separator: " ")
    }
}
