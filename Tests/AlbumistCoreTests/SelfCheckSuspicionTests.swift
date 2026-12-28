import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// A157, V1 to V3: which trips the self-check calls suspicious, held against the target values of A156 (research
/// `handoffs/claude-20261216-A156-SOLLWERTE.md` @61de91f5), written before any code: home at 20° N 10° E, „fern“ at 30° N
/// (about 1,112 km, at least 1 h 44 min), „nah“ at 21.2° N (133 km), „mittel“ at 23.6° N (400 km). The trips are those the
/// detection finds.
struct SelfCheckSuspicionTests {
    static let home = GeoCoordinate(latitude: 20, longitude: 10)
    static let far = GeoCoordinate(latitude: 30, longitude: 10)
    static let near = GeoCoordinate(latitude: 21.2, longitude: 10)
    static let middle = GeoCoordinate(latitude: 23.6, longitude: 10)

    struct Shot: Sendable {
        let day: Int, time: String, place: GeoCoordinate
    }

    /// A trip the detection finds, its kinds and the photos at home behind them.
    struct Finding {
        let trip: Trip, kinds: [SelfCheckKind], atHome: [AssetID]
    }

    /// A case: 120 days of daily life at home around it, without those days of June 2025 the case itself is about.
    struct Case: CustomTestStringConvertible, Sendable {
        let name: String
        /// The first and last day of the case.
        var days: ClosedRange<Int>
        /// Home on every day of the 120, also on those of the case (case 1).
        var daily = false
        var photos: [Shot] = []
        let wanted: Set<SelfCheckKind>
        var testDescription: String { name }

        func burst(_ day: Int, _ from: String, to: String, count: Int, at place: GeoCoordinate) -> [Shot] {
            let start = SelfCheckSuspicionTests.minutes(from), end = SelfCheckSuspicionTests.minutes(to)
            return (0..<count).map { i in
                let m = count == 1 ? start : start + (end - start) * i / (count - 1)
                return Shot(day: day, time: String(format: "%02d:%02d", m / 60, m % 60), place: place)
            }
        }

        func taking(_ day: Int, _ from: String, to: String, count: Int, at place: GeoCoordinate) -> Case {
            var next = self
            next.photos += burst(day, from, to: to, count: count, at: place)
            return next
        }

        func atHome(_ day: Int, _ times: String...) -> Case {
            var next = self
            next.photos += times.map { Shot(day: day, time: $0, place: SelfCheckSuspicionTests.home) }
            return next
        }

        func each(_ days: ClosedRange<Int>, _ change: (Case, Int) -> Case) -> Case { days.reduce(self, change) }
    }

    static func minutes(_ time: String) -> Int {
        let parts = time.split(separator: ":").compactMap { Int($0) }
        return parts[0] * 60 + parts[1]
    }

    static let cases: [Case] = [
        Case(name: "1 somebody else's trip", days: 10...18, daily: true, wanted: [.photosAtHomeDuringTrip])
            .each(10...18) { $0.taking($1, "09:00", to: "12:40", count: 12, at: far) },
        Case(name: "2 a jump", days: 10...10, wanted: [.jumpOnOneDay, .farDayTripBetweenPhotosAtHome])
            .atHome(10, "12:00", "12:20").taking(10, "12:05", to: "12:10", count: 6, at: far),
        Case(name: "3 photos sent", days: 10...10, wanted: [.farDayTripBetweenPhotosAtHome])
            .atHome(10, "08:00", "18:00").taking(10, "10:00", to: "11:45", count: 8, at: far),
        Case(name: "4 and 5 a shared library", days: 10...16, wanted: [.photosAtHomeDuringTrip])
            .each(10...16) { $0.taking($1, "09:00", to: "20:00", count: 6, at: far) }.each(11...15) { $0.atHome($1, "19:00") },
        Case(name: "6 photos sent on one day", days: 10...16, wanted: [])
            .each(10...16) { $0.taking($1, "09:00", to: "20:00", count: 6, at: far) }.atHome(13, "13:20", "14:00", "18:00"),
        Case(name: "7 a flight", days: 10...14, wanted: [])
            .atHome(10, "08:00", "09:00").taking(10, "13:00", to: "20:00", count: 5, at: far)
            .each(11...13) { $0.taking($1, "09:00", to: "20:00", count: 5, at: far) }.taking(14, "09:00", to: "18:00", count: 5, at: far)
            .atHome(14, "23:30"),
        Case(name: "8 a day out by car", days: 10...10, wanted: [])
            .atHome(10, "08:00", "19:00").taking(10, "10:00", to: "16:00", count: 10, at: near),
        Case(name: "9 a far day out", days: 10...10, wanted: [.farDayTripBetweenPhotosAtHome])
            .atHome(10, "06:00", "21:00").taking(10, "09:00", to: "17:00", count: 10, at: middle),
        Case(name: "10 a long trip, photos sent on two days", days: 10...23, wanted: [])
            .each(10...23) { $0.taking($1, "09:00", to: "20:00", count: 4, at: far) }.atHome(14, "19:00").atHome(20, "19:00"),
        Case(name: "11 a short trip, two evenings at home", days: 10...12, wanted: [.photosAtHomeDuringTrip])
            .each(10...12) { $0.taking($1, "10:00", to: "20:00", count: 5, at: far) }.atHome(10, "21:00").atHome(11, "21:00"),
        Case(name: "12 no photo at home meanwhile", days: 10...14, wanted: [])
            .each(10...14) { $0.taking($1, "09:00", to: "20:00", count: 5, at: far) },
    ]

