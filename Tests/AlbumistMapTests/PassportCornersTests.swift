import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// Corners of the passport, the film's words and Siri's numbers (BEFUNDE Z793), each found by a reviewer who built the case.
@Suite("Passport, film and Siri in the corners")
struct PassportCornersTests {
    typealias Open = OpenCountryTests
    static let vienna = MapFixture.at(48.2082, 16.3738), salzburg = MapFixture.at(47.8095, 13.0550), tokyo = MapFixture.at(35.6762, 139.6503)

    static func input(_ trips: [(String, [AssetFacts])], loose: [AssetFacts] = [], yes: Set<String> = [], no: Set<String> = []) -> TravelCountInput {
        var facts = TravelCountEdgeTests.everyday + loose, made: [Trip] = []
        for (name, photos) in trips {
            let id = AlbumistID(name), members = MapFixture.members(photos, of: id)
            facts += members
            made.append(MapFixture.trip(id, members))
        }
        return TravelCountInput(facts: facts, trips: made, detectedHome: TravelCountEdgeTests.home, countedTransfers: yes,
                                deviceTimeZone: MapFixture.calendar.timeZone, now: MapFixture.date("2024-12-31"), declinedCountries: no)
    }

    static func airport(_ photos: Int) -> [AssetFacts] {
        MapFixture.burst("doh", count: photos, at: Open.doha, day: "2024-02-10", hour: 18, minutes: 10, country: "QA", town: "Doha")
            + MapFixture.burst("bkk", count: 12, at: Open.bangkok, day: "2024-02-12", minutes: 600, country: "TH", town: "Bangkok")
    }

    /// E30-173: „ein Umstieg steht als ‚Umstieg‘ da“, also with two photos of it; the map hatches it from three on, as before. (One photo alone right after
    /// a flight counts as taken from the plane, `AirborneFilter`.)
    @Test(arguments: [2, 3]) func aChangeOfPlanesIsCalledSo(_ photos: Int) throws {
        let count = TravelCount.make(Self.input([("th", Self.airport(photos))]))
        let open = try #require(count.openCountries.first)
        #expect(count.openCountries.count == 1 && open.code == "QA" && open.reason == .planes && open.first.photos == photos)
        #expect(count.transferCountries == (photos < 3 ? [] : ["QA"]) && count.countryCodes == ["TH"])
        #expect(Passport(count: count).trips(askedIn: "QA").map(\.id) == [AlbumistID("th")])
        let yes = Passport(count: TravelCount.make(Self.input([("th", Self.airport(photos))], yes: ["QA"])))
        #expect(yes.asked.isEmpty && yes.country("QA")?.isStopover == true)
    }

    /// Photos from abroad and no trip at all: the passport opens with its question, and with the answer. Nothing is celebrated for it, and the
    /// first real trip later is not taken for a new country among known ones.
    @Test func withoutATripItAsksAllTheSame() {
        let day = MapFixture.burst("at", count: 2, at: Self.salzburg, day: "2024-08-12", country: "AT", town: "Salzburg")
        let asks = Passport(count: TravelCount.make(Self.input([], loose: day)))
        #expect(!asks.isEmpty && asks.asked.map(\.code) == ["AT"] && asks.pages == [.overview, .stamps(0)] && asks.overview().tripCount == 0)
        let yes = Passport(count: TravelCount.make(Self.input([], loose: day, yes: ["AT"])))
        #expect(!yes.isEmpty && yes.countries.map(\.code) == ["AT"] && yes.overview().days == 0)
        let no = Passport(count: TravelCount.make(Self.input([], loose: day, no: ["AT"])))
        #expect(!no.isEmpty && no.declined.map(\.code) == ["AT"], "a no can be taken back")
        #expect(Passport(count: TravelCount.make(Self.input([]))).isEmpty)
        for passport in [asks, yes, no] {
            let next = PassportMoment.next(passport, stamped: nil, celebrated: false, today: LocalDay(year: 2024, month: 8, day: 20))
            #expect(next.moment == nil && next.stamped == nil)
        }
    }

    /// One trip ends on 5 June, the next begins that evening: five days on the way, not six; each trip keeps its own three.
    @Test func aDayOfTwoTripsIsOneDay() {
        let one = MapFixture.burst("a1", count: 6, at: Open.copenhagen, day: "2024-06-03", country: "DK", town: "Kopenhagen")
            + MapFixture.burst("a2", count: 6, at: Open.copenhagen, day: "2024-06-05", hour: 8, country: "DK", town: "Kopenhagen")
        let two = MapFixture.burst("b1", count: 6, at: Self.vienna, day: "2024-06-05", hour: 20, country: "AT", town: "Wien")
            + MapFixture.burst("b2", count: 6, at: Self.vienna, day: "2024-06-07", country: "AT", town: "Wien")
        let passport = Passport(count: TravelCount.make(Self.input([("a", one), ("b", two)])))
        #expect(passport.overview().days == 5 && passport.overview(year: 2024).days == 5 && passport.count.trips.map(\.days) == [3, 3])
    }

    /// Off from Munich on the evening of 31 October, then Tokyo: map and film said "November 2024", card and passport "Oktober – November 2024".
    @Test func theFilmSaysTheMonthsOfTheCard() throws {
        let photos = MapFixture.burst("muc", count: 4, at: MapFixture.at(48.1374, 11.5755), day: "2024-10-31", hour: 17, country: "DE", town: "München",
                                      timeZone: "Europe/Berlin")
            + MapFixture.burst("tyo", count: 30, at: Self.tokyo, day: "2024-11-02", hour: 2, minutes: 480, country: "JP", town: "Tokio",
                               timeZone: "Asia/Tokyo")
        let given = Self.input([("jp", photos)]), count = TravelCount.make(given)
        let map = MapSummary.build(MapInput(facts: given.facts, trips: given.trips, detectedHome: given.detectedHome, calendar: MapFixture.calendar,
                                            now: given.now, count: count))
        let trip = try #require(map.trips.first), counted = try #require(count.trips.first), german = Locale(identifier: "de_DE")
        #expect(TripTime.words(of: trip.geometry, locale: german) == "Oktober – November 2024")
        #expect(TripTime.words(from: counted.firstDay, to: counted.lastDay, title: "", locale: german) == "Oktober – November 2024")
        #expect(TripFigures.differences([TripFigures(map: trip), TripFigures(passport: counted, name: trip.title)]).isEmpty)
        var late = TripFigures(map: trip)
        late.when = "November 2024"
        let found = TripFigures.differences([TripFigures(map: trip), late])
        #expect(found.map(\.what) == [.when] && !found.map(\.description).joined().contains("2024"), "a report says no time")
    }
}
