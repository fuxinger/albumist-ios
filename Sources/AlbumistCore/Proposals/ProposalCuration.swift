import Foundation

/// Photos that get no album of their own in an area because another suggestion's album stands
/// for them there. The sorted count takes that album for them (device test 15.11.: the
/// country of a trip went with the trip, and its photos counted as unsorted for "Länder und
/// Orte" although the user's own trip album held them).
public struct StandIn: Hashable, Sendable, Codable {
    public enum Reason: String, Hashable, Sendable, Codable {
        /// A place or theme seen on one trip only: the trip's album is its album.
        case partOfTrip
        /// Screenshots inside a document album.
        case partOfDocuments
        /// The same photos as a more telling suggestion.
        case samePhotos
        /// A photo on a trip whose place has no album of its own (the home country, a country
        /// with too few photos): the trip's album is its place album.
        case placeOfTrip
        /// A routine visit is not a trip: the album of the place visited is its album.
        case routineVisit
    }

    /// The area in which the photos have no album of their own.
    public var area: OrganizationArea
    /// The suggestion whose album stands for them.
    public var suggestion: AlbumistID
    /// The suggestion (or trip) that was left out, if there was one.
    public var dropped: AlbumistID?
    public var assetIDs: Set<AssetID>
    public var reason: Reason

    public init(area: OrganizationArea, suggestion: AlbumistID, dropped: AlbumistID?, assetIDs: Set<AssetID>, reason: Reason) {
        self.area = area
        self.suggestion = suggestion
        self.dropped = dropped
        self.assetIDs = assetIDs
        self.reason = reason
    }
}

/// What suggesting produced: the suggestions to show, the ones the user dismissed ("Nicht
/// jetzt", or the album deleted in Photos) and which album stands for photos without an album
/// of their own. Dismissed suggestions are not shown, but an own album that fits one still
/// counts as sorted.
public struct Suggestions: Sendable {
    public var open: [AlbumProposal]
    public var dismissed: [AlbumProposal]
    public var standIns: [StandIn]
    /// Frequent places left out as the user's home (review P1-10, `ProposalEngine.withoutHome`):
    /// their photos are not counted as unsorted for "Häufige Orte".
    public var homePlaces: Set<AlbumistID> = []
    /// The countries while "Länder als eigene Alben" is off, and the towns with enough photos for
    /// a place but too few for a town's album (E30-23): never shown, never made. An album that
    /// fits one (the user's own "Italien", or one Albumist made before E30-23) keeps its photos
    /// sorted; a photo in no such album does not count for them (`LibraryStatus`), so turning
    /// countries off leaves no photo unsorted for good. Home and countries or towns seen on one
    /// trip only are not among them (curation rules 1 and 2).
    public var withheld: [AlbumProposal] = []

    public init(open: [AlbumProposal], dismissed: [AlbumProposal] = [], standIns: [StandIn] = [], homePlaces: Set<AlbumistID> = [],
                withheld: [AlbumProposal] = []) {
        self.open = open
        self.dismissed = dismissed
        self.standIns = standIns
        self.homePlaces = homePlaces
        self.withheld = withheld
    }
}

/// The last step of suggesting: one album for one set of photos.
///
/// On the first iPhone (15.11., 5,683 photos) about 250 suggestions came out, many of them the
/// same photos under several names: the trip "Marokko", the country "Marokko" and its towns;
/// "Tickets" among the screenshots and among the documents; "Deutschland" with most of the
/// library. A suggestion list is read top to bottom, so every duplicate costs attention and
/// hides a good suggestion further down. The rules, in order:
/// 1. Where the user lives is not an album (see `HomeContext`, `LibraryProfile`).
/// 2. A country, region, town or theme seen on one trip only is that trip's album. It comes
///    back by itself after a second trip there, unless trips hold all its photos (rule 3).
///    Likewise a screenshot album inside a document album.
/// 3. Of two suggestions with (nearly) the same photos, the more telling one stays: a named
///    place, then a trip, then a place album (the more specific level first: the user chose
///    towns), then the album of a repeatedly visited place, then documents, screenshots,
///    themes, and last a place still waiting for a name. Under one name in one area two
///    suggestions are one album to the user: then the less telling one's photos need only be
///    mostly in the other, and the album of the visits to a place gives way to that place's
///    own album (Fuchs' iPhone 2.12.2026, I-11: a town twice under "Länder und Orte"). The album
///    of routine visits is the only one its photos have (E30-50): what it gives way to takes
///    all of them over, also those taken in the next town (BEFUNDE Z330), and it never gives way
///    to a trip.
///    A town or region whose photos all lie in trips has no album, however many trips there are and
///    even where a trip was there only in part (Fuchs 22.12.2026, E30-116): it would hold the same
///    photos once more. Not a country, which the user switches on, and not the album of routine
///    visits, whose trips have none.
///    Different photos under one name are told apart in the name (`distinctTitles`).
/// Years, months, media types, messengers and people are left as they are: they are opt-in,
/// and the user asked for exactly that view.
extension ProposalEngine {
    /// A share of photos this high inside one trip makes a place or theme part of that trip.
    static let nestedShare = 0.9
    /// Two suggestions are the same album when each holds at least this share of the other.
    static let sameAlbumShare = 0.9

