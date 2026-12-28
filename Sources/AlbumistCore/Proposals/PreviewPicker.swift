import Foundation

/// How well a photo suits being shown for a suggestion or album: its preview photos, its cover
/// and the glow behind them, the list rows, the sorting show and the atlas share card. Nothing
/// is ever left out of an album or suggestion because of it; it only decides what is shown for
/// one (owner's iPhone, build 36: "Häufiger Ort in Musterstadt" showed a bank card with a readable
/// card number among its eight preview photos).
/// When in doubt a picture is hidden: privacy wins over a full preview (second review).
public enum PreviewRank: Int, Comparable, Sendable {
    /// An ordinary photo or video the image analysis has looked at.
    case photo
    /// Not looked at by the image analysis yet (or it could not read it): nothing says whether
    /// it is a card. Shown only when there are too few analysed ordinary photos, and never in
    /// the shared atlas image.
    case unknown
    /// A photo too poor to show off (E30-117, Fuchs 22.12.2026: „Komplett verschwommene?“): blurred, nearly black, a snap of
    /// nothing. Vision rates it below `unfitBelow`; never a favourite, the user's choice outweighs Vision's. It is never in a
    /// trip's film and never a cover while there is anything else. It stays in its album, and in a preview it fills only the
    /// tiles left.
    case unfit
    /// It surely came through a messenger (`AssetFacts.isForwarded`): an album may hold it, but shows it as its cover or in its preview only
    /// when it has nothing of the user's own (Fuchs 28.12.2026, E30-187: „Ja, aber nur als Beigabe“). Also as a favourite.
    case forwarded
    /// A screenshot, or a picture the analysis took for a document whose text explains it as a
    /// harmless one (a letter, a ticket, a receipt): shown only when there are too few photos.
    case document
    /// A sensitive document: a bank card or statement, an ID or a medical paper, or a picture
    /// the image analysis took for a document that its text does not explain. Never shown as a
    /// preview, cover or in the sorting show; with too few other photos fewer tiles are shown.
    case sensitive

    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    /// Vision's aesthetics score (−1…1, `AssetFacts.aestheticsScore`) below which a photo is `unfit`. Measured 23.12.2026 on
    /// 3,958 free travel photos of 300 trips: 43 lie below, nearly all of them blurred or black; between −0.5 and −0.3 lie
    /// mostly good photos of the night (fireworks, a city's lights), which one does want to show.
    public static let unfitBelow = -0.5

    /// From what the analysis stored:
    /// - sensitive: document facts that say financial, ID or medical; a stored text with a
    ///   masked card number or IBAN, or with a financial or card word (`AssetFacts.
    ///   textLooksSensitive`: "Visa Debit" on a card whose number is on the back or was not
    ///   read); a picture the image analysis took for a document (no screenshot) without any
    ///   document facts: its text is not read yet, unreadable (glare, an angle), or names no
    ///   document type (an ID or medical paper, whose text is not stored);
    ///   any picture whose read text is empty, unless nothing at all stood on it (`AssetFacts.nothingToRead`, E30-149):
    ///   nothing of it may be stored, so nothing says what else it shows. An ID or medical paper, or a text naming a secret (`TextMinimizer.
    ///   namesSecret`), also with document facts that say an ordinary document: an invoice with
    ///   "Kontonummer" and "BLZ" (owner's decision 9.12.2026, E30-41, finding Z136); and without
    ///   document facts, as an older version stored ID and medical screenshots (third review);
    ///   and a screenshot whose text is not read yet or never (text reading off) and that
    ///   nothing else explains.
    /// - document: screenshots, and documents their text explains, but not a photo with a ticket's words and nobody's name or code
    ///   (`isSignAtTheGate`, E30-177), and every ticket with one (`AssetFacts.isPersonalTicket`); and a recipe screenshot
    ///   (`isRecipeScreenshot`), which "Rezept" made a medical paper without stored text.
    /// - forwarded: no document, and surely from a messenger, whether the image analysis has looked at it or not.
    /// - unknown: not looked at by the image analysis yet.
    /// - unfit: looked at, no document, and rated below `unfitBelow`, unless it is a favourite.
    /// Screen recordings stay hidden (decided, fourth review): videos are never read, so nothing
    /// says what they show.
    /// Cheap: no text is read here, so a whole library is ranked in no noticeable time.
    public init(_ facts: AssetFacts) {
        let explained = facts.document != nil || !facts.textCategories.isEmpty
        if Self.isRecipeScreenshot(facts) {
            self = .document
        } else if (facts.document?.sensitivity ?? .normal) >= .financial || facts.textLooksSensitive {
            self = .sensitive
        } else if facts.recognizedText?.isEmpty == true, !facts.nothingToRead {
            self = .sensitive
        } else if !explained && facts.asset.isScreenshotLike && facts.recognizedText == nil {
            self = .sensitive
        } else if !explained && facts.looksLikeDocument && !facts.asset.isScreenshotLike {
            self = .sensitive
        } else if facts.asset.isScreenshotLike || facts.looksLikeDocument || facts.isPersonalTicket || explained && !Self.isSignAtTheGate(facts) {
            self = .document
        } else if facts.isForwarded {
            self = .forwarded
        } else if !facts.contentKnown {
            self = .unknown
        } else if let score = facts.aestheticsScore, score < Self.unfitBelow, !facts.asset.isFavorite {
            self = .unfit
        } else {
            self = .photo
        }
    }

