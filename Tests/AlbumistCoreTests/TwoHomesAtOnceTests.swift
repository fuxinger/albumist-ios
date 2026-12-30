import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Whoever goes to and fro between two places nearly every week for more than two months has two homes in that time, whether they moved or
/// work away: the photos do not tell which (reviews of 30.12.2026, A249). What is less than that stays a trip.
@Suite("Two homes at once (A249)")
struct TwoHomesAtOnceTests {
    private static let munich = GeoCoordinate(latitude: 48.137, longitude: 11.575), berlin = GeoCoordinate(latitude: 52.52, longitude: 13.40)
    private static let palma = GeoCoordinate(latitude: 39.57, longitude: 2.65), lake = east(80)
    private let detector = TripDetector(calendar: Fixture.calendar)

    private static func east(_ km: Double) -> GeoCoordinate {
        GeoCoordinate(latitude: munich.latitude, longitude: munich.longitude + km / (111.2 * cos(munich.latitude * .pi / 180)))
    }
    private func day(_ number: Int) -> String { LifePatterns.ymd(LifePatterns.day("2023-01-02", plus: number)) }
    /// A year in Munich, and then every day what `photos` adds (the first is a Monday).
    private func library(days: Int, _ photos: (inout LibraryBuilder, Int, String) -> Void) -> LibraryBuilder {
        var lib = LibraryBuilder()
        lib.daily(from: "2022-01-01", to: "2023-01-01", at: Self.munich, perDay: 2)
        for number in 0..<days { photos(&lib, number, day(number)) }
        return lib
    }
    /// Work in Berlin from Monday to Friday, and the weekends at home.
    private func commute(_ lib: inout LibraryBuilder, _ number: Int, _ date: String) {
        let works = number % 7 < 5
        lib.daily(from: date, to: date, at: works ? Self.berlin : Self.munich, perDay: works ? 2 : 3, hour: works ? 19 : 13)
    }

    // MARK: Two homes

    /// More than two months of work in Berlin with every weekend at home are no trips, neither while it goes on nor when it ended, however
    /// long ago. Once they are none, no later photo makes them trips again.
    @Test(arguments: [9, 12, 18, 30, 60], [0, 2, 10, 40])
    func aCommuteOfMoreThanTwoMonthsIsNoTrip(weeks: Int, after: Int) {
        let lib = library(days: (weeks + after) * 7) { lib, number, date in
            if number < weeks * 7 { commute(&lib, number, date) } else { lib.daily(from: date, to: date, at: Self.munich, perDay: 2) }
        }
        #expect(detector.detect(in: lib.assets).isEmpty)
    }

    /// 30 weeks of it with photos in Berlin on 60 of 100 days, and at home on 80 of 100 days of the weekends.
    @Test(arguments: [0, 3, 6, 20], [UInt64(1), 2, 3])
    func aCommuteWithFewPhotosIsNoTrip(after: Int, seed: UInt64) {
        var state = seed
        func isPhotoDay(_ percent: UInt64) -> Bool {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return (state >> 33) % 100 < percent
        }
        let lib = library(days: (30 + after) * 7) { lib, number, date in
            if number >= 210 { return _ = lib.daily(from: date, to: date, at: Self.munich, perDay: 2) }
            if isPhotoDay(number % 7 < 5 ? 60 : 80) { commute(&lib, number, date) }
        }
        #expect(detector.detect(in: lib.assets).isEmpty)
    }

    /// Four weeks of holiday in the middle of it, and the Sunday evening in Berlin: the holiday is the only trip, and home stays Munich.
    @Test(arguments: [5, 7, 26], [2, 6, 8, 20])
    func aLongHolidayMakesNoTripOfTheWeekendsAtHome(before: Int, later: Int) throws {
        guard before + later > 9 else { return } // less than two months: trips
        let lib = library(days: (before + 4 + later) * 7) { lib, number, date in
            if (before..<before + 4).contains(number / 7) { return _ = lib.daily(from: date, to: date, at: Self.palma, perDay: 3, hour: 13) }
            commute(&lib, number, date)
            if number % 7 == 6 { lib.daily(from: date, to: date, at: Self.berlin, perDay: 1, hour: 21) }
        }
        let analysis = detector.analyse(in: lib.assets), home = try #require(analysis.detectedHome)
        #expect(analysis.trips.count == 1 && GeoMath.distance(home.center, Self.munich) < 5_000)
    }

