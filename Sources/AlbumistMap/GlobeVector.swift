import Foundation
import AlbumistCore

/// A point or direction in the space of our own globe: the Earth is the unit sphere round the
/// origin, +y runs through the North Pole, +z through latitude 0° and longitude 0°, +x through
/// 0° N 90° E (right-handed). The camera (`EarthView`) lives in it, so the shader, the photos above
/// the earth and the fingers agree on every point.
public struct GlobeVector: Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double

    public init(_ x: Double, _ y: Double, _ z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }

    /// The point of `coordinate` on the unit sphere.
    public init(_ coordinate: GeoCoordinate) {
        let latitude = coordinate.latitude * .pi / 180
        let longitude = coordinate.longitude * .pi / 180
        self.init(cos(latitude) * sin(longitude), sin(latitude), cos(latitude) * cos(longitude))
    }

    public static let zero = GlobeVector(0, 0, 0)

    /// The latitude and longitude of the direction (longitude in [-180, 180]); the zero vector
    /// gives 0° N 0° E.
    public var coordinate: GeoCoordinate {
        let horizontal = (x * x + z * z).squareRoot()
        return GeoCoordinate(latitude: atan2(y, horizontal) * 180 / .pi, longitude: atan2(x, z) * 180 / .pi)
    }

    public var length: Double { (x * x + y * y + z * z).squareRoot() }

    /// The same direction with length 1; the zero vector (or one that is not finite) stays as it is.
    public var normalized: GlobeVector {
        let length = length
        guard length > 0, length.isFinite else { return self }
        return GlobeVector(x / length, y / length, z / length)
    }

    public var isFinite: Bool { x.isFinite && y.isFinite && z.isFinite }

    public func dot(_ other: GlobeVector) -> Double { x * other.x + y * other.y + z * other.z }

    public func cross(_ other: GlobeVector) -> GlobeVector {
        GlobeVector(y * other.z - z * other.y, z * other.x - x * other.z, x * other.y - y * other.x)
    }

    public static func + (a: GlobeVector, b: GlobeVector) -> GlobeVector { GlobeVector(a.x + b.x, a.y + b.y, a.z + b.z) }
    public static func - (a: GlobeVector, b: GlobeVector) -> GlobeVector { GlobeVector(a.x - b.x, a.y - b.y, a.z - b.z) }
    public static func * (a: GlobeVector, s: Double) -> GlobeVector { GlobeVector(a.x * s, a.y * s, a.z * s) }
    public static prefix func - (a: GlobeVector) -> GlobeVector { GlobeVector(-a.x, -a.y, -a.z) }

    /// The angle between two directions in radians, exact for tiny and nearly opposite angles
    /// (atan2 of the cross and the dot product, not the arc cosine).
    public func angle(to other: GlobeVector) -> Double {
        atan2(cross(other).length, dot(other))
    }
}
