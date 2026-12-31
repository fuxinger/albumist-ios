import Foundation
import Testing
@testable import AlbumistCore

/// "Namen vorschlagen" keeps a trip's time in its name (A160 F4, Fuchs 17.12.2026: „Dreimal das gleiche“: with only the
/// year, three trips to one place had one name).
@Suite("Suggested trip name keeps the trip's time")
struct SuggestedTripTitleTests {
    let formatter = DateRangeFormatter(language: .german, timeZone: TimeZone(identifier: "Europe/Berlin")!)

    func range(_ from: String, _ to: String) -> DateInterval {
        let parse = ISO8601DateFormatter()
        return DateInterval(start: parse.date(from: from + "T10:00:00+01:00")!, end: parse.date(from: to + "T18:00:00+01:00")!)
    }

    @Test func theNameGetsTheTripsMonthLikeATripsOwnName() {
        let july = range("2025-07-03", "2025-07-09")
        #expect(UserTitle.suggestedTrip("Mustersee", range: july, formatter: formatter, taken: []) == "Mustersee, Juli 2025")
        let winter = range("2024-12-28", "2025-01-03")
        #expect(UserTitle.suggestedTrip("Mustersee", range: winter, formatter: formatter, taken: []) == "Mustersee, Dezember 2024 – Januar 2025")
        #expect(UserTitle.suggestedTrip("Mustersee", range: nil, formatter: formatter, taken: []) == "Mustersee")
    }

    /// Three trips to one place in one year get three names; two in one month name their days.
    @Test func tripsToOnePlaceGetDifferentNames() {
        let trips = [range("2025-05-01", "2025-05-04"), range("2025-07-03", "2025-07-09"), range("2025-07-20", "2025-07-24")]
        var taken = Set<String>()
        var names: [String] = []
        for trip in trips {
            let name = UserTitle.suggestedTrip("Mustersee", range: trip, formatter: formatter, taken: taken)
            names.append(name)
            taken.insert(AlbumTitle.normalized(name))
        }
        #expect(names == ["Mustersee, Mai 2025", "Mustersee, Juli 2025", "Mustersee, 20.–24. Juli 2025"])
        #expect(Set(names).count == 3)
    }

    /// An album of the same name counts as taken, whatever its case and blanks.
    @Test func anAlbumOfTheSameNameMakesTheDaysShow() {
        let july = range("2025-07-03", "2025-07-09")
        let taken: Set<String> = [AlbumTitle.normalized("  mustersee, juli 2025 ")]
        #expect(UserTitle.suggestedTrip("Mustersee", range: july, formatter: formatter, taken: taken) == "Mustersee, 3.–9. Juli 2025")
    }

    /// Its dates are those of the places it was at, as in the name Albumist gives it: by a clock in Europe a trip that ended in Honolulu on
    /// 31 December was one of December and January (Z836).
    @Test func theNameTellsTheTripsOwnDays() {
        let parse = ISO8601DateFormatter()
        func photo(_ id: String, _ date: String, _ zone: String?) -> AssetFacts {
            let place = zone.map { PlaceComponents(timeZoneIdentifier: $0) }
            let location = zone.map { _ in GeoCoordinate(latitude: 21.31, longitude: -157.86) }
            return AssetFacts(asset: AssetSnapshot(id: AssetID(id), creationDate: parse.date(from: date)!, location: location), place: place,
                              placeSource: zone == nil ? nil : .gpsReverseGeocoded)
        }
        let photos = [photo("a", "2024-12-20T20:00:00Z", "Pacific/Honolulu"), photo("b", "2025-01-01T05:00:00Z", "Pacific/Honolulu"),
                      photo("c", "2025-01-01T06:00:00Z", nil)]
        let facts = Dictionary(uniqueKeysWithValues: photos.map { ($0.id, $0) })
        let berlin = TimeZone(identifier: "Europe/Berlin")!
        let range = DateInterval(start: parse.date(from: "2024-12-20T20:00:00Z")!, end: parse.date(from: "2025-01-01T05:00:00Z")!)
        let own = DateRangeFormatter(language: .german, trip: Set(facts.keys), home: berlin) { facts[$0] }
        #expect(UserTitle.suggestedTrip("Honolulu", range: range, formatter: own, taken: []) == "Honolulu, Dezember 2024")
        // Without a place anywhere the clock at home counts.
        let plain = DateRangeFormatter(language: .german, trip: [AssetID("c")], home: berlin) { facts[$0] }
        #expect(plain.timeZone == berlin && plain.endTimeZone == nil)
    }
}
