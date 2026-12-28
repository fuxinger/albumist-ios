import Foundation
import Testing
@testable import AlbumistCore

@Suite("Country photos (atlas detail)")
struct CountryPhotosTests {
    let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    func photo(_ id: String, _ country: String?, _ city: String?, year: Int?, day: Int = 1, trip: AlbumistID? = nil) -> AssetFacts {
        let date = year.flatMap { utc.date(from: DateComponents(year: $0, month: 6, day: day, hour: 12)) }
        return AssetFacts(
            asset: AssetSnapshot(id: AssetID(id), creationDate: date),
            place: country.map { PlaceComponents(isoCountryCode: $0, country: $0, locality: city) },
            tripID: trip
        )
    }

    /// The passport's country page (E30-109) narrows the photos to a town or to those without one: every photo is in
    /// exactly one part, and the parts are as many as all together. With one part there is nothing to choose.
    @Test func thePhotosCanBeNarrowedToAPlace() {
        let facts = [
            photo("r1", "IT", "Rom", year: 2023, day: 2), photo("r2", "IT", "Rom", year: 2025, day: 5), photo("r3", "IT", "Rom", year: nil),
            photo("v1", "IT", "Venedig", year: 2025, day: 9), photo("o1", "IT", nil, year: 2024, day: 3), photo("x1", "FR", "Paris", year: 2025),
        ]
        let italy = CountryPhotos.collect(countryCode: "IT", facts: facts, calendar: utc)
        #expect(italy.places.map(\.name) == ["Rom", "Venedig"] && italy.places.map(\.count) == [3, 1] && italy.withoutPlace == 1)
        #expect(italy.parts == [.all, .place("Rom"), .place("Venedig"), .withoutPlace])
        #expect(italy.years(of: .all) == italy.years)
        #expect(italy.years(of: .place("Rom")).map(\.year) == [2025, 2023, nil], "2024 has none of Rome and goes")
        #expect(italy.years(of: .withoutPlace).flatMap { $0.photos.map(\.id) } == ["o1"])
        let parted = italy.parts.dropFirst().flatMap { italy.years(of: $0).flatMap { $0.photos.map(\.id) } }
        #expect(parted.count == italy.photoCount && Set(parted) == italy.assetIDs)
        #expect(CountryPhotos.collect(countryCode: "FR", facts: facts, calendar: utc).parts.isEmpty)
    }

    /// New Year's morning in Auckland is still the old year in Germany: the page said 2023 under a stamp of 2024 (Z392 K5). And on an
    /// iPhone with the Buddhist calendar it said 2567.
    @Test(arguments: [Calendar.Identifier.gregorian, .buddhist, .japanese])
    func theYearIsTheOneAtThePlaceLikeTheStamp(identifier: Calendar.Identifier) throws {
        var iPhone = Calendar(identifier: identifier)
        iPhone.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        func photo(_ id: String, _ country: String, zone: String?, _ time: DateComponents) throws -> AssetFacts {
            let date = try #require(utc.date(from: time))
            return AssetFacts(asset: AssetSnapshot(id: AssetID(id), creationDate: date),
                              place: PlaceComponents(isoCountryCode: country, country: country, locality: "Ort"),
                              timeZone: zone.flatMap(TimeZone.init(identifier:)))
        }
        let facts = [
            // 1 January 2024, 08:00 in Auckland; 31 December 2023, 20:00 in New York; and without a zone the iPhone's: 1 January, 00:30.
            try photo("nz", "NZ", zone: "Pacific/Auckland", DateComponents(year: 2023, month: 12, day: 31, hour: 19)),
            try photo("us", "US", zone: "America/New_York", DateComponents(year: 2024, month: 1, day: 1, hour: 1)),
            try photo("de", "DE", zone: nil, DateComponents(year: 2023, month: 12, day: 31, hour: 23, minute: 30)),
        ]
        func years(_ country: String) -> [Int?] { CountryPhotos.collect(countryCode: country, facts: facts, calendar: iPhone).years.map(\.year) }
        #expect(years("NZ") == [2024])
        #expect(years("US") == [2023])
        #expect(years("DE") == [2024])
    }

    @Test func groupsByYearNewestFirstWithPlacesAndTrips() {
        let rome = AlbumistID("rome"), venice = AlbumistID("venice")
        let facts = [
            photo("r1", "IT", "Rom", year: 2023, day: 2, trip: rome),
            photo("r2", "IT", "Rom", year: 2023, day: 5, trip: rome),
            photo("r3", "IT", "Rom", year: 2023, day: 3, trip: rome),
            photo("v1", "IT", "Venedig", year: 2025, day: 9, trip: venice),
            photo("m1", "DE", "München", year: 2025),
            photo("x1", nil, nil, year: 2025),
            photo("n1", "it", "Rom", year: nil),
        ]
        let italy = CountryPhotos.collect(countryCode: "IT", facts: facts, calendar: utc)
        #expect(italy.photoCount == 5)
        #expect(italy.years.map(\.year) == [2025, 2023, nil])
        #expect(italy.years[1].photos.map(\.id) == ["r2", "r3", "r1"])
        #expect(italy.topPlaces == ["Rom", "Venedig"])
        #expect(italy.tripCount == 2)
        #expect(italy.firstVisit == utc.date(from: DateComponents(year: 2023, month: 6, day: 2, hour: 12)))
        #expect(italy.lastVisit == utc.date(from: DateComponents(year: 2025, month: 6, day: 9, hour: 12)))
        #expect(italy.assetIDs == ["r1", "r2", "r3", "v1", "n1"])
        #expect(CountryPhotos.collect(countryCode: "ES", facts: facts, calendar: utc).years.isEmpty)
    }

    /// Photos from the ship off a coast name no country: the passport asks about it, and its question and page show them (E30-174).
    @Test func thePhotosOffItsCoast() {
        let facts = [photo("a", "MC", "Monaco", year: 2024, day: 2), photo("ship", nil, nil, year: 2024, day: 3), photo("other", nil, nil, year: 2024)]
        let monaco = CountryPhotos.collect(countryCode: "MC", facts: facts, offshore: ["ship"], calendar: utc)
        #expect(monaco.photoCount == 2 && monaco.years.flatMap { $0.photos.map(\.id) } == ["ship", "a"] && monaco.withoutPlace == 1)
        #expect(CountryPhotos.collect(countryCode: "MC", facts: facts, calendar: utc).photoCount == 1)
    }
}
