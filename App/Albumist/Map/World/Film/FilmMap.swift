import MapKit
import QuartzCore
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// Apple's 3D satellite map of the trip film (`FilmPlayer`), moved frame by frame as the film says (`FilmFrame`): its
/// camera, the line of each leg (drawn by the map on the ground, up to the film's share of it), the stops' dots and
/// round photos, the pen at the line's end and the house. Nobody else moves it: it takes no touches.
///
/// Apple's logo and legal link stay where the map puts them and are never covered while the map shows (blind
/// check 6, M5): the film darkens the map before a photo reaches them.
@MainActor
final class FilmMap: NSObject {
    let view: MKMapView
    private let flight: TripFlight
    private let pictures: FilmPictures
    /// The line's two polylines per leg (its dark edge under it, then the line), by object.
    private var roles: [ObjectIdentifier: (leg: Int, edge: Bool)] = [:]
    private var renderers: [ObjectIdentifier: MKPolylineRenderer] = [:]
    private var stops: [FilmStopAnnotation] = []
    private let pen = FilmPenAnnotation()
    private var house: FilmHouseAnnotation?
    /// The camera last given to Apple's map: the film's, fine-tuned near the stops (`FilmAim`).
    private var shownCamera: FilmCamera?
    #if DEBUG
    /// How often the camera moved (the Mac proof notes a marker anew after each move).
    private(set) var shownMoves = 0
    #endif
    /// Where Apple's map looks near each stop, as measured under the cover (`FilmPlayback.measureAim`).
    var aim: FilmAim
    private var tips: [Double]
    private var opacities: [Double]
    private var markers: [FilmMarker]
    private var penShown = false
    private var houseOpacity = 0.0
    /// Whether the map has drawn all it shows since it last started to draw (`mapViewDidFinishRenderingMap`).
    private(set) var isDrawn = false
    /// When the camera last moved (the screen's clock), and whether the map began to draw since.
    private var movedAt = 0.0
    private var drawingSinceMove = false
    /// A map that begins no new picture this long after the camera moved has nothing new to draw.
    static let quietAfterMove = 0.5

    init(flight: TripFlight, pictures: FilmPictures, size: CGSize) {
        self.flight = flight
        self.pictures = pictures
        tips = Array(repeating: 0, count: flight.route.legs.count)
        opacities = Array(repeating: 1, count: flight.route.legs.count)
        markers = Array(repeating: FilmMarker(kind: .dot, opacity: 0), count: flight.stops.count)
        aim = FilmAim(stops: flight.stops)
        view = MKMapView(frame: CGRect(origin: .zero, size: size))
        super.init()
        view.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        view.delegate = self
        view.isUserInteractionEnabled = false
        view.showsCompass = false
        view.showsScale = false
        view.showsUserLocation = false
        // VoiceOver hears the film (`FilmStage`), not the map's own elements.
        view.accessibilityElementsHidden = true
        for (index, leg) in flight.route.legs.enumerated() {
            let coordinates = leg.points.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
            for edge in [true, false] {
                let polyline = MKPolyline(coordinates: coordinates, count: coordinates.count)
                roles[ObjectIdentifier(polyline)] = (index, edge)
                view.addOverlay(polyline, level: .aboveLabels)
            }
        }
        stops = flight.stops.indices.map { FilmStopAnnotation(index: $0, coordinate: flight.stops[$0].coordinate) }
        view.addAnnotations(stops)
        if let home = flight.home {
            let house = FilmHouseAnnotation(coordinate: CLLocationCoordinate2D(latitude: home.latitude, longitude: home.longitude))
            self.house = house
            view.addAnnotation(house)
        }
        show(flight.camera(at: flight.start))
    }

    // MARK: Each frame

    /// Shows `frame` on the map; only what changed.
    func show(_ frame: FilmFrame) {
        show(frame.camera)
        for index in tips.indices where index < frame.lineTips.count {
            let tip = frame.lineTips[index], opacity = frame.lineOpacities[index]
            guard tip != tips[index] || opacity != opacities[index] else { continue }
            tips[index] = tip
            opacities[index] = opacity
            let share = flight.route.legs[index].drawnShare(along: tip)
            for (id, role) in roles where role.leg == index {
                guard let renderer = renderers[id] else { continue }
                renderer.strokeEnd = CGFloat(share)
                renderer.alpha = CGFloat(opacity)
                renderer.setNeedsDisplay()
            }
        }
        for (index, marker) in frame.markers.enumerated() where index < markers.count && marker != markers[index] {
            markers[index] = marker
            (view.view(for: stops[index]) as? FilmStopView)?.show(marker, photo: pictures.round[index])
        }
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
        if let house, frame.house != houseOpacity {
            houseOpacity = frame.house
            view.view(for: house)?.alpha = CGFloat(frame.house)
        }
    }

