import Foundation
import AlbumistCore

/// Takes the pale veil from the pictures of the ground (`FilmGroundShot`). Apple puts its map together from pictures of other
/// days and cameras: in recording 51056235669, on the way to Siena, black lay at 85 of 255 south of the town and at 40 around it,
/// with a hard border between them (Fuchs 22.12.2026: „hat die map an vielen Teilen einen grauschleier. Man sieht den harten
/// Übergang zum Teil ohne Schleier“).
///
/// Apple's picture itself is not worked over: a layer of the film's own lies on it (`FilmGroundLook`), blended as colour burn, as
/// Apple shows it for maps (WWDC22, session 10035). Burnt with the value S a colour becomes 1 - (1 - colour) / S: white stays
/// white, and what the veil made lighter turns dark again. The layer follows the ground in steps of `side` points and keeps the
/// border between two of Apple's pictures where it is; next to it the pale one also takes on the colours of the clear one.
public enum FilmGroundVeil {
    /// The layer over a picture, in tiles: red, green, blue and an unused byte each, row by row from the top. 255 changes nothing.
    public struct Layer: Sendable, Equatable {
        public let columns: Int
        public let rows: Int
        public let values: [UInt8]

        public init(columns: Int, rows: Int, values: [UInt8]) {
            self.columns = columns
            self.rows = rows
            self.values = values
        }

        /// One tile that changes nothing.
        static let none = Layer(columns: 1, rows: 1, values: [255, 255, 255, 255])
        /// Two hundredths of a colour nobody sees.
        var isNone: Bool { values.allSatisfy { $0 >= 250 } }

        /// The same layer laid on only in part, 0 ... 1; nil where none of it is left.
        func laid(_ share: Double) -> Layer? {
            guard share > 0 else { return nil }
            guard share < 1 else { return self }
            return Layer(columns: columns, rows: rows, values: values.map { UInt8((255 - (255 - Double($0)) * share).rounded()) })
        }

        /// The one layer that does what this one and then an even one of `burn` do.
        func burnt(_ burn: SIMD3<Double>) -> Layer {
            let more = [burn.x, burn.y, burn.z, 1]
            return Layer(columns: columns, rows: rows, values: values.indices.map { UInt8((Double(values[$0]) * more[$0 % 4]).rounded()) })
        }

        /// What it burns with at a share of its width and height, 0 ... 1.
        func burn(x: Double, y: Double) -> SIMD3<Double> {
            let at = (min(Int(y * Double(rows)), rows - 1) * columns + min(Int(x * Double(columns)), columns - 1)) * 4
            return SIMD3(Double(values[at]), Double(values[at + 1]), Double(values[at + 2])) / 255
        }
    }

    /// A tile's side in points.
    public static let side = 6
    /// The ground's black where nothing is veiled, and where the veil is taken for its thickest, 0 ... 255: at the six stops of
    /// that recording Apple's map has it between 31 and 53, under the veil between 82 and 111.
    static let clear = 45.0
    static let palest = 100.0
    /// From here on it is bright ground, no veil (sand, snow), and wholly from here.
    static let bright = 115.0 ... 160.0
    /// A veil is nearly grey: in that recording 99 of 100 veiled tiles have less than 26 between the strongest and the weakest colour
    /// of the ground around. From here on that is the ground's own colour (sand, dry grass, red earth), wholly so from here.
    static let colored = 30.0 ... 55.0
    /// The ground a tile is compared with, metres across, and how many tiles that is at least and at most to each side.
    static let ground = 700.0
    static let reach = 6 ... 24
    /// Next to clear ground a pale one takes on this much of its colours, less and less over about `wide` tiles; clear ground takes
    /// on nothing, and pale ground without a clear one beside it neither.
    static let evens = 0.9
    static let wide = 20
    static let beside = 0.25
    /// How much the palest ground still counts among the colours around, 0 ... 1.
    static let pale = 0.1
    /// Up to here two colours are the same ground in another picture, from there on another ground (0 ... 255).
    static let same = 22.0 ... 45.0
    /// The veil is never burnt away with more than this.
    static let least = 0.6
    /// Seen from farther than this the veil is another one (Apple's pictures of whole countries): less and less of the layer.
    static let far = 60_000.0 ... 150_000.0

    /// The veil goes and comes back in this time, seconds.
    static let lifts = 1.2

    /// How much of the layer a picture taken from `distance` gets.
    static func strength(at distance: Double) -> Double {
        1 - FlightPace.smoothstep((log(max(distance, 1)) - log(far.lowerBound)) / (log(far.upperBound) - log(far.lowerBound)))
    }

