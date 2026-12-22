import Foundation
import AlbumistCore

/// The line along a road (`FilmRoute.Leg.road`) as the screen shows it: softened over a few points of the screen, so bends smaller
/// than the line is wide do not make it a tangle, and drawn at places that stay the same on the road while the camera moves.
extension FilmRoute.Leg {
    /// Each point of the line is the middle of the road so many points of the screen before and after it.
    static let softPoints = 7.0
    /// It is drawn about every so many points of the screen: twice as fine as soon as they lie this far apart.
    static let drawnPoints = 5.0
    /// Farther than this from where the camera looks, in its distances, nothing of the line shows.
    static let farthestReach = 1.6
    /// A road this far beside the picture (points, and metres its ground may rise or fall) cannot show; a point of the screen at the
    /// foot of a tilted picture has only this share of the metres it has in the middle.
    private static let aside = 30.0
    private static let hills = 250.0
    private static let nearestGround = 0.45

    /// Metres of ground a point of the screen shows where `camera` looks.
    public static func scale(_ camera: FilmCamera, lens: FilmLens) -> Double {
        camera.distance * FilmLens.extentPerDistance / max(lens.height, 1)
    }

    /// The point of the line `along` (0 ... 1) of the way where a point of the screen shows `scale` metres.
    public func shown(along: Double, scale: Double) -> GeoCoordinate {
        road?.point(along, soft: Self.softPoints * scale) ?? point(along: along)
    }

    /// The shares of a road's way between `from` and `to` at which its line is drawn for `camera`: its ends, and between them evenly
    /// where it may show; where it runs beside the picture only as many as it takes to find where it comes back.
    public func roadShares(from: Double, to: Double, camera: FilmCamera, lens: FilmLens) -> [Double] {
        guard let road, road.length > 0, to > from else { return [from, max(from, to)] }
        let scale = Self.scale(camera, lens: lens)
        // Halved again and again: a point once drawn stays one as the camera comes closer.
        let count = exp2((log2(max(road.length / (Self.drawnPoints * scale), 1))).rounded(.up)), step = road.length / count
        let reach = Self.reach(camera), last = (to * count).rounded(.up), aside = Self.aside + Self.hills * sin(camera.pitch * .pi / 180) / scale
        var shares = [from], at = (from * count).rounded(.down) + 1
        while at < last {
            let share = at / count, place = road.point(share), away = GeoMath.distance(place, camera.center) - reach
            shares.append(share)
            // Nowhere does a road come nearer faster than it runs, on the ground or on the screen.
            var metres = away
            if away <= 0, let shown = lens.project(place, height: camera.aim, camera: camera) {
                let off = max(-shown.x, shown.x - lens.width, -shown.y, shown.y - lens.height)
                metres = (off - aside) * scale * Self.nearestGround
            }
            at += max((metres / step).rounded(.down), 1)
        }
        shares.append(to)
        return shares
    }

    /// How far from where `camera` looks the ground may still show, in metres: tilted, far more of it above the middle.
    private static func reach(_ camera: FilmCamera) -> Double {
        let half = atan(FilmLens.extentPerDistance / 2), pitch = camera.pitch * .pi / 180
        let up = camera.distance * cos(pitch), top = min(pitch + half, 82 * .pi / 180)
        return min(1.25 * up * max(tan(top) - tan(pitch), tan(pitch) - tan(pitch - half)) + 0.2 * camera.distance, farthestReach * camera.distance)
    }
}

extension TripFlight {
    /// On the paper a road has a piece about every so many points of the screen, at most so many of them.
    static let paperRoadStep = 3.0
    static let paperRoadPieces = 480
}