    /// Moves the camera (the film's, as Apple's map is to take it: `FilmAim`), unless it stands where it is: a camera
    /// set again and again would keep the map from ever saying it has drawn everything (`isDrawn`).
    private func show(_ film: FilmCamera) {
        let camera = aim.apple(film)
        if let shown = shownCamera, Self.same(shown, camera) { return }
        shownCamera = camera
        #if DEBUG
        shownMoves += 1
        #endif
        let center = CLLocationCoordinate2D(latitude: camera.center.latitude, longitude: camera.center.longitude)
        view.setCamera(MKMapCamera(lookingAtCenter: center, fromDistance: camera.distance, pitch: CGFloat(camera.pitch),
                                   heading: camera.heading), animated: false)
        movedAt = CACurrentMediaTime()
        drawingSinceMove = false
    }

    /// Whether the map has drawn everything of the camera it was given last (`FilmPlayback`): it began to draw after
    /// the camera moved and finished all of it, or began nothing new for `quietAfterMove`. Right after a move the map
    /// may still report the picture before.
    var isDrawnForView: Bool {
        isDrawn && (drawingSinceMove || CACurrentMediaTime() - movedAt > Self.quietAfterMove)
    }

    static func same(_ a: FilmCamera, _ b: FilmCamera) -> Bool {
        abs(a.center.latitude - b.center.latitude) < 1e-9 && abs(a.center.longitude - b.center.longitude) < 1e-9
            && abs(a.distance - b.distance) < 1e-3 && abs(a.pitch - b.pitch) < 1e-6 && abs(a.heading - b.heading) < 1e-6
    }

    /// Where the map draws stop `index` now, in the map's points: the middle of its marker, so the photo grows out of
    /// exactly where the line ends (the map lifts it onto the mountain; a point worked out from the coordinate alone
    /// would lie in the valley under it).
    func point(ofStop index: Int) -> CGPoint? {
        guard stops.indices.contains(index) else { return nil }
        if let marker = view.view(for: stops[index]), marker.superview != nil {
            return view.convert(marker.center, from: marker.superview)
        }
        let point = view.convert(stops[index].coordinate, toPointTo: view)
        return point.x.isFinite && point.y.isFinite ? point : nil
    }

    /// How far below the point the camera looks at the map draws stop `index`'s marker, in points (`FilmAim`); nil
    /// without a marker on the map.
    func below(ofStop index: Int) -> Double? {
        guard let shownCamera, stops.indices.contains(index), let marker = view.view(for: stops[index]), marker.superview != nil else {
            return nil
        }
        let point = view.convert(marker.center, from: marker.superview)
        let center = CLLocationCoordinate2D(latitude: shownCamera.center.latitude, longitude: shownCamera.center.longitude)
        let middle = view.convert(center, toPointTo: view)
        guard point.y.isFinite, middle.y.isFinite else { return nil }
        return Double(point.y - middle.y)
    }

    #if DEBUG
    /// Where MapKit puts stop `index` on the screen by its coordinate alone, not its marker (the Mac proof compares it
    /// with `point(ofStop:)`).
    func groundPoint(ofStop index: Int) -> CGPoint? {
        guard stops.indices.contains(index) else { return nil }
        let point = view.convert(stops[index].coordinate, toPointTo: view)
        return point.x.isFinite && point.y.isFinite ? point : nil
    }

    /// The frames of Apple's logo and legal link in the map (the Mac proof checks that nothing covers them).
    func logoFrames() -> String {
        var found: [String] = []
        func walk(_ view: UIView) {
            let name = String(describing: type(of: view))
            if name.localizedCaseInsensitiveContains("logo") || name.localizedCaseInsensitiveContains("attribution")
                || name.localizedCaseInsensitiveContains("legal") {
                let frame = view.convert(view.bounds, to: self.view)
                found.append("\(name)=\(Int(frame.minX)),\(Int(frame.minY)),\(Int(frame.width))x\(Int(frame.height)) hidden=\(view.isHidden)")
            }
            view.subviews.forEach(walk)
        }
        walk(view)
        return found.isEmpty ? "none" : found.joined(separator: " ")
    }
    #endif

    /// The round photo of a stop came (`FilmPictures`): its marker shows it from now on.
    func photoArrived(_ index: Int) {
        guard stops.indices.contains(index) else { return }
        (view.view(for: stops[index]) as? FilmStopView)?.show(markers[index], photo: pictures.round[index])
    }

    func end() {
        view.delegate = nil
        view.removeOverlays(view.overlays)
        view.removeAnnotations(view.annotations)
    }
}

extension FilmMap: @preconcurrency MKMapViewDelegate {
    func mapView(_ mapView: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
        guard let polyline = overlay as? MKPolyline, let role = roles[ObjectIdentifier(polyline)] else {
            return MKOverlayRenderer(overlay: overlay)
        }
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

    func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
        switch annotation {
        case let stop as FilmStopAnnotation:
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: FilmStopView.reuse) as? FilmStopView
                ?? FilmStopView(annotation: stop, reuseIdentifier: FilmStopView.reuse)
            view.annotation = stop
            view.show(markers[stop.index], photo: pictures.round[stop.index])
            return view
        case is FilmPenAnnotation:
            return mapView.dequeueReusableAnnotationView(withIdentifier: FilmPenView.reuse)
                ?? FilmPenView(annotation: annotation, reuseIdentifier: FilmPenView.reuse)
        case is FilmHouseAnnotation:
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: FilmHouseView.reuse)
                ?? FilmHouseView(annotation: annotation, reuseIdentifier: FilmHouseView.reuse)
            view.alpha = CGFloat(houseOpacity)
            return view
        default:
            return nil
        }
    }

    func mapViewWillStartRenderingMap(_ mapView: MKMapView) {
        isDrawn = false
        drawingSinceMove = true
    }

    func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered: Bool) {
        isDrawn = fullyRendered
    }
}

