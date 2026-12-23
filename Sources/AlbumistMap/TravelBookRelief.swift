import Foundation
import AlbumistCore

/// How high the land lies, coarsely, for the whole world: `TravelBookHeights.bin` in the app (where it comes from: `TravelBookSource.txt`),
/// so no trip's country is ever asked for over the network. Grey pictures, 256 points a side, laid out like map tiles; a point's value is
/// the square root of its height, so low hills keep their steps.
public struct TravelBookHeights: Sendable {
    public struct Tile: Hashable, Sendable {
        public var level: Int
        public var x: Int
        public var y: Int
    }

    static let mark = Array("TBH1".utf8)
    static let side = 256
    /// The height of a picture's brightest point, metres.
    static let highest = 8_500.0
    /// At most so many pictures across a double page.
    static let mostAcross = 8.0

    private let data: Data
    /// Per level (its world is 2^level pictures wide) where its list begins.
    private let lists: [Int: Int]

    /// Nil when it is not such a file.
    public init?(_ data: Data) {
        guard data.count > 8, Array(data.prefix(4)) == Self.mark else { return nil }
        self.data = data
        var lists: [Int: Int] = [:], at = 8
        for _ in 0..<Self.number(data, 4) {
            guard at + 4 <= data.count else { return nil }
            let level = Self.number(data, at)
            guard (0...8).contains(level) else { return nil }
            lists[level] = at + 4
            at += 4 + 8 << (2 * level)
            guard at <= data.count else { return nil }
        }
        self.lists = lists
    }

    private static func number(_ data: Data, _ at: Int) -> Int {
        let from = data.startIndex + at
        return Int(data[from]) | Int(data[from + 1]) << 8 | Int(data[from + 2]) << 16 | Int(data[from + 3]) << 24
    }

    /// The finest level whose pictures for this page are not too many.
    func level(for sheet: TravelBookSheet) -> Int? {
        let share = TravelBookSheet.width / sheet.scale
        return lists.keys.filter { share * Double(1 << $0) <= Self.mostAcross }.max() ?? lists.keys.min()
    }

    /// The picture's file; nil where there is only sea.
    func picture(_ tile: Tile) -> Data? {
        let wide = 1 << tile.level, x = ((tile.x % wide) + wide) % wide
        guard let list = lists[tile.level], (0..<wide).contains(tile.y) else { return nil }
        let entry = list + 8 * (tile.y * wide + x), from = Self.number(data, entry), length = Self.number(data, entry + 4)
        guard length > 0, from + length <= data.count else { return nil }
        return data.subdata(in: (data.startIndex + from)..<(data.startIndex + from + length))
    }
}

/// The land on the double page: how far the paper rises at each point, a grid over the whole page.
public struct TravelBookRelief: Sendable {
    /// The grid's points across and down, `step` of the book's points apart.
    public static let columns = 311
    public static let rows = 226
    public static let step = 4.0

    /// Row by row from the north west: how high the paper stands there once it has risen, in the book's points.
    public let heights: [Float]
    /// What a true height looks like, as a share of `heights`: in the dive the hills shrink to it.
    public let trueShare: Double

    /// Mountains rise about this high, at most so many times their true height: flat land stays flat.
    static let high = 60.0
    static let mostTimes = 17.0

    /// Flat paper.
    public static let flat = TravelBookRelief(heights: Array(repeating: 0, count: columns * rows), trueShare: 1)

    init(heights: [Float], trueShare: Double) {
        self.heights = heights
        self.trueShare = trueShare
    }

