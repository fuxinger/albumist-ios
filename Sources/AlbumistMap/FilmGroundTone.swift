import Foundation
import AlbumistCore

/// Lets the pictures of a flight's ground (`FilmGroundShot`) run into one another in colour. Apple's pictures of the same ground
/// from nearer and farther come from other satellites and other seasons: measured in recording 50961707574, the ground turned a
/// quarter darker in a fifth of a second while the camera fell. One in the middle of the other, that shows as a patch.
///
/// Each picture gets a tone per colour, a shift of its average colour's log-odds, by an even layer over it (`FilmGroundLook`): black
/// stays black where it turns lighter, white white where it turns darker. The first and the last of a flight keep theirs, as they
/// go over into Apple's own map; what they differ by is spread over all of the changes in between.
public enum FilmGroundTone {
    /// A picture in small: `width` times `height` average colours, row by row from the top, each 0 ... 1 (red, green, blue).
    public struct Small: Sendable, Equatable {
        public var width: Int
        public var height: Int
        public var colors: [SIMD3<Double>]

        public init(width: Int, height: Int, colors: [SIMD3<Double>]) {
            self.width = width
            self.height = height
            self.colors = colors
        }

        /// The average colours of a picture of `wide` times `tall` points (`bytes`: red, green, blue and an unused byte for each
        /// point, row by row from the top).
        public init?(bytes: [UInt8], wide: Int, tall: Int) {
            let width = 24, height = 24 * tall / max(wide, 1)
            guard wide >= width, height > 0, bytes.count >= wide * tall * 4 else { return nil }
            let colors = (0..<width * height).map { tile -> SIMD3<Double> in
                let columns = tile % width * wide / width..<(tile % width + 1) * wide / width
                let rows = tile / width * tall / height..<(tile / width + 1) * tall / height
                var sum = SIMD3<Int>.zero
                for row in rows {
                    for column in columns {
                        let at = (row * wide + column) * 4
                        sum &+= SIMD3(Int(bytes[at]), Int(bytes[at + 1]), Int(bytes[at + 2]))
                    }
                }
                return SIMD3(Double(sum.x), Double(sum.y), Double(sum.z)) / Double(rows.count * columns.count * 255)
            }
            self.init(width: width, height: height, colors: colors)
        }

        /// As it looks under `layer`.
        func burnt(_ layer: FilmGroundVeil.Layer?) -> Small {
            guard let layer else { return self }
            var small = self
            for tile in colors.indices {
                let burn = layer.burn(x: (Double(tile % width) + 0.5) / Double(width), y: (Double(tile / width) + 0.5) / Double(height))
                small.colors[tile] = (1 - (1 - colors[tile]) / burn).clamped(lowerBound: .zero, upperBound: .one)
            }
            return small
        }

        /// Its average colour, of the land alone where there is enough of it.
        var mean: SIMD3<Double> {
            let land = colors.filter { !isSea($0) }, counted = land.count * 6 >= colors.count ? land : colors
            return counted.reduce(.zero, +) / Double(max(counted.count, 1))
        }

        /// How much of it is land, 0 ... 1.
        var land: Double { Double(colors.count { !isSea($0) }) / Double(max(colors.count, 1)) }

        /// Of each colour what 5 of 100 tiles are darker than, and what 5 of 100 are lighter than.
        var ends: (dark: SIMD3<Double>, light: SIMD3<Double>) {
            var ends = (dark: SIMD3<Double>.zero, light: SIMD3<Double>.one)
            guard !colors.isEmpty else { return ends }
            for color in 0..<3 {
                let sorted = colors.map { $0[color] }.sorted(), aside = sorted.count / 20
                (ends.dark[color], ends.light[color]) = (sorted[aside], sorted[sorted.count - 1 - aside])
            }
            return ends
        }

        /// The colour at a share of its width and height; nil outside.
        func color(x: Double, y: Double) -> SIMD3<Double>? {
            guard x >= 0, y >= 0, x < 1, y < 1, colors.count == width * height, width > 0, height > 0 else { return nil }
            return colors[Int(y * Double(height)) * width + Int(x * Double(width))]
        }
    }

    /// No picture is changed more than this: then it is another ground, not another tone.
    static let most = 0.7
    /// An even layer takes at most this share of their brightness from the darkest parts of a picture, and as much of what is left up
    /// to white from the lightest (woods in a desert would turn black, houses white); a little more where that is next to nothing.
    static let takes = 0.5
    static let little = 0.05
    private static let grid = 12

    /// The sea: in recording 51087547003 its blue is about 50 over its red, that of the darkest woods at most 23 (0 ... 255).
    private static func isSea(_ color: SIMD3<Double>) -> Bool { FilmGroundVeil.isWater(color * 255, bluer: 27) }

    /// The shots that follow each other without a gap, one flight after the other.
    public static func flights(_ shots: [FilmGroundShot]) -> [Range<Int>] {
        var flights: [Range<Int>] = [], first = 0
        for index in shots.indices where index + 1 == shots.count || shots[index + 1].fadesFrom > shots[index].until + 0.1 {
            flights.append(first..<index + 1)
            first = index + 1
        }
        return flights
    }

