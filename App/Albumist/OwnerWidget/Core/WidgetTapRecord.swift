#if ALBUMIST_OWNER
import Foundation

/// What the movement test of the window widget remembers from one tap to the next, and the lines its second widget shows (A213, E30-181).
/// Numbers only: which side is open, how long a tap took and how much memory the widgets needed. Nothing of the photo library.
struct WidgetTapRecord: Codable, Equatable, Sendable {
    /// The two widgets; each has a tap of its own, and iOS loads only the one that was tapped anew.
    enum Side: String, Codable, CaseIterable, Sendable { case window, bars }

    struct State: Codable, Equatable, Sendable {
        var isOpen = false
        var taps = 0
        var loads = 0
        /// The last tap, and how long it took from there until its last picture was drawn.
        var tappedAt: Date?
        var seconds: Double?
        /// The same of the tap before that one.
        var secondsBefore: Double?
        /// iOS asked for this side, and nothing of it is drawn yet.
        var isLoading = false
    }

    /// The memory of the widgets' process in megabytes: its highest so far and what iOS allows it, nil where iOS does not say.
    struct Memory: Equatable, Sendable {
        var highest: Int
        var limit: Int?
    }

    /// The two settings of the iPhone that stop every movement: with one of them on, a jump says nothing.
    struct Conditions: Equatable, Sendable {
        var reducesMotion: Bool
        var savesPower: Bool
        var system: String
    }

    /// A widget drawn later than this after a tap was drawn for another reason, such as another look of the iPhone.
    static let longest = 10.0

    private(set) var window = State()
    private(set) var bars = State()
    private(set) var starts = 0
    /// Starts of the process that found a side asked for and not drawn: iOS stopped it before, for its memory or for another reason.
    private(set) var brokenOff = 0
    private(set) var highest = 0
    private(set) var limit: Int?

    subscript(side: Side) -> State {
        get { side == .window ? window : bars }
        set { if side == .window { window = newValue } else { bars = newValue } }
    }

    mutating func processStarted() {
        starts += 1
        for side in Side.allCases where self[side].isLoading {
            brokenOff += 1
            self[side].isLoading = false
        }
    }

    /// `open` is what the tapped picture promised, so a second tap on the same picture changes nothing.
    mutating func tapped(_ side: Side, open: Bool, at now: Date) {
        guard self[side].isOpen != open else { return }
        self[side].isOpen = open
        self[side].taps += 1
        self[side].tappedAt = now
        self[side].secondsBefore = self[side].seconds
        self[side].seconds = nil
    }

    mutating func loading(_ side: Side, memory: Memory?) {
        self[side].loads += 1
        self[side].isLoading = true
        guard let memory else { return }
        highest = max(highest, memory.highest)
        limit = memory.limit ?? limit
    }

    mutating func drew(_ side: Side, at now: Date) {
        self[side].isLoading = false
        guard let tapped = self[side].tappedAt else { return }
        let seconds = now.timeIntervalSince(tapped)
        if (0...Self.longest).contains(seconds) { self[side].seconds = seconds }
    }

    /// The settings under which a jump says nothing, as one warning; nil when the test counts.
    static func warning(_ conditions: Conditions) -> String? {
        let on = [conditions.reducesMotion ? "Bewegung reduzieren" : nil, conditions.savesPower ? "Stromsparen" : nil].compactMap(\.self)
        return on.isEmpty ? nil : "\(on.joined(separator: " und ")) ist an: So zählt der Test nicht"
    }

    /// What stands under the bars. Their own time is the one of the tap before: this one is not drawn yet.
    func lines(_ conditions: Conditions) -> [String] {
        let memory = "Speicher höchstens \(highest)" + (limit.map { " von \($0)" } ?? "") + " MB"
        return [
            "Fenster \(Self.told(window.seconds)), \(window.taps) Tipps · Balken \(Self.told(bars.seconds ?? bars.secondsBefore)), \(bars.taps) Tipps",
            "\(memory) · \(window.loads + bars.loads) mal geladen, \(starts) Starts, \(brokenOff) abgebrochen",
            Self.warning(conditions) ?? "Bewegung reduzieren aus · Stromsparen aus · iOS \(conditions.system)",
        ]
    }

    /// Seconds with a comma, whatever language the iPhone speaks.
    static func told(_ seconds: Double?) -> String {
        guard let seconds else { return "–" }
        let hundredths = Int((seconds * 100).rounded())
        return "\(hundredths / 100),\(hundredths % 100 < 10 ? "0" : "")\(hundredths % 100) s"
    }
}
#endif
