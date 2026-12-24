import Foundation

/// The lights (A195, Fuchs 23.12.2026: „Lichter“): while the library is read they come in from outside and circle slowly around the
/// number; then they flow down and are the line of the years, the first years first. A year with many photos is denser and wider.
/// Behind the head they are golden, before it cool and white.
///
/// Pure numbers from the draft; the view draws one soft dot per light.
public struct JourneyLights: Sendable {
    /// „Ein Licht für je etwa 40 Fotos“, but never so few that there is no line, and never more than the iPhone draws with ease.
    static let photosPerLight = 38.0
    public static let fewest = 180
    public static let most = 650

    /// What makes one light different from the others. Fixed, so that the same moment always looks the same.
    struct Light: Sendable {
        var dx: Double, dy: Double, angle: Double, distance: Double, size: Double, wave: Double, birth: Double, order: Double
    }

    let lights: [Light]
    /// The year of each light, counted from the first year of the line; empty while the years are not known.
    private(set) var yearOf: [Int] = []
    public private(set) var years: ClosedRange<Int>?
    /// How many photos a year has against the fullest one.
    private(set) var fullness: [Double] = []

    public static func count(photos: Int) -> Int { min(most, max(fewest, Int(Double(max(0, photos)) / photosPerLight))) }

    public init(photos: Int) {
        var seed = 7
        func random() -> Double {
            seed = (seed * 16_807) % 2_147_483_647
            return Double(seed) / 2_147_483_647
        }
        func bell() -> Double { (random() + random() + random() + random() - 2) * 0.87 }
        lights = (0..<Self.count(photos: photos)).map { _ in
            Light(dx: bell() * 0.92, dy: bell(), angle: random() * 2 * .pi, distance: pow(random(), 1.7), size: 0.5 + pow(random(), 3) * 1.5,
                  wave: random() * 2 * .pi, birth: random(), order: random())
        }
    }

    public var number: Int { lights.count }

    /// The years of the line and their share of the lights, once the photos are read. `photos`: how many each year has.
    /// The line covers the years of the trips and those around them that hold real life: a few photos with a wrong date (1970, a
    /// scan) do not stretch it.
    public mutating func setYears(photos: [Int: Int], stops: [Int], now: Int) {
        guard let firstStop = stops.min(), let lastStop = stops.max() else { return }
        let known = photos.filter { $0.value > 0 && $0.key <= max(now, lastStop) }
        let all = known.values.reduce(0, +)
        var first = firstStop
        var before = 0
        for year in known.keys.sorted() {
            before += known[year] ?? 0
            if Double(before) >= 0.01 * Double(all) { first = min(first, year); break }
        }
        let last = max(lastStop, known.keys.max() ?? lastStop)
        let range = first...last
        years = range
        let counts = range.map { Double(known[$0] ?? 0) }
        let top = max(1, counts.max() ?? 1)
        fullness = counts.map { $0 / top }
        // Every year has a light or two, the rest by its photos.
        let shares = counts.map { max($0, 0.004 * max(1, counts.reduce(0, +))) }
        let sum = shares.reduce(0, +)
        yearOf = []
        yearOf.reserveCapacity(lights.count)
        var reached = 0.0
        for (year, share) in shares.enumerated() {
            reached += share
            let upTo = year == shares.count - 1 ? lights.count : Int((reached / sum * Double(lights.count)).rounded())
            while yearOf.count < upTo { yearOf.append(year) }
        }
    }

    // MARK: Drawing

    /// The room on the screen, in points.
    public struct Room: Hashable, Sendable {
        public var width: Double
        public var height: Double
        /// The middle of the number the lights circle around, and how much stays free around it.
        public var centreX: Double
        public var centreY: Double
        public var free: Double
        /// The height of the line, and its left and right end.
        public var line: Double
        public var inset: Double

        public init(width: Double, height: Double, centreX: Double, centreY: Double, free: Double, line: Double, inset: Double = 24) {
            self.width = width
            self.height = height
            self.centreX = centreX
            self.centreY = centreY
            self.free = free
            self.line = line
            self.inset = inset
        }

        /// The middle of a year on the line (`year` counted from the first one, with a fraction), of `count` years.
        public func x(of year: Double, count: Int) -> Double { inset + (year + 0.5) * (width - 2 * inset) / Double(max(1, count)) }
        /// And back: the year under a finger.
        public func year(at x: Double, count: Int) -> Double {
            JourneyFlight.clamp((x - inset) / max(1, width - 2 * inset) * Double(count) - 0.5, 0, Double(max(0, count - 1)))
        }
        /// The line is a gentle wave.
        public func y(at x: Double) -> Double { line + sin(x / max(1, width) * 5.2 + 0.5) * 7 }
    }

