import MapKit
import QuartzCore
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// Apple's 3D satellite map of the trip film (`FilmPlayer`), moved frame by frame as the film says (`FilmFrame`): its
/// camera, the stops' dots and round photos and the house. The line of each leg is a layer of its own over the map
/// (`light`, Fable's idea 1 „Lichtlinie über der Karte“), laid on the map's ground through invisible markers along the
/// way (`FilmLightSupports`). Nobody else moves the map: it takes no touches.
///
/// Apple's logo and legal link stay where the map puts them and are never covered while the map shows (blind
/// check 6, M5): the film darkens the map before a photo reaches them.
///
/// An invisible marker stands every frame on the point the film's camera looks at (`focus`): the map lifts it onto its
/// ground, and where it draws it tells how far Apple aims above or below that ground (`focusBelow`, `FilmFollow`).
@MainActor
final class FilmMap: NSObject {
    let view: MKMapView
    let flight: TripFlight
    let pictures: FilmPictures
    /// The light line over the map, and the markers along the way that lay it on the map's ground.
    let light = FilmLightView(frame: .zero)
    let supports: FilmLightSupports
    private(set) var stops: [FilmStopAnnotation] = []
    /// The point the film's camera looks at, on the map's ground (`focusBelow`).
    private let focus = FilmFocusAnnotation()
    private var house: FilmHouseAnnotation?
    /// The camera last given to Apple's map: the film's, moved where Apple aims above or below its ground (`FilmAim`,
    /// `FilmFollow`).
    private var shownCamera: FilmCamera?
    #if DEBUG
    /// How often the camera moved (the Mac proof notes a marker anew after each move).
    private(set) var shownMoves = 0
    #endif
    private(set) var markers: [FilmMarker]
    /// Fable's version 2, its finale: how far each stop's photo has gone from its stem into the row above the closing
    /// titles (`FilmFrame.lineup`; none in every other film).
    private(set) var leaving: [Double] = []
    private(set) var houseOpacity = 0.0
    /// Frames since the start: Apple's logo and legal link are looked up anew every half second (`keepClear`).
    private var frames = 0
    #if DEBUG
    /// The Mac proof's numbers of the light line (`FilmPlayer`): frames a growing leg's end was on the screen, and of
    /// those without a line; the markers read and the milliseconds the line took, last frame and at most.
    var lightNotes = (growing: 0, missing: 0, underMarker: 0, read: 0, points: 0, milliseconds: 0.0, slowest: 0.0)
    var lightHead: CGPoint?
    /// The Mac proof's comparison with Apple's drawn map (Fable, Schritt 8, point 7): set before the film starts.
    static var drawnForProof = false
    var largestLiftStep: Double { supports.largestStep }
    var misreadLifts: Int { supports.misread }
    #endif
    /// Whether the map is Apple's light drawn map (Fable's version 2 „Reisemagazin“): words over it are dark.
    var isLight: Bool { view.overrideUserInterfaceStyle == .light }
    /// Fable's version 2 („die Linie nimmt den Farbton des nächsten Fotos an“): the line's glow in the tone of the photos
    /// it goes between (`TripFlight.lineTone`), set where the film is worked out (`FilmRequest.lineTones`).
    var tonesLine = false
    /// Whether the map has drawn all it shows since it last started to draw (`mapViewDidFinishRenderingMap`).
    private(set) var isDrawn = false
    /// Beginning A's route on the paper where this map draws it under the paper's camera (`FilmPaperRoute.placed`), in
    /// the window's points: nil until the map has shown that camera a moment, then where it draws it now (`placePaper`).
    var paperRoute: FilmPaperRoute? { paperFollow.route }
    /// Where the frames found it, which two in a row must agree on (`FilmPaperFollow`, tested on Linux).
    private var paperFollow = FilmPaperFollow()
    /// The paper's route counts once the map has had the paper's camera this long (seconds).
    static let paperAfterMove = 0.1
    /// Whether the map is loading its data (from `mapViewWillStartLoadingMap` until it finished or failed), and how
    /// often loading failed: for the diagnostic report (`FilmMeasurement`), what may show grey on the iPhone.
    private(set) var isLoading = false
    private(set) var loadFailures = 0
    /// When the camera last moved (the screen's clock), and whether the map began to draw since.
    private var movedAt = 0.0
    private var drawingSinceMove = false
    /// A map that begins no new picture this long after the camera moved has nothing new to draw.
    static let quietAfterMove = 0.5

