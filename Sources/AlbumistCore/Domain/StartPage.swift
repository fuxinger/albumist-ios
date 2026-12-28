import Foundation

/// What the start page "Reisen" shows under what needs the user first (Entwurf A „Plakat“, Fuchs 21.12.2026, E30-100: „Es
/// wird Entwurf A“, tidied up with points 1 and 2 of the whole-app review A159; before it draft 1 of A95 with the film
/// offer A92). Decided here and tested on Linux; the app only draws it. The screen itself (introduction, "Kein Zugriff",
/// the main tabs) is `StartScreen`.
///
/// - The photo mosaic of the first analysis (`ScanShowRule` in the engine).
/// - After the first analysis the big trip (`TravelHero`: the film offer, then the trip of this day, then the newest trip): the page's one main card
///   with its one action.
/// - The shelf "Deine Reisen": every other trip that is open or has its album, newest first, so no trip stands twice under
///   each other; while the first analysis runs "Schon gefunden", the trips found so far (decision 9A).
/// - "Deine Welt" (the tile of the map) under the trips (E30-71).
/// - "Alben in Fotos": "Deine ersten Alben" (with at least three albums; never beside an interrupted plan, whose "Rest
///   anlegen" is the page's filled button then), then one line "Weitere Alben" that leads to everything else, the only
///   number of suggestions on the page: what is open besides the trips above. Before, five ways led to albums and four
///   numbers counted overlapping things (A159, points 1 and 2).
/// - Nothing open after the first analysis: one calm card that says why ("Alles erledigt", "Wird neu berechnet", "Noch
///   keine Vorschläge").
///
/// Open on this page is what `isOpen` says: also a suggestion chosen and waiting (a preview's pick, "Anpassen"), so a
/// card never leaves its place because a preview or "Anlegen" picked it. Nothing moves under the user's finger
/// (`StartVisit`): the shelf keeps its order, a trip whose album is made here its place, the big trip stays while it
/// exists, and "Deine ersten Alben" stay for the visit they were shown in, with what is left of them.
public struct StartPage: Equatable, Sendable {
    public enum Section: Hashable, Sendable, Identifiable {
        /// The photo mosaic of the first analysis.
        case mosaic
        /// "Deine Welt": the tile of the map (the travel atlas with "Orte online genauer bestimmen" off, A43).
        case world
        /// The big trip: the film offer or the newest trip.
        case hero(TravelHero)
        /// "Deine Reisen" without the big trip, or "Schon gefunden" while the first analysis runs.
        case shelf(Shelf)
        /// The title "Alben in Fotos".
        case suggestions
        /// "Deine ersten Alben", with the suggestions they hold now.
        case starterSet([AlbumistID])
        /// "Weitere Alben": the one line that leads to every other suggestion.
        case moreAlbums(MoreAlbums)
        /// Every suggestion is decided: "Alles erledigt" instead of empty rows.
        case caughtUp
        /// Nothing open while the suggestions are made anew (a recount, "Analyse neu aufbauen",
        /// a change in "Dein Zuhause"): "Wird neu berechnet", never "Alles erledigt".
        case rebuilding
        /// No suggestion at all: "Noch keine Vorschläge". `analysing`: a run goes on that may
        /// still find some.
        case noSuggestionsYet(analysing: Bool)

        public var id: String {
            switch self {
            case .mosaic: "mosaic"
            case .world: "world"
            case .hero: "hero"
            case .shelf: "shelf"
            case .suggestions: "suggestions"
            case .starterSet: "starterSet"
            case .moreAlbums: "moreAlbums"
            case .caughtUp: "caughtUp"
            case .rebuilding: "rebuilding"
            case .noSuggestionsYet: "noSuggestionsYet"
            }
        }
    }

    /// "Weitere Alben": the one line to every suggestion the page does not show itself (A159, point 2: „Alle anderen Wege in
    /// eine Zeile“). The trips are above it and behind "Deine Reisen · Alle anzeigen"; behind this line are all the others,
    /// also those decided or set aside with "Nicht jetzt".
    public struct MoreAlbums: Hashable, Sendable {
        /// The open suggestions that are no trips, in the areas that are on: the one number of suggestions on the page
        /// („darunter nur, was wirklich „anderes“ ist“, point 1; rule P1-R2 of E30-92). 0: no number, only the way to what is
        /// decided.
        public var openCount: Int
        /// The list behind the line has the trips too: only while one of them has no other way from the page (set aside
        /// beside a single trip, past the shelf's ten while the first analysis runs).
        public var withTrips: Bool
        /// The suggestions are being made anew: "Wird neu berechnet".
        public var rebuilding: Bool

        public init(openCount: Int, withTrips: Bool = false, rebuilding: Bool = false) {
            self.openCount = openCount
            self.withTrips = withTrips
            self.rebuilding = rebuilding
        }
    }

