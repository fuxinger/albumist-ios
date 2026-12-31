import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// ChatGPT's reference cases for places one goes back to again and again, through the analysis.
/// The independent reference A128-H5-Z207/r1 (research repository 17c8717), by someone with photos
/// at home on every fifth day, for whom the limit of four arrivals a year hid every such holiday
/// until Z207 (Fuchs 15.12.2026, E30-53: „Nie ausblenden, nachfragen“). Each case says how many trips go
/// to its places, how many short stays the album of the place holds instead of a trip each
/// (E30-50), and how often Albumist asks „Bist du hier öfter?“. The reference counts trips; the
/// question from four arrivals within a year on is Fuchs' rule (E30-53). Where Albumist still
/// differs from the reference, the case pins what it does now and keeps the reference as a known
/// issue with its finding.
@Suite("Recurring holidays: reference cases (Z207)")
struct RecurringHolidayReferenceTests {
    /// Days at one of the case's places, from `start` on.
    struct Stay: Sendable {
        var start: String
        var days: Int
        var place = 0
        var perDay = 15
    }

    /// What the analysis gives.
    struct Outcome: Equatable, Sendable, CustomStringConvertible {
        /// Trips to the case's places.
        var trips: Int
        /// Short stays the album of the place holds instead of a trip each (E30-50).
        var inPlaceAlbum = 0
        /// Places Albumist asks „Bist du hier öfter?“ about.
        var questions = 0
        /// Trips anywhere else, such as to the home town.
        var otherTrips = 0

        var description: String { "\(trips) trips, \(inPlaceAlbum) in the album of the place, \(questions) questions, \(otherTrips) other trips" }
    }

    /// Where Albumist still differs from the reference: what it does now, and the finding.
    struct Deviation: Sendable {
        var now: Outcome
        var finding: String
    }

    struct Case: Sendable, CustomTestStringConvertible {
        var name: String
        var places: [GeoCoordinate]
        var stays: [Stay]
        /// „Ja, hier bin ich öfter“ for the first place, with what it is to the user.
        var answer: PersonalPlaceKind?
        var reference: Outcome
        var deviation: Deviation?
        var testDescription: String { name }
    }

    static let home = Fixture.Places.munichHome

    static func at(_ km: Double, _ bearing: Double, from origin: GeoCoordinate = home) -> GeoCoordinate {
        RandomLibraryTests.offset(origin, km: km, bearing: bearing)
    }

    static func day(_ base: String, plus days: Int) -> String {
        RandomLibraryTests.iso(RandomLibraryTests.day(base, plus: days))
    }

    /// Stays of `days` days beginning on `starts`.
    static func same(_ starts: [String], days: [Int], place: Int = 0, perDay: Int = 15) -> [Stay] {
        zip(starts, days).map { Stay(start: $0.0, days: $0.1, place: place, perDay: perDay) }
    }

    /// Stays of `days` days, one every `step` days from `first` on.
    static func every(_ first: String, step: Int, days: [Int], perDay: Int = 15) -> [Stay] {
        days.enumerated().map { Stay(start: day(first, plus: $0.offset * step), days: $0.element, perDay: perDay) }
    }

    /// The library of a case: photos at home on every fifth day from June 2023 to March 2026,
    /// except on the days of its stays.
    static func library(_ stays: [Stay], places: [GeoCoordinate]) -> [AssetSnapshot] {
        var lib = LibraryBuilder()
        let ranges = stays.map { ($0.start, day($0.start, plus: $0.days - 1)) }
        lib.daily(from: "2023-06-01", to: "2026-03-31", at: home, perDay: 3, everyNthDay: 5, hour: 18, skipping: ranges)
        for (stay, range) in zip(stays, ranges) { lib.daily(from: range.0, to: range.1, at: places[stay.place], perDay: stay.perDay, hour: 9) }
        return lib.assets
    }

    /// The whole analysis of `assets`, with the user's answer and home, as in the app.
    static func outcome(of assets: [AssetSnapshot], places: [GeoCoordinate], answers: RecurringPlaceAnswers?,
                        home: HomeSettings? = nil) async throws -> Outcome {
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        let pipeline = AnalysisPipeline(
            store: try AlbumistStore(url: nil), reader: InMemoryLibraryReader(assets: assets),
            analyzer: FakeContentAnalyzer(labels: { _ in [] }, text: { _ in "" }), geocoder: FakeGeocoder(), map: PipelineTests.map,
            conditions: FakeConditions(), settings: settings, calendar: Fixture.calendar, time: ManualTime().source
        )
        if answers != nil || home != nil { try await pipeline.setHomeChange(home: home, places: answers) }
        _ = try await pipeline.run()
        let snapshot = try #require(try await pipeline.latestProposals())
        let questions = try await pipeline.recurringPlaceReport()?.candidates.count ?? 0
        var located: [AssetID: GeoCoordinate] = [:]
        for asset in assets { located[asset.id] = asset.location }
        func atAPlace(_ ids: Set<AssetID>) -> Bool {
            let near = ids.filter { id in located[id].map { point in places.contains { GeoMath.distance($0, point) <= 15_000 } } ?? false }
            return near.count * 2 > ids.count
        }
        let trips = snapshot.proposals.filter { $0.kind == .trip }
        let routine = snapshot.standIns.filter { $0.reason == .routineVisit && atAPlace($0.assetIDs) }
        return Outcome(trips: trips.count { atAPlace($0.assetIDs) }, inPlaceAlbum: routine.count, questions: questions,
                       otherTrips: trips.count { !atAPlace($0.assetIDs) })
    }

