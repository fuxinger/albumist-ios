import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// "Seit wann wohnst du dort?" proposes the first move to the place, also after a time elsewhere and back (Fuchs
/// 16.12.2026, E30-77), and visits before a move do not start the stay. Sollwerte: ChatGPT's reference A154 (research
/// repository, branch `chatgpt/a154-zuhause-seit-20261216` @1668643, `handoffs/chatgpt-20261216-A154-ZUHAUSE-SEIT-r1.md`):
/// January 2024 in all 28 H5 worlds, June 2022 in the G4 world `move`, January 2022 in `temporary-364` and
/// `temporary-366` (E30-77), July 2024 in the four worlds of a move on 1 July 2024 (§3).
@Suite("Seit wann: the first move to the place (E30-77, A154)")
struct HomeStayStartTests {
    static let paris = GeoCoordinate(latitude: 48.8566, longitude: 2.3522)
    static let berlin = GeoCoordinate(latitude: 52.5200, longitude: 13.4050)
    static let hamburg = GeoCoordinate(latitude: 53.5511, longitude: 9.9937)
    let detector = TripDetector(calendar: Fixture.calendar)
    let now = Fixture.date("2026-11-16")

    func start(_ assets: [AssetSnapshot], _ center: GeoCoordinate) -> Date? {
        HomeCandidates.stayStart(near: center, assets: assets, calendar: Fixture.calendar)
    }

    func picking(_ center: GeoCoordinate, from since: Date?) -> HomeSettings {
        HomeSettings().choosing(HomePlace(center: center, components: nil), from: since, date: now)
    }

    func onTrips(_ analysis: TripAnalysis) -> Set<AssetID> { Set(analysis.trips.flatMap(\.geotaggedAssetIDs)) }

    /// Home photographed on few days and holidays between them, or a busy month of trips right after the first photos
    /// at home (H5, Z223): the stay starts on the first day at home. Before, the holidays ended it, in October or
    /// November (the first days after the last holidays) or in February and March.
    @Test(arguments: H5World.all)
    func rareHomePhotosAndHolidaysStartTheStayOnTheFirstDayAtHome(world: H5World) {
        #expect(start(world.library().assets, Fixture.Places.munichHome) == Fixture.date("2024-01-01"))
    }

    /// With the proposed date, „Stimmt“ makes every holiday of the H5 grid a trip and no photo at home, however rarely
    /// home is photographed (Z223; without a home of the user's, the analysis misses the holidays in some of them).
    @Test(arguments: H5World.grid)
    func withTheProposedDateEveryHolidayOfTheGridIsATrip(world: H5World) throws {
        let library = world.library()
        let since = try #require(start(library.assets, Fixture.Places.munichHome))
        let analysis = detector.analyse(in: library.assets, home: picking(Fixture.Places.munichHome, from: since))
        #expect(onTrips(analysis) == library.away)
        #expect(onTrips(analysis).isDisjoint(with: library.atHome))
        #expect(analysis.trips.count == world.starts.count)
    }

    /// The G4 worlds (`generator_g4_residence.py`): a photo on the first day, every 28th day and the last day of each
    /// stay, 18:00 UTC, or one every day. A move on 1 June 2022 starts the stay then; a year away and back (364 or 366
    /// days) keeps the first move in January 2022 (E30-77). Confirming it changes no trip: the analysis counts the year
    /// away as time away anyway.
    @Test(arguments: G4World.allCases, [28, 1])
    func aMoveStartsTheStayAYearAwayDoesNot(world: G4World, every: Int) throws {
        let assets = world.library(every: every)
        let since = try #require(start(assets, world.home))
        #expect(since == Fixture.date(world == .move ? "2022-06-01" : "2022-01-01"))
        let picked = detector.analyse(in: assets, home: picking(world.home, from: since))
        #expect(picked.trips.map(\.allAssetIDs) == detector.analyse(in: assets).trips.map(\.allAssetIDs))
    }

