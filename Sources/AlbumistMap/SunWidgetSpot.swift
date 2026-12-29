import Foundation

/// Which part of a photo the sun widget shows, and where the sun stands in it over the day (A254, E30-203). The part stays the same from
/// morning to night, only the sun moves: low on the left, high in the middle, low on the right.
public struct SunWidgetSpot: Hashable, Sendable {
    /// The widget's sizes. The small one shows a landscape of the app, never a photo: iOS also puts small widgets on CarPlay, StandBy and
    /// Apple's screens for the home, and a photo stays on the iPhone.
    public enum Size: String, Codable, Hashable, Sendable, CaseIterable {
        case small, medium, large

        /// Points on the large iPhone; every other iPhone's widget has nearly the same shape.
        public var points: (width: Double, height: Double) {
            switch self {
            case .small: (164.333, 164.333)
            case .medium: (349.667, 164.333)
            case .large: (349.667, 365)
            }
        }
        /// The sun's radius.
        public var radius: Double {
            switch self {
            case .small: 45
            case .medium: 43
            case .large: 56
            }
        }
        /// How far the sun keeps from the edge, and from which share of the height on the land has to carry the words.
        var margin: Double { self == .large ? 16 : 9 }
        var words: Double { self == .large ? 0.80 : 0.74 }
        /// The lowest place of the sun, in points: it must not shine behind the words.
        var lowest: Double { points.height * words - radius * 0.75 }
        /// How many points at the bottom lie in shade for the words.
        var shade: Double {
            switch self {
            case .small: 60
            case .medium: 74
            case .large: 110
            }
        }
    }

    /// One place of the sun: its middle in points from the widget's upper left corner, and the share of it something stands before.
    public struct Place: Hashable, Sendable {
        public var x: Double
        public var y: Double
        public var hidden: Double
    }

    public let size: Size
    /// The part of the photo, in shares of its width and height.
    public let x: Double, y: Double, width: Double, height: Double
    /// The sun's way from sunrise to sunset, a place for each sixteenth of the day, none of them with something before the date.
    public let way: [Place]
    public var morning: Place { way[0] }
    public var noon: Place { way[Self.parts / 2] }
    public var evening: Place { way[Self.parts] }

    static let parts = 16
    /// The date stays free: at most this share of it may be covered. At most that much of the sun.
    static let dateHidden: Float = 0.02, sunHidden: Float = 0.30
    /// Below it the words need this much land.
    static let landUnderWords: Float = 0.72
    /// Points of the widget per point of the picture this is worked out in.
    private static let scale = 2.0

    /// The best part of the photo, or nil where no part leaves room for the sun. `aspect`: the photo's width by its height.
    init?(sky: SunWidgetSky, size: Size) {
        let points = size.points, columns = Int((points.width / Self.scale).rounded()), rows = Int((points.height / Self.scale).rounded())
        let light = FilmPlane(width: sky.width, height: sky.height, values: sky.colors.map(SunWidgetLight.luminance))
        var best: (cost: Float, zoom: Int, left: Int, top: Int)?
        var fields: [Field] = []
        for (number, zoom) in [1, 1.15, 1.35].enumerated() {
            let field = Field(sky: sky, light: light, size: size, columns: columns, rows: rows, zoom: zoom)
            fields.append(field)
            for top in Self.steps(field.land.height - rows, 7) {
                for left in Self.steps(field.land.width - columns, 9) {
                    guard let cost = field.cheapest(left: left, top: top, size: size, zoom: zoom), cost < best?.cost ?? 9 else { continue }
                    best = (cost, number, left, top)
                }
            }
        }
        guard let best else { return nil }
        let field = fields[best.zoom], wide = Double(field.land.width), high = Double(field.land.height)
        guard let way = field.way(left: best.left, top: best.top, size: size) else { return nil }
        self.size = size
        (x, y, width, height) = (Double(best.left) / wide, Double(best.top) / high, Double(columns) / wide, Double(rows) / high)
        self.way = way
    }

    /// `count` even steps from 0 to `room`.
    private static func steps(_ room: Int, _ count: Int) -> [Int] {
        guard room > 0 else { return [0] }
        return Array(Set((0..<count).map { Int((Double(room * $0) / Double(count - 1)).rounded()) })).sorted()
    }

