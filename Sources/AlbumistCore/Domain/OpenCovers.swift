/// What lies over the tabs when a notification, Siri or a Spotlight result leads into the app (finding Z483): the tabs pushed the page it
/// leads to under an open sheet, a film or the photo viewer, and the tap seemed to do nothing. Now these close first, then the page opens.
///
/// These stay, and the page waits for their end: the purchase sheet (a purchase may be on its way), „Deine Zeitreise“ of the first
/// analysis (it comes only once), and whatever is open while albums are being made in Photos or something is bought: the settings have the
/// purchase, "Kauf wiederherstellen" and the code too, and say what came of it (BEFUNDE Z622).
public struct OpenCovers<ID: Hashable & Sendable>: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case closes
        /// The purchase sheet, the journey of the first analysis.
        case stays
    }

    public enum Step: Equatable, Sendable {
        /// Nothing lies over the tabs: the page opens.
        case goes
        /// They close first.
        case closes
        /// Until what stays is closed, the albums are made or the purchase is through.
        case waits
    }

    private var covers: [ID: Kind] = [:]

    public init() {}

    /// Whether the page under them is the one on the screen.
    public var isEmpty: Bool { covers.isEmpty }

    public mutating func opened(_ id: ID, _ kind: Kind) { covers[id] = kind }
    public mutating func closed(_ id: ID) { covers[id] = nil }

    public func step(makingAlbums: Bool, buying: Bool) -> Step {
        if covers.isEmpty { return .goes }
        return makingAlbums || buying || covers.values.contains(.stays) ? .waits : .closes
    }
}
