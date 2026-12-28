import MapKit
import QuartzCore
import UIKit
import AlbumistCore
import AlbumistMap

/// The light line along the trip's roads (`FilmRoad`): right on the ground, on the pictures of it and on Apple's map
/// (`FilmRoadPlace`), however it rises and falls (`FilmRelief`).
extension FilmMap {
    /// How the road of leg `index` lies in this frame; nil where it runs straight. Worked out once a frame.
    private func road(_ index: Int, camera: FilmCamera, now: Double) -> FilmRoadPlace? {
        if let known = roads[index] { return known }
        guard let relief = relief?.relief, flight.route.legs.indices.contains(index), flight.route.legs[index].road != nil else { return nil }
        var place = FilmRoadPlace(index, of: flight, relief: relief, hold: hold, camera: hold?.camera ?? camera, shown: camera)
        if place.needsMarkers { place.follow(supports.places(index, now: now, on: view)) }
        roads[index] = place
        return place
    }

    /// The line of leg `index` between two shares of its way, as the screen has it: along a road close together, else at its markers.
    func line(_ index: Int, from start: Double, to end: Double, camera: FilmCamera, now: Double) -> [FilmLightTrace.Point?] {
        let leg = flight.route.legs[index]
        if isOwn, let hold { return hold.line(index, of: leg, from: start, to: end).map { onScreen($0.at, share: $0.share) } }
        if let road = road(index, camera: camera, now: now) {
            return leg.roadShares(from: start, to: end, camera: hold?.camera ?? camera, lens: lens).map { onScreen(road.point($0), share: $0) }
        }
        let shares = supports.shares[index], lifts = FilmLight.lifted(supports.freshLifts(index, now: now), shares: shares)
        func at(_ share: Double) -> FilmLightTrace.Point? {
            spot(leg.point(along: share), lift: FilmLight.lift(at: share, lifts: lifts, shares: shares), share: share, camera: camera)
        }
        return [at(start)] + shares.filter { $0 > start && $0 < end }.map(at) + (end > start ? [at(end)] : [])
    }

    /// Where the line of leg `index` lies at `along` of its way.
    func linePoint(_ index: Int, along: Double, camera: FilmCamera, now: Double) -> FilmLightTrace.Point? {
        if isOwn, let hold { return onScreen(hold.linePoint(index, of: flight.route.legs[index], along: along), share: along) }
        if let road = road(index, camera: camera, now: now) { return onScreen(road.point(along), share: along) }
        let shares = supports.shares[index], lifts = FilmLight.lifted(supports.freshLifts(index, now: now), shares: shares)
        return spot(flight.route.legs[index].point(along: along), lift: FilmLight.lift(at: along, lifts: lifts, shares: shares), share: along,
                    camera: camera)
    }

    private func onScreen(_ point: (x: Double, y: Double)?, share: Double) -> FilmLightTrace.Point? {
        guard let point, point.y > -view.bounds.height * Self.aboveScreen else { return nil }
        return FilmLightTrace.Point(share: share, x: point.x, y: point.y)
    }

    /// Where stop `index` shows, home without one: at the end of its road, so the light ends at its dot, on the pictures of the ground
    /// as `held(_:apple:)` where none leads there.
    func held(stop index: Int?, at place: GeoCoordinate, apple: @autoclosure () -> CGPoint?) -> CGPoint? {
        if isOwn, let hold { return hold.onGround(place, height: hold.ground?.height(stop: index)).map { CGPoint(x: $0.x, y: $0.y) } }
        guard let hold, let relief = relief?.relief, let end = flight.roadEnd(atStop: index) else { return held(place, apple: apple()) }
        let map = hold.share < 1 ? apple() : nil
        return hold.point(place, leg: end.leg, along: end.along, relief: relief, apple: map.map { (x: Double($0.x), y: Double($0.y)) })
            .map { CGPoint(x: $0.x, y: $0.y) }
    }

