import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

// MARK: - A home with few photo days (Z223, Z228)

/// Holidays where home has few photo days (Z223), or is photographed only in a few blocks a year (Z228). Such a home lost to the
/// holiday place, or there was none around the holidays, so they were no trips and Albumist did not ask, against „Nie ausblenden,
/// nachfragen“ (Fuchs 15.12.2026, E30-53). Since the one rule about home (A249, `HabitualArea`) a photo now and then all through
/// the year makes a home, and the holidays are away from it.
/// The values are ChatGPT's reference H5 (research repository, `kampagnen/linux/referenz-v1/H5-Z223-Z228.md`).
extension TripShortStaysAwayTests {
    /// Munich photographed in three blocks of three days (two photos a day), and three short visits to Rome in
    /// between, eight photos a day (Z228, reference world z207-2; `[3, 2, 2]` is the pattern of seed 967). Three blocks make no sure
    /// home: none is assumed (Fuchs 28.12.2026, E30-172), so each visit is a trip and nothing is at home, and until „Dein Zuhause?“
    /// is answered the blocks in Munich are trips as well. With the answer Munich is home. In the reference Munich was home without
    /// it, which E30-172 changed.
    @Test(arguments: [[2, 2, 2], [3, 2, 2]])
    func threeShortVisitsWithAHomePhotographedInBlocksAreTrips(romeDays: [Int]) {
        var lib = LibraryBuilder()
        let blocks = [("2023-12-08", "2023-12-10"), ("2024-07-12", "2024-07-14"), ("2024-12-06", "2024-12-08")]
        let atHome = blocks.flatMap { lib.daily(from: $0.0, to: $0.1, at: Places.munich, perDay: 2, hour: 18) }
        for (first, days) in zip(["2024-01-19", "2024-03-15", "2024-06-07"], romeDays) {
            lib.daily(from: first, to: LifePatterns.ymd(LifePatterns.day(first, plus: days - 1)), at: Places.rome, perDay: 8, hour: 9)
        }
        let unanswered = detector.analyse(in: lib.assets)
        #expect(tripsByTown(unanswered) == ["Rom": 3, "München": 3])
        #expect(unanswered.atHome.isEmpty && unanswered.detectedHome == nil)
        let home = HomeSettings(mode: .confirmed, confirmed: HomePlace(center: Places.munich, components: nil), confirmedFrom: Fixture.date("2023-12-08"))
        let analysis = detector.analyse(in: lib.assets, home: home)
        #expect(tripsByTown(analysis) == ["Rom": 3])
        #expect(analysis.trips.map(\.geotaggedAssetIDs.count) == romeDays.map { $0 * 8 })
        #expect(Set(atHome).isSubset(of: analysis.atHome))
    }

    /// ChatGPT's grid of the reference H5 (Z223): a photo at home on every `every`th day of 2024, and `holidays`
    /// holidays of eight days in Paris spread over the year, eight photos a day. Every holiday photo is on a trip,
    /// none in Munich, and Albumist asks about Paris. Nine or ten holidays with a photo at home once a month are too much:
    /// Paris is more of a home then in every count (Fuchs' card of 16.12.2026). Ten a year are to and fro (`HomeRule`), and with
    /// a photo at home every three weeks the detection of before finds none of them.
    @Test(arguments: [14, 21, 30], 5...10)
    func holidaysAtOnePlaceAreTripsHoweverRarelyHomeIsPhotographed(every: Int, holidays: Int) {
        let starts = (0..<holidays).map { 10 + 330 * $0 / holidays }
        let away = Set(starts.flatMap { $0..<($0 + 8) })
        func at(_ day: Int, hour: Int) -> Date { Fixture.date("2024-01-01").addingTimeInterval(Double(day * 86_400 + hour * 3_600)) }
        var lib = LibraryBuilder()
        for day in stride(from: 0, through: 365, by: every) where !away.contains(day) { _ = lib.photo(at: at(day, hour: 10), Places.munich) }
        var inParis = Set<AssetID>()
        for start in starts {
            for day in start..<(start + 8) { for hour in 10..<18 { inParis.insert(lib.photo(at: at(day, hour: hour), Places.paris)) } }
        }
        let analysis = detector.analyse(in: lib.assets)
        withKnownIssue("Z223: Paris has more days around its photo days than home (Fuchs' card 16.12.2026)") {
            #expect(Set(analysis.trips.flatMap(\.geotaggedAssetIDs)) == inParis)
            #expect(Set(tripsByTown(analysis).keys) == ["Paris"])
            #expect(asked(analysis)["Paris"] != nil)
        } when: {
            every == 30 && holidays >= 9 || every == 21 && holidays == 10
        }
    }

