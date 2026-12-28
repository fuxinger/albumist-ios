import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Who has moved, and who is only often somewhere (`NewHome`): whole lives, judged by the trip detection, no photo marked by hand. The first
/// answer to BEFUNDE Z731 took every place the user is often at for their home: the parents' town lost its album, and its photos were in none.
@Suite("Moved, or only often there (Z731)")
struct NewHomeTests {
    typealias Places = LifePatterns.Places
    static let basel = HomeTownAlbumTests.flat
    static let kreuzlingen = GeoCoordinate(latitude: 47.6450, longitude: 9.1780), konstanz = GeoCoordinate(latitude: 47.6633, longitude: 9.1753)
    static let zermatt = GeoCoordinate(latitude: 46.0207, longitude: 7.7491), dachau = GeoCoordinate(latitude: 48.2600, longitude: 11.4340)
    static let towns = LifePatterns.table + [
        (basel, HomeTownAlbumTests.basel),
        (konstanz, PlaceComponents(isoCountryCode: "DE", country: "Deutschland", administrativeArea: "Baden-Württemberg", locality: "Konstanz")),
        (kreuzlingen, PlaceComponents(isoCountryCode: "CH", country: "Schweiz", administrativeArea: "Thurgau", locality: "Kreuzlingen")),
        (zermatt, PlaceComponents(isoCountryCode: "CH", country: "Schweiz", administrativeArea: "Wallis", locality: "Zermatt")),
        (dachau, PlaceComponents(isoCountryCode: "DE", country: "Deutschland", administrativeArea: "Bayern", locality: "Dachau")),
    ]

    /// A life as it is photographed.
    struct Life {
        var library = LibraryBuilder()

        /// At home in Munich, one photo in the evening on every `nth` day, but not during `stays`.
        init(munichUntil last: String, everyNthDay nth: Int = 1, from first: String = "2018-01-01", hour: Int = 19) {
            library.daily(from: first, to: last, at: Places.munich, perDay: 2, everyNthDay: nth, hour: hour)
        }

        /// `perDay` photos a day, all over the town.
        mutating func stay(_ first: String, days: Int, perDay: Int = 6, at place: GeoCoordinate, meters: Double = 6_000, hour: Int = 10) {
            for day in 0..<days {
                let start = LifePatterns.day(first, plus: day).addingTimeInterval(Double(hour) * 3_600)
                for n in 0..<perDay { _ = library.photo(at: start.addingTimeInterval(Double(n) * 1_800), place, jitterMeters: meters) }
            }
        }

        func photos(near place: GeoCoordinate) -> Set<AssetID> {
            Set(library.assets.filter { GeoMath.distance($0.usableLocation!, place) <= 15_000 }.map(\.id))
        }
    }

    static func facts(_ life: Life, _ analysis: TripAnalysis) -> [AssetFacts] {
        var tripOf: [AssetID: AlbumistID] = [:]
        for trip in analysis.trips { for id in trip.albumAssetIDs { tripOf[id] = trip.id } }
        return life.library.assets.map { asset in
            let near = towns.min { GeoMath.distance(asset.usableLocation!, $0.0) < GeoMath.distance(asset.usableLocation!, $1.0) }!
            return AssetFacts(asset: asset, place: near.1, placeSource: .gpsReverseGeocoded, tripID: tripOf[asset.id],
                              atHome: analysis.atHome.contains(asset.id))
        }
    }

    /// The albums of places and the frequent places the app would suggest.
    static func suggested(_ life: Life, rejected: Set<AlbumistID> = [], configure: (inout OrganizationSettings) -> Void = { _ in }) -> [AlbumProposal] {
        let analysis = TripDetector(calendar: Fixture.calendar).analyse(in: life.library.assets)
        let snapshot = AnalysisSnapshot(
            facts: facts(life, analysis), trips: analysis.trips,
            frequentPlaces: FrequentPlaceDetector(calendar: Fixture.calendar).detect(in: life.library.assets),
            recurringPlaces: RecurringPlaceReport(analysis, trips: analysis.trips, answers: .init()).places)
        let overrides = OverrideSet(rejected.map { UserOverride(scope: .source($0), decision: .rejectProposal) })
        return germanEngine(configure).suggestions(for: snapshot, overrides: overrides).open.filter { $0.kind.area == .places || $0.kind == .frequentPlace }
    }

