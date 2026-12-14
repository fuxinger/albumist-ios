import Foundation
import Testing
@testable import AlbumistCore

/// K1 (Z190; A124-R, Prüfer F S2): trips across every kind of clock change from 1990 to 2040, in
/// every zone Foundation knows. A trip's kind counts local calendar days (`TripDetector.classify`):
/// photos before 4 a.m. on the last day belong to the evening before, and a day is one day however
/// many hours its clock shows. Z190 found two places where real time leaked in: an end between
/// 03:00 and 03:59 on the night the clocks go back counted as the next day, and a first day that
/// begins at 01:00 (clocks go forward at midnight: Santiago, the Azores, Cairo) one day too short.
///
/// A change is told apart from the others by its signature: the offsets before and after, the
/// time the clock shows when it changes and that day's weekday. The first change of each
/// signature (zones by name, then in time) stands for all of them. Around it the test makes trips
/// of two photos at one place: starting in the night, at noon or late in the evening of the day
/// before, of or after the change, ending on one of those days every quarter hour of the night, at
/// 03:59, 05:00, noon or 23:45, or up to three days later around 04:00 or at noon; a time that
/// happens twice gives both instants, a skipped one none. The kind expected is worked out from the
/// local dates alone (`LocalDayOracle`), never from real time.
@Suite("Trips across every kind of clock change, 1990–2040 (K1)")
struct ClockChangeSignatureTests {
    /// A zone's clock changing at `instant` (seconds since 1970) from `before` to `after` seconds
    /// east of UTC.
    struct Change {
        var zone: TimeZone
        var instant: Int
        var before: Int
        var after: Int

        /// The clock just before the change, as seconds since 1970 read in UTC.
        var wallBefore: Int { instant + before }
        var wallAfter: Int { instant + after }
    }

    /// What makes two changes different for a trip.
    struct Signature: Hashable {
        var before: Int
        var after: Int
        /// Second of the day the clock shows before it changes.
        var second: Int
        /// ISO weekday of that day (1 Monday … 7 Sunday); 0 when not told apart.
        var weekday: Int
    }

    /// A wall-clock time near a change and the instants it happens at (none, one or two).
    struct Clock {
        var wall: Int
        var instants: [Int]
    }

    static let first = 631_152_000      // 1990-01-01 00:00 UTC
    static let end = 2_240_611_200      // 2041-01-01 00:00 UTC

    /// Minutes of the day the trips start at: in the night (inside most changes), at noon, late in the evening.
    static let startMinutes = [30, 150, 720, 1_410]
    /// Minutes of the day the trips end at on the day before, of and after the change: every quarter
    /// hour of the night, 03:59, 05:00, noon, 23:45.
    static let endMinutes = Array(stride(from: 0, to: 300, by: 15)) + [239, 300, 720, 1_425]
    /// … and on the three days after those: just before and at 04:00, noon.
    static let laterEndMinutes = [210, 239, 240, 720]

