import Foundation
import Testing
@testable import AlbumistCore

/// What the start page "Reisen" shows in every state (Entwurf A „Plakat“, Fuchs 21.12.2026, E30-100, tidied up with A159,
/// points 1 and 2): the first analysis with its mosaic and "Schon gefunden", then the big trip, "Deine Reisen" with the
/// others and "Deine Welt", then "Alben in Fotos" with "Deine ersten Alben" and the one line "Weitere Alben", nothing open
/// (and why), an empty library, 0, 1 and over 300 suggestions, free albums used up, an interrupted plan, a cut-off analysis,
/// which suggestions count as open, and nothing moving under the user's finger after "Anlegen" on a trip (7B).
@Suite("Start page")
struct StartPageTests {
    static let day: TimeInterval = 86_400
    static let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    static let areas: [OrganizationArea] = [.places, .trips, .frequentPlaces, .messenger, .screenshots,
                                            .imageCategories, .documents, .chronology, .mediaTypes]

    /// A trip that ended `daysAgo` days before `now`, with `photos` photos.
    static func trip(_ name: String, daysAgo: Double, photos: Int = 20) -> AlbumProposal {
        let end = now.addingTimeInterval(-daysAgo * day)
        return AlbumProposal(id: AlbumistID("trip.\(name)"), kind: .trip, title: name,
                             assetIDs: Set((0..<photos).map { AssetID("\(name).\($0)") }),
                             dateRange: DateInterval(start: end.addingTimeInterval(-3 * day), end: end))
    }

    static func place(_ name: String, photos: Int = 30) -> AlbumProposal {
        AlbumProposal(id: AlbumistID("place.\(name)"), kind: .placeCollection(.country), title: name,
                      assetIDs: Set((0..<photos).map { AssetID("\(name).\($0)") }))
    }

    static func proposal(_ name: String, _ kind: ProposalKind, photos: Int = 12) -> AlbumProposal {
        AlbumProposal(id: AlbumistID("\(kind.familyKey).\(name)"), kind: kind, title: name,
                      assetIDs: Set((0..<photos).map { AssetID("\(name).\($0)") }))
    }

    static let kyoto = trip("Kyoto, Oktober 2024", daysAgo: 30)
    static let rome = trip("Rom, Juni 2022", daysAgo: 400)
    static let split = trip("Split, August 2023", daysAgo: 300)
    static let lisbon = trip("Lissabon, Mai 2021", daysAgo: 800)
    static let italy = place("Italien")
    static let japan = place("Japan", photos: 50)
    static let lindau = proposal("Häufiger Ort in Lindau", .frequentPlace)
    static let contracts = proposal("Verträge", .documentCategory("contracts"))

    /// `starterSet`: how many albums "Deine ersten Alben" would hold now; the model offers the
    /// first open ones here. `freeLimit`: how many it may hold now (`StartPage.starterSetLimit`).
    static func page(_ proposals: [AlbumProposal], open: [AlbumProposal]? = nil, complete: [AlbumProposal] = [],
                     analysedOnce: Bool = true, mosaic: Bool = false, starterSet: Int = 0,
                     freeLimit: Int = StartPage.starterSetMaximum, nothingMade: Bool = true, libraryHint: Bool = false,
                     rebuilding: Bool = false, analysing: Bool = false, interrupted: Bool = false,
                     areas: [OrganizationArea] = areas,
                     facts: [AlbumistID: StartPage.TripFacts]? = nil, offering: Bool = false,
                     visit: StartVisit = StartVisit()) -> StartPage {
        let open = open ?? proposals
        return StartPage.make(.init(proposals: proposals, open: Set(open.map(\.id)), complete: Set(complete.map(\.id)),
                                    areas: areas, analysedOnce: analysedOnce, showsMosaic: mosaic,
                                    starterSet: open.prefix(starterSet).map(\.id), starterSetLimit: freeLimit,
                                    nothingMadeYet: nothingMade,
                                    libraryHint: libraryHint, rebuilding: rebuilding, analysing: analysing,
                                    interruptedPlan: interrupted, tripFacts: facts,
                                    offering: offering, visit: visit))
    }

    /// The sections by name, so an expectation reads like the page: "hero", "shelf", "moreAlbums" …
    static func names(_ page: StartPage) -> [String] { page.sections.map(\.id) }

