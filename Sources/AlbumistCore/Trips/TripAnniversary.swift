import Foundation

/// "Heute vor einem Jahr": the day a trip began, a full year ago or several (A158, Fuchs E30-126; the start page's stage A204,
/// E30-142). One rule for the start page and for the reminder: the same month and day as the trip's first day on the clocks
/// where its photos were taken (`FactsByID.tripDays`), a trip that began on 29 February on the 28th of the years without one;
/// only a trip with a night away and enough photos for a film.
///
/// Days are `LocalTime.day` numbers. Today is the iPhone's own day, wherever it is.
public enum TripAnniversary {
    /// A night away: an outing of one day is no trip to remember.
    public static let minimumDays = 2
    /// The film needs photos.
    public static let minimumPhotos = 10

    /// The full years since the trip that began on `first`, if `today` is the day it began; nil on every other day, and for a
    /// trip that began today or later (the iPhone's clock was set back).
    public static func years(since first: Int, today: Int) -> Int? {
        // Most trips began on another day of the year: seen without a calendar, as the page is made again and again.
        let full = (Double(today - first) / 365.2425).rounded()
        guard full >= 1, abs(Double(today - first) - full * 365.2425) < 4 else { return nil }
        let began = date(first), now = date(today)
        guard let years = began.year.flatMap({ then in now.year.map { $0 - then } }), years >= 1 else { return nil }
        if began.month == now.month, began.day == now.day { return years }
        // 29 February in a year without one: the day before 1 March.
        let isLeapDay = began.month == 2 && began.day == 29
        return isLeapDay && now.month == 2 && now.day == 28 && date(today + 1).month == 3 ? years : nil
    }

    /// The years of `days` (a trip's first and last day), if it began on this day and is one to remember.
    public static func years(of days: ClosedRange<Int>, photos: Int, today: Int) -> Int? {
        guard days.count >= minimumDays, photos >= minimumPhotos else { return nil }
        return years(since: days.lowerBound, today: today)
    }

    /// The trip that began on `first` is a full year old or more since today or the last few days (`recentDays`): its page says so
    /// ("Heute vor einem Jahr ging es los", "Vor einem Jahr ging es los"), as a reminder is often read the day after.
    public static func recent(since first: Int, today: Int) -> (years: Int, isToday: Bool)? {
        for back in 0..<recentDays {
            if let years = years(since: first, today: today - back) { return (years, back == 0) }
        }
        return nil
    }

    static let recentDays = 7

    /// The anniversaries of many trips over many years, without asking the calendar for each.
    struct Years {
        /// The day before each month of a year begins, and of the next January.
        private var months: [Int: [Int]] = [:]

        /// Every anniversary of a trip that began on `first`, up to the day `end`, with its full years.
        mutating func anniversaries(of first: Int, through end: Int) -> [(day: Int, years: Int)] {
            let began = TripAnniversary.date(first)
            guard end > first, let year = began.year, let month = began.month, let day = began.day else { return [] }
            var found: [(day: Int, years: Int)] = []
            var years = 1
            while true {
                let starts = self.starts(of: year + years)
                // 29 February in a year without one: the 28th.
                let on = starts[month - 1] + min(day, starts[month] - starts[month - 1])
                guard on <= end else { return found }
                found.append((on, years))
                years += 1
            }
        }

        private mutating func starts(of year: Int) -> [Int] {
            if let known = months[year] { return known }
            let before = (0...12).map { index in
                let first = DateComponents(year: year + index / 12, month: index % 12 + 1, day: 1)
                return calendar.date(from: first).map(LocalTime.day).map { $0 - 1 } ?? .max / 2
            }
            months[year] = before
            return before
        }
    }

    private static let calendar = LocalTime.wallCalendar(Calendar(identifier: .gregorian))

    static func date(_ day: Int) -> DateComponents {
        calendar.dateComponents([.year, .month, .day], from: Date(timeIntervalSinceReferenceDate: Double(day) * 86_400))
    }
}