    /// How far the veil is lifted at the film's `time`, 0 ... 1: in all the pictures of `flight` alike, or one of them lay in the
    /// middle of the next as a patch. Not at all at both its ends, where they go over into Apple's own map, which has its veil.
    public static func lifted(_ shots: [FilmGroundShot], flight: Range<Int>, at time: Double) -> Double {
        guard let first = shots[flight].first, let last = shots[flight].last else { return 0 }
        return FlightPace.smoothstep((time - first.fadesFrom - FilmGroundCover.fade) / lifts) * FlightPace.smoothstep((last.flies - time) / lifts)
    }

    /// Metres of ground a point of the picture shows in its middle.
    public static func metres(_ shot: FilmGroundShot) -> Double { shot.camera.distance / shot.lens.apple.focal }

    /// The layer for a picture of `width` times `height` points (`bytes`: red, green, blue and an unused byte for each point, row by
    /// row from the top) whose points are `metres` of ground wide; nil where there is no veil to take away.
    public static func layer(over bytes: [UInt8], width: Int, height: Int, metres: Double) -> Layer? {
        let grid = Grid(columns: width / side, rows: height / side)
        guard grid.columns > 1, grid.rows > 1, bytes.count >= width * height * 4, metres > 0 else { return nil }
        let across = (ground / metres / Double(side) / 2).rounded()
        let reach = Int(min(max(across, Double(self.reach.lowerBound)), Double(self.reach.upperBound)))
        let tiles = tiles(bytes, width: width, height: height, grid)
        let dark = grid.median(tiles.dark, reach: reach), shown = tiles.colors.map { grid.median($0, reach: reach) }
        // What the ground's colours are without the veil, and how clear it was.
        var burn = [Double](repeating: 1, count: grid.count), weights = [Double](repeating: 1, count: grid.count)
        var colors = [[Double]](repeating: burn, count: 3)
        for tile in 0..<grid.count {
            let own = SIMD3(Double(shown[0][tile]), Double(shown[1][tile]), Double(shown[2][tile])), darkest = Double(dark[tile])
            // Pale for its own colour is not veiled.
            let black = darkest - max(darkest - clear, 0) * share(own.max() - own.min(), in: colored)
            let veil = (min(max(black, clear), palest) - clear) * (1 - share(darkest, in: bright))
            burn[tile] = (255 - clear - veil) / (255 - clear)
            let ground = 255 - (255 - own) / burn[tile]
            for color in 0..<3 { colors[color][tile] = ground[color] }
            weights[tile] = isWater(ground) ? 0 : min(max(1 - (black - clear - 6) / 29, pale), 1)
        }
        let (around, clearness) = around(colors, weights: weights, grid)
        var layers = [[Double]](repeating: burn, count: 3)
        for tile in 0..<grid.count where weights[tile] > 0 {
            let apart = (0..<3).map { around[$0][tile] - colors[$0][tile] }
            let takes = evens * (1 - weights[tile]) * min(clearness[tile] / beside, 1) * (1 - share(apart.map(abs).max() ?? 0, in: same))
            for color in 0..<3 {
                let own = 256 - colors[color][tile]
                layers[color][tile] = min(max(burn[tile] * own / max(own - takes * apart[color], 1), least), 1)
            }
        }
        for color in 0..<3 { grid.blur(&layers[color], reach: 1, times: 1) }
        var values = [UInt8](repeating: 255, count: grid.count * 4)
        for tile in 0..<grid.count {
            for color in 0..<3 { values[tile * 4 + color] = UInt8((layers[color][tile] * 255).rounded()) }
        }
        let layer = Layer(columns: grid.columns, rows: grid.rows, values: values)
        return layer.isNone ? nil : layer
    }

    /// The colours around each tile, the clear ones before the pale ones (its own where there are none: water), and how much of the
    /// ground around it is clear, 0 ... 1.
    private static func around(_ colors: [[Double]], weights: [Double], _ grid: Grid) -> (colors: [[Double]], clearness: [Double]) {
        var sums = weights
        grid.blur(&sums, reach: wide)
        let around = colors.map { color in
            var one = zip(color, weights).map { $0 * $1 }
            grid.blur(&one, reach: wide)
            for tile in one.indices { one[tile] = sums[tile] > 1e-3 ? one[tile] / sums[tile] : color[tile] }
            return one
        }
        return (around, sums.map { max(($0 - pale) / (1 - pale), 0) })
    }

    /// A colour of water, 0 ... 255: dark, and its blue this much over its red.
    static func isWater(_ color: SIMD3<Double>, bluer: Double = 12) -> Bool { color.z > color.x + bluer && color.sum() < 270 }

