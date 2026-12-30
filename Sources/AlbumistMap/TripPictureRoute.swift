import Foundation
import AlbumistCore

/// The line, the dots and the names of a trip's picture, laid out in points of the picture (`TripPictureLayout`). The view draws exactly
/// this and nothing it has to know a place for: whole points, no coordinates.
public struct TripPictureDrawing: Equatable, Sendable {
    public typealias Point = NaturalEarthProjection.Point

    public enum Step: Equatable, Sendable {
        case move(Point)
        case line(Point)
        case curve(Point, control1: Point, control2: Point)
    }

    public struct Dot: Equatable, Sendable {
        public var middle: Point
        public var radius: Double
        /// The place of the outline: with a glow round it.
        public var glows = false
    }

    public struct Name: Equatable, Sendable {
        public var text: String
        /// The left end of its base line.
        public var start: Point
        public var width: Double
        public var size: Double
    }

    /// Every leg once; empty for a trip to one town.
    public var line: [Step] = []
    public var lineWidth = 0.0
    /// The country's outline; empty for a route.
    public var outline: [[Point]] = []
    public var dots: [Dot] = []
    public var names: [Name] = []

    public init() {}
}

/// Where a trip's picture draws its line, and how large.
public struct TripPictureBox: Equatable, Sendable {
    public var x: Double, y: Double, width: Double, height: Double
    public var nameSize: Double, lineWidth: Double, dot: Double

    /// Under the name, right of the numbers, on a picture with a photo.
    public static let underPhoto = TripPictureBox(x: 122, y: 362, width: 259, height: 130, nameSize: 12.5, lineWidth: 2.6, dot: 4.2)
    /// The upper part of a picture without a photo, down to the small line over its name; `title`: the height of the name's lines.
    public static func alone(title: Double) -> TripPictureBox {
        let room = TripPictureLayout.height - TripPictureLayout.rowTop - title - TripPictureLayout.kicker - 14 - 44
        return TripPictureBox(x: 44, y: 44, width: 317, height: min(300, room), nameSize: 14, lineWidth: 3.2, dot: 5)
    }

    func contains(_ frame: TripPictureFrame) -> Bool {
        frame.left >= x - 2 && frame.right <= x + width + 4 && frame.top >= y - 4 && frame.bottom <= y + height + 6
    }
}

/// A box taken by a name, a dot or a piece of the line.
struct TripPictureFrame: Equatable {
    var left: Double, top: Double, right: Double, bottom: Double

    init(left: Double, top: Double, right: Double, bottom: Double) {
        (self.left, self.top, self.right, self.bottom) = (left, top, right, bottom)
    }

    init(round point: TripPictureDrawing.Point, _ reach: Double) {
        self.init(left: point.x - reach, top: point.y - reach, right: point.x + reach, bottom: point.y + reach)
    }

    func meets(_ other: TripPictureFrame) -> Bool {
        left < other.right && other.left < right && top < other.bottom && other.top < bottom
    }
}

/// Lays out a route: every leg once, a chain or a ring as a soft line, the trips out of one place as straight lines, the first and the
/// last place always with their name, the others as long as they fit.
public struct TripPictureRoute {
    typealias Point = TripPictureDrawing.Point

    /// A leg between two stops, the smaller index first.
    private struct Leg: Hashable {
        var a: Int, b: Int

        init(_ a: Int, _ b: Int) { (self.a, self.b) = (min(a, b), max(a, b)) }
    }

    private let stops: [TripPicture.Stop]
    private let order: [Int]
    /// In the order they were first gone, as they were gone.
    private let legs: [(from: Int, to: Int)]
    /// How often each stop is an end of a leg.
    private let ends: [Int]
    /// Mercator, longitudes running on over the date line.
    private let flat: [Point]
    private let box: TripPictureBox
    private let width: (String, Double) -> Double