    /// `decode` turns a picture's file into its 256 x 256 grey values, row by row. Without it, or without heights, the paper stays flat.
    public init(_ sheet: TravelBookSheet, from world: TravelBookHeights, decode: (Data) -> [UInt8]?) {
        guard let level = world.level(for: sheet) else { self = .flat; return }
        let metres = Self.metres(sheet, level: level, world: world, decode: decode)
        let sorted = metres.filter { $0 > 1 }.sorted()
        guard sorted.count > 40 else { self = .flat; return }
        // The ground most of the land lies on or over, so a high plain is no table mountain; sea beside it stays the lowest.
        let hasSea = sorted.count < metres.count * 97 / 100
        let ground = hasSea ? 0 : sorted[sorted.count / 50], top = sorted[sorted.count * 98 / 100]
        let scale = 1 / sheet.metresPerPoint(z: 0), range = max(top - ground, 1)
        let times = min(Self.high / range, Self.mostTimes * scale)
        let grown = Self.roughened(metres.map { Float(max($0 - ground, 0) * times) }, seed: sheet.middleX + sheet.middleY)
        heights = grown
        trueShare = min(scale / times, 1)
    }

    private static func metres(_ sheet: TravelBookSheet, level: Int, world: TravelBookHeights, decode: (Data) -> [UInt8]?) -> [Double] {
        let side = TravelBookHeights.side, across = Double(side << level)
        var pictures: [TravelBookHeights.Tile: [UInt8]] = [:], asked: Set<TravelBookHeights.Tile> = []
        func value(_ x: Int, _ y: Int) -> Double {
            let tile = TravelBookHeights.Tile(level: level, x: x >> 8, y: y >> 8)
            if asked.insert(tile).inserted, let file = world.picture(tile), let values = decode(file), values.count == side * side { pictures[tile] = values }
            guard let picture = pictures[tile] else { return 0 }
            let share = Double(picture[(y & 255) * side + (x & 255)]) / 255
            return share * share * TravelBookHeights.highest
        }
        var made: [Double] = []
        made.reserveCapacity(columns * rows)
        for row in 0..<rows {
            for column in 0..<columns {
                let at = Self.at(column, row)
                let x = (sheet.middleX + at.x / sheet.scale) * across - 0.5, y = (sheet.middleY + at.z / sheet.scale) * across - 0.5
                made.append(smoothly(x, y, value))
            }
        }
        return made
    }

    /// Between the points of a picture along a rounded curve (B-spline): no steps and no squares in the hills.
    private static func smoothly(_ x: Double, _ y: Double, _ value: (Int, Int) -> Double) -> Double {
        func weights(_ share: Double) -> [Double] {
            let left = 1 - share, two = share * share, three = two * share
            return [left * left * left / 6, (3 * three - 6 * two + 4) / 6, (-3 * three + 3 * two + 3 * share + 1) / 6, three / 6]
        }
        let column = x.rounded(.down), row = y.rounded(.down), across = weights(x - column), down = weights(y - row)
        var sum = 0.0
        for j in 0..<4 {
            for i in 0..<4 { sum += across[i] * down[j] * value(Int(column) + i - 1, Int(row) + j - 1) }
        }
        return sum
    }

    /// The folds of the paper: finer than the coarse heights know, strong where the land is steep, none on flat land and on the sea.
    private static func roughened(_ smooth: [Float], seed: Double) -> [Float] {
        let shift = Int((seed * 7_919).rounded()) & 1_023
        return smooth.indices.map { index in
            let column = index % columns, row = index / columns
            let left = smooth[row * columns + max(column - 2, 0)], right = smooth[row * columns + min(column + 2, columns - 1)]
            let above = smooth[max(row - 2, 0) * columns + column], under = smooth[min(row + 2, rows - 1) * columns + column]
            let steep = Double(hypotf(right - left, under - above)), here = Double(smooth[index])
            guard here > 0 else { return 0 }
            let fold = noise(column + shift, row, every: 9) * 0.6 + noise(column + shift, row, every: 4) * 0.4
            return Float(max(here + fold * min(steep * 1.1, here * 0.7, 15), 0))
        }
    }

