import Foundation

/// Four columns for the graphics chip, as `simd_float4x4` there.
public struct TravelBookMatrix: Hashable, Sendable {
    public var x: SIMD4<Float>
    public var y: SIMD4<Float>
    public var z: SIMD4<Float>
    public var w: SIMD4<Float>

    public init(_ x: SIMD4<Float>, _ y: SIMD4<Float>, _ z: SIMD4<Float>, _ w: SIMD4<Float>) {
        (self.x, self.y, self.z, self.w) = (x, y, z, w)
    }

    public static let identity = TravelBookMatrix([1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1])

    public static func * (a: TravelBookMatrix, v: SIMD4<Float>) -> SIMD4<Float> { a.x * v.x + a.y * v.y + a.z * v.z + a.w * v.w }

    public static func * (a: TravelBookMatrix, b: TravelBookMatrix) -> TravelBookMatrix {
        TravelBookMatrix(a * b.x, a * b.y, a * b.z, a * b.w)
    }

    /// A thing at `at` with its own axes, each as long as it is to be scaled.
    static func placed(_ right: Vector3, _ up: Vector3, _ back: Vector3, at: Vector3) -> TravelBookMatrix {
        TravelBookMatrix(right.four(0), up.four(0), back.four(0), at.four(1))
    }

    /// Turned about the x, then the y axis (as the draft's things stand), then the z axis first of all; scaled before that.
    static func thing(at: Vector3, tip: Double = 0, turn: Double = 0, roll: Double = 0, scale: Vector3 = Vector3(x: 1, y: 1, z: 1)) -> TravelBookMatrix {
        func turned(_ v: Vector3) -> Vector3 {
            let a = Vector3(x: v.x * cos(roll) - v.y * sin(roll), y: v.x * sin(roll) + v.y * cos(roll), z: v.z)
            let b = Vector3(x: a.x, y: a.y * cos(tip) - a.z * sin(tip), z: a.y * sin(tip) + a.z * cos(tip))
            return Vector3(x: b.x * cos(turn) + b.z * sin(turn), y: b.y, z: -b.x * sin(turn) + b.z * cos(turn))
        }
        return placed(turned(Vector3(x: 1, y: 0, z: 0)) * scale.x, turned(Vector3(x: 0, y: 1, z: 0)) * scale.y,
                      turned(Vector3(x: 0, y: 0, z: 1)) * scale.z, at: at)
    }
}

extension Vector3 {
    func four(_ w: Float) -> SIMD4<Float> { SIMD4(Float(x), Float(y), Float(z), w) }
}

/// Where the album is looked at from: `distance` away from `target`, leaned back by `tilt` degrees from straight down, turned by `turn`.
/// The distance is meant for the draft's lens of 42 degrees; with another lens (`lens`) the camera stands where the target looks as big.
public struct TravelBookView: Hashable, Sendable {
    public var distance: Double
    public var tilt: Double
    public var turn: Double
    public var x: Double
    public var z: Double
    public var y: Double
    /// The lens' height in degrees: 42 in the draft, 30 as Apple's map at the end of the dive.
    public var lens = 42.0
    /// By how many points of the screen, 874 tall, the target lies under its middle.
    public var below = 0.0

    public init(distance: Double, tilt: Double, turn: Double, x: Double, z: Double, y: Double) {
        (self.distance, self.tilt, self.turn, self.x, self.z, self.y) = (distance, tilt, turn, x, z, y)
    }

    static let draftLens = 42.0

    /// How far the camera really stands.
    public var reach: Double { distance * tan(Self.draftLens / 2 * .pi / 180) / tan(lens / 2 * .pi / 180) }

    /// Where the camera stands and its three directions; it looks against `back`.
    struct Axes {
        var eye: Vector3, right: Vector3, up: Vector3, back: Vector3
    }

    var axes: Axes {
        let lean = tilt * .pi / 180, side = turn * .pi / 180
        let back = Vector3(x: sin(side) * sin(lean), y: cos(lean), z: cos(side) * sin(lean))
        let up = Vector3(x: -sin(side) * cos(lean), y: sin(lean), z: -cos(side) * cos(lean))
        return Axes(eye: Vector3(x: x, y: y, z: z) + back * reach, right: up.cross(back), up: up, back: back)
    }

