import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistEngine
import AlbumistMap
import AlbumistStore
import AlbumistTestSupport

/// The smallest case of a rule: the one a single wrong comparison in the app would turn round.
///
/// The research list `kampagnen/linux/fehlerliste-v1.json` names 30 likely mistakes, each with its smallest case, what is
/// right and what the mistake makes of it. 24 of them can be planted in the app (22.12.2026, E30-101): the random
/// libraries and the decided cases caught ten, each case here catches its own (measured with every mistake planted).
/// Six are not here: the rules of 6, 13 (A156) and 11 are not built, the app does otherwise in 8, 16 and 21 today.
/// The numbers are those of the list. The whole analysis runs over every life; the years around a trip are at home.
@Suite("The smallest case of each rule (E30-101)")
struct SmallestCasesTests {
    typealias Cases = DecidedCasesTests
    typealias Life = DecidedCasesTests.Life

    static let brig = TripTown(id: 31, name: "Brig", region: "Brig", country: "Schweiz", code: "CH", latitude: 46.3167, longitude: 7.9878,
                               zone: "Europe/Zurich")
    static let milan = TripTown(id: 32, name: "Mailand", region: "Mailand", country: "Italien", code: "IT", latitude: 45.46427,
                                longitude: 9.18951, zone: "Europe/Rome")
    static let hongKong = TripTown(id: 30, name: "Hongkong", region: "Hongkong", country: "Hongkong", code: "HK", latitude: 22.2855,
                                   longitude: 114.1577, zone: "Asia/Hong_Kong")

    struct Names: ReverseGeocoding {
        func reverseGeocode(_ coordinate: GeoCoordinate, in language: TitleLanguage) async throws -> PlaceComponents? {
            if let town = [brig, milan, hongKong, singapore, johor, salzburg].filter({ GeoMath.distance($0.place, coordinate) < 40_000 })
                .min(by: { GeoMath.distance($0.place, coordinate) < GeoMath.distance($1.place, coordinate) }) { return town.components }
            return try await Cases.Geocoder().reverseGeocode(coordinate, in: language)
        }
    }

    static let home = Cases.home(Cases.munich, from: day("2020-01-01"))
    static let ten = (0..<10).map { 9 + Double($0) }
    static let five = [10.0, 11, 12, 13, 14]

    static func day(_ date: String) -> Int { AnsweredCasesTests.day(date) }

    /// Munich every third day from `from` to `to`, but for the days in `away` and the ones next to them.
    static func munich(_ from: String, _ to: String, away: [ClosedRange<Int>] = [], every: Int = 3) -> Life {
        var life = Life()
        for d in stride(from: day(from), through: day(to), by: every)
        where !away.contains(where: { ($0.lowerBound - 1...$0.upperBound + 1).contains(d) }) {
            life.stay(Cases.munich, d...d, perDay: 2)
        }
        return life
    }

    /// The year 2024 up to July, at home but for the days in `away` (day 0 is 1 January).
    static func year(away: ClosedRange<Int>...) -> Life { munich("2024-01-01", "2024-07-31", away: away) }

    @discardableResult
    static func photos(_ life: inout Life, _ town: TripTown, day: Int, hours: [Double] = five) -> [AssetID] {
        hours.map { life.builder.photo(at: Life.moment(day, $0, town.timeZone), town.place, jitterMeters: 100) }
    }

    static func told(_ life: Life, home: HomeSettings = home, assets: [AssetSnapshot]? = nil) async throws -> Cases.Told {
        let analysis = try LibraryPropertyTests.Analysis(
            reader: InMemoryLibraryReader(assets: assets ?? life.builder.assets), store: AlbumistStore(url: nil),
            conditions: FakeConditions(pauseAfterChecks: nil), time: ManualTime(), clock: LibraryPropertyTests.Clock(LibraryKindTests.now),
            calendar: Fixture.calendar, geocoder: Names())
        try await analysis.pipeline.setHomeSettings(home)
        return try await Cases.told(analysis)
    }

    // MARK: Trips or outings

    /// 1 (E30-50): the longest gap decides, not each one: three visits in 400 days are trips, no routine.
    @Test func threeVisitsFarApartAreThreeTrips() async throws {
        let days = [1, 201, 401].map { $0 - 330 }
        var life = Self.munich("2023-01-01", "2024-06-30", away: days.map { $0...$0 })
        let visits = days.map { Set(Self.photos(&life, Cases.strasbourg, day: $0, hours: Self.ten)) }
        let told = try await Self.told(life)
        #expect(Set(told.tripAlbums) == Set(visits), "\(told.text)")
    }

    /// 2 (E30-58, R1): four stays within 21 days bring the question; no 28 days are needed.
    @Test func fourStaysInThreeWeeksBringTheQuestion() async throws {
        let starts = [100, 106, 112, 118]
        var life = Self.munich("2024-01-01", "2024-07-31", away: starts.map { $0...$0 + 1 }, every: 1)
        for start in starts { life.stay(Cases.granada, start...start + 1, perDay: 4) }
        let told = try await Self.told(life)
        #expect(told.questions.count == 1, "\(told.text)")
    }

    /// 3 (E30-58, R2): the photos of one burst are one picture: three and a burst of two are four, one too few for a trip.
    @Test func aBurstIsOnePictureOfATrip() async throws {
        var life = Self.year(away: 100...100)
        let burst = Self.photos(&life, Cases.granada, day: 100, hours: [10, 11, 12, 13, 13.001]).suffix(2)
        let assets = life.builder.assets.map { asset in
            var copy = asset
            if burst.contains(asset.id) { copy.burstIdentifier = "burst" }
            return copy
        }
        let told = try await Self.told(life, assets: assets)
        #expect(told.tripAlbums.isEmpty, "\(told.text)")
    }

