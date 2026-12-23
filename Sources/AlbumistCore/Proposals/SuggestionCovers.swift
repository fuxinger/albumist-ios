import Foundation

/// The photo a suggestion shows, by one rule on every screen: the start page's big trip and shelf, the lists, its own page,
/// the pin and the row on the map (which of them is sharp on this iPhone: `CoverChoices`). Until 22.12.2026 the big trip and the trip's page put the
/// user's favourites first and the others did not, and the map had a rule of its own, so one trip had up to three pictures
/// (design review 22.12.2026, point 1; A144, D-13): Iceland was a dune in "Deine Reisen", a leaf on its page and a
/// waterfall on the map. An album in Photos keeps its own cover, as Photos and the tab "Alben" show it (`PlanCovers`).
public struct SuggestionCovers: Sendable {
    private let dates: [AssetID: Date]
    private let ranks: [AssetID: PreviewRank]
    private let facts: FactsByID

    public init(dates: [AssetID: Date], ranks: [AssetID: PreviewRank], facts: FactsByID) {
        self.dates = dates
        self.ranks = ranks
        self.facts = facts
    }

    /// The photos its cover tries, best first (`BeautifulCovers`, E30-132): a trip shows its most beautiful photo, the user's
    /// favourites first; any other suggestion one of its own out of its best, so that a country does not show the picture of its trip.
    /// Before the image analysis its own cover leads. Never a screenshot, a document or a sensitive photo, a blurred one only when
    /// there is nothing else, and none of `removed`, which the user took out. One pass over the suggestion's photos.
    public func candidates(of proposal: AlbumProposal, removed: Set<AssetID> = []) -> [AssetID] {
        BeautifulCovers.candidates(proposal.assetIDs.subtracting(removed),
                                   lead: Self.own(of: proposal, removed: removed, ranks: ranks).flatMap { ranks[$0] == .unknown ? $0 : nil },
                                   own: proposal.kind == .trip ? nil : proposal.id, dates: dates, ranks: ranks, look: facts.look)
    }

    /// Per suggestion of `proposals` the photo it shows first; none for one without a photo to show.
    public func first(of proposals: [AlbumProposal], removed: [AlbumistID: Set<AssetID>] = [:]) -> [AlbumistID: AssetID] {
        var covers: [AlbumistID: AssetID] = [:]
        for proposal in proposals { covers[proposal.id] = candidates(of: proposal, removed: removed[proposal.id] ?? []).first }
        return covers
    }

    /// The suggestion's own cover, drawn by lot: the one the analysis chose unless that is a document or a screenshot while it has
    /// ordinary photos, never a sensitive document (`PreviewPicker.cover`). `nil` when it has no photo to show.
    public static func own(of proposal: AlbumProposal, removed: Set<AssetID> = [], ranks: [AssetID: PreviewRank]) -> AssetID? {
        // The usual case, without going through the suggestion's photos: its cover is an
        // ordinary photo that is still in it.
        if let cover = proposal.coverAssetID, ranks[cover] == nil, !removed.contains(cover), proposal.assetIDs.contains(cover) {
            return cover
        }
        return PreviewPicker.cover(proposal.assetIDs.subtracting(removed), preferred: proposal.coverAssetID, proposal: proposal.id, ranks: ranks)
    }
}
