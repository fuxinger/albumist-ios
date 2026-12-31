import Foundation

/// Which appointment the sun widget names (A254, E30-203; Fuchs 28.12.2026: Albumist may read them, on the iPhone only). They come from the
/// iPhone's calendar the moment the widget draws itself, and nothing of them is kept.
public enum SunWidgetAppointments {
    /// What the calendar says about one.
    public struct Event: Hashable, Sendable {
        public var title: String
        public var starts: Date
        public var ends: Date
        public var isAllDay: Bool
        /// Called off, or declined by the user.
        public var isOff: Bool

        public init(title: String, starts: Date, ends: Date, isAllDay: Bool = false, isOff: Bool = false) {
            (self.title, self.starts, self.ends, self.isAllDay, self.isOff) = (title, starts, ends, isAllDay, isOff)
        }
    }

    /// What the widget says.
    public struct Line: Hashable, Sendable {
        public var title: String
        /// Nil: all day.
        public var starts: Date?
        public var isTomorrow: Bool
    }

    /// The next one of today that has not begun, else one that takes all of today, else the first of tomorrow; nil: none.
    public static func next(of events: [Event], at date: Date, calendar: Calendar) -> Line? {
        let today = calendar.startOfDay(for: date)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: today),
              let after = calendar.date(byAdding: .day, value: 2, to: today) else { return nil }
        let real = events.filter { !$0.isOff && !name($0).isEmpty }.sorted { ($0.starts, $0.title) < ($1.starts, $1.title) }
        let timed = real.filter { !$0.isAllDay }
        if let next = timed.first(where: { $0.starts > date && $0.starts < tomorrow }) {
            return Line(title: name(next), starts: next.starts, isTomorrow: false)
        }
        if let whole = real.first(where: { $0.isAllDay && $0.starts < tomorrow && $0.ends > today }) {
            return Line(title: name(whole), starts: nil, isTomorrow: false)
        }
        if let next = timed.first(where: { $0.starts >= tomorrow && $0.starts < after }) {
            return Line(title: name(next), starts: next.starts, isTomorrow: true)
        }
        return nil
    }

    /// When the line changes within the day: at the beginning of each appointment still to come.
    public static func changes(of events: [Event], after date: Date, before end: Date) -> [Date] {
        Set(events.filter { !$0.isOff && !$0.isAllDay && $0.starts > date && $0.starts < end }.map(\.starts)).sorted()
    }

    /// One line, whatever somebody pasted into the title.
    private static func name(_ event: Event) -> String {
        event.title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
