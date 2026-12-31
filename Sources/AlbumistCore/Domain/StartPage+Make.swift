import Foundation

/// The parts `StartPage.make` puts together: the trips, the big trip and the shelf, "Weitere Alben", why nothing is open,
/// and "Deine ersten Alben".
extension StartPage {
    /// The trips of the shelf, newest first: while the first analysis runs those found so far (open), afterwards every
    /// trip that is open, made in this visit or has its album in Photos. Set aside with "Nicht jetzt" or kept as the
    /// user's own album, a trip is not one of them (it stays on the map and at the end of its list).
    static func trips(_ input: Input, made: Set<AlbumistID>) -> [AlbumProposal] {
        input.proposals.filter { proposal in
            guard proposal.kind.area == .trips else { return false }
            if input.open.contains(proposal.id) || made.contains(proposal.id) { return true }
            return input.analysedOnce && input.complete.contains(proposal.id)
        }
        .inDisplayOrder()
    }

    /// The trips of the page, as `tripSections` decides them.
    struct TripSections {
        var sections: [Section]
        var hero: TravelHero?
        var shelf: Shelf?
    }

    /// The big trip, the shelf without it, so the same trip never stands twice under each other (M2), and "Deine Welt" under
    /// them (E30-71). "Alle anzeigen" still counts every trip. The card for an empty library says it all: no big trip and no
    /// "Deine Welt" beside it.
    static func tripSections(_ input: Input, trips: [AlbumProposal], made: Set<AlbumistID>) -> TripSections {
        var sections: [Section] = []
        let showsWorld = input.analysedOnce && !input.libraryHint
        let hero = showsWorld ? self.hero(input, trips: trips) : nil
        if let hero { sections.append(.hero(hero)) }
        // While the first analysis runs the found trips themselves open nothing: "Alle anzeigen" is their way, also for
        // one alone, so an album can be made from them before the analysis ends (second check 22.12.2026, M2).
        let shelf = self.shelf(input, trips: trips.filter { $0.id != hero?.trip }, made: made,
                               showsAll: !input.analysedOnce || trips.count > 1)
        if let shelf { sections.append(.shelf(shelf)) }
        if showsWorld { sections.append(.world) }
        return TripSections(sections: sections, hero: hero, shelf: shelf)
    }

    /// The shelf: its trips in the order shown before in this visit (nothing moves under the finger, a trip found
    /// meanwhile comes at the end), then the newest others, up to `shelfLimit`. The trip that was the big one until now, as the newest is
    /// until the film offer takes its place, comes first: it was no part of the shelf, and at the end the newest of many trips was gone (Z775).
    static func shelf(_ input: Input, trips: [AlbumProposal], made: Set<AlbumistID>, showsAll: Bool) -> Shelf? {
        guard !trips.isEmpty else { return nil }
        let shown = input.visit.shelf, before = input.visit.hero.map { [$0.trip] } ?? []
        let ids = pick(trips.map(\.id), keeping: before.filter { !shown.contains($0) } + shown, limit: shelfLimit)
        let done = Set(ids.filter { input.complete.contains($0) && !input.open.contains($0) && !made.contains($0) })
        return Shelf(trips: ids, done: done, finding: !input.analysedOnce, showsAll: showsAll)
    }

    /// The big trip, after the first analysis, once the app knows which trips play as a film: chosen among all trips of the
    /// page (`TravelHero`).
    static func hero(_ input: Input, trips: [AlbumProposal]) -> TravelHero? {
        // Before the trips' facts are worked out (after each launch) the newest trip holds the place, without a film:
        // the big trip never pushes the shelf down after the page showed (second check 4.12.2026, M2).
        guard !trips.isEmpty else { return nil }
        let candidates = trips.map { trip in
            let known = input.tripFacts?[trip.id]
            return TravelHero.Candidate(id: trip.id, start: trip.dateRange?.start ?? .distantPast, photos: trip.assetIDs.count,
                                        favorites: known?.favorites ?? 0, playsAsFilm: known?.playsAsFilm ?? false,
                                        anniversary: input.anniversaries[trip.id])
        }
        return TravelHero.choose(candidates, offering: input.offering, keeping: input.visit.hero)
    }

    /// "Weitere Alben": the way to every suggestion that is no trip, with the number of the open ones in the areas that are
    /// on (rule P1-R2 of E30-92: „Reisen zählen nie mit“). A trip the page neither shows (`tripsShown`) nor leads to ("Alle
    /// anzeigen", `showsAllTrips`) is in its list too, uncounted, so every suggestion is reached from the page. None at all:
    /// no line.
    static func moreAlbums(_ input: Input, tripsShown: Set<AlbumistID>, showsAllTrips: Bool) -> MoreAlbums? {
        let areas = Set(input.areas)
        let others = input.proposals.filter { $0.kind.area != .trips }
        let unreached = showsAllTrips ? [] : input.proposals.filter { $0.kind.area == .trips && !tripsShown.contains($0.id) }
        guard !others.isEmpty || !unreached.isEmpty else { return nil }
        let open = others.filter { input.open.contains($0.id) && areas.contains($0.kind.area) }
        return MoreAlbums(openCount: open.count, withTrips: !unreached.isEmpty, rebuilding: input.rebuilding)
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

    /// "Deine ersten Alben": once shown in this visit, the same with what of them is still open
    /// (an album of them made from a trip leaves them; nothing joins); otherwise, after the first
    /// analysis and before anything was made or chosen, the model's with at least
    /// `starterSetMinimum` albums. Never more than are free now (`Input.starterSetLimit`, best
    /// first: an album made elsewhere uses one, review A of design wave 1), and never beside
    /// an interrupted plan: its "Rest anlegen" is the page's one filled button then.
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