    /// While it goes on, a holiday is a trip, whichever home it starts from, and so is a weekend elsewhere.
    @Test func holidaysFromEitherHomeAreTrips() {
        var holidays: [Set<AssetID>] = []
        let lib = library(days: 30 * 7) { lib, number, date in
            let away: (place: GeoCoordinate, first: Int)? = switch number {
            case 82...93: (Self.palma, 82)
            case 145...151: (GeoCoordinate(latitude: 53.55, longitude: 9.99), 145)
            case 180...181: (GeoCoordinate(latitude: 50.09, longitude: 14.42), 180)
            default: nil
            }
            guard let away else { return commute(&lib, number, date) }
            if number == away.first { holidays.append([]) }
            holidays[holidays.count - 1].formUnion(lib.daily(from: date, to: date, at: away.place, perDay: 6))
        }
        #expect(detector.detect(in: lib.assets).map { Set($0.allAssetIDs) } == holidays)
    }

    /// Moved 45 km away, a photo at the office in the old town around noon on two or three days in a row, on all other days at the new home.
    @Test(arguments: [2, 3], [14, 26, 45])
    func officeDaysInTheOldTownMakeNoTripOfTheNewHome(office: Int, weeks: Int) {
        let lib = library(days: weeks * 7) { lib, number, date in
            let works = number % 7 < office
            lib.daily(from: date, to: date, at: works ? Self.munich : Self.east(45), perDay: works ? 1 : 2, hour: works ? 11 : 15)
        }
        #expect(detector.detect(in: lib.assets).isEmpty)
    }

    /// The same for 14 weeks and some days, and then moved on to Berlin: the first days there are no trip.
    @Test(arguments: [100, 101, 102])
    func theFirstDaysAtTheThirdHomeAreNoTrip(second: Int) {
        let lib = library(days: second + 150) { lib, number, date in
            guard number < second else { return _ = lib.daily(from: date, to: date, at: Self.berlin, perDay: 2, hour: 19) }
            if number % 7 < 2 { lib.daily(from: date, to: date, at: Self.munich, perDay: 1, hour: 10) }
            lib.daily(from: date, to: date, at: Self.east(45), perDay: 2, hour: 19)
        }
        #expect(detector.detect(in: lib.assets).isEmpty)
    }

    /// Two days at the office in the old town in three weeks of four, for a year and longer.
    @Test(arguments: [52, 53, 80])
    func theSecondYearMakesNoTripsOfTheFirst(weeks: Int) {
        let lib = library(days: weeks * 7) { lib, number, date in
            if number % 7 < 2, number / 7 % 4 != 3 { lib.daily(from: date, to: date, at: Self.munich, perDay: 6, hour: 10) }
            lib.daily(from: date, to: date, at: Self.east(45), perDay: 3, hour: 19)
        }
        #expect(detector.detect(in: lib.assets).isEmpty)
    }

    /// Worked in Berlin with the weekends at home, then moved there for good, and a long weekend in Munich weeks later, or a year after the
    /// start: that weekend is the only trip.
    @Test(arguments: [(30, 8), (30, 10), (39, 8), (39, 10), (44, 13)])
    func aVisitAfterTheMoveIsTheOnlyTrip(weeks: Int, later: Int) {
        var visit = Set<AssetID>()
        let lib = library(days: (weeks + later + 27) * 7) { lib, number, date in
            if number / 7 < weeks { return commute(&lib, number, date) }
            let isVisit = number / 7 == weeks + later && number % 7 > 2
            let photos = lib.daily(from: date, to: date, at: isVisit ? Self.munich : Self.berlin, perDay: 3, hour: 13)
            if isVisit { visit.formUnion(photos) }
        }
        #expect(detector.detect(in: lib.assets).map { Set($0.allAssetIDs) } == [visit])
    }

