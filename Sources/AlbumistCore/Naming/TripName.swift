import Foundation

/// The one name of a suggestion, and so of a trip (A229, Fuchs 27.12.2026, E30-167: „Eine Reise heißt überall gleich“): its card and its
/// page, the passport, the globe and the map, its film and the album in it, Siri and the iPhone's search all ask here. Each had a rule of
/// its own before: the card kept the suggestion's name where the map said the album's (A43), the passport named a place, and Siri knew
/// neither a name chosen under „Anpassen“ nor the album's.
///
/// The first of:
/// - the name of the album it makes or renames (`ProposalOutcome`): the user's own for it, else Albumist's, with its period where an
///   album has that name already. So the card, the plan and the receipt say one name;
/// - the name the user gave it;
/// - of a trip the name of the user's album that holds its photos or gets them (A43, 29.11.2026: a trip is named like its album), while
///   the trip is most of that album. An album over several trips („Urlaub“) names none of them, also where the user put them there
///   („Anpassen“): two trips would have one name (second check of A229, K3);
/// - the name Albumist gave the suggestion.
///
/// Where the place and the time stand apart, `NameSaysWhen` and the map's `TripTime.apart` take them from this name.
public enum TripName {
    public static func of(_ proposal: AlbumProposal, outcome: ProposalOutcome, userTitle: String?, match: MatchResult?,
                          inventory: CollectionInventory) -> String {
        let own = userTitle.flatMap(UserTitle.stored)
        switch outcome {
        case .newAlbum(let title, _): return title
        // The name the plan gives the user's album; the card's status names it as it is called now.
        case .renames(_, _, let title): return title
        // The place's own title ("Häufiger Ort in Lindau") until it has a name.
        case .needsName: return proposal.title
        case .chooseAlbum: return own ?? proposal.title
        case .addsTo(let id, let album, _), .alreadyIn(let id, let album), .moves(let id, let album, _):
            if let own { return own }
            guard proposal.kind == .trip, !album.isEmpty, isMost(proposal, of: id, match: match, inventory: inventory) else { return proposal.title }
            return album
        }
    }

    /// Whether more than half of the album's photos are the trip's, so of one trip at most: as the match measured it, else counted.
    private static func isMost(_ trip: AlbumProposal, of album: CollectionID, match: MatchResult?, inventory: CollectionInventory) -> Bool {
        let measured = ([match?.best].compactMap { $0 } + (match?.alternatives ?? [])).first { $0.albumID == album }
        if let measured { return measured.metrics.purity > 0.5 }
        // Out of reach (limited access, a sync): nothing speaks against it.
        guard let photos = inventory[album]?.assetIDs else { return true }
        return 2 * trip.assetIDs.count(where: photos.contains) > photos.count
    }

    /// The same for a view without a card. `decision`: the user's, as the card shows it: one that creates or changes something, else what
    /// Albumist recommends. The photos taken out of the suggestion and the folders change no name.
    public static func of(_ proposal: AlbumProposal, decision: ProposalDecision? = nil, userTitle: String?, match: MatchResult?,
                          inventory: CollectionInventory) -> String {
        let shown = ProposalDecision.shown(decision, for: proposal, match: match, userTitle: userTitle)
        return of(proposal, outcome: ProposalOutcome(proposal: proposal, decision: shown, userTitle: userTitle, match: match, inventory: inventory),
                  userTitle: userTitle, match: match, inventory: inventory)
    }
}

extension ProposalDecision {
    /// What a card shows of a decision: one that creates or changes something, else (none, "Nicht jetzt") what Albumist recommends.
    static func shown(_ decision: ProposalDecision?, for proposal: AlbumProposal, match: MatchResult?, userTitle: String?) -> ProposalDecision {
        if let decision, decision.isAccepted { return decision }
        return recommended(for: proposal, match: match, userTitle: userTitle)
    }
}
