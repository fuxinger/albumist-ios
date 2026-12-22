import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistMap
import AlbumistTestSupport

/// What the app makes of the user's answers: „Dein Zuhause“, „Seit wann wohnst du dort?“, „Bist du hier öfter?“ and the
/// Reise-Werkstatt. The cases and what is expected were written from Fuchs' decisions without looking at the app
/// (research `kampagnen/linux/antworten-v1.md`, 40 cases, whose names stand at each test); no random library ever gave
/// an answer (test check of 21.12.2026, E30-101). Left out: W4, W5 and W7 (what the screens lock) and W8 (a change in a
/// pause), which `TripWorkshopTests` and the UI tests look at, and D8, for which there is no decided rule.
@Suite("Answers of the user: home, since when, often here, trips split and merged (E30-101)")
struct AnsweredCasesTests {
    typealias Cases = DecidedCasesTests
    typealias Life = DecidedCasesTests.Life
    typealias Town = TripTown

    static let munich = Cases.munich, granada = Cases.granada, segovia = Cases.segovia
    static let augsburg = Town(id: 20, name: "Augsburg", region: "Bayern", country: "Deutschland", code: "DE", latitude: 48.37154,
                               longitude: 10.89851, zone: "Europe/Berlin")

    /// The day of a life (`Life.moment`) of a date.
    static func day(_ date: String) -> Int {
        Int((Fixture.date(date).timeIntervalSince(Fixture.date("2024-01-01")) / 86_400).rounded())
    }

    static func days(_ from: String, _ to: String) -> ClosedRange<Int> { day(from)...day(to) }

    /// The analysis of a life after these answers.
    static func told(_ life: Life, home: HomeSettings? = nil, places: RecurringPlaceAnswers? = nil) async throws -> Cases.Told {
        let analysis = try Cases.analysis(life)
        if home != nil || places != nil { try await analysis.pipeline.setHomeChange(home: home, places: places) }
        return try await Cases.told(analysis)
    }

    static func since(_ town: Town, _ date: String) -> HomeSettings { Cases.home(town, from: day(date)) }

    /// The month „Seit wann wohnst du dort?“ proposes.
    static func proposedMonth(_ life: Life, _ town: Town) throws -> String {
        let start = try #require(HomeCandidates.stayStart(near: town.place, assets: life.builder.assets, calendar: Fixture.calendar))
        let parts = Fixture.calendar.dateComponents([.year, .month], from: start)
        return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
    }
}

// MARK: - Dein Zuhause (H1 to H10)

extension AnsweredCasesTests {
    /// H1: the first analysis finds home, „seit 2020“ is right: everyday life there is no trip.
    @Test func confirmedHomeMakesEverydayLifeNoTrip() async throws {
        var life = Life()
        life.stay(Self.munich, Self.days("2020-01-10", "2022-12-31"), perDay: 2, every: 5)
        let holiday = life.stay(Self.granada, Self.days("2021-07-05", "2021-07-11"))
        let analysis = try Cases.analysis(life)
        _ = try await Cases.told(analysis)
        let found = try #require(try await analysis.pipeline.detectedHome()?.center)
        #expect(GeoMath.distance(found, Self.munich.place) < 5_000)
        #expect(try Self.proposedMonth(life, Self.munich) == "2020-01")
        try await analysis.pipeline.setHomeSettings(Self.since(Self.munich, "2020-01-01"))
        let told = try await Cases.told(analysis)
        // The everyday photo the library has on a day of the holiday is at home and stays out too.
        #expect(told.tripAlbums == [Set(holiday)], "\(told.text)")
    }

