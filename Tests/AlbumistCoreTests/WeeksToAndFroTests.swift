import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Whoever goes to and fro between two places nearly every week is at home where they are at the weekends (A249): the weeks at work elsewhere
/// are trips with the question „Bist du hier öfter?“ (E30-72), and whoever moved and still works in the old town is at home at the new one.
@Suite("Weeks to and fro between two places (A249)")
struct WeeksToAndFroTests {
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
    @discardableResult
    private func commute(_ lib: inout LibraryBuilder, _ number: Int, _ date: String) -> [AssetID] {
        let works = number % 7 < 5
        return lib.daily(from: date, to: date, at: works ? Self.berlin : Self.munich, perDay: works ? 2 : 3, hour: works ? 19 : 13)
    }

    /// The trips, each with its photos.
    private func trips(_ lib: LibraryBuilder, places: RecurringPlaceAnswers = RecurringPlaceAnswers()) -> [Set<AssetID>] {
        detector.detect(in: lib.assets, places: places).map { Set($0.allAssetIDs) }
    }

    // MARK: Work in another town

    /// Weeks of work in Berlin with every weekend at home: each is a trip, while it goes on and after it ended, however long ago. After more than
    /// a year the user lives in Berlin, too, and none is.
    @Test(arguments: [3, 6, 9, 12, 18, 30, 45, 60], [0, 2, 10, 40])
    func aWeekOfWorkIsATripWithoutTheWeekends(weeks: Int, after: Int) {
        var work: [Set<AssetID>] = []
        let lib = library(days: (weeks + after) * 7) { lib, number, date in
            guard number < weeks * 7 else { return _ = lib.daily(from: date, to: date, at: Self.munich, perDay: 2) }
            let photos = commute(&lib, number, date)
            if number % 7 == 0 { work.append([]) }
            if number % 7 < 5 { work[work.count - 1].formUnion(photos) }
        }
        #expect(trips(lib) == (weeks < 53 ? work : []))
    }

    /// 30 weeks of it with photos in Berlin on 60 of 100 days, and at home on 80 of 100 days of the weekends: home stays home.
    @Test(arguments: [0, 3, 6, 20], [UInt64(1), 2, 3])
    func fewPhotosOnBothSidesAreEnough(after: Int, seed: UInt64) throws {
        var state = seed, atHome = Set<AssetID>()
        func isPhotoDay(_ percent: UInt64) -> Bool {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return (state >> 33) % 100 < percent
        }
        let lib = library(days: (30 + after) * 7) { lib, number, date in
            if number >= 210 { return _ = lib.daily(from: date, to: date, at: Self.munich, perDay: 2) }
            guard isPhotoDay(number % 7 < 5 ? 60 : 80) else { return }
            let photos = commute(&lib, number, date)
            if number % 7 > 4 { atHome.formUnion(photos) }
        }
        let analysis = detector.analyse(in: lib.assets), home = try #require(analysis.detectedHome)
        #expect(analysis.trips.allSatisfy { atHome.isDisjoint(with: $0.allAssetIDs) } && GeoMath.distance(home.center, Self.munich) < 5_000)
    }

    /// Four weeks of holiday in the middle of it, and the Sunday evening in Berlin: the holiday is a trip, no weekend at home is on one, and
    /// home stays Munich.
    @Test(arguments: [5, 7, 26], [2, 6, 8, 20])
    func aLongHolidayMakesNoTripOfTheWeekendsAtHome(before: Int, later: Int) throws {
        var holiday = Set<AssetID>(), atHome = Set<AssetID>()
        let lib = library(days: (before + 4 + later) * 7) { lib, number, date in
            if (before..<before + 4).contains(number / 7) {
                return holiday.formUnion(lib.daily(from: date, to: date, at: Self.palma, perDay: 3, hour: 13))
            }
            let photos = commute(&lib, number, date)
            if number % 7 > 4 { atHome.formUnion(photos) }
            if number % 7 == 6 { lib.daily(from: date, to: date, at: Self.berlin, perDay: 1, hour: 21) }
        }
        let analysis = detector.analyse(in: lib.assets), home = try #require(analysis.detectedHome)
        #expect(analysis.trips.contains { holiday.isSubset(of: $0.allAssetIDs) })
        #expect(analysis.trips.allSatisfy { atHome.isDisjoint(with: $0.allAssetIDs) } && GeoMath.distance(home.center, Self.munich) < 5_000)
    }

    /// While it goes on, holidays between two weekends at home are trips of their own.
    @Test func holidaysDuringItAreTrips() {
        var holidays: [Set<AssetID>] = []
        let lib = library(days: 30 * 7) { lib, number, date in
            let away: (place: GeoCoordinate, first: Int)? = switch number {
            case 77...88: (Self.palma, 77)
            case 147...151: (GeoCoordinate(latitude: 53.55, longitude: 9.99), 147)
            default: nil
            }
            guard let away else { return _ = commute(&lib, number, date) }
            if number == away.first { holidays.append([]) }
            holidays[holidays.count - 1].formUnion(lib.daily(from: date, to: date, at: away.place, perDay: 6))
        }
        let found = trips(lib)
        #expect(found.count == 29 && holidays.allSatisfy(found.contains))
    }

