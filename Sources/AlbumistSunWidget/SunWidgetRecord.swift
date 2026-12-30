import Foundation

/// What the sun widget remembers from one drawing to the next, and what the diagnostic report says about it (A254, E30-203): numbers only,
/// no photo, no trip, no appointment. iOS tells an app nothing about its widgets, so a widget it stopped shows here alone.
public struct SunWidgetRecord: Codable, Hashable, Sendable {
    struct Size: Codable, Hashable, Sendable {
        var loads = 0
        /// The tap that let the sun set; nil: it is up.
        var sunkAt: Date?
        var taps = 0
        /// The last tap, until its picture has given way to the next; whether iOS has asked for that picture; and how long its last layer took.
        var tappedAt: Date?
        var answersTap = false
        var seconds: Double?
        /// iOS asked for this size, and nothing of it is drawn yet.
        var isLoading = false
        /// It was asked for and nothing was prepared.
        var empty = 0
    }

    /// The memory of the widget's process in megabytes: its highest so far and what iOS allows it, nil where iOS does not say.
    public struct Memory: Hashable, Sendable {
        public var highest: Int
        public var limit: Int?

        public init(highest: Int, limit: Int?) { (self.highest, self.limit) = (highest, limit) }
    }

    /// A widget drawn later than this after a tap was drawn for another reason.
    static let longest = 10.0

    private(set) var sizes: [String: Size] = [:]
    private(set) var starts = 0
    /// Starts of the process that found a size asked for and not drawn: iOS stopped it before, for its memory or for another reason.
    public private(set) var brokenOff = 0
    public private(set) var highest = 0
    private(set) var limit: Int?
    private(set) var readsCalendar: Bool?

    public init() {}

    subscript(size: SunWidgetSize) -> Size {
        get { sizes[size.rawValue] ?? Size() }
        set { sizes[size.rawValue] = newValue }
    }

    public func sunk(_ size: SunWidgetSize) -> Date? { self[size].sunkAt }

    public mutating func processStarted() {
        starts += 1
        for size in SunWidgetSize.allCases where self[size].isLoading {
            brokenOff += 1
            self[size].isLoading = false
        }
    }

    /// The sun sets; it rises by itself (`SunWidgetTimeline.sunkFor`).
    public mutating func tapped(_ size: SunWidgetSize, at now: Date) {
        self[size].sunkAt = now
        self[size].taps += 1
        (self[size].tappedAt, self[size].answersTap) = (now, false)
    }

    public mutating func loading(_ size: SunWidgetSize, isPrepared: Bool, readsCalendar: Bool?, memory: Memory?) {
        self[size].loads += 1
        // With nothing prepared it draws no picture, and none that is missing says that iOS stopped it (BEFUNDE Z791).
        self[size].isLoading = isPrepared
        if self[size].answersTap { self[size].tappedAt = nil }
        self[size].answersTap = self[size].tappedAt != nil
        if !isPrepared { self[size].empty += 1 }
        self.readsCalendar = readsCalendar ?? self.readsCalendar
        note(memory)
    }

    public mutating func drew(_ size: SunWidgetSize, at now: Date, memory: Memory?) {
        self[size].isLoading = false
        note(memory)
        guard let tapped = self[size].tappedAt, self[size].answersTap else { return }
        let seconds = now.timeIntervalSince(tapped)
        if (0...Self.longest).contains(seconds) { self[size].seconds = seconds }
    }

    private mutating func note(_ memory: Memory?) {
        guard let memory else { return }
        highest = max(highest, memory.highest)
        limit = memory.limit ?? limit
    }

    /// For the diagnostic report.
    public var line: String {
        let used = SunWidgetSize.allCases.filter { sizes[$0.rawValue] != nil }
        guard !used.isEmpty else { return "sun widget: never asked for" }
        let each = used.map { size -> String in
            let now = self[size]
            let took = now.seconds.map { String(format: ", tap to picture %.2f s", $0) } ?? ""
            return "\(size.rawValue) loaded \(now.loads)" + (now.empty > 0 ? " (\(now.empty) with nothing prepared)" : "") + ", taps \(now.taps)" + took
        }
        let calendar = readsCalendar.map { $0 ? "read" : "not allowed" } ?? "not asked"
        return "sun widget: \(each.joined(separator: "; ")); starts \(starts), broken off \(brokenOff) (memory or another reason), "
            + "memory at most \(highest)" + (limit.map { " of \($0)" } ?? "") + " MB, calendar \(calendar)"
    }
}
