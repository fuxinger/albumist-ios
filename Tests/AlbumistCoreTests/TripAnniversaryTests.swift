import Foundation
import Testing
@testable import AlbumistCore

/// "Heute vor einem Jahr" (`TripAnniversary`, A204 with the rule of A158): the day a trip began, on the clocks where its photos were
/// taken, and the big trip it makes of the page on that day.
@Suite("A trip's anniversary")
struct TripAnniversaryTests {
    /// `LocalTime.day` of a date of the calendar.
    static func day(_ year: Int, _ month: Int, _ day: Int) throws -> Int {
        let calendar = LocalTime.wallCalendar(Calendar(identifier: .gregorian))
        return LocalTime.day(try #require(calendar.date(from: DateComponents(year: year, month: month, day: day))))
    }

    @Test("The same day of the year, full years only")
    func theSameDay() throws {
        let began = try Self.day(2025, 9, 24)
        #expect(TripAnniversary.years(since: began, today: try Self.day(2026, 9, 24)) == 1)
        #expect(TripAnniversary.years(since: began, today: try Self.day(2032, 9, 24)) == 7)
        for (year, month, day) in [(2025, 9, 24), (2026, 9, 23), (2026, 9, 25), (2026, 10, 24), (2024, 9, 24), (2026, 3, 24)] {
            #expect(TripAnniversary.years(since: began, today: try Self.day(year, month, day)) == nil, "\(year)-\(month)-\(day)")
        }
    }

    @Test("29 February is the 28th in a year without one, and itself in the next leap year")
    func leapDay() throws {
        let began = try Self.day(2024, 2, 29)
        #expect(TripAnniversary.years(since: began, today: try Self.day(2025, 2, 28)) == 1)
        #expect(TripAnniversary.years(since: began, today: try Self.day(2025, 3, 1)) == nil)
        #expect(TripAnniversary.years(since: began, today: try Self.day(2028, 2, 28)) == nil)
        #expect(TripAnniversary.years(since: began, today: try Self.day(2028, 2, 29)) == 4)
        // A trip of the 28th keeps its day in a leap year.
        #expect(TripAnniversary.years(since: try Self.day(2023, 2, 28), today: try Self.day(2024, 2, 28)) == 1)
        #expect(TripAnniversary.years(since: try Self.day(2023, 2, 28), today: try Self.day(2024, 2, 29)) == nil)
    }

    /// Without a look at the calendar first most days are left out: none too many.
    @Test("Every trip has its day once in every year, for a century")
    func onceAYear() throws {
        for (month, day) in [(1, 1), (2, 28), (2, 29), (3, 1), (6, 15), (12, 31)] {
            let began = try Self.day(2000, month, day), end = try Self.day(2100, 12, 31)
            let years = (began...end).compactMap { TripAnniversary.years(since: began, today: $0) }
            #expect(years == Array(1...100), "\(month)-\(day)")
        }
    }

    @Test("Only a trip with a night away and ten photos")
    func whichTrips() throws {
        let began = try Self.day(2025, 9, 24), today = try Self.day(2026, 9, 24)
        #expect(TripAnniversary.years(of: began...began + 1, photos: 10, today: today) == 1)
        #expect(TripAnniversary.years(of: began...began, photos: 400, today: today) == nil)
        #expect(TripAnniversary.years(of: began...began + 5, photos: 9, today: today) == nil)
        #expect(TripAnniversary.years(of: began - 1...began + 5, photos: 90, today: today) == nil, "its last days are no beginning")
    }

    /// The first evening in Tokyo is another day at home, and the other way round: the photos' own clocks say the day.
    @Test("The day is the one where the trip was, today the one where the iPhone is")
    func timeZones() throws {
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo")), berlin = try #require(TimeZone(identifier: "Europe/Berlin"))
        let samoa = try #require(TimeZone(identifier: "Pacific/Apia"))
        // 1 June 2025, 05:00 in Tokyo: 31 May, 22:00 in Berlin.
        let landed = Date(timeIntervalSince1970: 1_748_721_600)
        let began = LocalTime.day(LocalTime.wallClock(landed, in: tokyo))
        #expect(began == (try Self.day(2025, 6, 1)))
        func today(_ date: Date, _ zone: TimeZone) -> Int { LocalTime.day(LocalTime.wallClock(date, in: zone)) }
        let later = landed.addingTimeInterval(365 * 86_400)
        #expect(TripAnniversary.years(since: began, today: today(later, berlin)) == nil, "still 31 May there")
        #expect(TripAnniversary.years(since: began, today: today(later.addingTimeInterval(3 * 3_600), berlin)) == 1)
        #expect(TripAnniversary.years(since: began, today: today(later, tokyo)) == 1)
        #expect(TripAnniversary.years(since: began, today: today(later, samoa)) == 1)
    }

    // MARK: The big trip

    private static func trip(_ name: String, daysAgo: Double, favorites: Int = 0, plays: Bool = true, years: Int? = nil) -> TravelHero.Candidate {
        var trip = FilmOfferTests.trip(name, daysAgo: daysAgo, favorites: favorites, plays: plays)
        trip.anniversary = years
        return trip
    }

    @Test("The offer first, then the trip of this day, then the newest")
    func rank() {
        let old = Self.trip("Dolomiten", daysAgo: 365, years: 1), new = Self.trip("Toskana", daysAgo: 5, favorites: 3)
        #expect(TravelHero.choose([old, new], offering: true) == TravelHero(trip: new.id, reason: .mostFavorites))
        #expect(TravelHero.choose([old, new], offering: false) == TravelHero(trip: old.id, reason: .anniversary(years: 1)))
        var tomorrow = old
        tomorrow.anniversary = nil
        #expect(TravelHero.choose([tomorrow, new], offering: false) == TravelHero(trip: new.id, reason: .newest))
        // Without a film too: the photo and the way to the trip are worth it.
        let still = Self.trip("Island", daysAgo: 730, plays: false, years: 2)
        #expect(TravelHero.choose([still, new], offering: false)?.reason == .anniversary(years: 2))
        #expect(!TravelHero.Reason.anniversary(years: 2).isOffer && !TravelHero.Reason.newest.isOffer)
        #expect(TravelHero.Reason.mostFavorites.isOffer && TravelHero.Reason.mostPhotos.isOffer)
    }

    @Test("Two trips of one day: the one with more favourites, then the newer, whatever their order")
    func twoOfOneDay() {
        let lisbon = Self.trip("Lissabon", daysAgo: 730, favorites: 9, years: 2), rome = Self.trip("Rom", daysAgo: 365, favorites: 2, years: 1)
        for trips in [[lisbon, rome], [rome, lisbon]] {
            #expect(TravelHero.choose(trips, offering: false) == TravelHero(trip: lisbon.id, reason: .anniversary(years: 2)))
        }
        var equal = lisbon
        equal.favorites = 2
        for trips in [[equal, rome], [rome, equal]] { #expect(TravelHero.choose(trips, offering: false)?.trip == rome.id) }
    }

    /// The page stays open over midnight, a newer trip is found, the trip of the day is taken away: nothing changes under the finger
    /// but what is gone.
    @Test("While the page is open the big trip stays, whatever the day brings")
    func duringAVisit() {
        let today = Self.trip("Dolomiten", daysAgo: 365, years: 1), new = Self.trip("Toskana", daysAgo: 5)
        let shown = TravelHero(trip: today.id, reason: .anniversary(years: 1)), newest = TravelHero(trip: new.id, reason: .newest)
        var yesterday = today
        yesterday.anniversary = nil
        #expect(TravelHero.choose([yesterday, new], offering: false, keeping: shown) == shown, "after midnight")
        #expect(TravelHero.choose([today, new], offering: false, keeping: newest) == newest, "midnight brings no other trip either")
        #expect(TravelHero.choose([new], offering: false, keeping: shown) == newest, "it is gone")
        // The next visit, the app closed and opened again on the same day: the same trip.
        #expect(TravelHero.choose([today, new], offering: false) == shown)
        // The offer begins: its trip.
        #expect(TravelHero.choose([Self.trip("Kyoto", daysAgo: 90, favorites: 4), today, new], offering: true, keeping: shown)?.reason == .mostFavorites)
    }

    /// The film of the offer's trip was played: the photo it began from is the one it comes back to (A204).
    @Test("After its film the offer's trip stays until the next visit")
    func afterTheOffersFilm() {
        let kyoto = Self.trip("Kyoto", daysAgo: 90, favorites: 4), new = Self.trip("Toskana", daysAgo: 5)
        let offer = TravelHero(trip: kyoto.id, reason: .mostFavorites)
        #expect(TravelHero.choose([kyoto, new], offering: false, keeping: offer) == offer)
        #expect(TravelHero.choose([kyoto, new], offering: false) == TravelHero(trip: new.id, reason: .newest))
    }

    /// On the page itself: known before the trips' facts are worked out, so nothing changes once they are.
    @Test("The page has the trip of the day from its first picture on")
    func onThePage() {
        let all = [StartPageTests.kyoto, StartPageTests.rome, StartPageTests.split]
        func page(_ years: [AlbumistID: Int], facts: Bool, visit: StartVisit = StartVisit()) -> StartPage {
            StartPage.make(.init(proposals: all, open: Set(all.map(\.id)), areas: StartPageTests.areas, analysedOnce: true,
                                 tripFacts: facts ? StartPageTests.facts(all) : nil, anniversaries: years, visit: visit))
        }
        let shown = TravelHero(trip: StartPageTests.rome.id, reason: .anniversary(years: 1)), years = [StartPageTests.rome.id: 1]
        #expect(page(years, facts: false).hero == shown && page(years, facts: true).hero == shown)
        #expect(page(years, facts: true).shelf?.trips == [StartPageTests.kyoto.id, StartPageTests.split.id], "it stands only once")
        // Set aside or gone from the page meanwhile, it is none.
        #expect(page([AlbumistID("trip.weg"): 1], facts: true).hero == TravelHero(trip: StartPageTests.kyoto.id, reason: .newest))
        // The day changes the page once: the visit keeps what it saw, the next one has the newest trip.
        var visit = StartVisit()
        visit.saw(page(years, facts: true))
        #expect(page([:], facts: true, visit: visit).hero == shown)
        #expect(page([:], facts: true).hero == TravelHero(trip: StartPageTests.kyoto.id, reason: .newest))
    }
}
