import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Days with photos in two towns the user lives or lived in, after a move and beside a commute: the evening tells where they were at home
/// (reviews of 30.12.2026, A249). Each life has its mirror here: the same days with home at the other end.
@Suite("Two towns on one day: at home where the day ends (A249)")
struct HomeWithTwoTownsADayTests {
    private static let munich = GeoCoordinate(latitude: 48.137, longitude: 11.575)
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

    /// The evening begins at five by the sun, whatever country the calendar is in.
    @Test func theEveningFollowsTheSun() {
        let newYork = GeoCoordinate(latitude: 40.71, longitude: -74.01), tokyo = GeoCoordinate(latitude: 35.68, longitude: 139.69)
        func at(_ hour: Double) -> Date { Date(timeIntervalSince1970: 1_700_006_400 + hour * 3_600) } // from midnight UTC on 15 November 2023
        for (place, noon) in [(newYork, 16.93), (tokyo, 2.69), (Self.munich, 11.23)] {
            #expect(!PlacesPassed.isEvening(at(noon), at: place) && !PlacesPassed.isEvening(at(noon + 4.9), at: place))
            #expect(PlacesPassed.isEvening(at(noon + 5.1), at: place) && PlacesPassed.isEvening(at(noon + 11.9), at: place))
            #expect(!PlacesPassed.isEvening(at(noon + 12.1), at: place))
        }
        #expect(PlacesPassed.isEvening(Date(timeIntervalSinceReferenceDate: -5 * 3_600), at: GeoCoordinate(latitude: 0, longitude: 0)))
    }
}
