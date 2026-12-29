import Foundation
import Testing
@testable import AlbumistSunWidget

/// What the sun widget shows from when on, which appointment it names, and what lies in the folder it shares with Albumist (A254, E30-203).
@Suite("Sun widget: its timeline, its appointments, its folder")
struct SunWidgetTimelineTests {
    typealias Event = SunWidgetAppointments.Event

    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin") ?? .gmt
        return calendar
    }()

    /// Tuesday, 29 December 2026.
    static func at(_ hour: Int, _ minute: Int = 0, day: Int = 29) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)) ?? .distantPast
    }

    static func event(_ title: String, _ hour: Int, _ minute: Int = 0, day: Int = 29, isOff: Bool = false) -> Event {
        Event(title: title, starts: at(hour, minute, day: day), ends: at(hour, minute, day: day) + 3600, isOff: isOff)
    }

    static func day(_ number: Int) -> SunWidgetPlan.Day {
        let rise = at(8, 17, day: number), set = at(16, 0, day: number)
        return .init(starts: at(0, day: number), ends: calendar.date(byAdding: .day, value: 1, to: at(0, day: number)) ?? set, sunrise: rise, sunset: set,
                     next: rise + 86_400, steps: [.init(starts: at(0, day: number), picture: 0), .init(starts: rise, picture: 1),
                                                  .init(starts: at(12, day: number), picture: 4), .init(starts: set, picture: 0)])
    }

    static func scene(_ name: String) -> SunWidgetPlan.Scene {
        let box = SunWidgetPlan.Box(x: 0, y: 0, width: 1, height: 1), picture = SunWidgetPlan.Picture(x: 0.5, y: 0.5, sun: box, front: box, isNight: false)
        return .init(name: name, trip: .init(id: "t1", firstDay: 20_000, title: "Toskana", month: at(12)),
                     pictures: Array(repeating: picture, count: SunWidgetPlan.allPictures))
    }

    static let plan = SunWidgetPlan(days: (28...31).map(day), scenes: [.large: [scene("a"), scene("b")], .medium: [scene("c")], .small: [scene("d")]],
                                    firstDay: at(0))

    static func answer(_ now: Date, _ size: SunWidgetSize = .large, plan: SunWidgetPlan? = plan, sunk: Date? = nil,
                       events: [Event] = []) -> SunWidgetTimeline.Answer {
        SunWidgetTimeline.answer(at: now, size: size, plan: plan, sunk: sunk, events: events, calendar: calendar)
    }

    // MARK: Timeline

    @Test("It changes with the sun, says when the sun sets, and asks again before it runs out")
    func day() {
        let answer = Self.answer(Self.at(9))
        #expect(answer.entries.map(\.date) == [Self.at(9), Self.at(12), Self.at(16)])
        #expect(answer.entries.map(\.picture) == [1, 4, 0])
        #expect(answer.entries.map(\.sun) == [.until(Self.at(16)), .until(Self.at(16)), .from(Self.at(8, 17) + 86_400)])
        #expect(answer.again == Self.at(0, day: 30))
        #expect(answer.entries.allSatisfy { $0.scene?.name == "a" && !$0.isSunk && $0.line == nil })
        #expect(Self.answer(Self.at(3)).entries[0].sun == .from(Self.at(8, 17)))
    }

    @Test("Never more than three entries at once, also with many appointments, and none is left out: iOS asks again at the next one")
    func few() {
        let events = (10...20).map { Self.event("Termin \($0)", $0, 30) }, answer = Self.answer(Self.at(9), events: events)
        #expect(answer.entries.map(\.date) == [Self.at(9), Self.at(10, 30), Self.at(11, 30)])
        #expect(answer.again == Self.at(12))
        #expect(answer.entries.map(\.line?.title) == ["Termin 10", "Termin 11", "Termin 12"])
    }

    @Test("Every day has its photo; once they are used up they come again")
    func scenes() {
        #expect([29, 30, 31].map { Self.answer(Self.at(9, day: $0)).entries[0].scene?.name } == ["a", "b", "a"])
        // The iPhone's clock was set back before the first day.
        #expect(Self.answer(Self.at(9, day: 28)).entries[0].scene?.name == "b")
        #expect(Self.plan.daysLeft(.large, at: Self.at(9), calendar: Self.calendar) == 2)
        #expect(Self.plan.daysLeft(.large, at: Self.at(9, day: 31), calendar: Self.calendar) == 0)
    }

    @Test("After a tap the sun stays down for a minute and rises by itself; the small one never sets")
    func tap() {
        let tapped = Self.at(9), answer = Self.answer(tapped + 1, sunk: tapped)
        #expect(answer.entries.map(\.isSunk) == [true, false, false])
        #expect(answer.entries[1].date == tapped + 60)
        #expect(Self.answer(tapped + 60, sunk: tapped).entries.allSatisfy { !$0.isSunk })
        #expect(Self.answer(tapped - 5, sunk: tapped).entries.allSatisfy { !$0.isSunk }, "A clock set back must not leave the sun down.")
        #expect(Self.answer(tapped + 1, .small, sunk: tapped).entries.allSatisfy { !$0.isSunk })
    }

    @Test("Without a plan, with one of another version, an empty one or one that ended, it says so and asks again within the hour")
    func nothing() {
        var other = Self.plan, empty = Self.plan, broken = Self.plan
        other.version = 99
        empty.scenes = [:]
        broken.scenes["large"]?[0].pictures.removeLast()
        for (plan, now) in [(nil, Self.at(9)), (other, Self.at(9)), (empty, Self.at(9)), (broken, Self.at(9)), (Self.plan, Self.at(9) + 90 * 86_400)] {
            let answer = Self.answer(now, plan: plan)
            #expect(answer.entries.count == 1 && answer.entries[0].scene == nil && answer.again == now + 3600)
        }
    }

    // MARK: Appointments

    @Test("It names the next appointment of today, then one of the whole day, then tomorrow's first")
    func appointments() {
        let whole = Event(title: "Lenas Geburtstag", starts: Self.at(0), ends: Self.at(0, day: 30), isAllDay: true)
        let events = [Self.event("Essen", 19), Self.event("Zahnarzt", 10), Self.event("Zug nach Wien", 8, 15, day: 30), whole]
        func next(_ hour: Int, _ events: [Event]) -> SunWidgetAppointments.Line? {
            SunWidgetAppointments.next(of: events, at: Self.at(hour), calendar: Self.calendar)
        }
        #expect(next(9, events) == .init(title: "Zahnarzt", starts: Self.at(10), isTomorrow: false))
        #expect(next(10, events)?.title == "Essen", "The one that has begun is no longer the next.")
        #expect(next(20, events) == .init(title: "Lenas Geburtstag", starts: nil, isTomorrow: false))
        #expect(next(20, Array(events.dropLast())) == .init(title: "Zug nach Wien", starts: Self.at(8, 15, day: 30), isTomorrow: true))
        #expect(next(20, []) == nil && next(20, [Self.event("Übermorgen", 9, day: 31)]) == nil)
    }

    @Test("It leaves out what is called off or has no name, and a title of many lines becomes one")
    func odd() {
        let events = [Self.event("Abgesagt", 10, isOff: true), Self.event(" \n ", 11), Self.event("Treffen\n mit   Kai", 12)]
        #expect(SunWidgetAppointments.next(of: events, at: Self.at(9), calendar: Self.calendar)?.title == "Treffen mit Kai")
        #expect(SunWidgetAppointments.changes(of: events, after: Self.at(9), before: Self.at(12)) == [Self.at(11)])
    }

    @Test("On the days the clocks change, today and tomorrow stay what they are", arguments: [(2027, 3, 28), (2027, 10, 31)])
    func clocks(_ year: Int, _ month: Int, _ day: Int) throws {
        func at(_ day: Int, _ hour: Int) throws -> Date {
            try #require(Self.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)))
        }
        let late = Event(title: "Spät", starts: try at(day, 23), ends: try at(day, 23) + 600)
        let next = Event(title: "Früh", starts: try at(day + 1, 1), ends: try at(day + 1, 2))
        #expect(SunWidgetAppointments.next(of: [next, late], at: try at(day, 1), calendar: Self.calendar)?.title == "Spät")
        #expect(SunWidgetAppointments.next(of: [next], at: try at(day, 1), calendar: Self.calendar)?.isTomorrow == true)
    }

    // MARK: The way into the app

    @Test("The sunken sun leads to its trip, and no other link does")
    func link() throws {
        let trip = SunWidgetPlan.Trip(id: "a b/ü&=", firstDay: 20_451, title: "Toskana", month: Self.at(12)), url = try #require(SunWidgetLink.film(of: trip))
        let read = try #require(SunWidgetLink.film(url))
        #expect(read.trip == trip.id && read.firstDay == trip.firstDay)
        for other in ["https://example.com/film?trip=1&day=2", "albumist-widget://film?trip=&day=2", "albumist-widget://film?trip=1",
                      "albumist-widget://x?trip=1&day=2"] {
            #expect(SunWidgetLink.film(try #require(URL(string: other))) == nil)
        }
    }

    // MARK: The folder

    private func folder(_ body: (SunWidgetFolder) throws -> Void) rethrows {
        let root = FileManager.default.temporaryDirectory.appending(path: "sun-widget-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try body(SunWidgetFolder(root))
    }

    @Test("What the app writes the widget reads, and pictures no plan names are gone")
    func written() throws {
        try folder { folder in
            #expect(folder.readPlan() == nil && folder.bytes == 0)
            for name in ["a", "b", "c", "d", "old"] { try folder.add(scene: name, files: [("back", 0, Data([1, 2, 3])), ("sun", 9, Data([4]))]) }
            try folder.put(Self.plan)
            #expect(folder.readPlan() == Self.plan)
            #expect(folder.hasScene("a") && !folder.hasScene("old") && folder.bytes == 16)
            #expect(try Data(contentsOf: folder.file("sun", of: 9, in: "a")) == Data([4]))
            // The same scene once more replaces the one before.
            try folder.add(scene: "a", files: [("back", 0, Data([9]))])
            #expect(try Data(contentsOf: folder.file("back", of: 0, in: "a")) == Data([9]))
            #expect(!FileManager.default.fileExists(atPath: folder.file("sun", of: 9, in: "a").path))
        }
    }

    @Test("Everything from the library can be taken away at once; the numbers of the report stay")
    func cleared() throws {
        try folder { folder in
            try folder.add(scene: "a", files: [("back", 0, Data([1]))])
            try folder.put(Self.plan)
            var record = SunWidgetRecord()
            record.loading(.large, isPrepared: true, readsCalendar: true, memory: nil)
            folder.write(record)
            try folder.clear()
            #expect(folder.readPlan() == nil && !folder.hasScene("a") && folder.bytes == 0 && folder.readRecord() == record)
            try folder.clear()
        }
    }

    @Test("A broken or a foreign file is no plan")
    func foreign() throws {
        try folder { folder in
            try folder.put(Self.plan)
            for text in ["", "{", "{\"version\":1}", String(repeating: "x", count: 9999)] {
                try Data(text.utf8).write(to: folder.root.appending(path: "plan.json"))
                #expect(folder.readPlan() == nil)
            }
        }
    }

    // MARK: The report

    @Test("A widget iOS stopped while it drew is counted, one that drew is not")
    func record() {
        var record = SunWidgetRecord()
        #expect(record.line == "sun widget: never asked for")
        record.processStarted()
        record.loading(.large, isPrepared: true, readsCalendar: false, memory: .init(highest: 18, limit: 60))
        record.loading(.medium, isPrepared: false, readsCalendar: nil, memory: nil)
        record.drew(.medium, at: Self.at(9), memory: .init(highest: 12, limit: nil))
        record.processStarted()
        #expect(record.brokenOff == 1 && record.highest == 18)
        record.tapped(.large, sinks: true, at: Self.at(9))
        record.loading(.large, isPrepared: true, readsCalendar: nil, memory: nil)
        record.drew(.large, at: Self.at(9) + 0.25, memory: nil)
        #expect(record.sunk(.large) == Self.at(9) && record.sunk(.medium) == nil)
        #expect(record.line == "sun widget: medium loaded 1 (1 with nothing prepared), taps 0; large loaded 2, taps 1, tap to picture 0.25 s; starts 2, "
                + "broken off 1 (memory or another reason), memory at most 18 of 60 MB, calendar not allowed")
        record.tapped(.large, sinks: false, at: Self.at(9) + 5)
        record.tapped(.large, sinks: false, at: Self.at(9) + 6)
        #expect(record.sunk(.large) == nil && record.line.contains("taps 2"))
    }
}