    /// `width`: how wide a text is in the names' font at a size.
    public static func drawing(stops: [TripPicture.Stop], order: [Int], in box: TripPictureBox,
                               width: @escaping (String, Double) -> Double) -> TripPictureDrawing {
        guard stops.count >= 2, order.count >= 2, order.allSatisfy(stops.indices.contains) else { return TripPictureDrawing() }
        return TripPictureRoute(stops: stops, order: order, box: box, width: width).drawing()
    }

    private init(stops: [TripPicture.Stop], order: [Int], box: TripPictureBox, width: @escaping (String, Double) -> Double) {
        // Each stop's longitude next to that of the stop it was first reached from: over the date line it runs on to 181 degrees, not back
        // round the world (as `FilmRoute`).
        var longitudes = stops.map(\.coordinate.longitude), placed: Set<Int> = [order[0]]
        for (from, to) in zip(order, order.dropFirst()) where placed.insert(to).inserted {
            while longitudes[to] - longitudes[from] > 180 { longitudes[to] -= 360 }
            while longitudes[to] - longitudes[from] < -180 { longitudes[to] += 360 }
        }
        flat = zip(stops, longitudes).map { stop, longitude in
            let latitude = min(84, max(-84, stop.coordinate.latitude)) * .pi / 180
            return Point(x: longitude * .pi / 180, y: -log(tan(.pi / 4 + latitude / 2)))
        }
        var seen = Set<Leg>(), legs: [(from: Int, to: Int)] = []
        // A leg that closes a journey round the world would run back across the whole picture: it is left out.
        for (from, to) in zip(order, order.dropFirst()) where from != to && abs(longitudes[from] - longitudes[to]) <= 180 {
            if seen.insert(Leg(from, to)).inserted { legs.append((from, to)) }
        }
        var ends = Array(repeating: 0, count: stops.count)
        for leg in legs {
            ends[leg.from] += 1
            ends[leg.to] += 1
        }
        self.stops = stops
        self.order = order
        self.legs = legs
        self.ends = ends
        self.box = box
        self.width = width
    }

    private func drawing() -> TripPictureDrawing {
        let first = order[0], last = order[order.count - 1]
        let texts = stops.map { $0.town.map { TripPictureWords.shortened($0, to: box.width * 0.46) { width($0, box.nameSize) } } }
        let widths = texts.map { $0.map { width($0, box.nameSize) } ?? 0 }
        var best: (score: Double, points: [Point])?, names: [Int: TripPictureDrawing.Name] = [:]
        // More places than this never find room for all their names: one try is enough.
        let many = stops.count > 40
        for scale in many ? [0.86] : [1, 0.93, 0.86, 0.79, 0.72] {
            for shift in many ? [0.5] : [0.5, 0.25, 0.75, 0, 1] {
                let points = laidOut(scale: scale, shift: shift)
                let own = placed(texts, widths, at: points, first: first, last: last)
                let score = Double(own.free) + Double(own.freeEnds) - (1 - scale) * 1.5 - abs(shift - 0.5) * 0.2
                if best.map({ score > $0.score + 1e-9 }) ?? true { (best, names) = ((score, points), own.names) }
            }
        }
        guard let best else { return TripPictureDrawing() }
        var drawing = TripPictureDrawing()
        drawing.line = line(best.points)
        drawing.lineWidth = box.lineWidth
        // A place without its name is a small dot; the ends are the largest.
        drawing.dots = best.points.indices.map { stop in
            let isEnd = stop == first || stop == last
            return TripPictureDrawing.Dot(middle: best.points[stop], radius: names[stop] == nil ? box.dot * (isEnd ? 1 : 0.55) : box.dot * (isEnd ? 1.35 : 1))
        }
        drawing.names = names.sorted { $0.key < $1.key }.map(\.value)
        return drawing
    }

