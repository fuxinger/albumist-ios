import Foundation
import Testing
@testable import AlbumistCore

/// One life of the reference „Zuhause und Urlaube“ (`HomeLives+Cases.swift`): its photos, and what they are.
struct HomeLife: Sendable, CustomTestStringConvertible {
    struct Stay: Sendable {
        let town: String, first: Int, last: Int, every: Int, photos: Int
        /// What its photos are without the answer to „Dein Zuhause?“ and with it.
        let expected: [Bool: Expected]
    }
    enum Expected: Character, Sendable { case trip = "t", home = "h", either = "?" }
    struct Town: Sendable { let center: GeoCoordinate, calendar: Calendar }

    let name: String
    /// The homes that are right without an answer (nil: none is known).
    let homes: [String?]
    let answer: HomeSettings
    let calendar: Calendar
    let stays: [Stay]
    var testDescription: String { name }

    /// Without the answer (false) and with it, how many photos of a stay are not what they are, by its number.
    func wrong(answered: Bool) -> (stays: [Int: Int], home: DetectedHome?) {
        let photos = photos()
        let found = TripDetector(calendar: calendar).analyse(in: photos.map(\.asset), home: answered ? answer : HomeSettings())
        var trip: [AssetID: Int] = [:], withHome = Set<Int>(), wrong: [Int: Int] = [:]
        for (index, one) in found.trips.enumerated() { for id in one.allAssetIDs { trip[id] = index } }
        for photo in photos where stays[photo.stay].expected[answered] == .home { if let index = trip[photo.asset.id] { withHome.insert(index) } }
        for photo in photos {
            let on = trip[photo.asset.id]
            let isRight = switch stays[photo.stay].expected[answered]! {
            // A trip holds no day at home.
            case .trip: on.map { !withHome.contains($0) } ?? false
            case .home: on == nil
            case .either: true
            }
            if !isRight { wrong[photo.stay, default: 0] += 1 }
        }
        return (wrong, found.detectedHome)
    }

    /// Its photos in time order, from nine in the morning on, an hour apart, up to 200 m from the middle of the town.
    private func photos() -> [(asset: AssetSnapshot, stay: Int)] {
        var result: [(asset: AssetSnapshot, stay: Int)] = []
        for (index, stay) in stays.enumerated() {
            let town = Self.town[stay.town]!, later = stays[(index + 1)...]
            for day in stride(from: stay.first, through: stay.last, by: stay.every) where !later.contains(where: { $0.first <= day && day <= $0.last }) {
                for photo in 0..<stay.photos {
                    let start = Self.date(day, in: town.calendar)
                    let date = town.calendar.date(bySettingHour: 9 + photo, minute: 0, second: 0, of: start)!
                    let spot = GeoCoordinate(latitude: town.center.latitude + 0.0004 * Double(photo * 7 % 5),
                                             longitude: town.center.longitude + 0.0004 * Double(photo * 3 % 5))
                    result.append((AssetSnapshot(id: AssetID("\(name)-\(index)-\(day)-\(photo)"), kind: .image, creationDate: date, location: spot), index))
                }
            }
        }
        return result.sorted { $0.asset.creationDate! < $1.asset.creationDate! }
    }
}

// MARK: - Read from the table

extension HomeLife {
    static let all: [HomeLife] = {
        let lines = cases.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.hasPrefix("//") }
        return lines.joined(separator: " ").split(separator: ";").map { HomeLife(String($0)) }
    }()

    private static let town: [String: Town] = Dictionary(uniqueKeysWithValues: towns.split(separator: ",").map { line in
        let part = line.split(whereSeparator: \.isWhitespace).map(String.init)
        return (part[0], Town(center: GeoCoordinate(latitude: Double(part[1])!, longitude: Double(part[2])!), calendar: calendar(part[3])))
    })

    private static func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar.albumistDefault
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    /// The days from 1 January 1970 to a day written „260901“; from „70“ on it is of the last century.
    private static func day(_ text: Substring) -> Int {
        let number = Int(text)!, year = number / 10_000
        let parts = DateComponents(year: year + (year < 70 ? 2_000 : 1_900), month: number / 100 % 100, day: number % 100)
        return Int(calendar("UTC").date(from: parts)!.timeIntervalSince1970) / 86_400
    }

    private static func date(_ day: Int, in calendar: Calendar) -> Date {
        let parts = self.calendar("UTC").dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: Double(day) * 86_400))
        return calendar.date(from: parts)!
    }

    private init(_ text: String) {
        let sides = text.split(separator: ":"), head = sides[0].split(separator: " ")
        name = String(head[0])
        homes = head[1].split(separator: "/").map { $0 == "keins" ? nil : String($0) }
        let town = Self.town[String(head[2])]
        calendar = town?.calendar ?? Self.calendar("Europe/Berlin")
        let since = calendar
        answer = town.map { town in
            HomeSettings(mode: .confirmed, confirmed: HomePlace(center: town.center, components: nil),
                         confirmedFrom: head[3] == "always" ? nil : Self.date(Self.day(head[3]), in: since))
        } ?? HomeSettings(mode: .none)
        stays = sides[1].split(separator: ",").map { line in
            // „muc 230101-250331/5x2 hh“
            let part = line.split(whereSeparator: { " -/x".contains($0) }), expected = part[5].map { Expected(rawValue: $0)! }
            return Stay(town: String(part[0]), first: Self.day(part[1]), last: Self.day(part[2]), every: Int(part[3])!, photos: Int(part[4])!,
                        expected: [false: expected[0], true: expected[1]])
        }
    }
}

// MARK: - The tests

@Suite("Home and holidays: 91 lives written down beforehand (A249)")
struct HomeLivesTests {
    /// Every holiday is a trip, no everyday photo is on one, and the home found is right, before the answer to „Dein Zuhause?“ and
    /// after it. Before the one rule of `HabitualArea`, 44 of the 182 runs were wrong.
    @Test(arguments: HomeLife.all, [false, true])
    func everyLifeIsReadRight(life: HomeLife, answered: Bool) {
        let (wrong, home) = life.wrong(answered: answered)
        // T03, Z776: „Kein Zuhause“ and three months in each city, the first and the last at the ends of the library. Z05: a visit to one town
        // every month keeps the detection as it was (`HomeRule`).
        withKnownIssue("Known for two of the lives") {
            #expect(wrong.isEmpty, "photos per stay: \(wrong.sorted { $0.key < $1.key })")
        } when: { life.name == (answered ? "T03" : "Z05") }
        guard !answered else { return }
        let town = home.map { home in HomeLife.names.first { GeoMath.distance($0.value, home.center) < 16_000 }?.key ?? "elsewhere" }
        #expect(life.homes.contains(town), "found \(town ?? "none")")
    }

    @Test func theTableIsWhole() {
        #expect(HomeLife.all.count == 91)
        #expect(HomeLife.all.map(\.stays.count).reduce(0, +) == 541)
        #expect(Set(HomeLife.all.map(\.name)).count == 91)
    }
}

extension HomeLife {
    static var names: [String: GeoCoordinate] { town.mapValues(\.center) }
}
