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
/// - of a trip the name of the user's album that holds its photos or gets them (A43, 29.11.2026: a trip is named like its album). An
///   album over several trips („Urlaub“) is none of these: the match never keeps or extends it by its photos (`AlbumMatcher`);
/// - the name Albumist gave the suggestion.
///
/// Where the place and the time stand apart, `NameSaysWhen` and the map's `TripTime.apart` take them from this name.
public enum TripName {
    public static func of(_ proposal: AlbumProposal, outcome: ProposalOutcome, userTitle: String?) -> String {
        let own = userTitle.flatMap(UserTitle.stored)
        switch outcome {
        case .newAlbum(let title, _): return title
        // The name the plan gives the user's album; the card's status names it as it is called now.
        case .renames(_, _, let title): return title
        // The place's own title ("Häufiger Ort in Lindau") until it has a name.
        case .needsName: return proposal.title
        case .chooseAlbum: return own ?? proposal.title
        case .addsTo(_, let album, _), .alreadyIn(_, let album), .moves(_, let album, _):
            return own ?? (proposal.kind == .trip && !album.isEmpty ? album : proposal.title)
        }
    }

    /// The same for a view without a card. `decision`: the user's, as the card shows it: one that creates or changes something, else what
    /// Albumist recommends. The photos taken out of the suggestion and the folders change no name.
    public static func of(_ proposal: AlbumProposal, decision: ProposalDecision? = nil, userTitle: String?, match: MatchResult?,
                          inventory: CollectionInventory) -> String {
        let shown = ProposalDecision.shown(decision, for: proposal, match: match, userTitle: userTitle)
        return of(proposal, outcome: ProposalOutcome(proposal: proposal, decision: shown, userTitle: userTitle, match: match, inventory: inventory),
                  userTitle: userTitle)
    }
}

extension ProposalDecision {
    /// What a card shows of a decision: one that creates or changes something, else (none, "Nicht jetzt") what Albumist recommends.
    static func shown(_ decision: ProposalDecision?, for proposal: AlbumProposal, match: MatchResult?, userTitle: String?) -> ProposalDecision {
        if let decision, decision.isAccepted { return decision }
        return recommended(for: proposal, match: match, userTitle: userTitle)
    }
}