    /// The stops in the box, as large as they fit, `scale` of it, `shift` from its left to its right end. Whole points: from the picture
    /// nobody measures where in a town the photos were taken.
    private func laidOut(scale: Double, shift: Double) -> [Point] {
        let pad = 8.0, wide = box.width * scale, high = box.height * scale
        let left = box.x + box.width * (1 - scale) * shift, top = box.y + box.height * (1 - scale) / 2
        let west = flat.map(\.x).min() ?? 0, east = flat.map(\.x).max() ?? 0, north = flat.map(\.y).min() ?? 0, south = flat.map(\.y).max() ?? 0
        let size = min((wide - 2 * pad) / max(east - west, 1e-6), (high - 2 * pad) / max(south - north, 1e-6))
        let x = left + (wide - size * (east - west)) / 2, y = top + (high - size * (south - north)) / 2
        return flat.map { Point(x: (x + ($0.x - west) * size).rounded(), y: (y + ($0.y - north) * size).rounded()) }
    }

    // MARK: Line

    private func line(_ points: [Point]) -> [TripPictureDrawing.Step] {
        guard ends.max() ?? 0 <= 2, let chain = chain() else {
            return legs.flatMap { [.move(points[$0.from]), .line(points[$0.to])] }
        }
        return Self.soft(chain.stops.map { points[$0] }, closed: chain.closed)
    }

    /// The stops of a chain from one end to the other, or round a ring; nil when the legs do not hang together (a leg left out).
    private func chain() -> (stops: [Int], closed: Bool)? {
        guard let start = ([order[0]] + legs.flatMap { [$0.from, $0.to] }).first(where: { ends[$0] == 1 }) ?? legs.first?.from else { return nil }
        var next: [Int: [Int]] = [:]
        for leg in legs {
            next[leg.from, default: []].append(leg.to)
            next[leg.to, default: []].append(leg.from)
        }
        var path = [start], gone = Set<Leg>()
        while let here = path.last, let there = next[here]?.first(where: { !gone.contains(Leg(here, $0)) }) {
            gone.insert(Leg(here, there))
            path.append(there)
        }
        guard gone.count == legs.count else { return nil }
        let closed = path.count > 3 && path.first == path.last
        return (closed ? path.dropLast() : path, closed)
    }

    /// A soft line through the points (Catmull-Rom, its handles no longer than 0.38 of the leg, so it never swings far out).
    static func soft(_ points: [Point], closed: Bool) -> [TripPictureDrawing.Step] {
        guard let first = points.first, points.count > 1 else { return [] }
        let count = points.count
        func point(_ index: Int) -> Point { closed ? points[(index + count) % count] : points[min(max(index, 0), count - 1)] }
        var steps: [TripPictureDrawing.Step] = [.move(first)]
        for index in 0..<(closed ? count : count - 1) {
            let before = point(index - 1), from = point(index), to = point(index + 1), after = point(index + 2)
            let longest = hypot(to.x - from.x, to.y - from.y) * 0.38
            func handle(_ a: Point, _ b: Point) -> (x: Double, y: Double) {
                let x = (b.x - a.x) * 0.5 / 3 * 1.6, y = (b.y - a.y) * 0.5 / 3 * 1.6, length = hypot(x, y)
                return length > longest ? (x / length * longest, y / length * longest) : (x, y)
            }
            let out = handle(before, to), back = handle(from, after)
            steps.append(.curve(to, control1: Point(x: from.x + out.x, y: from.y + out.y), control2: Point(x: to.x - back.x, y: to.y - back.y)))
        }
        return steps
    }

    /// Points on a drawn line, about three apart.
    static func along(_ steps: [TripPictureDrawing.Step]) -> [Point] {
        var here = Point(x: 0, y: 0), found: [Point] = []
        for step in steps {
            let from = here, to: Point, one: Point, two: Point
            switch step {
            case .move(let start):
                here = start
                continue
            case .line(let end): (to, one, two) = (end, from, end)
            case .curve(let end, let control1, let control2): (to, one, two) = (end, control1, control2)
            }
            let length = hypot(one.x - from.x, one.y - from.y) + hypot(two.x - one.x, two.y - one.y) + hypot(to.x - two.x, to.y - two.y)
            let count = max(1, Int((length / 3).rounded(.up)))
            for index in 1...count {
                let there = Double(index) / Double(count), left = 1 - there
                let a = left * left * left, b = 3 * left * left * there, c = 3 * left * there * there, d = there * there * there
                found.append(Point(x: a * from.x + b * one.x + c * two.x + d * to.x, y: a * from.y + b * one.y + c * two.y + d * to.y))
            }
            here = to
        }
        return found
    }