    /// A move from Munich to Berlin on 1 July 2024 (A154 §3), home photographed every day, week or two weeks: stays of
    /// four days in Berlin before the move do not pull the date back (early), stays there in the first months after it
    /// with a trip to Rome between them do not push it past the first of them (late).
    @Test(arguments: MoveWorld.allCases, [1, 7, 14])
    func visitsBeforeAMoveAndTripsAfterItKeepTheMonthOfTheMove(world: MoveWorld, every: Int) {
        let assets = world.library(every: every)
        #expect(start(assets, Self.berlin) == Fixture.date(world.isEarly ? "2024-07-01" : "2024-07-10"))
    }

    /// With the proposed date the trips around a move are the analysis' own (before the date it decides): the trip to
    /// Rome between the stays in Berlin (late-2) stays a trip, the first weeks in Berlin are none (late-1). The visits of
    /// four days to Berlin before the move should be trips from Munich (A154 §3: early-1 one, early-2 two); the analysis
    /// misses them when Munich is photographed every two weeks, and the second visit of early-2 always (Befund Z283, with
    /// or without the date).
    @Test(arguments: MoveWorld.allCases, [1, 7, 14])
    func tripsAroundAMoveAreTheAnalysisOwn(world: MoveWorld, every: Int) throws {
        let assets = world.library(every: every)
        let since = try #require(start(assets, Self.berlin))
        let picked = detector.analyse(in: assets, home: picking(Self.berlin, from: since))
        #expect(picked.trips.map(\.allAssetIDs) == detector.analyse(in: assets).trips.map(\.allAssetIDs))
        let soll = [MoveWorld.early1: 1, .early2: 2, .late1: 0, .late2: 1][world] ?? 0
        if world == .early2 || world == .early1 && every == 14 {
            withKnownIssue("Z283: visits to the new town before a move are not all trips") { #expect(picked.trips.count == soll) }
        } else {
            #expect(picked.trips.count == soll)
        }
    }

    /// Fewer than every three weeks a photo in the old town: the days between are not counted as days there, and a
    /// visit to the new town before the move is proposed as the start (Befund Z281; the user sees and changes the
    /// month; before, already with a photo every two weeks).
    @Test(arguments: [MoveWorld.early1, .early2])
    func aVisitBeforeAMoveWithAPhotoInTheOldTownEveryFourWeeks(world: MoveWorld) {
        withKnownIssue("Z281: an old town photographed less often than every three weeks") {
            #expect(start(world.library(every: 28), Self.berlin) == Fixture.date("2024-07-01"))
        }
    }
}

// MARK: - What does not reach back

extension HomeStayStartTests {
    /// A semester or a summer in the new town while living in the old one, back there for months, then the move: the
    /// stay starts at the move. The time in the old town after the semester stays everyday life.
    @Test(arguments: [NewTownStay(name: "semester", from: "2023-03-01", to: "2023-07-31", move: "2024-06-01"),
                      NewTownStay(name: "summer", from: "2023-07-01", to: "2023-08-15", move: "2024-05-01")])
    func aStayInTheNewTownWhileLivingInTheOldOneDoesNotStartIt(stay: NewTownStay) throws {
        var lib = LibraryBuilder()
        let day = 86_400.0
        lib.daily(from: "2019-01-01", to: LifePatterns.ymd(Fixture.date(stay.from) - day), at: Fixture.Places.munichHome, perDay: 2, hour: 19)
        lib.daily(from: stay.from, to: stay.to, at: Self.berlin, perDay: 2, hour: 19)
        let backHome = lib.daily(from: LifePatterns.ymd(Fixture.date(stay.to) + day), to: LifePatterns.ymd(Fixture.date(stay.move) - day),
                                 at: Fixture.Places.munichHome, perDay: 2, hour: 19)
        lib.daily(from: stay.move, to: "2024-12-31", at: Self.berlin, perDay: 2, hour: 19)
        let since = try #require(start(lib.assets, Self.berlin))
        #expect(since == Fixture.date(stay.move))
        #expect(onTrips(detector.analyse(in: lib.assets, home: picking(Self.berlin, from: since))).isDisjoint(with: backHome))
    }

