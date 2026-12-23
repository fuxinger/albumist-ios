import MapKit
import QuartzCore
import UIKit
import AlbumistCore
import AlbumistMap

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

/// Two-tier support markers along every leg (`TripFlight.lightSupports`, `A9`):
/// - Coarse anchors (`anchorIndices`: endpoints, `vias`, and ~8 evenly spaced points per leg) stay mounted on the map from
///   the start so overview paper placement (`placePaper`) and the finale light run always have settled terrain lifts.
/// - Dense close-up markers are mounted in a sliding window `(activeLeg - 1)...(activeLeg + 2)` ahead of the camera and
///   removed behind it, cutting simultaneous `MKAnnotationView` count by ~70 % on 30-stop trips.
@MainActor
final class FilmLightSupports {
    static let denseBehind = 1
    static let denseAhead = 2

    let shares: [[Double]]
    let annotations: [[FilmSupportAnnotation]]
    let anchorIndices: [Set<Int>]
    private(set) var denseLegsMounted: Set<Int> = []
    private var mountedIndices: [[Int]]
    private var since: [[Double?]]
    private var lifts: [[FilmLight.Lift?]]
    private var readAt: [[Double]]
    #if DEBUG
    private(set) var largestStep = 0.0
    private(set) var misread = 0
    #endif

    init(flight: TripFlight, shares: [[Double]]) {
        self.shares = shares
        annotations = shares.indices.map { leg in
            shares[leg].indices.map { index in
                FilmSupportAnnotation(leg: leg, index: index, coordinate: flight.route.legs[leg].point(along: shares[leg][index]))
            }
        }
        anchorIndices = shares.indices.map { leg in
            let vias = flight.route.legs.indices.contains(leg) ? flight.route.legs[leg].viaShares : []
            return FilmLight.anchorIndices(shares: shares[leg], viaShares: vias)
        }
        mountedIndices = anchorIndices.map { $0.sorted() }
        since = shares.map { Array(repeating: nil, count: $0.count) }
        lifts = shares.map { Array(repeating: nil, count: $0.count) }
        readAt = shares.map { Array(repeating: -.infinity, count: $0.count) }
    }

    static func denseWindow(activeLeg: Int, legCount: Int) -> Set<Int> {
        guard legCount > 0 else { return [] }
        let clamped = min(max(activeLeg, 0), legCount - 1)
        let low = max(clamped - denseBehind, 0)
        let high = min(clamped + denseAhead, legCount - 1)
        return Set(low...high)
    }

    func installInitial(on map: MKMapView) {
        let anchors = annotations.indices.flatMap { leg in
            anchorIndices[leg].sorted().map { annotations[leg][$0] }
        }
        if !anchors.isEmpty { map.addAnnotations(anchors) }
        updateWindow(activeLeg: 0, in: map)
    }

    func updateWindow(activeLeg: Int, in map: MKMapView) {
        let wanted = Self.denseWindow(activeLeg: activeLeg, legCount: annotations.count)
        guard wanted != denseLegsMounted else { return }
        let toRemoveLegs = denseLegsMounted.subtracting(wanted)
        let toAddLegs = wanted.subtracting(denseLegsMounted)
        denseLegsMounted = wanted

        var removed: [FilmSupportAnnotation] = []
        for leg in toRemoveLegs {
            let anchors = anchorIndices[leg]
            for index in annotations[leg].indices where !anchors.contains(index) {
                removed.append(annotations[leg][index])
                since[leg][index] = nil
            }
            mountedIndices[leg] = anchors.sorted()
        }
        if !removed.isEmpty { map.removeAnnotations(removed) }

        var added: [FilmSupportAnnotation] = []
        for leg in toAddLegs {
            let anchors = anchorIndices[leg]
            for index in annotations[leg].indices where !anchors.contains(index) {
                added.append(annotations[leg][index])
            }
            mountedIndices[leg] = Array(annotations[leg].indices)
        }
        if !added.isEmpty { map.addAnnotations(added) }
    }

    func read(legs: [Int], in map: MKMapView, now: Double) {
        let size = map.bounds.size
        let reach = map.bounds.insetBy(dx: -size.width * FilmLight.readReach, dy: -size.height * FilmLight.readReach)
        let largest = Double(size.height) * FilmLight.largestLift
        for leg in legs where annotations.indices.contains(leg) {
            for index in mountedIndices[leg] {
                let annotation = annotations[leg][index]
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

    func anchorsSettled(_ leg: Int, now: Double) -> Bool {
        guard anchorIndices.indices.contains(leg), !anchorIndices[leg].isEmpty else { return false }
        return anchorIndices[leg].allSatisfy { readAt[leg][$0] == now && lifts[leg][$0] != nil }
    }

    /// Where the map has the markers of leg `leg` it answered for in this frame, in the order of the way.
    func places(_ leg: Int, now: Double, on map: MKMapView) -> [FilmRoadMarker] {
        freshLifts(leg, now: now).enumerated().compactMap { index, lift in
            guard let lift else { return nil }
            let ground = map.convert(annotations[leg][index].coordinate, toPointTo: map)
            guard ground.x.isFinite, ground.y.isFinite else { return nil }
            return FilmRoadMarker(along: shares[leg][index], x: Double(ground.x) + lift.x, y: Double(ground.y) + lift.y)
        }
    }

    func freshLifts(_ leg: Int, now: Double) -> [FilmLight.Lift?] {
        guard lifts.indices.contains(leg) else { return [] }
        return lifts[leg].indices.map { readAt[leg][$0] == now ? lifts[leg][$0] : nil }
    }
}