    /// Every trip of `trips` known, none of them with a favourite; each plays as a film.
    static func facts(_ trips: [AlbumProposal], favorites: [AlbumistID: Int] = [:],
                      films: Bool = true) -> [AlbumistID: StartPage.TripFacts] {
        Dictionary(uniqueKeysWithValues: trips.map { ($0.id, StartPage.TripFacts(favorites: favorites[$0.id] ?? 0, playsAsFilm: films)) })
    }

    // MARK: The first analysis

    /// "Analyse läuft": the mosaic, then "Schon gefunden" with every trip found so far, newest first and with "Alle
    /// anzeigen"; no "Deine Welt" and no big trip yet (no film before the analysis went through), the albums as they
    /// come below.
    @Test func theFirstAnalysisShowsTheMosaicAndTheTripsFoundSoFar() {
        let all = [Self.rome, Self.kyoto, Self.split, Self.lisbon, Self.italy]
        let page = Self.page(all, analysedOnce: false, mosaic: true, starterSet: 4, facts: Self.facts(all), offering: true)
        #expect(Self.names(page) == ["mosaic", "shelf", "suggestions", "moreAlbums"])
        #expect(page.shelf == StartPage.Shelf(trips: [Self.kyoto.id, Self.split.id, Self.rome.id, Self.lisbon.id],
                                                 finding: true, showsAll: true))
        #expect(page.hero == nil)
        #expect(page.moreAlbums == .init(openCount: 1), "the trips are above, and they never count here")
        // No "Deine ersten Alben" before the analysis went through, also with enough albums.
        #expect(!page.showsStarterSet)
    }

    /// Paused or waiting, the first analysis is still not through: the same page, without the
    /// mosaic when it is not shown.
    @Test func aPausedFirstAnalysisKeepsTheTripsFound() {
        let page = Self.page([Self.kyoto, Self.italy], analysedOnce: false, mosaic: false)
        #expect(Self.names(page) == ["shelf", "suggestions", "moreAlbums"])
        #expect(page.shelf?.trips == [Self.kyoto.id])
        #expect(page.shelf?.finding == true)
    }

    /// Before the first trip comes, the mosaic shows the user's own photos; no empty section
    /// and no "Alles erledigt" while the analysis has not gone through.
    @Test func beforeTheFirstSuggestionOnlyTheMosaic() {
        #expect(Self.names(Self.page([], analysedOnce: false, mosaic: true)) == ["mosaic", "suggestions"])
        #expect(Self.names(Self.page([], analysedOnce: false)) == ["suggestions"])
    }

    // MARK: After the first analysis

    /// The analysis went through, nothing made: the big trip, "Deine Reisen" with the others newest first and "Alle
    /// anzeigen", "Deine Welt" under them, then "Alben in Fotos": "Deine ersten Alben" and one line for everything else,
    /// whose number is the page's only one of suggestions.
    @Test func afterTheAnalysisTheTripsTheWorldAndTheAlbums() {
        let all = [Self.rome, Self.kyoto, Self.split, Self.lisbon, Self.italy, Self.japan, Self.lindau, Self.contracts]
        let page = Self.page(all, starterSet: 6)
        #expect(Self.names(page) == ["hero", "shelf", "world", "suggestions", "starterSet", "moreAlbums"])
        #expect(page.shelf == StartPage.Shelf(trips: [Self.split.id, Self.rome.id, Self.lisbon.id], showsAll: true))
        #expect(page.starterSet?.count == 6)
        #expect(page.moreAlbums == .init(openCount: 4), "Italien, Japan, the frequent place and the contracts, no trip")
        // Before the app knows which trips play as a film (after each launch), the newest trip holds the big trip's
        // place without a film, so the shelf never moves down once the page showed (second check 4.12.2026, M2).
        #expect(page.hero == TravelHero(trip: Self.kyoto.id, reason: .newest))
    }

    /// The big trip comes once the app knows the trips: the newest one, or while the film offer shows the trip with the
    /// most favourites; no trip stands twice under each other, the shelf keeps the order of the others.
    @Test func theBigTripIsNotOnTheShelfToo() {
        let all = [Self.rome, Self.kyoto, Self.split, Self.italy]
        let newest = Self.page(all, facts: Self.facts(all))
        #expect(Self.names(newest) == ["hero", "shelf", "world", "suggestions", "moreAlbums"])
        #expect(newest.hero == TravelHero(trip: Self.kyoto.id, reason: .newest))
        #expect(newest.shelf?.trips == [Self.split.id, Self.rome.id])
        let offer = Self.page(all, facts: Self.facts(all, favorites: [Self.rome.id: 4, Self.split.id: 2]), offering: true)
        #expect(offer.hero == TravelHero(trip: Self.rome.id, reason: .mostFavorites))
        #expect(offer.shelf?.trips == [Self.kyoto.id, Self.split.id], "the shelf keeps its order")
        // Without the trips area no shelf and no big trip; "Deine Welt" stays, last on the page, and the trips are reached
        // from "Weitere Alben" without counting there.
        let noTrips = Self.page(all, areas: Self.areas.filter { $0 != .trips }, facts: Self.facts(all), offering: true)
        #expect(Self.names(noTrips) == ["suggestions", "moreAlbums", "world"])
        #expect(noTrips.moreAlbums == .init(openCount: 1, withTrips: true))
    }

    /// The page holds every trip that is open or has its album in Photos; a trip set aside with "Nicht jetzt" or kept as
    /// the user's own album is not on it (it stays on the map and behind "Alle anzeigen").
    @Test func theShelfHoldsTheOpenTripsAndThoseWithAnAlbum() {
        let all = [Self.kyoto, Self.rome, Self.split, Self.lisbon]
        let page = Self.page(all, open: [Self.split, Self.lisbon], complete: [Self.kyoto], nothingMade: false)
        #expect(page.hero?.trip == Self.kyoto.id)
        #expect(page.shelf == StartPage.Shelf(trips: [Self.split.id, Self.lisbon.id], showsAll: true))
        #expect(!Self.names(page).contains("caughtUp"))
        let made = Self.page(all, open: [Self.kyoto, Self.lisbon], complete: [Self.split], nothingMade: false)
        #expect(made.shelf == StartPage.Shelf(trips: [Self.split.id, Self.lisbon.id], done: [Self.split.id], showsAll: true))
        // Every trip has its album: the shelf stays, and nothing else is open.
        let allDone = Self.page(all, open: [], complete: all, nothingMade: false)
        #expect(allDone.shelf?.done == Set(all.map(\.id)).subtracting([Self.kyoto.id]))
        #expect(Self.names(allDone) == ["hero", "shelf", "world", "suggestions", "caughtUp"], "nothing behind \"Weitere Alben\"")
    }

    /// An open trip that is the big one is open too: never "Alles erledigt" under it.
    @Test func neverAllDoneUnderAnOpenBigTrip() {
        let page = Self.page([Self.kyoto, Self.rome], open: [Self.kyoto], complete: [Self.rome], nothingMade: false)
        #expect(page.hero?.trip == Self.kyoto.id && page.shelf?.done == [Self.rome.id])
        #expect(Self.names(page) == ["hero", "shelf", "world", "suggestions"])
        #expect(Self.names(Self.page([Self.kyoto])) == ["hero", "world", "suggestions"], "one trip: the big one alone")
    }

    /// "Deine ersten Alben" needs three albums.
    @Test func aStarterSetNeedsThreeAlbums() {
        let page = Self.page([Self.kyoto, Self.rome, Self.italy], starterSet: 2)
        #expect(!page.showsStarterSet)
        #expect(Self.names(page) == ["hero", "shelf", "world", "suggestions", "moreAlbums"])
    }

    /// Free albums used up (E6): no starter set (its limit is 0), the trips stay ("Anlegen" opens the purchase sheet).
    @Test func freeAlbumsUsedUpLeaveNoStarterSet() {
        #expect(StartPage.starterSetLimit(unlocked: false, freeAlbumsLeft: 0) == 0)
        #expect(StartPage.starterSetLimit(unlocked: false, freeAlbumsLeft: 2) == 2)
        #expect(StartPage.starterSetLimit(unlocked: false, freeAlbumsLeft: 7) == 7)
        #expect(StartPage.starterSetLimit(unlocked: false, freeAlbumsLeft: 25) == 10)
        #expect(StartPage.starterSetLimit(unlocked: false, freeAlbumsLeft: -1) == 0)
        #expect(StartPage.starterSetLimit(unlocked: true, freeAlbumsLeft: 0) == 10)
        let page = Self.page([Self.kyoto, Self.rome, Self.split], starterSet: 3, freeLimit: 0)
        #expect(!page.showsStarterSet)
        #expect(Self.names(page) == ["hero", "shelf", "world", "suggestions"])
    }

    // MARK: Nothing moves under the finger (7B)

    /// "Anlegen" on a trip of the shelf made it: it keeps its place, also after "Widerrufen"; in the next visit it is a trip
    /// with its album.
    @Test func aTripMadeHereKeepsItsPlace() {
        let all = [Self.kyoto, Self.rome, Self.split, Self.lisbon]
        let shelf = [Self.split.id, Self.rome.id, Self.lisbon.id]
        var visit = StartVisit()
        let before = Self.page(all, nothingMade: false, visit: visit)
        #expect(before.shelf?.trips == shelf)
        visit.saw(before)
        visit.create(Self.split.id)
        // Made: no longer open.
        let after = Self.page(all, open: [Self.kyoto, Self.rome, Self.lisbon], nothingMade: false, visit: visit)
        #expect(after.shelf?.trips == shelf, "the made trip stays where it was")
        #expect(after.made == [Self.split.id])
        #expect(after.shelf?.done.isEmpty == true, "made here, not before")
        // "Widerrufen": open again, still in its place.
        let undone = Self.page(all, nothingMade: false, visit: visit)
        #expect(undone.shelf?.trips == shelf)
        #expect(undone.made.isEmpty)
        // The next visit: the trip has its album in Photos.
        let next = Self.page(all, open: [Self.kyoto, Self.rome, Self.lisbon], complete: [Self.split], nothingMade: false)
        #expect(next.shelf?.done == [Self.split.id])
        #expect(next.made.isEmpty)
    }

    /// The big trip's album made here (from its page): it stays the big trip.
    @Test func theBigTripMadeHereStays() {
        let all = [Self.kyoto, Self.rome, Self.italy]
        var visit = StartVisit()
        visit.saw(Self.page(all, nothingMade: false, visit: visit))
        visit.create(Self.kyoto.id)
        let page = Self.page(all, open: [Self.rome, Self.italy], nothingMade: false, visit: visit)
        #expect(page.hero?.trip == Self.kyoto.id && page.shelf?.trips == [Self.rome.id])
        #expect(page.made == [Self.kyoto.id])
    }

    /// "Anlegen" on a trip made the first album while "Deine ersten Alben" were shown: they stay for this visit (the page
    /// does not jump), and go with the next.
    @Test func theStarterSetStaysForTheVisitItWasShownIn() {
        let all = [Self.kyoto, Self.rome, Self.split]
        var visit = StartVisit()
        let first = Self.page(all, starterSet: 3, visit: visit)
        #expect(first.showsStarterSet)
        visit.saw(first)
        visit.create(Self.kyoto.id)
        let after = Self.page(all, open: [Self.rome, Self.split], starterSet: 3, nothingMade: false, visit: visit)
        #expect(after.starterSet == [Self.rome.id, Self.split.id], "with what is left of it")
        #expect(after.hero?.trip == Self.kyoto.id && after.shelf?.trips == [Self.split.id, Self.rome.id])
        let next = Self.page(all, open: [Self.rome, Self.split], starterSet: 3, nothingMade: false)
        #expect(!next.showsStarterSet)
    }

    /// After a launch the newest trip is the big one, until the film offer shows the one with the most favourites: the newest then stands
    /// first on the shelf. It stood last, and with 13 trips or more it was gone (BEFUNDE Z775).
    @Test(arguments: [2, 4, 11, 12, 13, 30], [false, true]) func theOfferPutsTheNewestTripFirstOnTheShelf(count: Int, lovesTheOldest: Bool) {
        let trips = (0..<count).map { Self.trip("T\($0)", daysAgo: Double(30 + $0 * 100)) }
        let newest = trips[0].id, loved = trips[lovesTheOldest ? count - 1 : count / 2].id
        let facts = Self.facts(trips, favorites: [loved: 5])
        var visit = StartVisit()
        let first = Self.page(trips, facts: nil, offering: true, visit: visit)
        #expect(first.hero?.trip == newest)
        visit.saw(first)
        let then = Self.page(trips, facts: facts, offering: true, visit: visit)
        #expect(then.hero?.trip == loved)
        // As without the first look, and nothing moves when it is shown again.
        let expected = trips.map(\.id).filter { $0 != loved }.prefix(StartPage.shelfLimit)
        #expect(then.shelf?.trips == Array(expected))
        #expect(Self.page(trips, facts: facts, offering: true).shelf?.trips == Array(expected))
        visit.saw(then)
        #expect(Self.page(trips, facts: facts, offering: true, visit: visit).shelf?.trips == Array(expected))
        // Its film was played, the offer is over: the big trip stays for the visit (A204), and so does the shelf.
        let after = Self.page(trips, facts: facts, offering: false, visit: visit)
        #expect(after.hero?.trip == loved && after.shelf?.trips == Array(expected))
    }

    /// The shelf keeps its order while the page is on screen: a trip found meanwhile comes at its end instead of pushing
    /// the others along; a trip that went leaves its place to the next.
    @Test func theShelfKeepsItsOrderDuringAVisit() {
        var visit = StartVisit()
        let first = Self.page([Self.rome, Self.split, Self.lisbon], analysedOnce: false, visit: visit)
        #expect(first.shelf?.trips == [Self.split.id, Self.rome.id, Self.lisbon.id])
        visit.saw(first)
        let newer = Self.page([Self.rome, Self.split, Self.lisbon, Self.kyoto], analysedOnce: false, visit: visit)
        #expect(newer.shelf?.trips == [Self.split.id, Self.rome.id, Self.lisbon.id, Self.kyoto.id])
        let gone = Self.page([Self.rome, Self.lisbon, Self.kyoto], analysedOnce: false, visit: visit)
        #expect(gone.shelf?.trips == [Self.rome.id, Self.lisbon.id, Self.kyoto.id])
        // The next visit: newest first again.
        #expect(Self.page([Self.rome, Self.lisbon, Self.kyoto], analysedOnce: false).shelf?.trips
                == [Self.kyoto.id, Self.rome.id, Self.lisbon.id])
    }

    /// The big trip stays while the page is on screen: a newer trip found meanwhile does not push it away; a big trip
    /// that went is replaced by the newest.
    @Test func theBigTripStaysWhileItExists() {
        var visit = StartVisit()
        let three = [Self.rome, Self.split, Self.lisbon]
        let first = Self.page(three, facts: Self.facts(three), visit: visit)
        #expect(first.hero == TravelHero(trip: Self.split.id, reason: .newest))
        visit.saw(first)
        let four = three + [Self.kyoto]
        #expect(Self.page(four, facts: Self.facts(four), visit: visit).hero == TravelHero(trip: Self.split.id, reason: .newest))
        let gone = [Self.rome, Self.lisbon, Self.kyoto]
        #expect(Self.page(gone, facts: Self.facts(gone), visit: visit).hero == TravelHero(trip: Self.kyoto.id, reason: .newest))
    }
}