    /// At work in Berlin from Monday to Friday, on whatever day the library ends: home of today is Munich, where they come back to (E30-83).
    /// After five weeks in Berlin without a weekend there it is Berlin.
    @Test(arguments: [0, 1, 2, 3, 4, 5, 6, 27, 41, 80])
    func theHomeOfTodayStaysUntilTheUserMoved(daysAfter: Int) throws {
        let lib = library(days: 26 * 7 + daysAfter) { lib, number, date in
            if number < 26 * 7 || daysAfter < 7 && number % 7 > 4 {
                let works = number % 7 < 5
                lib.daily(from: date, to: date, at: works ? Self.berlin : Self.munich, perDay: 2, hour: works ? 19 : 17)
            } else { lib.daily(from: date, to: date, at: Self.berlin, perDay: 2, hour: 19) }
        }
        let analysis = detector.analyse(in: lib.assets), home = try #require(analysis.detectedHome)
        #expect(GeoMath.distance(home.center, daysAfter < 40 ? Self.munich : Self.berlin) < 5_000)
        #expect(analysis.trips.isEmpty)
    }

    /// Four or six weeks at home in the middle of it, around Christmas or on parental leave: no trip, and home stays home.
    @Test(arguments: [9, 12, 20], [4, 6])
    func aLongBreakAtHomeIsNoTrip(before: Int, off: Int) throws {
        let lib = library(days: (before + off + 14) * 7) { lib, number, date in
            let works = number % 7 < 5 && !(before..<before + off).contains(number / 7)
            lib.daily(from: date, to: date, at: works ? Self.berlin : Self.munich, perDay: 2, hour: works ? 19 : 13)
            let isBack = number % 7 == 6 && !(before - 1..<before + off - 1).contains(number / 7)
            if isBack { lib.daily(from: date, to: date, at: Self.berlin, perDay: 1, hour: 21) }
        }
        let analysis = detector.analyse(in: lib.assets), home = try #require(analysis.detectedHome)
        #expect(analysis.trips.isEmpty && GeoMath.distance(home.center, Self.munich) < 5_000)
    }

    /// Worked in Berlin with the weekends at home and moved there for good, with a photo there every ten days only, and every four weeks three
    /// days in Munich with photos each day: home is Berlin, and every visit is a trip but the first, three weeks after the last weekend at home.
    @Test(arguments: [12, 20, 30])
    func fewPhotosAtTheNewHomeAreEnough(weeks: Int) throws {
        var visits: [Set<AssetID>] = []
        let lib = library(days: (weeks + 52) * 7) { lib, number, date in
            let after = number - weeks * 7
            if after < 0 { return commute(&lib, number, date) }
            if after % 28 == 25 { visits.append([]) }
            if after % 28 > 24 {
                visits[visits.count - 1].formUnion(lib.daily(from: date, to: date, at: Self.munich, perDay: 3, hour: 13))
            } else if after % 10 == 0 { lib.daily(from: date, to: date, at: Self.berlin, perDay: 2, hour: 19) }
        }
        let analysis = detector.analyse(in: lib.assets), home = try #require(analysis.detectedHome)
        #expect(GeoMath.distance(home.center, Self.berlin) < 5_000)
        #expect(analysis.trips.map { Set($0.geotaggedAssetIDs) } == Array(visits.dropFirst()))
    }

    // MARK: What stays a trip

    /// Moved to Berlin, and the first weekends back in Munich: each is a trip, for nearly two months.
    @Test(arguments: [1, 2, 3, 4, 7])
    func theFirstWeekendsInTheOldTownAreTrips(weekends: Int) {
        let lib = library(days: 200) { lib, number, date in
            let away = number % 7 > 4 && number / 7 < weekends
            lib.daily(from: date, to: date, at: away ? Self.munich : Self.berlin, perDay: away ? 5 : 2, hour: 13)
        }
        #expect(detector.detect(in: lib.assets).count == weekends)
    }

    /// Two or three days at the lake every weekend of half a year, at home a photo every day or on two weekdays only: every weekend is a trip
    /// (E30-72). Also if the user was there for five weeks once, or the library begins at the lake (with enough photos at home to tell).
    @Test(arguments: [2, 3], [[0, 1, 2, 3, 4], [1, 2]])
    func aFlatForTheWeekendsIsNoSecondHome(perWeek: Int, atHome: [Int]) {
        for (start, once) in [(-365, 0), (-700, 35)] + (atHome.count > 2 ? [(-2, 0)] : []) {
            var lib = LibraryBuilder()
            for number in start..<26 * 7 {
                let weekday = (number % 7 + 7) % 7, isStay = number < -300 && number >= -300 - once
                let away = isStay || weekday >= 7 - perWeek && (number >= 0 || start == -2)
                guard away || atHome.contains(weekday) else { continue }
                lib.daily(from: day(number), to: day(number), at: away ? Self.lake : Self.munich, perDay: away ? 4 : 2, hour: 13)
            }
            #expect(detector.detect(in: lib.assets).count == (start == -365 ? 26 : 27), "from day \(start), \(once) days there once")
        }
    }

