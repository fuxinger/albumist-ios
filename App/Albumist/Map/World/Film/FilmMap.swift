import MapKit
import QuartzCore
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

@MainActor
final class FilmMap: NSObject {
    private static let staggeredStemHeights: [Double] = [20.0, 32.0, 44.0, 26.0]

    let view: MKMapView
    let flight: TripFlight
    let pictures: FilmPictures
    let atmosphere = FilmAtmosphereView(frame: .zero)
    let light = FilmLightView(frame: .zero)
    /// The pictures of the ground for the flights, inside the map's view under its markers (the new film only).
    let flightGround = FilmFlightGroundView(frame: .zero)
    /// The markers on those pictures, and how they lie in this frame; nil while Apple's map shows alone.
    let marks = FilmGroundMarks(frame: .zero)
    var hold: FilmGroundHold?
    /// Whether the film stands on a ground of its own instead of this map (`FilmGroundHold.ground`), which is hidden and rests meanwhile;
    /// and how many degrees that shows from top to bottom, if not as many as Apple's.
    private(set) var isOwn = false
    var field: Double?
    let supports: FilmLightSupports
    /// How high the ground lies along the trip's roads (`readsRelief`), and how each road lies in this frame (`line(_:from:to:)`).
    var relief: FilmReliefMarkers?
    var roads: [Int: FilmRoadPlace] = [:]
    let editorialFinale: FilmEditorialFinale
    private let stemRanks: [Int: Int]
    private let ground: FilmGroundLine?
    private var patches: FilmGroundPatches?
    private(set) var stops: [FilmStopAnnotation] = []
    let focus = FilmFocusAnnotation()
    private(set) var house: FilmHouseAnnotation?
    private(set) var shownCamera: FilmCamera?
    /// When this frame's markers were read (`FilmLightSupports.freshLifts`).
    private(set) var shownAt = 0.0
    #if DEBUG
    private(set) var shownMoves = 0
    #endif
    private(set) var markers: [FilmMarker]
    private(set) var leaving: [Double] = []
    private(set) var houseOpacity = 0.0
    private var lastAttributionBounds: CGRect = .null
    private var lastAttributionInsets: UIEdgeInsets = .zero
    private var attributionResolvedFromSubviews = false
    #if DEBUG
    var lightNotes = (growing: 0, missing: 0, underMarker: 0, read: 0, points: 0, milliseconds: 0.0, slowest: 0.0)
    var lightHead: CGPoint?
    static var drawnForProof = false
    var largestLiftStep: Double { supports.largestStep }
    var misreadLifts: Int { supports.misread }
    #endif
    var isLight: Bool { view.overrideUserInterfaceStyle == .light }
    var tonesLine = false
    var solarTimeline = FilmSolarTimeline(anchors: [])
    private(set) var latchedHues: [Int: Double] = [:]
    var passNormals: [Int: (dx: Double, dy: Double)] = [:]
    var passesAbove: [Int: Bool] = [:]
    private var mapWasShown = false
    private(set) var isDrawn = false
    var paperRoute: FilmPaperRoute? { paperFollow.route }
    private var paperFollow = FilmPaperFollow()
    static let paperAfterMove = 0.1
    private(set) var isLoading = false
    private(set) var loadFailures = 0
    private var movedAt = 0.0
    private var drawingSinceMove = false
    private var ended = false
    var keepMapWarm = false
    static let quietAfterMove = 0.5

