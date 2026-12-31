import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// What the second check of the passport found (22.12.2026): a list and the page it leads to say the same, a disputed area has a name
/// and photos, and VoiceOver hears what a shared picture shows.
@Suite("The passport's lists and what they lead to")
struct PassportListTests {
    typealias Fixture = TravelCountTests
    typealias Places = MapFixture.Places

    private static func passport(_ trips: [(Trip, [AssetFacts])], counted: Set<AlbumistID>? = nil) -> Passport {
        Passport(count: TravelCount.make(Fixture.input(trips, counted: counted)))
    }

    /// „Dieselbe Zahl ist in allen Ansichten gleich“: the list of places says as many photos as the place's page shows, also with a trip
    /// there the user said is none, and with a day out nobody counts (M3).
    @Test func aPlaceHasAsManyPhotosInTheListAsOnItsPage() {
        let again = Fixture.trip("rome-again", ["2022-04-02", "2022-04-03"], at: Places.rome, "IT", "Rom")
        let munich = Fixture.trip("munich", ["2024-05-03", "2024-05-04"], at: Places.munich, "DE", "München")
        let dayOut = MapFixture.burst("day-out", count: 20, at: Places.munich, day: "2024-07-06", country: "DE", town: "München")
        let trips = [Fixture.rome, again, munich, Fixture.porto], facts = trips.flatMap(\.1) + dayOut
        let passport = Self.passport(trips, counted: Set(["rome", "munich", "porto"].map { AlbumistID($0) }))
        let groups = passport.places(photos: CountryPhotos.townCounts(of: facts))
        #expect(groups.map(\.country) == ["IT", "PT", "DE"])
        for group in groups {
            let page = CountryPhotos.collect(countryCode: group.country, facts: facts)
            for place in group.places {
                #expect(place.photos == page.years(of: .place(place.name)).reduce(0) { $0 + $1.photos.count }, "\(place.name)")
                #expect(place.photos == page.places.first { $0.name == place.name }?.count)
            }
        }
        #expect(groups[0].places.map(\.photos) == [32] && groups[2].places.map(\.photos) == [36])
    }

    /// With a year chosen the list is that year's, as the tile „Orte“ counts it, and each place says its photos of that year's trips (Z836).
    @Test func thePlacesOfAYearAreThatYears() {
        let again = Fixture.trip("rome-again", ["2022-04-02", "2022-04-03"], at: Places.rome, "IT", "Rom")
        let trips = [Fixture.rome, again, Fixture.porto], facts = trips.flatMap(\.1)
        let passport = Self.passport(trips), all = CountryPhotos.townCounts(of: facts)
        for year in passport.years {
            let places = passport.places(year: year, photos: all).flatMap(\.places)
            #expect(places.count == passport.overview(year: year).townCount)
            #expect(places.reduce(0) { $0 + $1.photos } == passport.trips(year: year).reduce(0) { $0 + $1.towns.values.reduce(0, +) }, "\(year)")
        }
        #expect(passport.places(year: 2022, photos: all).flatMap(\.places).map(\.photos) == [again.1.count])
        #expect(passport.places(photos: all).flatMap(\.places).first { $0.name == "Rom" }?.photos == again.1.count + Fixture.rome.1.count)
    }

    /// Under a country in the list of one year stand its own towns (A229): of a trip over the border the one there, not the trip's main place
    /// in the other country, and of two trips to one town that town once.
    @Test func aCountryOfAYearNamesItsOwnTowns() throws {
        let photos = MapFixture.burst("alps-at", count: 6, at: MapFixture.at(47.2692, 11.4041), day: "2024-07-01", country: "AT", town: "Innsbruck")
            + MapFixture.burst("alps-it", count: 12, at: MapFixture.at(46.4983, 11.3548), day: "2024-07-02", country: "IT", town: "Bozen")
        let members = MapFixture.members(photos, of: AlbumistID("alps")), alps = (MapFixture.trip(AlbumistID("alps"), members), members)
        let again = Fixture.trip("rome-again", ["2024-04-02", "2024-04-03"], at: Places.rome, "IT", "Rom")
        let passport = Self.passport([alps, again, Fixture.rome, Fixture.lisbon])
        let italy = try #require(passport.country("IT")), austria = try #require(passport.country("AT"))
        #expect(passport.towns(of: italy, year: 2024) == ["Rom", "Bozen"], "the newest trip first")
        #expect(passport.towns(of: austria, year: 2024) == ["Innsbruck"])
        #expect(passport.towns(of: italy, year: 2023).isEmpty)
    }