    /// Every weekend from Friday evening to Monday morning at the lake, at home a photo around noon on the other days, on Monday too.
    @Test func weekendsUntilMondayMorningAreTrips() {
        let lib = library(days: 26 * 7) { lib, number, date in
            let weekday = number % 7
            if weekday > 3 { return _ = lib.daily(from: date, to: date, at: Self.lake, perDay: 4, hour: weekday == 4 ? 19 : 14) }
            if weekday == 0, number > 0 { lib.daily(from: date, to: date, at: Self.lake, perDay: 1, hour: 7) }
            lib.daily(from: date, to: date, at: Self.munich, perDay: 2, hour: 12)
        }
        #expect(detector.detect(in: lib.assets).count == 26)
    }

    /// The first photo day of the library was at the parents', and two years later the user looks after them for 14 weekends, or from Monday to
    /// Wednesday: each time is a trip.
    @Test(arguments: [[5, 6], [0, 1, 2]])
    func aPlaceOfOneDayYearsAgoIsNoHome(days: [Int]) {
        let lib = library(days: 98) { lib, number, date in
            if number == 0 { lib.daily(from: "2021-01-04", to: "2021-01-04", at: Self.lake, perDay: 4, hour: 13) }
            let away = days.contains(number % 7)
            lib.daily(from: date, to: date, at: away ? Self.lake : Self.munich, perDay: away ? 4 : 2, hour: 13)
        }
        #expect(detector.detect(in: lib.assets).count == 14)
    }

    /// Moved 45 km, one day a week in the old town, and from the 20th week on ten weekends at a third place: each of them is a trip.
    @Test func theOldTownMakesNoHomeOfAThirdPlace() {
        let lib = library(days: 60 * 7) { lib, number, date in
            let isThird = (20..<30).contains(number / 7) && number % 7 > 4, isOld = number % 7 == 2
            lib.daily(from: date, to: date, at: isThird ? Self.palma : isOld ? Self.munich : Self.east(45), perDay: isThird ? 5 : 2, hour: isOld ? 12 : 19)
        }
        #expect(detector.detect(in: lib.assets).count == 10)
    }

    /// Moved to Berlin, every second weekend from Saturday to Monday in the old town: 13 visits in half a year, each a trip.
    @Test func everySecondWeekendOverMondayIsATripEach() {
        let lib = library(days: 30 * 7) { lib, number, date in
            let away = number < 26 * 7 && [5, 6, 7].contains(number % 14)
            lib.daily(from: date, to: date, at: away ? Self.munich : Self.berlin, perDay: away ? 4 : 2, hour: away ? 13 : 18)
        }
        #expect(detector.detect(in: lib.assets).count == 13)
    }

    /// The school holidays at the lake, with a day at home every week for the flowers: six or eight weeks of trips. A whole summer of three
    /// months is a second home (docs/KNOWN_LIMITATIONS.md).
    @Test(arguments: [(6, 6), (8, 8), (13, 0)])
    func aSummerAtTheLakeWithADayAtHomeEveryWeek(weeks: Int, trips: Int) {
        let lib = library(days: (weeks + 20) * 7) { lib, number, date in
            let away = number < weeks * 7 && number % 7 != 6
            lib.daily(from: date, to: date, at: away ? Self.lake : Self.munich, perDay: away ? 8 : 2, hour: 13)
        }
        #expect(detector.detect(in: lib.assets).count == trips)
    }

    /// „Nein, das sind Reisen“ about the old town (Z219): the days there after the move are trips.
    @Test func theAnswerNoAboutTheOldTownKeepsTheDaysThereTrips() {
        let lib = library(days: 26 * 7) { lib, number, date in
            if number % 7 < 2 { lib.daily(from: date, to: date, at: Self.munich, perDay: 6, hour: 10) }
            lib.daily(from: date, to: date, at: Self.east(45), perDay: 3, hour: 19)
        }
        let no = RecurringPlaceAnswers().answering(false, at: Self.munich, name: nil, date: Date(timeIntervalSince1970: 0))
        #expect(detector.detect(in: lib.assets).isEmpty)
        #expect(detector.detect(in: lib.assets, places: no).count > 40)
    }
}
