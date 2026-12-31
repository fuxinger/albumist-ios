import Testing
@testable import AlbumistCore

/// What is reached from the start page, and what stands on top of it (second check of Entwurf A, 22.12.2026, M2, M4, M7).
extension StartPageTests {
    /// While the first analysis runs (hours for a big library) the trips found so far open nothing themselves: "Alle
    /// anzeigen" leads to them, also for one alone, so an album can be made before it ends (second check 22.12.2026, M2).
    @Test(arguments: [1, 5, 10, 11])
    func theTripsFoundSoFarAreReached(_ count: Int) {
        let trips = (0..<count).map { Self.trip("Reise \($0)", daysAgo: Double($0 + 1)) }
        let running = Self.page(trips, analysedOnce: false)
        #expect(running.shelf?.finding == true && running.shelf?.showsAll == true, "\(running.sections)")
        let others = Self.page(trips + [Self.italy, Self.japan], analysedOnce: false)
        #expect(others.shelf?.showsAll == true && others.moreAlbums == .init(openCount: 2), "\(others.sections)")
    }

    /// "Alles erledigt" only when no trip is open, shown or not: the newest eleven made and older ones open (M4).
    @Test(arguments: [12, 41])
    func neverAllDoneWhileAnOlderTripIsOpen(_ count: Int) {
        let trips = (0..<count).map { Self.trip("Reise \($0)", daysAgo: Double($0 + 1)) }
        let page = Self.page(trips, open: Array(trips[11...]), complete: Array(trips[..<11]), nothingMade: false)
        #expect(page.shelf?.trips.contains(trips[11].id) == false, "the open one is not on the page")
        #expect(!Self.names(page).contains("caughtUp"), "\(Self.names(page))")
        #expect(page.shelf?.showsAll == true, "\"Alle anzeigen\" leads to it")
        #expect(Self.names(Self.page(trips, open: [], complete: trips, nothingMade: false)).contains("caughtUp"))
    }

    /// Without a trip the page starts with what there is to do, the albums; "Deine Welt" comes last (A159, point 2; second
    /// check 22.12.2026, M7).
    @Test func withoutATripTheAlbumsComeFirst() {
        let places = [Self.italy, Self.japan, Self.lindau, Self.contracts]
        #expect(Self.names(Self.page(places, starterSet: 3)) == ["suggestions", "starterSet", "moreAlbums", "world"])
        #expect(Self.names(Self.page(places, nothingMade: false)) == ["suggestions", "moreAlbums", "world"])
        // The area "Reisen" off: its trips are no part of the page either.
        let off = Self.page([Self.kyoto] + places, nothingMade: false, areas: Self.areas.filter { $0 != .trips })
        #expect(Self.names(off).last == "world" && off.hero == nil, "\(Self.names(off))")
        #expect(Self.names(Self.page(places + [Self.kyoto], nothingMade: false)) == ["hero", "world", "suggestions", "moreAlbums"])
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
}
