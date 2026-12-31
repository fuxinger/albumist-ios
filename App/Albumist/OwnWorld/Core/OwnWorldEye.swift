#if ALBUMIST_OWNER
import Foundation
import AlbumistCore
import AlbumistMap

/// The film's camera told by where its eye is instead of by what it looks at: so it can be led to where a person stood with the phone (A272).
/// The same sums as the page's own (`filmBlick` in `kamera.js`).
struct OwnWorldEye: Hashable, Sendable {
    /// Metres east and north of a place, and above the sea.
    var spot: SIMD3<Double>
    /// Radians: clockwise from north, and from straight down, both of the picture's middle.
    var heading: Double
    var pitch: Double
    /// How far the top of the world leans to the left.
    var roll = 0.0
    /// The tangent of half the angle from the picture's top to its bottom.
    var slope: Double
    /// Metres to the point the row names; it lies in the picture `Screen.below` points under the middle.
    var distance: Double

    /// The part of the screen's measures the page is told.
    struct Screen: Hashable, Sendable {
        var width: Double
        var height: Double
        var below: Double

        init(_ lens: FilmLens) { (width, height, below) = (lens.width, lens.height, lens.below) }
    }

    /// Metres around a place, the earth as flat as the page's own metres there.
    struct Plain: Hashable, Sendable {
        let middle: GeoCoordinate
        private let north: Double
        private let east: Double

        init(_ middle: GeoCoordinate) {
            self.middle = middle
            let major = 6_378_137.0, flat = 1 / 298.257223563, bulge = flat * (2 - flat), latitude = middle.latitude * .pi / 180
            let bend = 1 - bulge * sin(latitude) * sin(latitude)
            north = major * (1 - bulge) / (bend * bend.squareRoot()) * .pi / 180
            east = major / bend.squareRoot() * cos(latitude) * .pi / 180
        }

        func metres(_ latitude: Double, _ longitude: Double) -> SIMD2<Double> {
            SIMD2((longitude - middle.longitude) * east, (latitude - middle.latitude) * north)
        }

        func place(_ metres: SIMD2<Double>) -> GeoCoordinate {
            GeoCoordinate(latitude: middle.latitude + metres.y / north, longitude: middle.longitude + metres.x / east)
        }
    }

    private static let earth = 6_371_000.0

    init(spot: SIMD3<Double>, heading: Double, pitch: Double, roll: Double = 0, slope: Double, distance: Double) {
        (self.spot, self.heading, self.pitch, self.roll, self.slope, self.distance) = (spot, heading, pitch, roll, slope, distance)
    }

    init(_ row: OwnWorldTrack.Row, on plain: Plain, screen: Screen) {
        let radians = Double.pi / 180
        (heading, roll, distance) = (row.heading * radians, (row.roll ?? 0) * radians, row.distance)
        slope = tan((row.field ?? OwnWorldTrack.field) / 2 * radians)
        (pitch, spot) = (row.pitch * radians, .zero)
        let middle = plain.metres(row.latitude, row.longitude)
        var way = SIMD3<Double>.zero, flat = 0.0
        for _ in 0..<4 {
            pitch = row.pitch * radians - flat / Self.earth
            way = self.way(screen) * distance
            flat = hypot(way.x, way.y)
        }
        spot = SIMD3(middle.x - way.x, middle.y - way.y, row.aim - flat * flat / (2 * Self.earth) - way.z)
    }

    func row(on plain: Plain, screen: Screen) -> OwnWorldTrack.Row {
        let degrees = 180 / Double.pi, way = self.way(screen) * distance, flat = hypot(way.x, way.y)
        let place = plain.place(SIMD2(spot.x + way.x, spot.y + way.y))
        return OwnWorldTrack.Row(latitude: place.latitude, longitude: place.longitude, aim: spot.z + way.z + flat * flat / (2 * Self.earth),
                                 distance: distance, pitch: (pitch + flat / Self.earth) * degrees, heading: heading * degrees,
                                 field: 2 * atan(slope) * degrees, roll: roll * degrees)
    }

    /// Where the picture's middle looks.
    var ahead: SIMD3<Double> { SIMD3(sin(heading) * sin(pitch), cos(heading) * sin(pitch), -cos(pitch)) }

    /// Towards the point the row names, one metre long.
    private func way(_ screen: Screen) -> SIMD3<Double> {
        let under = atan(screen.below / (screen.height * 0.5 / slope)), top = SIMD3(sin(heading) * cos(pitch), cos(heading) * cos(pitch), sin(pitch))
        return ahead * cos(under) - top * sin(under)
    }
}
#endif
