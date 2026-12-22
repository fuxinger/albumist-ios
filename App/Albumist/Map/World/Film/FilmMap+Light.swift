import MapKit
import QuartzCore
import UIKit
import AlbumistCore
import AlbumistMap

extension FilmMap {
    func attributionSubframes() -> [CGRect] {
        var found: [CGRect] = []
        func walk(_ subview: UIView) {
            let name = String(describing: type(of: subview))
            if !subview.isHidden, name.localizedCaseInsensitiveContains("logo")
                || name.localizedCaseInsensitiveContains("attribution")
                || name.localizedCaseInsensitiveContains("legal") {
                found.append(subview.convert(subview.bounds, to: view))
            }
            subview.subviews.forEach(walk)
        }
        view.subviews.forEach(walk)
        return found
    }

    func fallbackAttributionFrames() -> [CGRect] {
        guard view.bounds.height > 0, view.bounds.width > 0 else { return [] }
        let height: CGFloat = 28
        let y = max(view.bounds.height - view.safeAreaInsets.bottom - height - 4, 0)
        let left = CGRect(x: 8, y: y, width: min(124, view.bounds.width * 0.4), height: height)
        let rightWidth = min(156, view.bounds.width * 0.45)
        let right = CGRect(x: max(view.bounds.width - rightWidth - 8, 0), y: y, width: rightWidth, height: height)
        return [left, right]
    }

    func attributionFrames() -> [CGRect] {
        let found = attributionSubframes()
        return found.isEmpty ? fallbackAttributionFrames() : found
    }

    func showLight(_ frame: FilmFrame, camera: FilmCamera, time: Double, now: Double) {
        if !frame.mapShows, frame.veil < 0.001 {
            light.cardHoles = []
            light.clearIfHidden()
            return
        }
        updateFloatingCardHoles(frame)
        #if DEBUG
        let started = CACurrentMediaTime()
        #endif
        let solarFrame = solarTimeline.frame(at: time, visits: flight.visits, camera: camera)
        let dim = editorialFinale.constellationDim(at: time, lineupStart: flight.lineupStart)
        atmosphere.update(solar: solarFrame, isLightMap: isLight, constellationDim: dim,
                          safeBottom: view.safeAreaInsets.bottom)

        var legs = FilmLightLegs(offset: light.convert(CGPoint.zero, from: view))
        for index in frame.lineTips.indices where index < flight.route.legs.count && index < supports.shares.count {
            addLeg(index, of: frame, camera: camera, now: now, to: &legs)
        }
        var ring = landingRing(time: time, legs: legs)
        let offset = legs.offset
        func cg(_ point: FilmLightTrace.Point) -> CGPoint { CGPoint(x: point.x + offset.x, y: point.y + offset.y) }

        var run = frame.run.map { going in
            FilmLightRun(bright: stretch(from: going.middle, to: going.head, camera: camera, now: now).map { $0.map(cg) },
                         faint: stretch(from: going.tail, to: going.middle, camera: camera, now: now).map { $0.map(cg) },
                         head: runPoint(going.head, camera: camera, now: now).map(cg), light: going.light)
        }
        let cleanStartDive = flight.combined && time >= 0 && time < (flight.visits.first?.open ?? 0)
        if run == nil, !cleanStartDive, let ride = frame.ride {
            run = rideRun(ride, camera: camera, time: time, offset: offset)
            if ring == nil, let opened = ride.burst, let center = ridePoint(ride.origin, camera: camera) {
                ring = FilmLightRing(center: CGPoint(x: center.x + offset.x, y: center.y + offset.y),
                                     radius: 12 + 90 * (1 - pow(1 - opened, 3)), opacity: 0.9 * (1 - opened))
            }
        }
        if run == nil {
            run = growingCometRun(frame, legs: legs, camera: camera, time: time, now: now, offset: offset)
        }
        let running = flight.runTime.map { time >= $0.lowerBound } == true
        let hot = flight.ride && time < (flight.openingDescent?.upperBound ?? 0) + FilmLight.ringSeconds
        let dots = placeDots(frame, camera: camera, now: now, offset: offset)
        light.show(
            solid: legs.solid,
            fading: legs.fading,
            fadingOpacity: legs.fadingOpacity,
            head: legs.head,
            ring: ring,
            run: run,
            photos: photoFrames(),
            feet: running ? feet() : [],
            tint: lineTint(time: time),
            hot: hot,
            dots: dots,
            activeSolidIndex: legs.activeSolidIndex
        )
        #if DEBUG
        noteLight(frame, camera: camera, legs: legs, since: started)
        if let run { lightHead = run.head }
        #endif
    }

