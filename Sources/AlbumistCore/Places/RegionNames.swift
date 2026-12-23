import Foundation

/// The map's first-level regions by the names a place search gives them (BEFUNDE Z375, measured on Apple's search for 165
/// towns on 23.12.2026): Apple names half of them otherwise than the map, in the United States, Canada, Australia, Brazil and
/// Switzerland by their code ("TX", "NSW", "BS"), elsewhere without the map's "Präfektur" ("Osaka") or with a "Provinz" of its
/// own ("Provinz Limburg"). Where the map is not sure of the region (near its border) the name is Apple's, so one region had two
/// names and two albums ("TX" and "Texas"), and so had the towns in it ("Basel" and "Basel 2").
/// Not understood are regions Apple cuts otherwise than the map: "Kairo" (the map's "al-Qahira"), the Spanish provinces.
struct RegionNames: Sendable {
    /// Regions by "<country index>|<name>", the index of the region in the map.
    private let regions: [String: Int]

    /// Words before or after a region's own name.
    private static let kinds: Set<String> = [
        "kanton", "canton", "provinz", "province", "provincia", "prafektur", "prefecture", "region", "regione", "metropolregion", "metropolitana",
        "gouvernement", "governorate", "distrikt", "district", "bezirk", "county", "state", "bundesstaat", "departement", "department", "departamento",
    ]
    private static let joints: Set<String> = ["de", "of", "del", "di", "von"]

    init(_ all: [OfflineWorldMap.Region]) {
        var found: [String: Int] = [:]
        let children = all.filter { $0.level == .region && $0.parent != nil }
        for region in children {
            for name in [region.nameDE, region.nameEN] {
                let key = Self.key(PlaceKey.normalize(name), in: region.parent!)
                if found[key] == nil { found[key] = region.index }
            }
        }
        // A name always goes before a code or a shortened name. A code that a state shares with its far islands (New South Wales
        // and Lord Howe Island) is the state's: the largest. A shortened name that two regions of a country share names neither.
        for region in children.sorted(by: { ($0.span, $1.index) > ($1.span, $0.index) }) {
            let key = Self.key(PlaceKey.normalize(region.isoCode.split(separator: "-").dropFirst().joined(separator: "-")), in: region.parent!)
            if found[key] == nil { found[key] = region.index }
        }
        var shortened: [String: Set<Int>] = [:]
        for region in children {
            for name in Set([region.nameDE, region.nameEN].map { Self.own(PlaceKey.normalize($0)) }) where !name.isEmpty {
                shortened[Self.key(name, in: region.parent!), default: []].insert(region.index)
            }
        }
        for (key, regions) in shortened where found[key] == nil && regions.count == 1 { found[key] = regions.first }
        regions = found
    }

    /// The region of the country (`country`: its index) that a place search calls `name`.
    func region(_ name: String, in country: Int) -> Int? {
        let whole = PlaceKey.normalize(name)
        guard !whole.isEmpty else { return nil }
        return regions[Self.key(whole, in: country)] ?? regions[Self.key(Self.own(whole), in: country)]
    }

    /// Made at the first question: normalizing the names of 4,138 regions takes as long as loading the map.
    final class Later: Sendable {
        private let regions: [OfflineWorldMap.Region]
        private let made = Locked<RegionNames?>(nil)

        init(_ regions: [OfflineWorldMap.Region]) { self.regions = regions }

        var value: RegionNames {
            made.withLock { made in
                if let made { return made }
                let names = RegionNames(regions)
                made = names
                return names
            }
        }
    }

    private static func key(_ name: String, in country: Int) -> String { "\(country)|\(name)" }

    /// `name` (normalized) without the words that say what kind of region it is: "prafektur-osaka" and "lima-region" are
    /// "osaka" and "lima". Empty for a name of such words only.
    private static func own(_ name: String) -> String {
        var words = name.split(separator: "-").map(String.init)
        while let last = words.last, kinds.contains(last) { words.removeLast() }
        var cut = false
        while let first = words.first, kinds.contains(first) || (cut && joints.contains(first)) { words.removeFirst(); cut = true }
        return words.joined(separator: "-")
    }
}
