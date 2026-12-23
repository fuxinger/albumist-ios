import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// A trip's words on the start page and on its page (Entwurf A, E30-100): its months and days by the clocks where its photos
/// were taken, and its places as its film counts them (second check 22.12.2026, M1 and M5).
@Suite("Trip words: local time and the film's places")
struct TripTimeTests {
    static let german = Locale(identifier: "de_DE"), english = Locale(identifier: "en_US")

    /// The days a trip's photos give (`FactsByID.tripDays`), taken at `times` in `zone`; the iPhone is on German time.
    static func days(_ zone: String, _ times: [String]) throws -> (first: LocalDay, last: LocalDay) {
        let place = try #require(TimeZone(identifier: zone)), trip = AlbumistID("trip")
        let reader = ISO8601DateFormatter()
        reader.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime]
        reader.timeZone = place
        let facts = times.enumerated().map { index, time in
            AssetFacts(asset: AssetSnapshot(id: AssetID("p\(index)"), creationDate: reader.date(from: time)), tripID: trip, timeZone: place)
        }
        let berlin = try #require(TimeZone(identifier: "Europe/Berlin"))
        let days = try #require(FactsByID(facts, zone: berlin).tripDays[trip])
        return (LocalDay(wallDay: days.lowerBound), LocalDay(wallDay: days.upperBound))
    }

    struct Away: Sendable {
        var title: String, zone: String, start: String, end: String
        var when: String, days: Int
    }

    /// The four trips of the report: by the iPhone's clock New York was "August – September 2025" with 13 days.
    @Test(arguments: [
        Away(title: "New York", zone: "America/New_York", start: "2025-08-20T09:00:00", end: "2025-08-31T20:30:00", when: "August 2025", days: 12),
        Away(title: "Los Angeles 2025", zone: "America/Los_Angeles", start: "2025-06-10T10:00:00", end: "2025-06-30T16:30:00", when: "Juni", days: 21),
        Away(title: "Sydney", zone: "Australia/Sydney", start: "2025-01-01T08:00:00", end: "2025-01-10T18:00:00", when: "Januar 2025", days: 10),
        Away(title: "Rom", zone: "Europe/Rome", start: "2025-08-20T09:00:00", end: "2025-08-31T20:30:00", when: "August 2025", days: 12),
    ])
    func aTripIsWhenItWasThere(_ away: Away) throws {
        let days = try Self.days(away.zone, [away.end, away.start])
        #expect(TripTime.words(from: days.first, to: days.last, title: away.title, locale: Self.german) == away.when)
        #expect(days.first.days(to: days.last) + 1 == away.days, "\(away.title): \(days)")
    }

    @Test func theNameIsNotRepeated() {
        let october = LocalDay(year: 2024, month: 10, day: 12), end = LocalDay(year: 2024, month: 10, day: 16)
        func words(_ title: String, _ first: LocalDay, _ last: LocalDay, _ locale: Locale = Self.german) -> String {
            TripTime.words(from: first, to: last, title: title, locale: locale)
        }
        #expect(words("Kyoto, Oktober 2024", october, end).isEmpty && words("Kyoto, October 2024", october, end, Self.english).isEmpty)
        #expect(words("Roma 2024", october, end) == "Oktober" && words("Roma", october, end) == "Oktober 2024")
        #expect(words("Roma", october, end, Self.english) == "October 2024")
        let september = LocalDay(year: 2024, month: 9, day: 28), january = LocalDay(year: 2025, month: 1, day: 3)
        #expect(words("Roma", september, end) == "September – Oktober 2024" && words("Roma 2024", september, end) == "September – Oktober")
        #expect(words("Roma", october, january) == "Oktober 2024 – Januar 2025")
        #expect(words("Juli–August 2025", LocalDay(year: 2025, month: 7, day: 20), LocalDay(year: 2025, month: 8, day: 2)).isEmpty)
        // Days the wrong way round (never made): the first one alone.
        #expect(words("Roma", end, october) == "Oktober 2024")
    }

    @Test func aWallDayIsTheSameDay() {
        #expect(LocalDay(wallDay: 0) == LocalDay(year: 2001, month: 1, day: 1))
        #expect(LocalDay(wallDay: -1) == LocalDay(year: 2000, month: 12, day: 31))
        #expect(LocalDay(wallDay: LocalTime.day(Date(timeIntervalSince1970: 1_767_225_599))) == LocalDay(year: 2025, month: 12, day: 31))
    }

    /// Photos without a trip, a date or facts give no days; one trip's days do not touch another's.
    @Test func onlyDatedPhotosOfTheTripCount() {
        let zone = TimeZone(secondsFromGMT: 0)!, day = Date(timeIntervalSinceReferenceDate: 86_400 * 100)
        func fact(_ id: String, _ date: Date?, _ trip: String?) -> AssetFacts {
            AssetFacts(asset: AssetSnapshot(id: AssetID(id), creationDate: date), tripID: trip.map { AlbumistID($0) })
        }
        let before = day.addingTimeInterval(-86_400), after = day.addingTimeInterval(86_400 * 3)
        let index = FactsByID([fact("a", day, "one"), fact("b", nil, "one"), fact("c", before, nil), fact("d", after, "one"),
                               fact("e", before, "two"), fact("f", nil, "three")], zone: zone)
        #expect(index.tripDays == [AlbumistID("one"): 100...103, AlbumistID("two"): 99...99])
        #expect(FactsByID().tripDays.isEmpty)
    }

    /// The page's number of places is the film's (M1): over 14 places, where today's film merges them, and with a first or a
    /// last place of screenshots only, which the film leaves out.
    @Test func thePageCountsThePlacesAsTheFilm() {
        /// Places 30 km apart, one a day, so no two of them are one place of the film.
        func apart(_ count: Int) -> [(GeoCoordinate, Int)] {
            var here = FilmJourneyTests.tuscany[0], points: [(GeoCoordinate, Int)] = []
            for day in 0..<count {
                points.append((here, day))
                here = AzimuthalEquidistantProjection(center: here).unproject(x: 30_000 * sin(0.6), y: 30_000 * cos(0.6))
            }
            return points
        }
        for count in [2, 14, 15, 29] {
            let points = apart(count), geometry = PlaybackFixture.geometry(points)
            let facts = points.enumerated().flatMap { FilmJourneyTests.facts("p\($0)", 6, at: $1.0, day: $1.1, trip: geometry.id) }
            #expect(FilmJourney.placeCount(geometry: geometry, ownFacts: facts, choices: 3) == count)
            #expect(TripFilm(geometry: geometry).stations.count <= 14)
        }
        let points = apart(5), geometry = PlaybackFixture.geometry(points)
        for screenshots in [0, 4, 2] {
            let facts = points.enumerated().flatMap {
                FilmJourneyTests.facts("p\($0)", 6, at: $1.0, day: $1.1, trip: geometry.id, screenshots: $0 == screenshots)
            }
            #expect(FilmJourney.placeCount(geometry: geometry, ownFacts: facts, choices: 3) == (screenshots == 2 ? 5 : 4), "\(screenshots)")
        }
        // A road trip round Iceland, 17 places in nine days: the page said 14, the film 16.
        let iceland = PlaybackFixture.geometry([
            (64.1466, -21.9426, 0), (64.2559, -21.1299, 1), (64.3104, -20.3024, 1), (64.3271, -20.1199, 1), (63.6156, -19.9886, 2),
            (63.5321, -19.5114, 2), (63.4186, -19.0060, 2), (64.0161, -16.9721, 3), (64.0784, -16.2306, 3), (64.2539, -15.2082, 4),
            (65.2653, -14.3948, 4), (65.8147, -16.3846, 5), (65.6039, -16.9961, 5), (65.6828, -17.5502, 6), (65.6885, -18.1262, 6),
            (64.5383, -21.9206, 7), (64.0671, -21.9377, 8),
        ].map { (PlaybackFixture.at($0.0, $0.1), $0.2) })
        #expect(FilmJourney.placeCount(geometry: iceland, ownFacts: [], choices: 3) == 16)
    }
}