    init(flight: TripFlight, supports: [[Double]], pictures: FilmPictures, size: CGSize, mapLook: FilmMapLook = .satellite) {
        self.flight = flight
        self.pictures = pictures
        self.supports = FilmLightSupports(flight: flight, shares: supports)
        let editorial = flight.editorialFinale
        editorialFinale = editorial
        stemRanks = Dictionary(uniqueKeysWithValues: editorial.mapStemStops.sorted().enumerated().map { ($0.element, $0.offset) })
        ground = flight.edition == .today ? FilmGroundLine(flight: flight) : nil
        markers = Array(repeating: FilmMarker(kind: .dot, opacity: 0), count: flight.stops.count)
        view = FilmWarmMapPool.shared.acquire(size: size)
        atmosphere.frame = CGRect(origin: .zero, size: size)
        light.frame = CGRect(origin: .zero, size: size)
        super.init()
        view.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        view.accessibilityIgnoresInvertColors = true
        #if DEBUG
        let drawn = (flight.edition == .journey && mapLook == .drawn) || Self.drawnForProof
        #else
        let drawn = flight.edition == .journey && mapLook == .drawn
        #endif
        light.isSatellite = !drawn
        view.overrideUserInterfaceStyle = drawn ? .light : .unspecified
        if drawn {
            let look = MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .muted)
            look.pointOfInterestFilter = .excludingAll
            view.preferredConfiguration = look
            if flight.combined {
                light.darkCore = UIAccessibility.isDarkerSystemColorsEnabled ? FilmStyle.darkCoreIncreased : FilmStyle.darkCore
            }
        }
        light.winds = flight.route.legs.contains { $0.road != nil }
        view.delegate = self
        view.isUserInteractionEnabled = false
        view.showsCompass = false
        view.showsScale = false
        view.showsUserLocation = false
        view.accessibilityElementsHidden = true
        if let ground {
            ground.add(to: view)
        } else {
            self.supports.installInitial(on: view)
        }
        stops = flight.stops.indices.map { FilmStopAnnotation(index: $0, coordinate: flight.stops[$0].coordinate) }
        view.addAnnotations(stops)
        if let home = flight.home {
            let house = FilmHouseAnnotation(coordinate: CLLocationCoordinate2D(latitude: home.latitude, longitude: home.longitude))
            self.house = house
            view.addAnnotation(house)
        }
        if !drawn { patches = FilmGroundPatches(flight.groundPatches(), on: view) }
        let start = flight.camera(at: flight.start)
        focus.coordinate = CLLocationCoordinate2D(latitude: start.center.latitude, longitude: start.center.longitude)
        view.addAnnotation(focus)
        show(start)
    }

    func show(_ frame: FilmFrame, camera: FilmCamera, time: Double) {
        if let ground { return showToday(frame, camera: camera, ground: ground) }
        let now = CACurrentMediaTime()
        shownAt = now
        let next = frame.lineTips.firstIndex { $0 < 1 } ?? frame.lineTips.count - 1
        if next >= 0, !isOwn {
            supports.updateWindow(activeLeg: next, in: view)
            let readAll = frame.opening != nil || (flight.runTime.map { time >= $0.lowerBound } ?? false)
            supports.read(legs: readAll ? Array(supports.annotations.indices) : Array(0...next), in: view, now: now)
        }
        roads = [:]
        if frame.opening != nil { placePaper(now: now, time: time, on: isOwn ? frame.camera : nil) }
        if !isOwn {
            show(camera)
            let center = frame.camera.center
            focus.coordinate = CLLocationCoordinate2D(latitude: center.latitude, longitude: center.longitude)
        }
        let leftBefore = stops.indices.map { isAway($0) }
        let stemsBefore = stops.indices.map { stemShows($0) }
        leaving = frame.lineup
        for (index, marker) in frame.markers.enumerated() where index < markers.count
            && (marker != markers[index] || isAway(index) != leftBefore[index] || stemShows(index) != stemsBefore[index]) {
            markers[index] = marker
            showStop(index)
        }
        if house != nil, frame.house != houseOpacity {
            houseOpacity = frame.house
            showHouse()
        }
        placeMarks()
        mapWasShown = frame.mapShows
        if !frame.mapShows {
            latchedHues = pictures.hues
        } else if pictures.hues.count > latchedHues.count {
            let activeTone = flight.lineTone(at: time)
            for (stop, hue) in pictures.hues where latchedHues[stop] == nil {
                let inFlightToStop = activeTone?.to == stop && (activeTone?.share ?? 0) >= 0.05
                if !inFlightToStop { latchedHues[stop] = hue }
            }
        }
        if !isOwn {
            updateAttributionIfNeeded()
            patches?.follow(time, distance: camera.distance)
        }
        showLight(frame, camera: camera, time: time, now: now)
    }

    /// The film goes over onto a ground of its own, without Apple's logo to keep clear of, or back onto the map: that takes the film's next
    /// camera and shows its own marks again.
    func standsAlone(_ alone: Bool) {
        guard isOwn != alone else { return }
        isOwn = alone
        view.isHidden = alone
        if alone { return light.keepClear(of: []) }
        (field, shownCamera, lastAttributionBounds) = (nil, nil, .null)
        marks.lie(over: flightGround)
    }

    private func updateAttributionIfNeeded() {
        let needsRefresh = view.bounds != lastAttributionBounds
            || view.safeAreaInsets != lastAttributionInsets
            || (!attributionResolvedFromSubviews && isDrawn)
        guard needsRefresh, view.bounds.width > 0, view.bounds.height > 0 else { return }
        lastAttributionBounds = view.bounds
        lastAttributionInsets = view.safeAreaInsets
        let found = attributionSubframes()
        if !found.isEmpty { attributionResolvedFromSubviews = true }
        light.keepClear(of: attributionFrames(found).map { light.convert($0, from: view) })
    }

    private func showToday(_ frame: FilmFrame, camera: FilmCamera, ground: FilmGroundLine) {
        show(camera)
        let center = frame.camera.center
        focus.coordinate = CLLocationCoordinate2D(latitude: center.latitude, longitude: center.longitude)
        ground.showLine(frame)
        for (index, marker) in frame.markers.enumerated() where index < markers.count && marker != markers[index] {
            markers[index] = marker
            (view.view(for: stops[index]) as? FilmStopView)?.mark.show(marker, photo: pictures.round[index])
        }
        ground.showPen(frame, on: view)
        if let house, frame.house != houseOpacity {
            houseOpacity = frame.house
            view.view(for: house)?.alpha = CGFloat(frame.house)
        }
    }

    private func show(_ camera: FilmCamera) {
        if let shown = shownCamera, Self.same(shown, camera) { return }
        shownCamera = camera
        #if DEBUG
        shownMoves += 1
        #endif
        let center = CLLocationCoordinate2D(latitude: camera.center.latitude, longitude: camera.center.longitude)
        guard CLLocationCoordinate2DIsValid(center), center.latitude.isFinite, center.longitude.isFinite,
              camera.distance.isFinite, camera.distance >= 10, camera.pitch.isFinite, camera.heading.isFinite
        else { return }
        view.setCamera(MKMapCamera(lookingAtCenter: center, fromDistance: camera.distance, pitch: CGFloat(camera.pitch),
                                   heading: camera.heading), animated: false)
        movedAt = CACurrentMediaTime()
        drawingSinceMove = false
    }

    var isDrawnForView: Bool {
        isOwn || isDrawn && (drawingSinceMove || (!isLoading && CACurrentMediaTime() - movedAt > Self.quietAfterMove))
    }

    static func same(_ a: FilmCamera, _ b: FilmCamera) -> Bool {
        abs(a.center.latitude - b.center.latitude) < 1e-9 && abs(a.center.longitude - b.center.longitude) < 1e-9
            && abs(a.distance - b.distance) < 1e-3 && abs(a.pitch - b.pitch) < 1e-6 && abs(a.heading - b.heading) < 1e-6
    }

    private static func near(_ a: FilmCamera, _ b: FilmCamera) -> Bool {
        abs(a.center.latitude - b.center.latitude) < 1e-6 && abs(a.center.longitude - b.center.longitude) < 1e-6
            && abs(a.distance - b.distance) <= 1e-3 * max(b.distance, 1) && abs(a.pitch - b.pitch) < 0.01
            && abs(FilmCamera.turn(from: a.heading, to: b.heading)) < 0.01
    }

    private func placePaper(now: Double, time: Double, on own: FilmCamera?) {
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

    func photoArrived(_ index: Int) {
        guard stops.indices.contains(index) else { return }
        if !mapWasShown, let hue = pictures.hues[index] { latchedHues[index] = hue }
        showStop(index)
    }

    func hasMapStem(_ index: Int) -> Bool {
        !editorialFinale.keepsMapVisible || editorialFinale.mapStemStops.contains(index)
    }

    func standingForMap(_ index: Int, lift: Double) -> FilmStand {
        guard hasMapStem(index) else {
            return FilmStand(side: Double(FilmPictures.roundSide), x: 0, y: 0, lean: 0)
        }
        let base = flight.standing(index, lift: lift)
        guard editorialFinale.keepsMapVisible, lift > 0 else { return base }
        let stemHeight = Self.staggeredStemHeights[(stemRanks[index] ?? 0) % Self.staggeredStemHeights.count]
        let rise = lift * (stemHeight + base.side / 2)
        return FilmStand(side: base.side, x: rise * sin(base.lean), y: -rise * cos(base.lean), lean: base.lean)
    }

    func constellationShare(_ index: Int) -> Double {
        guard editorialFinale.keepsMapVisible, markers.indices.contains(index) else { return 0 }
        if !hasMapStem(index) {
            return min(max(markers[index].lift, 0), 1)
        }
        return isAway(index) ? (1 - stemShows(index)) : 0
    }

    private func showStop(_ index: Int) {
        if let marker = view.view(for: stops[index]) as? FilmStopView { dress(marker.mark, as: index) }
        marks.change(stop: index) { dress($0, as: index) }
    }

    /// Gives a marker of stop `index`, the map's or the one on the pictures of the ground, the look it has now.
    func dress(_ mark: FilmStopMark, as index: Int) {
        guard ground == nil else { return mark.show(markers[index], photo: pictures.round[index]) }
        mark.show(
            markers[index],
            photo: pictures.round[index],
            standing: standingForMap(index, lift: markers[index].lift),
            away: isAway(index),
            stemShows: stemShows(index),
            editorialPrint: editorialFinale.keepsMapVisible && hasMapStem(index),
            constellationNode: constellationShare(index)
        )
    }

    func isAway(_ index: Int) -> Bool {
        if editorialFinale.keepsMapVisible { return false }
        return leaving.indices.contains(index) && leaving[index] > 0
    }

    func stemShows(_ index: Int) -> Double {
        guard isAway(index) else { return 1 }
        return flight.lineupFades && leaving.indices.contains(index) ? TripFlight.fadeLook(leaving[index]).stem : 0
    }

    func end() {
        guard !ended else { return }
        ended = true
        patches?.end()
        view.isHidden = false
        flightGround.removeFromSuperview()
        marks.removeFromSuperview()
        FilmWarmMapPool.shared.release(view, owner: self, forReplay: keepMapWarm)
    }
}