    @Test(arguments: cases)
    func theAnalysisMatchesTheReference(_ example: Case) async throws {
        let answers = example.answer.map { kind in
            RecurringPlaceAnswers(places: [PlaceAnswer(id: .stable("z207-answer", example.name), center: example.places[0], oftenHere: true,
                                                       name: nil, answeredAt: Fixture.date("2024-01-01"), kind: kind)])
        }
        let outcome = try await Self.outcome(of: Self.library(example.stays, places: example.places), places: example.places, answers: answers)
        guard let deviation = example.deviation else {
            #expect(outcome == example.reference)
            return
        }
        #expect(outcome == deviation.now)
        withKnownIssue(Comment(rawValue: deviation.finding)) { #expect(outcome == example.reference) }
    }

    /// Case 11: the user confirmed the home they moved to in July 2024, where they take few photos
    /// (one arrival), and visit the old home every 45 days. The answer holds: no photo at the new
    /// home is on a trip. The short visits to the old home are in the album of its town (E30-50),
    /// and Albumist asks about that town.
    @Test func aConfirmedHomeWithOneArrivalAndFewPhotosStaysHome() async throws {
        let newHome = Self.at(300, 0)
        var lib = LibraryBuilder()
        var visits: [(String, String)] = []
        var cursor = "2024-08-10"
        while cursor < "2026-03-25" {
            visits.append((cursor, Self.day(cursor, plus: 1)))
            cursor = Self.day(cursor, plus: 45)
        }
        lib.daily(from: "2023-06-01", to: "2024-06-30", at: Self.home, perDay: 2, hour: 18)
        lib.daily(from: "2024-07-01", to: "2026-03-31", at: newHome, perDay: 3, everyNthDay: 5, hour: 18, skipping: visits)
        for visit in visits { lib.daily(from: visit.0, to: visit.1, at: Self.home, perDay: 6, hour: 10) }
        let settings = HomeSettings(mode: .confirmed, confirmed: HomePlace(center: newHome, components: nil), confirmedFrom: Fixture.date("2024-07-01"),
                                    former: [FormerHome(place: HomePlace(center: Self.home, components: nil), until: Fixture.date("2024-06-30"))])
        let outcome = try await Self.outcome(of: lib.assets, places: [Self.home], answers: nil, home: settings)
        #expect(outcome == Outcome(trips: 0, inPlaceAlbum: visits.count, questions: 1))
    }
}

// MARK: - Random holidays at one place (the gap of the nightly random libraries)

extension RecurringHolidayReferenceTests {
    /// Holidays of 3 to 10 days at one place, `perYear` times in 2024 and in 2025, near home or
    /// far away, photos at home on every `gap`-th day: the family of the Z207 measurement
    /// (`sortly-review/bau-z207/`). The random libraries of the nightly run never reach such a
    /// place; these libraries test the rule there (four of them through the analysis, three
    /// hundred counted through the trips alone).
    struct HolidayLibrary {
        var assets: [AssetSnapshot]
        var place: GeoCoordinate
        var holidays: Int
        var note: String
    }