    @Test func everyKindOfClockChangeCountsLocalCalendarDays() {
        let started = ContinuousClock.now
        let changes = Self.changes()
        var count = Count()
        var chosen: [Signature] = []
        var plain = Set<Signature>()
        for change in changes {
            let signature = Self.signature(of: change)
            plain.insert(Signature(before: signature.before, after: signature.after, second: signature.second, weekday: 0))
            guard !chosen.contains(signature) else { continue }
            chosen.append(signature)
            check(change, into: &count)
        }
        let elapsed = (ContinuousClock.now - started).components
        let seconds = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
        let zones = Set(changes.map(\.zone.identifier)).count
        print("K1_CLOCK_CHANGES tzdata=\(TimeZone.timeZoneDataVersion) zones=\(zones)/\(TimeZone.knownTimeZoneIdentifiers.count) "
              + "changes=\(changes.count) signatures=\(plain.count) withWeekday=\(chosen.count) trips=\(count.trips) "
              + "wrong=\(count.wrong) (tooLong=\(count.tooLong) tooShort=\(count.tooShort) otherWeekend=\(count.otherWeekend)) "
              + "wrongSignatures=\(count.wrongSignatures) inputMismatches=\(count.mismatches) "
              + "seconds=\(String(format: "%.1f", seconds))")
        for line in count.examples { Issue.record(Comment(rawValue: line)) }
        #expect(count.wrong == 0, "\(count.wrong) of \(count.trips) trips counted on real time instead of local days")
        #expect(count.mismatches == 0, "the test's own local times disagree with Foundation's calendar")
        // The enumeration found the changes it is about (a vacuous pass would read as green).
        #expect(chosen.count >= 200 && count.trips >= 100_000)
        for (before, after, hour) in [(7_200, 3_600, 3), (3_600, 7_200, 2), (-14_400, -10_800, 0), (39_600, 37_800, 2)] {
            #expect(chosen.contains { $0.before == before && $0.after == after && $0.second == hour * 3_600 },
                    "no change \(before) → \(after) at \(hour):00")
        }
        // Samoa's jump over the date line is enumerated as well. Its skipped 30 December 2011 is a day on
        // the wall clock, here as in `classify`: an evening across the jump counts two days (a known
        // limit, Z192, like the three other dates a zone skipped since 1990).
        #expect(chosen.contains { $0.before == -36_000 && $0.after == 50_400 }, "Samoa's skipped 30 December 2011 is missing")
    }

    /// The tally of the test.
    struct Count {
        var trips = 0
        var wrong = 0
        /// Wrong trips counted a day too long (the end's night taken for the next day), a day too
        /// short (a first day without midnight) and of the same length with another weekend answer.
        var tooLong = 0
        var tooShort = 0
        var otherWeekend = 0
        var wrongSignatures = 0
        var mismatches = 0
        var examples: [String] = []

        mutating func tally(expected: TripKind, got: TripKind) {
            wrong += 1
            let length: [TripKind: Int] = [.dayTrip: 1, .weekendTrip: 2, .shortTrip: 2, .vacation: 4, .roadTrip: 4]
            switch (length[got] ?? 0) - (length[expected] ?? 0) {
            case 1...: tooLong += 1
            case ..<0: tooShort += 1
            default: otherWeekend += 1
            }
        }
    }

    /// The trips around one change, each checked against the oracle.
    func check(_ change: Change, into count: inout Count) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = change.zone
        calendar.locale = Locale(identifier: "de_DE")
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        let base = LocalDayOracle.day(min(change.wallBefore, change.wallAfter))
        let offsets = Self.offsets(near: change)
        let starts = Self.clocks(days: (base - 1)...(base + 1), minutes: Self.startMinutes, zone: change.zone, offsets: offsets)
        let ends = Self.clocks(days: (base - 1)...(base + 1), minutes: Self.endMinutes, zone: change.zone, offsets: offsets)
            + Self.clocks(days: (base + 2)...(base + 4), minutes: Self.laterEndMinutes, zone: change.zone, offsets: offsets)
        count.mismatches += (starts + ends).filter { !Self.agrees($0, calendar: calendar) }.count
        let place = GeoCoordinate(latitude: 0, longitude: 0)
        let wrongBefore = count.wrong
        for start in starts {
            for end in ends {
                let expected = LocalDayOracle.kind(start: start.wall, end: end.wall)
                for s in start.instants {
                    for e in end.instants where s <= e {
                        let dates = [Date(timeIntervalSince1970: TimeInterval(s)), Date(timeIntervalSince1970: TimeInterval(e))]
                        let got = TripDetector.classify(dates: dates, coordinates: [place, place], calendar: calendar).kind
                        count.trips += 1
                        guard got != expected else { continue }
                        count.tally(expected: expected, got: got)
                        if count.examples.count < 12 { count.examples.append(Self.example(change, start.wall, end.wall, expected, got)) }
                    }
                }
            }
        }
        if count.wrong > wrongBefore { count.wrongSignatures += 1 }
    }

    /// One wrong trip in words, for the test's report.
    static func example(_ change: Change, _ start: Int, _ end: Int, _ expected: TripKind, _ got: TripKind) -> String {
        "\(change.zone.identifier), clocks change \(text(change.instant)) UTC from \(change.before) s to \(change.after) s: "
            + "\(text(start)) → \(text(end)) local time is a \(expected), classify says \(got)"
    }

    /// Every change of every zone Foundation knows from 1990 to 2040: zones by name, each in time.
    static func changes() -> [Change] {
        var all: [Change] = []
        for name in TimeZone.knownTimeZoneIdentifiers.sorted() {
            guard let zone = TimeZone(identifier: name) else { continue }
            var after = Date(timeIntervalSince1970: TimeInterval(first))
            while let next = zone.nextDaylightSavingTimeTransition(after: after), next > after, next.timeIntervalSince1970 < TimeInterval(end) {
                let before = zone.secondsFromGMT(for: next.addingTimeInterval(-1)), now = zone.secondsFromGMT(for: next)
                if before != now { all.append(Change(zone: zone, instant: Int(next.timeIntervalSince1970), before: before, after: now)) }
                after = next
            }
        }
        return all
    }

    static func signature(of change: Change) -> Signature {
        let day = LocalDayOracle.day(change.wallBefore)
        return Signature(before: change.before, after: change.after, second: change.wallBefore - day * 86_400, weekday: LocalDayOracle.weekday(day))
    }

    /// The offsets the zone has from four days before the change to a week after it.
    static func offsets(near change: Change) -> [Int] {
        let hours = stride(from: change.instant - 4 * 86_400, through: change.instant + 7 * 86_400, by: 3_600)
        return Set(hours.map { change.zone.secondsFromGMT(for: Date(timeIntervalSince1970: TimeInterval($0))) }).sorted()
    }

    /// The wall-clock times of `minutes` on `days` (days since 1970) and the instants each happens at.
    static func clocks(days: ClosedRange<Int>, minutes: [Int], zone: TimeZone, offsets: [Int]) -> [Clock] {
        days.flatMap { day in
            minutes.map { minute in
                let wall = day * 86_400 + minute * 60
                let instants = offsets.map { wall - $0 }.filter { zone.secondsFromGMT(for: Date(timeIntervalSince1970: TimeInterval($0))) == wall - $0 }
                return Clock(wall: wall, instants: Set(instants).sorted())
            }
        }
    }

    /// Whether Foundation's calendar reads each instant of `clock` as the clock's local time.
    static func agrees(_ clock: Clock, calendar: Calendar) -> Bool {
        clock.instants.allSatisfy { instant in
            let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(instant)))
            let read = String(format: "%04d-%02d-%02d %02d:%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0)
            return read == text(clock.wall)
        }
    }

    /// Seconds since 1970 as "yyyy-MM-dd HH:mm" in UTC (a wall clock as its local time).
    static func text(_ seconds: Int) -> String {
        let day = LocalDayOracle.day(seconds), date = LocalDayOracle.civil(day), second = seconds - day * 86_400
        return String(format: "%04d-%02d-%02d %02d:%02d", date.year, date.month, date.day, second / 3_600, second % 3_600 / 60)
    }
}

