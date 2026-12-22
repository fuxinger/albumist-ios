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

    /// The photos its cover tries, best first (`PreviewPicker.coverCandidates`): its own cover, then the user's favourites,
    /// then the newest analysed photos; a photo Vision rates poorly (dark, blurred, I-07) after the others unless it is a
    /// favourite; never a screenshot, a document or a sensitive photo, and none of `removed`, which the user took out.
    /// One pass over the suggestion's photos.
    public func candidates(of proposal: AlbumProposal, removed: Set<AssetID> = []) -> [AssetID] {
        PreviewPicker.coverCandidates(proposal.assetIDs.subtracting(removed), cover: Self.own(of: proposal, removed: removed, ranks: ranks),
                                      dates: dates, ranks: ranks, favorites: facts.favorites,
                                      poorlyRated: { PreviewPicker.isPoorlyRated(facts[$0]) })
    }

    /// Per suggestion of `proposals` the photo it shows first; none for one without a photo to show.
    public func first(of proposals: [AlbumProposal], removed: [AlbumistID: Set<AssetID>] = [:]) -> [AlbumistID: AssetID] {
        var covers: [AlbumistID: AssetID] = [:]
        for proposal in proposals { covers[proposal.id] = candidates(of: proposal, removed: removed[proposal.id] ?? []).first }
        return covers
    }

    /// The suggestion's own cover: the one the analysis chose unless that is a document or a screenshot while it has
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
