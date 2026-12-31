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
    static let twoTownsLength = 24

    /// The name of a trip through the user's own country, whose name says nothing to them („Deutschland, Juni“; Fuchs 28.12.2026, E30-171,
    /// BEFUNDE Z611): the town with at least two thirds of the photos; else the two towns with the most, in the order they were
    /// visited, of as many photos the earlier one. „Freiburg im Breisgau & Baden-Baden“ is too long and becomes „Freiburg &
    /// Baden-Baden“. Only photos whose town is known count; nil while that is less than half of them: the region or country names it.
    static func homeTowns(_ places: [PlaceComponents]) -> String? {
        let towns = rankedTowns(places), known = towns.reduce(0) { $0 + $1.count }
        guard let main = towns.first, known * 2 >= places.count else { return nil }
        guard main.count * 3 < known * 2 else { return main.name }
        return bothTowns(towns.prefix(2).sorted { $0.first < $1.first }.map(\.name)) ?? main.name
    }

    /// Two towns in one name, shortened where they have to be; nil when they are too long or say one name twice.
    static func bothTowns(_ two: [String]) -> String? {
        // Shortened, two towns can be one name: „Neustadt & Neustadt“ says less than the main town.
        guard saidOnce(two).count == 2 else { return nil }
        for names in [two, two.map(shortTown)] where saidOnce(names).count == 2 {
            let name = names.joined(separator: " & ")
            if name.count <= twoTownsLength { return name }
        }
        return nil
    }

    /// „Freiburg im Breisgau“ as people say it. Only German names add where the town lies with words of their own.
    static func shortTown(_ name: String) -> String {
        let words = name.split(separator: " ")
        guard let cut = words.dropFirst().firstIndex(where: { ["am", "an", "auf", "bei", "im", "in", "ob", "vor"].contains($0) }) else { return name }
        return words[..<cut].joined(separator: " ")
    }
}

// MARK: A trip abroad (E30-223)

extension ProposalEngine {
    /// Photos this near to the middle of a town's own ones were taken at that town: its suburbs, and a city state inside it.
    static let townReachMeters = 15_000.0
    /// Of two places in a name the smaller one has at least this share of the photos. On real libraries (30.12.2026) a few photos on the way
    /// were 1 %, every place one would name 10 % and more.
    static let smallestStay = 0.03
    /// The same for a place only seen on the first and the last day: the airport, the harbour, a stop on the way there and back.
    static let smallestStayOnTheWay = 0.1
    /// Until this time of the night a photo belongs to the evening before: one evening is no second day.
    static let nightEnds: TimeInterval = 4 * 3_600

    /// One place of a trip: a town and all around it, as the numbers of its photos.
    struct Stay {
        /// What names it.
        var town: PlaceComponents
        /// How many of its photos say that town.
        var own: Int
        var middle: GeoCoordinate?
        var photos: [Int]
        var days: Set<Int>

        /// Whether the two lie in different regions: also when their countries differ. Not when a region is not known.
        func isElsewhere(than other: Stay) -> Bool {
            guard let country = town.key(at: .country), let otherCountry = other.town.key(at: .country) else { return false }
            guard country == otherCountry else { return true }
            guard let region = town.key(at: .administrativeArea), let otherRegion = other.town.key(at: .administrativeArea) else { return false }
            return region != otherRegion
        }

        /// Whether it is a place of a trip of `all` photos and not a day out or a stop on the way. `ends`: the trip's first and last day.
        func isLong(of all: Int, ends: Set<Int>) -> Bool {
            days.count >= 2 && Double(photos.count) >= Double(all) * (days.isSubset(of: ends) ? smallestStayOnTheWay : smallestStay)
        }
    }