// MARK: - Markers

/// The film's colours (the second film, "Viel besser", 2.12.2026): a warm line and warm white type over the photos.
@MainActor
enum FilmStyle {
    static let warmLine = UIColor(red: 1.0, green: 0.80, blue: 0.52, alpha: 1)
    static let warm = Color(red: 1.0, green: 0.80, blue: 0.52)
    static let warmWhite = Color(red: 1.0, green: 0.95, blue: 0.88)
    static let warmWhiteLine = UIColor(red: 1.0, green: 0.95, blue: 0.88, alpha: 1)
    /// Under the map while it draws its first picture.
    static let cover = Color(white: 0.07)
    /// The title card and the closing titles grow with the text up to this size: both still fit under the film's buttons
    /// on the smallest iPhone (second check 2.12.2026, N1: at the second size the closing titles were taller than it).
    static let largestType = DynamicTypeSize.accessibility1
    /// How far the film's buttons reach down, at most (`FilmControls`: 8 pt, then 44 pt grown to about 60): words below.
    static let controlsClearance: CGFloat = 72
}

final class FilmStopAnnotation: NSObject, MKAnnotation {
    let index: Int
    let coordinate: CLLocationCoordinate2D

    init(index: Int, coordinate: GeoCoordinate) {
        self.index = index
        self.coordinate = CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }
}

final class FilmPenAnnotation: NSObject, MKAnnotation {
    @objc dynamic var coordinate = CLLocationCoordinate2D()
}

final class FilmHouseAnnotation: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D

    init(coordinate: CLLocationCoordinate2D) {
        self.coordinate = coordinate
    }
}

/// A stop on the map: a small warm dot before its visit, its photo small and round after it.
final class FilmStopView: MKAnnotationView {
    static let reuse = "film.stop"
    private let dot = UIView()
    private let photo = UIImageView()

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        let side = FilmPictures.roundSide
        frame = CGRect(x: 0, y: 0, width: side, height: side)
        displayPriority = .required
        collisionMode = .none
        canShowCallout = false
        isEnabled = false
        dot.frame = CGRect(x: (side - 12) / 2, y: (side - 12) / 2, width: 12, height: 12)
        dot.backgroundColor = FilmStyle.warmLine
        dot.layer.cornerRadius = 6
        dot.layer.borderWidth = 2
        dot.layer.borderColor = FilmStyle.warmWhiteLine.cgColor
        photo.frame = bounds
        photo.contentMode = .scaleAspectFill
        photo.clipsToBounds = true
        photo.layer.cornerRadius = side / 2
        photo.layer.borderWidth = 2
        photo.layer.borderColor = FilmStyle.warmWhiteLine.cgColor
        photo.backgroundColor = UIColor(white: 0.2, alpha: 1)
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.4
        layer.shadowRadius = 3
        layer.shadowOffset = CGSize(width: 0, height: 1)
        addSubview(dot)
        addSubview(photo)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ marker: FilmMarker, photo image: UIImage?) {
        dot.isHidden = marker.kind != .dot
        photo.isHidden = marker.kind != .photo
        photo.image = image
        alpha = CGFloat(marker.opacity)
    }
}

/// The end of the line while it grows: a small warm light.
final class FilmPenView: MKAnnotationView {
    static let reuse = "film.pen"

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 10, height: 10)
        displayPriority = .required
        collisionMode = .none
        canShowCallout = false
        isEnabled = false
        backgroundColor = FilmStyle.warmWhiteLine
        layer.cornerRadius = 5
        layer.shadowColor = FilmStyle.warmLine.cgColor
        layer.shadowOpacity = 0.9
        layer.shadowRadius = 6
        layer.shadowOffset = .zero
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}

/// Home, where the film starts and ends: only in views 300 to 3,000 km wide (`MapHome.showsHouse`).
final class FilmHouseView: MKAnnotationView {
    static let reuse = "film.house"

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 22, height: 22)
        displayPriority = .required
        collisionMode = .none
        canShowCallout = false
        isEnabled = false
        backgroundColor = FilmStyle.warmWhiteLine
        layer.cornerRadius = 11
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.4
        layer.shadowRadius = 3
        layer.shadowOffset = CGSize(width: 0, height: 1)
        let symbol = UIImageView(image: UIImage(systemName: "house.fill",
                                                withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)))
        symbol.tintColor = UIColor.black.withAlphaComponent(0.8)
        symbol.contentMode = .center
        symbol.frame = bounds
        addSubview(symbol)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}