    /// Single-pass arc-length comet excitation parameters (`v6.2`) modulated directly inside `filmLightFragment`
    /// with zero duplicate polyline overdraw.
    private func growingCometRun(_ frame: FilmFrame, legs: FilmLightLegs, camera: FilmCamera, time: Double,
                                 now: Double, offset: CGPoint) -> FilmLightRun? {
        guard !flight.calm, frame.pen != nil, let head = legs.head else { return nil }
        guard let active = frame.lineTips.indices.first(where: { idx in
            idx < flight.route.legs.count && idx < supports.shares.count
                && frame.lineTips[idx] > 0.015 && frame.lineTips[idx] < 0.998
                && frame.lineOpacities[idx] >= 0.99
        }) else { return nil }
        let tip = frame.lineTips[active]
        let strength = 0.82 * min(tip / 0.06, 1) * min((1 - tip) / 0.04, 1)
        guard strength > 0.01 else { return nil }
        return FilmLightRun(bright: [], faint: [], head: head, light: strength,
                            size: 1.10, isCometWake: true)
    }

    private func updateFloatingCardHoles(_ frame: FilmFrame) {
        guard let card = frame.postcard, card.growth > 0.02,
              view.bounds.width > 0, view.bounds.height > 0,
              let origin = point(ofStop: card.stop) else {
            if !light.cardHoles.isEmpty { light.cardHoles = [] }
            return
        }
        let bottomClear = Double(view.safeAreaInsets.bottom + FilmAtmosphereView.attributionClearance + 12)
        let normal = passFreeNormal(ofStop: card.stop, origin: origin, preferLeft: card.left, screen: view.bounds.size)
        let pose = FilmStopFanLayout.boomerangPose(
            progress: card.progress,
            into: card.into,
            origin: (Double(origin.x), Double(origin.y)),
            freeNormal: normal,
            above: passHoversAbove(ofStop: card.stop, origin: origin, screen: view.bounds.size),
            screen: (Double(view.bounds.width), Double(view.bounds.height)),
            clear: (top: FilmPostcardLayer.top, bottom: bottomClear)
        )
        guard pose.opacity > 0.12 else {
            if !light.cardHoles.isEmpty { light.cardHoles = [] }
            return
        }
        let box = CGRect(x: pose.rect.x, y: pose.rect.y, width: pose.rect.width, height: pose.rect.height)
        light.cardHoles = [light.convert(box, from: view)]
    }