    /// A picture the image analysis takes for a photo and whose text only has the words of a ticket, with nobody's name and no code: the board at
    /// the gate, the prices at the till (E30-177: „Gate, Uhrzeit, Preis oder ein Kennzeichen allein stören nicht“).
    private static func isSignAtTheGate(_ facts: AssetFacts) -> Bool {
        !facts.isPersonalTicket && facts.document.map { $0.type == .ticket } != false && facts.textCategories.isSubset(of: [ScreenshotCategory.ticket.rawValue])
    }

    /// The ranks a preview takes from, best first: sensitive documents never.
    static let shown: [PreviewRank] = [.photo, .unknown, .unfit, .forwarded, .document]

    /// Where a rank comes among those shown (`shown`), best first; `nil`: never shown.
    public static func shownOrder(_ rank: PreviewRank) -> Int? {
        shown.firstIndex(of: rank)
    }

    /// A screenshot the text step put in "Rezepte" whose only sensitive sign is a medical word
    /// (fourth review: "Rezept" is one, so recipe screenshots were `.other` medical papers with
    /// no stored text, and the "Rezepte" suggestion showed "Vorschau ausgeblendet"). Preview
    /// only: what is stored of the text and its masks does not change. Not for a medical paper
    /// with a document type, an ID, a card or a statement, nor for a text that is stored (its
    /// own words decide), nor for photos.
    static func isRecipeScreenshot(_ facts: AssetFacts) -> Bool {
        guard facts.asset.isScreenshotLike, facts.recognizedText?.isEmpty == true,
              facts.textCategories.contains(ScreenshotCategory.recipe.rawValue) else { return false }
        guard let document = facts.document else { return true }
        return document.type == .other && document.sensitivity == .medical
    }

    /// The rank of every photo of `facts` that is not an ordinary photo. A photo missing from
    /// the result ranks `.photo`, so most analysed libraries keep this small.
    public static func ranks(of facts: some Sequence<AssetFacts>) -> [AssetID: PreviewRank] {
        var ranks: [AssetID: PreviewRank] = [:]
        for f in facts {
            let rank = PreviewRank(f)
            if rank != .photo { ranks[f.id] = rank }
        }
        return ranks
    }
}

/// Picks the photos a suggestion shows as its preview: spread evenly over its time span
/// (a trip shows its first day, its middle and its last evening, not eight photos from one
/// morning), oldest first, and always including the cover photo.
///
/// Every pick takes the photos' `PreviewRank` (empty: all are ordinary photos): ordinary
/// photos first, unfit photos, documents and screenshots only for what is left, sensitive documents
/// never. A suggestion whose other photos are too few shows fewer tiles; its photo count stays.
public enum PreviewPicker {
    /// Photos taken less than this apart are one moment: a burst or a quick series of the same
    /// view fills one tile of the preview, not half of them.
    public static let momentGap: TimeInterval = 60

    /// All members in time order (undated last, ties by id so the order never jumps).
    public static func chronological(_ ids: some Collection<AssetID>, dates: [AssetID: Date]) -> [AssetID] {
        ids.sorted { a, b in
            switch (dates[a], dates[b]) {
            case let (x?, y?): x == y ? a < b : x < y
            case (.some, nil): true
            case (nil, .some): false
            case (nil, nil): a < b
            }
        }
    }

