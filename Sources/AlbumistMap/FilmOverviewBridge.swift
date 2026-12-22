import Foundation
import AlbumistCore

/// Where the soft overview picture lies while Apple's map has not drawn all of the ground on the screen yet (the grey tiles
/// of the climb to the trip's last view): scaled and moved so that it covers exactly the ground the camera shows. Put
/// anywhere else it would lay another landscape over the map (review of update v2, 22.12.2026).
public struct FilmOverviewBridge: Hashable, Sendable {
    /// How much larger than taken the picture is shown, and how much its height shrinks by the camera's tilt.
    public var scale: Double
    public var flatten: Double
    /// From the screen's middle to the picture's middle, in points.
    public var x: Double
    public var y: Double

    /// The picture as taken: its middle on the ground, its size in points and the metres of ground per point.
    public struct Picture: Hashable, Sendable {
        public var center: GeoCoordinate
        public var width: Double
        public var height: Double
        public var metersPerPoint: Double

        public init(center: GeoCoordinate, width: Double, height: Double, metersPerPoint: Double) {
            self.center = center
            self.width = width
            self.height = height
            self.metersPerPoint = metersPerPoint
        }
    }

    /// The ground to take the picture of: its middle and its size in metres.
    public struct Ground: Hashable, Sendable {
        public var center: GeoCoordinate
        public var width: Double
        public var height: Double
    }

    /// The picture shows this much more ground than the trip's last view, for the climb there from the last place.
    public static let margin = 1.35
    /// Shown larger the picture has no more detail than a smear, ...
    public static let largestScale = 24.0
    /// ... and farther out the Earth is no flat picture any more.
    public static let farthest = 3_000_000.0

    /// The ground to take the picture of: the trip's last view with `margin`; nil where no flat picture fits (`farthest`,
    /// near the poles).
    public static func ground(of last: FilmCamera, lens: FilmLens) -> Ground? {
        guard last.distance > 0, last.distance <= farthest, last.center.isPlausible else { return nil }
        let height = FilmLens.extentPerDistance * last.distance * margin
        guard abs(last.center.latitude) + height / 2 / metersPerDegree < 80 else { return nil }
        return Ground(center: last.center, width: lens.widthPerDistance * last.distance * margin, height: height)
    }

    /// The picture's place on the screen for `camera`; nil unless it lies right and covers the whole screen: only looking
    /// north (it is a picture with north up) and no larger than `largestScale`.
    public init?(_ picture: Picture, camera: FilmCamera, lens: FilmLens) {
        guard picture.metersPerPoint > 0, camera.distance > 0, camera.distance <= Self.farthest,
              abs(FilmCamera.turn(from: 0, to: camera.heading)) < 1 else { return nil }
        let metersPerPoint = camera.distance * FilmLens.extentPerDistance / lens.height
        scale = picture.metersPerPoint / metersPerPoint
        flatten = cos(camera.pitch * .pi / 180)
        let east = FilmCamera.turn(from: camera.center.longitude, to: picture.center.longitude)
            * cos(camera.center.latitude * .pi / 180) * Self.metersPerDegree
        let north = (picture.center.latitude - camera.center.latitude) * Self.metersPerDegree
        x = east / metersPerPoint
        y = -north / metersPerPoint * flatten
        guard scale <= Self.largestScale,
              picture.width * scale / 2 >= abs(x) + lens.width / 2,
              picture.height * scale * flatten / 2 >= abs(y) + lens.height / 2 else { return nil }
    }

    private static let metersPerDegree = 111_195.0
}