    /// Where the sun has half set behind the land, at its evening place: there it is played (E30-203). `land`: the widget's part of the photo
    /// (`SunWidgetSky.matte`). Never so low that it stands in the words.
    func sunk(behind land: FilmPlane) -> Place {
        let scale = Double(land.width) / size.points.width, radius = size.radius, low = size.points.height * size.words - radius * 0.4
        func hidden(_ y: Double) -> Double {
            var before = 0.0, count = 0.0
            for v in stride(from: -0.95, through: 0.95, by: 0.1) {
                for u in stride(from: -0.95, through: 0.95, by: 0.1) where u * u + v * v < 1 {
                    count += 1
                    before += Double(land.value(Float((evening.x + u * radius) * scale - 0.5), Float((y + v * radius) * scale - 0.5)))
                }
            }
            return before / count
        }
        var y = evening.y, share = hidden(y)
        while share < 0.5, y < low { (y, share) = (y + 1, hidden(y + 1)) }
        return Place(x: evening.x, y: y, hidden: share)
    }

    /// Where the sun stands when `share` of the day is over (0 sunrise, 1 sunset).
    public func place(at share: Double) -> Place { way[Int((min(max(share, 0), 1) * Double(Self.parts)).rounded())] }
}

extension SunWidgetSpot {
    /// The photo at one zoom, a point per two of the widget: for every point, how much of a sun with its middle there would be hidden.
    private struct Field {
        let land: FilmPlane
        /// The hidden share of the sun, of the date in it, and how bright the sky is around (1: the photo's brightest sky).
        let sun: FilmPlane, date: FilmPlane, bright: FilmPlane
        let columns: Int, rows: Int

        init(sky: SunWidgetSky, light: FilmPlane, size: Size, columns: Int, rows: Int, zoom: Double) {
            let grow = zoom * max(Double(columns) / Double(sky.width), Double(rows) / Double(sky.height))
            let wide = max(columns, Int((Double(sky.width) * grow).rounded())), high = max(rows, Int((Double(sky.height) * grow).rounded()))
            let land = sky.land.scaled(to: wide, high)
            self.land = land
            (self.columns, self.rows) = (columns, rows)
            let r = size.radius / SunWidgetSpot.scale
            sun = land.meanInCircle(r)
            date = land.meanInBox(left: Int(0.66 * r), right: Int(0.66 * r), up: Int(0.62 * r), down: Int(0.5 * r))
            let shown = light.scaled(to: wide, high), open = FilmPlane(width: wide, height: high, values: land.values.map { 1 - $0 })
            let around = open.softened(14).values
            var bright = FilmPlane(width: wide, height: high, values: zip(shown.values, open.values).map { $0 * $1 }).softened(14)
            for index in bright.values.indices { bright.values[index] /= around[index] + 0.01 }
            let seen = land.values.indices.filter { land.values[$0] < 0.5 }.map { bright.values[$0] }.sorted()
            let most = max(seen.isEmpty ? 1 : seen[min(seen.count * 98 / 100, seen.count - 1)], 0.001)
            for index in bright.values.indices { bright.values[index] = min(max(bright.values[index] / most, 0), 1) }
            self.bright = bright
        }

        /// What the best place of the sun in this part costs; nil where it has none, or no land under the words.
        func cheapest(left: Int, top: Int, size: Size, zoom: Double) -> Float? {
            var under: Float = 0, count: Float = 0
            for v in Int(Double(rows) * size.words)..<rows {
                for u in 0..<columns { under += land.values[(top + v) * land.width + left + u] }
                count += Float(columns)
            }
            guard under / max(count, 1) >= SunWidgetSpot.landUnderWords else { return nil }
            let edge = Int(size.radius / SunWidgetSpot.scale + size.margin / SunWidgetSpot.scale)
            var least: Float = 9
            for v in edge..<max(min(Int(size.lowest / SunWidgetSpot.scale), rows - edge), edge + 1) where v < rows - edge {
                let down = Float(v) / Float(rows)
                for u in edge..<(columns - edge) {
                    let at = (top + v) * land.width + left + u, hidden = sun.values[at]
                    guard date.values[at] <= SunWidgetSpot.dateHidden, hidden <= SunWidgetSpot.sunHidden else { continue }
                    let across = Float(u) / Float(columns)
                    let cost = abs(min(hidden, 0.4) - 0.13) * 2.2 + (hidden < 0.02 ? 0.25 : 0) + (1 - bright.values[at]) * 0.9 + Float(zoom - 1) * 0.8
                        + abs(across - 0.5) * 0.15 + abs(down - 0.42) * 0.5
                    least = min(least, cost)
                }
            }
            return least < 9 ? least : nil
        }