    static func holidays(seed: Int) -> HolidayLibrary {
        var rng = RandomLibraryTests.Seeded(state: UInt64(seed) &* 0x9E3779B97F4A7C15 ^ 0x5A07)
        let home = RandomLibraryTests.homes[Int.random(in: 0..<RandomLibraryTests.homes.count, using: &rng)]
        let gap = [1, 2, 3, 5, 7, 10][Int.random(in: 0..<6, using: &rng)]
        let homePerDay = Int.random(in: 1...3, using: &rng)
        let far = Bool.random(using: &rng)
        let farAway = LoadTests.destinations.filter { GeoMath.distance($0, home) > 400_000 }
        let place = far ? farAway[Int.random(in: 0..<farAway.count, using: &rng)]
            : at(Double.random(in: 80...250, using: &rng), Double.random(in: 0..<360, using: &rng), from: home)
        let perYear = Int.random(in: 3...10, using: &rng)
        var planned: [Stay] = []
        for year in ["2024-01-01", "2025-01-01"] {
            let slot = 365 / perYear
            for index in 0..<perYear {
                let days = Int.random(in: 3...min(10, slot - 3), using: &rng)
                let first = day(year, plus: index * slot + Int.random(in: 0...max(0, slot - days - 3), using: &rng))
                planned.append(Stay(start: first, days: days, perDay: Int.random(in: 3...25, using: &rng)))
            }
        }
        var lib = LibraryBuilder()
        let ranges = planned.map { ($0.start, day($0.start, plus: $0.days - 1)) }
        lib.daily(from: "2023-06-01", to: "2026-03-31", at: home, perDay: homePerDay, everyNthDay: gap, hour: 18, skipping: ranges)
        for (stay, range) in zip(planned, ranges) { lib.daily(from: range.0, to: range.1, at: place, perDay: stay.perDay, hour: 9) }
        let note = "holiday seed \(seed): \(perYear)/year at \(far ? "far" : "near") place, home \(homePerDay)/day every \(gap) days"
        return HolidayLibrary(assets: lib.assets, place: place, holidays: planned.count, note: note)
    }

    /// Every holiday is a trip, and Albumist asks about the place once. Until Z207 the limit of
    /// four arrivals a year hid 5 to 20 of the holidays of each of these libraries (seed 59: all 20),
    /// without a question. Four seeds picked from the 400 measured (three to ten holidays a year,
    /// near and far) in which it held after Z207; since Z218 it holds in 99 of the first 100, since
    /// Z255 in all 100 (counted below).
    @Test(arguments: [49, 4, 1, 59])
    func everyRandomHolidayAtOnePlaceIsATrip(seed: Int) async throws {
        let library = Self.holidays(seed: seed)
        let outcome = try await Self.outcome(of: library.assets, places: [library.place], answers: nil)
        #expect(outcome == Outcome(trips: library.holidays, questions: 1), Comment(rawValue: library.note))
    }

    /// Seeds 1 to 100 through the trips alone, counted: the holidays, the trips at their place,
    /// the libraries in which every holiday is a trip, and those in which Albumist asks about the
    /// place. Pinned, so any shift of the rule turns red (Fable, second check of Z207, K2). Before
    /// Z207: 617 of the 1,354 holidays were trips, every one in 32 libraries, a question in 50; with
    /// Z207 and photo days deciding which place is the user's: 1,236, 89 and 97; with the days around
    /// them (Z218): 1,349, 99 and 100; with holidays under three weeks apart, home between, no longer
    /// one stay there (Z255): all 1,354 in all 100.
    @Test func aHundredRandomHolidayLibrariesCounted() {
        let detector = TripDetector(calendar: Fixture.calendar)
        var holidays = 0, trips = 0, everyOne = 0, asked = 0
        let clock = ContinuousClock(), start = clock.now
        for seed in 1...100 {
            let library = Self.holidays(seed: seed)
            let analysis = detector.analyse(in: library.assets)
            let here = analysis.trips.filter { GeoMath.distance($0.centroid, library.place) <= 15_000 }.count
            holidays += library.holidays
            trips += here
            if here == library.holidays { everyOne += 1 } else { print("HOLIDAY_COUNT \(here) of \(library.holidays): \(library.note)") }
            let report = RecurringPlaceReport(analysis, trips: analysis.trips, answers: .init())
            if report.candidates.contains(where: { GeoMath.distance($0.center, library.place) <= 15_000 }) { asked += 1 }
        }
        print("HOLIDAY_COUNT holidays=\(holidays) trips=\(trips) everyOne=\(everyOne) asked=\(asked) in \(start.duration(to: clock.now))")
        let counted: [Int] = [holidays, trips, everyOne, asked]
        #expect(counted == [1_354, 1_354, 100, 100], "holidays, trips, libraries with every holiday a trip, with a question")
    }
}

extension RecurringHolidayReferenceTests {
    static let coast = at(700, 200), ski = at(180, 170), caravan = at(150, 300), cottage = at(400, 120)
    static let work = at(150, 330), season = at(300, 250), parents = at(150, 60), mixed = at(250, 90)
    static let window = at(500, 230), x = at(300, 45), shortTrips = at(200, 280)

    /// Five short everyday stays at one place and three holidays of nine days 3 km away (case 10).
    static let mixedStays = same(["2024-01-20", "2024-03-02", "2024-05-11", "2024-08-31", "2024-10-26"], days: [2, 3, 2, 3, 2], perDay: 4)
        + same(["2024-02-10", "2024-06-15", "2024-12-07"], days: [9, 9, 9], place: 1)