    /// The shelf of trips.
    public struct Shelf: Hashable, Sendable {
        /// The trips in the shelf's order, at most `StartPage.shelfLimit`.
        public var trips: [AlbumistID]
        /// Of them, those whose album is complete in Photos (made before this visit).
        public var done: Set<AlbumistID>
        /// While the first analysis runs: "Schon gefunden", the trips found so far without buttons and without "Alle
        /// anzeigen".
        public var finding: Bool
        /// "Alle anzeigen" leads to every trip.
        public var showsAll: Bool

        public init(trips: [AlbumistID], done: Set<AlbumistID> = [], finding: Bool = false, showsAll: Bool = false) {
            self.trips = trips
            self.done = done
            self.finding = finding
            self.showsAll = showsAll
        }
    }

    /// What the big trip needs to know of a trip besides its suggestion.
    public struct TripFacts: Hashable, Sendable {
        public var favorites: Int
        /// The trip plays as a film (`TripFilm.kind`, with "Orte online genauer bestimmen" on).
        public var playsAsFilm: Bool

        public init(favorites: Int, playsAsFilm: Bool) {
            self.favorites = favorites
            self.playsAsFilm = playsAsFilm
        }
    }

    public struct Input: Sendable {
        /// Every suggestion the model holds.
        public var proposals: [AlbumProposal]
        /// The ones open on this page (`StartPage.isOpen`).
        public var open: Set<AlbumistID>
        /// The ones whose album is complete in Photos: their trips stay on the page.
        public var complete: Set<AlbumistID>
        /// The areas the app offers and the user turned on, in the app's order.
        public var areas: [OrganizationArea]
        /// The first analysis went through once.
        public var analysedOnce: Bool
        /// The photo mosaic of the first analysis is shown (`ScanShowRule`).
        public var showsMosaic: Bool
        /// The albums "Deine ersten Alben" would hold now, best first (`AppModel.starterSet(limit:)`,
        /// with `StartPage.starterSetLimit`).
        public var starterSet: [AlbumistID]
        /// How many albums "Deine ersten Alben" may hold now (`StartPage.starterSetLimit`): the free
        /// albums left, so the set kept for the visit never offers more than are free.
        public var starterSetLimit: Int
        /// No album made and none chosen yet.
        public var nothingMadeYet: Bool
        /// The card for an empty library is shown: it explains the empty page itself.
        public var libraryHint: Bool
        /// The suggestions are being made anew: a recount, "Analyse neu aufbauen", a change in
        /// "Dein Zuhause".
        public var rebuilding: Bool
        /// An analysis runs that may bring suggestions (not a quick check for new photos, not
        /// the overnight refinement).
        public var analysing: Bool
        /// A plan was interrupted and its card offers "Rest anlegen".
        public var interruptedPlan: Bool
        /// What the big trip needs to know of the trips, by trip; nil while the app has not worked it out yet: no big
        /// trip until then, so it never changes from the newest trip to the offer in front of the user.
        public var tripFacts: [AlbumistID: TripFacts]?
        /// The film offer may show: it is not over (`FilmOffer.mayShow`) and allowed on this iPhone (`FilmGate.mayOffer`).
        /// It begins the first time the user sees the page show it (`FilmOffer.saw`).
        public var offering: Bool
        /// The trips that began on this day, with the full years since (`TripAnniversary`): known before the trips' facts are, from
        /// the days of their photos, so the big trip does not change once those are worked out.
        public var anniversaries: [AlbumistID: Int]
        public var visit: StartVisit

        public init(proposals: [AlbumProposal], open: Set<AlbumistID>, complete: Set<AlbumistID> = [], areas: [OrganizationArea],
                    analysedOnce: Bool, showsMosaic: Bool = false, starterSet: [AlbumistID] = [],
                    starterSetLimit: Int = StartPage.starterSetMaximum, nothingMadeYet: Bool = true,
                    libraryHint: Bool = false, rebuilding: Bool = false, analysing: Bool = false,
                    interruptedPlan: Bool = false, tripFacts: [AlbumistID: TripFacts]? = nil,
                    offering: Bool = false, anniversaries: [AlbumistID: Int] = [:], visit: StartVisit = StartVisit()) {
            self.proposals = proposals
            self.open = open
            self.complete = complete
            self.areas = areas
            self.analysedOnce = analysedOnce
            self.showsMosaic = showsMosaic
            self.starterSet = starterSet
            self.starterSetLimit = starterSetLimit
            self.nothingMadeYet = nothingMadeYet
            self.libraryHint = libraryHint
            self.rebuilding = rebuilding
            self.analysing = analysing
            self.interruptedPlan = interruptedPlan
            self.tripFacts = tripFacts
            self.offering = offering
            self.anniversaries = anniversaries
            self.visit = visit
        }
    }

    public var sections: [Section]
    /// Trips on the page whose album was made from it in this visit.
    public var made: Set<AlbumistID>
    /// Cards made in this visit that the page now sees done (no longer open): `StartVisit.saw`
    /// lets go of them, so "Widerrufen" brings "Anlegen" back.
    public var seenDone: Set<AlbumistID>