    /// A place in a disputed area stands under the area's own name, and its page holds its photos (M2).
    @Test func aDisputedAreaHasANameAndPhotos() {
        var (trip, facts) = Fixture.trip("taipei", ["2024-03-09", "2024-03-10"], at: GeoCoordinate(latitude: 25.033, longitude: 121.5654), "JP", "Taipeh")
        for index in facts.indices {
            facts[index].place = PlaceComponents(country: "Taiwan", locality: "Taipeh", timeZoneIdentifier: "Asia/Taipei", disputedArea: "taiwan")
        }
        let passport = Self.passport([(trip, facts), Fixture.rome])
        let group = passport.places(photos: CountryPhotos.townCounts(of: facts)).first { $0.country != "IT" }
        #expect(group?.country == "disputed-taiwan" && group?.places.map(\.photos) == [16])
        #expect(DisputedAreas.area(countryKey: group?.country ?? "")?.name(.german) == "Taiwan")
        #expect(DisputedAreas.area(countryKey: "IT") == nil && DisputedAreas.area(countryKey: "taiwan") == nil)
        let page = CountryPhotos.collect(countryCode: "disputed-taiwan", facts: facts)
        #expect(page.photoCount == 16 && page.places.map(\.name) == ["Taipeh"])
        #expect(passport.countries.map(\.code) == ["IT"], "never a country of the passport")
    }

    /// Over New Year: new is what the year's trips brought, on the overview and in the list, though a stamp says January (M6).
    @Test func newOverNewYearFollowsTheTrip() {
        let austria = LocalDay(year: 2023, month: 12, day: 30), italy = LocalDay(year: 2024, month: 1, day: 2)
        let passport = Passport(count: Self.count([("alps", [("AT", austria), ("IT", italy)])]))
        #expect(passport.overview(year: 2023).newCountryCodes == ["AT", "IT"])
        #expect(passport.country("IT")?.firstDay.year == 2024)
    }

    /// Only a change of planes so far: the map shows it, there the user can count it (K2).
    @Test func aChangeOfPlanesAloneHasItsMap() {
        var count = Self.count([("home", [])])
        count.trips[0].transfers = ["QA"]
        count.gatherCountries()
        let passport = Passport(count: count)
        #expect(passport.openTransfers == ["QA"] && passport.countries.isEmpty)
        #expect(passport.pages == [.overview, .map, .stamps(0)])
    }

    /// Whoever does not see the preview hears what they give away: numbers, countries, months, and neither home nor places (M8, D-37).
    @Test func thePreviewSaysWhatIsShared() {
        let munich = Fixture.trip("munich", ["2024-05-13", "2024-05-14"], at: Places.munich, "DE", "München")
        let passport = Self.passport([Fixture.rome, Fixture.porto, Fixture.lisbon, munich])
        func spoken(_ page: Passport.Page, _ year: Int? = nil, _ words: ProposalWords = .german) -> String {
            passport.spokenShare(page, year: year, words: words)
        }
        #expect(spoken(.overview) == "2 Länder; unterwegs seit 2023; 2 von 195 Ländern der Welt; 1 von 7 Kontinenten; 4 Orte; 4 Reisen; "
                + "erstes Land: Portugal 2023; neuestes Land: Italien 2024")
        #expect(spoken(.overview, 2024) == "Im Jahr 2024: 2 Länder: Portugal, Italien; 3 Reisen; 6 Reisetage; 48 Fotos; neu im Pass: Italien")
        #expect(spoken(.map) == "2 Länder: Italien 2024, Portugal 2023" && spoken(.map, 2023) == "1 Land im Jahr 2023: Portugal 2023")
        #expect(spoken(.stamps(0)) == "Portugal, Juni 2023; Italien, September 2024")
        #expect(spoken(.country("IT")) == "Italien, Land Nummer 2, erster Besuch September 2024")
        #expect(spoken(.country("IT"), nil, .english) == "Italy, country number 2, first visit September 2024")
        #expect(spoken(.overview, nil, .english).hasPrefix("2 countries; travelling since 2023; 2 of the world’s 195 countries; 1 of 7 continents; "))
        for page in passport.pages {
            for year in [nil, 2023, 2024] {
                for word in ["Deutschland", "München", "Rom", "Porto", "Lissabon"] { #expect(!spoken(page, year).contains(word), "\(page) \(word)") }
            }
        }
    }

    private static func count(_ trips: [(String, [(String, LocalDay)])]) -> TravelCount {
        var count = TravelCount()
        for (name, visits) in trips {
            let first = visits.first?.1 ?? LocalDay(year: 2024, month: 5, day: 3), last = visits.last?.1 ?? first
            func visit(_ day: LocalDay) -> TravelCount.Visit {
                let date = MapFixture.calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12))
                return TravelCount.Visit(date: date ?? .distantPast, year: day.year, photos: 9)
            }
            count.trips.append(TravelCount.CountedTrip(
                id: AlbumistID(name), start: visit(first).date, countries: Dictionary(uniqueKeysWithValues: visits.map { ($0.0, visit($0.1)) }), transfers: [],
                countryDays: Dictionary(uniqueKeysWithValues: visits.map { ($0.0, [$0.1]) }), towns: [:], firstDay: first, lastDay: last,
                firstPhoto: visit(first), mainCountry: visits.first?.0, mainPlace: nil, areaName: nil, photoCount: 9))
        }
        count.gatherCountries()
        return count
    }
}
