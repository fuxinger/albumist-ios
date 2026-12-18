import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Fuchs 16.12.2026, E30-69 (2): two places far apart stay one trip „solange höchstens drei Tage ohne Foto dazwischen
/// liegen und nichts zeigt, dass man zu Hause war“. The app measured the pause in hours (72 between the last photo at
/// the one place and the first at the next), so whether two days without a photo split a trip depended on the hour of
/// those two photos (Z290: the Test thread's six cases A–F, WorldExportTests on main 460187b5, same places and times).
/// Each photo's day is read on the clock of its own place (`TripDetector.solarDay`): here 20° and 30° east, UTC+1 and
/// UTC+2.
@Suite("Trips: days without a photo between two places far apart (E30-69, Z290)")
struct TripPhotoFreeDaysTests {
    /// The Test thread's world: home, and two places 1,500 km from home and from each other; home is not on the way
    /// between them (`wentHomeUnseen`), and they are too far apart for one stay far away (`maxGapFarAway`).
    static let home = GeoCoordinate(latitude: 20, longitude: 10)
    static let first = GeoCoordinate(latitude: 30, longitude: 20)
    static let second = GeoCoordinate(latitude: 40, longitude: 30)

    /// A library and the photos at the first and at the second place.
    struct World {
        let assets: [AssetSnapshot]
        let first: [AssetID]
        let second: [AssetID]
    }

    /// Daily life at home (a photo at noon), the first place on 31 December 2024 (four photos from 10:00) and once
    /// more at `last`, then the second place from `next` on and four photos a day on the five days after it, and
    /// `atHome` photos at home in between. Times in UTC.
    static func library(last: String, next: String, atHome: [String] = [], first firstPlace: GeoCoordinate = first,
                        second secondPlace: GeoCoordinate = second) -> World {
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2024-10-01", to: "2025-02-28", at: home, perDay: 1, skipping: [("2024-12-31", "2025-01-12")])
        var first = lib.daily(from: "2024-12-31", to: "2024-12-31", at: firstPlace, perDay: 4, hour: 10)
        first.append(lib.photo(at: Fixture.date(last), firstPlace))
        var second = [lib.photo(at: Fixture.date(next), secondPlace)]
        let day = Fixture.calendar.startOfDay(for: Fixture.date(next))
        for offset in 1...5 {
            for photo in 0..<4 {
                let date = Fixture.calendar.date(byAdding: .minute, value: offset * 1_440 + 600 + photo * 37, to: day)!
                second.append(lib.photo(at: date, secondPlace))
            }
        }
        for date in atHome { _ = lib.photo(at: Fixture.date(date), home) }
        return World(assets: lib.assets, first: first, second: second)
    }

    static func trips(_ assets: [AssetSnapshot], touching ids: [AssetID], calendar: Calendar = Fixture.calendar) -> [Set<AssetID>] {
        let wanted = Set(ids)
        return TripDetector(calendar: calendar).detect(in: assets).map { Set($0.geotaggedAssetIDs) }
            .filter { !$0.isDisjoint(with: wanted) }
    }

    /// The last photo at the first place, the first at the second, and whether they are one trip: up to three days
    /// without a photo between them on the places' clocks, whatever the hour (A–F, the Test thread's names; B, D and E
    /// were two trips).
    @Test(arguments: [
        ("2025-01-01 23:04", "2025-01-04 23:00", true),    // A: there 2 January 00:04 and 5 January 01:00, two days, 72 h
        ("2025-01-01 00:04", "2025-01-04 23:00", true),    // B: three days, 95 h
        ("2025-01-01 23:04", "2025-01-04 00:00", true),    // C: one day, 49 h
        ("2025-01-01 23:04", "2025-01-05 23:00", true),    // D: three days, 96 h
        ("2025-01-01 23:04", "2025-01-05 00:00", true),    // E: two days, 73 h
        ("2025-01-01 00:04", "2025-01-03 23:00", true),    // F: two days, 71 h
        ("2025-01-01 23:04", "2025-01-06 00:00", true),    // there 2 January 00:04 and 6 January 02:00: three days, 97 h
        ("2025-01-01 22:04", "2025-01-06 00:00", false),   // there 1 January 23:04 and 6 January 02:00: four days, 98 h
        ("2025-01-01 00:04", "2025-01-06 21:00", false),   // four days, 141 h
    ])
    func twoPlacesFarApartAreOneTripUpToThreeDaysWithoutAPhoto(last: String, next: String, oneTrip: Bool) {
        let world = Self.library(last: last, next: next)
        let expected = oneTrip ? [Set(world.first + world.second)] : [Set(world.first), Set(world.second)]
        #expect(Self.trips(world.assets, touching: world.first + world.second) == expected)
    }