    /// What lies next to the holidays (Fable, round 1 on Z223): a stop on the way the day before or after them, a day
    /// trip two days after coming home, a weekend elsewhere before three of them, a town 25 km from the holiday place.
    /// Home is still home: every holiday photo and every photo on the way is on a trip, every home photo at home, and Albumist
    /// asks about Paris. The answer „Nein, das sind Reisen“ keeps them trips.
    @Test(arguments: NextToTheHolidays.allCases)
    func holidaysAreTripsWhateverLiesNextToThem(next: NextToTheHolidays) {
        let (holidays, length) = next.holidays
        let starts = (0..<holidays).map { 10 + 330 * $0 / holidays }
        let (onTheWay, elsewhere) = next.days(around: starts, length: length)
        let away = Set(starts.flatMap { $0..<($0 + length) } + (onTheWay + elsewhere).map(\.day))
        func at(_ day: Int, hour: Int) -> Date { Fixture.date("2024-01-01").addingTimeInterval(Double(day * 86_400 + hour * 3_600)) }
        var lib = LibraryBuilder()
        let homeDays = stride(from: 0, through: 365, by: 14).filter { $0 >= next.homeFrom && !away.contains($0) }
        let atHome = homeDays.map { lib.photo(at: at($0, hour: 10), Places.munich) }
        var onTrips = Set<AssetID>()
        for start in starts {
            for day in start..<(start + length) { for hour in 10..<18 { onTrips.insert(lib.photo(at: at(day, hour: hour), Places.paris)) } }
        }
        for stop in onTheWay { for hour in 10..<13 { onTrips.insert(lib.photo(at: at(stop.day, hour: hour), stop.place)) } }
        for stop in elsewhere { for hour in 10..<13 { _ = lib.photo(at: at(stop.day, hour: hour), stop.place) } }
        let analysis = detector.analyse(in: lib.assets)
        let no = RecurringPlaceAnswers().answering(false, at: Places.paris, name: nil, date: Fixture.date("2024-12-31"))
        #expect(onTrips.isSubset(of: Set(analysis.trips.flatMap(\.geotaggedAssetIDs))))
        #expect(Set(atHome).isSubset(of: analysis.atHome))
        #expect(asked(analysis)["Paris"] != nil)
        #expect(onTrips.isSubset(of: Set(detector.analyse(in: lib.assets, places: no).trips.flatMap(\.geotaggedAssetIDs))))
    }

    /// The world of Z228 over three years (Fable, round 1 on Z223, Befund Z275): Munich photographed in blocks of three
    /// days and two days in Rome, alternating every 120 days. All nine visits are trips; before the one rule about home (A249) six
    /// were at home, without a question, and Rome became home.
    @Test func shortVisitsOverThreeYearsWithAHomePhotographedInBlocksAreAwayFromHome() {
        var lib = LibraryBuilder()
        var atHome: [AssetID] = [], inRome = Set<AssetID>()
        for index in 0..<9 {
            let home = LifePatterns.ymd(LifePatterns.day("2022-01-10", plus: index * 120))
            atHome += lib.daily(from: home, to: LifePatterns.ymd(LifePatterns.day(home, plus: 2)), at: Places.munich, perDay: 2, hour: 10)
            let rome = LifePatterns.ymd(LifePatterns.day("2022-03-10", plus: index * 120))
            inRome.formUnion(lib.daily(from: rome, to: LifePatterns.ymd(LifePatterns.day(rome, plus: 1)), at: Places.rome, perDay: 8, hour: 10))
        }
        let analysis = detector.analyse(in: lib.assets)
        #expect(tripsByTown(analysis) == ["Rom": 9])
        #expect(inRome.isSubset(of: Set(analysis.trips.flatMap(\.geotaggedAssetIDs))))
        #expect(Set(atHome).isDisjoint(with: Set(analysis.trips.flatMap(\.geotaggedAssetIDs))))
    }
}

