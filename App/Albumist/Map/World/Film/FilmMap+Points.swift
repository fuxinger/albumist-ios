import MapKit
import UIKit
import AlbumistCore
import AlbumistMap

/// Where Apple's map of the film draws what the film needs to know of (`FilmMap`): a stop's marker, the point the
/// camera looks at, a stop's photo on its stem; and, for the Mac proof, where MapKit puts a stop by its coordinate
/// alone and the frames of Apple's logo and legal link. In a file of its own for the length of `FilmMap.swift`.
extension FilmMap {
    /// Where the map draws stop `index` now, in the map's points: the middle of its marker, so the photo grows out of
    /// exactly where the line ends (the map lifts it onto the mountain; a point worked out from the coordinate alone
    /// would lie in the valley under it).
    func leadPoint(ofStop index: Int) -> CGPoint? {
        guard flight.stops.indices.contains(index) else { return nil }
        let lead = flight.landing(at: index)
        if GeoMath.distance(lead, flight.stops[index].coordinate) < 15 { return point(ofStop: index) }
        if isOwn, let hold { return hold.onGround(lead, height: hold.ground?.height(landing: index)).map { CGPoint(x: $0.x, y: $0.y) } }
        let cl = CLLocationCoordinate2D(latitude: lead.latitude, longitude: lead.longitude)
        let pt = view.convert(cl, toPointTo: view)
        return held(lead, apple: pt.x.isFinite && pt.y.isFinite ? pt : nil) ?? point(ofStop: index)
    }

    /// Computes the convex free-side normal in screen coordinates at a passed side-place so the Boomerang swings into
    /// the open half-plane away from both route branches instead of intersecting the glowing line. Found once per place, as
    /// its print begins to show: found anew on every frame it could change sides in the middle of the flight.
    func passFreeNormal(ofStop index: Int, origin: CGPoint, preferLeft: Bool, screen: CGSize) -> (dx: Double, dy: Double) {
        if let known = passNormals[index] { return known }
        let legOffset = flight.home == nil ? 0 : 1
        let inLegIdx = index - 1 + legOffset
        let outLegIdx = index + legOffset
        func screenPt(_ leg: Int, _ along: Double) -> (x: Double, y: Double)? {
            guard flight.route.legs.indices.contains(leg) else { return nil }
            if isOwn, let hold { return hold.linePoint(leg, of: flight.route.legs[leg], along: along) }
            let coord = flight.route.legs[leg].point(along: along)
            let p = view.convert(CLLocationCoordinate2D(latitude: coord.latitude, longitude: coord.longitude), toPointTo: view)
            guard p.x.isFinite, p.y.isFinite else { return nil }
            return (Double(p.x), Double(p.y))
        }
        let incoming = screenPt(inLegIdx, 0.78), outgoing = screenPt(outLegIdx, 0.22)
        let normal = FilmStopFanLayout.convexFreeNormal(
            origin: (Double(origin.x), Double(origin.y)),
            incomingFrom: incoming,
            outgoingTo: outgoing,
            preferLeft: preferLeft,
            screen: (Double(screen.width), Double(screen.height))
        )
        passNormals[index] = normal
        return normal
    }

    /// Whether the print of a passed side place hovers above it, found once like its side (`passFreeNormal`).
    func passHoversAbove(ofStop index: Int, origin: CGPoint, screen: CGSize) -> Bool {
        if let known = passesAbove[index] { return known }
        let above = FilmStopFanLayout.hoversAbove(Double(origin.y), width: Double(screen.width), top: FilmPostcardLayer.top)
        passesAbove[index] = above
        return above
    }

    func point(ofStop index: Int) -> CGPoint? {
        guard stops.indices.contains(index) else { return nil }
        return held(stop: index, at: flight.stops[index].coordinate, apple: applePoint(stops[index]))
    }

    /// How far below the point Apple's camera looks at the map draws the point the film's camera looks at, in points
    /// (`FilmFollow`): the invisible marker on it, lifted onto the map's ground; nil while the map shows none.
    func focusBelow() -> Double? {
        guard !isOwn, let shownCamera, let marker = view.view(for: focus), marker.superview != nil else { return nil }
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

    /// How this map shows the film's camera (`FilmLens.apple`), the point it looks at in the middle of the safe area: for
    /// whatever has to lie on the map without the map placing it.
    var lens: FilmLens {
        var lens = flight.lens
        lens.below = Double(view.safeAreaInsets.top - view.safeAreaInsets.bottom) / 2
        return field.map(lens.seeing) ?? lens.apple
    }

    /// How far `lens` is off the map itself, in points: at two places on the ground beside the middle (the diagnosis report
    /// tells it of every iPhone: the pictures of the ground lie by that lens).
    func lensOff() -> Double? {
        guard let camera = shownCamera else { return nil }
        let lens = self.lens, y = lens.height / 2
        return [0.25, 0.75].compactMap { share -> Double? in
            let x = lens.width * share
            guard let place = lens.ground(x: x, y: y, camera: camera) else { return nil }
            let shown = view.convert(CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude), toPointTo: view)
            return shown.x.isFinite && shown.y.isFinite ? hypot(Double(shown.x) - x, Double(shown.y) - y) : nil
        }.max()
    }

    /// The flights' ground lies right under the markers of the map's own view (`FilmFlightGroundView`); false until the map
    /// shows one of them.
    func lieFlightGround() -> Bool {
        guard flightGround.lie(in: view, under: stops.lazy.compactMap({ self.view.view(for: $0) }).first) else { return false }
        marks.lie(over: flightGround)
        return true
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

    /// Where stop `index`'s photo stands on the screen (the map's points, the screen's): its middle and side; nil while
    /// the map has no view for it.
    func standingPhoto(_ index: Int) -> FilmStand? {
        guard let marker = mark(ofStop: index) else { return nil }
        let frame = view.convert(marker.photoFrame, from: marker)
        return FilmStand(side: Double(frame.width), x: Double(frame.midX), y: Double(frame.midY), lean: 0)
    }
}
