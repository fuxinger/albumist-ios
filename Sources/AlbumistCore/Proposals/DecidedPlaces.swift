import Foundation

/// What the user decided about the suggestion for a place stays with its photos (Z508).
///
/// Such a suggestion is known by the name of its place (`PlaceAlbums`): with only the region known it is "Hessen", and once the
/// towns come the same photos are another suggestion. "Nicht jetzt" was open again then, a chosen one no longer chosen, and
/// the user's own name gone, within minutes of the first analysis, while the user went through its suggestions.
public struct DecidedPlaces: Hashable, Sendable, Codable {
    public struct Photos: Hashable, Sendable, Codable {
        /// Every photo it had since the decision: the towns come one after the other and take them from it step by step.
        var ever: Set<AssetID>
        /// Those it had last.
        var last: Set<AssetID>
    }

    public private(set) var photos: [AlbumistID: Photos] = [:]
    /// What was decided has gone on to another one: "Nicht jetzt" of "Hessen" is Fulda's now. When the next journey there begins as
    /// "Hessen" too, that was not said of its photos.
    public private(set) var goneOn: Set<AlbumistID> = []

    public init() {}

    public var isEmpty: Bool { photos.isEmpty && goneOn.isEmpty }

    /// Looks at the suggestions until now, before others take their place.
    /// - Parameter decided: the suggestions something of the user's hangs on.
    /// - Parameter library: the photos there are; the others are forgotten.
    public mutating func note(_ suggestions: [AlbumProposal], decided: Set<AlbumistID>, library: Set<AssetID>) {
        photos = photos.filter { decided.contains($0.key) }
        goneOn.formIntersection(decided)
        for p in suggestions where Self.isOfAPlace(p) && decided.contains(p.id) && !goneOn.contains(p.id) {
            photos[p.id] = Photos(ever: p.assetIDs.union(photos[p.id]?.ever ?? []), last: p.assetIDs)
        }
        for (id, its) in photos {
            let left = Photos(ever: its.ever.intersection(library), last: its.last.intersection(library))
            photos[id] = left.ever.isEmpty ? nil : left
        }
    }

    /// It stays the suggestion it is, whatever comes.
    public mutating func forget(_ id: AlbumistID) { photos[id] = nil }

    /// It is `now`, which has what was decided.
    public mutating func goOn(_ id: AlbumistID, as now: AlbumProposal) {
        photos[now.id] = Photos(ever: now.assetIDs, last: now.assetIDs)
        photos[id] = nil
        goneOn.insert(id)
        goneOn.remove(now.id)
    }

    /// The suggestions of `new` that are a decided one under another name: a place's too, with almost the same photos, and
    /// nothing decided about them. Never one that is there still with most of its photos: it goes on itself.
    /// - Parameter new: those the user sees. A country kept back has the photos of its only town as well.
    /// - Parameter first: goes before the others where two were the same photos (the chosen ones).
    public func successors(among new: [AlbumProposal], decided: Set<AlbumistID>, first: Set<AlbumistID>) -> [AlbumistID: AlbumistID] {
        let places = new.filter(Self.isOfAPlace)
        let byID = Dictionary(places.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var result: [AlbumistID: AlbumistID] = [:], taken = decided
        for id in photos.keys.sorted(by: { (first.contains($0) ? 0 : 1, $0.rawValue) < (first.contains($1) ? 0 : 1, $1.rawValue) }) {
            guard let its = photos[id] else { continue }
            if let now = byID[id], now.assetIDs.intersection(its.last).count * 2 >= its.last.count { continue }
            let same = places.filter { !taken.contains($0.id) && (Self.almostSame($0.assetIDs, its.ever) || Self.almostSame($0.assetIDs, its.last)) }
            // The most of its photos; the same for every order of the suggestions.
            guard let next = same.max(by: {
                let (a, b) = ($0.assetIDs.intersection(its.ever).count, $1.assetIDs.intersection(its.ever).count)
                return (a, $1.id.rawValue) < (b, $0.id.rawValue)
            }) else { continue }
            result[id] = next.id
            taken.insert(next.id)
        }
        return result
    }

    /// At least nine of ten photos are the same, seen from either.
    private static func almostSame(_ a: Set<AssetID>, _ b: Set<AssetID>) -> Bool {
        let most = max(a.count, b.count)
        guard most > 0, min(a.count, b.count) * 10 >= most * 9 else { return false }
        return a.intersection(b).count * 10 >= most * 9
    }

    /// Of a town, a region, a lake, the visits to one, or a place the user is often at. A trip is known by its photos.
    private static func isOfAPlace(_ p: AlbumProposal) -> Bool {
        switch p.kind {
        case .placeCollection, .frequentPlace: true
        default: false
        }
    }
}

/// A suggestion the user decided on and the one it became (`DecidedPlaces.successors`).
public struct RenamedPlace: Hashable, Sendable {
    public var before: AlbumistID
    public var now: AlbumistID

    public init(before: AlbumistID, now: AlbumistID) { (self.before, self.now) = (before, now) }

    /// The decision and the user's own name go on. What the user did to an album of its own ("Ergänzen", "Behalten") stays
    /// with the suggestion it was said of; and what was decided about the new one meanwhile is not touched. A choice and a name are
    /// no longer the old one's: the next photos under that name were not chosen.
    public func goOn(decisions: inout [AlbumistID: ProposalDecision], titles: inout [AlbumistID: String]) {
        if let decision = decisions[before], Self.goesOn(decision), (decisions[now] ?? .undecided) == .undecided {
            decisions[now] = decision
            decisions[before] = nil
        }
        if let title = titles[before], titles[now] == nil {
            titles[now] = title
            titles[before] = nil
        }
    }

    public static func goesOn(_ decision: ProposalDecision) -> Bool {
        switch decision {
        case .reject, .createNew: true
        default: false
        }
    }

    /// The same for what is stored beside the decisions: "Nicht jetzt", an album deleted in Photos, photos taken out, an album
    /// that does not fit.
    public func goOn(_ overrides: [UserOverride]) -> [UserOverride] {
        let there = Set(overrides.map { Said(scope: $0.scope, decision: $0.decision) })
        return overrides.compactMap { override -> UserOverride? in
            let scope: UserOverride.Scope
            switch override.scope {
            case .source(before): scope = .source(now)
            case .assetInSource(let photo, before): scope = .assetInSource(photo, now)
            case .albumForSource(let album, before): scope = .albumForSource(album, now)
            default: return nil
            }
            guard !there.contains(Said(scope: scope, decision: override.decision)) else { return nil }
            return UserOverride(scope: scope, decision: override.decision, ruleID: override.ruleID, createdAt: override.createdAt)
        }
    }

    private struct Said: Hashable {
        var scope: UserOverride.Scope
        var decision: UserOverride.Decision
    }
}