    /// The first photos are a visit of four days in the new town, then eight months in the old one: the stay starts
    /// at the move, not with the visit.
    @Test func aVisitAsTheFirstPhotosDoesNotStartTheStay() {
        var lib = LibraryBuilder()
        lib.daily(from: "2023-01-01", to: "2023-01-04", at: Self.berlin, perDay: 3, hour: 12)
        lib.daily(from: "2023-01-05", to: "2023-08-31", at: Fixture.Places.munichHome, perDay: 2, hour: 19)
        lib.daily(from: "2023-09-01", to: "2024-12-31", at: Self.berlin, perDay: 2, hour: 19)
        #expect(start(lib.assets, Self.berlin) == Fixture.date("2023-09-01"))
    }

    /// Hamburg, three years in Munich, ten months in Berlin, back to Munich: the first move to Munich (E30-77).
    @Test func aStayOfYearsBeforeTenMonthsAwayIsTheFirstMove() {
        var lib = LibraryBuilder()
        lib.daily(from: "2016-01-01", to: "2017-12-31", at: Self.hamburg, perDay: 2, hour: 19)
        lib.daily(from: "2018-01-01", to: "2020-12-31", at: Fixture.Places.munichHome, perDay: 2, hour: 19)
        lib.daily(from: "2021-01-01", to: "2021-10-31", at: Self.berlin, perDay: 2, hour: 19)
        lib.daily(from: "2021-11-01", to: "2024-12-31", at: Fixture.Places.munichHome, perDay: 2, hour: 19)
        #expect(start(lib.assets, Fixture.Places.munichHome) == Fixture.date("2018-01-01"))
    }

    /// Back after six years in Hamburg: more than a year elsewhere is a move, as the analysis counts it
    /// (`HabitualArea.maximumSojourn`), and the stay starts at the return. The first move, in 2015, would make the six
    /// years one trip of 4,384 photos with „Stimmt“.
    @Test func backAfterYearsElsewhereStartsTheStayAtTheReturn() throws {
        var lib = LibraryBuilder()
        lib.daily(from: "2015-01-01", to: "2018-12-31", at: Fixture.Places.munichHome, perDay: 2, hour: 19)
        let hamburg = lib.daily(from: "2019-01-01", to: "2024-12-31", at: Self.hamburg, perDay: 2, hour: 19)
        lib.daily(from: "2025-01-01", to: "2026-11-10", at: Fixture.Places.munichHome, perDay: 2, hour: 19)
        let since = try #require(start(lib.assets, Fixture.Places.munichHome))
        #expect(since == Fixture.date("2025-01-01"))
        #expect(detector.analyse(in: lib.assets, home: picking(Fixture.Places.munichHome, from: since)).trips.isEmpty)
        let fromTheFirstMove = detector.analyse(in: lib.assets, home: picking(Fixture.Places.munichHome, from: Fixture.date("2015-01-01")))
        #expect(fromTheFirstMove.trips.map(\.geotaggedAssetIDs.count) == [hamburg.count])
    }