// MARK: - Few and many

extension StartPageTests {
    /// Nothing open after the analysis: one calm card that says why, no empty rows. Everything
    /// decided: "Alles erledigt". No suggestion at all: "Noch keine Vorschläge" (a run that goes
    /// on may still find some). Made anew ("Nur 2026" → "Alle Jahre", a recount, "Analyse neu
    /// aufbauen"): "Wird neu berechnet". A long run goes on: never "Alles erledigt", more may
    /// come. With the card for an empty library, that card explains it.
    @Test func nothingOpenSaysWhy() {
        let decided = [Self.kyoto, Self.italy]
        #expect(Self.names(Self.page(decided, open: [])) == ["suggestions", "caughtUp", "moreAlbums", "world"])
        #expect(Self.page([]).sections == [.suggestions, .noSuggestionsYet(analysing: false), .world])
        #expect(Self.page([], analysing: true).sections == [.suggestions, .noSuggestionsYet(analysing: true), .world])
        #expect(Self.names(Self.page(decided, open: [], rebuilding: true)) == ["suggestions", "rebuilding", "moreAlbums", "world"])
        #expect(Self.names(Self.page([], rebuilding: true)) == ["suggestions", "rebuilding", "world"])
        #expect(Self.names(Self.page([], rebuilding: true, analysing: true)) == ["suggestions", "rebuilding", "world"])
        #expect(Self.names(Self.page(decided, open: [], analysing: true)) == ["suggestions", "moreAlbums", "world"])
        #expect(Self.names(Self.page([], libraryHint: true)).isEmpty)
        #expect(Self.names(Self.page([], libraryHint: true, rebuilding: true)).isEmpty)
    }

