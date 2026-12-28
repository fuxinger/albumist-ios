import Foundation

/// Which picture of a stop's photo the trip film shows on its card: worked out for the film (its part, its depth, its colours), else as
/// Photos gave it, and where not even that is there no card at all, the map stays in sight.
///
/// Until 24.12.2026 a card opened whatever was there: in recording 51585861495 the photo of Siena stood behind other work in the line
/// and its card grew over the whole screen empty, dark grey for 15 seconds, while the report said „missing 0“ (Z569; Fuchs 24.12.2026:
/// „Es waren auch noch graue Flächen drin“). Decided once, as the card begins to show: a photo never changes in the middle of it.
public struct FilmPhotoArrivals: Sendable {
    public enum Shown: Hashable, Sendable { case workedOut, asItCame, nothing }

    private var came: [Int: Double] = [:]
    private var workedOut: [Int: Double] = [:]
    private var opened: [Int: Shown] = [:]
    public private(set) var measured = Measured()

    public init() {}

    /// Photos gave the photo of `stop` at `now` (the screen's clock, seconds).
    public mutating func came(_ stop: Int, at now: Double) { came[stop] = now }

    /// It is worked out. Whether the film may still take it: not once its card shows it otherwise.
    public mutating func isWorkedOut(_ stop: Int, at now: Double) -> Bool {
        if let shown = opened[stop] { return shown == .workedOut }
        workedOut[stop] = now
        return true
    }

    /// The card of `stop` begins to show at `now`; the first answer stays.
    public mutating func opens(_ stop: Int, at now: Double) -> Shown {
        if let shown = opened[stop] { return shown }
        let shown: Shown = workedOut[stop] != nil ? .workedOut : came[stop] != nil ? .asItCame : .nothing
        opened[stop] = shown
        measured.cards += 1
        switch shown {
        case .workedOut:
            let ahead = max(now - (workedOut[stop] ?? now), 0)
            measured.latest = min(measured.latest ?? ahead, ahead)
        case .asItCame: measured.asItCame += 1
        case .nothing: measured.nothing += 1
        }
        return shown
    }

    /// The pictures of the other stops are gone: asked for again, each begins anew. What a card showed stays decided.
    public mutating func keep(_ stops: Set<Int>) {
        came = came.filter { stops.contains($0.key) }
        workedOut = workedOut.filter { stops.contains($0.key) }
    }

    /// For the diagnostics report: counts and seconds only.
    public struct Measured: Hashable, Codable, Sendable {
        public var cards = 0
        public var asItCame = 0
        public var nothing = 0
        /// How long before its card the photo that came last was ready, in seconds.
        public var latest: Double?

        public init() {}

        public var line: String {
            "map film photo cards: \(cards), as the photo came \(asItCame), without one \(nothing); the others ready "
                + "\(FilmMeasurement.seconds(latest)) s before their card at the latest"
        }
    }
}

/// The line in which the film's pictures wait to be worked out, one after the other: a card's own photo goes before what only stands
/// beside it (Z569: the photos of a fan and the further ones of the most beautiful stop stood in front of the next stop's photo).
public struct FilmWorkLine<Waiting> {
    private var first: [Waiting] = []
    private var later: [Waiting] = []

    public init() {}

    public mutating func wait(_ waiting: Waiting, first goesFirst: Bool) {
        if goesFirst { first.append(waiting) } else { later.append(waiting) }
    }

    public mutating func next() -> Waiting? {
        first.isEmpty ? (later.isEmpty ? nil : later.removeFirst()) : first.removeFirst()
    }
}
