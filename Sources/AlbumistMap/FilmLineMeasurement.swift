import AlbumistCore
import Foundation

/// How still the trip film's light line lay on its ground, for the diagnostics report (Fuchs 24.12.2026: „die gelbe Linie ist manchmal
/// gesprungen“): where it jumped farthest from one frame to the next, and how far the pictures of the ground and Apple's map had it apart
/// where the one went into the other. Points, seconds and counts only, no places.
public struct FilmLineMeasurement: Codable, Hashable, Sendable {
    /// Farther than this from one frame to the next the eye sees a jump, points.
    public static let seen = 4.0

    public struct Moment: Codable, Hashable, Sendable {
        public var points: Double
        public var at: FilmMoment
        /// How much the pictures of the ground covered Apple's map, hundredths, and how long the frame before had stood, milliseconds.
        public var pictures: Int
        public var gap: Int
    }

    /// Frames that could be compared with the two before.
    public var frames = 0
    public var jumps = 0
    public var farthest: Moment?
    public var apart: Moment?
    /// The line's own pictures (the same again needs none), and how long the main thread waited for the graphics chip, seconds; the longest
    /// in milliseconds.
    public var pictures = 0
    public var waited = 0.0
    public var longestWait = 0

    public init() {}

    public var line: String {
        func words(_ moment: Moment?) -> String {
            guard let moment else { return "-" }
            return "\(FilmMeasurement.seconds(moment.points)) pt \(moment.at.words(pictures: moment.pictures)), frame \(moment.gap) ms"
        }
        let wait = pictures > 0 ? FilmMeasurement.seconds(waited / Double(pictures) * 1_000) : "-"
        return "map film line: frames compared \(frames), jumps over \(Int(Self.seen)) pt \(jumps), farthest \(words(farthest)); "
            + "pictures and map farthest apart \(words(apart)); drawn \(pictures), waited \(wait) ms each (longest \(longestWait))"
    }
}

/// Where in the film something was: its second, what it showed and which stop came next or lay open, so that a sentence in the report
/// finds the spot in a screen recording. No place, no name.
public struct FilmMoment: Codable, Hashable, Sendable {
    public var second: Double
    public var scene: FilmWorkMeasurement.Scene?
    /// Counted from 1.
    public var stop: Int

    public init(second: Double, scene: FilmWorkMeasurement.Scene?, stop: Int) {
        self.second = second
        self.scene = scene
        self.stop = stop
    }

    func words(pictures: Int? = nil) -> String {
        "at \(FilmMeasurement.seconds(second)) s (\(scene?.rawValue ?? "-"), stop \(stop)\(pictures.map { ", pictures \($0) %" } ?? ""))"
    }
}

/// Compares the line with its ground from frame to frame (`FilmLineMeasurement`) at the same few places of the way: how far the line lies
/// from where the film's camera has them on flat ground. That changes evenly as the camera flies over hills; what comes on top is a jump,
/// whatever caused it, and a frame that came late is none.
public struct FilmLineWatch: Hashable, Sendable {
    public struct Place: Hashable, Sendable {
        public var leg: Int
        public var along: Double

        public init(leg: Int, along: Double) {
            self.leg = leg
            self.along = along
        }
    }

    /// The line at a place: how far beside the flat ground, and how far apart the pictures of the ground and Apple's map have it while both
    /// show; points.
    public struct Spot: Hashable, Sendable {
        public var x: Double
        public var y: Double
        public var apart: Double?

        public init(x: Double, y: Double, apart: Double? = nil) {
            self.x = x
            self.y = y
            self.apart = apart
        }
    }

    /// After a gap longer than this nothing is compared: the film stood.
    static let longestGap = 0.3
    static let looked = 6

    public private(set) var measured = FilmLineMeasurement()
    private struct Frame: Hashable {
        var at: Double
        var spots: [Place: Spot]
    }
    private var last: Frame?
    private var before: Frame?

    public init() {}

    /// The places looked at of a leg `length` metres long that is drawn up to `tip` (0 ... 1), where the screen is `across` metres wide: the
    /// last few behind the light, a quarter of the screen apart or less. Always the same ones: twice as many as it comes nearer.
    public static func places(upTo tip: Double, length: Double, across: Double) -> [Double] {
        guard tip > 0, tip <= 1, length > 0, length.isFinite, across > 0, across.isFinite else { return [] }
        let parts = pow(2, min(max((log2(length / across) + 2).rounded(.up), 2), 24)), last = (tip * parts).rounded(.down)
        return (0..<looked).map { (last - Double($0)) / parts }.filter { $0 >= 0 }
    }

    /// The frame for `screen` (the display link's time) has the line at these places. `pictures`: how much of the map they cover, 0 ... 1.
    public mutating func frame(at screen: Double, moment: @autoclosure () -> FilmMoment, pictures: Double, spots: [Place: Spot]) {
        defer { last = Frame(at: screen, spots: spots) }
        guard let last, screen > last.at, screen - last.at <= Self.longestGap else { return before = nil }
        let gap = screen - last.at
        func made(_ points: Double) -> FilmLineMeasurement.Moment {
            .init(points: points, at: moment(), pictures: Int((min(max(pictures, 0), 1) * 100).rounded()), gap: Int((gap * 1_000).rounded()))
        }
        if let apart = spots.values.compactMap(\.apart).filter(\.isFinite).max(), apart > measured.apart?.points ?? 0 { measured.apart = made(apart) }
        var next: Frame? = last
        if let before, last.at > before.at {
            let much = gap / (last.at - before.at)
            let steps: [Double] = spots.compactMap { place, now in
                guard let one = last.spots[place], let two = before.spots[place] else { return nil }
                let step = Self.beside(now, from: one, by: ((one.x - two.x) * much, (one.y - two.y) * much))
                return step.isFinite ? step : nil
            }
            if let farthest = steps.max() {
                measured.frames += 1
                if farthest > measured.farthest?.points ?? 0 { measured.farthest = made(farthest) }
                if farthest > FilmLineMeasurement.seen {
                    measured.jumps += 1
                    // The next frame goes on from where the line is now: back at rest it has not jumped again.
                    next = nil
                }
            }
        }
        before = next
    }

    /// How far `now` lies beside the way it was on: from where it was, at most as far on as it would have gone (`by`). It may come to rest.
    private static func beside(_ now: Spot, from one: Spot, by way: (x: Double, y: Double)) -> Double {
        let x = now.x - one.x, y = now.y - one.y, long = way.x * way.x + way.y * way.y
        let share = long > 0 ? min(max((x * way.x + y * way.y) / long, 0), 1) : 0
        return hypot(x - way.x * share, y - way.y * share)
    }

    /// A new picture of the line was drawn; the main thread waited so long for the graphics chip, seconds.
    public mutating func drew(waited: Double) {
        measured.pictures += 1
        guard waited > 0, waited.isFinite else { return }
        measured.waited += waited
        measured.longestWait = max(measured.longestWait, Int((min(waited, 1_000) * 1_000).rounded()))
    }

    /// The film stands: the time until the next frame does not count.
    public mutating func paused() { (last, before) = (nil, nil) }
}
