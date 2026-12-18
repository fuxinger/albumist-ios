import MapKit
import QuartzCore
import UIKit
import AlbumistCore
import AlbumistMap

// MARK: - The light line

/// The trip film's light line over Apple's map (`FilmMap`, Fable's idea 1 „Lichtlinie über der Karte“): in every frame each
/// leg that shows, laid on the map's ground through the markers along the way (`FilmLightSupports`), the light at the end
/// of the growing leg, the ring where the line reached a stop, and the places it keeps off.
extension FilmMap {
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

    /// The light line as the map now draws its ground (`FilmLight`): every leg that shows, its markers' lifts read before
    /// the camera moved, through the camera it moved to; the light at the end of the growing leg, and the ring where the
    /// line has just reached a stop.
    func showLight(_ frame: FilmFrame, camera: FilmCamera, time: Double, now: Double) {
        #if DEBUG
        let started = CACurrentMediaTime()
        #endif
        var legs = FilmLightLegs(offset: light.convert(CGPoint.zero, from: view))
        for index in frame.lineTips.indices where index < flight.route.legs.count && index < supports.shares.count {
            addLeg(index, of: frame, camera: camera, now: now, to: &legs)
        }
        var ring = landingRing(time: time, legs: legs)
        let offset = legs.offset
        func cg(_ point: FilmLightTrace.Point) -> CGPoint { CGPoint(x: point.x + offset.x, y: point.y + offset.y) }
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
                ring = FilmLightRing(center: CGPoint(x: center.x + offset.x, y: center.y + offset.y), radius: 12 + 90 * (1 - pow(1 - opened, 3)),
                                     opacity: 0.9 * (1 - opened))
            }
        }
        let running = flight.runTime.map { time >= $0.lowerBound } == true
        // The ride's light and its rings hot, up to the end of the first stop's ring (`FilmStyle.hotLine`).
        let hot = flight.ride && time < (flight.openingDescent?.upperBound ?? 0) + FilmLight.ringSeconds
        light.show(solid: legs.solid, fading: legs.fading, fadingOpacity: legs.fadingOpacity, head: legs.head, ring: ring, run: run,
                   photos: running ? photoFrames() : [], feet: running ? feet() : [], tint: lineTint(time: time), hot: hot)
        light.show(dots: placeDots(frame, camera: camera, now: now, offset: offset))
        #if DEBUG
        noteLight(frame, camera: camera, legs: legs, since: started)
        if let run { lightHead = run.head }
        #endif
    }

    /// Leg `index` of the light line as the map now draws its ground, added to `legs`: through the markers along the way
    /// before the film's share of the leg, up to the point that share has reached; whole, or fading out.
    private func addLeg(_ index: Int, of frame: FilmFrame, camera: FilmCamera, now: Double, to legs: inout FilmLightLegs) {
        let tip = frame.lineTips[index], opacity = frame.lineOpacities[index]
        guard tip > 0, opacity > 0.001 else { return }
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
        legs.read += fresh.compactMap { $0 }.count
        #endif
        let offset = legs.offset
        func cg(_ point: FilmLightTrace.Point) -> CGPoint { CGPoint(x: point.x + offset.x, y: point.y + offset.y) }
        let between = flight.legStops(index)
        let growing = tip < 1 && !flight.calm
        for run in FilmLightTrace.runs(spots, width: Double(view.bounds.width), height: Double(view.bounds.height)) {
            guard let first = run.points.first, let last = run.points.last else { continue }
            if growing, last.share == tip, legs.head == nil { legs.head = cg(last) }
            if tip >= 1, last.share >= 1, let stop = between.to { legs.ends[stop] = cg(last) }
            let start = first.share <= 0 ? markerRadius(between.from, frame: frame) : 0
            let end = last.share >= 1 ? markerRadius(between.to, frame: frame) : 0
            guard let trimmed = run.trimmed(start: start, end: end) else { continue }
            #if DEBUG
            legs.points += trimmed.points.count
            #endif
            legs.add(trimmed.points.map(cg), opacity: opacity)
        }
    }

    /// The big trip's places between the stops (`FilmRoute.Leg.vias`) where the map now draws its ground: a small dot at
    /// each one a leg's line has reached (`FilmRoute.Leg.viasReached`), as strongly as that leg shows. Each place is one of
    /// its leg's markers (`FilmLight.supports(through:samples:)`), so its dot lies on the line, lifted as the line is.
    private func placeDots(_ frame: FilmFrame, camera: FilmCamera, now: Double, offset: CGPoint) -> FilmLightDots {
        var dots = FilmLightDots()
        let width = Double(view.bounds.width), height = Double(view.bounds.height)
        for index in frame.lineTips.indices where index < flight.route.legs.count && index < supports.shares.count {
            let leg = flight.route.legs[index], opacity = frame.lineOpacities[index]
            let reached = leg.viasReached(frame.lineTips[index])
            guard !reached.isEmpty, opacity > 0.001 else { continue }
            let shares = supports.shares[index]
            let lifts = FilmLight.lifted(supports.freshLifts(index, now: now), shares: shares)
            for place in reached {
                let share = leg.viaShares[place]
                let lift = FilmLight.lift(at: share, lifts: lifts, shares: shares)
                guard let point = spot(leg.point(along: share), lift: lift, share: share, camera: camera),
                      FilmLight.dotShows(point, width: width, height: height) else { continue }
                dots.add(CGPoint(x: point.x + offset.x, y: point.y + offset.y), opacity: opacity)
            }
        }
        return dots
    }

    /// The ring where the line has just reached a stop (`TripFlight.lightRings`): around the end of the leg that reached
    /// it, or where the map draws the stop; the last of them that shows.
    private func landingRing(time: Double, legs: FilmLightLegs) -> FilmLightRing? {
        let offset = legs.offset
        var ring: FilmLightRing?
        for landing in flight.lightRings {
            guard let shape = FilmLight.ring(age: time - landing.time) else { continue }
            let center = legs.ends[landing.stop] ?? point(ofStop: landing.stop).map { CGPoint(x: $0.x + offset.x, y: $0.y + offset.y) }
            if let center { ring = FilmLightRing(center: center, radius: shape.radius, opacity: shape.opacity) }
        }
        return ring
    }

    /// The line's glow at `time` with `tonesLine`: from the tone of the photo the camera leaves to the next one's, warm
    /// where a photo has none or has not come yet; nil without tones.
    private func lineTint(time: Double) -> UIColor? {
        guard tonesLine, let tone = flight.lineTone(at: time) else { return nil }
        return Self.mixed(tint(ofStop: tone.from), tint(ofStop: tone.to), share: tone.share)
    }

    /// A stop's photo's tone as the line's glow: strong over the light drawn map, light over the satellite map. In the
    /// combined film, hues are read from `latchedHues` so late cuts never snap the colour mid-flight while the map shows.
    private func tint(ofStop stop: Int) -> UIColor {
        let hues = flight.combined ? latchedHues : pictures.hues
        guard let hue = hues[stop] else { return FilmStyle.warmLine }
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
            let remains = flight.lineupFades ? stemShows(index) : (1 - (leaving.indices.contains(index) ? leaving[index] : 0))
            return FilmFoot(point: light.convert(stop.footPoint, from: stop), strength: min(marker.lift, 1) * marker.opacity * remains)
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
    func spot(_ coordinate: GeoCoordinate, lift: FilmLight.Lift, share: Double, camera: FilmCamera) -> FilmLightTrace.Point? {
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
    private func noteLight(_ frame: FilmFrame, camera: FilmCamera, legs: FilmLightLegs, since: Double) {
        let milliseconds = (CACurrentMediaTime() - since) * 1_000
        lightNotes.read = legs.read
        lightNotes.points = legs.points
        lightNotes.milliseconds = milliseconds
        lightNotes.slowest = max(lightNotes.slowest, milliseconds)
        lightHead = legs.head
        guard frame.mapShows, let pen = frame.pen, flight.lens.shows(pen, camera: camera, margin: 0.05) else { return }
        lightNotes.growing += 1
        // The light always shows; the line may still lie under its stop's marker, just after leaving it.
        if legs.head == nil { lightNotes.missing += 1 } else if legs.solid.isEmpty && legs.fading.isEmpty { lightNotes.underMarker += 1 }
    }
    #endif
}

/// The light line of one frame as `FilmMap.showLight` gathers it leg by leg, in the light's points: the pieces drawn
/// whole and those fading out, the light at the end of the growing leg, and where each finished leg reached its stop.
struct FilmLightLegs {
    /// Where the map's point zero lies in the light's points.
    let offset: CGPoint
    var solid: [[CGPoint]] = []
    var fading: [[CGPoint]] = []
    var fadingOpacity = 0.0
    var head: CGPoint?
    var ends: [Int: CGPoint] = [:]
    #if DEBUG
    /// The Mac proof's numbers (`FilmMap.lightNotes`): the markers read and the points drawn.
    var read = 0
    var points = 0
    #endif

    /// A piece of a leg: drawn whole, or fading out at the strongest opacity of the legs that fade.
    mutating func add(_ piece: [CGPoint], opacity: Double) {
        if opacity >= 0.999 {
            solid.append(piece)
        } else {
            fading.append(piece)
            fadingOpacity = max(fadingOpacity, opacity)
        }
    }
}