    /// The tone of each shot of `flight`, the first one's first; none where a picture is missing.
    public static func tones(_ shots: [FilmGroundShot], flight: Range<Int>, small: [Int: Small]) -> [SIMD3<Double>] {
        let none = [SIMD3<Double>](repeating: .zero, count: flight.count)
        guard flight.count > 2, flight.allSatisfy({ small[$0] != nil }) else { return none }
        var steps: [SIMD3<Double>] = []
        for index in flight.dropLast() {
            guard let one = small[index], let next = small[index + 1], let step = step(shots[index], one, shots[index + 1], next) else { return none }
            steps.append(step)
        }
        // What the ends differ by, spread evenly: no change is larger than its share of that.
        let spread = steps.reduce(.zero, +) / Double(steps.count)
        var tone = SIMD3<Double>.zero, tones = [tone]
        for step in steps {
            tone += step - spread
            tones.append(tone.clamped(lowerBound: .init(repeating: -most), upperBound: .init(repeating: most)))
        }
        return tones
    }

    /// The two even layers that give a picture of the average colour `mean` the tone `tone`: burnt with the one (1 leaves a colour as
    /// it is) it turns darker, dodged with the other (0 leaves it) lighter. Black stays black, and white white.
    static func wash(_ tone: SIMD3<Double>, mean: SIMD3<Double>) -> (burn: SIMD3<Double>, dodge: SIMD3<Double>) {
        var burn = SIMD3<Double>.one, dodge = SIMD3<Double>.zero
        let mean = mean.clamped(lowerBound: .init(repeating: 0.02), upperBound: .init(repeating: 0.98))
        for color in 0..<3 {
            let shifted = mean[color] * exp(tone[color]), aim = shifted / (1 - mean[color] + shifted)
            if aim < mean[color] { burn[color] = (1 - mean[color]) / (1 - aim) } else { dodge[color] = 1 - mean[color] / aim }
        }
        return (burn, dodge)
    }

    /// The same for the picture `small`: its darkest and lightest parts still show something afterwards (`takes`).
    static func wash(_ tone: SIMD3<Double>, over small: Small) -> (burn: SIMD3<Double>, dodge: SIMD3<Double>) {
        var wash = wash(tone, mean: small.mean)
        let ends = small.ends
        for color in 0..<3 {
            let dark = ends.dark[color], light = ends.light[color]
            wash.burn[color] = max(wash.burn[color], (1 - dark) / (1 - dark + max(dark * takes, little)))
            wash.dodge[color] = min(wash.dodge[color], 1 - light / (light + max((1 - light) * takes, little)))
        }
        return wash
    }

    /// The tone the picture `other` needs on top of that of `one`, by the average colours of the ground both show, of the land where
    /// there is enough of it: the sea has another colour from one satellite to the next, and the land beside it is not to follow that.
    /// nil: they show too little ground in common.
    private static func step(_ one: FilmGroundShot, _ small: Small, _ other: FilmGroundShot, _ otherSmall: Small) -> SIMD3<Double>? {
        // From the points of the nearer one: they lie close together in the other.
        let isNearer = one.coarseness <= other.coarseness
        let near = isNearer ? one : other, far = isNearer ? other : one
        let nearSmall = isNearer ? small : otherSmall, farSmall = isNearer ? otherSmall : small
        var all: [(near: SIMD3<Double>, far: SIMD3<Double>)] = []
        for row in 0..<grid {
            for column in 0..<grid {
                let x = (Double(column) + 0.5) / Double(grid) * near.lens.width
                let y = (Double(row) + 0.5) / Double(grid) * (near.lens.height - FilmGroundPlace.foot)
                guard let ground = near.lens.ground(x: x, y: y, camera: near.camera),
                      let at = far.lens.project(ground, height: near.camera.aim, camera: far.camera), at.y < far.lens.height - FilmGroundPlace.foot,
                      let nearColor = nearSmall.color(x: x / near.lens.width, y: y / near.lens.height),
                      let farColor = farSmall.color(x: at.x / far.lens.width, y: at.y / far.lens.height) else { continue }
                all.append((nearColor, farColor))
            }
        }
        let enough = grid * grid / 6, land = all.filter { !isSea($0.near) && !isSea($0.far) }
        guard all.count >= enough else { return nil }
        // Where only the sea is in both, it says nothing about the land that one of them has beside it.
        if land.count < enough, max(small.land, otherSmall.land) > 0.04 { return .zero }
        let common = land.count >= enough ? land : all, count = Double(common.count)
        let step = odds(common.map(\.near).reduce(.zero, +) / count) - odds(common.map(\.far).reduce(.zero, +) / count)
        return isNearer ? step : -step
    }

    private static func odds(_ color: SIMD3<Double>) -> SIMD3<Double> {
        let share = color.clamped(lowerBound: .init(repeating: 0.02), upperBound: .init(repeating: 0.98))
        return SIMD3(log(share.x / (1 - share.x)), log(share.y / (1 - share.y)), log(share.z / (1 - share.z)))
    }
}