    /// 4 (E30-69): a place without a name is no town of routine: three visits there stay three trips.
    @Test func visitsAtANamelessPlaceStayTrips() async throws {
        let nowhere = TripTown(id: 33, name: "", region: "", country: "", code: "", latitude: 36, longitude: 18, zone: "Europe/Malta")
        var life = Self.year(away: 100...100, 125...125, 150...150)
        let visits = [100, 125, 150].map { Set(Self.photos(&life, nowhere, day: $0, hours: Self.ten)) }
        let told = try await Self.told(life)
        #expect(Set(told.tripAlbums) == Set(visits) && told.placeAlbums.isEmpty, "\(told.text)")
    }

    /// 5 (E30-69): from one far place to the next without home in between is one trip.
    @Test func twoFarPlacesWithoutHomeBetweenAreOneTrip() async throws {
        var life = Self.year(away: 95...110)
        let ids = Self.photos(&life, Cases.granada, day: 100) + Self.photos(&life, Cases.heraklion, day: 104)
        let told = try await Self.told(life)
        #expect(told.tripAlbums == [Set(ids)], "\(told.text)")
    }

    /// 7 (E30-83): back home after more than a year away, „since when“ is the return.
    @Test func sinceWhenIsTheReturnAfterMoreThanAYear() throws {
        var life = Life()
        life.stay(Cases.munich, Self.day("2020-01-05")...Self.day("2020-12-28"), perDay: 2, every: 3)
        life.stay(Cases.granada, Self.day("2021-01-05")...Self.day("2022-02-25"), perDay: 2, every: 3)
        life.stay(Cases.munich, Self.day("2022-03-04")...Self.day("2024-06-30"), perDay: 2, every: 3)
        #expect(try AnsweredCasesTests.proposedMonth(life, Cases.munich) == "2022-03")
    }

    /// 9 (E30-91, R2): the country of a trip is the one with most photos, not the first.
    @Test func aTripIsInTheCountryWithMostPhotos() async throws {
        var life = Self.year(away: 100...101)
        Self.photos(&life, Cases.bordeaux, day: 100, hours: [10, 11])
        Self.photos(&life, Cases.segovia, day: 101, hours: [12, 13, 14])
        let told = try await Self.told(life)
        let trip = try #require(told.snapshot.proposals.first { $0.kind == .trip })
        #expect(trip.folderPath.last == "Spanien", "\(trip.folderPath)")
    }

    /// 10 (E30-91, R3): four days without a photo at the same far place do not split a trip.
    @Test func daysWithoutPhotosDoNotSplitATrip() async throws {
        var life = Self.year(away: 95...110)
        let ids = Self.photos(&life, Cases.granada, day: 100) + Self.photos(&life, Cases.granada, day: 105)
        let told = try await Self.told(life)
        #expect(told.tripAlbums == [Set(ids)], "\(told.text)")
    }

    /// 12 (E30-91, R5): a photo someone sent from home during the trip is not in the trip.
    @Test func aPhotoFromHomeDuringATripIsNotInIt() async throws {
        var life = Self.year(away: 98...104)
        let before = Self.photos(&life, Cases.granada, day: 100, hours: [10, 12, 14])
        Self.photos(&life, Cases.munich, day: 100, hours: [14.5])
        let after = Self.photos(&life, Cases.granada, day: 100, hours: [15, 16])
        let told = try await Self.told(life)
        #expect(told.tripAlbums == [Set(before + after)], "\(told.text)")
    }

    /// 14 (E30-91, R7): to work and back on five days, home every evening: no question, no trip.
    @Test func commutingAsksNothing() async throws {
        var life = Self.year(away: 101...105)
        for day in 101...105 {
            Self.photos(&life, AnsweredCasesTests.augsburg, day: day, hours: [10, 13])
            Self.photos(&life, Cases.munich, day: day, hours: [20])
        }
        let told = try await Self.told(life)
        #expect(told.questions.isEmpty && told.tripAlbums.isEmpty, "\(told.text)")
    }

    /// 15 (E30-91, R9): a holiday in the town one moved to later stays a trip.
    @Test func aHolidayWhereOneLivesLaterStaysATrip() async throws {
        let day = Self.day("2023-06-10")
        var life = Self.munich("2022-01-01", "2024-12-20", away: [day...day])
        let holiday = Set(Self.photos(&life, Cases.granada, day: day))
        life.stay(Cases.granada, Self.day("2025-01-05")...Self.day("2026-05-30"), perDay: 2, every: 3)
        let told = try await Self.told(life, home: Cases.home(Cases.granada, from: Self.day("2025-01-01")))
        #expect(told.tripAlbums.contains(holiday), "\(told.text)")
    }

    /// 20 (E30-91, R17): half a day at home without a whole day there does not split a trip.
    @Test func halfADayAtHomeDoesNotSplitATrip() async throws {
        var life = Self.year(away: 96...106)
        var ids = Self.photos(&life, Cases.granada, day: 100, hours: [1, 2, 3, 4, 5])
        Self.photos(&life, Cases.munich, day: 100, hours: [9, 15, 20.9])
        ids += Self.photos(&life, Cases.granada, day: 100, hours: [23.6, 23.7, 23.8]) + Self.photos(&life, Cases.granada, day: 101, hours: [10, 11])
        let told = try await Self.told(life)
        #expect(told.tripAlbums == [Set(ids)], "\(told.text)")
    }
}