    /// The name of a trip abroad after where it really was (Fuchs 30.12.2026, E30-223, BEFUNDE Z795). A suburb and a city state beside the
    /// town count for the town: they took so many photos from it that the trip was named after the region.
    /// - Two places with photos on two days or more each (`Stay.isLong`), in different regions and with 80 % of the photos together, are both
    ///   the name, in the order they were visited („Rom & Musterstrand“). Where two names are too long: the one with most photos, but in two
    ///   countries as before.
    /// - Else the place with 60 % of the photos, when 80 % lie within 50 km of it and the town itself has a third: on a small island all lies
    ///   near every town, and the island's name says more than that of the one with some photos more.
    /// - Nil for all others, named as before: two places in one region („Sardinien“), three or more, a road trip, a lake, the home country,
    ///   and while the towns of most photos are not known yet.
    /// - Parameters:
    ///   - coordinates: where each of `places` was taken, in the order of time.
    ///   - days: the day of each on its own clock (`stayDay`).
    static func stayedAt(_ places: [PlaceComponents], coordinates: [GeoCoordinate?], days: [Int?], kind: TripKind, isHome: (PlaceKey) -> Bool) -> String? {
        guard kind != .roadTrip, lakeOfTheTrip(places) == nil, let country = countryOfMost(places), !isHome(country) else { return nil }
        let stays = stays(places, coordinates: coordinates, days: days), all = Double(places.count), known = days.compactMap(\.self)
        guard let main = stays.max(by: { isSmaller($0.photos, than: $1.photos) }) else { return nil }
        let ends = Set([known.min(), known.max()].compactMap(\.self)), long = stays.filter { $0.isLong(of: places.count, ends: ends) }
        if long.count == 2, long[0].isElsewhere(than: long[1]), Double(long[0].photos.count + long[1].photos.count) >= all * townShare {
            let most = long[1].photos.count > long[0].photos.count ? long[1] : long[0]
            return bothTowns(long.sorted { $0.photos[0] < $1.photos[0] }.compactMap(\.town.locality))
                ?? (long[0].town.key(at: .country) == long[1].town.key(at: .country) ? most.town.locality : nil)
        }
        guard Double(main.photos.count) >= all * 0.6, main.own * 3 >= places.count else { return nil }
        let there = Set(main.photos)
        let around = places.indices.filter { there.contains($0) || isNear(coordinates[$0], main.middle, within: townRadiusMeters) }
        return Double(around.count) >= all * townShare ? main.town.locality : nil
    }

    /// The day a photo counts for where a trip stayed, by its own clock.
    static func stayDay(_ wallClock: Date) -> Int { LocalTime.day(wallClock.addingTimeInterval(-nightEnds)) }

    /// Of as many photos the one visited first is the bigger one.
    private static func isSmaller(_ photos: [Int], than others: [Int]) -> Bool { (photos.count, -photos[0]) < (others.count, -others[0]) }

    /// The country of most photos.
    private static func countryOfMost(_ places: [PlaceComponents]) -> PlaceKey? {
        var counts: [PlaceKey: Int] = [:]
        for place in places { if let key = place.key(at: .country) { counts[key, default: 0] += 1 } }
        return counts.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
    }

    private static func isNear(_ coordinate: GeoCoordinate?, _ middle: GeoCoordinate?, within meters: Double) -> Bool {
        // A degree of latitude is 111 km: most photos of a long trip need no more than this.
        guard let coordinate, let middle, abs(coordinate.latitude - middle.latitude) * 110_000 <= meters, coordinate.isPlausible else { return false }
        return GeoMath.distance(coordinate, middle) <= meters
    }

    /// The places of a trip: the town with most photos and every photo near it, then the same with the rest, until what is left is too little
    /// for a place. Empty while fewer than half of the photos have a town.
    static func stays(_ places: [PlaceComponents], coordinates: [GeoCoordinate?], days: [Int?]) -> [Stay] {
        var numbers: [PlaceKey: Int] = [:], photosOf: [[Int]] = []
        let towns = places.indices.map { photo -> Int? in
            guard places[photo].locality != nil, let key = places[photo].key(at: .locality) else { return nil }
            if let town = numbers[key] {
                photosOf[town].append(photo)
                return town
            }
            numbers[key] = photosOf.count
            photosOf.append([photo])
            return photosOf.count - 1
        }
        guard photosOf.reduce(0, { $0 + $1.count }) * 2 >= places.count else { return [] }
        var stays: [Stay] = [], rest = Array(places.indices)
        while Double(rest.count) >= Double(places.count) * smallestStay,
              let town = photosOf.indices.filter({ !photosOf[$0].isEmpty }).max(by: { isSmaller(photosOf[$0], than: photosOf[$1]) }) {
            let middle = GeoMath.centroid(photosOf[town].compactMap { coordinates[$0] }.filter(\.isPlausible))
            let photos = rest.filter { towns[$0] == town || isNear(coordinates[$0], middle, within: townReachMeters) }
            let there = Dictionary(grouping: photos.filter { towns[$0] != nil }) { towns[$0] ?? town }
            let own = naming(there, of: photos.count, most: town, days: days)
            stays.append(Stay(town: places[own[0]], own: own.count, middle: middle, photos: photos, days: Set(photos.compactMap { days[$0] })))
            let taken = Set(photos)
            for town in there.keys { photosOf[town].removeAll { taken.contains($0) } }
            rest.removeAll { taken.contains($0) }
        }
        return stays
    }

    /// The photos of the town that names a place: the one with most (`most`). But not after a day out to a suburb or a city state with many
    /// photos: a town with a third of them on twice as many days goes before it.
    private static func naming(_ towns: [Int: [Int]], of all: Int, most: Int, days: [Int?]) -> [Int] {
        func count(_ photos: [Int]) -> Int { Set(photos.compactMap { days[$0] }).count }
        let own = towns[most] ?? [], longer = towns.values.filter { $0.count * 3 >= all && count($0) >= count(own) * 2 && count($0) >= 2 }
        return longer.max { (count($0), $0.count, -$0[0]) < (count($1), $1.count, -$1[0]) } ?? own
    }
}
