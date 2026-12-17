import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Fuchs 16.12.2026, E30-69 (2): two places far apart stay one trip „solange höchstens drei Tage ohne Foto dazwischen
/// liegen und nichts zeigt, dass man zu Hause war“. The app measured the pause in hours (72 between the last photo at
/// the one place and the first at the next), so whether two days without a photo split a trip depended on the hour of
/// those two photos (Z290: the Test thread's six cases A–F, WorldExportTests on main 460187b5, same places and times).
@Suite("Trips: days without a photo between two places far apart (E30-69, Z290)")
struct TripPhotoFreeDaysTests {
    /// The Test thread's world: home, and two places 1,500 km from home and from each other; home is not on the way
    /// between them (`wentHomeUnseen`), and they are too far apart for one stay far away (`maxGapFarAway`).
    static let home = GeoCoordinate(latitude: 20, longitude: 10)
    static let first = GeoCoordinate(latitude: 30, longitude: 20)
    static let second = GeoCoordinate(latitude: 40, longitude: 30)

    /// Daily life at home (a photo at noon), the first place on 31 December 2024 (four photos from 10:00) and once
    /// more at `last`, then the second place from `next` on and four photos a day on the five days after it, and
    /// `atHome` photos at home in between. Times in UTC.
    static func library(last: String, next: String, atHome: [String] = [])
        -> (assets: [AssetSnapshot], first: [AssetID], second: [AssetID]) {
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2024-10-01", to: "2025-02-28", at: home, perDay: 1, skipping: [("2024-12-31", "2025-01-12")])
        var first = lib.daily(from: "2024-12-31", to: "2024-12-31", at: Self.first, perDay: 4, hour: 10)
        first.append(lib.photo(at: Fixture.date(last), Self.first))
        var second = [lib.photo(at: Fixture.date(next), Self.second)]
        let day = Fixture.calendar.startOfDay(for: Fixture.date(next))
        for offset in 1...5 {
            for photo in 0..<4 {
                let date = Fixture.calendar.date(byAdding: .minute, value: offset * 1_440 + 600 + photo * 37, to: day)!
                second.append(lib.photo(at: date, Self.second))
            }
        }
        for date in atHome { _ = lib.photo(at: Fixture.date(date), home) }
        return (lib.assets, first, second)
    }

    static func trips(_ assets: [AssetSnapshot], touching ids: [AssetID], calendar: Calendar = Fixture.calendar) -> [Set<AssetID>] {
        let wanted = Set(ids)
        return TripDetector(calendar: calendar).detect(in: assets).map { Set($0.geotaggedAssetIDs) }
            .filter { !$0.isDisjoint(with: wanted) }
    }

    /// The last photo at the first place, the first at the second, and whether they are one trip: up to three days
    /// without a photo between them, whatever the hour (A–F, the Test thread's names; B, D and E were two trips).
    @Test(arguments: [
        ("2025-01-01 23:04", "2025-01-04 23:00", true),    // A: two days without a photo, 72 h
        ("2025-01-01 00:04", "2025-01-04 23:00", true),    // B: two days, 95 h
        ("2025-01-01 23:04", "2025-01-04 00:00", true),    // C: two days, 49 h
        ("2025-01-01 23:04", "2025-01-05 23:00", true),    // D: three days, 96 h
        ("2025-01-01 23:04", "2025-01-05 00:00", true),    // E: three days, 73 h
        ("2025-01-01 00:04", "2025-01-03 23:00", true),    // F: one day, 71 h
        ("2025-01-01 23:04", "2025-01-06 00:00", false),   // four days, 97 h
        ("2025-01-01 00:04", "2025-01-06 23:59", false),   // four days, 144 h
    ])
    func twoPlacesFarApartAreOneTripUpToThreeDaysWithoutAPhoto(last: String, next: String, oneTrip: Bool) {
        let (assets, first, second) = Self.library(last: last, next: next)
        let expected = oneTrip ? [Set(first + second)] : [Set(first), Set(second)]
        #expect(Self.trips(assets, touching: first + second) == expected)
    }

    /// „… und nichts zeigt, dass man zu Hause war“: a photo at home in between, which the user can have taken on the
    /// way, still makes two trips (B with a photo at home on the second day without one).
    @Test func aPhotoAtHomeBetweenStillMakesTwoTrips() {
        let (assets, first, second) = Self.library(last: "2025-01-01 00:04", next: "2025-01-04 23:00", atHome: ["2025-01-03 12:00"])
        #expect(Self.trips(assets, touching: first + second) == [Set(first), Set(second)])
    }

    /// The same place again after three days without a photo stays a trip of its own, as before: Monday to Thursday at
    /// work 150 km from home, back the next Monday (reference case 7 „Wochenpendeln 9×“, ChatGPT A128-H5-Z207/r1).
    @Test func theSamePlaceAgainAfterAWeekendWithoutAPhotoIsATripOfItsOwn() {
        let work = GeoCoordinate(latitude: 21.35, longitude: 10)
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2024-10-01", to: "2025-02-28", at: Self.home, perDay: 1, skipping: [("2025-01-06", "2025-01-16")])
        let week = lib.daily(from: "2025-01-06", to: "2025-01-09", at: work, perDay: 4, hour: 9)
        let next = lib.daily(from: "2025-01-13", to: "2025-01-16", at: work, perDay: 4, hour: 9)
        #expect(Self.trips(lib.assets, touching: week + next) == [Set(week), Set(next)])
    }

    /// Days count on the clock of the detector's calendar, a day where the clock changes as one day (Z191): in Berlin
    /// the last photo at 00:04 on Saturday 29 March 2025 and the next at 23:00 on Tuesday 1 April are two days without
    /// a photo (Sunday is 23 hours long), 94 hours apart.
    @Test func daysWithoutAPhotoCountOnTheCalendarsClock() throws {
        var berlin = Calendar(identifier: .gregorian)
        berlin.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2025-01-01", to: "2025-05-31", at: Self.home, perDay: 1, skipping: [("2025-03-28", "2025-04-07")])
        var first = lib.daily(from: "2025-03-28", to: "2025-03-28", at: Self.first, perDay: 4, hour: 10)
        first.append(lib.photo(at: Fixture.date("2025-03-28 23:04"), Self.first))   // 00:04 in Berlin
        let second = lib.daily(from: "2025-04-02", to: "2025-04-06", at: Self.second, perDay: 4, hour: 10)
            + [lib.photo(at: Fixture.date("2025-04-01 21:00"), Self.second)]           // 23:00 in Berlin
        #expect(Self.trips(lib.assets, touching: first + second, calendar: berlin) == [Set(first + second)])
    }
}