/// What lies next to the holidays in `holidaysAreTripsWhateverLiesNextToThem`, with the number and length of the
/// holidays (home photographed every 14th day).
enum NextToTheHolidays: String, CaseIterable, Sendable {
    case stopBefore, stopBeforeAndAfter, stopsAroundLongerHolidays, dayTripAfter, weekendsElsewhere, townNextToTheHolidayPlace
    // Fable, round 2 (Befund Z277, right since A249): two days at the stop or the town, a weekend in the same town before each
    // of ten short holidays, two days at a stop before each holiday from the first days of the library on.
    case twoDayStopsBeforeAndAfter, twoDayTownNextToTheHolidayPlace, weekendBeforeEach, twoDayStopsFromTheStartOfTheLibrary

    typealias Places = LifePatterns.Places

    var holidays: (count: Int, length: Int) {
        switch self {
        case .stopBefore, .stopBeforeAndAfter, .twoDayStopsBeforeAndAfter: (6, 10)
        case .stopsAroundLongerHolidays: (6, 12)
        case .dayTripAfter, .weekendsElsewhere, .twoDayStopsFromTheStartOfTheLibrary: (8, 8)
        case .townNextToTheHolidayPlace, .twoDayTownNextToTheHolidayPlace: (6, 8)
        case .weekendBeforeEach: (10, 4)
        }
    }

    /// The first day with a photo at home: the library begins three days before the first holiday.
    var homeFrom: Int { self == .twoDayStopsFromTheStartOfTheLibrary ? 7 : 0 }

    /// The days with three photos next to the holidays from `starts` on: on the way to or from them, or elsewhere.
    func days(around starts: [Int], length: Int) -> (onTheWay: [Stop], elsewhere: [Stop]) {
        let innsbruck = Places.innsbruck
        let nearParis = GeoCoordinate(latitude: Places.paris.latitude + 25_000 / GeoMath.metersPerDegreeLatitude, longitude: Places.paris.longitude)
        switch self {
        case .stopBefore: return (starts.map { Stop(day: $0 - 1, place: innsbruck) }, [])
        case .stopBeforeAndAfter, .stopsAroundLongerHolidays:
            return (starts.flatMap { [Stop(day: $0 - 1, place: innsbruck), Stop(day: $0 + length, place: innsbruck)] }, [])
        case .dayTripAfter: return ([], starts.map { Stop(day: $0 + length + 1, place: Places.garmisch) })
        case .weekendsElsewhere:
            let weekends = [(47, Places.vienna), (129, Places.berlin), (253, Places.hamburg)]
            return ([], weekends.flatMap { first, place in (first..<(first + 3)).map { Stop(day: $0, place: place) } })
        case .townNextToTheHolidayPlace:
            return (starts.flatMap { [Stop(day: $0 - 1, place: nearParis), Stop(day: $0 + length, place: nearParis)] }, [])
        case .twoDayStopsBeforeAndAfter, .twoDayTownNextToTheHolidayPlace:
            let place = self == .twoDayStopsBeforeAndAfter ? innsbruck : nearParis
            return (starts.flatMap { start in [-2, -1, length, length + 1].map { Stop(day: start + $0, place: place) } }, [])
        case .weekendBeforeEach: return ([], starts.flatMap { start in (-6 ... -4).map { Stop(day: start + $0, place: Places.vienna) } })
        case .twoDayStopsFromTheStartOfTheLibrary: return (starts.flatMap { [Stop(day: $0 - 2, place: innsbruck), Stop(day: $0 - 1, place: innsbruck)] }, [])
        }
    }

    struct Stop {
        var day: Int
        var place: GeoCoordinate
    }
}
