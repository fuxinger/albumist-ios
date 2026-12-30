import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Who gets which detection of the home (A249): whoever goes to and fro between two places keeps the one every library had
/// (`CommuterArea`), because the photos do not tell which of the two is home; all others get the new one (`HabitualArea`).
@Suite("To and fro: the detection stays as it was (A249)")
struct WeeklyReturnsTests {
    private static let munich = GeoCoordinate(latitude: 48.137, longitude: 11.575), berlin = GeoCoordinate(latitude: 52.52, longitude: 13.40)
    private static let palma = GeoCoordinate(latitude: 39.57, longitude: 2.65)
    /// A deterministic generator (SplitMix64).
    struct Numbers { var state: UInt64
        mutating func next(_ below: Int) -> Int {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return Int((mixed ^ (mixed >> 31)) % UInt64(below))
        }
    }

    private func rule(_ assets: [AssetSnapshot]) -> HomeRule { HomeRule(for: assets, calendar: Fixture.calendar) }
    /// Photo days in day numbers from Monday, 2 January 2023, after a year in Munich.
    private func library(days: Int, _ place: (Int) -> GeoCoordinate?) -> [AssetSnapshot] {
        var lib = LibraryBuilder()
        lib.daily(from: "2022-01-01", to: "2023-01-01", at: Self.munich, perDay: 1)
        for number in 0..<days {
            guard let place = place(number) else { continue }
            let date = LifePatterns.ymd(LifePatterns.day("2023-01-02", plus: number))
            lib.daily(from: date, to: date, at: place, perDay: 2)
        }
        return lib.assets
    }
    private func commute(_ number: Int, weeks: Int) -> GeoCoordinate { number < weeks * 7 && number % 7 < 5 ? Self.berlin : Self.munich }

    // MARK: Who goes to and fro

    /// Four weeks at work with the weekends at home are to and fro, three are a few trips.
    @Test(arguments: [(0, HomeRule.time), (1, .time), (3, .time), (4, .photoDays), (30, .photoDays), (60, .photoDays)])
    func fourWeeksToAndFroAreEnough(weeks: Int, expected: HomeRule) {
        #expect(rule(library(days: (weeks + 20) * 7) { commute($0, weeks: weeks) }) == expected)
    }

    /// A weekend at the lake every week is, and so is every second week, every third or every month; four in 14 weeks are not.
    @Test(arguments: [([0, 1, 2, 3], HomeRule.photoDays), ([0, 2, 4, 6], .photoDays), ([0, 3, 6, 9], .photoDays), ([0, 4, 8, 12], .photoDays),
                      ([0, 1, 2, 13], .time), ([0, 5, 10, 15], .time), ([0, 1, 14, 15], .time)])
    func howCloseTheWeeksAre(there: [Int], expected: HomeRule) {
        #expect(rule(library(days: 20 * 7) { there.contains($0 / 7) && $0 % 7 > 4 ? Self.berlin : Self.munich }) == expected)
    }

    /// Everyone else: a move, five holidays at one place, a round trip with a hotel to come back to, five weeks somewhere, and no photo at all.
    @Test func allOthersGetTheNewDetection() {
        #expect(rule(library(days: 300) { $0 < 100 ? Self.munich : Self.berlin }) == .time)
        #expect(rule(library(days: 5 * 60) { $0 % 60 < 14 ? Self.palma : Self.munich }) == .time)
        #expect(rule(library(days: 40) { $0 > 20 ? Self.munich : $0 % 2 == 0 ? Self.berlin : Self.palma }) == .time)
        #expect(rule(library(days: 80) { (10..<45).contains($0) ? Self.berlin : Self.munich }) == .time)
        #expect(rule([]) == .time && rule(library(days: 0) { _ in nil }) == .time)
    }

    /// Two towns 45 km apart are two places; a town and its suburb 15 km away are one.
    @Test(arguments: [(15.0, HomeRule.time), (45, .photoDays)])
    func aSuburbIsNoOtherPlace(distance: Double, expected: HomeRule) {
        let other = GeoCoordinate(latitude: Self.munich.latitude, longitude: Self.munich.longitude + distance / (111.2 * cos(48.137 * .pi / 180)))
        #expect(rule(library(days: 140) { $0 % 7 < 5 ? other : Self.munich }) == expected)
    }

    // MARK: It does not go back and forth

    /// Day by day as the library grows, through holidays, a commute and a move: the detection changes once, and never back.
    @Test(arguments: [UInt64(1), 2, 3, 4, 5, 6, 7, 8])
    func aGrowingLibraryChangesItOnce(seed: UInt64) {
        var numbers = Numbers(state: seed)
        let start = numbers.next(20) * 7, weeks = 2 + numbers.next(8), holiday = numbers.next(200)
        let assets = library(days: 300) { number in
            if (holiday..<holiday + 9).contains(number) { return Self.palma }
            if (start..<start + weeks * 7).contains(number) { return numbers.next(10) < 7 ? commute(number - start, weeks: weeks) : nil }
            return number % 3 == 0 ? (number > 250 ? Self.berlin : Self.munich) : nil
        }
        let found = stride(from: 0, through: assets.count, by: 2).map { rule(Array(assets.prefix($0))) }
        #expect(zip(found, found.dropFirst()).count { $0 != $1 } <= 1 && found.first == .time)
    }

    /// 40 times five photos more, at one of three places and at any time, in the library of a commute of a few weeks: it stays one.
    @Test(arguments: [4, 6, 12])
    func aFewPhotosMoreDoNotTakeItBack(weeks: Int) {
        let assets = library(days: (weeks + 10) * 7) { commute($0, weeks: weeks) }
        var numbers = Numbers(state: UInt64(weeks)), changed = 0
        for _ in 0..<40 {
            var more = assets
            for index in 0..<5 {
                let day = LifePatterns.day("2023-01-02", plus: numbers.next((weeks + 10) * 7))
                more.append(AssetSnapshot(id: AssetID("more-\(index)"), kind: .image, creationDate: day.addingTimeInterval(Double(numbers.next(86_400))),
                                          location: [Self.munich, Self.berlin, Self.palma][numbers.next(3)]))
            }
            more.sort { ($0.creationDate!, $0.id) < ($1.creationDate!, $1.id) }
            changed += rule(more) == .photoDays ? 0 : 1
        }
        #expect(changed == 0)
    }
}