    /// One suggestion: a trip alone is the big one, a place the line "Weitere Alben 1".
    @Test func oneSuggestion() {
        let trip = Self.page([Self.kyoto])
        #expect(Self.names(trip) == ["hero", "world", "suggestions"])
        #expect(trip.moreAlbums == nil, "no line to nothing")
        let place = Self.page([Self.italy])
        #expect(Self.names(place) == ["suggestions", "moreAlbums", "world"])
        #expect(place.moreAlbums == .init(openCount: 1))
        // Two trips: the other one alone on the shelf, "Alle anzeigen" leads to both.
        let two = Self.page([Self.kyoto, Self.rome])
        #expect(two.shelf == StartPage.Shelf(trips: [Self.rome.id], showsAll: true))
    }

    /// Over 300 suggestions: a shelf of ten, "Alle anzeigen" leads to the rest; the page stays short.
    @Test func overThreeHundredSuggestions() {
        let trips = (0..<300).map { Self.trip("Reise \($0)", daysAgo: Double($0 + 1)) }
        let places = (0..<40).map { Self.place("Land \($0)", photos: 10 + $0) }
        let page = Self.page(trips + places, starterSet: 10, facts: Self.facts(trips))
        #expect(Self.names(page) == ["hero", "shelf", "world", "suggestions", "starterSet", "moreAlbums"])
        #expect(page.hero?.trip == trips[0].id, "newest first")
        #expect(page.shelf?.trips == trips[1...StartPage.shelfLimit].map(\.id))
        #expect(page.shelf?.showsAll == true)
        #expect(page.moreAlbums == .init(openCount: 40), "340 suggestions, 300 of them trips")
    }

