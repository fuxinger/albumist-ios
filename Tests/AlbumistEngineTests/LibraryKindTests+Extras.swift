import Foundation
import AlbumistCore
import AlbumistTestSupport

/// What some libraries of `LibraryKindTests` hold besides the user's trips and everyday life.
extension LibraryKindTests.Maker {
    typealias Scene = LibraryKindTests.Scene
    typealias Plan = LibraryKindTests.Plan

    /// Whether a stretch of days keeps `margin` days from every planned trip.
    func isFree(_ days: Range<Int>, of plans: [Plan], margin: Int = 5) -> Bool {
        days.lowerBound >= 0 && days.upperBound < totalDays
            && plans.allSatisfy { days.upperBound + margin <= $0.start || $0.end + margin <= days.lowerBound }
    }

    // MARK: Photos of somebody else

    /// Two to five times somebody far away sends or shares photos of some days, while the user takes photos at home on
    /// the same days (a shared library, E30-76). They stay a suggestion; whose trip it was, only the user knows.
    mutating func foreignVisits(_ plans: [Plan], _ scene: inout Scene) {
        let places = far(from: 0)
        for _ in 0..<number(2...5) {
            let start = number(10...(totalDays - 20)), days = number(2...7)
            guard isFree(start..<(start + days), of: plans), let place = places.randomElement(using: &random) else { continue }
            var visit = Set<AssetID>()
            for day in start..<(start + days) {
                for _ in 0..<number(2...10) {
                    visit.insert(photos.photo(at: moment(day, 8...22, place.city), place.city.place, jitterMeters: 5_000))
                }
                // At home on each of these days, whatever `everyday` adds.
                for _ in 0..<number(1...3) { _ = photos.photo(at: moment(day, 7...21, home), home.place, jitterMeters: 90) }
            }
            scene.foreign.append(visit)
            scene.unsettled.formUnion(visit)
        }
    }

    // MARK: A second home

    /// Every weekend, or every other one, two or three days at the second home, and never just before or after a trip.
    /// Without the user's answer to „Bist du hier öfter?“ nobody knows whether these are trips (E30-53, E30-72).
    mutating func secondHome(_ plans: [Plan], _ scene: inout Scene) {
        scene.second = other
        let rhythm = chance(0.5) ? 7 : 14, length = number(2...3)
        for start in stride(from: number(5...12), to: totalDays - length, by: rhythm) {
            guard isFree(start..<(start + length), of: plans, margin: 3), !chance(0.1) else { continue }
            var dates: [Date] = []
            for offset in 0..<length {
                let hours: ClosedRange<Double> = offset == 0 ? 17...22 : (offset == length - 1 ? 7...12 : 8...22)
                for _ in 0..<number(1...4) {
                    let date = moment(start + offset, hours, other)
                    scene.unsettled.insert(photos.photo(at: date, other.place, jitterMeters: 90))
                    dates.append(date)
                }
            }
            if let first = dates.min(), let last = dates.max() { away.append(LibraryKindTests.Away(first: first, last: last, place: other.place)) }
        }
    }

    // MARK: A camera with a wrong clock

    /// On some trips a second camera whose clock is wrong by up to twelve hours took part of the photos of the whole days;
    /// one whose clock starts anew on 1.1.2000 took some without a place or at home; and one a year behind took a few at a
    /// destination, on days on which the user was at home.
    mutating func wrongClock(_ plans: [Plan], _ trips: inout [RandomLibraryTests.PlannedTrip], _ scene: inout Scene) {
        for (index, plan) in plans.enumerated() where chance(0.7) && trips.indices.contains(index) {
            guard let place = plan.first else { continue }
            let hours = Double(number(1...12)) * (chance(0.5) ? 1 : -1)
            for day in (plan.start + 1)..<(plan.end - 1) {
                for _ in 0..<number(2...8) {
                    let date = moment(day, 7...23.5, place.city).addingTimeInterval(hours * 3_600)
                    trips[index].photos.append(photos.photo(at: date, place.city.place, jitterMeters: 5_000))
                }
            }
        }
        let isPlaced = chance(0.5)
        for minute in 0..<number(0...20) {
            _ = photos.photo(at: Fixture.date("2000-01-01").addingTimeInterval(Double(minute) * 60), isPlaced ? home.place : nil,
                             jitterMeters: 90)
        }
        guard let plan = plans.last(where: { isFree(($0.start - 365)..<($0.end - 365), of: plans) }), let place = plan.first else { return }
        for _ in 0..<number(3...12) {
            let date = moment(plan.start + 1 - 365, 7...23.5, place.city)
            scene.unsettled.insert(photos.photo(at: date, place.city.place, jitterMeters: 5_000))
        }
    }
}