    /// H2 (R10): somebody with few photos at home and many on holiday: the answer „München since 2019“ keeps the holiday.
    @Test func aHolidayPlaceIsNoHomeAfterTheAnswer() async throws {
        var life = Life()
        for year in 2019...2023 {
            for month in [1, 3, 5, 10, 12] { life.stay(Self.munich, Self.days("\(year)-\(month)-15", "\(year)-\(month)-15"), perDay: 2) }
        }
        var holidays: [Set<AssetID>] = []
        for year in 2019...2023 { holidays.append(Set(life.stay(Self.granada, Self.days("\(year)-08-01", "\(year)-08-18"), perDay: 6))) }
        let told = try await Self.told(life, home: Self.since(Self.munich, "2019-01-01"))
        #expect(Set(told.tripAlbums) == Set(holidays), "\(told.text)")
    }

    /// H3: one home and nothing else: confirming it asks about no second one and invents none.
    @Test func oneHomeStaysOne() async throws {
        var life = Life()
        life.stay(Self.munich, Self.days("2022-01-01", "2023-12-31"), perDay: 2, every: 4)
        let told = try await Self.told(life, home: Self.since(Self.munich, "2022-01-01"))
        #expect(told.questions.isEmpty && told.tripAlbums.isEmpty, "\(told.text)")
        #expect(try await told.analysis.pipeline.recurringPlaceReport()?.places.isEmpty == true)
    }

    /// H4 and H5: a second place the user is at again and again is asked about once home is confirmed; „Nein, das sind
    /// Reisen“ makes it no second home, and its stays stay trips.
    @Test func aSecondPlaceIsAskedAboutAndCanBeDeclined() async throws {
        var life = Life()
        life.stay(Self.munich, Self.days("2023-01-01", "2023-12-31"), perDay: 2, every: 2)
        life.builder = Self.without(life.builder, days: [("2023-02-03", "2023-02-09"), ("2023-04-07", "2023-04-13"),
                                                         ("2023-07-07", "2023-07-13"), ("2023-10-06", "2023-10-12")])
        let stays = [("2023-02-03", "2023-02-09"), ("2023-04-07", "2023-04-13"), ("2023-07-07", "2023-07-13"), ("2023-10-06", "2023-10-12")]
            .map { Set(life.stay(Self.granada, Self.days($0.0, $0.1))) }
        let home = Self.since(Self.munich, "2023-01-01")
        let asked = try await Self.told(life, home: home)
        #expect(asked.questions.count == 1 && asked.questions.allSatisfy { GeoMath.distance($0.center, Self.granada.place) < 5_000 })
        let declined = try await Self.told(life, home: home, places: Cases.answer(false, Self.granada))
        #expect(declined.questions.isEmpty && Set(declined.tripAlbums) == Set(stays), "\(declined.text)")
        #expect(try await declined.analysis.pipeline.recurringPlaceReport()?.places.isEmpty == true)
    }

    /// H6 (R15): everyday photos at home are in no album of the home country or a town of it.
    @Test func photosAtHomeAreInNoAlbumOfTheHomeCountry() async throws {
        var life = Life()
        let atHome = life.stay(Self.munich, Self.days("2023-01-01", "2023-05-31"), perDay: 2, every: 2)
        let trip = life.stay(Cases.berlin, Self.days("2023-06-10", "2023-06-14"))
        let told = try await Self.told(life, home: Self.since(Self.munich, "2023-01-01"))
        #expect(told.tripAlbums == [Set(trip)], "\(told.text)")
        let places = told.snapshot.proposals.filter { if case .placeCollection = $0.kind { true } else { false } }
        #expect(places.allSatisfy { Set($0.assetIDs).isDisjoint(with: atHome) }, "\(told.text)")
    }

    /// H7, H8 and D9 (R9): a holiday in the town before moving there is a trip, everyday life after the move is none.
    @Test func aHolidayInTheTownBeforeTheMoveIsATrip() async throws {
        var life = Life()
        life.stay(Cases.berlin, Self.days("2021-01-01", "2022-03-05"), perDay: 2, every: 3)
        let holiday = life.stay(Self.munich, Self.days("2022-03-10", "2022-03-16"))
        life.stay(Cases.berlin, Self.days("2022-03-20", "2022-05-28"), perDay: 2, every: 3)
        life.stay(Self.munich, Self.days("2022-06-01", "2022-12-31"), perDay: 2, every: 3)
        #expect(try Self.proposedMonth(life, Self.munich) == "2022-06")
        let told = try await Self.told(life, home: Self.since(Self.munich, "2022-06-01"))
        #expect(told.tripAlbums == [Set(holiday)], "\(told.text)")
    }