    // MARK: "Weitere Alben"

    /// The one line counts what is open in the areas that are on, never a trip (rule P1-R2 of E30-92: „Reisen zählen nie
    /// mit“); what is decided or set aside is behind it without a number, and so is an area that is off.
    @Test func theOneLineCountsWhatIsReallyOther() {
        let screenshots = Self.proposal("Bestellungen", .screenshotCategory("orders"))
        let years = Self.proposal("2024", .chronology(.year))
        let years2 = Self.proposal("2023", .chronology(.year))
        let all = [years, years2, screenshots, Self.contracts, Self.lindau, Self.italy, Self.rome]
        #expect(Self.page(all, nothingMade: false).moreAlbums == .init(openCount: 6))
        let without = Self.areas.filter { $0 != .chronology && $0 != .documents }
        #expect(Self.page(all, nothingMade: false, areas: without).moreAlbums == .init(openCount: 3))
        #expect(Self.page(all, open: [years, Self.italy, Self.rome], nothingMade: false).moreAlbums == .init(openCount: 2))
        let none = Self.page(all, open: [Self.rome], nothingMade: false)
        #expect(none.moreAlbums == .init(openCount: 0), "the way to what is decided, without a number")
        #expect(!Self.names(none).contains("caughtUp"), "Rom is open")
    }