    /// An album's cover photo: its newest photo, as Photos shows albums by default (design
    /// review N4: the smallest id was a random photo). Photos without a date only when none
    /// has one; equal dates fall back to the id, so the cover does not change between runs.
    /// The newest of the best-suited photos (`ranks`): `nil` when every photo is a sensitive
    /// document.
    public static func newest(_ ids: some Collection<AssetID>, dates: [AssetID: Date],
                              ranks: [AssetID: PreviewRank] = [:]) -> AssetID? {
        bestSuited(ids, ranks: ranks).max { a, b in
            switch (dates[a], dates[b]) {
            case let (x?, y?): x == y ? a > b : x < y
            case (nil, .some): true
            case (.some, nil): false
            case (nil, nil): a > b
            }
        }
    }

    /// The cover a suggestion shows (its row in the lists, the glow behind its photos, one of
    /// its preview photos): its own cover (`AlbumProposal.coverAssetID`) when that is one of
    /// its best-suited photos, otherwise its own stable choice among those, so suggestions keep
    /// covers of their own. Never a sensitive document; `nil` when every photo is one.
    public static func cover(_ ids: some Collection<AssetID>, preferred: AssetID?, proposal: AlbumistID,
                             ranks: [AssetID: PreviewRank]) -> AssetID? {
        if let preferred, ids.contains(preferred) {
            switch ranks[preferred] ?? .photo {
            case .photo: return preferred
            // Not analysed yet, and no analysed ordinary photo to prefer (before the image
            // analysis, every photo): its own cover, without going through all of them twice.
            case .unknown where !ids.contains(where: { ranks[$0] == nil }): return preferred
            default: break
            }
        }
        let suited = bestSuited(ids, ranks: ranks)
        if let preferred, suited.contains(preferred) { return preferred }
        return AlbumProposal.cover(for: proposal, from: Set(suited))
    }

