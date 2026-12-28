/// What lies over the tabs when a notification, Siri or a Spotlight result leads into the app (finding Z483): the tabs pushed the page it
/// leads to under an open sheet, a film or the photo viewer, and the tap seemed to do nothing. Now these close first, then the page opens.
///
/// Three things stay, and the page waits for their end: the purchase sheet (a purchase may be on its way), „Deine Zeitreise“ of the first
/// analysis (it comes only once), and whatever is open while albums are being made in Photos.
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
        /// Until what stays is closed, or the albums are made.
        case waits
    }

    private var covers: [ID: Kind] = [:]

    public init() {}

    public mutating func opened(_ id: ID, _ kind: Kind) { covers[id] = kind }
    public mutating func closed(_ id: ID) { covers[id] = nil }

    public func step(makingAlbums: Bool) -> Step {
        if covers.isEmpty { return .goes }
        return makingAlbums || covers.values.contains(.stays) ? .waits : .closes
    }
}
