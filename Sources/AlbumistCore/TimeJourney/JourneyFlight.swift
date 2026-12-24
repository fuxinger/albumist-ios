import Foundation

/// The flight through the years (A195), as pure numbers: where it is at a moment, and where each photo stands on the screen then.
/// Ported from the accepted draft (`zeitreise-2026-12-23`, „Lichter“) with its times and sizes; the view only draws it.
///
/// Time here is the show's own clock in seconds. It stands still while a finger rests on the photo, during a call or while the app
/// is not in front, and goes on at the same place.
public struct JourneyFlight: Hashable, Sendable {
    /// The title stands alone before the first year.
    public static let title: Double = 1.8
    /// The way to a year, and the look at it.
    public static let fly: Double = 1.15
    public static let look: Double = 1.55
    /// From the last year onto the start page.
    public static let landing: Double = 1.25
    /// To the year under the finger.
    public static let jump: Double = 0.42
    /// During the look the photo still moves a little towards the viewer.
    static let drift: Double = 0.035
    /// Before the first year.
    static let start: Double = -0.8
    /// The front photo's own light (HDR) is asked for so long before the photo stands, on the last, slow bit of its way, and takes so
    /// long to fade again.
    static let lightAhead: Double = 0.35
    static let lightFades: Double = 0.4

    /// The years with a trip, oldest first.
    public let years: [Int]

    public init(years: [Int]) { self.years = years }

    /// When the flight to stop `index` begins.
    public func begin(of index: Int) -> Double { Self.title + Double(index) * (Self.fly + Self.look) }
    /// When the look at stop `index` begins: where a jump goes on from.
    public func arrival(at index: Int) -> Double { begin(of: index) + Self.fly }
    /// When the landing begins.
    public var end: Double { begin(of: years.count) }
    public var total: Double { end + Self.landing }

    /// Where the flight is at `time`: whole numbers are the looks at a year, in between the way there.
    public func position(at time: Double) -> Double {
        guard !years.isEmpty, time > begin(of: 0) else { return Self.start }
        let index = min(years.count - 1, Int((time - Self.title) / (Self.fly + Self.look)))
        let since = time - begin(of: index)
        let from = index == 0 ? Self.start : Double(index - 1) + Self.drift
        if since < Self.fly { return Self.mix(from, Double(index), Self.easeInOut(since / Self.fly)) }
        return Double(index) + Self.drift * Self.clamp((since - Self.fly) / Self.look)
    }

    /// The stop on the screen at a position, and how near it is (0 there, 0.5 half way).
    public func nearest(to position: Double) -> (index: Int, distance: Double) {
        let index = Int(Self.clamp(position.rounded(), 0, Double(max(0, years.count - 1))))
        return (index, abs(position - Double(index)))
    }

    /// The year on the line at a position, in between with a fraction: years without a trip roll through on the way.
    public func year(at position: Double) -> Double {
        guard let last = years.last else { return 0 }
        let place = Self.clamp(position, 0, Double(years.count - 1))
        let index = Int(place)
        guard index + 1 < years.count else { return Double(last) }
        return Double(years[index]) + (place - Double(index)) * Double(years[index + 1] - years[index])
    }

    /// The stop for a year under the finger: the nearest with a trip.
    public func stop(nearest year: Double) -> Int {
        years.indices.min { (abs(Double(years[$0]) - year), $0) < (abs(Double(years[$1]) - year), $1) } ?? 0
    }

    /// The name of the place fades while the next year comes.
    public func placeOpacity(at position: Double) -> Double { 1 - Self.step(0.12, 0.42, nearest(to: position).distance) }

    /// How far everything of the flight is there (after the title).
    public static func opening(at time: Double) -> Double { step(title + 0.15, title + 0.6, time) }
    /// The title alone in the middle, and how large it is.
    public static func titleOpacity(at time: Double) -> Double { step(0.2, 0.8, time) * (1 - step(title - 0.1, title + 0.3, time)) }
    public static func titleScale(at time: Double) -> Double { mix(0.94, 1, step(0.2, 1.2, time)) + step(title, title + 0.7, time) * 0.5 }
    /// The number of the photos read goes as the lights leave.
    public static func numberOpacity(at time: Double) -> Double { 1 - step(-0.1, 0.45, time) }