    /// One soft dot: its middle, its diameter (with its glow), how bright, golden or cool.
    public struct Dot: Hashable, Sendable {
        public var x: Double
        public var y: Double
        public var size: Double
        public var opacity: Double
        public var isGolden: Bool
    }

    /// What the lights follow at one moment.
    public struct Moment: Sendable {
        /// Since the page appeared: they come in one after the other and then circle and glimmer.
        public var seconds: Double
        /// The show's clock (`JourneyClock.time`); below 0 while the library is read.
        public var show: Double
        /// The year the flight is at, counted from the first year of the line; nil before the flight.
        public var head: Double?
        public var opening: Double
        /// „Bewegung reduzieren“: they stand, and blend over from the ring to the line.
        public var still: Bool

        public init(seconds: Double, show: Double = -1, head: Double? = nil, opening: Double = 0, still: Bool = false) {
            (self.seconds, self.show, self.head, self.opening, self.still) = (seconds, show, head, opening, still)
        }
    }

    /// The dots at one moment.
    public func dots(at now: Moment, in room: Room) -> [Dot] {
        let seconds = now.seconds, show = now.show, head = now.head, opening = now.opening, still = now.still
        let count = max(1, years.map(\.count) ?? 1), width = (room.width - 2 * room.inset) / Double(count)
        let headX = head.map { room.x(of: $0, count: count) } ?? 0, moving = still ? 0 : seconds
        var out: [Dot] = []
        out.reserveCapacity(lights.count)
        for (index, light) in lights.enumerated() {
            let age = JourneyFlight.clamp((seconds - light.birth * Self.arriving) / 0.9)
            guard age > 0 else { continue }
            let year = yearOf.isEmpty ? nil : yearOf[index]
            // The way down: the first years first.
            let late = year.map { Double($0) / Double(count) * 0.7 } ?? 0
            let flow = year == nil ? 0 : still ? JourneyFlight.step(0, 0.8, show) : JourneyFlight.easeInOut((show + 0.1 - late - light.order * 0.25) / 1.25)
            let gone = 1 - JourneyFlight.easeOut(age)
            let angle = light.angle + moving * 0.16 / (1 + light.distance) - gone * 0.7
            let radius = room.free + light.distance * 210 + (still ? 0 : gone * 260)
            let ring = (x: room.centreX + cos(angle) * radius, y: room.centreY + sin(angle) * radius * 1.06)
            var x = ring.x, y = ring.y, targetX = ring.x
            if let year {
                targetX = room.x(of: Double(year), count: count) + light.dx * width
                let targetY = room.y(at: targetX) + light.dy * (4 + 11 * fullness[year])
                if still {
                    (x, y) = flow < 0.5 ? ring : (targetX, targetY)
                } else {
                    x = JourneyFlight.mix(ring.x, targetX, flow) + sin(flow * .pi) * (light.order - 0.5) * 90
                    y = JourneyFlight.mix(ring.y, targetY, flow)
                }
            }
            let isPast = head != nil && opening > 0 && targetX <= headX + 2
            let near = head == nil ? 0 : opening * exp(-pow((targetX - headX) / max(1, width * 0.8), 2))
            let glimmer = 0.72 + 0.28 * sin(light.wave + moving * 1.7)
            let onLine = isPast ? 0.95 : opening > 0 ? 0.45 : 0.8
            var opacity = JourneyFlight.step(0, 0.5, age) * glimmer * JourneyFlight.mix(JourneyFlight.mix(1, 0.35, light.distance), onLine, flow)
            opacity *= (1 + near * 0.5) * (still ? abs(flow - 0.5) * 2 : 1)
            let golden = isPast || (opening <= 0 || flow < 0.6) && light.order < 0.55
            out.append(Dot(x: x, y: y, size: (light.size + 0.25) * JourneyFlight.mix(14, 9.5 + near * 5, flow), opacity: min(1, max(0, opacity)),
                           isGolden: golden))
        }
        return out
    }

    /// All lights are there after so many seconds.
    static let arriving = 2.5

    /// The years written under the line: every one where there is room, else every second, third …
    public static func labels(_ years: ClosedRange<Int>, width: Double, room: Double) -> [Int] {
        let each = width / Double(years.count)
        let step = max(1, Int((room / max(1, each)).rounded(.up)))
        return years.filter { ($0 - years.lowerBound) % step == 0 }
    }
}