    /// Every suggestion is reached from the page: the trips above the line and behind "Alle anzeigen", the others behind it;
    /// a trip nothing else leads to is in its list too, uncounted (set aside beside a single trip).
    @Test func everySuggestionIsReachedFromThePage() {
        let two = Self.page([Self.kyoto, Self.rome, Self.italy], open: [Self.kyoto, Self.italy], nothingMade: false)
        #expect(two.shelf == nil && two.hero?.trip == Self.kyoto.id)
        #expect(two.moreAlbums == .init(openCount: 1, withTrips: true), "Rom was set aside: only this line leads to it")
        let three = Self.page([Self.kyoto, Self.rome, Self.split, Self.italy], open: [Self.kyoto, Self.split, Self.italy], nothingMade: false)
        #expect(three.shelf?.showsAll == true)
        #expect(three.moreAlbums == .init(openCount: 1), "\"Alle anzeigen\" leads to Rom")
        let many = (0..<14).map { Self.trip("Reise \($0)", daysAgo: Double($0 + 1)) }
        let running = Self.page(many, analysedOnce: false)
        #expect(running.shelf?.trips.count == StartPage.shelfLimit && running.shelf?.showsAll == true)
        #expect(running.moreAlbums == nil, "\"Alle anzeigen\" leads to all fourteen")
    }