    // MARK: Photos

    /// Where a photo passes by.
    struct Side {
        var side: Double
        var height: Double
        var depth: Double
        var size: Double
    }

    static let sides = [
        Side(side: -1, height: -95, depth: -0.34, size: 1), Side(side: 1, height: 58, depth: -0.24, size: 0.92),
        Side(side: -1, height: 120, depth: 0.20, size: 0.95), Side(side: 1, height: -118, depth: 0.28, size: 1.05),
    ]

    /// Where a photo stands: its middle from the middle of the front photo, its size against its frame, its tilt in degrees.
    public struct Placement: Hashable, Sendable {
        public var x: Double
        public var y: Double
        public var scale: Double
        public var degrees: Double
        public var opacity: Double
        /// Photos further away are darker.
        public var brightness: Double
        /// Nearer photos lie over further ones.
        public var depth: Double
    }

    /// The photo `number` (0: the one in front) of stop `index` at `position`; nil when it is out of sight. `size`: the screen's.
    public static func place(_ number: Int, of index: Int, at position: Double, size: (width: Double, height: Double)) -> Placement? {
        guard number <= sides.count else { return nil }
        let side = number > 0 ? sides[number - 1] : nil
        let z = Double(index) + (side?.depth ?? 0) - position
        guard z <= 1.9, z >= -0.5 else { return nil }
        let near = 1 / max(0.12, 1 + z * 1.85)
        // Beside the front photo they are gone sooner than it, so that nothing covers it.
        let opacity = step(1.7, 0.75, z) * (side == nil ? step(-0.24, -0.05, z) : step(-0.40, -0.10, z))
        guard opacity > 0 else { return nil }
        var placed = Placement(x: 0, y: 0, scale: near * (side?.size ?? 1), degrees: 0, opacity: opacity,
                               brightness: z > 0.1 ? mix(1, 0.55, clamp(z - 0.1)) : 1, depth: -z)
        if let side {
            placed.x = side.side * size.width * 0.47 * near * (side.depth < 0 ? 0.86 : 1.12)
            placed.y = side.height * size.height / 874 * near * 1.05
            placed.degrees = side.side * (side.depth < 0 ? 3 : -2)
        }
        return placed
    }

    /// „Bewegung reduzieren“: the front photo alone, blending over in place.
    public static func still(_ index: Int, at position: Double) -> Double { clamp(1.5 - abs(position - Double(index)) * 2.4) }

    /// The blurred picture of the year behind everything.
    public static func backdrop(_ index: Int, at position: Double) -> Double { clamp(1 - abs(position - Double(index)) / 0.85) * 0.95 }

    // MARK: Landing

    /// The front photo on its way to the start page: how far (0…1), and how much of the words and of the dark room is left.
    public struct Landing: Hashable, Sendable {
        public var way: Double
        public var words: Double
        public var room: Double
    }

    public static func landing(at progress: Double) -> Landing {
        let l = clamp(progress)
        return Landing(way: easeInOut(l), words: 1 - step(0, 0.26, l), room: 1 - step(0.16, 0.66, l))
    }

    // MARK: Curves

    public static func clamp(_ x: Double, _ low: Double = 0, _ high: Double = 1) -> Double { max(low, min(high, x)) }
    public static func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
    /// Slow, fast, slow.
    public static func easeInOut(_ x: Double) -> Double {
        let t = clamp(x)
        return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }
    public static func easeOut(_ x: Double) -> Double { 1 - pow(1 - clamp(x), 3) }
    /// 0 up to `a`, 1 from `b` on, smooth between (also downwards, with `a` above `b`).
    public static func step(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = clamp((x - a) / (b - a))
        return t * t * (3 - 2 * t)
    }
}