    /// The line in the frame shown last, at the same few places of its last two legs, for the report (`FilmLineWatch`).
    func lineSpots(_ frame: FilmFrame) -> [FilmLineWatch.Place: FilmLineWatch.Spot] {
        guard !isOwn, let camera = shownCamera, let last = frame.lineTips.lastIndex(where: { $0 > 0 }) else { return [:] }
        let lens = lens.apple, across = FilmRoute.Leg.scale(frame.camera, lens: lens) * lens.width, now = shownAt
        var spots: [FilmLineWatch.Place: FilmLineWatch.Spot] = [:]
        for index in max(last - 1, 0)...last where flight.route.legs.indices.contains(index) && supports.shares.indices.contains(index)
            && frame.lineOpacities[index] >= 0.999 {
            let leg = flight.route.legs[index], road = road(index, camera: camera, now: now), shares = supports.shares[index]
            let lifts = road == nil ? FilmLight.lifted(supports.freshLifts(index, now: now), shares: shares) : []
            for along in FilmLineWatch.places(upTo: frame.lineTips[index], length: leg.length, across: across) {
                let place = leg.point(along: along)
                guard let flat = lens.project(place, height: frame.camera.aim, camera: frame.camera), (0...lens.height).contains(flat.y),
                      (0...lens.width).contains(flat.x) else { continue }
                let at: FilmLightTrace.Point?, apart: Double?
                if let road {
                    at = onScreen(road.point(along), share: along)
                    apart = road.apart(at: along)
                } else {
                    let lift = FilmLight.lift(at: along, lifts: lifts, shares: shares)
                    at = spot(place, lift: lift, share: along, camera: camera)
                    let apple = hold == nil ? nil : lifted(place, by: lift).map { (x: Double($0.x), y: Double($0.y)) }
                    apart = hold.flatMap { $0.apart($0.onPictures(place), apple: apple) }
                }
                guard let at else { continue }
                spots[.init(leg: index, along: along)] = .init(x: at.x - flat.x, y: at.y - flat.y, apart: apart)
            }
        }
        return spots
    }

    /// While the film loads: whether the hidden map has to stay in this view until its markers tell how high the ground lies there.
    func readsRelief(at now: Double) -> Bool {
        guard let shownCamera else { return false }
        return relief?.reads(shownCamera, on: self, at: now) ?? false
    }
}

/// The invisible markers along the trip's roads while the film loads: Apple's map lifts them onto its ground, and where they stand
/// in the hidden map's views tells how high it lies (`FilmRelief`).
@MainActor
final class FilmReliefMarkers {
    private(set) var relief: FilmRelief
    private var markers: [FilmSupportAnnotation]
    /// The view that is read, since when the map has drawn it, and where the markers stand and since when.
    private var view: FilmCamera?
    private var since = 0.0
    private var places: [Int: CGPoint] = [:]
    private var steadySince = 0.0
    #if DEBUG
    private(set) var note = (views: 0, unsteady: 0, seconds: 0.0)
    /// Per view read, for the log: how many markers counted, stood there from another view, did not fit (and how far off the farthest
    /// stood, in points) or were cliffs (`FilmReliefReading`).
    private(set) var readings: [String] = []
    #endif

    /// The markers stand on their ground when none has moved for so long; after the longest a view counts as it is (seconds).
    static let steady = 0.2
    static let longest = 1.5
    /// Markers that stand still where they cannot stand get so long to move.
    static let patience = 0.6

    init?(_ flight: TripFlight, shots: [FilmGroundShot]) {
        relief = FilmRelief(flight, shots: shots)
        guard !relief.points.isEmpty else { return nil }
        markers = relief.points.enumerated().map { FilmSupportAnnotation(leg: -1, index: $0.offset, coordinate: $0.element) }
    }

    func put(on map: MKMapView) { map.addAnnotations(markers) }

    /// Loaded: the light has its own markers (`FilmLightSupports`).
    func remove(from map: MKMapView) {
        map.removeAnnotations(markers)
        markers = []
    }

    /// The map has drawn the view of `camera`: whether it has to stay there, until all the markers stand still and are read.
    func reads(_ camera: FilmCamera, on map: FilmMap, at now: Double) -> Bool {
        guard !markers.isEmpty, relief.wants(camera) else { return false }
        if view.map({ !FilmMap.same($0, camera) }) ?? true {
            view = camera
            since = now
            places = [:]
        }
        let here = seen(on: map.view)
        if here.count != places.count || here.contains(where: { index, at in places[index].map { hypot($0.x - at.x, $0.y - at.y) > 0.1 } ?? true }) {
            places = here
            steadySince = now
        }
        let waited = now - since, isSteady = now - steadySince >= Self.steady && waited >= Self.steady
        guard isSteady || waited >= Self.longest else { return true }
        let shown = here.mapValues { (x: Double($0.x), y: Double($0.y)) }
        // All still, but some where they cannot stand: the map has not moved them yet.
        if waited < Self.patience, !relief.reading(shown, camera: camera, lens: map.lens).isClear { return true }
        let reading = relief.read(shown, camera: camera, lens: map.lens)
        #if DEBUG
        note.views += 1
        note.seconds += waited
        if !isSteady { note.unsteady += 1 }
        readings.append(String(format: "%ld/%ld/%ld(%.0f)/%ld@%.0f/%.2f", reading.above.count, reading.outside, reading.beside.count,
                               reading.beside.max() ?? 0, reading.steep, camera.distance, waited))
        #endif
        return false
    }

    private func seen(on map: MKMapView) -> [Int: CGPoint] {
        var found: [Int: CGPoint] = [:]
        for marker in markers {
            guard let view = map.view(for: marker), let holder = view.superview else { continue }
            let at = map.convert(view.center, from: holder)
            if at.x.isFinite, at.y.isFinite, map.bounds.contains(at) { found[marker.index] = at }
        }
        return found
    }
}
