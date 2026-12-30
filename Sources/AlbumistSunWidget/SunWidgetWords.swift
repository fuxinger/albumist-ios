import Foundation

/// What the sun widget says (A254, E30-203), in German and in English. The words stand here and not in a catalog, so that they are tested
/// without an iPhone; the numbers and times follow the iPhone's own settings.
public struct SunWidgetWords: Hashable, Sendable {
    public let isGerman: Bool
    private let locale: Locale
    private let zone: TimeZone

    /// - Parameter locale: the iPhone's region, for the clock (16:28 or 4:28 PM).
    public init(isGerman: Bool, locale: Locale = .autoupdatingCurrent, zone: TimeZone = .autoupdatingCurrent) {
        (self.isGerman, self.zone) = (isGerman, zone)
        // The words in Albumist's language, the clock as the iPhone has it.
        var parts = Locale.Components(locale: locale)
        parts.languageComponents.languageCode = isGerman ? .german : .english
        parts.hourCycle = locale.hourCycle
        self.locale = Locale(components: parts)
    }

    /// Two lines at the foot of the widget; the small one has only the first.
    public struct Lines: Hashable, Sendable {
        public var first: String
        public var second: String?
        /// The first line names an appointment: nobody who picks up the locked iPhone is to read it.
        public var isPrivate = false
    }

    // MARK: On the sun

    /// "MO", "MON".
    public func weekday(_ date: Date) -> String { text(date, "EEE").replacing(".", with: "").uppercased(with: locale) }
    /// "28".
    public func day(_ date: Date) -> String { text(date, "d") }

    // MARK: Below it

    public func lines(_ entry: SunWidgetTimeline.Entry, size: SunWidgetSize) -> Lines {
        guard let scene = entry.scene else {
            let first = isGerman ? "Öffne Albumist einmal" : "Open Albumist once"
            return Lines(first: first, second: size == .small ? nil : isGerman ? "Dann scheint sie über deinen Reisen." : "Then it shines over your trips.")
        }
        if size == .small { return Lines(first: entry.sun.map(short) ?? month(entry.date)) }
        if entry.isSunk, let trip = scene.trip {
            return Lines(first: trip.title, second: "\(month(trip)) · \(isGerman ? "Film ansehen" : "Watch the film")")
        }
        let sun = entry.sun.map(long)
        if let line = entry.line { return Lines(first: appointment(line), second: sun ?? scene.trip.map(month), isPrivate: true) }
        guard let trip = scene.trip else { return Lines(first: sun ?? month(entry.date)) }
        return Lines(first: trip.title, second: ([month(trip)] + (sun.map { [$0] } ?? [])).joined(separator: " · "))
    }

    private func appointment(_ line: SunWidgetAppointments.Line) -> String {
        let time = line.starts.map(clock), day = line.isTomorrow ? (isGerman ? "Morgen" : "Tomorrow") : nil
        let when = [day, time].compactMap { $0 }.joined(separator: " ")
        // A little more room than between two words.
        return when.isEmpty ? line.title : "\(when)\u{2002}\(line.title)"
    }

    private func short(_ sun: SunWidgetTimeline.Sun) -> String {
        switch sun {
        case .until(let time): "\(isGerman ? "Sonne bis" : "Sun until") \(clock(time))"
        case .from(let time): "\(isGerman ? "Sonne ab" : "Sun from") \(clock(time))"
        }
    }

    private func long(_ sun: SunWidgetTimeline.Sun) -> String {
        switch sun {
        case .until(let time): "\(isGerman ? "Sonnenuntergang" : "Sunset") \(clock(time))"
        case .from(let time): "\(isGerman ? "Sonnenaufgang" : "Sunrise") \(clock(time))"
        }
    }

    // MARK: Read aloud

    /// The whole widget in one go.
    /// - Parameter hidesAppointment: the iPhone is locked and iOS covers the appointment: then it is not read out either (BEFUNDE Z783).
    public func spoken(_ entry: SunWidgetTimeline.Entry, size: SunWidgetSize, hidesAppointment: Bool = false) -> String {
        var entry = entry
        if hidesAppointment { entry.line = nil }
        let lines = lines(entry, size: size)
        let day = text(entry.date, isGerman ? "EEEE, d. MMMM" : "EEEE, MMMM d")
        var parts = [day, lines.first.replacing("\u{2002}", with: " ")] + (lines.second.map { [$0.replacing(" · ", with: ", ")] } ?? [])
        if entry.line != nil, let trip = entry.scene?.trip, !entry.isSunk { parts.append("\(trip.title), \(month(trip))") }
        return parts.joined(separator: ". ")
    }

    /// What a tap does.
    public func hint(_ entry: SunWidgetTimeline.Entry) -> String {
        guard entry.scene?.trip != nil else { return isGerman ? "Öffnet Albumist" : "Opens Albumist" }
        if entry.isSunk { return isGerman ? "Spielt den Film dieser Reise" : "Plays the film of this trip" }
        return isGerman ? "Lässt die Sonne untergehen und bietet den Film dieser Reise an" : "Lets the sun set and offers the film of this trip"
    }

    // MARK: Times

    /// "16:28", or "4:28 PM" where the iPhone has it so.
    private func clock(_ time: Date) -> String {
        let hasHalves = locale.hourCycle == .oneToTwelve || locale.hourCycle == .zeroToEleven
        return text(time, hasHalves ? "h:mm a" : "HH:mm")
    }

    /// "Oktober 2025". A photo's month lies on its own clock (`SunWidgetPlan.Trip.month`).
    private func month(_ trip: SunWidgetPlan.Trip) -> String { text(trip.month, "LLLL y", in: .gmt) }
    private func month(_ date: Date) -> String { text(date, "LLLL y") }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        (calendar.locale, calendar.timeZone) = (locale, zone)
        return calendar
    }

    private func text(_ date: Date, _ pattern: String, in other: TimeZone? = nil) -> String {
        let form = DateFormatter()
        (form.locale, form.calendar, form.timeZone, form.dateFormat) = (locale, calendar, other ?? zone, pattern)
        return form.string(from: date)
    }
}