    /// Two stays at X and two at Y, from March to September 2024 (case 13).
    static let twoPlaces = [Stay(start: "2024-03-02", days: 5), Stay(start: "2024-05-04", days: 5, place: 1),
                            Stay(start: "2024-07-06", days: 5), Stay(start: "2024-09-07", days: 5, place: 1)]

    static let cases: [Case] = [
        Case(name: "1 Küste 3×", places: [coast], stays: same(["2024-03-09", "2024-07-13", "2024-11-16"], days: [9, 9, 9]),
             reference: Outcome(trips: 3)),
        Case(name: "2 Ski 4×", places: [ski], stays: same(["2024-12-12", "2025-01-09", "2025-02-06", "2025-03-06"], days: [4, 4, 4, 4], perDay: 12),
             reference: Outcome(trips: 4, questions: 1)),
        Case(name: "3 Küste 5×", places: [coast], stays: same(["2024-02-03", "2024-04-20", "2024-07-06", "2024-09-14", "2024-11-23"], days: [8, 8, 8, 8, 8]),
             reference: Outcome(trips: 5, questions: 1)),
        Case(name: "4 Wohnwagen 6×", places: [caravan], stays: every("2024-01-12", step: 63, days: [5, 5, 5, 5, 5, 5], perDay: 10),
             reference: Outcome(trips: 6, questions: 1)),
        Case(name: "5 Ferienhaus 7×", places: [cottage], stays: every("2024-01-06", step: 52, days: [3, 10, 5, 7, 4, 9, 6]),
             reference: Outcome(trips: 7, questions: 1)),
        Case(name: "6 Ferienhaus 8×", places: [cottage], stays: every("2024-01-06", step: 45, days: [5, 9, 6, 8, 7, 5, 9, 6]),
             reference: Outcome(trips: 8, questions: 1)),
        // Nine weeks Monday to Thursday at the workplace. The reference has the workplace
        // confirmed; without the answer its purpose is hidden, as in case 9: trips and the question.
        Case(name: "7 Wochenpendeln 9×", places: [work], stays: every("2024-09-02", step: 7, days: Array(repeating: 4, count: 9), perDay: 4),
             reference: Outcome(trips: 9, questions: 1)),
        Case(name: "7 Wochenpendeln 9×, Antwort Arbeit", places: [work], stays: every("2024-09-02", step: 7, days: Array(repeating: 4, count: 9), perDay: 4),
             answer: .work, reference: Outcome(trips: 0)),
        Case(name: "8 Saisonarbeit 2×, Antwort Arbeit", places: [season], stays: same(["2024-05-01", "2025-05-01"], days: [70, 70], perDay: 4),
             answer: .work, reference: Outcome(trips: 0)),
        Case(name: "9 Eltern 6×", places: [parents], stays: every("2024-01-12", step: 63, days: [5, 5, 5, 5, 5, 5], perDay: 10),
             reference: Outcome(trips: 6, questions: 1)),
        Case(name: "9 Eltern 6×, Antwort Eltern", places: [parents], stays: every("2024-01-12", step: 63, days: [5, 5, 5, 5, 5, 5], perDay: 10),
             answer: .parents, reference: Outcome(trips: 0)),
        Case(name: "10 Gemischt 8×", places: [mixed, at(3, 45, from: mixed)], stays: mixedStays,
             reference: Outcome(trips: 3, inPlaceAlbum: 5, questions: 1)),
        Case(name: "10 Gemischt 8×, Antwort", places: [mixed, at(3, 45, from: mixed)], stays: mixedStays, answer: .other,
             reference: Outcome(trips: 3),
             deviation: Deviation(now: Outcome(trips: 0), finding: "Z216: the answer for a place also ends the holidays 3 km away")),
        Case(name: "12 365-Tage-Fenster", places: [window], stays: same(["2024-02-01", "2024-05-11", "2024-08-19", "2025-02-01"], days: [5, 5, 5, 5]),
             reference: Outcome(trips: 4)),
        Case(name: "13 Abgrenzung 40 km", places: [x, at(40, 90, from: x)], stays: twoPlaces, reference: Outcome(trips: 4)),
        Case(name: "13 Abgrenzung 8 km", places: [x, at(8, 90, from: x)], stays: twoPlaces, reference: Outcome(trips: 4),
             deviation: Deviation(now: Outcome(trips: 4, questions: 1), finding: "Z217: two places 8 km apart are asked about as one")),
        Case(name: "14 E30-50", places: [shortTrips], stays: same(["2024-03-02", "2024-06-08", "2024-09-14"], days: [2, 2, 2], perDay: 12),
             reference: Outcome(trips: 0, inPlaceAlbum: 3)),
    ]
}