    /// Smooth noise between -1 and 1, ridged: its zero lines are the ridges.
    private static func noise(_ column: Int, _ row: Int, every: Int) -> Double {
        func corner(_ x: Int, _ y: Int) -> Double {
            var value = UInt32(truncatingIfNeeded: x &* 374_761_393 &+ y &* 668_265_263 &+ every)
            value = (value ^ (value >> 13)) &* 1_274_126_177
            return Double((value ^ (value >> 16)) & 0xFFFF) / 65_535 * 2 - 1
        }
        let x = Double(column) / Double(every), y = Double(row) / Double(every), i = Int(x.rounded(.down)), j = Int(y.rounded(.down))
        let u = FlightPace.smoothstep(x - Double(i)), v = FlightPace.smoothstep(y - Double(j))
        let top = TravelBook.mix(corner(i, j), corner(i + 1, j), u), bottom = TravelBook.mix(corner(i, j + 1), corner(i + 1, j + 1), u)
        return 1 - 3 * abs(TravelBook.mix(top, bottom, v))
    }

    static func at(_ column: Int, _ row: Int) -> (x: Double, z: Double) {
        ((Double(column) - Double(columns - 1) / 2) * step, (Double(row) - Double(rows - 1) / 2) * step)
    }

    /// How high the risen paper stands at a point of the page.
    public func height(x: Double, z: Double) -> Double {
        let across = min(max(x / Self.step + Double(Self.columns - 1) / 2, 0), Double(Self.columns - 1) - 0.001)
        let down = min(max(z / Self.step + Double(Self.rows - 1) / 2, 0), Double(Self.rows - 1) - 0.001)
        let column = Int(across), row = Int(down), u = across - Double(column), v = down - Double(row)
        func value(_ i: Int, _ j: Int) -> Double { Double(heights[(row + j) * Self.columns + column + i]) }
        return TravelBook.mix(TravelBook.mix(value(0, 0), value(1, 0), u), TravelBook.mix(value(0, 1), value(1, 1), u), v)
    }
}

/// The trip's way on the page, as a picture the light runs along: at each point how far the way is, and how much of it lies before there.
public struct TravelBookWay: Sendable {
    public static let columns = 930
    public static let rows = 675
    /// Farther than this from the way (the book's points) nothing of it shows.
    public static let reach = 26.0

    /// The way from the first place to the last on the page.
    public let points: [SIMD2<Double>]
    /// Per point of the picture: the distance as a share of `reach` (1: too far), and the share of the way before it.
    public let field: [SIMD2<Float>]

    public init(_ way: [(x: Double, z: Double)]) {
        var kept: [SIMD2<Double>] = []
        for point in way {
            let next = SIMD2(point.x, point.z)
            if let last = kept.last, Self.length(next - last) < 0.8 { continue }
            kept.append(next)
        }
        points = kept
        var field = [SIMD2<Float>](repeating: [1, 0], count: Self.columns * Self.rows)
        let lengths = zip(kept, kept.dropFirst()).map { Self.length($1 - $0) }, total = max(lengths.reduce(0, +), 0.001)
        let cell = TravelBookSheet.width / Double(Self.columns), left = -TravelBookSheet.width / 2, top = -TravelBookSheet.height / 2
        var before = 0.0
        for (index, length) in lengths.enumerated() {
            let from = kept[index], along = kept[index + 1] - from
            func cells(_ a: Double, _ b: Double, _ start: Double, _ count: Int) -> Range<Int> {
                let low = max(Int((min(a, b) - Self.reach - start) / cell), 0), high = min(Int((max(a, b) + Self.reach - start) / cell) + 1, count)
                return low..<max(low, high)
            }
            for row in cells(from.y, from.y + along.y, top, Self.rows) {
                for column in cells(from.x, from.x + along.x, left, Self.columns) {
                    let at = SIMD2(left + (Double(column) + 0.5) * cell, top + (Double(row) + 0.5) * cell) - from
                    let share = min(max((at.x * along.x + at.y * along.y) / (length * length), 0), 1)
                    let away = Float(Self.length(at - along * share) / Self.reach), place = row * Self.columns + column
                    if away < field[place].x { field[place] = [away, Float((before + share * length) / total)] }
                }
            }
            before += length
        }
        self.field = field
    }

    static func length(_ v: SIMD2<Double>) -> Double { (v.x * v.x + v.y * v.y).squareRoot() }
}
