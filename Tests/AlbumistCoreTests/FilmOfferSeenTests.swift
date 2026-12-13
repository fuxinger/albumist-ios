import Foundation
import Testing
@testable import AlbumistCore

/// The film offer begins only when the user sees the start page show it (second check of #98 on 4.12.2026, K2; BEFUNDE
/// Z130, A117). It began as soon as any trip played as a film (`StartTravel.load`), while the page chooses its big trip
/// among the shelf's trips only: with the trip that plays set aside ("Nicht jetzt"), kept as the user's own album or the
/// area "Reisen" turned off, it began unseen and was over three openings later, for good (probe on main eef6289). Now
/// the page's own big trip begins it (`FilmOffer.saw`), so the two never ask different trips again. The rule of the
/// offer itself is `FilmOfferTests`; the app's calls `StartPageSourceTests.theAppTellsTheFilmOfferWhatHappens`.
@Suite("Film offer: begins only where the page shows it")
struct FilmOfferSeenTests {
    static let kyoto = StartPageTests.kyoto
    static let rome = StartPageTests.rome
    static let split = StartPageTests.split
    static let all = [kyoto, rome, split]

    /// The trips' facts where only `playing` play as a film.
    static func facts(_ trips: [AlbumProposal], playing: [AlbumProposal], favorites: [AlbumistID: Int] = [:])
        -> [AlbumistID: StartPage.TripFacts] {
        let plays = Set(playing.map(\.id))
        return Dictionary(uniqueKeysWithValues: trips.map {
            ($0.id, StartPage.TripFacts(favorites: favorites[$0.id] ?? 0, playsAsFilm: plays.contains($0.id)))
        })
    }

    /// The trips open on the page as the app works them out (`StartPage.isOpen`), from their decisions.
    static func open(_ trips: [AlbumProposal], deciding decisions: [AlbumistID: ProposalDecision]) -> [AlbumProposal] {
        trips.filter { StartPage.isOpen(decision: decisions[$0.id], complete: false) }
    }

    /// What the app hands the page as `offering` (`StartSections.makePage`): the offer is not over, and it may show on
    /// this iPhone (`FilmGate.mayOffer`: with the unlock, or while a free film is left).
    static func offering(_ offer: FilmOffer, freeFilmsUsed: Int = 0, purchase: PurchaseState = .locked) -> Bool {
        offer.mayShow && FilmGate.mayOffer(ledger: FreeFilmLedger(startingWithUsed: freeFilmsUsed), device: "here", purchase: purchase)
    }

    /// The trip that plays is on the shelf: the page shows the offer, and the opening the user sees it in is its first.
    /// Before that, no big trip or the newest one without a film: nothing begins.
    @Test func theOfferBeginsWhenThePageShowsIt() {
        var offer = FilmOffer()
        let facts = Self.facts(Self.all, playing: [Self.rome])
        // Before the first analysis went through: no big trip.
        offer.saw(StartPageTests.page(Self.all, analysedOnce: false, facts: facts, offering: Self.offering(offer)))
        // Before the trips' facts are worked out (after each launch): the newest trip holds the place, without a film.
        let before = StartPageTests.page(Self.all, facts: nil, offering: Self.offering(offer))
        #expect(before.hero == TravelHero(trip: Self.kyoto.id, reason: .newest))
        offer.saw(before)
        // The card for an empty library explains the page itself: no big trip.
        offer.saw(StartPageTests.page(Self.all, libraryHint: true, facts: facts, offering: Self.offering(offer)))
        #expect(offer.phase == .notYet)
        #expect(offer.openings == 0)
        let page = StartPageTests.page(Self.all, facts: facts, offering: Self.offering(offer))
        #expect(page.hero == TravelHero(trip: Self.rome.id, reason: .mostPhotos))
        offer.saw(page)
        #expect(offer.isShowing)
        #expect(offer.openings == 1)
        // Seen again in the same opening, or a second analysis right after made the same page: nothing changes.
        offer.saw(page)
        #expect(offer.openings == 1)
    }