    /// The bound is the analysis' own (`HabitualArea.maximumSojourn`): 365 days from the first to the last day in
    /// Berlin are a year away, the first move stays, and the analysis makes the year one trip with or without the date;
    /// 366 days are a move, the stay starts at the return, and no trip. Photos at midnight, noon or late in the evening,
    /// counted in UTC or in German time, do not move the bound.
    @Test(arguments: [0, 12, 23], ["UTC", "Europe/Berlin"])
    func aYearAwayEndsWhereTheAnalysisSeesAMove(hour: Int, timeZone: String) throws {
        var calendar = Fixture.calendar
        calendar.timeZone = try #require(TimeZone(identifier: timeZone))
        let detector = TripDetector(calendar: calendar)
        for (lastInBerlin, back, expected, trips) in [("2023-06-01", "2023-06-02", "2021-01-01", 1), ("2023-06-02", "2023-06-03", "2023-06-03", 0)] {
            var lib = LibraryBuilder()
            lib.daily(from: "2021-01-01", to: "2022-05-31", at: Fixture.Places.munichHome, perDay: 2, hour: hour)
            lib.daily(from: "2022-06-01", to: lastInBerlin, at: Self.berlin, perDay: 2, hour: hour)
            lib.daily(from: back, to: "2024-12-31", at: Fixture.Places.munichHome, perDay: 2, hour: hour)
            let since = try #require(HomeCandidates.stayStart(near: Fixture.Places.munichHome, assets: lib.assets, calendar: calendar))
            // The day of the first photo there, in the calendar's time zone.
            #expect(since == calendar.startOfDay(for: Fixture.date(expected).addingTimeInterval(TimeInterval(hour * 3_600))))
            #expect(detector.analyse(in: lib.assets).trips.count == trips)
            #expect(detector.analyse(in: lib.assets, home: picking(Fixture.Places.munichHome, from: since)).trips.count == trips)
        }
    }
}

// MARK: - Worlds

/// A world of ChatGPT's reference H5 (`h5_z223_z228.py`, H5 @8c688aa, and the E30-72 control worlds of
/// `test_h5_e30_72.py`): a photo at home (Munich) on every `every`th day of 2024 at 10:00 UTC, none on the holidays,
/// and holidays of `length` days in Paris from the days `starts` on (day 0 is 1 January 2024), eight photos a day.
struct H5World: Sendable, CustomTestStringConvertible {
    let name: String
    let starts: [Int]
    let length: Int
    let every: Int
    var testDescription: String { name }

    static let grid = [14, 21, 30].flatMap { every in
        (5...10).map { n in H5World(name: "h5-grid-\(every)-\(n)", starts: (0..<n).map { 10 + 330 * $0 / n }, length: 8, every: every) }
    }
    static let all = grid + [
        H5World(name: "h5-two-short", starts: [10, 130], length: 2, every: 30),
        H5World(name: "h5-three-short", starts: [10, 130, 250], length: 2, every: 30),
        H5World(name: "h5-home-response", starts: [10, 80, 150, 220], length: 8, every: 30),
        H5World(name: "h5-four-close", starts: [10, 15, 20, 25], length: 4, every: 1),
        H5World(name: "two-starts-17-days", starts: [10, 27], length: 9, every: 4),
        H5World(name: "two-nine-day-18-home-days", starts: [10, 37], length: 9, every: 4),
        H5World(name: "four-six-day-6-home-days", starts: [10, 22, 34, 46], length: 6, every: 4),
        H5World(name: "four-six-day-8-home-days", starts: [10, 24, 38, 52], length: 6, every: 4),
        H5World(name: "four-six-day-10-home-days", starts: [10, 26, 42, 58], length: 6, every: 4),
        H5World(name: "four-close-confirmed-home", starts: [10, 22, 34, 46], length: 6, every: 4)
    ]

    struct Library {
        let assets: [AssetSnapshot]
        let atHome: Set<AssetID>
        let away: Set<AssetID>
    }