    /// Moved 45 km away, a photo at the office in the old town around noon on two or three days in a row, on all other days at the new home. Not
    /// pinned: with three days the new home takes 35 weeks to become one, until then it is a flat for the weekends (docs/KNOWN_LIMITATIONS.md).
    @Test(arguments: [(2, 14), (2, 26), (2, 45), (3, 45)])
    func officeDaysInTheOldTownMakeNoTripOfTheNewHome(office: Int, weeks: Int) throws {
        let lib = library(days: weeks * 7) { lib, number, date in
            let works = number % 7 < office
            lib.daily(from: date, to: date, at: works ? Self.munich : Self.east(45), perDay: works ? 1 : 2, hour: works ? 11 : 15)
        }
        let analysis = detector.analyse(in: lib.assets), home = try #require(analysis.detectedHome)
        #expect(analysis.trips.isEmpty && GeoMath.distance(home.center, Self.east(45)) < 5_000)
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

    /// Two days at the office in the old town in three weeks of four, and every evening at the new home, for a year and longer.
    @Test(arguments: [14, 26, 52, 53, 80])
    func theDaysAtTheOfficeInTheOldTownAreNoTrips(weeks: Int) {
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
            if number / 7 < weeks { return _ = commute(&lib, number, date) }
            let isVisit = number / 7 == weeks + later && number % 7 > 2
            let photos = lib.daily(from: date, to: date, at: isVisit ? Self.munich : Self.berlin, perDay: 3, hour: 13)
            if isVisit { visit.formUnion(photos) }
        }
        #expect(detector.detect(in: lib.assets).map { Set($0.allAssetIDs) } == [visit])
    }

    /// At work in Berlin from Monday to Friday, on whatever day the library ends: home of today is Munich, where they come back to (E30-83), and
    /// no photo there is on a trip. After five weeks in Berlin without a weekend at home it is Berlin, and the weeks before are none.
    @Test(arguments: [0, 1, 2, 3, 4, 5, 6, 27, 41, 80])
    func theHomeOfTodayStaysUntilTheUserMoved(daysAfter: Int) throws {
        var atHome = Set<AssetID>()
        let lib = library(days: 26 * 7 + daysAfter) { lib, number, date in
            let works = number % 7 < 5 || number >= 26 * 7 && daysAfter > 6
            let photos = lib.daily(from: date, to: date, at: works ? Self.berlin : Self.munich, perDay: 2, hour: works ? 19 : 17)
            if !works { atHome.formUnion(photos) }
        }
        let analysis = detector.analyse(in: lib.assets), home = try #require(analysis.detectedHome), hasMoved = daysAfter > 40
        #expect(GeoMath.distance(home.center, hasMoved ? Self.berlin : Self.munich) < 5_000)
        #expect(analysis.trips.isEmpty == hasMoved && analysis.trips.allSatisfy { atHome.isDisjoint(with: $0.allAssetIDs) })
    }

    /// Four or six weeks at home in the middle of it, around Christmas or on parental leave, and the Sunday evening in Berlin: no photo at home
    /// is on a trip, and home stays home.
    @Test(arguments: [9, 12, 20], [4, 6])
    func aLongBreakAtHomeIsNoTrip(before: Int, off: Int) throws {
        var atHome = Set<AssetID>()
        let lib = library(days: (before + off + 14) * 7) { lib, number, date in
            let works = number % 7 < 5 && !(before..<before + off).contains(number / 7)
            let photos = lib.daily(from: date, to: date, at: works ? Self.berlin : Self.munich, perDay: 2, hour: works ? 19 : 13)
            if !works { atHome.formUnion(photos) }
            let isBack = number % 7 == 6 && !(before - 1..<before + off - 1).contains(number / 7)
            if isBack { lib.daily(from: date, to: date, at: Self.berlin, perDay: 1, hour: 21) }
        }
        let analysis = detector.analyse(in: lib.assets), home = try #require(analysis.detectedHome)
        #expect(analysis.trips.count == before + 14 && analysis.trips.allSatisfy { atHome.isDisjoint(with: $0.allAssetIDs) })
        #expect(GeoMath.distance(home.center, Self.munich) < 5_000)
    }

    /// Worked in Berlin with the weekends at home and moved there for good, with a photo there every ten days only, and every four weeks three
    /// days in Munich with photos each day: home is Berlin, and every visit is a trip but the first, three weeks after the last weekend at home.
    @Test(arguments: [12, 20, 30])
    func fewPhotosAtTheNewHomeAreEnough(weeks: Int) throws {
        var visits: [Set<AssetID>] = []
        let lib = library(days: (weeks + 52) * 7) { lib, number, date in
            let after = number - weeks * 7
            if after < 0 { return _ = commute(&lib, number, date) }
            if after % 28 == 25 { visits.append([]) }
            if after % 28 > 24 {
                visits[visits.count - 1].formUnion(lib.daily(from: date, to: date, at: Self.munich, perDay: 3, hour: 13))
            } else if after % 10 == 0 { lib.daily(from: date, to: date, at: Self.berlin, perDay: 2, hour: 19) }
        }
        let analysis = detector.analyse(in: lib.assets), home = try #require(analysis.detectedHome)
        #expect(GeoMath.distance(home.center, Self.berlin) < 5_000)
        #expect(analysis.trips.map { Set($0.geotaggedAssetIDs) } == Array(visits.dropFirst()))
    }

    // MARK: Visits, and a flat for the weekends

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

    /// The summer at the lake, with a day at home every week for the flowers: each week is a trip.
    @Test(arguments: [6, 8, 13])
    func aSummerAtTheLakeWithADayAtHomeEveryWeek(weeks: Int) {
        let lib = library(days: (weeks + 20) * 7) { lib, number, date in
            let away = number < weeks * 7 && number % 7 != 6
            lib.daily(from: date, to: date, at: away ? Self.lake : Self.munich, perDay: away ? 8 : 2, hour: 13)
        }
        #expect(detector.detect(in: lib.assets).count == weeks)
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
