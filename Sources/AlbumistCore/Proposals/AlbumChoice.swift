import Foundation

/// Where a suggestion's photos go, as "Anpassen" asks it (I-03, Fuchs' iPhone 2.12.2026: "Neues
/// Album wählen" did nothing he could see, and the sheet was "unverständlich"): into a new album
/// with the name in its field, or into an album of the user's. The sheet shows the choice with a
/// check mark; "Fertig" takes it, "Abbrechen" leaves everything as it was. Nothing is created
/// there (design review W3): the suggestion's own button makes the album ("Album anlegen") or
/// opens the preview of an album of the user's ("N Fotos ergänzen", Punkt 5).
public enum AlbumChoice: Hashable, Sendable {
    case newAlbum
    case existing(CollectionID)

    /// The choice the sheet opens with: the user's own from before, else what the suggestion's
    /// button does (`ProposalDecision.recommended`), so the check mark says what happens now.
    /// Nothing where Albumist does not decide alone (several albums fit, or none clearly). A
    /// place only the user can name opens on its new album, the name still to type. `name`: the
    /// name the new album has now (typed in the suggestion or stored).
    public static func current(for proposal: AlbumProposal, decision: ProposalDecision, match: MatchResult?,
                               name: String?) -> AlbumChoice? {
        let shown = decision.isAccepted ? decision : ProposalDecision.recommended(for: proposal, match: match, userTitle: name)
        switch shown {
        case .createNew, .merge(target: nil, _, _, _):
            return .newAlbum
        case .keepExisting(let id), .extendExisting(let id), .renameExisting(let id, _, _), .moveExisting(let id, _, _),
             .merge(target: let id?, _, _, _):
            return .existing(id)
        case .undecided, .reject:
            let undecided: Set<MatchStatus> = [.multipleMatches, .ambiguous]
            guard proposal.requiresUserName, !undecided.contains(match?.status ?? .newAlbumRequired) else { return nil }
            return .newAlbum
        }
    }

    /// The photos the user's album `album` gets once it is chosen, under its name in the sheet:
    /// the number the suggestion's button then says ("N Fotos ergänzen", `ProposalOutcome`), so
    /// both show the same; 0 when the album holds them all. `removed`: photos the user took out.
    public static func photosAdded(to album: CollectionID, proposal: AlbumProposal, match: MatchResult?,
                                   inventory: CollectionInventory, removed: Set<AssetID>) -> Int {
        let outcome = ProposalOutcome(proposal: proposal, decision: .extendExisting(album), userTitle: nil, match: match,
                                      inventory: inventory, removed: removed)
        if case .addsTo(_, _, let count) = outcome { return count }
        return 0
    }

    /// "Fertig" can be tapped: something is chosen, and a new album has a name.
    public static func canFinish(_ choice: AlbumChoice?, name: String) -> Bool {
        guard let choice else { return false }
        return choice != .newAlbum || UserTitle.stored(name) != nil
    }

    /// What "Fertig" stores (`AppModel.setDecision`, and `setUserTitle` with a new album's name).
    public struct Change: Equatable, Sendable {
        public var decision: ProposalDecision
        /// The new album's name; nil for an album of the user's, whose name stays.
        public var title: String?
    }

    /// What "Fertig" stores for `choice` with `name` in the field, after the sheet opened on
    /// `opened` with `openedName`: nil when nothing changed (the same choice, the same name), so
    /// a look at the sheet decides nothing, and nil for a new album without a name.
    public static func change(from opened: AlbumChoice?, name openedName: String, to choice: AlbumChoice,
                              name: String) -> Change? {
        switch choice {
        case .newAlbum:
            guard let title = UserTitle.stored(name) else { return nil }
            if opened == .newAlbum && title == UserTitle.stored(openedName) { return nil }
            return Change(decision: .createNew(title: title, folderPath: nil), title: title)
        case .existing(let id):
            if opened == choice { return nil }
            return Change(decision: .extendExisting(id), title: nil)
        }
    }
}
