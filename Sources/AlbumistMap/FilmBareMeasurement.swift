import AlbumistCore
import Foundation

/// Where the trip film may have shown grey, for the diagnostics report (Fuchs 24.12.2026: „Es waren auch noch graue Flächen drin“): the
/// moments Apple's map had not drawn all of its view and no picture of the ground lay over it, and the pictures of the ground that have a
/// piece missing themselves (`FilmGroundBlank`). Apple does not say what an undrawn map shows: grey, or only softer. Seconds, shares of the
/// screen and counts only, no places.
public struct FilmBareMeasurement: Codable, Hashable, Sendable {
    public struct Stretch: Codable, Hashable, Sendable {
        public var at: FilmMoment
        /// Seconds, and the largest share of the screen in it, hundredths.
        public var seconds: Double
        public var share: Int
    }

    public struct Blank: Codable, Hashable, Sendable {
        /// When the film shows the picture, seconds, and how much of it is missing, hundredths.
        public var second: Double
        public var share: Int

        public init(second: Double, share: Int) {
            self.second = second
            self.share = share
        }
    }

    public static let kept = 4

    public var seconds = 0.0
    public var stretches = 0
    /// The longest ones, the longest first.
    public var longest: [Stretch] = []
    /// Seconds a flight wanted a picture that was not there.
    public var late = 0.0
    /// The pictures with a piece missing, the first of them, and how many Apple was asked for a second time because of that.
    public var blanks: Int?
    public var firstBlanks: [Blank] = []
    public var askedAgain = 0

    public init() {}

    public mutating func blanks(_ all: [Blank], askedAgain: Int) {
        blanks = all.count
        firstBlanks = Array(all.sorted { ($0.second, $0.share) < ($1.second, $1.share) }.prefix(Self.kept))
        self.askedAgain = askedAgain
    }

    public var line: String {
        let pieces = longest.map { "\(FilmMeasurement.seconds($0.seconds)) s \($0.at.words()) on \($0.share) % of the screen" }
        let missing = firstBlanks.map { "\($0.share) % at \(FilmMeasurement.seconds($0.second)) s" }
        return "map film bare: map not all drawn and no picture over it \(FilmMeasurement.seconds(seconds)) s in \(stretches) pieces"
            + (pieces.isEmpty ? "" : ", longest " + pieces.joined(separator: ", ")) + "; pictures late \(FilmMeasurement.seconds(late)) s; "
            + "with a piece missing \(FilmMeasurement.count(blanks))" + (missing.isEmpty ? "" : " (" + missing.joined(separator: ", ") + ")")
            + ", asked for again \(askedAgain)"
    }
}

/// Watches it from frame to frame (`FilmBareMeasurement`).
public struct FilmBareWatch: Hashable, Sendable {
    /// Less of the screen than this is a rim nobody looks at.
    static let leastShare = 0.02

    /// What lies there in a frame. `pictures`: how much of Apple's map the pictures of the ground take the place of, and `covered`: how much
    /// of the screen they cover, 0 ... 1; `isDrawn`: Apple's map has drawn all of its view; `isLate`: a flight wants a picture that is not there.
    public struct Ground: Hashable, Sendable {
        public var pictures: Double
        public var covered: Double
        public var isDrawn: Bool
        public var isLate: Bool

        public init(pictures: Double, covered: Double, isDrawn: Bool, isLate: Bool) {
            self.pictures = pictures
            self.covered = covered
            self.isDrawn = isDrawn
            self.isLate = isLate
        }
    }

    public private(set) var measured = FilmBareMeasurement()
    private var last: Double?
    private var open: FilmBareMeasurement.Stretch?

    public init() {}

    /// The frame for `screen` (the display link's time).
    public mutating func frame(at screen: Double, moment: @autoclosure () -> FilmMoment, _ ground: Ground) {
        let gap = last.map { min(max(screen - $0, 0), 1) } ?? 0, bare = ground.isDrawn ? 0 : 1 - min(max(ground.covered, 0), 1)
        last = screen
        if ground.isLate { measured.late += gap }
        // What a frame shows stands until the next one.
        if var now = open {
            now.seconds += gap
            measured.seconds += gap
            open = now
        }
        guard bare > Self.leastShare else { return close() }
        let share = Int((bare * 100).rounded())
        var now = open ?? .init(at: moment(), seconds: 0, share: 0)
        now.share = max(now.share, share)
        open = now
    }

    /// The pictures of the ground the film sets off with that have a piece missing, and how many were asked for again because of it.
    public mutating func has(_ blanks: [FilmBareMeasurement.Blank], askedAgain: Int) { measured.blanks(blanks, askedAgain: askedAgain) }

    /// The film stands or is over.
    public mutating func paused() {
        close()
        last = nil
    }

    private mutating func close() {
        guard let one = open else { return }
        open = nil
        guard one.seconds > 0 else { return }
        measured.stretches += 1
        measured.longest = Array((measured.longest + [one]).sorted { ($0.seconds, -$0.at.second) > ($1.seconds, -$1.at.second) }
            .prefix(FilmBareMeasurement.kept))
    }
}

/// Finds the pieces that are missing in a picture of the ground: Apple's empty tile is a smooth, neutral grey, which no satellite picture
/// is anywhere (the finder that found the grey tile over Siena in the recordings, 23.12.2026).
public enum FilmGroundBlank {
    static let cell = 8
    /// More of the picture than this is a piece, not a chance.
    public static let least = 0.01

    /// How much of the picture is missing, 0 ... 1. `points`: red, green, blue and an unused byte each (`FilmSoftPicture.points`); the last
    /// `foot` rows have Apple's logo and are left out.
    public static func share(_ points: [UInt8], width: Int, height: Int, foot: Int) -> Double {
        let across = width / cell, down = (height - foot) / cell
        guard across > 0, down > 0, points.count >= width * height * 4 else { return 0 }
        var missing = 0
        for row in 0..<down {
            for column in 0..<across where isBlank(points, width: width, x: column * cell, y: row * cell) { missing += 1 }
        }
        return Double(missing) / Double(across * down)
    }

    private static func isBlank(_ points: [UInt8], width: Int, x: Int, y: Int) -> Bool {
        var low = SIMD3<UInt8>(repeating: 255), high = SIMD3<UInt8>.zero, neutral = 0
        for row in y..<y + cell {
            for column in x..<x + cell {
                let at = (row * width + column) * 4, color = SIMD3(points[at], points[at + 1], points[at + 2])
                low = pointwiseMin(low, color)
                high = pointwiseMax(high, color)
                if color.max() - color.min() <= 6, color.y > 20, color.y < 140 { neutral += 1 }
            }
            if (high &- low).max() > 8 { return false }
        }
        return neutral * 100 > cell * cell * 97
    }
}