    /// The photos a big cover tries, best first (design wave 1: the app's `CoverPhoto` shows the
    /// first one that is sharp on the device and never loads from iCloud):
    /// 1. `cover` (the suggestion's own, `cover(_:preferred:proposal:ranks:)`), when it suits;
    /// 2. the other analysed ordinary photos: the user's `favorites` first, then the newest
    ///    (Photos keeps the newest photos on the device the longest; an album's cover is its
    ///    newest photo, `newest`); those Vision rates poorly (`poorlyRated`: dark, blurred, a
    ///    snap of nothing) only after the others, the suggestion's own cover too, unless the user
    ///    made it a favourite: their choice outweighs Vision's (Fuchs' iPhone 2.12.2026, I-07:
    ///    the search's tile "Himmel" was black);
    /// 3. only after them, photos the image analysis has not looked at yet (before the first
    ///    analysis is through, every photo), again favourites, then the newest;
    /// 4. unfit photos (`PreviewRank.unfit`, E30-117) only when there is nothing else at all, so that nothing is empty:
    ///    next to others they are no candidates, also when none of the others is on the device;
    /// 5. forwarded ones (`PreviewRank.forwarded`, E30-187) the same way, only when all are.
    /// Never a sensitive document, and never a screenshot or another document either: a big
    /// cover is a photo (design rule 9), so a suggestion of only those has no candidates and its
    /// card shows its calm placeholder. At most `count`; stable whatever the order of `ids`
    /// (equal dates fall back to the id, photos without a date come last). Looks at every id
    /// once and keeps only the best `count` of each kind, so a suggestion of thousands of photos
    /// costs no sorting.
    public static func coverCandidates(_ ids: some Collection<AssetID>, cover: AssetID?, dates: [AssetID: Date],
                                       ranks: [AssetID: PreviewRank], favorites: Set<AssetID> = [], count: Int = 4,
                                       poorlyRated: (AssetID) -> Bool = { _ in false }) -> [AssetID] {
        guard count > 0, !ids.isEmpty else { return [] }
        // Favourites first, then newer before older, undated last, ties by the smaller id.
        func precedes(_ a: AssetID, _ b: AssetID) -> Bool {
            let favoriteA = favorites.contains(a), favoriteB = favorites.contains(b)
            if favoriteA != favoriteB { return favoriteA }
            switch (dates[a], dates[b]) {
            case let (x?, y?): return x == y ? a < b : x > y
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): return a < b
            }
        }
        // The best `count` so far, best first.
        func keep(_ id: AssetID, in best: inout [AssetID]) {
            guard !best.contains(id) else { return }
            let index = best.firstIndex { precedes(id, $0) } ?? best.endIndex
            guard index < count else { return }
            best.insert(id, at: index)
            if best.count > count { best.removeLast() }
        }
        // The kind a photo goes with, best first: 0 analysed ordinary photos, 1 those Vision rates
        // poorly (never a favourite: the user's choice outweighs Vision's), 2 photos not analysed
        // yet, 3 unfit ones, 4 forwarded ones; none for a document or a sensitive one.
        func kind(of id: AssetID) -> Int? {
            switch ranks[id] ?? .photo {
            case .photo: favorites.contains(id) || !poorlyRated(id) ? 0 : 1
            case .unknown: 2
            case .unfit: 3
            case .forwarded: 4
            case .document, .sensitive: nil
            }
        }
        var kinds: [[AssetID]] = [[], [], [], [], []]
        for id in ids where id != cover {
            if let k = kind(of: id) { keep(id, in: &kinds[k]) }
        }
        // The suggestion's own cover leads its kind: before every other analysed photo, or, not
        // analysed yet, before the other photos not analysed yet (after the analysed ones, as
        // `cover` itself only takes it when no analysed ordinary photo is there).
        if let cover, ids.contains(cover), let k = kind(of: cover) { kinds[k].insert(cover, at: 0) }
        for some in [Array(kinds[...2].joined()), kinds[3]] where !some.isEmpty { return Array(some.prefix(count)) }
        return Array(kinds[4].prefix(count))
    }

    /// Vision's aesthetics score (−1…1, `AssetFacts.aestheticsScore`) below which an analysed
    /// photo is rated poorly for a cover: below the middle (an unknown score counts as the
    /// middle, as for the map's film, `TripPhotos`).
    public static let poorScore = 0.0

    /// Whether `facts` say Vision rates the photo poorly for a cover (`poorScore`).
    public static func isPoorlyRated(_ facts: AssetFacts?) -> Bool {
        (facts?.aestheticsScore ?? poorScore) < poorScore
    }

    /// The preview of a suggestion: `count` of `ids` spread evenly over their time (one per
    /// moment), oldest first, with `cover` when it may be shown. Ordinary photos fill it first,
    /// documents and screenshots only the tiles that are left, sensitive documents never: with
    /// too few other photos it has fewer than `count` tiles.
    public static func pick(_ ids: some Collection<AssetID>, dates: [AssetID: Date], cover: AssetID?, count: Int,
                            ranks: [AssetID: PreviewRank] = [:]) -> [AssetID] {
        var ordered = chronological(ids, dates: dates)
        if !ranks.isEmpty { ordered.removeAll { ranks[$0] == .sensitive } }
        guard count > 0, ordered.count > count else { return ordered }
        if ranks.isEmpty { return spread(ordered, dates: dates, cover: cover, count: count) }
        // Analysed ordinary photos first; then photos not analysed yet, unfit ones, forwarded ones and documents, each
        // spread over the tiles the better ones left.
        var chosen: [AssetID] = []
        for rank in PreviewRank.shown {
            let members = ordered.filter { ranks[$0] ?? .photo == rank }
            let left = count - chosen.count
            if members.count >= left {
                let spreadOut = spread(members, dates: dates, cover: cover, count: left)
                return chosen.isEmpty ? spreadOut : chronological(chosen + spreadOut, dates: dates)
            }
            chosen += members
        }
        return chronological(chosen, dates: dates)
    }

    /// `count` of `ordered` (oldest first) spread evenly over their time, with `cover` when it
    /// is one of them.
    static func spread(_ ordered: [AssetID], dates: [AssetID: Date], cover: AssetID?, count: Int) -> [AssetID] {
        guard count > 0, ordered.count > count else { return ordered }
        // One candidate per moment (its middle photo) when there are enough moments; otherwise
        // every photo, so a small suggestion still fills its preview.
        var moments: [[Int]] = []
        for index in ordered.indices {
            if let previous = moments.last?.last, let a = dates[ordered[previous]], let b = dates[ordered[index]],
               b.timeIntervalSince(a) < momentGap {
                moments[moments.count - 1].append(index)
            } else {
                moments.append([index])
            }
        }
        let candidates = moments.count >= count ? moments.map { $0[$0.count / 2] } : Array(ordered.indices)
        var indices = count == 1 ? [candidates[0]] : (0..<count).map { candidates[$0 * (candidates.count - 1) / (count - 1)] }
        if let cover, let coverIndex = ordered.firstIndex(of: cover), !indices.contains(coverIndex) {
            // The closest pick makes room for the cover; first and last stay when possible.
            let replace = indices.indices.min { abs(indices[$0] - coverIndex) < abs(indices[$1] - coverIndex) } ?? 0
            indices[replace] = coverIndex
            indices.sort()
        }
        return indices.map { ordered[$0] }
    }

    /// The first `count` of `ids`, in their order, that suit a showcase best: analysed ordinary
    /// photos, then photos not analysed yet, unfit ones, forwarded ones, documents and screenshots when there are too
    /// few; never sensitive documents. For a cover taken from a list (a planned album, a day of
    /// a trip) and the sorting show.
    public static func firstSuited(_ ids: some Sequence<AssetID>, count: Int, ranks: [AssetID: PreviewRank]) -> [AssetID] {
        guard count > 0 else { return [] }
        // Per rank of `PreviewRank.shown`.
        var found: [[AssetID]] = Array(repeating: [], count: PreviewRank.shown.count)
        for id in ids {
            let rank = ranks[id] ?? .photo
            guard let tier = PreviewRank.shown.firstIndex(of: rank) else { continue }
            if found[tier].count < count { found[tier].append(id) }
            if tier == 0 && found[0].count == count { return found[0] }
        }
        return Array(found.joined().prefix(count))
    }

    /// `count` photos spread evenly over `items` in their order (the scan show's mosaic over the
    /// whole library): from each of `count` stretches its first ordinary photo (the last one
    /// from the last stretch), or else its first photo not analysed yet, then document or
    /// screenshot; a stretch of only sensitive documents is left out. Looks at no more than
    /// `stretchLimit` items of a stretch, not at the whole library. Without ranks exactly as
    /// before: every `count`-th item, first and last included.
    public static func evenly<C: RandomAccessCollection>(_ items: C, count: Int, ranks: [AssetID: PreviewRank],
                                                          id: (C.Element) -> AssetID) -> [AssetID] where C.Index == Int {
        guard count > 0, !items.isEmpty else { return [] }
        let n = items.count
        guard n > count else { return items.map(id).filter { ranks[$0] != .sensitive } }
        let starts = count == 1 ? [items.startIndex]
            : (0..<count).map { items.startIndex + $0 * (n - 1) / (count - 1) }
        // The first ordinary photo among `candidates`, else the first of the best rank there
        // (not analysed yet, unfit, forwarded, then documents); never sensitive. At most `stretchLimit` items of
        // a stretch are looked at: before the image analysis no photo is known, and the mosaic
        // must not go through the whole library on every look.
        func choose(_ candidates: some Sequence<Int>) -> Int? {
            var best: (index: Int, rank: PreviewRank)?
            for index in candidates.prefix(stretchLimit) {
                let rank = ranks[id(items[index])] ?? .photo
                if rank == .photo { return index }
                if rank != .sensitive, best.map({ rank < $0.rank }) ?? true { best = (index, rank) }
            }
            return best?.index
        }
        var picked: [AssetID] = []
        // Nothing before this index may be picked again.
        var floor = items.startIndex
        for k in starts.indices {
            // The last stretch is looked at from the end back, so it still offers a photo when
            // the newest item is a document.
            let chosen = k == starts.count - 1 && count > 1
                ? choose((floor..<items.endIndex).reversed())
                : choose(max(starts[k], floor)..<(k + 1 < starts.count ? starts[k + 1] : items.endIndex))
            if let chosen {
                picked.append(id(items[chosen]))
                floor = chosen + 1
            }
        }
        return picked
    }

    /// How many items of one stretch `evenly` looks at, at most.
    static let stretchLimit = 256

    /// The photos of the best rank among `ids`: analysed ordinary photos when there are any,
    /// otherwise photos not analysed yet, then unfit ones, forwarded ones, documents and screenshots; never sensitive ones.
    static func bestSuited(_ ids: some Collection<AssetID>, ranks: [AssetID: PreviewRank]) -> [AssetID] {
        guard !ranks.isEmpty else { return Array(ids) }
        var best = PreviewRank.sensitive
        var suited: [AssetID] = []
        for id in ids {
            let rank = ranks[id] ?? .photo
            guard rank < .sensitive, rank <= best else { continue }
            if rank < best {
                best = rank
                suited.removeAll()
            }
            suited.append(id)
        }
        return suited
    }
}
