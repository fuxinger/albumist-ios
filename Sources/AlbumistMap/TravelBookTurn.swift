import Foundation

/// How a thing in the air is turned (a unit quaternion).
struct TravelBookTurn: Hashable, Sendable {
    var x: Double, y: Double, z: Double, w: Double

    static let none = TravelBookTurn(0, 0, 0, 1)

    private init(_ x: Double, _ y: Double, _ z: Double, _ w: Double) { (self.x, self.y, self.z, self.w) = (x, y, z, w) }

    /// Turned about its own x, then its y, then its z axis.
    init(x: Double, y: Double, z: Double) {
        let c = (cos(x / 2), cos(y / 2), cos(z / 2)), s = (sin(x / 2), sin(y / 2), sin(z / 2))
        self.init(s.0 * c.1 * c.2 + c.0 * s.1 * s.2, c.0 * s.1 * c.2 - s.0 * c.1 * s.2, c.0 * c.1 * s.2 + s.0 * s.1 * c.2, c.0 * c.1 * c.2 - s.0 * s.1 * s.2)
    }

    /// The turn that puts a thing's axes along these three.
    init(_ a: Vector3, _ b: Vector3, _ c: Vector3) {
        let trace = a.x + b.y + c.z
        if trace > 0 {
            let s = 0.5 / (trace + 1).squareRoot()
            self.init((b.z - c.y) * s, (c.x - a.z) * s, (a.y - b.x) * s, 0.25 / s)
        } else if a.x > b.y, a.x > c.z {
            let s = 2 * (1 + a.x - b.y - c.z).squareRoot()
            self.init(0.25 * s, (b.x + a.y) / s, (c.x + a.z) / s, (b.z - c.y) / s)
        } else if b.y > c.z {
            let s = 2 * (1 + b.y - a.x - c.z).squareRoot()
            self.init((b.x + a.y) / s, 0.25 * s, (c.y + b.z) / s, (c.x - a.z) / s)
        } else {
            let s = 2 * (1 + c.z - a.x - b.y).squareRoot()
            self.init((c.x + a.z) / s, (c.y + b.z) / s, 0.25 * s, (a.y - b.x) / s)
        }
    }

    static func * (a: TravelBookTurn, b: TravelBookTurn) -> TravelBookTurn {
        TravelBookTurn(a.x * b.w + a.w * b.x + a.y * b.z - a.z * b.y, a.y * b.w + a.w * b.y + a.z * b.x - a.x * b.z,
                       a.z * b.w + a.w * b.z + a.x * b.y - a.y * b.x, a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z)
    }

    /// Part of the way to `other`, the short way round.
    func towards(_ other: TravelBookTurn, share: Double) -> TravelBookTurn {
        guard share < 1 else { return other }
        var same = x * other.x + y * other.y + z * other.z + w * other.w
        let sign: Double = same < 0 ? -1 : 1
        same = min(abs(same), 1)
        let angle = acos(same), wide = sin(angle)
        let a = wide < 0.001 ? 1 - share : sin((1 - share) * angle) / wide, b = (wide < 0.001 ? share : sin(share * angle) / wide) * sign
        let made = TravelBookTurn(x * a + other.x * b, y * a + other.y * b, z * a + other.z * b, w * a + other.w * b)
        let length = max((made.x * made.x + made.y * made.y + made.z * made.z + made.w * made.w).squareRoot(), 0.000_001)
        return TravelBookTurn(made.x / length, made.y / length, made.z / length, made.w / length)
    }

    /// The thing's own directions, turned.
    struct Axes {
        var x: Vector3, y: Vector3, z: Vector3
    }

    var axes: Axes {
        Axes(x: Vector3(x: 1 - 2 * (y * y + z * z), y: 2 * (x * y + z * w), z: 2 * (x * z - y * w)),
             y: Vector3(x: 2 * (x * y - z * w), y: 1 - 2 * (x * x + z * z), z: 2 * (y * z + x * w)),
             z: Vector3(x: 2 * (x * z + y * w), y: 2 * (y * z - x * w), z: 1 - 2 * (x * x + y * y)))
    }
}