    /// The section ids are unique, so the app can use them as identities.
    @Test func sectionIDsAreUnique() {
        let all = [Self.kyoto, Self.rome, Self.split, Self.italy, Self.lindau, Self.contracts]
        let pages = [Self.page(all, analysedOnce: false, mosaic: true), Self.page(all, starterSet: 4, facts: Self.facts(all)),
                     Self.page([])]
        for page in pages {
            #expect(Set(Self.names(page)).count == page.sections.count, "\(Self.names(page))")
        }
    }

    // MARK: Which suggestions are open

    /// Open on the start page: no decision, or an accepted one that still changes something in
    /// Photos (a preview's pick, a choice under "Anpassen", a pick of the old basket), and not
    /// complete in Photos. Not open: "Nicht jetzt", kept as it is, complete.
    @Test func aSuggestionIsOpenUntilItIsDoneOrSetAside() {
        let album = CollectionID("album.toskana")
        #expect(StartPage.isOpen(decision: nil, complete: false))
        #expect(StartPage.isOpen(decision: .undecided, complete: false))
        #expect(StartPage.isOpen(decision: .createNew(title: nil, folderPath: nil), complete: false))
        #expect(StartPage.isOpen(decision: .createNew(title: "Bella Italia", folderPath: ["Länder"]), complete: false))
        #expect(StartPage.isOpen(decision: .extendExisting(album), complete: false))
        #expect(StartPage.isOpen(decision: .renameExisting(album, newTitle: "Toskana 2023", extend: true), complete: false))
        #expect(StartPage.isOpen(decision: .moveExisting(album, folderPath: ["Reisen"], extend: false), complete: false))
        #expect(StartPage.isOpen(decision: .merge(target: album, sources: [], title: nil, folderPath: nil), complete: false))
        #expect(!StartPage.isOpen(decision: .reject, complete: false), "\"Nicht jetzt\"")
        #expect(!StartPage.isOpen(decision: .keepExisting(album), complete: false), "kept as it is: nothing to do")
        #expect(!StartPage.isOpen(decision: nil, complete: true), "complete in Photos already")
        #expect(!StartPage.isOpen(decision: .createNew(title: nil, folderPath: nil), complete: true))
        #expect(!StartPage.isOpen(decision: .extendExisting(album), complete: true))
    }

    /// Suggestions chosen and waiting (picked for a preview, adjusted under "Anpassen", picked in
    /// the old basket of Build 40) stay on the page with their cards: never "Alles erledigt"
    /// while they wait, and none of them vanishes from the shelf or the number of "Weitere Alben".
    @Test func chosenSuggestionsStayOnThePage() {
        let all = [Self.kyoto, Self.italy, Self.lindau, Self.japan]
        let decisions: [AlbumistID: ProposalDecision] = [
            Self.kyoto.id: .createNew(title: nil, folderPath: nil),
            Self.italy.id: .createNew(title: "Bella Italia", folderPath: ["Länder"]),
            Self.japan.id: .extendExisting(CollectionID("album.japan")),
            Self.lindau.id: .reject,
        ]
        let open = all.filter { StartPage.isOpen(decision: decisions[$0.id], complete: false) }
        let page = Self.page(all, open: open, nothingMade: false)
        #expect(Self.names(page) == ["hero", "world", "suggestions", "moreAlbums"])
        #expect(page.hero?.trip == Self.kyoto.id)
        #expect(page.moreAlbums == .init(openCount: 2), "Italien and Japan")
        #expect(page.made.isEmpty)
    }
}
