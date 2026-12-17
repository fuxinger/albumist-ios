import Foundation

/// The parts `StartPage.make` puts together: the trips, the big trip and the shelf, the places' row, the other areas'
/// lines, why nothing is open, and "Dein Startpaket".
extension StartPage {
    /// The trips of the shelf, newest first: while the first analysis runs those found so far (open), afterwards every
    /// trip that is open, made in this visit or has its album in Photos. Set aside with "Nicht jetzt" or kept as the
    /// user's own album, a trip is not one of them (it stays on the map and under "Alle Vorschläge").
    static func trips(_ input: Input, made: Set<AlbumistID>) -> [AlbumProposal] {
        input.proposals.filter { proposal in
            guard proposal.kind.area == .trips else { return false }
            if input.open.contains(proposal.id) || made.contains(proposal.id) { return true }
            return input.analysedOnce && input.complete.contains(proposal.id)
        }
        .inDisplayOrder()
    }

    /// "Deine Welt", the big trip and the shelf in the order of the design (`DesignDraft`): today "Deine Welt" first; in
    /// both drafts under the trips (E30-71), and in draft A the shelf without the big trip, so the same trip never stands
    /// twice under each other (M2), while its "Alle anzeigen" still counts every trip. The card for an empty library says
    /// it all: no "Deine Welt" beside it.
    static func tripSections(_ input: Input, trips: [AlbumProposal], made: Set<AlbumistID>) -> (sections: [Section], shelf: Shelf?) {
        var sections: [Section] = []
        let showsWorld = input.analysedOnce && !input.libraryHint
        let hero = showsWorld ? self.hero(input, trips: trips) : nil
        if showsWorld && !input.draft.worldBelowTrips { sections.append(.world) }
        if let hero { sections.append(.hero(hero)) }
        let shelfTrips = input.draft == .a ? trips.filter { $0.id != hero?.trip } : trips
        var shelf = self.shelf(input, trips: shelfTrips, made: made)
        if input.draft == .a { shelf?.showsAll = input.analysedOnce && trips.count > 1 }
        if let shelf { sections.append(.shelf(shelf)) }
        if showsWorld && input.draft.worldBelowTrips { sections.append(.world) }
        return (sections, shelf)
    }

    /// Draft B (`DesignDraft.keepsEveryTrip`): every trip of the page for the book's chapters, after the first analysis.
    static func everyTrip(_ input: Input, trips: [AlbumProposal]) -> [AlbumistID] {
        input.draft.keepsEveryTrip && input.analysedOnce ? trips.map(\.id) : []
    }

    /// The shelf: its trips in the order shown before in this visit (nothing moves under the finger, a trip found
    /// meanwhile comes at the end), then the newest others, up to `rowLimit`.
    static func shelf(_ input: Input, trips: [AlbumProposal], made: Set<AlbumistID>) -> Shelf? {
        guard !trips.isEmpty else { return nil }
        let ids = pick(trips.map(\.id), keeping: input.visit.shelf, limit: rowLimit)
        let done = Set(ids.filter { input.complete.contains($0) && !input.open.contains($0) && !made.contains($0) })
        return Shelf(trips: ids, done: done, finding: !input.analysedOnce, showsAll: input.analysedOnce && trips.count > 1)
    }

    /// The big trip, after the first analysis, once the app knows which trips play as a film: chosen among all trips
    /// of the shelf (`TravelHero`).
    static func hero(_ input: Input, trips: [AlbumProposal]) -> TravelHero? {
        // Before the trips' facts are worked out (after each launch) the newest trip holds the place, without a film:
        // the big trip never pushes the shelf down after the page showed (second check 4.12.2026, M2).
        guard !trips.isEmpty else { return nil }
        let candidates = trips.map { trip in
            let known = input.tripFacts?[trip.id]
            return TravelHero.Candidate(id: trip.id, start: trip.dateRange?.start ?? .distantPast, photos: trip.assetIDs.count,
                                        favorites: known?.favorites ?? 0, playsAsFilm: known?.playsAsFilm ?? false)
        }
        return TravelHero.choose(candidates, offering: input.offering, keeping: input.visit.hero)
    }

    /// "Länder und Orte": up to `rowLimit` cards and the count of the area's open suggestions.
    static func placesRow(_ input: Input, shown: [AlbumProposal], made: Set<AlbumistID>) -> Row? {
        let cards = shown.filter { $0.kind.area == .places }.prefix(rowLimit).map(\.id)
        guard !cards.isEmpty else { return nil }
        let open = input.proposals.filter { $0.kind.area == .places && input.open.contains($0.id) && !made.contains($0.id) }
        return Row(area: .places, cards: Array(cards), openCount: open.count)
    }

    /// Every other area the user turned on with an open suggestion, in the app's order, as one line with its number.
    static func areaLines(_ input: Input, made: Set<AlbumistID>) -> [AreaLine] {
        var openCounts: [OrganizationArea: Int] = [:]
        for proposal in input.proposals where input.open.contains(proposal.id) && !made.contains(proposal.id) {
            openCounts[proposal.kind.area, default: 0] += 1
        }
        return input.areas.filter { $0 != .trips && $0 != .places }.compactMap { area in
            guard let count = openCounts[area], count > 0 else { return nil }
            return AreaLine(area: area, openCount: count)
        }
    }

    /// Why nothing is open, in one calm card, after the first analysis and without the
    /// library's hint. "Alles erledigt" only when every suggestion is decided and none can come
    /// meanwhile.
    static func nothingOpenCard(_ input: Input) -> Section? {
        guard input.analysedOnce, !input.libraryHint else { return nil }
        if input.rebuilding { return .rebuilding }
        if input.proposals.isEmpty { return .noSuggestionsYet(analysing: input.analysing) }
        return input.analysing ? nil : .caughtUp
    }

    /// "Dein Startpaket": once shown in this visit, the same with what of it is still open
    /// (an album of it made from its card leaves it; nothing joins); otherwise, after the first
    /// analysis and before anything was made or chosen, the model's with at least
    /// `starterSetMinimum` albums. Never more than are free now (`Input.starterSetLimit`, best
    /// first: an album made from another card uses one, review A of design wave 1), and never
    /// beside an interrupted plan: its "Rest anlegen" is the page's one filled button then.
    static func starterSet(_ input: Input, made: Set<AlbumistID>) -> [AlbumistID] {
        guard input.analysedOnce, !input.interruptedPlan else { return [] }
        let limit = max(0, input.starterSetLimit)
        if let shown = input.visit.shownStarterSet {
            return Array(shown.filter { input.open.contains($0) && !made.contains($0) }.prefix(limit))
        }
        let offered = Array(input.starterSet.prefix(limit))
        guard input.nothingMadeYet, offered.count >= starterSetMinimum else { return [] }
        return offered
    }

    /// Those shown before first (in their order, while they are still candidates), then the others in their order,
    /// up to `limit`.
    static func pick(_ candidates: [AlbumistID], keeping kept: [AlbumistID], limit: Int) -> [AlbumistID] {
        let available = Set(candidates)
        var picked = Array(kept.filter { available.contains($0) }.prefix(limit))
        var taken = Set(picked)
        for id in candidates where picked.count < limit && !taken.contains(id) {
            picked.append(id)
            taken.insert(id)
        }
        return picked
    }
}

extension StartPage.Section {
    /// The big trip's id, in the section of the big trip.
    var heroTrip: AlbumistID? {
        guard case .hero(let hero) = self else { return nil }
        return hero.trip
    }
}