    /// `supports`: per leg, the shares of the way the markers stand at (`TripFlight.lightSupports`, worked out with the
    /// film, off the main thread).
    init(flight: TripFlight, supports: [[Double]], pictures: FilmPictures, size: CGSize) {
        self.flight = flight
        self.pictures = pictures
        self.supports = FilmLightSupports(flight: flight, shares: supports)
        markers = Array(repeating: FilmMarker(kind: .dot, opacity: 0), count: flight.stops.count)
        view = MKMapView(frame: CGRect(origin: .zero, size: size))
        light.frame = CGRect(origin: .zero, size: size)
        super.init()
        view.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        #if DEBUG
        if Self.drawnForProof {
            // Apple's drawn map, muted and light, without places of interest (Fable's version 2 „Reisemagazin“: „die
            // hellere: Apples gezeichnete Karte in gedämpfter Darstellung“); the film itself is dark.
            let drawn = MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .muted)
            drawn.pointOfInterestFilter = .excludingAll
            view.preferredConfiguration = drawn
            view.overrideUserInterfaceStyle = .light
            // The combined film: a warm dark core, darker still with Increase Contrast.
            if flight.combined { light.darkCore = UIAccessibility.isDarkerSystemColorsEnabled ? FilmStyle.darkCoreIncreased : FilmStyle.darkCore }
        }
        #endif
        view.delegate = self
        view.isUserInteractionEnabled = false
        view.showsCompass = false
        view.showsScale = false
        view.showsUserLocation = false
        // VoiceOver hears the film (`FilmStage`), not the map's own elements.
        view.accessibilityElementsHidden = true
        // All markers along the way from the start: the map lifts a marker onto its ground only a while after it
        // draws it (Fable: „Die Stützmarken müssen also vor dem Flug gesetzt sein, sonst zuckt die Linie“).
        view.addAnnotations(self.supports.annotations.flatMap { $0 })
        stops = flight.stops.indices.map { FilmStopAnnotation(index: $0, coordinate: flight.stops[$0].coordinate) }
        view.addAnnotations(stops)
        if let home = flight.home {
            let house = FilmHouseAnnotation(coordinate: CLLocationCoordinate2D(latitude: home.latitude, longitude: home.longitude))
            self.house = house
            view.addAnnotation(house)
        }
        let start = flight.camera(at: flight.start)
        focus.coordinate = CLLocationCoordinate2D(latitude: start.center.latitude, longitude: start.center.longitude)
        view.addAnnotation(focus)
        show(start)
    }

    // MARK: Each frame

    /// Shows `frame` on the map, through `camera` (the frame's, as Apple's map is to take it: `FilmPlayback.appleCamera`);
    /// only what changed. `time`: the film's time of the frame.
    func show(_ frame: FilmFrame, camera: FilmCamera, time: Double) {
        // The markers along the drawn legs and the next one, as the map draws them under the camera it had so far.
        let now = CACurrentMediaTime()
        let next = frame.lineTips.firstIndex { $0 < 1 } ?? frame.lineTips.count - 1
        if next >= 0 { supports.read(legs: Array(0...next), in: view, now: now) }
        // Fable's beginning A: „Die Linie bleibt stehen und liegt genau auf der Karte“. The paper draws the route where
        // this map draws its own line under the paper's camera, which it has from the film's first picture on: measured
        // under the camera it has now, before it moves, and again while the paper shows (Mac run 47196972110: placed
        // at the first picture, the map drew its places 6 to 11 points off that by the time the paper began to go).
        if frame.opening != nil { placePaper(now: now) }
        show(camera)
        let center = frame.camera.center
        focus.coordinate = CLLocationCoordinate2D(latitude: center.latitude, longitude: center.longitude)
        let leftBefore = stops.indices.map { isAway($0) }
        leaving = frame.lineup
        for (index, marker) in frame.markers.enumerated() where index < markers.count
            && (marker != markers[index] || isAway(index) != leftBefore[index]) {
            markers[index] = marker
            showStop(index)
        }
        if let house, frame.house != houseOpacity {
            houseOpacity = frame.house
            view.view(for: house)?.alpha = CGFloat(frame.house)
        }
        if frames % 30 == 0 { light.keepClear(of: attributionFrames().map { light.convert($0, from: view) }) }
        frames += 1
        showLight(frame, camera: camera, time: time, now: now)
    }

    /// Moves the camera, unless it stands where it is: a camera set again and again would keep the map from ever saying
    /// it has drawn everything (`isDrawn`).
    private func show(_ camera: FilmCamera) {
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

    /// The same view within what a picture can show (a thousandth of the distance; Apple's map rounds what it is given).
    private static func near(_ a: FilmCamera, _ b: FilmCamera) -> Bool {
        abs(a.center.latitude - b.center.latitude) < 1e-6 && abs(a.center.longitude - b.center.longitude) < 1e-6
            && abs(a.distance - b.distance) <= 1e-3 * max(b.distance, 1) && abs(a.pitch - b.pitch) < 0.01
            && abs(FilmCamera.turn(from: a.heading, to: b.heading)) < 0.01
    }

    /// Places beginning A's route where this map draws it (`paperRoute`), once the map has shown the paper's camera
    /// `paperAfterMove`, drawn all of it, and the frame before found the same, and anew whenever two frames in a row find
    /// it elsewhere (`FilmPaperFollow`; the paper glides there, `FilmPaperGlide`). Where the map draws a coordinate is not
    /// where it says it does (`MKMapView.convert`): its markers stood 6 points lower in Tuscany and 25 points off at
    /// Copenhagen (Mac run 47172980121, FILM_OPENING), on its ground; its own line goes through them (`spot`), and so does
    /// the paper's. Only from a drawn picture and markers that stood `FilmLight.settle`, as the map's own line reads them:
    /// placed from the first picture, before the map had lifted its markers, the line moved 6.7 points as the light drew it
    /// (Mac run 47211920293); the film starts once the line has its place (`FilmTimeline.longestReady`).
    private func placePaper(now: Double) {
        guard let paper = flight.paperRoute, let overview = flight.paperCamera, let shown = shownCamera, Self.near(shown, overview),
              now - movedAt >= Self.paperAfterMove, isDrawnForView else {
            paperFollow.find(nil)
            return
        }
        paperFollow.find(place(paper, camera: shown, now: now))
    }

    /// `route` where this map draws its line under `camera` (the one it has now), in the window's points (the paper
    /// covers the window): each place's lift drawn out between the markers along its leg, read at `now` as for the map's
    /// own line (`showLight`, `spot`). Nil until every marker of the route stood `FilmLight.settle` and was read.
    private func place(_ route: FilmPaperRoute, camera: FilmCamera, now: Double) -> FilmPaperRoute? {
        var lifts: [Int: [FilmLight.Lift]] = [:]
        var points: [FilmPaperRoute.Point] = []
        points.reserveCapacity(route.spots.count)
        for at in route.spots {
            guard flight.route.legs.indices.contains(at.leg), supports.shares.indices.contains(at.leg) else { return nil }
            if lifts[at.leg] == nil {
                let fresh = supports.freshLifts(at.leg, now: now)
                guard !fresh.isEmpty, fresh.allSatisfy({ $0 != nil }) else { return nil }
                lifts[at.leg] = FilmLight.lifted(fresh, shares: supports.shares[at.leg])
            }
            guard let legLifts = lifts[at.leg] else { return nil }
            let lift = FilmLight.lift(at: at.along, lifts: legLifts, shares: supports.shares[at.leg])
            guard let point = spot(flight.route.legs[at.leg].point(along: at.along), lift: lift, share: at.along, camera: camera) else {
                return nil
            }
            let window = view.convert(CGPoint(x: point.x, y: point.y), to: nil)
            points.append(FilmPaperRoute.Point(x: Double(window.x), y: Double(window.y)))
        }
        return route.placed(points)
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

    /// How far below the point Apple's camera looks at the map draws the point the film's camera looks at, in points
    /// (`FilmFollow`): the invisible marker on it, lifted onto the map's ground; nil while the map shows none.
    func focusBelow() -> Double? {
        guard let shownCamera, let marker = view.view(for: focus), marker.superview != nil else { return nil }
        let point = view.convert(marker.center, from: marker.superview)
        let center = CLLocationCoordinate2D(latitude: shownCamera.center.latitude, longitude: shownCamera.center.longitude)
        let middle = view.convert(center, toPointTo: view)
        guard point.y.isFinite, middle.y.isFinite, view.bounds.contains(point) else { return nil }
        return Double(point.y - middle.y)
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
        showStop(index)
    }

    /// Stop `index`'s marker as it is now: its photo standing on its stem at the end, gone from it once it left for the
    /// row above the closing titles (Fable's version 2, `leaving`).
    private func showStop(_ index: Int) {
        let stem = flight.lineupFades && leaving.indices.contains(index) ? TripFlight.fadeLook(leaving[index]).stem : 0
        (view.view(for: stops[index]) as? FilmStopView)?.show(markers[index], photo: pictures.round[index],
                                                              standing: flight.standing(index, lift: markers[index].lift), away: isAway(index),
                                                              stemShows: stem)
    }

    /// Whether stop `index`'s photo has left its stem (`FilmFrame.lineup`).
    func isAway(_ index: Int) -> Bool { leaving.indices.contains(index) && leaving[index] > 0 }

    /// Where stop `index`'s photo stands on the screen (the map's points, the screen's): its middle and side; nil while
    /// the map has no view for it.
    func standingPhoto(_ index: Int) -> FilmStand? {
        guard stops.indices.contains(index), let marker = view.view(for: stops[index]) as? FilmStopView, marker.superview != nil else {
            return nil
        }
        let frame = view.convert(marker.photoFrame, from: marker)
        return FilmStand(side: Double(frame.width), x: Double(frame.midX), y: Double(frame.midY), lean: 0)
    }

    func end() {
        view.delegate = nil
        view.removeOverlays(view.overlays)
        view.removeAnnotations(view.annotations)
    }
}

extension FilmMap: @preconcurrency MKMapViewDelegate {
    func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
        switch annotation {
        case let stop as FilmStopAnnotation:
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: FilmStopView.reuse) as? FilmStopView
                ?? FilmStopView(annotation: stop, reuseIdentifier: FilmStopView.reuse)
            view.annotation = stop
            view.show(markers[stop.index], photo: pictures.round[stop.index],
                      standing: flight.standing(stop.index, lift: markers[stop.index].lift), away: isAway(stop.index))
            return view
        case is FilmSupportAnnotation:
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: FilmSupportView.reuse)
                ?? FilmSupportView(annotation: annotation, reuseIdentifier: FilmSupportView.reuse)
            view.annotation = annotation
            return view
        case is FilmHouseAnnotation:
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: FilmHouseView.reuse)
                ?? FilmHouseView(annotation: annotation, reuseIdentifier: FilmHouseView.reuse)
            view.alpha = CGFloat(houseOpacity)
            return view
        case is FilmFocusAnnotation:
            return mapView.dequeueReusableAnnotationView(withIdentifier: FilmFocusView.reuse)
                ?? FilmFocusView(annotation: annotation, reuseIdentifier: FilmFocusView.reuse)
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

    func mapViewWillStartLoadingMap(_ mapView: MKMapView) {
        isLoading = true
    }

    func mapViewDidFinishLoadingMap(_ mapView: MKMapView) {
        isLoading = false
    }

    func mapViewDidFailLoadingMap(_ mapView: MKMapView, withError error: any Error) {
        isLoading = false
        loadFailures += 1
    }
}