/// The clock of the show and what a finger does to it: it runs, holds, jumps to a year and ends. The app gives it the time that has
/// passed (`advance`); nothing else moves it, so a call, the lock or another app leaves it where it was.
public struct JourneyClock: Hashable, Sendable {
    public let flight: JourneyFlight
    /// The show's time, from the title on.
    public private(set) var time: Double = 0
    public private(set) var position: Double
    /// A finger rests on the photo.
    public var isHeld = false
    private struct Jump: Hashable, Sendable {
        var from: Double
        var to: Int
        var since: Double
    }
    private var jump: Jump?
    public var isJumping: Bool { jump != nil }
    /// A finger is on the line: the show stays at its year.
    public private(set) var isScrubbing = false

    public init(flight: JourneyFlight) {
        self.flight = flight
        position = flight.position(at: 0)
    }

    /// The longest step it takes at once: after a pause of the drawing the show does not skip ahead.
    static let longestStep = 0.05

    public mutating func advance(by seconds: Double) {
        let passed = JourneyFlight.clamp(seconds.isFinite ? seconds : 0, 0, Self.longestStep)
        if var going = jump {
            going.since += passed
            position = JourneyFlight.mix(going.from, Double(going.to), JourneyFlight.easeInOut(going.since / JourneyFlight.jump))
            jump = going
            if going.since >= JourneyFlight.jump {
                jump = nil
                time = flight.arrival(at: going.to)
                position = flight.position(at: time)
            }
            return
        }
        guard !isHeld, !isScrubbing else { return }
        time = min(flight.total, time + passed)
        position = flight.position(at: time)
    }

    /// Between the title and the landing a finger moves the show.
    public var answersFinger: Bool { (time >= JourneyFlight.title + 0.5 || jump != nil) && time < flight.end }
    public var isLanding: Bool { time >= flight.end }

    /// The stop whose front photo may show in its own light now, brighter than white (HDR; Fuchs 23.12.2026, E30-140: „Warum nicht
    /// alles?“): the one that stands there, from shortly before it does until the next year begins. One photo at a time, since the first
    /// analysis works meanwhile; none before the first year and while a finger's jump goes past others, and the last one is ordinary
    /// again before it lands: the start page's card is.
    public var shining: Int? {
        guard jump == nil, !flight.years.isEmpty else { return nil }
        let index = flight.nearest(to: position).index, isLast = index == flight.years.count - 1
        let from = flight.arrival(at: index) - JourneyFlight.lightAhead
        let until = isLast ? flight.end - JourneyFlight.lightFades : flight.begin(of: index + 1)
        return time >= from && time < until ? index : nil
    }
    public var isOver: Bool { time >= flight.total }
    /// The landing, 0…1.
    public var landing: Double { JourneyFlight.clamp((time - flight.end) / JourneyFlight.landing) }

    /// The finger on the line at a year (with a fraction): to the nearest year with a trip.
    public mutating func scrub(to year: Double) {
        guard answersFinger else { return }
        isScrubbing = true
        go(to: flight.stop(nearest: year))
    }

    public mutating func endScrub() { isScrubbing = false }

    /// A swipe over the photo: one year on (`1`) or back (`-1`).
    public mutating func swipe(_ direction: Int) {
        guard answersFinger else { return }
        isHeld = false
        go(to: (jump?.to ?? flight.nearest(to: position).index) + direction)
    }

    /// To a year at once, as VoiceOver's adjustable year does.
    public mutating func go(to index: Int) {
        guard !flight.years.isEmpty else { return }
        let target = min(flight.years.count - 1, max(0, index))
        if jump?.to == target { return }
        if jump == nil, flight.nearest(to: position).index == target, flight.nearest(to: position).distance <= JourneyFlight.drift + 1e-9 { return }
        // The clock goes along at once: the line and the end count from there.
        time = flight.arrival(at: target)
        jump = Jump(from: position, to: target, since: 0)
    }
}