    // MARK: Names

    /// The eight spots round a dot: right, left, over, under, and the four corners; then four a little farther off, over and under it, for a
    /// place at the box's side whose soft line swings out beside it.
    private func spots(_ point: Point, _ wide: Double) -> [Point] {
        let size = box.nameSize
        return [Point(x: point.x + 9, y: point.y + size * 0.35), Point(x: point.x - 9 - wide, y: point.y + size * 0.35),
                Point(x: point.x - wide / 2, y: point.y - 11), Point(x: point.x - wide / 2, y: point.y + 11 + size * 0.75),
                Point(x: point.x + 7, y: point.y - 7), Point(x: point.x - 7 - wide, y: point.y - 7),
                Point(x: point.x + 7, y: point.y + 7 + size * 0.7), Point(x: point.x - 7 - wide, y: point.y + 7 + size * 0.7),
                Point(x: point.x - 10, y: point.y - 15), Point(x: point.x + 10 - wide, y: point.y - 15),
                Point(x: point.x - 10, y: point.y + 15 + size * 0.75), Point(x: point.x + 10 - wide, y: point.y + 15 + size * 0.75)]
    }

    private func frame(_ start: Point, _ wide: Double) -> TripPictureFrame {
        TripPictureFrame(left: start.x, top: start.y - box.nameSize * 0.78, right: start.x + wide, bottom: start.y + box.nameSize * 0.2)
    }

    /// `free`: how many names found a free spot, `freeEnds`: how many of them are the first and the last place.
    private struct Names {
        var names: [Int: TripPictureDrawing.Name] = [:], free = 0, freeEnds = 0
    }

    /// The names: the first and the last place always, where they fit best, then the others that find a free spot.
    private func placed(_ texts: [String?], _ widths: [Double], at points: [Point], first: Int, last: Int) -> Names {
        // The line as it is drawn: a soft one swings out beside the straight way between two stops.
        var used = points.map { TripPictureFrame(round: $0, 5) }
        used += Self.along(line(points)).map { TripPictureFrame(round: $0, box.lineWidth / 2 + 1.2) }
        var placed = Names()
        for stop in [first, last] + points.indices.filter({ $0 != first && $0 != last }) where placed.names[stop] == nil {
            guard let text = texts[stop], !text.isEmpty else { continue }
            let wide = widths[stop], isEnd = stop == first || stop == last
            let spot = spots(points[stop], wide).first { spot in
                let own = frame(spot, wide)
                return box.contains(own) && !used.contains { $0.meets(own) }
            }
            if spot != nil {
                placed.free += 1
                placed.freeEnds += isEnd ? 1 : 0
            }
            guard let start = spot ?? (isEnd ? forced(wide, at: stop, points, Array(placed.names.values)) : nil) else { continue }
            placed.names[stop] = TripPictureDrawing.Name(text: text, start: start, width: wide, size: box.nameSize)
            used.append(frame(start, wide))
        }
        return placed
    }

    /// Where nothing is free round the first or the last place: inside the box, over as few dots as possible, never over the other name.
    private func forced(_ wide: Double, at stop: Int, _ points: [Point], _ names: [TripPictureDrawing.Name]) -> Point? {
        let others = names.map { frame($0.start, $0.width) }, dots = points.map { TripPictureFrame(round: $0, 4) }
        let inside = spots(points[stop], wide).map { spot in
            Point(x: min(max(spot.x, box.x - 2), box.x + box.width + 4 - wide),
                  y: min(max(spot.y, box.y - 4 + box.nameSize * 0.78), box.y + box.height + 6 - box.nameSize * 0.2))
        }
        func covered(_ spot: Point) -> Int { dots.count { $0.meets(frame(spot, wide)) } }
        return inside.filter { spot in !others.contains { $0.meets(frame(spot, wide)) } }.min { covered($0) < covered($1) }
    }
}
