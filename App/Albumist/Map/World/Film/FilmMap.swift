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
    private let flight: TripFlight
    private let pictures: FilmPictures
    /// The light line over the map, and the markers along the way that lay it on the map's ground.
    let light = FilmLightView(frame: .zero)
    private let supports: FilmLightSupports
    private var stops: [FilmStopAnnotation] = []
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
    private var markers: [FilmMarker]
    /// Fable's version 2, its finale: how far each stop's photo has gone from its stem into the row above the closing
    /// titles (`FilmFrame.lineup`; none in every other film).
    private var leaving: [Double] = []
    private var houseOpacity = 0.0
    /// Frames since the start: Apple's logo and legal link are looked up anew every half second (`keepClear`).
    private var frames = 0
    #if DEBUG
    /// The Mac proof's numbers of the light line (`FilmPlayer`): frames a growing leg's end was on the screen, and of
    /// those without a line; the markers read and the milliseconds the line took, last frame and at most.
    private(set) var lightNotes = (growing: 0, missing: 0, underMarker: 0, read: 0, points: 0, milliseconds: 0.0, slowest: 0.0)
    private(set) var lightHead: CGPoint?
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

    /// Where the map shows Apple's logo and legal link, in the map's points: the light line keeps off them.
    func attributionFrames() -> [CGRect] {
        var found: [CGRect] = []
        func walk(_ subview: UIView) {
            let name = String(describing: type(of: subview))
            if !subview.isHidden, name.localizedCaseInsensitiveContains("logo") || name.localizedCaseInsensitiveContains("attribution")
                || name.localizedCaseInsensitiveContains("legal") {
                found.append(subview.convert(subview.bounds, to: view))
            }
            subview.subviews.forEach(walk)
        }
        view.subviews.forEach(walk)
        // Nothing found (another iOS names its views differently): the strip over the bottom safe area, where Apple puts
        // its logo and legal link, stays clear all the same (review 4.12.2026, P31).
        if found.isEmpty, view.bounds.height > 0 {
            let height: CGFloat = 36
            let y = max(view.bounds.height - view.safeAreaInsets.bottom - height, 0)
            return [CGRect(x: 0, y: y, width: view.bounds.width, height: height)]
        }
        return found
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
    private func isAway(_ index: Int) -> Bool { leaving.indices.contains(index) && leaving[index] > 0 }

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

// MARK: - The light line

extension FilmMap {
    /// The light line as the map now draws its ground (`FilmLight`): every leg that shows, its markers' lifts read before
    /// the camera moved, through the camera it moved to; the light at the end of the growing leg, and the ring where the
    /// line has just reached a stop.
    fileprivate func showLight(_ frame: FilmFrame, camera: FilmCamera, time: Double, now: Double) {
        #if DEBUG
        let started = CACurrentMediaTime()
        var read = 0, points = 0
        #endif
        let width = Double(view.bounds.width), height = Double(view.bounds.height)
        let offset = light.convert(CGPoint.zero, from: view)
        func cg(_ point: FilmLightTrace.Point) -> CGPoint { CGPoint(x: point.x + offset.x, y: point.y + offset.y) }
        var solid: [[CGPoint]] = []
        var fading: [[CGPoint]] = []
        var fadingOpacity = 0.0
        var head: CGPoint?
        var ends: [Int: CGPoint] = [:]
        for index in frame.lineTips.indices where index < flight.route.legs.count && index < supports.shares.count {
            let tip = frame.lineTips[index], opacity = frame.lineOpacities[index]
            guard tip > 0, opacity > 0.001 else { continue }
            let leg = flight.route.legs[index]
            let shares = supports.shares[index]
            let fresh = supports.freshLifts(index, now: now)
            let lifts = FilmLight.lifted(fresh, shares: shares)
            var spots: [FilmLightTrace.Point?] = []
            for (marker, share) in shares.enumerated() where share < tip {
                spots.append(spot(leg.point(along: share), lift: lifts[marker], share: share, camera: camera))
            }
            let tipLift = FilmLight.lift(at: tip, lifts: lifts, shares: shares)
            spots.append(spot(leg.point(along: tip), lift: tipLift, share: tip, camera: camera))
            #if DEBUG
            read += fresh.compactMap { $0 }.count
            #endif
            let between = flight.legStops(index)
            let growing = tip < 1 && !flight.calm
            for run in FilmLightTrace.runs(spots, width: width, height: height) {
                guard let first = run.points.first, let last = run.points.last else { continue }
                if growing, last.share == tip, head == nil { head = cg(last) }
                if tip >= 1, last.share >= 1, let stop = between.to { ends[stop] = cg(last) }
                let start = first.share <= 0 ? markerRadius(between.from, frame: frame) : 0
                let end = last.share >= 1 ? markerRadius(between.to, frame: frame) : 0
                guard let trimmed = run.trimmed(start: start, end: end) else { continue }
                #if DEBUG
                points += trimmed.points.count
                #endif
                let drawn = trimmed.points.map(cg)
                if opacity >= 0.999 {
                    solid.append(drawn)
                } else {
                    fading.append(drawn)
                    fadingOpacity = max(fadingOpacity, opacity)
                }
            }
        }
        var ring: (center: CGPoint, radius: Double, opacity: Double)?
        for landing in flight.lightRings {
            guard let shape = FilmLight.ring(age: time - landing.time) else { continue }
            let center = ends[landing.stop] ?? point(ofStop: landing.stop).map { CGPoint(x: $0.x + offset.x, y: $0.y + offset.y) }
            if let center { ring = (center, shape.radius, shape.opacity) }
        }
        // Fable's idea 9: the light running along the whole line at the end, a bright stretch behind it; from then on the
        // line keeps off the stops' photos, which spring up on their stems.
        var run = frame.run.map { going in
            FilmLightRun(bright: stretch(from: going.middle, to: going.head, camera: camera, now: now).map { $0.map(cg) },
                         faint: stretch(from: going.tail, to: going.middle, camera: camera, now: now).map { $0.map(cg) },
                         head: runPoint(going.head, camera: camera, now: now).map(cg), light: going.light)
        }
        // Fuchs 4.12.2026: the light the camera rides from the trip's name down to the first stop, its ring where it
        // flashed up (`TripFlight.rideLight`).
        if run == nil, let ride = frame.ride {
            run = rideRun(ride, camera: camera, time: time, offset: offset)
            if ring == nil, let opened = ride.burst, let center = ridePoint(ride.origin, camera: camera) {
                ring = (CGPoint(x: center.x + offset.x, y: center.y + offset.y), 12 + 90 * (1 - pow(1 - opened, 3)), 0.9 * (1 - opened))
            }
        }
        let running = flight.runTime.map { time >= $0.lowerBound } == true
        // The ride's light and its rings hot, up to the end of the first stop's ring (`FilmStyle.hotLine`).
        let hot = flight.ride && time < (flight.openingDescent?.upperBound ?? 0) + FilmLight.ringSeconds
        light.show(solid: solid, fading: fading, fadingOpacity: fadingOpacity, head: head, ring: ring, run: run,
                   photos: running ? photoFrames() : [], feet: running ? feet() : [], tint: lineTint(time: time), hot: hot)
        #if DEBUG
        noteLight(frame, camera: camera, drawn: !solid.isEmpty || !fading.isEmpty, head: head, read: read, points: points, since: started)
        if let run { lightHead = run.head }
        #endif
    }

    /// The line's glow at `time` with `tonesLine`: from the tone of the photo the camera leaves to the next one's, warm
    /// where a photo has none or has not come yet; nil without tones.
    private func lineTint(time: Double) -> UIColor? {
        guard tonesLine, let tone = flight.lineTone(at: time) else { return nil }
        return Self.mixed(tint(ofStop: tone.from), tint(ofStop: tone.to), share: tone.share)
    }

    /// A stop's photo's tone as the line's glow: strong over the light drawn map, light over the satellite map.
    private func tint(ofStop stop: Int) -> UIColor {
        guard let hue = pictures.hues[stop] else { return FilmStyle.warmLine }
        return isLight ? UIColor(hue: hue, saturation: 0.7, brightness: 0.85, alpha: 1) : UIColor(hue: hue, saturation: 0.5, brightness: 1, alpha: 1)
    }

    /// `share` of the way from `a` to `b` on the HSB colour circle so transitions never wash out to grey.
    private static func mixed(_ a: UIColor, _ b: UIColor, share: Double) -> UIColor {
        guard share > 0 else { return a }
        guard share < 1 else { return b }
        var h1 = CGFloat(0), s1 = CGFloat(0), b1 = CGFloat(0), a1 = CGFloat(0)
        var h2 = CGFloat(0), s2 = CGFloat(0), b2 = CGFloat(0), a2 = CGFloat(0)
        guard a.getHue(&h1, saturation: &s1, brightness: &b1, alpha: &a1),
              b.getHue(&h2, saturation: &s2, brightness: &b2, alpha: &a2) else { return share < 0.5 ? a : b }
        let s = CGFloat(min(max(share, 0), 1))
        let hue = CGFloat(FilmTone.blendHue(from: Double(h1), to: Double(h2), share: share))
        return UIColor(hue: hue, saturation: s1 + (s2 - s1) * s, brightness: b1 + (b2 - b1) * s, alpha: 1)
    }

    /// The line from `a` to `b` (`a` first along the way) as the map now draws its ground, in the pieces on the screen.
    private func stretch(from a: FilmRun.Spot, to b: FilmRun.Spot, camera: FilmCamera, now: Double) -> [[FilmLightTrace.Point]] {
        guard a.leg <= b.leg else { return [] }
        let width = Double(view.bounds.width), height = Double(view.bounds.height)
        var pieces: [[FilmLightTrace.Point]] = []
        for index in a.leg...b.leg where flight.route.legs.indices.contains(index) && index < supports.shares.count {
            let start = index == a.leg ? a.along : 0, end = index == b.leg ? b.along : 1
            guard end >= start else { continue }
            let leg = flight.route.legs[index], shares = supports.shares[index]
            let lifts = FilmLight.lifted(supports.freshLifts(index, now: now), shares: shares)
            var spots = [spot(leg.point(along: start), lift: FilmLight.lift(at: start, lifts: lifts, shares: shares), share: start, camera: camera)]
            for (marker, share) in shares.enumerated() where share > start && share < end {
                spots.append(spot(leg.point(along: share), lift: lifts[marker], share: share, camera: camera))
            }
            if end > start {
                spots.append(spot(leg.point(along: end), lift: FilmLight.lift(at: end, lifts: lifts, shares: shares), share: end, camera: camera))
            }
            pieces += FilmLightTrace.runs(spots, width: width, height: height).map(\.points)
        }
        return pieces
    }

    /// Where the map draws the place `at` on the line now (nil behind the camera).
    private func runPoint(_ at: FilmRun.Spot, camera: FilmCamera, now: Double) -> FilmLightTrace.Point? {
        guard flight.route.legs.indices.contains(at.leg), at.leg < supports.shares.count else { return nil }
        let shares = supports.shares[at.leg]
        let lifts = FilmLight.lifted(supports.freshLifts(at.leg, now: now), shares: shares)
        return spot(flight.route.legs[at.leg].point(along: at.along), lift: FilmLight.lift(at: at.along, lifts: lifts, shares: shares),
                    share: at.along, camera: camera)
    }

    /// Where the stops' photos are on the screen, in the light's points (Fable's idea 9: the line keeps off them).
    private func photoFrames() -> [CGRect] {
        stops.indices.compactMap { index in
            guard markers[index].kind == .photo, markers[index].opacity > 0.3, !isAway(index),
                  let marker = view.view(for: stops[index]) as? FilmStopView, marker.superview != nil else { return nil }
            let clearance = CGFloat(FilmLight.photoClearance)
            return light.convert(marker.photoFrame, from: marker).insetBy(dx: -clearance, dy: -clearance)
        }
    }

    /// Where the standing photos' stems meet the ground, in the light's points, and how strong each one's shadow is
    /// (Fable's idea 9: „auf feinem Stiel mit Schatten“, the shadow over the line).
    private func feet() -> [FilmFoot] {
        stops.indices.compactMap { index in
            let marker = markers[index]
            guard marker.kind == .photo, marker.lift > 0, let stop = view.view(for: stops[index]) as? FilmStopView,
                  stop.superview != nil else { return nil }
            let gone = leaving.indices.contains(index) ? leaving[index] : 0
            return FilmFoot(point: light.convert(stop.footPoint, from: stop), strength: min(marker.lift, 1) * marker.opacity * (1 - gone))
        }
    }

    /// The light the camera rides to the first stop on the screen (`FilmRideLight`): where the film's own lens shows it,
    /// at the height the camera looks at, its trail behind it; in its last `rideSettle` seconds before the landing it
    /// glides by as much as the map lifted the first stop's marker off where the lens puts the stop (`point(ofStop:)`),
    /// and stays there as it flares up and goes out.
    private func rideRun(_ ride: FilmRideLight, camera: FilmCamera, time: Double, offset: CGPoint) -> FilmLightRun? {
        guard let head = ridePoint(ride.head, camera: camera) else { return nil }
        var shift = CGPoint.zero
        if let landing = flight.openingDescent?.upperBound, let first = flight.stops.first, let marker = point(ofStop: 0),
           let seen = flight.lens.project(first.coordinate, height: first.height, camera: camera) {
            let x = min(max((time - landing + Self.rideSettle) / Self.rideSettle, 0), 1)
            let k = x * x * (3 - 2 * x)
            shift = CGPoint(x: (Double(marker.x) - seen.x) * k, y: (Double(marker.y) - seen.y) * k)
        }
        var points = [head]
        for spot in ride.trail {
            guard let point = ridePoint(spot, camera: camera) else { break }
            points.append(point)
        }
        let placed = points.map { CGPoint(x: $0.x + shift.x + offset.x, y: $0.y + shift.y + offset.y) }
        // The newer part of the trail bright, the older faint, meeting at one point.
        let split = max(2, placed.count * 2 / 5)
        let bright = placed.count > 1 ? [Array(placed.prefix(split))] : []
        let faint = placed.count > split ? [Array(placed[(split - 1)...])] : []
        return FilmLightRun(bright: bright, faint: faint, head: placed.first, light: ride.light, size: ride.size)
    }

    static let rideSettle = 0.45

    /// Where the film's own lens shows `spot` through `camera`, in the map's points; nil behind the camera.
    private func ridePoint(_ spot: FilmRideLight.Spot, camera: FilmCamera) -> CGPoint? {
        flight.lens.project(spot.coordinate, height: spot.height, camera: camera).map { CGPoint(x: $0.x, y: $0.y) }
    }

    /// Where the map draws the ground at `coordinate` now: `lift` points off where its coordinate alone lands. Nil behind
    /// the camera (`FilmLens`), where the map's answer means nothing.
    private func spot(_ coordinate: GeoCoordinate, lift: FilmLight.Lift, share: Double, camera: FilmCamera) -> FilmLightTrace.Point? {
        guard flight.lens.project(coordinate, camera: camera) != nil else { return nil }
        let point = view.convert(CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude), toPointTo: view)
        guard point.x.isFinite, point.y.isFinite else { return nil }
        return FilmLightTrace.Point(share: share, x: Double(point.x) + lift.x, y: Double(point.y) + lift.y)
    }

    /// How far from a stop's middle the line ends: at the edge of its marker (its dot, its round photo; the house at home).
    private func markerRadius(_ stop: Int?, frame: FilmFrame) -> Double {
        guard let stop else { return houseOpacity > 0.3 ? 12 : 0 }
        guard frame.markers.indices.contains(stop), frame.markers[stop].opacity > 0.3 else { return 0 }
        guard frame.markers[stop].kind == .photo else { return 7 }
        // Standing up on its stem (Fable's idea 9) the photo leaves its place: the line reaches on to the stem's foot.
        let up = min(max(frame.markers[stop].lift, 0), 1)
        return (Double(FilmPictures.roundSide) / 2 + 1) * (1 - up) + 2 * up
    }

    #if DEBUG
    /// The Mac proof's numbers (`lightNotes`): a frame whose growing leg's end is on the screen while the map shows, but
    /// without the line or its light, counts as missing (Fable's test: „0 Bilder ohne Linie“).
    private func noteLight(_ frame: FilmFrame, camera: FilmCamera, drawn: Bool, head: CGPoint?, read: Int, points: Int, since: Double) {
        let milliseconds = (CACurrentMediaTime() - since) * 1_000
        lightNotes.read = read
        lightNotes.points = points
        lightNotes.milliseconds = milliseconds
        lightNotes.slowest = max(lightNotes.slowest, milliseconds)
        lightHead = head
        guard frame.mapShows, let pen = frame.pen, flight.lens.shows(pen, camera: camera, margin: 0.05) else { return }
        lightNotes.growing += 1
        // The light always shows; the line may still lie under its stop's marker, just after leaving it.
        if head == nil { lightNotes.missing += 1 } else if !drawn { lightNotes.underMarker += 1 }
    }
    #endif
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

// MARK: - Markers

/// The film's colours (the second film, "Viel besser", 2.12.2026): a warm line and warm white type over the photos.
@MainActor
enum FilmStyle {
    static let warmLine = UIColor(red: 1.0, green: 0.80, blue: 0.52, alpha: 1)
    static let warm = Color(red: 1.0, green: 0.80, blue: 0.52)
    static let warmWhite = Color(red: 1.0, green: 0.95, blue: 0.88)
    static let warmWhiteLine = UIColor(red: 1.0, green: 0.95, blue: 0.88, alpha: 1)
    /// The combined film's line core on the light drawn map (film review 4.12.2026, „warm-dunkler Kern, Ziel ≥ 3:1 zum
    /// Grund“): burnt sienna, about 5.9 to 1 against the muted map's light ground (relative luminance 0.78), 3.2 to 1
    /// still on a ground of 0.40; with Increase Contrast darker.
    static let darkCore = UIColor(red: 0.55, green: 0.24, blue: 0.05, alpha: 1)
    static let darkCoreIncreased = UIColor(red: 0.40, green: 0.15, blue: 0.02, alpha: 1)
    /// The light the camera rides to the first stop (Fuchs 4.12.2026: „spektakulärer“): a hot orange around a white core,
    /// so it reads on the light drawn map, over its warm buildings and on the paper (the first recording's warm light all
    /// but vanished there, Mac run 47332832496).
    static let hotLine = UIColor(red: 1.0, green: 0.50, blue: 0.10, alpha: 1)
    static let hot = Color(red: 1.0, green: 0.50, blue: 0.10)
    /// Under the map while it draws its first picture.
    static let cover = Color(white: 0.07)
    /// A time jump's veil (Fable's idea 3: „hell statt dunkel“): warm, muted paper rather than pure white (Fable,
    /// Schritt 7: „sonst blendet er abends auf dem Sofa“), the next stop's photo showing through it at `veilTone`, and
    /// the line in it in a dark warm brown (at least 4.5:1 even over a black photo).
    static let paper = Color(red: 0.95, green: 0.92, blue: 0.86)
    static let veilTone = 0.35
    static let veilInk = Color(red: 0.24, green: 0.18, blue: 0.12)
    /// With Increase Contrast: less of the photo, darker words.
    static let veilToneIncreased = 0.18
    static let veilInkIncreased = Color(red: 0.13, green: 0.09, blue: 0.05)
    /// Beginning A's route on the paper (Fable's idea 7, `FilmOpeningCard`): a burnt amber that reads on the paper (3:1),
    /// where the map's warm light line (`warmLine`) would not; darker with Increase Contrast.
    static let paperLine = Color(red: 0.80, green: 0.42, blue: 0.10)
    static let paperLineIncreased = Color(red: 0.58, green: 0.27, blue: 0.04)
    /// The title card and the closing titles grow with the text up to this size: both still fit under the film's buttons
    /// on the smallest iPhone (second check 2.12.2026, N1: at the second size the closing titles were taller than it).
    static let largestType = DynamicTypeSize.accessibility1
    /// How far the film's buttons reach down, at most (`FilmControls`: 8 pt, then 44 pt grown to about 60): words below.
    static let controlsClearance: CGFloat = 72
}
