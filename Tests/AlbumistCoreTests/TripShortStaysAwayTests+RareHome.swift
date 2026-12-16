import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

// MARK: - A home with few photo days (Z223, Z228)

/// Holidays where home has too few photo days to be habitual (Z223), or is photographed only in a few blocks a
/// year (Z228). A short stay away needed the same habitual place right before and after it; such a home was
/// habitual around none or only some of the stays, so they were no trips and Albumist did not ask, against
/// „Nie ausblenden, nachfragen“ (Fuchs 15.12.2026, E30-53). Now, where no habitual place is around a stay, the place
/// of the nearest photo day elsewhere counts, the same on both sides, when the user was there at least as much as at
/// the stay's place in the year before and in the year after the stay, and more in one of them (`HabitualArea`).
/// The values are ChatGPT's reference H5 (research repository, `kampagnen/linux/referenz-v1/H5-Z223-Z228.md`).
extension TripShortStaysAwayTests {
    /// Munich photographed in three blocks of three days (two photos a day), and three short visits to Rome in
    /// between, eight photos a day (Z228, reference world z207-2; `[3, 2, 2]` is the pattern of seed 967). The
    /// visits are time away, and Munich is home: no „trip“ there. Before, Rome was habitual around its visits,
    /// and the stretches in Munich were the trips.
    @Test(arguments: [[2, 2, 2], [3, 2, 2]])
    func threeShortVisitsWithAHomePhotographedInBlocksAreAwayFromHome(romeDays: [Int]) {
        var lib = LibraryBuilder()
        let blocks = [("2023-12-08", "2023-12-10"), ("2024-07-12", "2024-07-14"), ("2024-12-06", "2024-12-08")]
        let atHome = blocks.flatMap { lib.daily(from: $0.0, to: $0.1, at: Places.munich, perDay: 2, hour: 18) }
        for (first, days) in zip(["2024-01-19", "2024-03-15", "2024-06-07"], romeDays) {
            lib.daily(from: first, to: LifePatterns.ymd(LifePatterns.day(first, plus: days - 1)), at: Places.rome, perDay: 8, hour: 9)
        }
        let analysis = detector.analyse(in: lib.assets)
        #expect(tripsByTown(analysis) == ["Rom": 3])
        #expect(analysis.trips.map(\.geotaggedAssetIDs.count) == romeDays.map { $0 * 8 })
        #expect(Set(atHome).isSubset(of: analysis.atHome))
    }

    /// ChatGPT's grid of the reference H5 (Z223): a photo at home on every `every`th day of 2024, and `holidays`
    /// holidays of eight days in Paris spread over the year, eight photos a day. Every holiday photo is on a trip,
    /// none in Munich, and Albumist asks about Paris. Where Paris has more days around its photo days than home in
    /// the year around the holidays, every count picks Paris: whether the holidays are trips there is Fuchs' card
    /// of 16.12.2026, until then a known issue.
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
        let open: Set<[Int]> = [[14, 10], [21, 7], [21, 9], [21, 10], [30, 6], [30, 7], [30, 8], [30, 9], [30, 10]]
        withKnownIssue("Z223: Paris has more days around its photo days than home (Fuchs' card 16.12.2026)") {
            #expect(Set(analysis.trips.flatMap(\.geotaggedAssetIDs)) == inParis)
            #expect(Set(tripsByTown(analysis).keys) == ["Paris"])
            #expect(asked(analysis)["Paris"] != nil)
        } when: {
            open.contains([every, holidays])
        }
    }
}
