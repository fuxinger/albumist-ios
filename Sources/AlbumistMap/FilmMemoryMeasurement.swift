import AlbumistCore

/// Where the last trip film's memory went, for the diagnostics report: with nine places it took 2,109 MB, with three 1,187 (Fuchs' iPhone,
/// builds 117 and 115), and the report could not say what of. Megabytes and counts only: no place, no photo.
public struct FilmMemoryMeasurement: Codable, Hashable, Sendable {
    /// What the app holds itself and knows the size of; the rest is Apple's (two maps, the system) and the app's before the film.
    public enum Owner: String, CaseIterable, Codable, Sendable {
        /// The flights' pictures of the ground as they lie waiting, and those unpacked to be shown.
        case waiting, unpacked
        /// The film's photos, and the ones that swing or stand out with all their layers.
        case photos, layers
        /// The globe it was opened from.
        case globe

        var words: String {
            switch self {
            case .waiting: "ground pictures waiting"
            case .unpacked: "unpacked"
            case .photos: "photos"
            case .layers: "photo layers"
            case .globe: "globe"
            }
        }
    }

    /// Where the film is.
    public enum Moment: Hashable, Sendable {
        /// The album lies over the map; or the title card, until everything is loaded.
        case album, title
        /// `stop`: how many stops are over.
        case film(FilmPart, stop: Int)
        case goodbye

        var words: String {
            switch self {
            case .album: "the album"
            case .title: "the title card"
            case .film(let part, let stop): "\(part.rawValue) \(stop + 1)"
            case .goodbye: "the closing album"
            }
        }
    }

    /// One look at the memory, megabytes. `graphics`: what the graphics chip's pictures take of it, Apple's map included; `left`: what iOS
    /// still gives the app (nil: it does not say, as in the simulator).
    public struct Reading: Hashable, Sendable {
        public var whole: Int
        public var graphics: Int?
        public var left: Int?

        public init(whole: Int, graphics: Int? = nil, left: Int? = nil) {
            (self.whole, self.graphics, self.left) = (whole, graphics, left)
        }
    }

    /// As the film was opened, and as it set off with everything loaded.
    public var before: Int?
    public var setOff: Int?
    /// After each stop, the first one first.
    public var stops: [Int] = []
    public var last: Int?
    /// The most, and where the film was then.
    public var most = 0
    public var moment: String?
    public var graphicsBefore: Int?
    public var graphicsMost: Int?
    public var leastLeft: Int?
    /// What the app held itself at the most, by `Owner.rawValue`.
    public var owners: [String: Int] = [:]

    /// Looked at this often, seconds by the screen's clock: also while the film waits for its map under the album, where it was not measured
    /// until 24.12.2026.
    public static let pause = 0.5
    /// A film has at most this many stops in the report.
    static let mostStops = 24

    public init() {}

    /// The film is opened: what the app takes without it.
    public mutating func opened(_ reading: Reading) {
        (before, graphicsBefore) = (reading.whole, reading.graphics)
        leastLeft = reading.left
    }

    /// `owners` is asked only at a new most.
    public mutating func note(_ reading: Reading, at moment: Moment, owners sizes: () -> [Owner: Int]) {
        last = reading.whole
        graphicsMost = [graphicsMost, reading.graphics].compactMap(\.self).max()
        leastLeft = [leastLeft, reading.left].compactMap(\.self).min()
        if case .film(_, let stop) = moment {
            if setOff == nil { setOff = reading.whole }
            // The first look after a stop is over; one that a film passes quicker than it is looked at has the next one's.
            while stops.count < min(stop, Self.mostStops) { stops.append(reading.whole) }
        }
        guard reading.whole > most else { return }
        (most, self.moment) = (reading.whole, moment.words)
        owners = Dictionary(uniqueKeysWithValues: sizes().map { ($0.key.rawValue, $0.value) })
    }

    public var lines: [String] {
        func number(_ value: Int?) -> String { FilmMeasurement.count(value) }
        let known = Owner.allCases.map { "\($0.words) \(number(owners[$0.rawValue]))" }.joined(separator: ", ")
        return [
            "map film memory: before \(number(before)) MB, as it set off \(number(setOff)), after its stops "
                + "\(stops.isEmpty ? "-" : stops.map(String.init).joined(separator: " ")), at the end \(number(last)); at most \(most) "
                + "(\(moment ?? "-")); iOS left at least \(number(leastLeft)); graphics before \(number(graphicsBefore)), at most \(number(graphicsMost))",
            "map film memory at its most: \(known), the rest \(max(most, 0) - min(DiagnosticNumbers.sum(Array(owners.values)), max(most, 0))) MB",
        ]
    }
}
