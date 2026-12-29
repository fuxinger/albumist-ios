import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// When the sun widget shows what (A254, E30-203).
@Suite("Sun widget: the sun's day at home, and the moon")
struct SunWidgetDayTests {
    static let berlin = GeoCoordinate(latitude: 52.52, longitude: 13.405), tromso = GeoCoordinate(latitude: 69.65, longitude: 18.96)

    static func calendar(_ zone: String) throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        return calendar
    }

    static func date(_ calendar: Calendar, _ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)))
    }

    @Test("Sunrise and sunset are right to two minutes", arguments: [(12, 29, 8 * 60 + 17, 16 * 60), (6, 21, 4 * 60 + 43, 21 * 60 + 33)])
    func times(_ month: Int, _ day: Int, _ rise: Int, _ set: Int) throws {
        let calendar = try Self.calendar("Europe/Berlin"), noon = try Self.date(calendar, 2026, month, day)
        let today = SunWidgetDay(holding: noon, home: Self.berlin, calendar: calendar)
        func minutes(_ date: Date?) throws -> Double { try #require(date).timeIntervalSince(calendar.startOfDay(for: noon)) / 60 }
        #expect(abs(try minutes(today.sunrise) - Double(rise)) <= 2)
        #expect(abs(try minutes(today.sunset) - Double(set)) <= 2)
    }

    @Test("Every moment of the day has its picture, in order, and the day begins and ends with the night", arguments: [
        (2026, 12, 29), (2026, 6, 21), (2027, 3, 28), (2027, 10, 31), (2028, 2, 29),
    ])
    func steps(_ year: Int, _ month: Int, _ day: Int) throws {
        let calendar = try Self.calendar("Europe/Berlin"), noon = try Self.date(calendar, year, month, day)
        let today = SunWidgetDay(holding: noon, home: Self.berlin, calendar: calendar)
        #expect(today.steps.first?.starts == calendar.startOfDay(for: noon))
        #expect(today.steps.map(\.picture) == [0, 1, 2, 3, 4, 5, 6, 7, 0])
        #expect(zip(today.steps, today.steps.dropFirst()).allSatisfy { $0.starts < $1.starts })
        #expect(try #require(today.steps.last).starts < today.end)
        #expect(today.step(at: noon).picture == 4 || today.step(at: noon).picture == 3)
        #expect(today.step(at: today.start - 60).picture == 0 && today.step(at: today.end).picture == 0)
        #expect(SunWidgetDay.pictures.count == 8 && today.steps.allSatisfy { SunWidgetDay.pictures.indices.contains($0.picture) })
    }

    @Test("Before sunrise it says when the sun comes, by day until when it shines, afterwards when it comes back")
    func words() throws {
        let calendar = try Self.calendar("Europe/Berlin"), noon = try Self.date(calendar, 2026, 12, 29)
        let today = SunWidgetDay(holding: noon, home: Self.berlin, calendar: calendar)
        let tomorrow = SunWidgetDay(holding: noon + 86_400, home: Self.berlin, calendar: calendar)
        let rise = try #require(today.sunrise), set = try #require(today.sunset), next = try #require(tomorrow.sunrise)
        #expect(today.words(at: today.start) == .from(rise))
        #expect(today.words(at: rise) == .until(set) && today.words(at: set - 1) == .until(set))
        guard case .from(let said) = today.words(at: set) else { return #expect(Bool(false), "Nothing is said after sunset.") }
        #expect(abs(said.timeIntervalSince(next)) < 3)
    }

    @Test("Where the sun stays down it is night, where it stays up it is day, and no time is named")
    func arctic() throws {
        let calendar = try Self.calendar("Europe/Oslo")
        let winter = SunWidgetDay(holding: try Self.date(calendar, 2026, 12, 29), home: Self.tromso, calendar: calendar)
        #expect(winter.steps.map(\.picture) == [0] && winter.words(at: winter.start) == nil && winter.sunrise == nil)
        let summer = SunWidgetDay(holding: try Self.date(calendar, 2026, 6, 21), home: Self.tromso, calendar: calendar)
        #expect(summer.steps.first?.picture == 1 && summer.words(at: summer.start + 43_200) == nil)
        #expect(summer.steps.allSatisfy { $0.starts >= summer.start })
    }

    @Test("Without a home, or far away from it, the sun shines from seven to seven and no time is named", arguments: ["Asia/Tokyo", "America/New_York", nil])
    func away(_ zone: String?) throws {
        let calendar = try Self.calendar(zone ?? "Europe/Berlin"), noon = try Self.date(calendar, 2026, 12, 29)
        let today = SunWidgetDay(holding: noon, home: zone == nil ? nil : Self.berlin, calendar: calendar)
        #expect(today.sunrise == nil && today.words(at: noon) == nil)
        #expect(today.step(at: try Self.date(calendar, 2026, 12, 29, 6, 59)).picture == 0)
        #expect(today.step(at: try Self.date(calendar, 2026, 12, 29, 7, 0)).picture == 1)
        #expect(today.step(at: try Self.date(calendar, 2026, 12, 29, 19, 0)).picture == 0)
    }

    @Test("The moon's age is right to a day", arguments: [
        // Full moons and new moons, UTC.
        (2026, 11, 24, 14, 53, 0.0), (2026, 12, 24, 1, 28, 0), (2027, 1, 7, 20, 24, 14.77), (2027, 1, 22, 12, 17, 0),
    ])
    func age(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ age: Double) throws {
        let date = try Self.date(try Self.calendar("UTC"), year, month, day, hour, minute)
        #expect(abs((SunWidgetMoon.age(on: date) - age).remainder(dividingBy: SunWidgetMoon.month)) < 1)
        #expect((0..<SunWidgetMoon.month).contains(SunWidgetMoon.age(on: date)))
    }

    @Test("The full moon is bright, the new moon dark, and it wanes from the right as seen from the north")
    func phases() {
        let map = FilmPlane(width: 8, height: 4, values: Array(repeating: 0.5, count: 32))
        func side(_ age: Double) -> (left: Float, right: Float) {
            let face = SunWidgetMoon.face(map: map, age: age, points: 40, tilt: 0)
            return (face.values[20 * 40 + 6], face.values[20 * 40 + 33])
        }
        #expect(side(0).left > 0.5 && side(0).right > 0.5)
        #expect(side(7.4).left > side(7.4).right * 3)
        #expect(side(22).right > side(22).left * 3)
        #expect(side(14.77).left < 0.15 && side(14.77).right < 0.15)
    }

    @Test("The date on the moon can be read in every phase: 4 to 1 for all but its thin seam", arguments: Array(stride(from: 0.0, to: 29.5, by: 1.5)))
    func ink(_ age: Double) {
        let map = FilmPlane(width: 8, height: 4, values: Array(repeating: 0.5, count: 32)), night: Float = 0.02
        let face = SunWidgetMoon.face(map: map, age: age, points: 60), ink = SunWidgetMoon.ink(age: age, points: 60)
        var weak = 0, count = 0
        for v in 12..<46 {
            for u in 10..<50 {
                let at = v * 60 + u, dark = ink.values[at], ground = min(face.values[at] * 1.18, 1) + night, written = dark * 0.012 + (1 - dark) * 0.95
                count += 1
                if (max(ground, written) + 0.05) / (min(ground, written) + 0.05) < 4 { weak += 1 }
            }
        }
        #expect(Double(weak) / Double(count) < 0.08, "\(weak) of \(count) points")
    }
}
