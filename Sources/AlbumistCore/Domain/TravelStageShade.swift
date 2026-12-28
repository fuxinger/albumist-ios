import Foundation

/// The shade under the words on the stage's photo and the veil under the clock (A204): how strong they are is worked out from
/// how light the photo is right behind the words, for each photo and each iPhone, whose cut is another one. Never more than the
/// words need: the line reads at least 4.5:1 and the large name 3:1, with Increase Contrast 7:1 and 4.5:1, over the lightest
/// spot behind them. The shade has a dark colour of the photo itself, not black.
public struct TravelStageShade: Hashable, Sendable {
    /// The photo as the stage shows it, in few large points (sRGB, 0 to 1), row by row from the upper left corner. Each is the
    /// mean of what lies there: the shade blurs the photo that much behind the words anyway.
    public struct Look: Hashable, Sendable {
        public let columns: Int
        public let rows: Int
        let points: [SIMD3<Double>]

        /// `bytes`: red, green, blue and a fourth, unused.
        public init?(columns: Int, rows: Int, bytes: [UInt8]) {
            guard columns > 1, rows > 1, bytes.count == columns * rows * 4 else { return nil }
            self.columns = columns
            self.rows = rows
            points = (0..<columns * rows).map { SIMD3(Double(bytes[$0 * 4]), Double(bytes[$0 * 4 + 1]), Double(bytes[$0 * 4 + 2])) / 255 }
        }

        /// The light the photo throws on the sheet over its foot, in dark mode (`PageLight`, E30-148).
        public var shine: PageLight? {
            let bytes = points.flatMap { point in [point.x, point.y, point.z, 1].map { UInt8((min(max($0, 0), 1) * 255).rounded()) } }
            return PageLight.edge(.bottom, rgba: bytes, width: columns, height: rows)
        }

        /// The points whose middle lies in `area` (shares of the photo's width and height), with their height; the nearest one where
        /// none does.
        func points(in area: Area) -> [(color: SIMD3<Double>, y: Double)] {
            func span(_ from: Double, _ to: Double, _ count: Int) -> ClosedRange<Int> {
                let low = min(max(Int((from * Double(count) - 0.5).rounded(.up)), 0), count - 1)
                return low...max(min(Int((to * Double(count) - 0.5).rounded(.down)), count - 1), low)
            }
            let across = span(area.x.lowerBound, area.x.upperBound, columns), down = span(area.y.lowerBound, area.y.upperBound, rows)
            return down.flatMap { row in across.map { (points[row * columns + $0], (Double(row) + 0.5) / Double(rows)) } }
        }
    }

    struct Area: Hashable, Sendable {
        var x: ClosedRange<Double>
        var y: ClosedRange<Double>
    }

    /// Where the words stand on the stage, in points from its upper left corner, as the app measured them.
    public struct Words: Hashable, Sendable {
        /// The stage's own size.
        public var width: Double
        public var height: Double
        /// The upper edge of the small line, its foot, and how far right it goes.
        public var top: Double
        public var lineFoot: Double
        public var lineEnd: Double
        /// The same for the name under it.
        public var nameFoot: Double
        public var nameEnd: Double

        public init(width: Double, height: Double, top: Double, lineFoot: Double, lineEnd: Double, nameFoot: Double, nameEnd: Double) {
            (self.width, self.height, self.top, self.lineFoot) = (width, height, top, lineFoot)
            (self.lineEnd, self.nameFoot, self.nameEnd) = (lineEnd, nameFoot, nameEnd)
        }

        fileprivate var isSound: Bool {
            [width, height, top, lineFoot, lineEnd, nameFoot, nameEnd].allSatisfy(\.isFinite) && width > 0 && height > 0
                && top > 0 && lineFoot > top && nameFoot > lineFoot && nameFoot <= height
        }
    }

    /// One stop of the shade: how much of `tint` lies there, in shares of the stage's height from its upper edge.
    public struct Stop: Hashable, Sendable {
        public var opacity: Double
        public var location: Double
    }