    /// How far `value` is through `range`, 0 ... 1.
    private static func share(_ value: Double, in range: ClosedRange<Double>) -> Double {
        min(max((value - range.lowerBound) / (range.upperBound - range.lowerBound), 0), 1)
    }

    /// Of each tile the second darkest point, by its darkest colour (the darkest alone may be a mistake), and the average colours.
    private static func tiles(_ bytes: [UInt8], width: Int, height: Int, _ grid: Grid) -> (dark: [UInt8], colors: [[UInt8]]) {
        var dark = [UInt8](repeating: 0, count: grid.count), colors = [[UInt8]](repeating: dark, count: 3)
        bytes.withUnsafeBufferPointer { bytes in
            for row in 0..<grid.rows {
                let top = row * height / grid.rows, bottom = (row + 1) * height / grid.rows
                for column in 0..<grid.columns {
                    let left = column * width / grid.columns, right = (column + 1) * width / grid.columns
                    var first = UInt8.max, second = UInt8.max, red = 0, green = 0, blue = 0
                    for y in top..<bottom {
                        var at = (y * width + left) * 4
                        for _ in left..<right {
                            let r = bytes[at], g = bytes[at + 1], b = bytes[at + 2], least = min(r, g, b)
                            if least < first { (first, second) = (least, first) } else if least < second { second = least }
                            red += Int(r)
                            green += Int(g)
                            blue += Int(b)
                            at += 4
                        }
                    }
                    let tile = row * grid.columns + column, points = (bottom - top) * (right - left)
                    dark[tile] = second
                    colors[0][tile] = UInt8((red + points / 2) / points)
                    colors[1][tile] = UInt8((green + points / 2) / points)
                    colors[2][tile] = UInt8((blue + points / 2) / points)
                }
            }
        }
        return (dark, colors)
    }

    /// The tiles of a picture, row by row, and what is worked out over their neighbours.
    struct Grid {
        let columns: Int
        let rows: Int
        var count: Int { columns * rows }

        /// The middle value of the square of `reach` tiles to each side: unlike an average it keeps a border where it is.
        func median(_ values: [UInt8], reach: Int) -> [UInt8] {
            var result = [UInt8](repeating: 0, count: values.count)
            values.withUnsafeBufferPointer { values in
                for row in 0..<rows {
                    let lines = max(row - reach, 0)...min(row + reach, rows - 1)
                    var square = Middle()
                    // From tile to tile one column comes and one goes.
                    for column in -reach..<columns {
                        let comes = column + reach, goes = column - reach - 1
                        for line in lines where comes < columns { square.add(Int(values[line * columns + comes])) }
                        for line in lines where goes >= 0 { square.remove(Int(values[line * columns + goes])) }
                        if column >= 0 { result[row * columns + column] = square.value() }
                    }
                }
            }
            return result
        }

        /// The average over `reach` tiles to each side; three times over it is as soft as a bell.
        func blur(_ values: inout [Double], reach: Int, times: Int = 3) {
            for _ in 0..<times {
                for row in 0..<rows { average(&values, from: row * columns, step: 1, count: columns, reach: reach) }
                for column in 0..<columns { average(&values, from: column, step: columns, count: rows, reach: reach) }
            }
        }

        private func average(_ values: inout [Double], from first: Int, step: Int, count: Int, reach: Int) {
            let line = (0..<count).map { values[first + $0 * step] }
            var sum = line.prefix(reach).reduce(0, +), inside = min(reach, count)
            for place in 0..<count {
                if place + reach < count {
                    sum += line[place + reach]
                    inside += 1
                }
                if place > reach {
                    sum -= line[place - reach - 1]
                    inside -= 1
                }
                values[first + place * step] = sum / Double(inside)
            }
        }
    }

    /// The middle one of values 0 ... 255 that come and go, by how many there are of each.
    private struct Middle {
        private var counts = [Int](repeating: 0, count: 256)
        private var inside = 0
        /// The last middle value, and how many lie under it.
        private var middle = 0
        private var below = 0

        mutating func add(_ value: Int) {
            counts[value] += 1
            inside += 1
            if value < middle { below += 1 }
        }

        mutating func remove(_ value: Int) {
            counts[value] -= 1
            inside -= 1
            if value < middle { below -= 1 }
        }

        mutating func value() -> UInt8 {
            let half = (inside - 1) / 2
            while below > half {
                middle -= 1
                below -= counts[middle]
            }
            while below + counts[middle] <= half {
                below += counts[middle]
                middle += 1
            }
            return UInt8(middle)
        }
    }
}