    /// Every photo there is in one album of that name.
    static func hasWholeAlbum(_ title: String, _ life: Life, at place: GeoCoordinate) -> Bool {
        suggested(life).contains { $0.title == title && $0.assetIDs.isSuperset(of: life.photos(near: place)) }
    }

    // MARK: Often there

    struct Visits: CustomTestStringConvertible {
        var every: Int, days: Int, years: Int, home: Int
        var testDescription: String { "\(days) days every \(every), \(years) years, at home a photo every \(home). day" }
    }

    static func visits(_ v: Visits, to place: GeoCoordinate) -> Life {
        var life = Life(munichUntil: "2023-12-31")
        let stays = LifePatterns.every([v.every], from: "2024-01-06", until: v.years == 1 ? "2024-12-20" : "2025-12-20", days: v.days, place: place, perDay: 6)
        life.library.daily(from: "2024-01-01", to: "2025-12-31", at: Places.munich, perDay: 1, everyNthDay: v.home, hour: 19,
                           skipping: stays.map { ($0.start, $0.last) })
        for stay in stays { life.stay(stay.start, days: stay.days, at: place) }
        return life
    }

    static let often = [
        Visits(every: 14, days: 2, years: 2, home: 7), Visits(every: 14, days: 2, years: 1, home: 4), Visits(every: 14, days: 2, years: 2, home: 3),
        Visits(every: 7, days: 2, years: 2, home: 2), Visits(every: 7, days: 2, years: 1, home: 2), Visits(every: 21, days: 3, years: 2, home: 7),
        Visits(every: 14, days: 3, years: 2, home: 2), Visits(every: 14, days: 2, years: 2, home: 28), Visits(every: 14, days: 2, years: 1, home: 28),
    ]

    /// Parents, a partner, a holiday flat: at home there by the detection, but the user does not live there.
    @Test(arguments: often) func aTownTheUserOftenGoesToKeepsItsAlbum(_ visits: Visits) {
        #expect(Self.hasWholeAlbum("Hamburg", Self.visits(visits, to: Places.hamburg), at: Places.hamburg))
    }

    /// The same in another country: „Ausland“ finds it.
    @Test(arguments: often) func aCountryTheUserOftenGoesToStaysAbroad(_ visits: Visits) {
        let life = Self.visits(visits, to: Places.vienna)
        #expect(Self.abroad(life) == life.photos(near: Places.vienna))
    }

    /// Not back yet, or no photo from home since: it could as well be a move, and for eight weeks the album stays.
    @Test(arguments: [22, 35, 50]) func aLongHolidayKeepsItsAlbum(days: Int) {
        var life = Life(munichUntil: "2025-06-30", everyNthDay: 2)
        life.stay("2025-07-02", days: days, perDay: 8, at: Places.ubud)
        #expect(Self.hasWholeAlbum("Ubud", life, at: Places.ubud))
    }

    @Test func aTownNearHomeKeepsItsAlbum() {
        var life = Life(munichUntil: "2025-12-31", from: "2023-01-01")
        for stay in LifePatterns.every([28], from: "2023-02-05", until: "2025-12-20", days: 1, place: Self.dachau, perDay: 5) {
            life.stay(stay.start, days: 1, perDay: 5, at: Self.dachau, meters: 100)
        }
        #expect(Self.hasWholeAlbum("Dachau", life, at: Self.dachau))
    }

    /// Where the user lived for a year once is over: its album stays.
    @Test func aFormerHomeKeepsItsAlbum() {
        var life = Life(munichUntil: "2019-12-31", from: "2016-01-01")
        life.stay("2020-01-01", days: 390, perDay: 3, at: Places.barcelona, hour: 17)
        life.library.daily(from: "2021-01-26", to: "2025-12-31", at: Places.munich, perDay: 2, hour: 19)
        #expect(Self.hasWholeAlbum("Barcelona", life, at: Places.barcelona))
    }