    public init(sections: [Section], made: Set<AlbumistID> = [], seenDone: Set<AlbumistID> = []) {
        self.sections = sections
        self.made = made
        self.seenDone = seenDone
    }

    /// Whether a suggestion is open on the start page: it has no decision, or one the user or a
    /// preview accepted that still changes something in Photos (a pick for a preview or for
    /// "Anlegen", a choice under "Anpassen", a pick in the old basket of Build 40), and its
    /// album is not complete in Photos already. Set aside with "Nicht jetzt" or kept as it is,
    /// it is not. (`AppModel.openProposals`, without the accepted ones, is the analysis' list.)
    public static func isOpen(decision: ProposalDecision?, complete: Bool) -> Bool {
        if complete { return false }
        switch decision {
        case nil, .undecided?: return true
        case .reject?: return false
        case let chosen?: return !chosen.isKeepExisting
        }
    }

    /// At most this many trips in the shelf; "Alle anzeigen" shows the rest.
    public static let shelfLimit = 10
    /// "Deine ersten Alben" need at least this many albums.
    public static let starterSetMinimum = 3
    /// "Deine ersten Alben" hold up to this many albums.
    public static let starterSetMaximum = 10

    /// How many albums "Deine ersten Alben" may hold: ten, or the free albums left before the
    /// purchase (none left: no starter set, "Anlegen" on a card opens the purchase sheet).
    public static func starterSetLimit(unlocked: Bool, freeAlbumsLeft: Int) -> Int {
        unlocked ? starterSetMaximum : max(0, min(starterSetMaximum, freeAlbumsLeft))
    }

    /// The shelf, if the page shows it.
    public var shelf: Shelf? {
        for case .shelf(let shelf) in sections { return shelf }
        return nil
    }

    /// The big trip, if the page shows it.
    public var hero: TravelHero? {
        for case .hero(let hero) in sections { return hero }
        return nil
    }

    /// The suggestions of "Deine ersten Alben", if the page shows them.
    public var starterSet: [AlbumistID]? {
        for case .starterSet(let ids) in sections { return ids }
        return nil
    }

    public var showsStarterSet: Bool { starterSet != nil }

    /// "Weitere Alben", if the page shows the line.
    public var moreAlbums: MoreAlbums? {
        for case .moreAlbums(let more) in sections { return more }
        return nil
    }

    /// How many suggestions are open (`isOpen`) in an area the user turned on, trips included, a pick for a preview or for
    /// "Anlegen" too. While nothing is sorted yet and some are open, the page shows no ring at "0 %" (U-01); the number
    /// itself is not on the page (A159, point 1).
    public static func openCount(proposals: [AlbumProposal], open: Set<AlbumistID>, areas: [OrganizationArea]) -> Int {
        let areas = Set(areas)
        return proposals.reduce(0) { open.contains($1.id) && areas.contains($1.kind.area) ? $0 + 1 : $0 }
    }

    public static func make(_ input: Input) -> StartPage {
        let visit = input.visit
        let areas = Set(input.areas)
        // Made from a card here: once no longer open, or right away when its run said so (the
        // pick is cleared before the suggestions are matched again).
        let made = Set(visit.created.filter { !input.open.contains($0) || visit.awaitingDone.contains($0) })
        var sections: [Section] = []
        if input.showsMosaic { sections.append(.mosaic) }

        // The trips: the big one, the shelf with the others, "Deine Welt". Without a trip "Deine Welt" comes last: the page
        // starts with the albums, the only thing to do there is (A159, point 2: one main card on top in every state).
        let trips = areas.contains(.trips) ? self.trips(input, made: made) : []
        let parts = tripSections(input, trips: trips, made: made)
        let worldLast = trips.isEmpty
        sections += parts.sections.filter { !worldLast || $0 != .world }
        let tripsShown = Set((parts.shelf?.trips ?? []) + (parts.hero.map { [$0.trip] } ?? []))

        // "Alben in Fotos": the first albums, then the one line to everything else.
        if !input.libraryHint { sections.append(.suggestions) }
        let starter = starterSet(input, made: made)
        if !starter.isEmpty { sections.append(.starterSet(starter)) }
        let more = moreAlbums(input, tripsShown: tripsShown, showsAllTrips: parts.shelf?.showsAll == true)
        // Nothing open: why, in one calm card above the line. Every trip counts, not only those shown: with the newest
        // eleven made and older ones open the page said "Alles erledigt" (second check 22.12.2026, M4).
        let nothingOpen = !trips.contains { input.open.contains($0.id) } && starter.isEmpty && (more?.openCount ?? 0) == 0
        if nothingOpen, let why = nothingOpenCard(input) { sections.append(why) }
        if let more { sections.append(.moreAlbums(more)) }
        if worldLast, parts.sections.contains(.world) { sections.append(.world) }
        return StartPage(sections: sections, made: made.intersection(tripsShown),
                         seenDone: visit.awaitingDone.subtracting(input.open))
    }
}
