import Foundation

/// What the start page "Reisen" shows under what needs the user first (draft 1 of A95 with the film offer A92,
/// approved by Fuchs on 4.12.2026: "erstmal so auf Main", without the passport and the new film). Decided here and
/// tested on Linux; the app only draws it. The screen itself (introduction, "Kein Zugriff", the main tabs) is
/// `StartScreen`.
///
/// - The photo mosaic of the first analysis (`ScanShowRule` in the engine).
/// - After the first analysis "Deine Welt" (the tile of the map) and the big trip (`TravelHero`: the film offer, then
///   the newest trip), once the app knows which trips play as a film.
/// - The shelf of trips: "Deine Reisen", every trip that is open or has its album, newest first, the big one too; while
///   the first analysis runs "Schon gefunden", the trips found so far, without buttons (decision 9A, draft 1).
/// - "Vorschläge", albums for everything else: the ring card, "Dein Startpaket" (with at least three albums; never
///   beside an interrupted plan, whose "Rest anlegen" is the page's filled button then), "Länder und Orte" as cards, and
///   every other area as one line with its number, so the part stays as high whatever the number of trips.
/// - Nothing open after the first analysis: one calm card that says why ("Alles erledigt", "Wird neu berechnet", "Noch
///   keine Vorschläge").
/// - Last, whenever there are suggestions: "Alle Vorschläge", the way to every one of them.
///
/// Open on this page is what `isOpen` says: also a suggestion chosen and waiting (a preview's pick, "Anpassen"), so a
/// card never leaves its place because a preview or "Anlegen" picked it. Nothing moves under the user's finger
/// (`StartVisit`): a card made here keeps its place and says "Angelegt" once its album is in Photos, the shelf keeps
/// its order and the big trip stays while they exist, and "Dein Startpaket" stays for the visit it was shown in, with
/// what is left of it.
public struct StartPage: Equatable, Sendable {
    public enum Section: Hashable, Sendable, Identifiable {
        /// The photo mosaic of the first analysis.
        case mosaic
        /// "Deine Welt": the tile of the map (the travel atlas with "Orte online genauer bestimmen" off, A43).
        case world
        /// The big trip: the film offer or the newest trip.
        case hero(TravelHero)
        /// "Deine Reisen", or "Schon gefunden" while the first analysis runs.
        case shelf(Shelf)
        /// "Vorschläge, Alben für alles andere": the part's title and the ring card.
        case suggestions
        /// "Dein Startpaket", with the suggestions it holds now (its button: "3 Alben anlegen").
        case starterSet([AlbumistID])
        /// "Länder und Orte" as cards.
        case row(Row)
        /// Every other area with an open suggestion as one line with its number ("Jahre und Monate 24 ›").
        case areaLines([AreaLine])
        /// Every suggestion is decided: "Alles erledigt" instead of empty rows.
        case caughtUp
        /// Nothing open while the suggestions are made anew (a recount, "Analyse neu aufbauen",
        /// a change in "Dein Zuhause"): "Wird neu berechnet", never "Alles erledigt".
        case rebuilding
        /// No suggestion at all: "Noch keine Vorschläge". `analysing`: a run goes on that may
        /// still find some.
        case noSuggestionsYet(analysing: Bool)
        /// The page's last row, whenever there are suggestions: "Alle Vorschläge".
        case allSuggestions(AllSuggestions)

        public var id: String {
            switch self {
            case .mosaic: "mosaic"
            case .world: "world"
            case .hero: "hero"
            case .shelf: "shelf"
            case .suggestions: "suggestions"
            case .starterSet: "starterSet"
            case .row(let row): "row." + row.area.rawValue
            case .areaLines: "areaLines"
            case .caughtUp: "caughtUp"
            case .rebuilding: "rebuilding"
            case .noSuggestionsYet: "noSuggestionsYet"
            case .allSuggestions: "allSuggestions"
            }
        }
    }

