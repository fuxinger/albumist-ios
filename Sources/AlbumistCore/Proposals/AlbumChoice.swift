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
        switch shown(for: proposal, decision: decision, match: match, name: name) {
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

    /// What the sheet shows as happening now: the user's own decision, else what the suggestion's
    /// button does (`ProposalDecision.recommended`). "Fertig" goes on from it (`change`).
    public static func shown(for proposal: AlbumProposal, decision: ProposalDecision, match: MatchResult?,
                             name: String?) -> ProposalDecision {
        decision.isAccepted ? decision : ProposalDecision.recommended(for: proposal, match: match, userTitle: name)
    }

    /// The photos the user's album `album` gets once it is chosen, under its name in the sheet:
    /// the number the suggestion's button then says ("N Fotos ergänzen", `ProposalOutcome`), so
    /// both show the same; 0 when the album holds them all. `removed`: photos the user took out
    /// of the suggestion; `overrides`: photos the plan leaves out of the album, such as one the
    /// user took out of it by hand (second check of A101, N-1: the sheet said "2 Fotos kommen
    /// dazu", and "Fertig" stored them, for a plan that adds none).
    public static func photosAdded(to album: CollectionID, proposal: AlbumProposal, match: MatchResult?,
                                   inventory: CollectionInventory, removed: Set<AssetID> = [],
                                   overrides: OverrideSet = OverrideSet()) -> Int {
        let outcome = ProposalOutcome(proposal: proposal, decision: .extendExisting(album), userTitle: nil, match: match,
                                      inventory: inventory, removed: removed, overrides: overrides)
        if case .addsTo(_, _, let count) = outcome { return count }
        return 0
    }

    /// "Fertig" can be tapped: something is chosen, and a new album has a name.
    public static func canFinish(_ choice: AlbumChoice?, name: String) -> Bool {
        guard let choice else { return false }
        return choice != .newAlbum || UserTitle.stored(name) != nil
    }

    /// What the sheet opened on: the choice with the check mark, the new album's name in the
    /// field, and what it showed as happening (`shown(for:…)`). "Fertig" compares with it (`change`).
    public struct Opened: Equatable, Sendable {
        public var choice: AlbumChoice?
        public var name: String
        public var shown: ProposalDecision

        public init(choice: AlbumChoice?, name: String, shown: ProposalDecision) {
            self.choice = choice
            self.name = name
            self.shown = shown
        }

        /// The sheet of `proposal` as it opens (`current`, `shown`), with `name` in the field;
        /// `given`: the name the new album has now (typed in the suggestion or stored).
        public init(for proposal: AlbumProposal, decision: ProposalDecision, match: MatchResult?, given: String?, name: String) {
            self.init(choice: AlbumChoice.current(for: proposal, decision: decision, match: match, name: given), name: name,
                      shown: AlbumChoice.shown(for: proposal, decision: decision, match: match, name: given))
        }
    }

    /// What "Fertig" stores (`AppModel.setDecision`, and `setUserTitle` with a new album's name).
    public struct Change: Equatable, Sendable {
        public var decision: ProposalDecision
        /// The new album's name; nil for an album of the user's, whose name stays.
        public var title: String?
    }

    /// What "Fertig" stores for `choice` with `name` in the field, after the sheet opened as
    /// `opened` says: nil when nothing changed (the same choice, the same name), so a look at the
    /// sheet decides nothing, and nil for a new album without a name. `photosAdded`: what the
    /// chosen album of the user's gets (`photosAdded(to:…)`), the number under it in the sheet.
    ///
    /// The one change without a tap: the sheet opened on an album of the user's whose decision
    /// leaves out the suggestion's new photos ("Behalten", or a new name or folder for it alone),
    /// and the sheet says "N Fotos kommen dazu" under it. "Fertig" then takes what the sheet says:
    /// the same decision with the photos, a new name or folder kept. Before, "Fertig" stored
    /// nothing, the card still said "Schon in deinem Album", and the photos never came in (second
    /// check of A101, M-4).
    public static func change(from opened: Opened, to choice: AlbumChoice, name: String, photosAdded: Int) -> Change? {
        switch choice {
        case .newAlbum:
            guard let title = UserTitle.stored(name) else { return nil }
            if opened.choice == .newAlbum && title == UserTitle.stored(opened.name) { return nil }
            return Change(decision: .createNew(title: title, folderPath: nil), title: title)
        case .existing(let id):
            guard opened.choice == choice else { return Change(decision: .extendExisting(id), title: nil) }
            guard photosAdded > 0, let adding = withPhotos(opened.shown, album: id) else { return nil }
            return Change(decision: adding, title: nil)
        }
    }

    /// `decision` for the user's album `album` with the suggestion's photos added, when it leaves
    /// them out; nil when it adds them already or is about another album.
    static func withPhotos(_ decision: ProposalDecision, album: CollectionID) -> ProposalDecision? {
        switch decision {
        case .keepExisting(album):
            return .extendExisting(album)
        case .renameExisting(album, newTitle: let title, extend: false):
            return .renameExisting(album, newTitle: title, extend: true)
        case .moveExisting(album, folderPath: let folderPath, extend: false):
            return .moveExisting(album, folderPath: folderPath, extend: true)
        default:
            return nil
        }
    }
}
