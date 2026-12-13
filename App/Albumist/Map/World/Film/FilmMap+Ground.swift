import MapKit
import QuartzCore
import UIKit
import AlbumistCore
import AlbumistMap

/// Today's line (E30-42: exactly main's): each leg's line drawn by the map itself on its ground, up to the film's share
/// of it, as two polylines (a dark edge under the warm line), and the pen at its end while a leg grows. The new film
/// draws its light line over the map instead (`FilmLightView`, `FilmMap.light`).
@MainActor
final class FilmGroundLine {
    private let flight: TripFlight
    /// The line's two polylines per leg (its dark edge under it, then the line), by object.
    private var roles: [ObjectIdentifier: (leg: Int, edge: Bool)] = [:]
    private var renderers: [ObjectIdentifier: MKPolylineRenderer] = [:]
    private var tips: [Double]
    private var opacities: [Double]
    private let pen = FilmPenAnnotation()
    private var penShown = false

    init(flight: TripFlight) {
        self.flight = flight
        tips = Array(repeating: 0, count: flight.route.legs.count)
        opacities = Array(repeating: 1, count: flight.route.legs.count)
    }

    /// Each leg's two polylines on `view`, above its labels.
    func add(to view: MKMapView) {
        for (index, leg) in flight.route.legs.enumerated() {
            let coordinates = leg.points.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
            for edge in [true, false] {
                let polyline = MKPolyline(coordinates: coordinates, count: coordinates.count)
                roles[ObjectIdentifier(polyline)] = (index, edge)
                view.addOverlay(polyline, level: .aboveLabels)
            }
        }
    }

    /// Each leg's line as `frame` says: only what changed.
    func showLine(_ frame: FilmFrame) {
        for index in tips.indices where index < frame.lineTips.count {
            let tip = frame.lineTips[index], opacity = frame.lineOpacities[index]
            guard tip != tips[index] || opacity != opacities[index] else { continue }
            let leg = flight.route.legs[index]
            // Only the piece the line grew by is drawn again (blind check of the fifth recording, M2: drawn again whole
            // each frame, MapKit's line fell up to 0.7 s behind the pen); a fade changes all of it.
            let changed = opacity == opacities[index] ? Self.grown(leg, from: tips[index], to: tip, distance: frame.camera.distance) : nil
            tips[index] = tip
            opacities[index] = opacity
            let share = leg.drawnShare(along: tip)
            for (id, role) in roles where role.leg == index {
                guard let renderer = renderers[id] else { continue }
                renderer.strokeEnd = CGFloat(share)
                renderer.alpha = CGFloat(opacity)
                if let changed { renderer.setNeedsDisplay(changed) } else { renderer.setNeedsDisplay() }
            }
        }
    }

    /// The pen at the line's end while a leg grows (`FilmFrame.pen`), on `view`.
    func showPen(_ frame: FilmFrame, on view: MKMapView) {
        if let point = frame.pen {
            pen.coordinate = CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
            if !penShown {
                penShown = true
                view.addAnnotation(pen)
            }
        } else if penShown {
            penShown = false
            view.removeAnnotation(pen)
        }
    }

    /// The renderer of one of the line's polylines; nil for any other overlay.
    func renderer(for overlay: any MKOverlay) -> MKOverlayRenderer? {
        guard let polyline = overlay as? MKPolyline, let role = roles[ObjectIdentifier(polyline)] else { return nil }
        let renderer = MKPolylineRenderer(polyline: polyline)
        renderer.lineCap = .round
        renderer.lineJoin = .round
        if role.edge {
            // A dark edge under the line: it stays visible over snow, sand and clouds.
            renderer.strokeColor = UIColor.black.withAlphaComponent(0.35)
            renderer.lineWidth = 7
        } else {
            renderer.strokeColor = FilmStyle.warmLine
            renderer.lineWidth = 4
        }
        renderer.strokeEnd = CGFloat(flight.route.legs[role.leg].drawnShare(along: tips[role.leg]))
        renderer.alpha = CGFloat(opacities[role.leg])
        renderers[ObjectIdentifier(polyline)] = renderer
        return renderer
    }

    /// The part of the map where `leg`'s line changes as its end moves from `from` to `to` (shares of the way), with room
    /// for the line's width and round end seen from `distance` metres. Worked out from the same points as the line, with
    /// their longitudes beyond 180° across the date line (`FilmRoute.Leg.stretch`): it lies where the line lies. Nil
    /// where that would span half the flat map: the whole line is drawn again.
    static func grown(_ leg: FilmRoute.Leg, from: Double, to: Double, distance: Double) -> MKMapRect? {
        let points = leg.stretch(from: from, to: to)
        var low = (x: Double.infinity, y: Double.infinity), high = (x: -Double.infinity, y: -Double.infinity)
        for point in points {
            let mapPoint = MKMapPoint(CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude))
            low = (min(low.x, mapPoint.x), min(low.y, mapPoint.y))
            high = (max(high.x, mapPoint.x), max(high.y, mapPoint.y))
        }
        guard high.x >= low.x, high.y >= low.y, high.x - low.x < MKMapRect.world.size.width / 2 else { return nil }
        // The line is 7 points wide with its edge; the camera sees about half its distance from the top of the screen
        // to the bottom: 3 % of the distance is far more than the line's width anywhere on the screen.
        let margin = max(0.03 * distance, 30) * MKMapPointsPerMeterAtLatitude(points[0].latitude)
        return MKMapRect(x: low.x - margin, y: low.y - margin, width: high.x - low.x + 2 * margin, height: high.y - low.y + 2 * margin)
    }
}
