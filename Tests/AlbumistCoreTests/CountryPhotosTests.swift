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
}