    /// "Alle Vorschläge" at the end of the page, with what the area list said before design
    /// wave 1: how many there are, how many of them are in the user's albums already, and that
    /// they are being made anew.
    public struct AllSuggestions: Hashable, Sendable {
        /// Every suggestion, also those decided, complete or set aside with "Nicht jetzt" (the
        /// list shows them all).
        public var total: Int
        /// Suggestions whose album is one of the user's already ("12 davon in deinen Alben").
        public var inYourAlbums: Int
        /// The suggestions are being made anew: "Wird neu berechnet".
        public var rebuilding: Bool

        public init(total: Int, inYourAlbums: Int, rebuilding: Bool) {
            self.total = total
            self.inYourAlbums = inYourAlbums
            self.rebuilding = rebuilding
        }
    }

    /// The shelf of trips.
    public struct Shelf: Hashable, Sendable {
        /// The trips in the shelf's order, at most `StartPage.rowLimit`.
        public var trips: [AlbumistID]
        /// Of them, those whose album is complete in Photos (made before this visit): they say "Angelegt".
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

    /// One area's row of cards ("Länder und Orte").
    public struct Row: Hashable, Sendable {
        public var area: OrganizationArea
        /// The cards in the app's order (`inDisplayOrder`), at most `StartPage.rowLimit`.
        public var cards: [AlbumistID]
        /// The open suggestions of the area; the cards made in this visit do not count. The page
        /// shows no number for it (Fuchs' iPhone finding I-15): "Reisen · Alle N" read as all
        /// trips, beside the map's count of every trip found, made or set aside ones too.
        public var openCount: Int

        public init(area: OrganizationArea, cards: [AlbumistID], openCount: Int) {
            self.area = area
            self.cards = cards
            self.openCount = openCount
        }

        /// "Alle anzeigen" leads to the area's list as soon as there is more than one suggestion.
        public var showsAll: Bool { openCount > 1 }
    }

    /// One area as a line: its name and the number of its open suggestions; it opens the area's list.
    public struct AreaLine: Hashable, Sendable {
        public var area: OrganizationArea
        /// The open suggestions of the area, without the cards made in this visit (as `Row.openCount`).
        public var openCount: Int

        public init(area: OrganizationArea, openCount: Int) {
            self.area = area
            self.openCount = openCount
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
        /// The ones whose album is complete in Photos: the shelf shows their trips with "Angelegt".
        public var complete: Set<AlbumistID>
        /// The areas the app offers and the user turned on, in the app's order.
        public var areas: [OrganizationArea]
        /// The first analysis went through once.
        public var analysedOnce: Bool
        /// The photo mosaic of the first analysis is shown (`ScanShowRule`).
        public var showsMosaic: Bool
        /// The albums "Dein Startpaket" would hold now, best first (`AppModel.starterSet(limit:)`,
        /// with `StartPage.starterSetLimit`).
        public var starterSet: [AlbumistID]
        /// How many albums "Dein Startpaket" may hold now (`StartPage.starterSetLimit`): the free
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
        /// Suggestions whose album is one of the user's already (`AlbumMatcher.sortingAlbums`).
        public var inYourAlbums: Int
        /// What the big trip needs to know of the trips, by trip; nil while the app has not worked it out yet: no big
        /// trip until then, so it never changes from the newest trip to the offer in front of the user.
        public var tripFacts: [AlbumistID: TripFacts]?
        /// The film offer may show: it is not over (`FilmOffer.mayShow`) and allowed on this iPhone (`FilmGate.mayOffer`).
        /// It begins the first time the user sees the page show it (`FilmOffer.saw`).
        public var offering: Bool
        public var visit: StartVisit
        /// Which design the page shows (Fuchs' hidden switch „Entwurf (Test)“, `DesignDraft`): today's order, draft A
        /// (the big trip, the other trips, then "Deine Welt") or draft B (every trip for the book's chapters, `everyTrip`).
        public var draft: DesignDraft

        public init(proposals: [AlbumProposal], open: Set<AlbumistID>, complete: Set<AlbumistID> = [], areas: [OrganizationArea],
                    analysedOnce: Bool, showsMosaic: Bool = false, starterSet: [AlbumistID] = [],
                    starterSetLimit: Int = StartPage.starterSetMaximum, nothingMadeYet: Bool = true,
                    libraryHint: Bool = false, rebuilding: Bool = false, analysing: Bool = false,
                    interruptedPlan: Bool = false, inYourAlbums: Int = 0, tripFacts: [AlbumistID: TripFacts]? = nil,
                    offering: Bool = false, visit: StartVisit = StartVisit(), draft: DesignDraft = .today) {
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
            self.inYourAlbums = inYourAlbums
            self.tripFacts = tripFacts
            self.offering = offering
            self.visit = visit
            self.draft = draft
        }
    }