    // MARK: Moved

    /// To Basel, `days` ago. `back`: so many weekends at the old home since.
    static func moved(_ days: Int, back: Int = 0, hour: Int = 19, meters: Double = 100) -> Life {
        var life = Life(munichUntil: "2025-08-31", from: "2022-01-01", hour: hour)
        let weekends = Set((0..<back).flatMap { [20 + 21 * $0, 21 + 21 * $0] })
        for day in 0..<days {
            let isBack = weekends.contains(day), date = LifePatterns.ymd(LifePatterns.day("2025-09-02", plus: day))
            life.stay(date, days: 1, perDay: 3, at: isBack ? Places.munich : basel, meters: isBack ? 100 : meters, hour: hour)
        }
        return life
    }

    @Test func theNewTownIsAnAlbumForEightWeeks() {
        #expect(Self.hasWholeAlbum("Basel", Self.moved(50), at: Self.basel))
    }

    /// Neither the town nor „Häufiger Ort in Basel“ with the same photos, whatever the time of day, after a no to the town too.
    @Test(arguments: [(60, 0), (75, 2), (120, 3)], [12, 19]) func theNewTownIsNoAlbum(_ move: (days: Int, back: Int), hour: Int) throws {
        let life = Self.moved(move.days, back: move.back, hour: hour), town = try HomeTownAlbumTests.id(of: HomeTownAlbumTests.basel)
        for found in [Self.suggested(life), Self.suggested(life, rejected: [town])] {
            #expect(!found.contains { !$0.assetIDs.isDisjoint(with: life.photos(near: Self.basel)) }, "\(found.map(\.title))")
        }
    }

    /// „Album fürs Zuhause vorschlagen“ is on: it stays suggested, as the place it is.
    @Test func theHomeTheUserAsksForIsSuggested() {
        let found = Self.suggested(Self.moved(75)) { $0.frequentPlaces.suggestHome = true }
        #expect(found.contains { $0.kind == .frequentPlace && $0.title.contains("Basel") }, "\(found.map(\.title))")
    }

    // MARK: „Ausland“

    static func abroad(_ life: Life) -> Set<AssetID> {
        let analysis = TripDetector(calendar: Fixture.calendar).analyse(in: life.library.assets)
        return Set(SearchIndex(facts: facts(life, analysis), calendar: Fixture.calendar).search("Ausland", now: Fixture.date("2026-01-05")).ids)
    }

    /// The new country is home from the day of the move on, also on a trip within it, and was abroad before.
    @Test func theNewCountryIsHomeSinceTheMove() {
        var life = Self.moved(75)
        life.stay("2024-07-10", days: 5, at: Self.zermatt)
        let before = life.photos(near: Self.zermatt)
        life.stay("2025-11-20", days: 5, at: Self.zermatt)
        life.stay("2025-11-26", days: 3, perDay: 3, at: Self.basel, hour: 19)
        #expect(Self.abroad(life) == before)
    }

    /// The town across the border, near home, is abroad as it was.
    @Test func theTownAcrossTheBorderIsAbroad() {
        var life = Life(munichUntil: "2022-12-31", from: "2022-12-30")
        life.library = LibraryBuilder()
        life.library.daily(from: "2023-01-01", to: "2025-07-20", at: Self.konstanz, perDay: 2, hour: 19)
        life.library.daily(from: "2025-01-04", to: "2025-06-20", at: Self.kreuzlingen, perDay: 2, everyNthDay: 14, hour: 11)
        let facts = Self.facts(life, TripDetector(calendar: Fixture.calendar).analyse(in: life.library.assets))
        let across = Set(facts.filter { $0.gpsPlace?.isoCountryCode == "CH" }.map(\.id))
        #expect(across.count == 24 && Self.abroad(life) == across)
    }
}
