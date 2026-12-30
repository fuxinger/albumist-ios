#if ALBUMIST_OWNER
import Foundation

/// What the landscape looks like from one place, all the way round (A272): how high its skyline stands and how far away it is, and where water
/// and where land lies just below the horizon. Made from the heights before the film (`LandingGround`), never while it flies.
struct LandingSkyline: Codable, Hashable, Sendable {
    /// Every tenth of a degree from the north to the east, in degrees above the horizon.
    let up: [Float]
    /// How far away the skyline is there, in metres.
    let far: [Float]
    /// 1 water, 0 land, -1 hidden, for every half degree of direction at each of `steps`. Empty: nobody asked for the water.
    var shore: [Int8] = []

    static let directions = 3_600
    /// Degrees above the horizon at which `shore` tells water from land.
    static let steps: [Double] = [-0.35, -0.6, -1, -1.7, -3, -5]

    var isRight: Bool {
        up.count == Self.directions && far.count == Self.directions && (shore.isEmpty || shore.count == 720 * Self.steps.count)
            && up.allSatisfy(\.isFinite) && far.allSatisfy(\.isFinite)
    }

    /// The number of the direction in `up` and `far`; `direction` in degrees, however many turns.
    static func number(_ direction: Double) -> Int {
        let step = Int((direction / 0.1).rounded(.toNearestOrEven)) % directions
        return step < 0 ? step + directions : step
    }

    static func shoreNumber(_ direction: Double) -> Int {
        let step = Int((direction / 0.5).rounded(.toNearestOrEven)) % 720
        return step < 0 ? step + 720 : step
    }

    /// How far two directions are apart, 0 ... 180.
    static func apart(_ one: Double, _ two: Double) -> Double {
        abs((one - two + 180 + 3_600).truncatingRemainder(dividingBy: 360) - 180)
    }
}

/// A few sums over numbers, each as the learned rules were learned with them.
enum LandingNumbers {
    static func mean(_ values: [Double]) -> Double { values.reduce(0, +) / Double(max(values.count, 1)) }

    static func spread(_ values: [Double]) -> Double {
        let middle = mean(values)
        return mean(values.map { ($0 - middle) * ($0 - middle) }).squareRoot()
    }

    static func median(_ values: [Double]) -> Double { part(0.5, of: values.sorted()) }

    /// The value that a part (0 ... 1) of the numbers lies below, between two of them if need be.
    static func part(_ part: Double, of sorted: [Double]) -> Double {
        let at = part * Double(sorted.count - 1), whole = Int(at)
        return whole + 1 < sorted.count ? sorted[whole] + (sorted[whole + 1] - sorted[whole]) * (at - Double(whole)) : sorted[sorted.count - 1]
    }

    /// The number of the smallest value; the first of them.
    static func least(_ values: [Double]) -> Int { values.indices.reduce(0) { values[$1] < values[$0] ? $1 : $0 } }
}

/// A sum of numbers about a photo that says how sure its direction is. Learned from free photos, half of them kept for the proof
/// (sortly-review/a272-im-foto-landen): never loosened to land in more photos.
struct LandingRule: Codable, Hashable, Sendable {
    let means: [Double]
    let spreads: [Double]
    /// One for each number and one more.
    let weights: [Double]
    /// A photo is sure above this.
    let limit: Double

    func value(_ numbers: [Double]) -> Double {
        guard numbers.count == means.count else { return -.infinity }
        return numbers.indices.reduce(weights[numbers.count]) { $0 + (numbers[$1] - means[$1]) / spreads[$1] * weights[$1] }
    }
}
#endif
