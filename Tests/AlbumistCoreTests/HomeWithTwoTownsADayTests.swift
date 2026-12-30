import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Days with photos in two towns the user lives or lived in, after a move and beside a commute: the evening tells where they were at home
/// (reviews of 30.12.2026, A249). Each life has its mirror here: the same days with home at the other end.
@Suite("Two towns on one day: at home where the day ends (A249)")
struct HomeWithTwoTownsADayTests {
    private static let munich = GeoCoordinate(latitude: 48.137, longitude: 11.575), berlin = GeoCoordinate(latitude: 52.52, longitude: 13.40)
    private static let nextHome = east(45)
    private let detector = TripDetector(calendar: Fixture.calendar)

    private static func east(_ km: Double) -> GeoCoordinate {
        GeoCoordinate(latitude: munich.latitude, longitude: munich.longitude + km / (111.2 * cos(munich.latitude * .pi / 180)))
    }
    private func day(_ number: Int) -> String { LifePatterns.ymd(LifePatterns.day("2023-01-02", plus: number)) }
    /// A year in Munich, and then every day what `photos` adds.
    private func library(days: Int, _ photos: (inout LibraryBuilder, Int, String) -> Void) -> LibraryBuilder {
        var lib = LibraryBuilder()
        lib.daily(from: "2022-01-01", to: "2023-01-01", at: Self.munich, perDay: 2)
        for number in 0..<days { photos(&lib, number, day(number)) }
        return lib
    }

    /// Moved 45 km, every evening and weekend at the new home, and on two days a week a photo at the office in the old town, or in a city
    /// half way that is within reach of both homes: nothing is a trip. The whole time at the new home was one, for up to a year.
    @Test(arguments: [14, 26, 45], [0.0, 19])
    func theOfficeInTheOldTownAfterAMoveIsNoTrip(weeks: Int, officeAt kilometres: Double) {
        let lib = library(days: weeks * 7) { lib, number, date in
            if number % 7 < 2 { lib.daily(from: date, to: date, at: Self.east(kilometres), perDay: 1, hour: 10) }
            lib.daily(from: date, to: date, at: Self.nextHome, perDay: 2, hour: 19)
        }
        #expect(detector.detect(in: lib.assets).isEmpty)
    }

    /// The mirrored life: at work 57 km away on five days a week, with more photos there, and a photo at home in Munich in the evening, or in
    /// the morning, when the last photo of the day is at work and nobody knows where the evening was. No photo at home is on a trip.
    @Test(arguments: [14, 26, 45], [7, 19])
    func aCommuteWithAPhotoADayAtHomeIsNoMove(weeks: Int, hour: Int) {
        var atHome = Set<AssetID>()
        let lib = library(days: weeks * 7) { lib, number, date in
            if number % 7 < 5 {
                lib.daily(from: date, to: date, at: Self.east(57), perDay: 3, hour: 10)
                atHome.formUnion(lib.daily(from: date, to: date, at: Self.munich, perDay: 1, hour: hour))
            } else if number / 7 % 4 == 3 {
                atHome.formUnion(lib.daily(from: date, to: date, at: Self.munich, perDay: 3, hour: 14))
            }
        }
        #expect(detector.detect(in: lib.assets).allSatisfy { atHome.isDisjoint(with: $0.allAssetIDs) })
    }

    /// Days of a move with a photo in the old flat every morning and three in the new one every evening: none of them is a trip, neither
    /// then nor half a year later.
    @Test(arguments: [3, 7, 14, 20], [45, 180])
    func theDaysOfAMoveWithPhotosInBothFlatsAreNoTrip(moving: Int, days: Int) {
        let lib = library(days: moving + days) { lib, number, date in
            if number < moving { lib.daily(from: date, to: date, at: Self.munich, perDay: 1, hour: 9) }
            lib.daily(from: date, to: date, at: Self.nextHome, perDay: 3, hour: 18)
        }
        #expect(detector.detect(in: lib.assets).isEmpty)
    }

    /// Moved, with photos at the new home every day at noon, and on two evenings a week one photo in the old town, or in a city half way:
    /// an evening out is no night there. The whole time at the new home was one trip.
    @Test(arguments: [14, 26, 45], [(45.0, 0.0), (40.0, 19.0)])
    func twoEveningsAWeekInTheOldTownAfterAMoveAreNoReturn(weeks: Int, place: (home: Double, out: Double)) {
        let lib = library(days: weeks * 7) { lib, number, date in
            lib.daily(from: date, to: date, at: Self.east(place.home), perDay: 2, hour: 12)
            if [4, 5].contains(number % 7) { lib.daily(from: date, to: date, at: Self.east(place.out), perDay: 1, hour: 20) }
        }
        #expect(detector.detect(in: lib.assets).isEmpty)
    }

