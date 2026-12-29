import Foundation

/// What the learned album rule (`AlbumRule`, E30-149) makes of this library beside the rule before it, for the diagnostic report:
/// only numbers. It shows whether a real library behaves as the photos the rule was learned and tested on.
public struct AlbumRuleReport: Hashable, Sendable {
    /// The photos of one motif.
    struct Count: Hashable, Sendable {
        var category: String
        /// By the learned rule, by the motif's own label (until E30-149), and by both.
        var now = 0, before = 0, both = 0
    }

    /// Photos looked at: those a motif album can hold, with a stored image result.
    var photos = 0
    /// The 16 motifs in the order of the table.
    var counts: [Count] = []
    /// Motifs with enough photos for an album, and the motif albums suggested now.
    var enough = 0, suggested = 0
    /// How long the rule took over all these photos.
    var milliseconds = 0
    /// Photos covers and the film leave out as papers, now and until E30-149, and those of before that show again (`ContentAnalysis.isPaper`).
    var papers = 0, papersBefore = 0, showAgain = 0
    /// Of those of before: still hidden, because nobody has looked yet whether nothing stood on them (`AnalysisPipeline.needsSecondLook`).
    var waiting = 0
    /// Hidden although the rule sees no paper: the text looks like a card, an ID or a key (Z596), or it is empty and nobody knows whether
    /// something stood there, because a secret was withheld or the original lies only in iCloud (Z595).
    var hiddenByText = 0, hiddenByAnEmptyText = 0

    /// `facts`: the photos the suggestions were made of. `suggested`: the open suggestions for motif albums. `waiting`: the photos that
    /// wait for their second look.
    public init(facts: [AssetFacts], contents: [AssetID: ContentAnalysis], suggested: Int, waiting: Set<AssetID> = [], engine: ProposalEngine) {
        self.suggested = suggested
        let read = facts.filter { !$0.asset.isScreenshotLike }
            .compactMap { fact in contents[fact.id].map { $0.labels.map { (identifier: $0.identifier, confidence: $0.confidence) } } }
        photos = read.count
        let clock = ContinuousClock(), start = clock.now
        let now = read.map(ImageTaxonomy.categories)
        milliseconds = Int(((clock.now - start) / .milliseconds(1)).rounded())
        let before = read.map(ImageTaxonomy.categoriesByOwnLabels)
        let needed = engine.settings.imageCategories.minimumReliability
        counts = AlbumRule.learned.motifs.map { motif in
            var count = Count(category: motif.category)
            for (now, before) in zip(now, before) {
                let isNow = (now[motif.category] ?? .uncertain) >= needed, wasBefore = (before[motif.category] ?? .uncertain) >= needed
                count.now += isNow ? 1 : 0
                count.before += wasBefore ? 1 : 0
                count.both += isNow && wasBefore ? 1 : 0
            }
            return count
        }
        for fact in facts where !fact.asset.isScreenshotLike {
            let wasPaper = contents[fact.id]?.isDocumentLike == true
            papers += fact.looksLikeDocument ? 1 : 0
            papersBefore += wasPaper ? 1 : 0
            showAgain += wasPaper && PreviewRank(fact) == .photo ? 1 : 0
            self.waiting += waiting.contains(fact.id) ? 1 : 0
            guard !fact.looksLikeDocument else { continue }
            hiddenByText += fact.textLooksSensitive ? 1 : 0
            hiddenByAnEmptyText += fact.recognizedText?.isEmpty == true && !fact.nothingToRead ? 1 : 0
        }
        enough = engine.themes(in: facts, profile: LibraryProfile(facts: facts, trips: [])).count(where: \.isOfOwnPhotos)
    }

    public var lines: [String] {
        let motifs = counts.map { "\($0.category) \($0.now)/\($0.before)/\($0.both)" }.joined(separator: ", ")
        return [
            "album rule \(AlbumRuleTable.source.prefix(8)), photos \(photos), motifs over the minimum \(enough), suggested \(suggested), "
                + "took \(milliseconds) ms",
            "album rule photos now/before/both: \(motifs)",
            "album rule papers now/before \(papers)/\(papersBefore), show again \(showAgain), wait for a second look \(waiting)",
            "album rule hidden beside papers: by its text \(hiddenByText), by an empty text \(hiddenByAnEmptyText)",
        ]
    }
}