    public var sections: [Section]
    /// Cards on the page that were made from it in this visit: they say "Angelegt".
    public var made: Set<AlbumistID>
    /// Cards made in this visit that the page now sees done (no longer open): `StartVisit.saw`
    /// lets go of them, so "Widerrufen" brings "Anlegen" back.
    public var seenDone: Set<AlbumistID>
    /// Draft B only (`DesignDraft.keepsEveryTrip`): every trip the shelf would hold, without its limit, newest first, for
    /// the book's chapters (`TripBook`); empty otherwise.
    public var everyTrip: [AlbumistID]

    public init(sections: [Section], made: Set<AlbumistID> = [], seenDone: Set<AlbumistID> = [], everyTrip: [AlbumistID] = []) {
        self.sections = sections
        self.made = made
        self.seenDone = seenDone
        self.everyTrip = everyTrip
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

    /// At most this many cards in a row and trips in the shelf; "Alle anzeigen" shows the rest.
    public static let rowLimit = 10
    /// "Dein Startpaket" needs at least this many albums.
    public static let starterSetMinimum = 3
    /// "Dein Startpaket" holds up to this many albums.
    public static let starterSetMaximum = 10

    /// How many albums "Dein Startpaket" may hold: ten, or the free albums left before the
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

    /// The suggestions of "Dein Startpaket", if the page shows it.
    public var starterSet: [AlbumistID]? {
        for case .starterSet(let ids) in sections { return ids }
        return nil
    }

    public var showsStarterSet: Bool { starterSet != nil }

    /// How many suggestions the page shows as open: open (`isOpen`) and in an area the user
    /// turned on. "N Vorschläge bereit" on the overview says this number (U-01), so it counts
    /// the cards below it, a pick for a preview or for "Anlegen" included.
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
        let shown = input.proposals
            .filter { (input.open.contains($0.id) || made.contains($0.id)) && areas.contains($0.kind.area) }
            .inDisplayOrder()
        var sections: [Section] = []
        if input.showsMosaic { sections.append(.mosaic) }

        // Trips: "Deine Welt", the big trip and the shelf.
        let tripsShown = areas.contains(.trips) ? trips(input, made: made) : []
        let (tripParts, shelf) = tripSections(input, trips: tripsShown, made: made)
        sections += tripParts

        // "Vorschläge": albums for everything else.
        if !input.libraryHint { sections.append(.suggestions) }
        let starter = starterSet(input, made: made)
        if !starter.isEmpty { sections.append(.starterSet(starter)) }
        let places = areas.contains(.places) ? placesRow(input, shown: shown, made: made) : nil
        if let places { sections.append(.row(places)) }
        let lines = areaLines(input, made: made)
        if !lines.isEmpty { sections.append(.areaLines(lines)) }

        // Nothing open: why, in one calm card. In draft A the big trip left the shelf (`tripSections`): it counts too.
        let bigTrip = input.draft == .a ? tripParts.lazy.compactMap(\.heroTrip).first : nil
        let openTrip = ((shelf?.trips ?? []) + (bigTrip.map { [$0] } ?? [])).contains { input.open.contains($0) }
        let nothingOpen = !openTrip && starter.isEmpty && places == nil && lines.isEmpty
        if nothingOpen, let why = nothingOpenCard(input) { sections.append(why) }
        if !input.proposals.isEmpty {
            sections.append(.allSuggestions(AllSuggestions(total: input.proposals.count, inYourAlbums: input.inYourAlbums,
                                                           rebuilding: input.rebuilding)))
        }
        let onPage = Set(shown.map(\.id)).union(shelf?.trips ?? [])
        let every = everyTrip(input, trips: tripsShown)
        return StartPage(sections: sections, made: made.intersection(onPage.union(every)),
                         seenDone: visit.awaitingDone.subtracting(input.open), everyTrip: every)
    }
}