    /// „… und nichts zeigt, dass man zu Hause war“: a photo at home in between that the user can have taken on the way
    /// makes two trips, however soon after it the first photo at the second place comes, where only the days keep the
    /// places together (more than 72 hours). B with a photo at home on the second day without one, nine hours before
    /// the second place (on the morning of leaving), and D six hours before it (Fable review of Z290, S1: one trip).
    /// Also soon after the first place (the flight from 1,500 km takes 2.2 hours), after a photo the user cannot have
    /// taken, and just over 72 hours (Fable review of Z290 round 2, K3).
    @Test(arguments: [
        ("2025-01-01 00:04", "2025-01-04 23:00", ["2025-01-03 12:00"]),
        ("2025-01-01 00:04", "2025-01-04 23:00", ["2025-01-04 14:00"]),
        ("2025-01-01 23:04", "2025-01-05 23:00", ["2025-01-05 17:00"]),
        ("2025-01-01 00:04", "2025-01-04 23:00", ["2025-01-01 03:00"]),                       // 2.9 hours after the first place
        ("2025-01-01 00:04", "2025-01-04 23:00", ["2025-01-01 01:00", "2025-01-02 12:00"]),   // first one too soon to be theirs
        ("2025-01-01 23:04", "2025-01-04 23:10", ["2025-01-04 18:10"]),                       // 72 h 6 min, at home 5 h before
    ])
    func aPhotoAtHomeBetweenStillMakesTwoTrips(last: String, next: String, atHome: [String]) {
        let world = Self.library(last: last, next: next, atHome: atHome)
        #expect(Self.trips(world.assets, touching: world.first + world.second) == [Set(world.first), Set(world.second)])
    }

    /// A photo at home three hours before the second place, 2,900 km from home, is none the user can have taken: the
    /// flight takes 3.7 hours (`minimumTravelTime`); nor is one an hour after the first place, 1,500 km from home (2.2
    /// hours). It is someone else's, and the trip goes on.
    @Test(arguments: [
        ("2025-01-01 23:04", "2025-01-05 23:00", "2025-01-05 20:00"),
        ("2025-01-01 00:04", "2025-01-04 23:00", "2025-01-01 01:00"),
    ])
    func aPhotoAtHomeTheUserCannotHaveTakenSplitsNothing(last: String, next: String, atHome: String) {
        let world = Self.library(last: last, next: next, atHome: [atHome])
        #expect(Self.trips(world.assets, touching: world.first + world.second) == [Set(world.first + world.second)])
    }

