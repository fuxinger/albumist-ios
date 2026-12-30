import Foundation

/// What the sun widget shows from when on (A254, E30-203).
public enum SunWidgetTimeline {
    public struct Entry: Hashable, Sendable {
        public var date: Date
        /// Nil: nothing is prepared, Albumist has to be opened once.
        public var scene: SunWidgetPlan.Scene?
        /// The number of the picture (`SunWidgetPlan.Scene.pictures`).
        public var picture = 0
        /// After a tap: the sun has half set and is the film's button.
        public var isSunk = false
        public var line: SunWidgetAppointments.Line?
        public var sun: Sun?

        /// The picture after a tap: the same night, or the evening of the day.
        public var sunkPicture: Int { scene?.pictures[picture].isNight == true ? SunWidgetPlan.sunkByNight : SunWidgetPlan.sunkByDay }
    }

    /// What is said about the sun.
    public enum Sun: Hashable, Sendable {
        case until(Date), from(Date)
    }

    public struct Answer: Hashable, Sendable {
        public var entries: [Entry]
        /// When iOS is to ask again.
        public var again: Date
    }

    /// So long the sun stays down after a tap.
    public static let sunkFor: TimeInterval = 60
    /// So many changes at once: iOS keeps every entry's pictures at the same time, and a widget has little memory.
    static let most = 3
    /// Without a plan it asks once an hour: the app also says so when it has written one. And with appointments: a new one, or one that was
    /// moved or called off, came up to ten hours late (BEFUNDE Z782).
    static let patience: TimeInterval = 3600

    /// - Parameters:
    ///   - sunk: when the last tap let the sun set; nil: it is up.
    ///   - calendar: whose days and hours; the iPhone's own.
    public static func answer(at now: Date, size: SunWidgetSize, plan: SunWidgetPlan?, sunk: Date?, events: [SunWidgetAppointments.Event],
                              calendar: Calendar = .current) -> Answer {
        guard let plan, plan.version == SunWidgetPlan.version, let today = plan.day(at: now, calendar: calendar),
              plan.scene(size, at: now, calendar: calendar) != nil else {
            return Answer(entries: [Entry(date: now)], again: now + patience)
        }
        // A tap in the future is a clock set back.
        let rises = sunk.flatMap { $0 <= now && now < $0 + sunkFor ? $0 + sunkFor : nil }
        let steps = today.steps.map(\.starts).filter { $0 > now }
        let talks = SunWidgetAppointments.changes(of: events, after: now, before: today.ends)
        let changes = Set(steps + talks + [today.ends] + (rises.map { [$0] } ?? [])).sorted()
        // The new day is asked for anew: it has another photo, and tomorrow's appointments come from the calendar then.
        let shown = changes.prefix(most - 1).filter { $0 < today.ends }
        let entries = ([now] + shown).map { date in
            let line = size == .small ? nil : SunWidgetAppointments.next(of: events, at: date, calendar: calendar)
            var entry = entry(at: date, on: today, scene: plan.scene(size, at: date, calendar: calendar), line: line)
            // A landscape of the app has no film to play.
            if let rises, date < rises { entry.isSunk = size.showsPhotos && entry.scene?.trip != nil }
            return entry
        }
        let next = changes.dropFirst(shown.count).first ?? today.ends
        return Answer(entries: entries, again: plan.showsAppointments && size != .small ? min(next, now + patience) : next)
    }

    private static func entry(at date: Date, on day: SunWidgetPlan.Day, scene: SunWidgetPlan.Scene?, line: SunWidgetAppointments.Line?) -> Entry {
        let step = day.steps.last { $0.starts <= date }?.picture ?? 0
        return Entry(date: date, scene: scene, picture: min(max(step, 0), SunWidgetPlan.dayPictures - 1), line: line, sun: sun(at: date, on: day))
    }

    private static func sun(at date: Date, on day: SunWidgetPlan.Day) -> Sun? {
        if let rise = day.sunrise, date < rise { return .from(rise) }
        if let set = day.sunset, date < set { return .until(set) }
        return day.sunset == nil ? nil : day.next.map { .from($0) }
    }
}