    /// H9 and H10: a wrong first answer, corrected: the trips are what they would be had it been right at once, and the
    /// place first named is no second home.
    @Test func aCorrectedHomeCountsAsIfItHadBeenRightAtOnce() async throws {
        var life = Life()
        life.stay(Self.munich, Self.days("2018-02-01", "2023-06-28"), perDay: 2, every: 6)
        let holiday = life.stay(Self.granada, Self.days("2023-07-03", "2023-07-12"))
        life.stay(Self.munich, Self.days("2023-07-20", "2023-12-31"), perDay: 2, every: 6)
        let analysis = try Cases.analysis(life)
        try await analysis.pipeline.setHomeSettings(Self.since(Self.granada, "2020-01-01"))
        let wrong = try await Cases.told(analysis)
        #expect(!wrong.tripAlbums.contains(Set(holiday)), "\(wrong.text)")
        try await analysis.pipeline.setHomeSettings(try await analysis.pipeline.homeSettings()
            .choosing(Cases.place(Self.munich), from: Fixture.date("2018-02-01"), date: LibraryKindTests.now))
        let corrected = try await Cases.told(analysis)
        #expect(corrected.tripAlbums == [Set(holiday)], "\(corrected.text)")
        #expect(corrected.questions.isEmpty)
        #expect(try await analysis.pipeline.recurringPlaceReport()?.places.isEmpty == true)
    }

    /// Decision 7 (P1-10, Fuchs 26.11.2026): no album „Häufiger Ort in München“ for the user's own home, also when all photos
    /// there are taken by day. Z362: which place is home is told from evening photos alone (`ProposalEngine.homePlaces`),
    /// though the user confirmed it.
    @Test func aConfirmedHomePhotographedByDayGetsNoAlbum() async throws {
        var life = Life()
        for day in Self.days("2023-01-01", "2023-06-30") where day % 2 == 0 {
            for hour in [9.0, 14] { _ = life.builder.photo(at: Life.moment(day, hour, Self.munich.timeZone), Self.munich.place, jitterMeters: 300) }
        }
        let told = try await Self.told(life, home: Self.since(Self.munich, "2023-01-01"))
        withKnownIssue("Z362: the user's own home is suggested as a place they are often at") {
            #expect(told.placeAlbums.isEmpty, "\(told.text)")
        }
    }

    /// The same photos without those of these days.
    static func without(_ builder: LibraryBuilder, days: [(String, String)]) -> LibraryBuilder {
        var copy = LibraryBuilder()
        for asset in builder.assets {
            guard let date = asset.creationDate else { continue }
            let away = days.contains { Fixture.date($0.0) <= date && date < Fixture.date($0.1).addingTimeInterval(86_400) }
            if !away { _ = copy.photo(at: date, asset.location, jitterMeters: 0) }
        }
        return copy
    }
}

// MARK: - Seit wann (D1 to D8, D10)

extension AnsweredCasesTests {
    /// Months at one place, with their first and last day.
    struct Stay: Sendable {
        let town: Town
        let from: String
        let to: String

        init(_ town: Town, _ from: String, _ to: String) {
            self.town = town
            self.from = from
            self.to = to
        }
    }

    /// Times at two places, one after the other.
    struct Moves: CustomTestStringConvertible, Sendable {
        let name: String
        let stays: [Stay]
        /// The month proposed for the town of the last stay.
        let month: String
        var testDescription: String { name }
    }

