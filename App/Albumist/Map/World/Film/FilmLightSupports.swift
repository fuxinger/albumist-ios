import MapKit
import QuartzCore
import UIKit
import AlbumistCore
import AlbumistMap

/// An invisible marker on a leg's way (`FilmLight`): the map lifts it onto its ground like every marker, and where it
/// draws it tells where the light line lies. Nothing to see, nothing to hear.
final class FilmSupportAnnotation: NSObject, MKAnnotation {
    let leg: Int
    let index: Int
    let coordinate: CLLocationCoordinate2D

    init(leg: Int, index: Int, coordinate: GeoCoordinate) {
        self.leg = leg
        self.index = index
        self.coordinate = CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }
}

final class FilmSupportView: MKAnnotationView {
    static let reuse = "film.support"

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 2, height: 2)
        backgroundColor = .clear
        displayPriority = .required
        collisionMode = .none
        canShowCallout = false
        isEnabled = false
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}

/// The markers along every leg (`TripFlight.lightSupports`), all on the map from the film's start (Fable: „Die
/// Stützmarken müssen also vor dem Flug gesetzt sein, sonst zuckt die Linie“), and what they tell: per marker that stood
/// `FilmLight.settle` on the map, where the map draws it against where its coordinate alone lands (its lift).
@MainActor
final class FilmLightSupports {
    let shares: [[Double]]
    let annotations: [[FilmSupportAnnotation]]
    /// Per marker: since when the map shows it (the screen's clock), its lift and when it was last read.
    private var since: [[Double?]]
    private var lifts: [[FilmLight.Lift?]]
    private var readAt: [[Double]]
    #if DEBUG
    /// The largest step of a lift from one reading to the next (points): a marker the map lifted late.
    private(set) var largestStep = 0.0
    /// Readings left out as misread (a lift over `FilmLight.largestLift`).
    private(set) var misread = 0
    #endif

    init(flight: TripFlight, shares: [[Double]]) {
        self.shares = shares
        annotations = shares.indices.map { leg in
            shares[leg].indices.map { index in
                FilmSupportAnnotation(leg: leg, index: index, coordinate: flight.route.legs[leg].point(along: shares[leg][index]))
            }
        }
        since = shares.map { Array(repeating: nil, count: $0.count) }
        lifts = shares.map { Array(repeating: nil, count: $0.count) }
        readAt = shares.map { Array(repeating: -.infinity, count: $0.count) }
    }

    /// Reads the markers of `legs` as the map draws them now, under the camera it was given last: before the camera
    /// moves again, so that a marker and its coordinate are seen through the same camera.
    func read(legs: [Int], in map: MKMapView, now: Double) {
        // Far off the picture the map's answers mean nothing (`FilmLight.readReach`, `FilmLight.largestLift`).
        let size = map.bounds.size
        let reach = map.bounds.insetBy(dx: -size.width * FilmLight.readReach, dy: -size.height * FilmLight.readReach)
        let largest = Double(size.height) * FilmLight.largestLift
        for leg in legs where annotations.indices.contains(leg) {
            for (index, annotation) in annotations[leg].enumerated() {
                guard let view = map.view(for: annotation), let superview = view.superview else {
                    since[leg][index] = nil
                    continue
                }
                let first = since[leg][index] ?? now
                since[leg][index] = first
                guard now - first >= FilmLight.settle else { continue }
                let point = map.convert(view.center, from: superview)
                let ground = map.convert(annotation.coordinate, toPointTo: map)
                guard point.x.isFinite, point.y.isFinite, ground.x.isFinite, ground.y.isFinite, reach.contains(point), reach.contains(ground)
                else { continue }
                let lift = FilmLight.Lift(x: Double(point.x - ground.x), y: Double(point.y - ground.y))
                guard hypot(lift.x, lift.y) <= largest else {
                    #if DEBUG
                    misread += 1
                    #endif
                    continue
                }
                let elapsed = now - readAt[leg][index]
                if let old = lifts[leg][index], elapsed < 0.25 {
                    // A late lift glides onto the ground instead of jumping.
                    let f = min(elapsed / FilmLight.liftSmoothing, 1)
                    let smoothed = FilmLight.Lift(x: old.x + (lift.x - old.x) * f, y: old.y + (lift.y - old.y) * f)
                    #if DEBUG
                    largestStep = max(largestStep, hypot(smoothed.x - old.x, smoothed.y - old.y))
                    #endif
                    lifts[leg][index] = smoothed
                } else {
                    lifts[leg][index] = lift
                }
                readAt[leg][index] = now
            }
        }
    }

    /// Leg `leg`'s lifts read at `now`; nil for the markers not read then (not on the map, or not settled yet).
    func freshLifts(_ leg: Int, now: Double) -> [FilmLight.Lift?] {
        guard lifts.indices.contains(leg) else { return [] }
        return lifts[leg].indices.map { readAt[leg][$0] == now ? lifts[leg][$0] : nil }
    }
}
