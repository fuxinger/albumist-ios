import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

// MARK: - A second place near home, blocks at home (Fable, round 2 on Z223)

/// Where no habitual place is around a stay, the place the user was at most in the year before and after it decides
/// (`HabitualArea`, Z223). A second place within the home radius makes a stay at home, not away from a far one.
extension TripShortStaysAwayTests {
    /// A second place 20 km from home (family, work), photographed in blocks of four days every 40 days, a photo at home
    /// every 14 (or 30) days, four (or five) holidays of ten (or eight) days a year in Paris, over two years. The days
    /// at the second place are never a trip: when only places beyond the home radius counted, they were six „trips“
    /// there, with a question about Munich (Fable, round 2: 71 of 213 photos near home on trips).
    @Test(arguments: [(14, 4, 10), (30, 5, 8)])
    func aSecondPlaceNearHomeIsNoTrip(homeEvery: Int, holidays: Int, length: Int) {
        let second = north(of: Places.munich, km: 20)
        func at(_ day: Int, hour: Int = 10) -> Date { Fixture.date("2023-01-01").addingTimeInterval(Double(day * 86_400 + hour * 3_600)) }
        let starts = (0..<(holidays * 2)).map { 10 + 660 * $0 / (holidays * 2) }
        var away = Set(starts.flatMap { $0..<($0 + length) })
        let secondDays = stride(from: 25, to: 720, by: 40).flatMap { ($0..<($0 + 4)).filter { !away.contains($0) } }
        away.formUnion(secondDays)
        var lib = LibraryBuilder()
        var nearHome = stride(from: 0, through: 730, by: homeEvery).filter { !away.contains($0) }.map { lib.photo(at: at($0), Places.munich) }
        for day in secondDays { for hour in 10..<13 { nearHome.append(lib.photo(at: at(day, hour: hour), second)) } }
        for start in starts { for day in start..<(start + length) { for hour in 10..<18 { _ = lib.photo(at: at(day, hour: hour), Places.paris) } } }
        let analysis = detector.analyse(in: lib.assets)
        #expect(Set(nearHome).isDisjoint(with: Set(analysis.trips.flatMap(\.geotaggedAssetIDs))))
        #expect(asked(analysis)["München"] == nil)
    }

    /// A home photographed in blocks of three days, holidays in Paris and short trips elsewhere (Fable's world of seed
    /// 366, round 2): every Paris photo is on a trip. Not yet (Befund Z278): every home photo at home. Paris is the
    /// place the user was at most in the years around two of the blocks, and without them on its side home loses.
    @Test func blocksAtHomeBetweenHolidaysAreNoTrips() {
        let timeline = "Mün0-2 Par30-36 Mün55-57 Gar78 Mün116 Wie117-120 Aug132 Par143-149 Mün162-164 Mün222-224 Gar237 Gar239 Par258-264 "
            + "Mün270-272 Gar285 Bar290-293 Ham324-327 Par376-382 Gar398 Mün430-432 Aug435 Bar447-449 Mün471-473 Par496-502 Aug523 "
            + "Mün533-535 Bar536-540 Gar588 Mün589-591 Par614-620 Mün632-634 Gar658 Gar665 Mün690-692"
        let towns = ["Mün": Places.munich, "Par": Places.paris, "Gar": Places.garmisch, "Wie": Places.vienna, "Aug": Places.augsburg,
                     "Bar": Places.barcelona, "Ham": Places.hamburg]
        var lib = LibraryBuilder()
        var ids: [String: Set<AssetID>] = [:]
        for part in timeline.split(separator: " ") {
            let town = String(part.prefix(3)), range = part.dropFirst(3).split(separator: "-").map { Int($0)! }
            for day in range[0]...(range.last ?? range[0]) {
                for photo in 0..<(["Mün": 2, "Par": 8][town] ?? 5) {
                    let date = Fixture.date("2023-01-01").addingTimeInterval(Double(day * 86_400 + (10 + photo) * 3_600))
                    ids[town, default: []].insert(lib.photo(at: date, towns[town]!))
                }
            }
        }
        let analysis = detector.analyse(in: lib.assets)
        let onTrips = Set(analysis.trips.flatMap(\.geotaggedAssetIDs))
        withKnownIssue("Z278: two blocks at home are „trips“ home, without a question") {
            #expect(ids["Mün"]!.isDisjoint(with: onTrips))
            #expect(ids["Mün"]!.isSubset(of: analysis.atHome))
        }
        #expect(ids["Par"]!.isSubset(of: onTrips))
    }
}