    static func found(_ test: Case, answers: RecurringPlaceAnswers = .init()) -> [Finding] {
        var builder = LibraryBuilder()
        let first = Fixture.date("2025-04-15"), june = Fixture.date("2025-06-01"), day = 86_400.0
        let caseDays = test.days.map { june.addingTimeInterval(Double($0 - 1) * day) }
        for i in 0..<120 {
            let date = first.addingTimeInterval(Double(i) * day)
            if !test.daily && caseDays.contains(date) { continue }
            _ = builder.photo(at: date.addingTimeInterval(18 * 3_600), home)
            _ = builder.photo(at: date.addingTimeInterval(18 * 3_600 + 420), home)
        }
        for photo in test.photos {
            _ = builder.photo(at: june.addingTimeInterval(Double(photo.day - 1) * day + Double(minutes(photo.time)) * 60), photo.place)
        }
        let analysis = TripDetector(calendar: Fixture.calendar).analyse(in: builder.assets, places: answers)
        let facts = builder.assets.map { AssetFacts(asset: $0, atHome: analysis.atHome.contains($0.id), timeZone: Fixture.utc) }
        let suspicions = SelfCheckSuspicions(facts: facts, trips: analysis.trips, zone: Fixture.utc)
        return analysis.trips.map { Finding(trip: $0, kinds: suspicions.kinds(of: $0), atHome: suspicions.photosAtHome(during: $0)) }
    }

    @Test(arguments: cases)
    func theTargetValuesHold(_ test: Case) throws {
        let found = Self.found(test)
        #expect(found.count == 1, "one trip, \(found.count) found")
        #expect(Set(try #require(found.first).kinds) == test.wanted)
    }

    /// Case 13: a place the user is often at makes no trip, so nothing is suspicious there.
    @Test func aPlaceTheUserIsOftenAtIsNoCase() {
        let answers = RecurringPlaceAnswers().answering(true, at: Self.far, name: nil, date: Fixture.date("2025-01-01"))
        let shared = Self.cases.first { $0.name.hasPrefix("4") }
        #expect(shared.map { Self.found($0, answers: answers).isEmpty } == true)
    }

    /// What the target values leave out, each edge alone: a day trip far away with photos at home only the days around it, one
    /// that cannot be left in time, one that cannot be reached in time, and one just within the limit of „fern“.
    static let edges: [Case] = [
        Case(name: "at home the days around", days: 10...10, wanted: []).taking(10, "10:00", to: "17:00", count: 8, at: far),
        Case(name: "back too soon", days: 10...10, wanted: [.jumpOnOneDay])
            .taking(10, "09:00", to: "12:00", count: 8, at: far).atHome(10, "12:05"),
        Case(name: "there too soon", days: 10...10, wanted: [.jumpOnOneDay])
            .atHome(10, "08:55").taking(10, "09:00", to: "12:00", count: 8, at: far),
        Case(name: "not far", days: 10...10, wanted: [])
            .atHome(10, "06:00", "21:00").taking(10, "10:00", to: "17:00", count: 10, at: GeoCoordinate(latitude: 22.5, longitude: 10)),
    ]

    @Test(arguments: edges)
    func eachEdgeCountsAlone(_ test: Case) throws { try theTargetValuesHold(test) }

    /// One evening is too little however short the trip. The number of days, not of photos: ten photos at home on one evening
    /// of four days are one day; on two evenings of six days a third, of seven days less.
    @Test(arguments: [(3, [11], false), (4, [12, 12, 12], false), (6, [12, 13], true), (7, [12, 13], false)])
    func aThirdOfTheDaysCounts(days: Int, evenings: [Int], suspicious: Bool) throws {
        let start = Case(name: "days", days: 10...(9 + days), wanted: [])
            .each(10...(9 + days)) { $0.taking($1, "09:00", to: "20:00", count: 5, at: Self.far) }
        let test = evenings.enumerated().reduce(start) { $0.atHome($1.element, "19:0\($1.offset)") }
        #expect(try #require(Self.found(test).first).kinds == (suspicious ? [.photosAtHomeDuringTrip] : []))
    }

    /// During the trip means after its first photo and before its last, not in the same second.
    @Test func thePhotosAtBothEndsAreNotDuringTheTrip() throws {
        let trip = Case(name: "ends", days: 10...15, wanted: []).each(10...15) { $0.taking($1, "09:00", to: "20:00", count: 5, at: Self.far) }
        #expect(try #require(Self.found(trip.atHome(10, "09:00").atHome(15, "20:00")).first).kinds.isEmpty)
        #expect(try #require(Self.found(trip.atHome(10, "09:01").atHome(15, "19:59")).first).kinds == [.photosAtHomeDuringTrip])
    }

    /// Without a home (no photo taken there) nothing is suspicious, and an empty library has no trips.
    @Test func withoutAHomeNothingIsSuspicious() {
        var builder = LibraryBuilder()
        builder.daily(from: "2025-06-10", to: "2025-06-16", at: Self.far, perDay: 5)
        let analysis = TripDetector(calendar: Fixture.calendar).analyse(in: builder.assets)
        let suspicions = SelfCheckSuspicions(facts: builder.assets.map { AssetFacts(asset: $0) }, trips: analysis.trips, zone: Fixture.utc)
        #expect(analysis.trips.allSatisfy { suspicions.kinds(of: $0).isEmpty })
    }
}
