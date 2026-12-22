import Foundation
import AlbumistCore

/// Lets the pictures of a flight's ground (`FilmGroundShot`) run into one another in colour. Apple's pictures of the same ground
/// from nearer and farther come from other satellites and other seasons: measured in recording 50961707574, the ground turned a
/// quarter darker in a fifth of a second while the camera fell. One in the middle of the other, that shows as a patch.
///
/// Each picture gets a tone per colour, a shift of its log-odds: so black stays black and white white, whatever the shift. The
/// first and the last of a flight keep theirs, as they go over into Apple's own map; what they differ by is spread over all of
/// the changes in between.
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

        /// The colour at a share of its width and height; nil outside.
        func color(x: Double, y: Double) -> SIMD3<Double>? {
            guard x >= 0, y >= 0, x < 1, y < 1, colors.count == width * height, width > 0, height > 0 else { return nil }
            return colors[Int(y * Double(height)) * width + Int(x * Double(width))]
        }
    }

    /// No picture is changed more than this: then it is another ground, not another tone.
    static let most = 0.7
    private static let grid = 12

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
            guard let one = small[index], let next = small[index + 1],
                  let (before, after) = shared(shots[index], one, shots[index + 1], next) else { return none }
            steps.append(odds(before) - odds(after))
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

    /// The value (0 ... 255) a picture's value becomes with `tone`.
    public static func table(_ tone: Double) -> [UInt8] {
        (0...255).map { value in
            guard value > 0, value < 255, tone != 0 else { return UInt8(value) }
            let share = Double(value) / 255, shifted = share * exp(tone)
            return UInt8((255 * shifted / (1 - share + shifted)).rounded())
        }
    }

    /// The average colours of the ground both pictures show, in the one and in the other.
    private static func shared(_ one: FilmGroundShot, _ small: Small, _ other: FilmGroundShot,
                               _ otherSmall: Small) -> (SIMD3<Double>, SIMD3<Double>)? {
        // From the points of the nearer one: they lie close together in the other.
        let isNearer = one.coarseness <= other.coarseness
        let near = isNearer ? one : other, far = isNearer ? other : one
        let nearSmall = isNearer ? small : otherSmall, farSmall = isNearer ? otherSmall : small
        var sums = (near: SIMD3<Double>.zero, far: SIMD3<Double>.zero), count = 0.0
        for row in 0..<grid {
            for column in 0..<grid {
                let x = (Double(column) + 0.5) / Double(grid) * near.lens.width
                let y = (Double(row) + 0.5) / Double(grid) * (near.lens.height - FilmGroundPlace.foot)
                guard let ground = near.lens.ground(x: x, y: y, camera: near.camera),
                      let at = far.lens.project(ground, height: near.camera.aim, camera: far.camera), at.y < far.lens.height - FilmGroundPlace.foot,
                      let nearColor = nearSmall.color(x: x / near.lens.width, y: y / near.lens.height),
                      let farColor = farSmall.color(x: at.x / far.lens.width, y: at.y / far.lens.height) else { continue }
                sums.near += nearColor
                sums.far += farColor
                count += 1
            }
        }
        // Too little ground in common says nothing.
        guard count >= Double(grid * grid) / 6 else { return nil }
        let colors = (near: sums.near / count, far: sums.far / count)
        return isNearer ? (colors.near, colors.far) : (colors.far, colors.near)
    }

    private static func odds(_ color: SIMD3<Double>) -> SIMD3<Double> {
        let share = color.clamped(lowerBound: .init(repeating: 0.02), upperBound: .init(repeating: 0.98))
        return SIMD3(log(share.x / (1 - share.x)), log(share.y / (1 - share.y)), log(share.z / (1 - share.z)))
    }
}