    /// K2: the only trip that plays is set aside with "Nicht jetzt", or kept as the user's own album. The page shows the
    /// newest trip; the offer does not begin and the app's openings do not count, however often it opens. Once a trip
    /// that plays is on the shelf (here the same, "Nicht jetzt" taken back), the page shows the offer, and it begins.
    @Test func aTripThatPlaysOffTheShelfBeginsNothing() {
        let facts = Self.facts(Self.all, playing: [Self.rome])
        #expect(facts.values.contains { $0.playsAsFilm }, "the app's old condition, which began the offer here")
        for decision in [ProposalDecision.reject, .keepExisting(CollectionID("Rom mit der Familie"))] {
            var offer = FilmOffer()
            let open = Self.open(Self.all, deciding: [Self.rome.id: decision])
            for _ in 1...4 {
                let page = StartPageTests.page(Self.all, open: open, facts: facts, offering: Self.offering(offer))
                #expect(page.hero == TravelHero(trip: Self.kyoto.id, reason: .newest), "\(decision)")
                offer.saw(page)
                offer.appOpened()
            }
            #expect(offer.phase == .notYet, "\(decision): the offer began unseen")
            let back = StartPageTests.page(Self.all, facts: facts, offering: Self.offering(offer))
            #expect(back.hero == TravelHero(trip: Self.rome.id, reason: .mostPhotos), "\(decision)")
            offer.saw(back)
            #expect(offer.isShowing && offer.openings == 1, "\(decision)")
        }
    }

    /// K2: with the area "Reisen" turned off there is no shelf and no big trip: nothing begins. Turned on again, the page
    /// shows the offer and it begins then.
    @Test func withTheAreaTripsOffNothingBegins() {
        let facts = Self.facts(Self.all, playing: Self.all)
        var offer = FilmOffer()
        let areas = StartPageTests.areas.filter { $0 != .trips }
        for _ in 1...3 {
            let page = StartPageTests.page(Self.all, areas: areas, facts: facts, offering: Self.offering(offer))
            #expect(page.hero == nil)
            offer.saw(page)
            offer.appOpened()
        }
        #expect(offer.phase == .notYet)
        offer.saw(StartPageTests.page(Self.all, facts: facts, offering: Self.offering(offer)))
        #expect(offer.isShowing && offer.openings == 1)
    }

    /// No free film left on this iPhone (a new install that found the three used in the keychain) and not bought, or
    /// the purchase not read yet: the offer is never locked, so the page shows the newest trip and nothing begins. With
    /// the unlock the page shows the offer, once, as it does with one free film left.
    @Test func withoutAFreeFilmNothingBeginsUntilTheUnlock() {
        let facts = Self.facts(Self.all, playing: [Self.rome])
        var offer = FilmOffer()
        for purchase in [PurchaseState.locked, .unknown] {
            let page = StartPageTests.page(Self.all, facts: facts, offering: Self.offering(offer, freeFilmsUsed: 3, purchase: purchase))
            #expect(page.hero == TravelHero(trip: Self.kyoto.id, reason: .newest), "\(purchase)")
            offer.saw(page)
            offer.appOpened()
        }
        #expect(offer.phase == .notYet)
        offer.saw(StartPageTests.page(Self.all, facts: facts, offering: Self.offering(offer, freeFilmsUsed: 3, purchase: .unlocked)))
        #expect(offer.isShowing)
        var lastFree = FilmOffer()
        lastFree.saw(StartPageTests.page(Self.all, facts: facts, offering: Self.offering(lastFree, freeFilmsUsed: 2)))
        #expect(lastFree.isShowing)
    }