    func curated(_ proposals: [AlbumProposal], profile: LibraryProfile) -> [AlbumProposal] {
        var standIns: [StandIn] = [], insideTrips: [AlbumProposal] = []
        return curated(proposals, home: HomeContext(profile: profile), standIns: &standIns, insideTrips: &insideTrips)
    }

    /// - Parameters:
    ///   - home: which countries, regions and towns are home at some time (rule 1).
    ///   - standIns: gets, for every suggestion left out under rule 2 or 3, the suggestion that
    ///     stands for its photos. Rule 1 has none: home is no album at all.
    ///   - insideTrips: gets the place albums left out because trips hold all their photos (rule 3). An album
    ///     made for one earlier stays as it is and keeps its photos sorted (`Suggestions.withheld`).
    ///   - users: the suggestions that are the user's (named, chosen or with their album,
    ///     `ProposalEngine.suggestEachPlaceOnce`). Such a frequent or recurring place is never
    ///     left out under rule 3 for another place, trip or place album (re-review 18.11.: at
    ///     480 of 500 shared photos the named place went).
    ///   - facts: for what a suggestion says of itself once it took photos over (`takingOver`).
    func curated(_ proposals: [AlbumProposal], home: HomeContext, standIns: inout [StandIn], insideTrips: inout [AlbumProposal],
                 users: Set<AlbumistID> = [], facts: [AssetFacts] = []) -> [AlbumProposal] {
        let tripFolder = labels.folder(for: .trips)
        func isPlaceAlbum(_ p: AlbumProposal) -> Bool {
            if case .placeCollection = p.kind { return !p.isMadeOfTrips(legacyTripFolder: tripFolder) }
            return false
        }
        /// The album of the trips to a place, shown in the place's area.
        func isVisitsAlbum(_ p: AlbumProposal) -> Bool { p.isMadeOfTrips(legacyTripFolder: tripFolder) }
        func isTheme(_ p: AlbumProposal) -> Bool {
            if case .imageCategory = p.kind { return true }
            return false
        }

        // 1. Everyday places: the home of any time (the one the user chose, or the detected one).
        var list = proposals.filter { p in !(isPlaceAlbum(p) && p.placeKeys.contains(where: home.isHomeAtSomeTime)) }

        // 2. Places and themes inside a single trip.
        var tripOf: [AssetID: Int] = [:]
        let trips = list.filter { $0.kind == .trip }
        for (index, trip) in trips.enumerated() { for id in trip.assetIDs { tripOf[id] = index } }
        if !trips.isEmpty {
            list.removeAll { p in
                guard isPlaceAlbum(p) || isTheme(p), !p.assetIDs.isEmpty else { return false }
                var perTrip: [Int: Int] = [:]
                for id in p.assetIDs { if let t = tripOf[id] { perTrip[t, default: 0] += 1 } }
                guard let most = perTrip.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }),
                      Double(most.value) >= Double(p.assetIDs.count) * Self.nestedShare else { return false }
                let trip = trips[most.key]
                standIns.append(StandIn(area: p.kind.area, suggestion: trip.id, dropped: p.id,
                                        assetIDs: p.assetIDs.intersection(trip.assetIDs), reason: .partOfTrip))
                return true
            }
        }

        // A screenshot album inside a document album: the documents already hold those
        // screenshots ("Flugbuchungen" inside "Tickets").
        var documentOf: [AssetID: [Int]] = [:]
        let documents = list.filter { if case .documentCategory = $0.kind { return true } else { return false } }
        for (index, document) in documents.enumerated() { for id in document.assetIDs { documentOf[id, default: []].append(index) } }
        if !documents.isEmpty {
            list.removeAll { p in
                guard case .screenshotCategory = p.kind, !p.assetIDs.isEmpty else { return false }
                var perDocument: [Int: Int] = [:]
                for id in p.assetIDs { for d in documentOf[id] ?? [] { perDocument[d, default: 0] += 1 } }
                guard let most = perDocument.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }),
                      Double(most.value) >= Double(p.assetIDs.count) * Self.nestedShare else { return false }
                let document = documents[most.key]
                standIns.append(StandIn(area: p.kind.area, suggestion: document.id, dropped: p.id,
                                        assetIDs: p.assetIDs.intersection(document.assetIDs), reason: .partOfDocuments))
                return true
            }
        }

        // 3. The same photos under two names.
        func preference(_ p: AlbumProposal) -> Int? {
            switch p.kind {
            // Still without a name: after the others. Named in the app (`users`): like named.
            case .frequentPlace: return p.requiresUserName && !users.contains(p.id) ? 90 : 0
            case .trip: return 10
            case .placeCollection(let level):
                // Deeper levels first: a town before its country.
                return isPlaceAlbum(p) ? 20 + (PlaceLevel.pointOfInterest.rawValue - level.rawValue) : 40
            case .documentCategory: return 50
            case .screenshotCategory: return 60
            case .imageCategory: return 70
            default: return nil
            }
        }
        let ranked = list.enumerated().compactMap { offset, p in preference(p).map { (offset, $0) } }
            .sorted { a, b in
                let (pa, pb) = (list[a.0], list[b.0])
                if a.1 != b.1 { return a.1 < b.1 }
                if pa.assetIDs.count != pb.assetIDs.count { return pa.assetIDs.count > pb.assetIDs.count }
                return pa.id.rawValue < pb.id.rawValue
            }
        /// The albums of routine visits (`routineAlbums`).
        let holdsVisits = Set(standIns.lazy.filter { $0.reason == .routineVisit }.map(\.suggestion))
        /// Per suggestion kept, the photos it takes over. Given at the end: which suggestions are the same is
        /// weighed by the photos each found itself.
        var takenOver: [Int: Set<AssetID>] = [:]
        var keptOf: [AssetID: [Int]] = [:]
        var dropped = Set<Int>()
        /// The photos of the trips that stay. Complete before the first place album: trips rank before them.
        var onTrips = Set<AssetID>(), keptTrips = Set<AlbumistID>()
        for (offset, _) in ranked {
            let p = list[offset]
            var shared: [Int: Int] = [:]
            for id in p.assetIDs { for k in keptOf[id] ?? [] { shared[k, default: 0] += 1 } }
            /// The visits to a place are in its own album too, nearby photos aside (I-11).
            func isTownOfVisits(_ q: AlbumProposal) -> Bool {
                isVisitsAlbum(p) && isPlaceAlbum(q) && !Set(q.placeKeys).isDisjoint(with: p.placeKeys)
            }
            // A town or region whose photos all lie in trips has no album of its own (E30-116). The album of the visits
            // still gives way to its town's own album where that stays, and is not kept back beside it: one album a place.
            if case .placeCollection(let level) = p.kind, level > .country, !p.assetIDs.isEmpty, p.assetIDs.isSubset(of: onTrips),
               !shared.keys.contains(where: { isTownOfVisits(list[$0]) }) {
                dropped.insert(offset)
                if !insideTrips.contains(where: isTownOfVisits) { insideTrips.append(p) }
                for trip in list where trip.kind == .trip && keptTrips.contains(trip.id) {
                    let photos = p.assetIDs.intersection(trip.assetIDs)
                    if !photos.isEmpty {
                        standIns.append(StandIn(area: p.kind.area, suggestion: trip.id, dropped: p.id, assetIDs: photos, reason: .partOfTrip))
                    }
                }
                continue
            }
            func isPlace(_ q: AlbumProposal) -> Bool {
                switch q.kind {
                case .frequentPlace, .trip, .placeCollection: return true
                default: return false
                }
            }
            let isUsersPlace = p.kind == .frequentPlace && users.contains(p.id)
            let name = AlbumTitle.normalized(p.title)
            /// The visits' own place, before a region of the same name: its album takes their photos over.
            func isItsPlace(_ kept: Int) -> Bool {
                holdsVisits.contains(p.id) && isPlaceAlbum(list[kept]) && !Set(list[kept].placeKeys).isDisjoint(with: p.placeKeys)
            }
            let duplicate = shared.filter { kept, count in
                let other = list[kept]
                if isUsersPlace && isPlace(other) { return false }
                // Another trip's album is not the visits' (Z330).
                if other.kind == .trip && holdsVisits.contains(p.id) { return false }
                if isTownOfVisits(other) { return true }
                // One name in one area is one album to the user: the photos of the less telling
                // one need only be mostly in the other (I-11: 632 of a town's 734 photos).
                let sameName = other.kind.area == p.kind.area && AlbumTitle.normalized(other.title) == name
                let base = sameName ? p.assetIDs.count : max(p.assetIDs.count, other.assetIDs.count)
                return Double(count) >= Double(base) * Self.sameAlbumShare
            }.max { isItsPlace($0.key) != isItsPlace($1.key) ? isItsPlace($1.key) : ($0.value, $1.key) < ($1.value, $0.key) }
            if let duplicate {
                dropped.insert(offset)
                let kept = list[duplicate.key]
                let whole = holdsVisits.contains(p.id)
                if whole { takenOver[duplicate.key, default: []].formUnion(p.assetIDs.subtracting(kept.assetIDs)) }
                standIns.append(StandIn(area: p.kind.area, suggestion: kept.id, dropped: p.id,
                                        assetIDs: whole ? p.assetIDs : p.assetIDs.intersection(kept.assetIDs), reason: .samePhotos))
            } else {
                for id in p.assetIDs { keptOf[id, default: []].append(offset) }
                if p.kind == .trip {
                    onTrips.formUnion(p.assetIDs)
                    keptTrips.insert(p.id)
                }
            }
        }
        if takenOver.contains(where: { !$0.value.isEmpty }) {
            let byID = Dictionary(facts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            for (offset, photos) in takenOver { list[offset] = takingOver(photos, into: list[offset], facts: byID) }
        }
        return list.enumerated().filter { !dropped.contains($0.offset) }.map(\.element)
    }

    /// Photos on a trip that no place suggestion holds (their country is the home country or
    /// has too few photos, or went with the trip): the trip's album is their place album, as
    /// curation rule 2 says for a country seen on one trip only.
    func placesOfTrips(_ kept: [AlbumProposal], standIns: [StandIn]) -> [StandIn] {
        var placed = Set<AssetID>()
        for p in kept where p.kind.area == .places { placed.formUnion(p.assetIDs) }
        for s in standIns where s.area == .places { placed.formUnion(s.assetIDs) }
        return kept.compactMap { trip in
            guard trip.kind == .trip else { return nil }
            let open = trip.assetIDs.subtracting(placed)
            return open.isEmpty ? nil : StandIn(area: .places, suggestion: trip.id, dropped: nil, assetIDs: open, reason: .placeOfTrip)
        }
    }

    /// Stand-ins point at a suggestion that is kept: one that was itself left out (a routine
    /// visit's place album with the same photos as a town) hands its photos on to the one kept
    /// for it. Stand-ins that lead nowhere are dropped, and each names only photos its album
    /// holds: counted as waiting for it, others would never count as sorted (I-11, `LibraryStatus`).
    static func resolved(_ standIns: [StandIn], kept: [AlbumProposal]) -> [StandIn] {
        let byID = Dictionary(kept.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var next: [AlbumistID: AlbumistID] = [:]
        for s in standIns { if let dropped = s.dropped, next[dropped] == nil { next[dropped] = s.suggestion } }
        return standIns.compactMap { s in
            var s = s
            var hops = 0
            while byID[s.suggestion] == nil, let further = next[s.suggestion], hops < 8 {
                s.suggestion = further
                hops += 1
            }
            guard let album = byID[s.suggestion] else { return nil }
            s.assetIDs = s.assetIDs.filter { album.assetIDs.contains($0) || album.optionalAssetIDs.contains($0) }
            return s.assetIDs.isEmpty ? nil : s
        }
    }
}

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