    var near: Double { reach * 0.08 }
    var far: Double { reach * 6 + 30_000 }

    /// From the book's points to the screen, `aspect` wide for 1 tall; depth from 0 to 1, as Metal has it.
    func projection(aspect: Double) -> TravelBookMatrix {
        let axes = axes, high = 1 / tan(lens / 2 * .pi / 180), wide = high / aspect
        let sight = TravelBookMatrix(SIMD4(Float(axes.right.x), Float(axes.up.x), Float(axes.back.x), 0),
                                     SIMD4(Float(axes.right.y), Float(axes.up.y), Float(axes.back.y), 0),
                                     SIMD4(Float(axes.right.z), Float(axes.up.z), Float(axes.back.z), 0),
                                     SIMD4(Float(-axes.right.dot(axes.eye)), Float(-axes.up.dot(axes.eye)), Float(-axes.back.dot(axes.eye)), 1))
        let depth = far / (near - far)
        let glass = TravelBookMatrix([Float(wide), 0, 0, 0], [0, Float(high), 0, 0], [0, Float(below / 437), Float(depth), -1],
                                     [0, 0, Float(depth * near), 0])
        return glass * sight
    }

    /// Where a point of the book shows on a screen `width` by `height`; nil behind the camera.
    func shown(_ point: Vector3, width: Double, height: Double) -> (x: Double, y: Double)? {
        let at = projection(aspect: width / height) * point.four(1)
        guard at.w > 0 else { return nil }
        return ((Double(at.x / at.w) + 1) / 2 * width, (1 - Double(at.y / at.w)) / 2 * height)
    }
}

/// The camera's way through `keys`: each number runs evenly rounded from one to the next and never swings past either (the distance on its
/// logarithm, so a dive goes at an even pace).
public struct TravelBookPath: Hashable, Sendable {
    public struct Key: Hashable, Sendable {
        public var time: Double
        public var view: TravelBookView

        init(_ time: Double, _ distance: Double, _ tilt: Double, _ turn: Double, _ x: Double, _ z: Double, _ y: Double) {
            self.time = time
            view = TravelBookView(distance: distance, tilt: tilt, turn: turn, x: x, z: z, y: y)
        }

        init(_ time: Double, _ view: TravelBookView) { (self.time, self.view) = (time, view) }

        fileprivate var numbers: [Double] { [log(view.distance), view.tilt, view.turn, view.x, view.z, view.y] }
    }

    public let keys: [Key]
    private let times: [Double]
    /// Each of a view's six numbers at every key.
    private let numbers: [[Double]]

    init(_ keys: [Key]) {
        self.keys = keys
        times = keys.map(\.time)
        numbers = (0..<6).map { number in keys.map { $0.numbers[number] } }
    }

    public func view(at time: Double) -> TravelBookView {
        let last = keys.count - 1
        guard last > 0 else { return keys[0].view }
        var index = 0
        while index < last - 1, time > keys[index + 1].time { index += 1 }
        let span = keys[index + 1].time - keys[index].time
        let share = min(max((time - keys[index].time) / span, 0), 1)
        let made = (0..<6).map { between(index, share, numbers[$0]) }
        return TravelBookView(distance: exp(made[0]), tilt: made[1], turn: made[2], x: made[3], z: made[4], y: made[5])
    }

    private func between(_ index: Int, _ share: Double, _ numbers: [Double]) -> Double {
        let from = numbers[index], to = numbers[index + 1], change = to - from, span = times[index + 1] - times[index]
        func slope(_ before: Int, _ after: Int, beside: Double) -> Double {
            guard numbers.indices.contains(before), numbers.indices.contains(after), beside * change > 0 else { return 0 }
            let steep = (numbers[after] - numbers[before]) / (times[after] - times[before]) * span
            return min(max(steep, -3 * abs(change)), 3 * abs(change))
        }
        let start = index > 0 ? slope(index - 1, index + 1, beside: from - numbers[index - 1]) : 0
        let end = index + 2 < numbers.count ? slope(index, index + 2, beside: numbers[index + 2] - to) : 0
        let two = share * share, three = two * share
        return (2 * three - 3 * two + 1) * from + (three - 2 * two + share) * start + (3 * two - 2 * three) * to + (three - two) * end
    }
}