    private func addLeg(_ index: Int, of frame: FilmFrame, camera: FilmCamera, now: Double, to legs: inout FilmLightLegs) {
        let tip = frame.lineTips[index], opacity = frame.lineOpacities[index]
        if flight.combined, opacity < 0.999 { return }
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
            let isHeadRun = growing && last.share == tip && legs.head == nil
            if isHeadRun { legs.head = cg(last) }
            if tip >= 1, last.share >= 1, let stop = between.to { legs.ends[stop] = cg(last) }
            let start = first.share <= 0 ? markerRadius(between.from, frame: frame) : 0
            let end = last.share >= 1 ? markerRadius(between.to, frame: frame) : 0
            guard let trimmed = run.trimmed(start: start, end: end) else { continue }
            #if DEBUG
            legs.points += trimmed.points.count
            #endif
            if isHeadRun, opacity >= 0.999 { legs.activeSolidIndex = legs.solid.count }
            legs.add(trimmed.points.map(cg), opacity: opacity)
        }
    }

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

    private func lineTint(time: Double) -> UIColor? {
        guard tonesLine, let tone = flight.lineTone(at: time) else { return nil }
        let a = tint(ofStop: tone.from), b = tint(ofStop: tone.to)
        return isLight ? Self.mixed(a, b, share: tone.share) : Self.mixedRGB(a, b, share: tone.share)
    }

    private func tint(ofStop stop: Int) -> UIColor {
        let hues = flight.combined ? latchedHues : pictures.hues
        guard let hue = hues[stop] else { return FilmStyle.warmLine }
        if isLight {
            return UIColor(hue: hue, saturation: 0.7, brightness: 0.85, alpha: 1)
        }
        let raw = UIColor(hue: hue, saturation: 0.46, brightness: 1.0, alpha: 1)
        return Self.mixedRGB(FilmStyle.warmLine, raw, share: 0.26)
    }

    private static func mixedRGB(_ a: UIColor, _ b: UIColor, share: Double) -> UIColor {
        let t = CGFloat(min(max(share, 0), 1))
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        guard a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1),
              b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2) else { return t < 0.5 ? a : b }
        return UIColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t, alpha: 1)
    }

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

    private func runPoint(_ at: FilmRun.Spot, camera: FilmCamera, now: Double) -> FilmLightTrace.Point? {
        guard flight.route.legs.indices.contains(at.leg), at.leg < supports.shares.count else { return nil }
        let shares = supports.shares[at.leg]
        let lifts = FilmLight.lifted(supports.freshLifts(at.leg, now: now), shares: shares)
        return spot(flight.route.legs[at.leg].point(along: at.along), lift: FilmLight.lift(at: at.along, lifts: lifts, shares: shares),
                    share: at.along, camera: camera)
    }

    private func photoFrames() -> [CGRect] {
        let midX = light.bounds.midX, midY = light.bounds.midY
        let boxes: [CGRect] = stops.indices.compactMap { index in
            guard markers[index].kind == .photo, markers[index].opacity > 0.3,
                  constellationShare(index) < 0.65,
                  !isAway(index) || stemShows(index) > 0.15,
                  let marker = mark(ofStop: index) else { return nil }
            let clearance = CGFloat(FilmLight.photoClearance)
            let box = light.convert(marker.photoFrame, from: marker).insetBy(dx: -clearance, dy: -clearance)
            guard light.bounds.insetBy(dx: -40, dy: -40).intersects(box) else { return nil }
            return box
        }
        if boxes.count <= 4 { return boxes }
        return Array(boxes.sorted {
            hypot($0.midX - midX, $0.midY - midY) < hypot($1.midX - midX, $1.midY - midY)
        }.prefix(4))
    }

    private func feet() -> [FilmFoot] {
        stops.indices.compactMap { index in
            let marker = markers[index]
            guard hasMapStem(index), marker.kind == .photo, marker.lift > 0,
                  let stop = mark(ofStop: index) else { return nil }
            let remains = flight.lineupFades ? stemShows(index) : (1 - (leaving.indices.contains(index) ? leaving[index] : 0))
            return FilmFoot(point: light.convert(stop.footPoint, from: stop), strength: min(marker.lift, 1) * marker.opacity * remains)
        }
    }

    private func rideRun(_ ride: FilmRideLight, camera: FilmCamera, time: Double, offset: CGPoint) -> FilmLightRun? {
        guard let head = ridePoint(ride.head, camera: camera) else { return nil }
        var shift = CGPoint.zero
        if let landing = flight.openingDescent?.upperBound, let first = flight.stops.first, let marker = point(ofStop: 0),
           let seen = lens.project(first.coordinate, height: first.height, camera: camera) {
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
        let split = max(2, placed.count * 2 / 5)
        let bright = placed.count > 1 ? [Array(placed.prefix(split))] : []
        let faint = placed.count > split ? [Array(placed[(split - 1)...])] : []
        return FilmLightRun(bright: bright, faint: faint, head: placed.first, light: ride.light, size: ride.size)
    }

    static let rideSettle = 0.45

    private func ridePoint(_ spot: FilmRideLight.Spot, camera: FilmCamera) -> CGPoint? {
        lens.project(spot.coordinate, height: spot.height, camera: camera).map { CGPoint(x: $0.x, y: $0.y) }
    }

    func spot(_ coordinate: GeoCoordinate, lift: FilmLight.Lift, share: Double, camera: FilmCamera) -> FilmLightTrace.Point? {
        guard flight.lens.isAheadOfNearPlane(coordinate, height: camera.aim, camera: camera),
              flight.lens.project(coordinate, camera: camera) != nil,
              let point = held(coordinate, apple: lifted(coordinate, by: lift)), point.y > -view.bounds.height * 0.42 else { return nil }
        return FilmLightTrace.Point(share: share, x: Double(point.x), y: Double(point.y))
    }

    /// Where Apple's map has a point of the line, lifted onto its ground.
    private func lifted(_ coordinate: GeoCoordinate, by lift: FilmLight.Lift) -> CGPoint? {
        let point = view.convert(CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude), toPointTo: view)
        guard point.x.isFinite, point.y.isFinite else { return nil }
        return CGPoint(x: Double(point.x) + lift.x, y: Double(point.y) + lift.y)
    }

    private func markerRadius(_ stop: Int?, frame: FilmFrame) -> Double {
        guard let stop else { return houseOpacity > 0.3 ? 12 : 0 }
        guard frame.markers.indices.contains(stop), frame.markers[stop].opacity > 0.3 else { return 0 }
        guard frame.markers[stop].kind == .photo else { return 7 }
        let up = min(max(frame.markers[stop].lift, 0), 1)
        let photoRadius = Double(FilmPictures.roundSide) / 2 + 1
        guard hasMapStem(stop) else {
            return photoRadius * (1 - up) + 7 * up
        }
        if editorialFinale.keepsMapVisible, isAway(stop) {
            let node = 1 - stemShows(stop)
            return 2 * (1 - node) + 7 * node
        }
        return photoRadius * (1 - up) + 2 * up
    }

    #if DEBUG
    private func noteLight(_ frame: FilmFrame, camera: FilmCamera, legs: FilmLightLegs, since: Double) {
        let milliseconds = (CACurrentMediaTime() - since) * 1_000
        lightNotes.read = legs.read
        lightNotes.points = legs.points
        lightNotes.milliseconds = milliseconds
        lightNotes.slowest = max(lightNotes.slowest, milliseconds)
        lightHead = legs.head
        guard frame.mapShows, let pen = frame.pen, flight.lens.shows(pen, camera: camera, margin: 0.05) else { return }
        lightNotes.growing += 1
        if legs.head == nil { lightNotes.missing += 1 } else if legs.solid.isEmpty && legs.fading.isEmpty { lightNotes.underMarker += 1 }
    }
    #endif
}

struct FilmLightLegs {
    let offset: CGPoint
    var solid: [[CGPoint]] = []
    var fading: [[CGPoint]] = []
    var fadingOpacity = 0.0
    var head: CGPoint?
    var activeSolidIndex: Int?
    var ends: [Int: CGPoint] = [:]
    #if DEBUG
    var read = 0
    var points = 0
    #endif

    mutating func add(_ piece: [CGPoint], opacity: Double) {
        if opacity >= 0.999 {
            solid.append(piece)
        } else {
            fading.append(piece)
            fadingOpacity = max(fadingOpacity, opacity)
        }
    }
}
