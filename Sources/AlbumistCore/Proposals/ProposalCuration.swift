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
    /// trip only are not among them (curation rules 1 and 2). Motifs beyond the most that are shown are here too
    /// (`ProposalEngine.themeProposals`).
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
/// 1. Where the user lives is not an album (see `HomeContext`, `LibraryProfile`). Nor is the town they have moved to
///    (`NewHome`) as long as most of its photos were taken at home, unless they have its album already.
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
    ///   - facts: which photos were taken at home (rule 1), and for what a suggestion says of itself once it took photos over
    ///     (`takingOver`).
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

        /// What a motif weighs: only the user's own photos. With a few forwarded ones, which lie in no trip, an afternoon at the sea would be
        /// an album beside its trip (E30-187). One that is the user's stays as it was, and so does every other suggestion.
        let forwarded = proposals.contains(where: isTheme) ? AnalysisSnapshot.forwarded(in: facts) : []
        func weighed(_ p: AlbumProposal) -> Set<AssetID> {
            isTheme(p) && !forwarded.isEmpty && !users.contains(p.id) ? p.assetIDs.subtracting(forwarded) : p.assetIDs
        }

        // 1. Everyday places: the home of any time (the one the user chose, or the detected one), and the one they have moved to.
        let moved = movedTo(proposals.filter(isPlaceAlbum), home: home, users: users, facts: facts)
        var list = proposals.filter { p in
            if isPlaceAlbum(p) && p.placeKeys.contains(where: home.isHomeAtSomeTime) { return false }
            return !moved.contains { $0.id == p.id || isAnotherName(p, for: $0, users: users) }
        }

        // 2. Places and themes inside a single trip.
        var tripOf: [AssetID: Int] = [:]
        let trips = list.filter { $0.kind == .trip }
        for (index, trip) in trips.enumerated() { for id in trip.assetIDs { tripOf[id] = index } }
        if !trips.isEmpty {
            list.removeAll { p in
                guard isPlaceAlbum(p) || isTheme(p), !p.assetIDs.isEmpty else { return false }
                var perTrip: [Int: Int] = [:]
                let photos = weighed(p)
                for id in photos { if let t = tripOf[id] { perTrip[t, default: 0] += 1 } }
                guard let most = perTrip.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }),
                      Double(most.value) >= Double(photos.count) * Self.nestedShare else { return false }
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
        let weights = list.map { weighed($0).count }
        func weighsLess(_ offset: Int) -> Bool { weights[offset] != list[offset].assetIDs.count }
        let ranked = list.enumerated().compactMap { offset, p in preference(p).map { (offset, $0) } }
            .sorted { a, b in
                let (pa, pb) = (list[a.0], list[b.0])
                if a.1 != b.1 { return a.1 < b.1 }
                if weights[a.0] != weights[b.0] { return weights[a.0] > weights[b.0] }
                return pa.id.rawValue < pb.id.rawValue
            }
        /// The albums of routine visits (`routineAlbums`).
        let holdsVisits = Set(standIns.lazy.filter { $0.reason == .routineVisit }.map(\.suggestion))
        /// Per suggestion kept, the photos it takes over. Given at the end: which suggestions are the same is
        /// weighed by the photos each found itself.
        var takenOver: [Int: Set<AssetID>] = [:]
        /// The photos without a location it offers from then on, the same way (`AlbumProposal.offering`, Z367).
        var offeredThen: [Int: Set<AssetID>] = [:]
        var unofferedThen: [Int: Set<AssetID>] = [:]
        var keptOf: [AssetID: [Int]] = [:]
        var dropped = Set<Int>()
        /// The photos of the trips that stay. Complete before the first place album: trips rank before them.
        var onTrips = Set<AssetID>()
        for (offset, _) in ranked {
            let p = list[offset]
            /// With each suggestion kept: the photos both have, and those of them that count in both (`weighed`). Counted in one go:
            /// for every pair anew it took half a minute with 50,000 photos (second check, N1).
            var shared: [Int: Int] = [:], sharedOwn: [Int: Int] = [:]
            for id in p.assetIDs {
                guard let holding = keptOf[id] else { continue }
                let isForwarded = forwarded.contains(id)
                for k in holding {
                    shared[k, default: 0] += 1
                    if !isForwarded || !(weighsLess(offset) || weighsLess(k)) { sharedOwn[k, default: 0] += 1 }
                }
            }
            /// The visits to a place are in its own album too, nearby photos aside (I-11).
            func isTownOfVisits(_ q: AlbumProposal) -> Bool {
                isVisitsAlbum(p) && isPlaceAlbum(q) && !Set(q.placeKeys).isDisjoint(with: p.placeKeys)
            }
            // A town or region whose photos all lie in trips has no album of its own (E30-116). The album of the visits
            // still gives way to its town's own album where that stays, and is not kept back beside it: one album a place.
            // Nor has a frequent place nobody named: "Häufiger Ort in Rom" would be the town's album again.
            let onlyWithPhotosOfNoTrip = switch p.kind {
            case .placeCollection(let level): level > .country
            case .frequentPlace: p.requiresUserName && !users.contains(p.id)
            default: false
            }
            if onlyWithPhotosOfNoTrip, !p.assetIDs.isEmpty, p.assetIDs.isSubset(of: onTrips),
               !shared.keys.contains(where: { isTownOfVisits(list[$0]) }) {
                dropped.insert(offset)
                if !insideTrips.contains(where: isTownOfVisits) { insideTrips.append(p) }
                for trip in shared.keys.sorted().map({ list[$0] }) where trip.kind == .trip {
                    standIns.append(StandIn(area: p.kind.area, suggestion: trip.id, dropped: p.id,
                                            assetIDs: p.assetIDs.intersection(trip.assetIDs), reason: .partOfTrip))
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
                // Like with like: beside a motif of the user's all photos of both count, else the user's own (E30-187).
                let all = users.contains(p.id) || (isTheme(other) && users.contains(other.id))
                let mine = all ? p.assetIDs.count : weights[offset], its = all ? other.assetIDs.count : weights[kept]
                let both = all ? count : sharedOwn[kept, default: 0]
                return both > 0 && Double(both) >= Double(sameName ? mine : max(mine, its)) * Self.sameAlbumShare
            }.max { isItsPlace($0.key) != isItsPlace($1.key) ? isItsPlace($1.key) : ($0.value, $1.key) < ($1.value, $0.key) }
            if let duplicate {
                dropped.insert(offset)
                let kept = list[duplicate.key]
                let whole = holdsVisits.contains(p.id)
                if whole {
                    takenOver[duplicate.key, default: []].formUnion(p.assetIDs.subtracting(kept.assetIDs))
                    offeredThen[duplicate.key, default: []].formUnion(p.optionalAssetIDs)
                    unofferedThen[duplicate.key, default: []].formUnion(p.unofferedAssetIDs ?? [])
                }
                standIns.append(StandIn(area: p.kind.area, suggestion: kept.id, dropped: p.id,
                                        assetIDs: whole ? p.assetIDs : p.assetIDs.intersection(kept.assetIDs), reason: .samePhotos))
            } else {
                for id in p.assetIDs { keptOf[id, default: []].append(offset) }
                if p.kind == .trip { onTrips.formUnion(p.assetIDs) }
            }
        }
        if takenOver.contains(where: { !$0.value.isEmpty }) {
            let byID = Dictionary(facts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            for (offset, photos) in takenOver { list[offset] = takingOver(photos, into: list[offset], facts: byID) }
        }
        for (offset, photos) in offeredThen { list[offset] = list[offset].offering(photos, unoffered: unofferedThen[offset] ?? []) }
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
            s.assetIDs = s.assetIDs.filter {
                album.assetIDs.contains($0) || album.optionalAssetIDs.contains($0) || album.unofferedAssetIDs?.contains($0) == true
            }
            return s.assetIDs.isEmpty ? nil : s
        }
    }
}

