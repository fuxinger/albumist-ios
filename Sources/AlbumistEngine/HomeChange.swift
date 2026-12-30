import Foundation
import AlbumistCore

/// Suggestions the user chose (accepted, not created yet) before a change in "Dein Zuhause"
/// would have changed or dropped them. A change of home never changes what the user already
/// chose: such a suggestion keeps the content it had when it was chosen, in this and every
/// later run, until it is created, deselected, or the suggestions give it back unchanged.
/// Store key `user.heldSuggestions`.
public enum HeldSuggestions {
    /// `held` with the suggestions of `before` that the user chose and that `new` would change
    /// or drop. A suggestion held already keeps the version it was chosen in.
    /// `onlyTowns`: only the names of the towns came (Z508). A suggestion with all its photos takes the better name, and the photos
    /// that belong to it by now: held for those it gained, the album was made without them (BEFUNDE Z650). `mayLeave`: photos that
    /// are gone or that the user took out since; without them it lost none.
    public static func adding(_ before: [AlbumProposal], to held: [AlbumProposal], decisions: [AlbumistID: ProposalDecision],
                              new: Suggestions, onlyTowns: Bool = false, mayLeave: (AssetID) -> Bool = { _ in false }) -> [AlbumProposal] {
        var result = held
        var heldIDs = Set(held.map(\.id))
        let newByID = Dictionary((new.open + new.dismissed).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for p in before where decisions[p.id]?.isAccepted == true && !heldIDs.contains(p.id)
            && !(newByID[p.id].map { onlyTowns ? p.assetIDs.subtracting($0.assetIDs).allSatisfy(mayLeave) : same($0, p) } ?? false) {
            result.append(p)
            heldIDs.insert(p.id)
        }
        return result
    }

    /// `held` with the trips of `trips` that are another one in `new`, or none, only because the home is found another way since
    /// (`HomeRule`): someone began to go to and fro every week, or these are the first suggestions since the update. The user changed
    /// nothing, so no trip they chose or named changes by it. One with all its photos and its days is the same trip, and photos added to
    /// it are its own as always.
    /// - Parameter trips: those of the suggestions before that the user chose or named.
    /// - Parameter mayLeave: photos that are gone or that the user took out since.
    public static func adding(trips: [AlbumProposal], to held: [AlbumProposal], new: Suggestions,
                              mayLeave: (AssetID) -> Bool = { _ in false }) -> [AlbumProposal] {
        let heldIDs = Set(held.map(\.id))
        let newByID = Dictionary((new.open + new.dismissed).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return held + trips.filter { trip in
            guard !heldIDs.contains(trip.id) else { return false }
            guard let now = newByID[trip.id] else { return true }
            return now.dateRange != trip.dateRange || !trip.assetIDs.subtracting(now.assetIDs).allSatisfy(mayLeave)
        }
    }

    /// Puts the held suggestions that are still chosen into `suggestions` in place of their new
    /// version (or back, when they are gone). Returns those still held: one that is no longer
    /// chosen, or that the suggestions now make exactly as it was chosen, is let go.
    /// Photos no longer in `library` (deleted in Photos, or a backup restored on another
    /// iPhone) leave a held suggestion; one with none of its photos left is let go.
    /// `inView`: the photos that may be shown, when fewer than `library` (under "Ausgewählte
    /// Fotos" the others are set aside, review P1-07): the suggestion keeps them and is shown
    /// with the shared ones only, or not at all with none shared. It is not let go meanwhile:
    /// made from the shared photos, the suggestions may equal it only because the photos that
    /// differ are not shared (third review of P1-07).
    public static func apply(_ held: [AlbumProposal], decisions: [AlbumistID: ProposalDecision], library: Set<AssetID>,
                             inView: Set<AssetID>? = nil, to suggestions: inout Suggestions) -> [AlbumProposal] {
        let partial = inView.map { !library.isSubset(of: $0) } ?? false
        var still: [AlbumProposal] = []
        for old in held where decisions[old.id]?.isAccepted == true {
            let p = only(library, of: old)
            guard !p.assetIDs.isEmpty else { continue }
            let shown = inView.map { only($0, of: p) } ?? p
            if let i = suggestions.open.firstIndex(where: { $0.id == p.id }) {
                if same(suggestions.open[i], p) && !partial { continue }
                if shown.assetIDs.isEmpty { suggestions.open.remove(at: i) } else { suggestions.open[i] = shown }
            } else {
                suggestions.dismissed.removeAll { $0.id == p.id }
                if !shown.assetIDs.isEmpty { suggestions.open.append(shown) }
            }
            still.append(p)
        }
        return still
    }

    /// Whether two versions say the same, whichever of the photos without a location each offers: ignoring one of them, a name read late
    /// or a messenger's album change that, no change in "Dein Zuhause" does (second check of A180, M-2).
    private static func same(_ a: AlbumProposal, _ b: AlbumProposal) -> Bool {
        func offeringAll(_ p: AlbumProposal) -> AlbumProposal {
            var p = p
            p.optionalAssetIDs.formUnion(p.unofferedAssetIDs ?? [])
            p.unofferedAssetIDs = nil
            p.reasons.removeAll { if case .inferredWithoutLocation = $0 { true } else { false } }
            return p
        }
        return offeringAll(a) == offeringAll(b)
    }

    /// A suggestion as it was, with those of its photos that are in `photos` only.
    static func only(_ photos: Set<AssetID>, of proposal: AlbumProposal) -> AlbumProposal {
        var p = proposal
        p.assetIDs.formIntersection(photos)
        p.offerOnly(photos)
        p.coverAssetID = cover(of: p)
        return p
    }

    /// The cover of `p`, or its first photo when the cover left it.
    private static func cover(of p: AlbumProposal) -> AssetID? {
        guard let cover = p.coverAssetID, !p.assetIDs.contains(cover), !p.optionalAssetIDs.contains(cover) else { return p.coverAssetID }
        return p.assetIDs.min()
    }
}

extension AnalysisPipeline.DecisionsGoingOn {
    /// The trips of `previous` that no other rule about home may change (`HeldSuggestions.adding(trips:)`): none while `rule` is the same.
    /// All the user chose, and those they only named (`choices`) but for one that still went on then: it grows with every photo.
    func tripsToKeep(of previous: ProposalSnapshot?, now rule: HomeRule?, choices: [AlbumistID: ProposalDecision]) -> [AlbumProposal] {
        guard let previous, (previous.homeRule ?? .photoDays) != (rule ?? .photoDays) else { return [] }
        return chosenAsTheyWere(previous.proposals).filter { trip in
            let wentOn = trip.dateRange.map { previous.generatedAt.timeIntervalSince($0.end) < 2 * 86_400 } ?? false
            return trip.kind == .trip && (decisions[trip.id]?.isAccepted == true || choices[trip.id]?.isAccepted == true && !wentOn)
        }
    }
}

extension AnalysisPipeline {
    /// `decisions`, with each suggestion the user gave a name, decided nothing else about and has no album of, as if it was chosen.
    func choicesAndNames(_ decisions: [AlbumistID: ProposalDecision]) async throws -> [AlbumistID: ProposalDecision] {
        let titles = try await readable { try await store.value([AlbumistID: String].self, forKey: Key.titles) } ?? [:]
        let named = titles.filter { UserTitle.stored($0.value) != nil && (decisions[$0.key] ?? .undecided) == .undecided }.keys
        guard !named.isEmpty else { return decisions }
        let made = try await store.managedAlbums().reduce(into: Set<AlbumistID>()) { $0.formUnion($1.allSourceIDs) }
        return named.filter { !made.contains($0) }.reduce(into: decisions) { $0[$1] = .createNew(title: nil, folderPath: nil) }
    }
}

/// A change in "Dein Zuhause" (or of the places the user is often at) that no suggestions were
/// made for yet (store key `analysis.pendingHomeChange`). Stored in the same transaction as the
/// change itself, and removed in the same transaction as the first suggestions made after it,
/// whichever step makes them: `AnalysisPipeline.resuggest()`, a run that got the lock first, or
/// the next launch's run when the app was ended in between. Each of them holds what the user
/// chose (`HeldSuggestions`) and tells the overview (`HomeChangeNotice`) against `before`.
/// Under `analysis.*`: "Analyse neu aufbauen" starts over and has nothing to compare with.
public struct PendingHomeChange: Sendable, Codable {
    /// The suggestions before the first change that is not applied yet.
    public var before: ProposalSnapshot
    public var date: Date

    public init(before: ProposalSnapshot, date: Date) {
        self.before = before
        self.date = date
    }
}

/// What a change in "Dein Zuhause" did to the suggestions, for the overview until the user taps
/// OK (store key `user.homeChangeNotice`). Counted against the suggestions before the first
/// change since the last OK, so changing back and forth does not count twice.
public struct HomeChangeNotice: Hashable, Sendable, Codable {
    /// Suggestions shown before the first change (the baseline), with their titles.
    public var shownBefore: [AlbumistID: String]
    /// Suggestions shown or dismissed before the first change.
    public var knownBefore: Set<AlbumistID>
    /// Suggestions shown before that are gone now.
    public var removed: Int
    /// Up to three of their titles, for the card.
    public var removedTitles: [String]
    /// Suggestions that are new.
    public var added: Int
    /// Suggestions the user had chosen that stay as they were chosen.
    public var held: Int
    public var date: Date

    /// Titles kept for the card.
    static let titleCount = 3

    public init(before: ProposalSnapshot, after: ProposalSnapshot, held: Set<AlbumistID>, date: Date) {
        let shown = Dictionary(before.proposals.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        self.init(shownBefore: shown, knownBefore: Set(shown.keys).union(before.dismissed.map(\.id)), after: after, held: held, date: date)
    }

    init(shownBefore: [AlbumistID: String], knownBefore: Set<AlbumistID>, after: ProposalSnapshot, held: Set<AlbumistID>, date: Date) {
        self.shownBefore = shownBefore
        self.knownBefore = knownBefore
        let present = Set(after.proposals.map(\.id)).union(after.dismissed.map(\.id))
        let gone = Set(shownBefore.keys).subtracting(present)
        removed = gone.count
        removedTitles = Array(gone.compactMap { shownBefore[$0] }.sorted().prefix(Self.titleCount))
        added = Set(after.proposals.map(\.id)).subtracting(knownBefore).count
        self.held = held.intersection(shownBefore.keys).count
        self.date = date
    }

    /// A second change before the user tapped OK: counted against the same baseline.
    public func followed(by after: ProposalSnapshot, held: Set<AlbumistID>, date: Date) -> HomeChangeNotice {
        HomeChangeNotice(shownBefore: shownBefore, knownBefore: knownBefore, after: after, held: held, date: date)
    }

    /// Nothing to say: no suggestion went, came or was held.
    public var isEmpty: Bool { removed == 0 && added == 0 && held == 0 }

    /// What the card "Dein Zuhause wurde geändert" says, one short sentence (I-10, Fuchs' iPhone
    /// 2.12.2026: the counts and the names of the suggestions that went were "unverständlich und
    /// zu lang"). Always that the albums in Photos stay as they are (no silent change).
    public enum Line: Hashable, Sendable {
        /// Suggestions went or came: "Die Vorschläge wurden angepasst. Deine Alben bleiben, wie sie sind."
        case adjusted
        /// They went or came, and suggestions the user had chosen stay as chosen.
        case adjustedKeepingTheChoice
        /// None went or came; suggestions the user had chosen stay as chosen.
        case choiceKept
    }

    public var line: Line {
        if removed + added == 0 { return .choiceKept }
        return held > 0 ? .adjustedKeepingTheChoice : .adjusted
    }
}
