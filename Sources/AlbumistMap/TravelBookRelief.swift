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
    /// The grid's points across and down, `step` of the book's points apart. The paper itself bends at every other one.
    public static let columns = 621
    public static let rows = 451
    public static let step = 2.0
    public static let foldColumns = 311
    public static let foldRows = 226

    /// Row by row from the north west: how high the paper stands there once it has risen, in the book's points.
    public let heights: [Float]
    /// What a true height looks like, as a share of `heights`: in the dive the hills shrink to it.
    public let trueShare: Double

    /// Mountains rise about this high, at most so many times their true height: flat land stays flat.
    static let high = 56.0
    /// The highest a point of `numbers` can stand.
    public static let most = 128.0
    static let mostTimes = 17.0
    /// Nearer than over one place (`TravelBookSheet.onePlaceMetres`) flat land does not rise any higher than there.
    static let nearest = TravelBookSheet.room.width / TravelBookSheet.onePlaceMetres

    /// `heights` as the graphics chip reads them between two points too: shares of `most`.
    public var numbers: [UInt16] { heights.map { UInt16(min(max($0 / Float(Self.most), 0), 1) * 65_535) } }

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
        let sorted = stride(from: 0, to: metres.count, by: 7).map { metres[$0] }.filter { $0 > 1 }.sorted(), all = metres.count / 7
        guard sorted.count > all / 1_700 else { self = .flat; return }
        // The ground most of the land lies on or over, so a high plain is no table mountain; sea beside it stays the lowest.
        let hasSea = sorted.count < all * 97 / 100
        let ground = hasSea ? 0 : sorted[sorted.count / 50], top = sorted[sorted.count * 98 / 100]
        let scale = 1 / sheet.metresPerPoint(z: 0), range = max(Double(top - ground), 1)
        let times = min(Self.high / range, Self.mostTimes * min(scale, Self.nearest))
        heights = Self.carved(metres.map { max($0 - ground, 0) * Float(times) }, seed: Int((sheet.middleX + sheet.middleY) * 7_919) & 1_023)
        trueShare = min(scale / times, 1)
    }

    /// The heights in metres under the grid, between the points of the pictures along a rounded curve (B-spline): no steps and no squares.
    private static func metres(_ sheet: TravelBookSheet, level: Int, world: TravelBookHeights, decode: (Data) -> [UInt8]?) -> [Float] {
        let side = TravelBookHeights.side, across = Double(side << level)
        func pixel(_ column: Int, _ row: Int) -> (x: Double, y: Double) {
            let at = Self.at(column, row)
            return ((sheet.middleX + at.x / sheet.scale) * across - 0.5, (sheet.middleY + at.z / sheet.scale) * across - 0.5)
        }
        let first = pixel(0, 0), last = pixel(columns - 1, rows - 1)
        let left = Int(first.x.rounded(.down)) - 1, top = Int(first.y.rounded(.down)) - 1
        let wide = Int(last.x.rounded(.down)) + 3 - left, tall = Int(last.y.rounded(.down)) + 3 - top
        var land = [Float](repeating: 0, count: wide * tall)
        for y in (top >> 8)...((top + tall - 1) >> 8) {
            for x in (left >> 8)...((left + wide - 1) >> 8) {
                guard let file = world.picture(TravelBookHeights.Tile(level: level, x: x, y: y)), let values = decode(file),
                      values.count == side * side else { continue }
                for row in max(y * side, top)..<min((y + 1) * side, top + tall) {
                    for column in max(x * side, left)..<min((x + 1) * side, left + wide) {
                        let share = Float(values[(row - y * side) * side + column - x * side]) / 255
                        land[(row - top) * wide + column - left] = share * share * Float(TravelBookHeights.highest)
                    }
                }
            }
        }
        func weights(_ at: Double) -> (first: Int, SIMD4<Float>) {
            let share = Float(at - at.rounded(.down)), rest = 1 - share, two = share * share, three = two * share
            return (Int(at.rounded(.down)) - 1, SIMD4(rest * rest * rest, 3 * three - 6 * two + 4, -3 * three + 3 * two + 3 * share + 1, three) / 6)
        }
        let columnsAt = (0..<columns).map { weights(pixel($0, 0).x) }, rowsAt = (0..<rows).map { weights(pixel(0, $0).y) }
        return land.withUnsafeBufferPointer { land in
            var made: [Float] = []
            made.reserveCapacity(columns * rows)
            for (firstRow, down) in rowsAt {
                for (firstColumn, over) in columnsAt {
                    var sum: Float = 0
                    for row in 0..<4 {
                        let from = (firstRow + row - top) * wide + firstColumn - left
                        sum += (SIMD4(land[from], land[from + 1], land[from + 2], land[from + 3]) * over).sum() * down[row]
                    }
                    made.append(sum)
                }
            }
            return made
        }
    }

    // MARK: Ridges and valleys

    /// What the coarse heights do not know: rain has cut valleys down every slope. Waves run across each slope, three sizes over one
    /// another, each following the slopes the one before has cut, strong where the land is steep, none on flat land and on the sea.
    private static func carved(_ smooth: [Float], seed: Int) -> [Float] {
        smooth.withUnsafeBufferPointer { land in
            var made: [Float] = []
            made.reserveCapacity(land.count)
            for row in 0..<rows {
                for column in 0..<columns {
                    let here = land[row * columns + column]
                    guard here > 0.05 else { made.append(max(here, 0)); continue }
                    func height(_ i: Int, _ j: Int) -> Float { land[min(max(row + j, 0), rows - 1) * columns + min(max(column + i, 0), columns - 1)] }
                    var slope = SIMD2(height(3, 0) - height(-3, 0), height(0, 3) - height(0, -3)) / Float(6 * step)
                    let steep = (slope.x * slope.x + slope.y * slope.y).squareRoot()
                    var sum: Float = 0, size: Float = 30, high = min(steep * 10, here * 0.55, 10)
                    let at = SIMD2(Float(column) * Float(step), Float(row) * Float(step))
                    for turn in 0..<3 {
                        let cut = waves(at / size, along: slope, seed: seed + turn * 31)
                        sum += cut.high * high
                        slope += cut.slope * high / size
                        size *= 0.5
                        high *= 0.5
                    }
                    made.append(max(here + sum, 0.02))
                }
            }
            return made
        }
    }

    /// Waves running across `slope`, put together from patches with a turn of their own, so they fork and end as valleys do: their height
    /// (-1 ... 1) and slope at `at`.
    private static func waves(_ at: SIMD2<Float>, along slope: SIMD2<Float>, seed: Int) -> (high: Float, slope: SIMD2<Float>) {
        let length = max((slope.x * slope.x + slope.y * slope.y).squareRoot(), 0.0001)
        let across = SIMD2(-slope.y, slope.x) / length * min(length * 6 + 0.35, 1) * 2 * .pi
        let cell = at.rounded(.down), part = at - cell
        var sum = SIMD3<Float>(), all: Float = 0
        for j in -1...1 {
            for i in -1...1 {
                let middle = chance(Int(cell.x) + i, Int(cell.y) + j, seed: seed), away = part - SIMD2(Float(i), Float(j)) - middle
                let weight = exp(-(away.x * away.x + away.y * away.y) * 2.4), wave = away.x * across.x + away.y * across.y
                sum += SIMD3(cos(wave), -sin(wave) * across.x, -sin(wave) * across.y) * weight
                all += weight
            }
        }
        return (sum.x / all, SIMD2(sum.y, sum.z) / all)
    }

    /// Two numbers between 0 and 1, the same ones for the same place.
    private static func chance(_ x: Int, _ y: Int, seed: Int) -> SIMD2<Float> {
        var value = UInt32(truncatingIfNeeded: x &* 374_761_393 &+ y &* 668_265_263 &+ seed &* 1_274_126_177)
        value = (value ^ (value >> 13)) &* 1_274_126_177
        value ^= value >> 16
        return SIMD2(Float(value & 0xFFFF), Float(value >> 16)) / 65_535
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

extension TravelBookRelief {
    /// The smallest water that counts, in points of the ground's picture: a lake, not a river or a hill's blue shadow.
    static let smallestLake = 5

    /// Lakes lie flat: where Apple's picture shows water above the sea, the paper stands as high as that water's lower shores. The heights
    /// alone are too coarse to know a lake, and the valleys cut into them would run through it.
    public func withLakes(_ ground: TravelBookGround?) -> TravelBookRelief {
        guard let ground else { return self }
        let wide = TravelBookGround.columns, tall = TravelBookGround.rows
        let across = TravelBookSheet.width / Double(wide), down = TravelBookSheet.height / Double(tall)
        func place(_ cell: Int) -> (x: Double, z: Double) {
            ((Double(cell % wide) + 0.5) * across - TravelBookSheet.width / 2, (Double(cell / wide) + 0.5) * down - TravelBookSheet.height / 2)
        }
        var water = (0..<wide * tall).map { cell in
            let at = place(cell)
            return ground.isWater(x: at.x, z: at.z) && height(x: at.x, z: at.z) > 0.05
        }
        var made = heights
        for start in water.indices where water[start] {
            var lake = [start], next = 0
            water[start] = false
            while next < lake.count {
                let cell = lake[next], column = cell % wide
                next += 1
                let around = [(cell - 1, column > 0), (cell + 1, column < wide - 1), (cell - wide, cell >= wide), (cell + wide, cell < wide * (tall - 1))]
                for (beside, isThere) in around where isThere && water[beside] {
                    water[beside] = false
                    lake.append(beside)
                }
            }
            guard lake.count >= Self.smallestLake else { continue }
            let heights = lake.map { cell in height(x: place(cell).x, z: place(cell).z) }.sorted()
            Self.flatten(&made, Set(lake), to: Float(heights[heights.count / 5]), across: across, down: down)
        }
        return TravelBookRelief(heights: made, trueShare: trueShare)
    }

    /// The shore runs softly through the middle between the water's points and the land's.
    private static func flatten(_ heights: inout [Float], _ lake: Set<Int>, to level: Float, across: Double, down: Double) {
        let wide = TravelBookGround.columns, tall = TravelBookGround.rows
        let lefts = lake.map { $0 % wide }, tops = lake.map { $0 / wide }
        guard let left = lefts.min(), let right = lefts.max(), let top = tops.min(), let bottom = tops.max() else { return }
        func isWater(_ column: Int, _ row: Int) -> Double {
            column >= 0 && column < wide && row >= 0 && row < tall && lake.contains(row * wide + column) ? 1 : 0
        }
        let perColumn = step / across, perRow = step / down
        for row in max(Int(Double(top - 1) / perRow), 0)...min(Int(Double(bottom + 2) / perRow), rows - 1) {
            for column in max(Int(Double(left - 1) / perColumn), 0)...min(Int(Double(right + 2) / perColumn), columns - 1) {
                let x = Double(column) * perColumn - 0.5, y = Double(row) * perRow - 0.5
                let i = Int(x.rounded(.down)), j = Int(y.rounded(.down)), u = x - x.rounded(.down), v = y - y.rounded(.down)
                let share = TravelBook.mix(TravelBook.mix(isWater(i, j), isWater(i + 1, j), u), TravelBook.mix(isWater(i, j + 1), isWater(i + 1, j + 1), u), v)
                guard share > 0.2 else { continue }
                let calm = Float(TravelBook.smooth(0.2, 0.6, share)), at = row * columns + column
                heights[at] += (level - heights[at]) * calm
            }
        }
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

    /// `field` as the graphics chip reads it between two points too.
    public var numbers: [SIMD2<UInt16>] { field.map { SIMD2(UInt16(min(max($0.x, 0), 1) * 65_535), UInt16(min(max($0.y, 0), 1) * 65_535)) } }

    static func length(_ v: SIMD2<Double>) -> Double { (v.x * v.x + v.y * v.y).squareRoot() }
}
