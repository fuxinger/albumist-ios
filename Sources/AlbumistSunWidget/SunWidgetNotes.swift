import Foundation

/// What Albumist remembers of preparing the sun widget (A254, E30-203): which photos the sun has no room in, and numbers for the diagnostic
/// report. The widget does not read it.
public struct SunWidgetNotes: Codable, Hashable, Sendable {
    /// By size, the photos' identifiers.
    private var full: [String: Set<String>] = [:]
    /// Photos that were not there sharp enough when they were last asked for (only in iCloud), and the day that was.
    private var away: [String: Int]?
    /// Photos that suit by their labels and the trips they are from; scenes made, and photos passed over because they were not sharp on the
    /// iPhone or not in sight, since it was installed.
    public var photos = 0
    public var trips = 0
    public var made = 0
    public var notHere = 0
    /// How long the last scene took, and the longest one.
    public private(set) var seconds: Double?
    public private(set) var longest = 0.0
    /// What was prepared last, and for what (the day, the trips, the sizes in use): the same again needs no work.
    public var done: String?

    public init() {}

    public func hasNoRoom(_ photo: String, _ size: SunWidgetSize) -> Bool { full[size.rawValue]?.contains(photo) ?? false }
    public mutating func noRoom(_ photo: String, _ size: SunWidgetSize) { full[size.rawValue, default: []].insert(photo) }

    /// Asked for in vain on that day: once a day is enough, for every size (BEFUNDE Z784).
    public func isAway(_ photo: String, on day: Int) -> Bool { away?[photo] == day }
    /// Asked for in vain within the last days.
    public func wasAway(_ photo: String) -> Bool { away?[photo] != nil }
    public mutating func notHere(_ photo: String, on day: Int) {
        notHere += 1
        away = (away ?? [:]).merging([photo: day]) { $1 }
    }

    /// What is remembered of photos that suit no more goes with them, and what is older than the days prepared ahead.
    public mutating func forget(allBut names: Set<String>, on day: Int, ahead: Int) {
        full = full.mapValues { $0.intersection(names) }.filter { !$0.value.isEmpty }
        away = away?.filter { names.contains($0.key) && (day - ahead...day).contains($0.value) }
    }

    public mutating func took(_ time: Double) { (seconds, longest) = (time, max(longest, time)) }

    /// For the diagnostic report: numbers only. `days`: for how many days each size is prepared.
    public func line(days: [SunWidgetSize: Int], bytes: Int) -> String {
        let ready = SunWidgetSize.allCases.compactMap { size in days[size].map { "\(size.rawValue) \($0) days" } }
        let tight = SunWidgetSize.allCases.compactMap { size in full[size.rawValue].map { "\(size.rawValue) \($0.count)" } }
        return "sun widget pictures: " + (ready.isEmpty ? "none" : ready.joined(separator: ", ")) + String(format: ", %.1f MB", Double(bytes) / 1e6)
            + "; photos that suit \(photos) of \(trips) trips, no room " + (tight.isEmpty ? "0" : tight.joined(separator: " "))
            + ", not on the iPhone \(notHere); made \(made)" + (seconds.map { String(format: ", the last in %.1f s, at most %.1f s", $0, longest) } ?? "")
    }
}