        /// The sun's places in one part of the photo: low on the left, high in the middle and low on the right, each where it looks best, and
        /// between them as the sun goes, across evenly, up and down fast near the horizon and slowly at its height.
        func way(left: Int, top: Int, size: Size) -> [Place]? {
            let edge = Int(size.radius / SunWidgetSpot.scale + (size.margin - 2) / SunWidgetSpot.scale)
            func best(_ cost: (_ hidden: Float, _ x: Float, _ y: Float) -> Float) -> Place? {
                var least: Float = 9, place: Place?
                for v in edge...max(min(Int(size.lowest / SunWidgetSpot.scale), rows - edge), edge) {
                    for u in edge...(columns - edge) {
                        let at = (top + v) * land.width + left + u
                        guard at < date.values.count, date.values[at] <= SunWidgetSpot.dateHidden else { continue }
                        let now = cost(sun.values[at], Float(u) / Float(columns), Float(v) / Float(rows))
                        guard now < least else { continue }
                        least = now
                        place = Place(x: Double(u) * SunWidgetSpot.scale, y: Double(v) * SunWidgetSpot.scale, hidden: Double(sun.values[at]))
                    }
                }
                return place
            }
            func low(_ side: Float) -> Place? {
                best { hidden, x, y in
                    abs(min(hidden, 0.4) - 0.13) * 2.2 + (hidden < 0.02 ? 0.25 : 0) + (hidden > 0.3 ? 3 : 0) + abs(x - side) * 1.6 + (0.35 - y) * 0.3
                }
            }
            guard let morning = low(0.27), let evening = low(0.73), let noon = best({ $0 * 4 + $2 * 1.4 + abs($1 - 0.5) * 0.8 }) else { return nil }
            var way: [Place] = []
            for part in 0...SunWidgetSpot.parts {
                let t = Double(part) / Double(SunWidgetSpot.parts) * 2, from = t < 1 ? morning : noon, to = t < 1 ? noon : evening, u = t < 1 ? t : t - 1
                let rise = t < 1 ? sin(u * .pi / 2) : 1 - cos(u * .pi / 2), x = from.x + (to.x - from.x) * u, y = from.y + (to.y - from.y) * rise
                if u == 0 || u == 1 {
                    way.append(u == 0 ? from : to)
                } else {
                    // As near as something before it allows.
                    let across = Float(x / size.points.width), down = Float(y / size.points.height)
                    guard let near = best({ abs($1 - across) * 2 + abs($2 - down) + max($0 - SunWidgetSpot.sunHidden, 0) * 4 }) else { return nil }
                    way.append(near)
                }
            }
            return way
        }
    }
}

extension FilmPlane {
    /// The mean of a box around each point; the edge's points go on beyond it.
    func meanInBox(left: Int, right: Int, up: Int, down: Int) -> FilmPlane {
        var across = [Float](repeating: 0, count: values.count), out = across
        let wide = Float(left + right + 1), high = Float(up + down + 1)
        for y in 0..<height {
            func at(_ x: Int) -> Float { values[y * width + min(max(x, 0), width - 1)] }
            var sum = (-left...right).reduce(Float(0)) { $0 + at($1) }
            for x in 0..<width {
                across[y * width + x] = sum / wide
                sum += at(x + right + 1) - at(x - left)
            }
        }
        for x in 0..<width {
            func at(_ y: Int) -> Float { across[min(max(y, 0), height - 1) * width + x] }
            var sum = (-up...down).reduce(Float(0)) { $0 + at($1) }
            for y in 0..<height {
                out[y * width + x] = sum / high
                sum += at(y + down + 1) - at(y - up)
            }
        }
        return FilmPlane(width: width, height: height, values: out)
    }

    /// The mean of a circle of `radius` points around each point, row by row from running sums; the edge's points go on beyond it.
    func meanInCircle(_ radius: Double) -> FilmPlane {
        let reach = Int(radius) + 1, rows = (-reach...reach).compactMap { y -> (y: Int, half: Int)? in
            let rest = radius * radius - Double(y * y)
            return rest >= 0 ? (y, Int(rest.squareRoot())) : nil
        }
        let count = Float(rows.reduce(0) { $0 + 2 * $1.half + 1 }), pad = reach + 1, line = width + 2 * pad + 1
        var sums = [Float](repeating: 0, count: line * height)
        for y in 0..<height {
            for x in 0..<(line - 1) { sums[y * line + x + 1] = sums[y * line + x] + values[y * width + min(max(x - pad, 0), width - 1)] }
        }
        var out = [Float](repeating: 0, count: values.count)
        sums.withUnsafeBufferPointer { sums in
            out.withUnsafeMutableBufferPointer { out in
                for y in 0..<height {
                    for row in rows {
                        let from = min(max(y + row.y, 0), height - 1) * line + pad
                        for x in 0..<width { out[y * width + x] += sums[from + x + row.half + 1] - sums[from + x - row.half] }
                    }
                    for x in 0..<width { out[y * width + x] /= count }
                }
            }
        }
        return FilmPlane(width: width, height: height, values: out)
    }
}
