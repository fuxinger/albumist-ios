/// What the diagnostic report says about a large photo that answers a tilt (`PhotoTilt`, A220): whether it could, why not, and how evenly it
/// was drawn; only the user's iPhone knows that. Times and counts only: nothing the sensors said, no photo, no place.
public struct PhotoTiltMeasurement: Codable, Hashable, Sendable {
    /// What came of the photos' depths.
    public enum Depth: Hashable, Sendable {
        case ready(seconds: Double)
        /// The photo stays flat; `why`: "faces", "does not carry" …
        case flat(why: String)
        /// Not worked out.
        case none
    }

    /// Later than this after the one before a picture is late: two of the screen's sixtieths were missed.
    static let lateAfter = 1 / 30.0 + 0.004

    /// How many photos have their depth, and the longest it took to work one out, seconds.
    public private(set) var ready = 0
    public private(set) var longestWork = 0.0
    /// How many stay flat, by reason.
    public private(set) var flat: [String: Int] = [:]
    /// A photo kept its own light (HDR) while it answered.
    public var shines = false
    /// So long the photo could answer, and so long it was drawn anew, seconds; the pictures in that time.
    public private(set) var seconds = 0.0
    public private(set) var moved = 0.0
    public private(set) var pictures = 0
    public private(set) var late = 0
    public private(set) var longest = 0.0
    /// How often it stopped by itself: flat on a table, and while one walked or rode.
    public private(set) var tables = 0
    public private(set) var sways = 0
    private var wasDrawn = false

    public init() {}

    public mutating func found(_ depth: Depth) {
        switch depth {
        case .ready(let seconds): (ready, longestWork) = (ready + 1, max(longestWork, seconds))
        case .flat(let why): flat[why, default: 0] += 1
        case .none: break
        }
    }

    /// `passed` seconds after the picture before. `pause`: it has just stopped by itself, or begun again (nil: neither).
    public mutating func step(_ passed: Double, isDrawn: Bool, pause: PhotoTilt.Pause?) {
        guard passed > 0, passed.isFinite else { return }
        seconds += passed
        switch pause {
        case .flat: tables += 1
        case .swaying: sways += 1
        case .fresh, nil: break
        }
        // The first picture after a rest has none before it: at rest the sensors are asked half as often.
        if isDrawn, wasDrawn {
            (moved, pictures, longest) = (moved + passed, pictures + 1, max(longest, passed))
            if passed > Self.lateAfter { late += 1 }
        }
        wasDrawn = isDrawn
    }

    /// `place`: "start page" or "time journey".
    public func line(_ place: String) -> String {
        let whys = flat.sorted { $0.key < $1.key }.map { "\($0.value) \($0.key)" }.joined(separator: ", ")
        let rate = moved > 0 ? Int((Double(pictures) / moved).rounded()) : 0
        return "photo tilt, \(place): depth for \(ready) (at most \(FilmMeasurement.seconds(longestWork)) s), flat \(whys.isEmpty ? "0" : whys), own light "
            + "\(FilmMeasurement.yesNo(shines)); on \(Int(seconds.rounded())) s, moved \(FilmMeasurement.seconds(moved)) s with \(rate) pictures a second, "
            + "\(late) of \(pictures) late, longest \(Int((longest * 1_000).rounded())) ms; stopped flat \(tables), swaying \(sways)"
    }
}