    /// Seen once, the offer counts its openings also when the page no longer shows it (its trip set aside meanwhile, the
    /// switch for the map turned off): it ends at the third opening since the user saw it, and the page then shows the
    /// newest trip.
    @Test func seenOnceTheOfferCountsItsOpenings() {
        let facts = Self.facts(Self.all, playing: [Self.rome])
        var offer = FilmOffer()
        offer.saw(StartPageTests.page(Self.all, facts: facts, offering: Self.offering(offer)))
        offer.appOpened()
        let setAside = Self.open(Self.all, deciding: [Self.rome.id: .reject])
        offer.saw(StartPageTests.page(Self.all, open: setAside, facts: facts, offering: Self.offering(offer)))
        #expect(offer.isShowing && offer.openings == 2)
        offer.appOpened()
        #expect(offer.phase == .over)
        #expect(!Self.offering(offer))
        #expect(StartPageTests.page(Self.all, facts: facts, offering: Self.offering(offer)).hero == TravelHero(trip: Self.kyoto.id, reason: .newest))
    }

    /// Random pages (seeded): trips open, set aside, kept as the user's own album or with their album in Photos, the area
    /// on or off, the trips' facts known or not, films that play or not, the offer allowed or not, before or after the
    /// first analysis, the card for an empty library. The offer begins exactly when the page's big trip is the offer,
    /// and that trip is one of the page's own: open or with its album, in the area the user turned on, and it plays.
    @Test func randomPagesBeginTheOfferExactlyWhenTheyShowIt() {
        var random = SeededRandom(seed: 130)
        var shown = 0
        for round in 0..<2_000 {
            let trips = (0..<random.int(0, 12)).map {
                StartPageTests.trip("t\($0)", daysAgo: Double(random.int(1, 2_000)), photos: random.int(1, 40))
            }
            var decisions: [AlbumistID: ProposalDecision] = [:]
            var complete: Set<AlbumistID> = []
            var facts: [AlbumistID: StartPage.TripFacts] = [:]
            for trip in trips {
                switch random.int(0, 3) {
                case 0: decisions[trip.id] = .reject
                case 1: decisions[trip.id] = .keepExisting(CollectionID("own.\(trip.id)"))
                case 2: complete.insert(trip.id)
                default: break
                }
                facts[trip.id] = StartPage.TripFacts(favorites: random.int(0, 3), playsAsFilm: random.int(0, 2) == 0)
            }
            let open = trips.filter { StartPage.isOpen(decision: decisions[$0.id], complete: complete.contains($0.id)) }
            let areas = random.int(0, 3) == 0 ? StartPageTests.areas.filter { $0 != .trips } : StartPageTests.areas
            let page = StartPageTests.page(trips, open: open, complete: trips.filter { complete.contains($0.id) },
                                           analysedOnce: random.int(0, 5) > 0, libraryHint: random.int(0, 9) == 0, areas: areas,
                                           facts: random.int(0, 4) == 0 ? nil : facts, offering: random.int(0, 3) > 0)
            var offer = FilmOffer()
            offer.saw(page)
            #expect(offer.isShowing == (page.hero?.reason.isOffer == true), "round \(round)")
            guard offer.isShowing, let hero = page.hero else { continue }
            shown += 1
            #expect(areas.contains(.trips), "round \(round)")
            #expect(open.contains { $0.id == hero.trip } || complete.contains(hero.trip), "round \(round)")
            #expect(facts[hero.trip]?.playsAsFilm == true, "round \(round)")
        }
        #expect(shown > 200, "too few pages showed the offer: \(shown)")
    }

    /// A big library: among 3,000 and 10,000 trips the only one that plays is set aside, then back on the shelf. The
    /// page decides as with three.
    @Test(arguments: [3_000, 10_000])
    func manyTripsDecideAsFew(count: Int) {
        let trips = (0..<count).map { StartPageTests.trip("t\($0)", daysAgo: Double($0 + 1), photos: 1) }
        let player = trips[count / 2]
        let facts = Self.facts(trips, playing: [player])
        var offer = FilmOffer()
        offer.saw(StartPageTests.page(trips, open: Self.open(trips, deciding: [player.id: .reject]), facts: facts,
                                      offering: Self.offering(offer)))
        #expect(offer.phase == .notYet)
        offer.saw(StartPageTests.page(trips, facts: facts, offering: Self.offering(offer)))
        #expect(offer.isShowing)
    }
}