    /// A dark colour of the photo, where the words stand (sRGB, 0 to 1).
    public let tint: SIMD3<Double>
    /// From clear to the darkest at the photo's foot.
    public let stops: [Stop]
    /// The clock and the gear are black on this photo, else white.
    public let hasDarkSigns: Bool
    /// How much white (under black signs) or black (under white ones) the veil behind them has at the photo's upper edge.
    public let veil: Double

    /// The shade's shape over the words, in points from `rise` above them, before its strength is worked out.
    static let shape: [(at: Double, opacity: Double)] = [(0, 0), (40, 0.08), (74, 0.26), (104, 0.47), (150, 0.50), (210, 0.58)]
    static let footOpacity = 0.66
    /// So far above the words it begins.
    public static let rise = 118.0
    /// Under a dark photo too there is a little: the words' own ground.
    static let least = 0.45
    static let darkest = 0.96

    /// `light`: the photo shows its own light (HDR, `PhotoLight`, A194), so what is light in it may be that much brighter than in `look`.
    public init(_ look: Look, words: Words, increased: Bool, light: PhotoLight = .standard) {
        let words = words.isSound ? words : Self.usual(words)
        let block = Area(x: 0...1, y: (words.top / words.height)...1)
        tint = Self.dark(look.points(in: block).map(\.color))
        let line = Area(x: (TravelStage.side / words.width)...max(min(words.lineEnd / words.width, 1), 0.3),
                        y: (words.top / words.height)...(words.lineFoot / words.height))
        let name = Area(x: (TravelStage.side / words.width)...max(min(words.nameEnd / words.width, 1), 0.3),
                        y: (words.lineFoot / words.height)...(words.nameFoot / words.height))
        // A hair more than asked: the photo's own points are finer than these.
        let wanted = increased ? (line: 7.3, name: 4.7) : (line: 4.7, name: 3.15)
        var strength = Self.least
        for (area, contrast) in [(line, wanted.line), (name, wanted.name)] {
            for point in look.points(in: area) {
                let there = Self.opacity(at: point.y * words.height, words)
                guard there > 0.01 else { continue }
                strength = max(strength, Self.needed(over: Self.lit(point.color, light), tint: tint, contrast: contrast) / there)
            }
        }
        let from = words.top - Self.rise
        var stops = Self.shape.map { Stop(opacity: min($0.opacity * strength, Self.darkest), location: max((from + $0.at) / words.height, 0)) }
        stops.append(Stop(opacity: min(max(Self.footOpacity, Self.shape.last?.opacity ?? 0) * strength, Self.darkest), location: 1))
        self.stops = stops.map { Stop(opacity: $0.opacity, location: min($0.location, 1)) }

        // The clock, the signs beside it and the gear: the upper 112 points without the middle, where the island is.
        let foot = min(112 / words.height, 1)
        let sky = (look.points(in: Area(x: 0.1...0.3, y: 0...foot)) + look.points(in: Area(x: 0.7...0.96, y: 0...foot)))
            .map { Self.luminance($0.color) }.sorted()
        let low = Self.share(0.1, of: sky), high = Self.share(0.9, of: sky)
        // How much of a veil each of the two needs: white signs 3:1, black ones 4.5:1 (a thin black sign is lost sooner).
        let black = Self.mix(from: high, to: 0) { 1.05 / ($0 + 0.05) >= 3 }
        let white = Self.mix(from: low, to: 1) { ($0 + 0.05) / 0.05 >= 4.5 }
        // Never other signs because the photo's light came.
        hasDarkSigns = black > white + 0.05
        // White signs always have a little veil: the clock reads calmly on a sky with clouds too.
        veil = hasDarkSigns ? white : max(black, Self.mix(from: high * light.headroom, to: 0) { 1.05 / ($0 + 0.05) >= 3 }, 0.2)
    }

    /// The colour as bright as it may be in this light, on the same scale: more than 1 is brighter than white.
    static func lit(_ color: SIMD3<Double>, _ light: PhotoLight) -> SIMD3<Double> {
        guard light != .standard else { return color }
        func brighter(_ value: Double) -> Double { Contrast.encoded(Contrast.linear(min(max(value, 0), 1)) * light.headroom) }
        return SIMD3(brighter(color.x), brighter(color.y), brighter(color.z))
    }