/// The expected kind of a trip from local dates and times alone: whole numbers, no Foundation,
/// no instants. A wall clock is the local time as seconds since 1970 (`LocalTime.wallClock`'s
/// meaning, worked out here without it). Its days are the wall clock's, as in `classify`: a date
/// a zone skipped at the date line (Samoa, 30 December 2011) counts as well (Z192).
enum LocalDayOracle {
    struct CivilDate {
        var year: Int
        var month: Int
        var day: Int
    }

    /// The trip's kind: days from the first photo's date to the last one's, the last one's
    /// date the day before when it was taken before 04:00 (never before the first); one day a
    /// day trip, up to three a weekend trip when one of them is a Saturday or Sunday, else a
    /// short trip, more a holiday. One place, so never a road trip.
    static func kind(start: Int, end: Int) -> TripKind {
        let first = day(start)
        var last = day(end)
        if end - last * 86_400 < 4 * 3_600 { last -= 1 }
        last = max(first, last)
        let days = last - first + 1
        if days == 1 { return .dayTrip }
        if days <= 3 { return (first...last).contains { weekday($0) >= 6 } ? .weekendTrip : .shortTrip }
        return .vacation
    }

    /// Days since 1 January 1970 of a wall clock, rounded down.
    static func day(_ wall: Int) -> Int {
        wall >= 0 ? wall / 86_400 : -((-wall + 86_399) / 86_400)
    }

    /// ISO weekday, 1 Monday … 7 Sunday (1 January 1970 was a Thursday).
    static func weekday(_ day: Int) -> Int {
        ((day % 7) + 7 + 3) % 7 + 1
    }

    /// The Gregorian date of a day since 1970 (Howard Hinnant's `civil_from_days`).
    static func civil(_ days: Int) -> CivilDate {
        let z = days + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let dayOfEra = z - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1_460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let shifted = (5 * dayOfYear + 2) / 153
        let month = shifted < 10 ? shifted + 3 : shifted - 9
        return CivilDate(year: yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month: month, day: dayOfYear - (153 * shifted + 2) / 5 + 1)
    }
}
