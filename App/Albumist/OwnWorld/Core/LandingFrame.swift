#if ALBUMIST_OWNER
import Foundation

/// The landscape's middle in the world's grid of metres (UTM).
struct LandingOrigin: Decodable, Hashable, Sendable {
    var meridian: Double
    /// 1: south of the equator.
    var south: Int
    var east: Double
    var north: Double
    /// Metres above the sea that its heights count from.
    var height: Double?

    enum CodingKeys: String, CodingKey { case meridian = "lon0", south = "sued", east = "x", north = "y", height = "h" }
}

/// Where the landscape lies on the earth and how its maps are written, from its own `angaben.json`: what the photos' rules need to read its heights.
struct LandingFrame: Decodable, Hashable, Sendable {
    var origin: LandingOrigin
    /// Of every ring of maps: its middle to the east and north, and the metres of a cell.
    var rings: [[Double]]
    var step: Double
    var zero: Double
    var sea: [Double]?

    enum CodingKeys: String, CodingKey { case origin = "ort", rings = "ringe", step = "zst", zero = "zoff", sea = "meer" }

    /// How its heights are to be read.
    var code: LandingGround.Code? { LandingGround.Code(step: step, zero: zero + (origin.height ?? 0), sea: sea) }

    /// The rings the rules need: from about 10 m a cell on. Finer ones are for the eye.
    var needed: [Int] { rings.indices.filter { rings[$0].count == 3 && rings[$0][2] >= 8 } }

    /// The picture with a ring's heights.
    static func file(_ ring: Int) -> String { "h\(ring).webp" }

    /// A place in the landscape's own metres, east and north of its middle; the same way as the page (`ortLokal` in `kamera.js`).
    func metres(latitude: Double, longitude: Double) -> SIMD2<Double> {
        let flat = 1 / (2 * 298.257223563 - 1), square = flat * flat, cube = square * flat
        let radius = 6_378_137 / (1 + flat) * (1 + square / 4 + square * square / 64)
        let series = [flat / 2 - 2 * square / 3 + 5 * cube / 16, 13 * square / 48 - 3 * cube / 5, 61 * cube / 240]
        let up = sin(latitude * .pi / 180), aside = (longitude - origin.meridian) * .pi / 180, bulge = 2 * flat.squareRoot() / (1 + flat)
        let slope = sinh(atanh(up) - bulge * atanh(bulge * up))
        let first = atan2(slope, cos(aside)), second = atanh(sin(aside) / (1 + slope * slope).squareRoot())
        var north = first, east = second
        for (number, factor) in series.enumerated() {
            let turn = Double(2 * (number + 1))
            north += factor * sin(turn * first) * cosh(turn * second)
            east += factor * cos(turn * first) * sinh(turn * second)
        }
        return SIMD2(500_000 + 0.9996 * radius * east - origin.east, (origin.south == 0 ? 0 : 1e7) + 0.9996 * radius * north - origin.north)
    }

    /// By how many degrees the true north lies east of the landscape's own.
    func north(latitude: Double, longitude: Double) -> Double {
        let way = metres(latitude: latitude + 1e-4, longitude: longitude) - metres(latitude: latitude, longitude: longitude)
        return atan2(way.x, way.y) * 180 / .pi
    }
}
#endif