    static let moves: [Moves] = [
        Moves(name: "D1 never away", stays: [Stay(munich, "2019-05-04", "2023-12-31")], month: "2019-05"),
        Moves(name: "D1 moved there", stays: [Stay(granada, "2017-01-05", "2019-04-28"), Stay(munich, "2019-05-04", "2023-12-31")], month: "2019-05"),
        Moves(name: "D2 three months away",
              stays: [Stay(munich, "2018-02-03", "2020-05-31"), Stay(granada, "2020-06-01", "2020-08-31"), Stay(munich, "2020-09-01", "2023-12-31")],
              month: "2018-02"),
        Moves(name: "D3 eleven months away",
              stays: [Stay(munich, "2018-02-03", "2020-05-31"), Stay(granada, "2020-06-01", "2021-04-30"), Stay(munich, "2021-05-01", "2023-12-31")],
              month: "2018-02"),
        Moves(name: "D4 a year away",
              stays: [Stay(munich, "2018-02-03", "2020-05-31"), Stay(granada, "2020-06-01", "2021-05-31"), Stay(munich, "2021-06-01", "2023-12-31")],
              month: "2018-02"),
        Moves(name: "D5 thirteen months away",
              stays: [Stay(munich, "2018-02-03", "2022-05-31"), Stay(granada, "2022-06-01", "2023-06-30"), Stay(munich, "2023-07-01", "2025-12-31")],
              month: "2023-07"),
        Moves(name: "D6 three years away",
              stays: [Stay(munich, "2018-02-03", "2022-05-31"), Stay(granada, "2022-06-01", "2025-05-31"), Stay(munich, "2025-06-01", "2026-06-20")],
              month: "2025-06"),
    ]

    @Test(arguments: moves, [1, 3])
    func sinceWhenIsTheFirstMoveInOrTheReturnAfterMoreThanAYear(moves: Moves, every: Int) throws {
        var life = Life()
        for stay in moves.stays { life.stay(stay.town, Self.days(stay.from, stay.to), perDay: 2, every: every) }
        #expect(try Self.proposedMonth(life, try #require(moves.stays.last).town) == moves.month)
    }

    /// D7 (E30-89): few photos at home, more months of photos elsewhere for over a year: in doubt the later date, the end
    /// of the last time there. `back`: the next photo day at home; the reference names August, where the last time there ends;
    /// without a photo at home before October the app says October, the later date again.
    @Test(arguments: [(back: "2023-08-28", expected: "2023-08"), (back: "2023-10-10", expected: "2023-10")])
    func inDoubtSinceWhenIsTheLaterDate(back: String, expected: String) throws {
        var life = Life()
        for day in ["2021-02-10", "2021-09-10", "2022-04-10", "2022-11-10", back, "2024-02-10", "2024-06-10"] {
            life.stay(Self.munich, Self.days(day, day), perDay: 4)
        }
        for month in ["2021-04", "2021-06", "2021-07", "2021-08", "2021-12", "2022-02", "2022-06", "2022-07", "2022-08", "2022-12", "2023-03",
                      "2023-05", "2023-06", "2023-07", "2023-08"] {
            life.stay(Self.granada, Self.days("\(month)-12", "\(month)-20"), perDay: 3)
        }
        #expect(try Self.proposedMonth(life, Self.munich) == expected)
    }

    /// D10: everyday life in the town in April is on no trip once the day is set before it.
    @Test func everydayLifeAfterTheChosenDayIsNoTrip() async throws {
        var life = Life()
        life.stay(Self.munich, Self.days("2022-01-08", "2022-12-31"), perDay: 2, every: 2)
        let analysis = try Cases.analysis(life)
        try await analysis.pipeline.setHomeSettings(Self.since(Self.munich, "2022-06-01"))
        _ = try await Cases.told(analysis)
        try await analysis.pipeline.setHomeSettings(Self.since(Self.munich, "2022-01-01"))
        let told = try await Cases.told(analysis)
        #expect(told.tripAlbums.isEmpty, "\(told.text)")
    }
}
