import QuartzCore
import UIKit
import AlbumistCore
import AlbumistMap

/// The line on the paper of beginning A, laid on the ground's.
extension FilmMap {
    private static func near(_ a: FilmCamera, _ b: FilmCamera) -> Bool {
        abs(a.center.latitude - b.center.latitude) < 1e-6 && abs(a.center.longitude - b.center.longitude) < 1e-6
            && abs(a.distance - b.distance) <= 1e-3 * max(b.distance, 1) && abs(a.pitch - b.pitch) < 0.01
            && abs(FilmCamera.turn(from: a.heading, to: b.heading)) < 0.01
    }

    /// Beginning A: where the ground shows the paper's line, once it shows the paper's camera (`FilmPaperFollow`); on a ground of its own at once.
    func placePaper(now: Double, time: Double, on own: FilmCamera?) {
        if let own {
            guard let paper = flight.paperRoute, let overview = flight.paperCamera, Self.near(flight.camera(at: time), overview) else {
                return paperFollow.find(nil)
            }
            let points = paper.spots.compactMap { linePoint($0.leg, along: $0.along, camera: own, now: now).map(inWindow) }
            return paperFollow.find(points.count == paper.spots.count ? paper.placed(points) : nil)
        }
        guard let paper = flight.paperRoute, let overview = flight.paperCamera, let shown = shownCamera, Self.near(shown, overview),
              now - movedAt >= Self.paperAfterMove, isDrawnForView else {
            paperFollow.find(nil)
            return
        }
        paperFollow.find(place(paper, camera: shown, now: now))
    }

    private func place(_ route: FilmPaperRoute, camera: FilmCamera, now: Double) -> FilmPaperRoute? {
        var lifts: [Int: [FilmLight.Lift]] = [:]
        var points: [FilmPaperRoute.Point] = []
        points.reserveCapacity(route.spots.count)
        for at in route.spots {
            guard flight.route.legs.indices.contains(at.leg), supports.shares.indices.contains(at.leg) else { return nil }
            if flight.route.legs[at.leg].road != nil {
                guard supports.anchorsSettled(at.leg, now: now), let point = linePoint(at.leg, along: at.along, camera: camera, now: now)
                else { return nil }
                points.append(inWindow(point))
                continue
            }
            if lifts[at.leg] == nil {
                guard supports.anchorsSettled(at.leg, now: now) else { return nil }
                let fresh = supports.freshLifts(at.leg, now: now)
                lifts[at.leg] = FilmLight.lifted(fresh, shares: supports.shares[at.leg])
            }
            guard let legLifts = lifts[at.leg] else { return nil }
            let lift = FilmLight.lift(at: at.along, lifts: legLifts, shares: supports.shares[at.leg])
            guard let point = spot(flight.route.legs[at.leg].point(along: at.along), lift: lift, share: at.along, camera: camera) else {
                return nil
            }
            points.append(inWindow(point))
        }
        return route.placed(points)
    }

    private func inWindow(_ point: FilmLightTrace.Point) -> FilmPaperRoute.Point {
        let window = view.convert(CGPoint(x: point.x, y: point.y), to: nil)
        return FilmPaperRoute.Point(x: Double(window.x), y: Double(window.y))
    }
}