    func library() -> Library {
        func at(_ day: Int, hour: Int) -> Date { Fixture.date("2024-01-01").addingTimeInterval(Double(day * 86_400 + hour * 3_600)) }
        let holidays = Set(starts.flatMap { $0..<($0 + length) })
        var lib = LibraryBuilder()
        var atHome = Set<AssetID>(), away = Set<AssetID>()
        for day in stride(from: 0, through: 365, by: every) where !holidays.contains(day) {
            atHome.insert(lib.photo(at: at(day, hour: 10), Fixture.Places.munichHome))
        }
        for day in holidays.sorted() { for hour in 10..<18 { away.insert(lib.photo(at: at(day, hour: hour), HomeStayStartTests.paris)) } }
        return Library(assets: lib.assets, atHome: atHome, away: away)
    }
}

/// A stay in the new town while the user still lives in the old one, from `from` to `to`, back in the old town until
/// the day before `move`.
struct NewTownStay: Sendable, CustomTestStringConvertible {
    let name: String
    let from: String
    let to: String
    let move: String
    var testDescription: String { name }
}

/// The G4 worlds of `generator_g4_residence.py` (A148): Munich region from 1 January 2022, Rome region from 1 June
/// 2022, for good (`move`) or for 364 or 366 days and back.
enum G4World: String, CaseIterable, Sendable {
    case move, temporary364, temporary366
    static let old = GeoCoordinate(latitude: 48.0, longitude: 11.0)
    static let new = GeoCoordinate(latitude: 41.0, longitude: 12.0)

    var home: GeoCoordinate { self == .move ? Self.new : Self.old }

    /// A photo at 18:00 UTC on the first day of each stay, every `every`th day from it and on its last day.
    func library(every: Int) -> [AssetSnapshot] {
        let day: TimeInterval = 86_400, change = Fixture.date("2022-06-01"), end = Fixture.date("2024-12-31")
        var stays = [(Fixture.date("2022-01-01"), change.addingTimeInterval(-day), Self.old)]
        switch self {
        case .move: stays.append((change, end, Self.new))
        case .temporary364, .temporary366:
            let back = change.addingTimeInterval((self == .temporary364 ? 364 : 366) * day)
            stays += [(change, back.addingTimeInterval(-day), Self.new), (back, end, Self.old)]
        }
        var lib = LibraryBuilder()
        for (first, last, place) in stays {
            let days = Set(stride(from: first, through: last, by: Double(every) * day)).union([last])
            for date in days.sorted() { _ = lib.photo(at: date.addingTimeInterval(18 * 3_600), place) }
        }
        return lib.assets
    }
}

/// The worlds of A154 §3: a move from Munich to Berlin on 1 July 2024, photos at home every `every`th day at 19:00,
/// and stays of four days (twelve photos) in Berlin before the move (early) or in its first months, with a stay in
/// Rome between them (late); after the late stays the photos at home go on from September or October.
enum MoveWorld: String, CaseIterable, Sendable {
    case early1, early2, late1, late2
    var isEarly: Bool { self == .early1 || self == .early2 }

    func library(every: Int) -> [AssetSnapshot] {
        var lib = LibraryBuilder()
        var stays: [(String, GeoCoordinate)] {
            switch self {
            case .early1: [("2024-03-10", HomeStayStartTests.berlin)]
            case .early2: [("2024-02-10", HomeStayStartTests.berlin), ("2024-05-10", HomeStayStartTests.berlin)]
            case .late1: [("2024-07-10", HomeStayStartTests.berlin)]
            case .late2: [("2024-07-10", HomeStayStartTests.berlin), ("2024-08-15", Fixture.Places.rome), ("2024-09-10", HomeStayStartTests.berlin)]
            }
        }
        var skipping: [(String, String)] = []
        for (first, place) in stays {
            let last = LifePatterns.ymd(LifePatterns.day(first, plus: 3))
            lib.daily(from: first, to: last, at: place, perDay: 3, hour: 10)
            skipping.append((first, last))
        }
        lib.daily(from: "2024-01-01", to: "2024-06-30", at: Fixture.Places.munichHome, perDay: 2, everyNthDay: every, hour: 19, skipping: skipping)
        let after = [MoveWorld.early1: "2024-07-01", .early2: "2024-07-01", .late1: "2024-09-01", .late2: "2024-10-01"][self] ?? "2024-07-01"
        lib.daily(from: after, to: "2024-12-31", at: HomeStayStartTests.berlin, perDay: 2, everyNthDay: every, hour: 19)
        return lib.assets
    }
}