extension FilmMap: @preconcurrency MKMapViewDelegate {
    func mapView(_ mapView: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
        if overlay is FilmGroundPatchOverlay { return FilmGroundPatchRenderer(overlay: overlay) }
        return ground?.renderer(for: overlay) ?? MKOverlayRenderer(overlay: overlay)
    }

    func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
        switch annotation {
        case let stop as FilmStopAnnotation:
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: FilmStopView.reuse) as? FilmStopView
                ?? FilmStopView(annotation: stop, reuseIdentifier: FilmStopView.reuse)
            view.annotation = stop
            dress(view.mark, as: stop.index)
            view.mark.isHidden = isHeld
            return view
        case is FilmPenAnnotation:
            return mapView.dequeueReusableAnnotationView(withIdentifier: FilmPenView.reuse)
                ?? FilmPenView(annotation: annotation, reuseIdentifier: FilmPenView.reuse)
        case is FilmSupportAnnotation:
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: FilmSupportView.reuse)
                ?? FilmSupportView(annotation: annotation, reuseIdentifier: FilmSupportView.reuse)
            view.annotation = annotation
            return view
        case is FilmHouseAnnotation:
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: FilmHouseView.reuse)
                ?? FilmHouseView(annotation: annotation, reuseIdentifier: FilmHouseView.reuse)
            view.alpha = isHeld ? 0 : CGFloat(houseOpacity)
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

    func mapViewWillStartLoadingMap(_ mapView: MKMapView) { isLoading = true }
    func mapViewDidFinishLoadingMap(_ mapView: MKMapView) { isLoading = false }

    func mapViewDidFailLoadingMap(_ mapView: MKMapView, withError error: any Error) {
        isLoading = false
        loadFailures += 1
    }
}