    /// How much of the shade lies at `y` (points from the stage's upper edge) before its strength is worked out.
    static func opacity(at y: Double, _ words: Words) -> Double {
        let from = words.top - rise, stops = shape.map { (at: from + $0.at, opacity: $0.opacity) } + [(at: words.height, opacity: footOpacity)]
        guard y > stops[0].at else { return 0 }
        for (low, high) in zip(stops, stops.dropFirst()) where y <= high.at {
            guard high.at > low.at else { return high.opacity }
            return low.opacity + (high.opacity - low.opacity) * (y - low.at) / (high.at - low.at)
        }
        return footOpacity
    }

    /// How much of `tint` has to lie over `color` for white words to read with `contrast`.
    static func needed(over color: SIMD3<Double>, tint: SIMD3<Double>, contrast: Double) -> Double {
        func reads(_ share: Double) -> Bool { 1.05 / (luminance(color + (tint - color) * share) + 0.05) >= contrast }
        if reads(0) { return 0 }
        guard reads(1) else { return 1 }
        var (low, high) = (0.0, 1.0)
        for _ in 0..<20 {
            let half = (low + high) / 2
            if reads(half) { high = half } else { low = half }
        }
        return high
    }

    /// The contrast white words have over `color` under the shade at `y` (shares of the stage's height), for the tests and the
    /// diagnosis.
    func contrast(over color: SIMD3<Double>, at y: Double) -> Double {
        var share = 0.0
        for (low, high) in zip(stops, stops.dropFirst()) where y >= low.location && y <= high.location {
            let part = high.location > low.location ? (y - low.location) / (high.location - low.location) : 1
            share = low.opacity + (high.opacity - low.opacity) * part
        }
        return 1.05 / (Self.luminance(color + (tint - color) * share) + 0.05)
    }

    /// The photo's mean colour there as dark as the shade needs it, with no more colour than it can carry.
    static func dark(_ colors: [SIMD3<Double>]) -> SIMD3<Double> {
        let mean = colors.reduce(SIMD3<Double>.zero, +) / Double(max(colors.count, 1)), largest = mean.max()
        guard largest > 0.02 else { return SIMD3(0.09, 0.085, 0.08) }
        let shares = mean / largest
        return SIMD3(max(shares.x, 0.3), max(shares.y, 0.3), max(shares.z, 0.3)) * 0.165
    }

    /// Where the words could not be measured yet: as on an iPhone 18 Pro, in shares of the stage.
    private static func usual(_ words: Words) -> Words {
        let width = words.width.isFinite && words.width > 0 ? words.width : 402
        let height = words.height.isFinite && words.height > 0 ? words.height : 502
        return Words(
            width: width, height: height, top: height * 0.58,
            lineFoot: height * 0.63, lineEnd: width * 0.9, nameFoot: height * 0.76, nameEnd: width * 0.95
        )
    }

    static func luminance(_ color: SIMD3<Double>) -> Double {
        func linear(_ value: Double) -> Double {
            // Brighter than white counts as what it is (`lit`).
            let value = max(value, 0)
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(color.x) + 0.7152 * linear(color.y) + 0.0722 * linear(color.z)
    }

    /// The smallest share of a veil from a grey as light as `from` to `to` (0 or 1) with which `enough` holds.
    private static func mix(from luminance: Double, to end: Double, until enough: (Double) -> Bool) -> Double {
        let light = luminance <= 0.0031308 ? luminance * 12.92 : 1.055 * pow(luminance, 1 / 2.4) - 0.055
        for step in 0...20 {
            let share = Double(step) * 0.04, value = light + (end - light) * share
            if enough(Self.luminance(SIMD3(repeating: value))) { return share }
        }
        return 0.8
    }

    private static func share(_ share: Double, of sorted: [Double]) -> Double {
        sorted.isEmpty ? 0 : sorted[Int((Double(sorted.count - 1) * share).rounded())]
    }
}
