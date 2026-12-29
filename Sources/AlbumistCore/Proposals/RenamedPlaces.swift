import Foundation

/// A suggestion for a place and the one it is now, with the name of its town (`DecidedPlaces.successors`).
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
    /// that does not fit. Said of the new one too, by the ID of what was said of the old one.
    /// - Parameter done: went on before; taken back of the new one since, it is not said again.
    func goOn(_ overrides: [UserOverride], except done: Set<AlbumistID>) -> [AlbumistID: UserOverride] {
        let there = Set(overrides.map { Said(scope: $0.scope, decision: $0.decision) })
        return overrides.reduce(into: [:]) { result, override in
            let scope: UserOverride.Scope
            switch override.scope {
            case .source(before): scope = .source(now)
            case .assetInSource(let photo, before): scope = .assetInSource(photo, now)
            case .albumForSource(let album, before): scope = .albumForSource(album, now)
            default: return
            }
            guard !done.contains(override.id), !there.contains(Said(scope: scope, decision: override.decision)) else { return }
            // Should the deleted album turn up again, it was never deleted for the new one either (`MissingAlbum`, Z678).
            result[override.id] = UserOverride(scope: scope, decision: override.decision, ruleID: override.ruleID, createdAt: override.createdAt,
                                               partOf: override.decision == .doNotRecreateAlbum ? override.id : nil)
        }
    }

    private struct Said: Hashable {
        var scope: UserOverride.Scope
        var decision: UserOverride.Decision
    }
}

/// The places with another name in one set of suggestions (Z508), kept until the app shows that set: so long the user sees the old
/// ones, decides about them, or takes something back.
public struct RenamedPlaces: Hashable, Sendable, Identifiable {
    public let id = UUID()
    /// When the set was made (`ProposalSnapshot.generatedAt`).
    public let madeAt: Date
    /// All of them, decided or not.
    public let places: [RenamedPlace]
    /// What was said of an old one and is said of its new one too, by the ID of the first: the second one's.
    private var copies: [AlbumistID: AlbumistID] = [:]
    /// The new ones that the set shows as dismissed for it.
    private var setAside: Set<AlbumistID>
    /// The overrides the set was made with.
    private let known: Set<AlbumistID>
    /// The set was made without something the user said or took back while it was made.
    private var isOutdated = false

    public init(_ places: [RenamedPlace], madeAt: Date, setAside: Set<AlbumistID> = [], known: Set<AlbumistID> = []) {
        (self.places, self.madeAt, self.setAside, self.known) = (places, madeAt, setAside, known)
    }

    public func goOn(decisions: inout [AlbumistID: ProposalDecision], titles: inout [AlbumistID: String]) {
        for place in places { place.goOn(decisions: &decisions, titles: &titles) }
    }

    /// Others were made since, with what is known now: this set asks for none.
    public mutating func isReplaced() { (setAside, isOutdated) = ([], false) }

    public struct Change: Hashable, Sendable {
        public var adding: [UserOverride] = []
        public var removing: Set<AlbumistID> = []
        /// The set was made without knowing it: a suggestion is missing, or has photos that were taken out.
        public var asksForNewSuggestions = false

        public init() {}
    }

    /// Follows what the user said of the old ones until now: what is new is said of the new ones too, and what was taken back is
    /// taken back of both. The next call finds only what came since.
    /// - Parameter overrides: those stored now; as they are after `change`, for the sets that follow.
    public mutating func follow(_ overrides: inout [UserOverride], _ change: inout Change) {
        let there = Set(overrides.map(\.id)), takenBack = copies.filter { !there.contains($0.key) }
        for (original, copy) in takenBack {
            copies[original] = nil
            guard there.contains(copy) else { continue }
            overrides.removeAll { $0.id == copy }
            // One of a set before this one, or added in this very step.
            if change.adding.contains(where: { $0.id == copy }) { change.adding.removeAll { $0.id == copy } } else { change.removing.insert(copy) }
            isOutdated = true
        }
        for place in places {
            let more = place.goOn(overrides, except: Set(copies.keys))
            for (original, copy) in more.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
                copies[original] = copy.id
                overrides.append(copy)
                change.adding.append(copy)
                // "Nicht jetzt" is seen without: the decision went on as well.
                if copy.decision != .rejectProposal, !known.contains(original) { isOutdated = true }
            }
        }
        let said = OverrideSet(overrides)
        if setAside.contains(where: { !said.isRejected($0) && !said.mustNotRecreate($0) }) { isOutdated = true }
        if isOutdated { change.asksForNewSuggestions = true }
    }
}