    /// Up to 72 hours a photo at home counts only when the next photo comes more than `homeInterludeTolerance` after
    /// it, as before E30-69 (Fable review of Z290, S1, „Abgrenzung“): C with a photo at home six hours before the
    /// second place stays one trip. F4 b of the random tests asks for two (BEFUNDE Z294).
    @Test func aPhotoAtHomeSoonBeforeTheSecondPlaceWithinThreeDays() {
        let world = Self.library(last: "2025-01-01 23:04", next: "2025-01-04 00:00", atHome: ["2025-01-03 18:00"])
        withKnownIssue("Z294: within 72 hours a photo at home 10 hours or less before the next place keeps one trip") {
            #expect(Self.trips(world.assets, touching: world.first + world.second) == [Set(world.first), Set(world.second)])
        }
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

    /// Nine weeks Monday to Thursday away from home, no photo at home on the weekends, and the week's last photo at
    /// `lastOfTheWeek` (each week's photos on the trip `place(week)`).
    static func weeks(place: (Int) -> GeoCoordinate, lastOfTheWeek: (Int) -> GeoCoordinate) -> (assets: [AssetSnapshot], weeks: [Set<AssetID>]) {
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2024-05-01", to: "2024-12-31", at: home, perDay: 1, skipping: [("2024-09-01", "2024-11-02")])
        var weeks: [Set<AssetID>] = []
        for week in 0..<9 {
            let monday = Fixture.date("2024-09-02").addingTimeInterval(Double(week) * 7 * 86_400)
            var ids: [AssetID] = []
            for day in 0..<4 {
                for photo in 0..<4 { ids.append(lib.photo(at: monday.addingTimeInterval(Double(day) * 86_400 + Double(9 + photo) * 3_600), place(week))) }
            }
            ids.append(lib.photo(at: monday.addingTimeInterval(3 * 86_400 + 17 * 3_600), lastOfTheWeek(week)))
            weeks.append(Set(ids))
        }
        return (lib.assets, weeks)
    }

    /// Weeks at work 200 km from home stay a trip each when the week's last photo is 35 km from the workplace, and
    /// when the workplace changes every week between two towns 100 or 160 km apart: days count only between places far
    /// from home and far apart, here 72 hours split (Fable review of Z290, M2, and round 2, M5: one trip of nine weeks).
    @Test(arguments: [10.95, 11.6])
    func weeksAtWorkNearbyStayTripsOfTheirOwn(otherLongitude: Double) {
        let work = GeoCoordinate(latitude: 21.8, longitude: 10), nearby = GeoCoordinate(latitude: 21.8, longitude: 10.34)
        let other = GeoCoordinate(latitude: 21.8, longitude: otherLongitude)
        let sideways = Self.weeks(place: { _ in work }, lastOfTheWeek: { _ in nearby })
        #expect(TripDetector(calendar: Fixture.calendar).detect(in: sideways.assets).map { Set($0.geotaggedAssetIDs) } == sideways.weeks)
        let alternating = Self.weeks(place: { $0.isMultiple(of: 2) ? work : other }, lastOfTheWeek: { $0.isMultiple(of: 2) ? work : other })
        #expect(TripDetector(calendar: Fixture.calendar).detect(in: alternating.assets).map { Set($0.geotaggedAssetIDs) } == alternating.weeks)
    }

    /// Long weekends 160 km from home, one in the north and the next in the east (226 km apart), with Monday to
    /// Wednesday at home without a photo between them: six trips. Only places farther from home than `farAwayMeters`
    /// count the days (Fable review of Z290 round 2, M5: one trip of six weekends).
    @Test func longWeekendsNearerHomeStayTripsOfTheirOwn() {
        let north = GeoCoordinate(latitude: 21.44, longitude: 10), east = GeoCoordinate(latitude: 20, longitude: 11.53)
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2024-10-01", to: "2025-03-31", at: Self.home, perDay: 1, skipping: [("2025-01-02", "2025-02-08")])
        var weekends: [Set<AssetID>] = []
        for weekend in 0..<6 {
            let friday = Fixture.date("2025-01-03 09:00").addingTimeInterval(Double(weekend) * 6 * 86_400)
            let place = weekend.isMultiple(of: 2) ? north : east
            weekends.append(Set((0..<12).map { lib.photo(at: friday.addingTimeInterval(Double($0 / 4) * 86_400 + Double($0 % 4) * 7_200), place) }))
        }
        #expect(GeoMath.distance(north, east) > 220_000)
        #expect(TripDetector(calendar: Fixture.calendar).detect(in: lib.assets).map { Set($0.geotaggedAssetIDs) } == weekends)
    }

    /// A photo 160 km from home on the way between two places far away, then three days without a photo: two trips, as
    /// before E30-69. The stop is no place far away, so the hours count from it (Fable review of Z290 round 2, K6: one
    /// trip with the stop).
    @Test(arguments: [("2025-01-11 12:00", "2025-01-15"), ("2025-01-14 12:00", "2025-01-18")])
    func aStopNearerHomeKeepsTwoPlacesFarAwayApart(stop: String, secondFrom: String) {
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2024-10-01", to: "2025-03-31", at: Self.home, perDay: 1, skipping: [("2025-01-07", "2025-01-25")])
        let first = lib.daily(from: "2025-01-08", to: "2025-01-10", at: Self.first, perDay: 4, hour: 10)
        let halt = lib.photo(at: Fixture.date(stop), GeoCoordinate(latitude: 21.44, longitude: 10))
        let second = Set(lib.daily(from: secondFrom, to: "2025-01-22", at: Self.second, perDay: 4, hour: 10))
        let trips = Self.trips(lib.assets, touching: first + Array(second) + [halt])
        #expect(trips.contains(second))
        #expect(!trips.contains { !$0.isDisjoint(with: first) && !$0.isDisjoint(with: second) })
    }

    /// Two places 550 km from home, the last photo at the one on Thursday evening, the next at the other on Tuesday
    /// morning (Friday to Monday without a photo, 111 hours): below 150 km apart (`farApartMeters`) they are one stay far
    /// away (`maxGapFarAway`, 7 days), from 150 km apart the days count, and four split them; three (Friday to Sunday)
    /// do not.
    @Test(arguments: [
        (140_000.0, "2025-01-14 09:00", true), (149_000.0, "2025-01-14 09:00", true), (151_000.0, "2025-01-14 09:00", false),
        (160_000.0, "2025-01-14 09:00", false), (151_000.0, "2025-01-13 09:00", true),
    ])
    func daysCountBetweenPlacesFrom150KilometresApart(apart: Double, next: String, oneTrip: Bool) {
        let a = GeoCoordinate(latitude: 25, longitude: 10)
        let b = GeoCoordinate(latitude: 25, longitude: 10 + apart / (GeoMath.metersPerDegreeLatitude * cos(25 * .pi / 180)))
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2024-10-01", to: "2025-02-28", at: Self.home, perDay: 1, skipping: [("2025-01-06", "2025-01-20")])
        var first = lib.daily(from: "2025-01-06", to: "2025-01-08", at: a, perDay: 4, hour: 9)
        first.append(lib.photo(at: Fixture.date("2025-01-09 18:00"), a, jitterMeters: 0))
        let second = [lib.photo(at: Fixture.date(next), b, jitterMeters: 0)]
            + lib.daily(from: "2025-01-15", to: "2025-01-17", at: b, perDay: 4, hour: 9)
        #expect(GeoMath.distance(a, b) > apart - 1_000 && GeoMath.distance(a, b) < apart + 1_000)
        #expect(Self.trips(lib.assets, touching: first + second) == (oneTrip ? [Set(first + second)] : [Set(first), Set(second)]))
    }
}