    /// The mirrored life: at work in Berlin all week, both days of the weekend at home in Munich, and back at the flat on Sunday evening. One
    /// night a week at home is enough: no photo there is on a trip, from the first weeks on, and the weeks at work are trips (E30-72).
    @Test(arguments: [6, 7, 8, 10, 14, 26, 45])
    func weekendsAtHomeWithTheSundayEveningAtTheFlatAreNoTrips(weeks: Int) {
        var atHome = Set<AssetID>()
        let lib = library(days: weeks * 7) { lib, number, date in
            if number % 7 < 5 { lib.daily(from: date, to: date, at: Self.berlin, perDay: 2, hour: 19) } else {
                atHome.formUnion(lib.daily(from: date, to: date, at: Self.munich, perDay: 3, hour: 13))
            }
            if number % 7 == 6 { lib.daily(from: date, to: date, at: Self.berlin, perDay: 1, hour: 21) }
        }
        let trips = detector.detect(in: lib.assets)
        #expect(trips.count == weeks && trips.allSatisfy { atHome.isDisjoint(with: $0.allAssetIDs) })
    }

    /// Late shifts 57 km away: the last photo of the day is at work, a photo at home on some of the mornings and some of the days off. No
    /// photo at home is on a trip.
    @Test(arguments: [(3, 2, 3), (3, 3, 3), (4, 2, 2), (4, 3, 2)])
    func lateShiftsInAnotherTownAreNoMove(shifts: Int, notEvery morning: Int, every dayOff: Int) {
        var atHome = Set<AssetID>()
        let lib = library(days: 45 * 7) { lib, number, date in
            if number % 7 < shifts {
                if number % morning > 0 { atHome.formUnion(lib.daily(from: date, to: date, at: Self.munich, perDay: 1, hour: 9)) }
                lib.daily(from: date, to: date, at: Self.east(57), perDay: 1, hour: 20)
            } else if number % dayOff == 0 {
                atHome.formUnion(lib.daily(from: date, to: date, at: Self.munich, perDay: 2, hour: 14))
            }
        }
        #expect(detector.detect(in: lib.assets).allSatisfy { atHome.isDisjoint(with: $0.allAssetIDs) })
    }

    /// Some days in Berlin, home again on the evening of the last, no photo for a while, and then moved to Berlin: the visit is a trip, no
    /// days of the move.
    @Test(arguments: [3, 5], [5, 10, 16])
    func aVisitBeforeTheMoveIsATrip(stay: Int, later: Int) {
        var visit = Set<AssetID>()
        let lib = library(days: 200) { lib, number, date in
            if number == 0 { lib.daily(from: date, to: date, at: Self.munich, perDay: 1, hour: 7) }
            if number < stay { visit.formUnion(lib.daily(from: date, to: date, at: Self.berlin, perDay: 5, hour: 12)) }
            if number == stay - 1 { lib.daily(from: date, to: date, at: Self.munich, perDay: 1, hour: 21) }
            if number >= stay + later { lib.daily(from: date, to: date, at: Self.berlin, perDay: 2, hour: 18) }
        }
        let trips = detector.detect(in: lib.assets)
        #expect(trips.count == 1 && trips.allSatisfy { visit.isSuperset(of: $0.allAssetIDs) })
    }

    /// Moved, on three days a week at the office in the old town until after five, and the evening at the new home: no trip, whatever
    /// country the phone is in. In India the calendar's day ends in the afternoon of Munich.
    @Test(arguments: ["Europe/Berlin", "Asia/Dubai", "Asia/Kolkata", "America/Los_Angeles"])
    func theEveningIsOneEveningInEveryTimeZone(zone: String) throws {
        let lib = library(days: 182) { lib, number, date in
            if number % 7 < 3 { lib.daily(from: date, to: date, at: Self.munich, perDay: 1, hour: 18) }
            lib.daily(from: date, to: date, at: Self.nextHome, perDay: 2, hour: 21)
        }
        var calendar = Fixture.calendar
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        #expect(TripDetector(calendar: calendar).detect(in: lib.assets).isEmpty)
    }

    /// The evening begins at five by the sun and the night is over at four, whatever country the calendar is in.
    @Test func theNightsFollowTheSun() {
        let newYork = GeoCoordinate(latitude: 40.71, longitude: -74.01), tokyo = GeoCoordinate(latitude: 35.68, longitude: 139.69)
        let midnight = Date(timeIntervalSince1970: 1_700_006_400) // UTC, 15 November 2023
        for (place, noon) in [(newYork, 16.93), (tokyo, 2.69), (Self.munich, 11.23), (GeoCoordinate(latitude: 0, longitude: 0), -400_000 * 24 + 12)] {
            func nights(_ hours: Double...) -> Nights {
                var nights = Nights()
                for hour in hours { nights.add(midnight + (noon + hour) * 3_600, at: place, in: Fixture.calendar) }
                return nights
            }
            #expect(nights(0).evenings.isEmpty && nights(4.9).evenings.isEmpty && nights(12.1).evenings.isEmpty)
            #expect(nights(5.1).evenings.count == 1 && nights(5.1, 11.9).evenings.count == 1 && nights(5.1, 29.1).evenings.count == 2)
            #expect(nights(0, 6).between.isEmpty && nights(8, 15.9).between.isEmpty && nights(0, 72).between.isEmpty)
            #expect(nights(8, 16.1).between.count == 1 && nights(0, 24).between.count == 1 && nights(0, 48).between.count == 1)
        }
    }
}