// MARK: The home of somebody who has moved

extension ProposalEngine {
    /// The albums of `places` that are where the user has moved to (`NewHome`; BEFUNDE Z731: „Basel“ with 277 photos from home). One the user has,
    /// named or chose stays, and so does a town they had been to more often than they were at home there until now.
    private func movedTo(_ places: [AlbumProposal], home: HomeContext, users: Set<AlbumistID>, facts: [AssetFacts]) -> [AlbumProposal] {
        let new = places.filter { p in
            p.placeKeys.contains { home.isNewHome($0) } && !users.contains(p.id) && !p.placeKeys.contains { users.contains(PlaceAlbums.id(ofPlace: $0)) }
        }
        guard !new.isEmpty else { return [] }
        let atHome = Set(facts.lazy.filter(\.atHome).map(\.id))
        return new.filter { 2 * $0.assetIDs.count(where: atHome.contains) > $0.assetIDs.count }
    }

    /// Whether `p` holds the photos of `town` under another name: „Häufiger Ort in Basel“, or the region with hardly anything besides. Without
    /// the town it would take its place in the list, also after a no to the town.
    private func isAnotherName(_ p: AlbumProposal, for town: AlbumProposal, users: Set<AlbumistID>) -> Bool {
        switch p.kind {
        case .frequentPlace where settings.frequentPlaces.suggestHome: return false
        case .frequentPlace, .placeCollection: break
        default: return false
        }
        guard !users.contains(p.id) else { return false }
        let both = p.assetIDs.count(where: town.assetIDs.contains)
        return Double(both) >= Double(max(p.assetIDs.count, town.assetIDs.count)) * Self.sameAlbumShare
    }
}
