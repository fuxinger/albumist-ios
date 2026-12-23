import Foundation
import AlbumistCore

/// The combined film (film review 4.12.2026, „Gesamtfilm“): the first seconds, before the paper draws the route. The
/// first photo of the first place fills the screen, breathing a little towards what the eye goes to first, then draws
/// back into a warm point of light where that place lies on the paper, where the light then starts to draw the route
/// („Foto als Tür“: the first own photo at 0 s instead of after 10 to 14 s of paper and map).
public struct FilmColdOpen: Hashable, Sendable {
    /// How much the photo shows.
    public var photo: Double
    /// How far it has breathed in (0 ... 1; the app scales it by `TripFlight.coldBreath` towards its focus).
    public var breath: Double
    /// How far it has drawn back, eased: 0 the whole screen, 1 the point of light at the first place on the paper.
    public var retreat: Double
    /// The warm point of light it draws back into, until the light that draws the route takes over there.
    public var glow: Double
}

/// The short beginnings of the combined film that Fuchs compares (film review 4.12.2026, decision 3: „Bisheriger
/// Lichtritt als Referenz, gestraffter Lichtritt, Foto als unmittelbarer Einstieg mit anschließender Reisezeichnung,
/// kombinierte Fassung“; the old ride is the film with `ride` alone).
public enum FilmBeginning: Hashable, Sendable {
    /// The combined film's own: the first place's photo, the paper, the camera riding the light round the route.
    case photoAndRide
    /// The ride without idling (`PaperTimes.tight`): no photo first.
    case tightRide
    /// The photo first, then the paper (`PaperTimes.photoFirst`); no ride: the camera sinks to the first place.
    case photoThenDrawing
}

/// The way the light takes from the trip's name to the first stop in the combined film (film review 4.12.2026: „der Weg
/// zu Ort 1 im Bogen außen um die Route, kreuzt sie nicht“; in the ride the light crossed the route at 6.85 s): a curve
/// bowed away from the route, which the camera rides on as it sinks (`FilmFlight.arc`).
struct FilmRideArc: Sendable {
    /// The curve from the name's place to the first stop, evenly spaced along its length.
    let points: [GeoCoordinate]
    /// The camera sets off at `start` and is on the curve `catching` seconds later.
    let start: Double
    let catching: Double

    /// The place `along` (0 ... 1) of the curve.
    func point(_ along: Double) -> GeoCoordinate {
        guard points.count > 1 else { return points.first ?? GeoCoordinate(latitude: 0, longitude: 0) }
        let x = min(max(along, 0), 1) * Double(points.count - 1)
        let index = min(Int(x), points.count - 2)
        return Self.between(points[index], points[index + 1], x - Double(index))
    }

    /// The point the camera looks at, at `t` and `along` of its way: from the straight way's point (`straight`) onto the
    /// curve within `catching`, so it never jumps.
    func center(at t: Double, along: Double, straight: GeoCoordinate) -> GeoCoordinate {
        Self.between(straight, point(along), TripFlight.ramp(t, from: start, seconds: catching))
    }

    /// The curve from `from` (else from where it starts) to `to`: moved there at its ends, less the farther from them.
    func leading(from: GeoCoordinate? = nil, to: GeoCoordinate) -> FilmRideArc {
        guard points.count > 1, let first = points.first, let last = points.last, (from ?? first) != first || to != last else { return self }
        func aside(_ a: GeoCoordinate, _ b: GeoCoordinate) -> (north: Double, east: Double) {
            (b.latitude - a.latitude, (b.longitude - a.longitude + 540).truncatingRemainder(dividingBy: 360) - 180)
        }
        let start = aside(first, from ?? first), end = aside(last, to)
        let moved = points.indices.map { index -> GeoCoordinate in
            let share = Double(index) / Double(points.count - 1), point = points[index]
            return GeoCoordinate(latitude: point.latitude + start.north * (1 - share) + end.north * share,
                                 longitude: point.longitude + start.east * (1 - share) + end.east * share)
        }
        return FilmRideArc(points: moved, start: self.start, catching: catching)
    }

    /// `share` of the way from `a` to `b`, the short way round, also across the date line.
    static func between(_ a: GeoCoordinate, _ b: GeoCoordinate, _ share: Double) -> GeoCoordinate {
        let east = (b.longitude - a.longitude + 540).truncatingRemainder(dividingBy: 360) - 180
        var longitude = a.longitude + east * share
        if longitude > 180 { longitude -= 360 } else if longitude < -180 { longitude += 360 }
        return GeoCoordinate(latitude: a.latitude + (b.latitude - a.latitude) * share, longitude: longitude)
    }
}

extension TripFlight {
    // MARK: The combined film (film review 4.12.2026, „Gesamtfilm“)

    /// „0,0–1,5 Erstes Foto von Ort 1 bildfüllend, ganz leichtes Aufatmen (≤ 3 % zum Blickfang); 1,5–2,3 Das Foto zieht
    /// sich in einen warmen Lichtpunkt an seiner Stelle auf dem Papier zurück“, in seconds from the paper's first frame;
    /// the point of light glows up as the photo gets there and gives way to the light that draws the route.
    public static let coldBreath = 0.03
    static let coldStands = 1.5
    static let coldRetreat = 0.8
    static let coldGlowIn = 0.4
    static let coldGlowOut = 0.3

    /// The combined film's first seconds at `t` (the film's time): nil once the photo has gone into the light, and in
    /// every other film.
    func coldOpen(at t: Double) -> FilmColdOpen? {
        guard opensOnPhoto else { return nil }
        let times = paperTimes, since = t + times.seconds
        let back = Self.coldStands + Self.coldRetreat
        guard since < times.drawFrom + Self.lightFadeIn + Self.coldGlowOut else { return nil }
        let retreat = FlightPace.smootherstep((since - Self.coldStands) / Self.coldRetreat)
        let glow = Self.ramp(since, from: back - Self.coldGlowIn, seconds: Self.coldGlowIn)
            * (1 - Self.ramp(since, from: times.drawFrom + Self.lightFadeIn, seconds: Self.coldGlowOut))
        return FilmColdOpen(photo: since < back ? 1 : 0, breath: FlightPace.smoothstep(since / back), retreat: retreat, glow: glow)
    }

    /// Whether the film opens on its first place's photo (`coldOpen`): the combined film, but for its tight ride.
    public var opensOnPhoto: Bool { combined && beginning != .tightRide && opening != .album }

    /// The high point by the trip's own numbers (film review 4.12.2026, decision 9: „Höhepunkt nur mit belegtem Satz“): the
    /// place with the most photos, from three places on, and only when no other place has as many (a tie: no high point
    /// and no line „Hier hast du die meisten Fotos gemacht“). `photos`: each stop's number of photos.
    public static func highPoint(photos: [Int]) -> Int? {
        guard photos.count >= 3, let most = photos.max(), most > 0, photos.filter({ $0 == most }).count == 1 else { return nil }
        return photos.firstIndex(of: most)
    }

    /// The combined film's line tone (`lineTone(at:)`): it changes only while a photo covers the whole map, and stays the
    /// same in each flight (film review 4.12.2026: the tone changing in flight ran through greens for about 1.5 s in one
    /// change of four, the drawn map's own colour). From the photo on, the line has the next landing's tone, so in each
    /// flight it has the tone of the photo it goes to; a side place passed changes nothing.
    func coveredTone(at t: Double) -> FilmLineTone? {
        let landings = visits.indices.filter { visits[$0].pass == nil }
        guard let last = landings.last else { return nil }
        for (order, stop) in landings.enumerated() {
            let visit = visits[stop]
            if t < visit.full { return FilmLineTone(from: stop, to: stop, share: 1) }
            let next = order + 1 < landings.count ? landings[order + 1] : stop
            if t < visit.shrink {
                return FilmLineTone(from: stop, to: next, share: Self.ramp(t, from: visit.full, seconds: visit.shrink - visit.full))
            }
        }
        return FilmLineTone(from: last, to: last, share: 1)
    }

    /// The combined film's row of photos at the end (film review 4.12.2026, decision 10: „in Reisereihenfolge, Ort 1
    /// links … Damit sich die Fotos nicht kreuzen, blenden sie kurz aus und reihen sich nacheinander ein“): each photo
    /// fades out on its stem and in at its place in the row, in the trip's order, `lineupFadeStagger` apart, each in
    /// `lineupFadeSeconds`; it is gone in between, so no photo crosses another's way.
    static let lineupFadeSeconds = 0.8
    static let lineupFadeStagger = 0.18
    /// Out on the stem up to this share of its way, in at its place from 1 minus it.
    static let lineupFadeOut = 0.45

    /// How strongly stop `index`'s photo shows on its stem and at its place in the row at `t` (`lineupFades`).
    public func lineupLook(_ index: Int, at t: Double) -> (stem: Double, row: Double) {
        let share = lineup(index, at: t)
        guard lineupFades else { return (share > 0 ? 0 : 1, share > 0 ? 1 : 0) }
        return Self.fadeLook(share)
    }

    /// How strongly a photo `share` of its way into the row (`FilmFrame.lineup`) shows on its stem and at its place, when
    /// the row fades its photos in (`lineupFades`).
    public static func fadeLook(_ share: Double) -> (stem: Double, row: Double) {
        guard share > 0 else { return (1, 0) }
        let out = lineupFadeOut
        return (1 - FlightPace.smoothstep(share / out), FlightPace.smoothstep((share - (1 - out)) / out))
    }

    /// Whether the row fades its photos in (the combined film) instead of moving them along their way.
    public var lineupFades: Bool { combined && lineupPhotos }

    // MARK: The way of the light to the first stop

    /// The curve's pieces before it is spaced evenly, and the points it keeps.
    static let arcPieces = 96
    static let arcPoints = 64
    /// The bows tried, as shares of the straight way from the name to the first stop (the curve's control point that far
    /// off its middle): the smallest that keeps off the route, on the side away from it first; never straight, so it
    /// reads as a curve.
    static let arcBows = [0.25, 0.4, 0.6, 0.9, 1.3, 1.8]
    /// Up to this share of the curve it keeps at least `arcClearance` of the straight way's length off the route; after
    /// it, near the first stop, it only never crosses it.
    static let arcClear = 0.85
    static let arcClearance = 0.05
    /// The camera rides the curve only where the ground runs no faster than in the flights (screen heights a second), or
    /// no faster than on the straight way: a curve much longer than the straight way (the first place on the far side of
    /// the route from the name) is left to the straight way of the ride (measured 4.12.2026: Tuscany the other way round
    /// 1.48 against 0.73 straight, Copenhagen–Paris 1.35 against 0.98).
    static let arcGround = 0.5

    /// The curve from `origin` (where the name flashes up) to the first stop that keeps off the route (`FilmRideArc`); nil
    /// where none of the bows tried does, or the two are the same place: then the light flies straight as in the ride.
    static func rideArc(from origin: GeoCoordinate, stops: [Stop], route: FilmRoute, start: Double) -> FilmRideArc? {
        guard let first = stops.first else { return nil }
        let latitude = origin.latitude * .pi / 180
        let metres = 111_195.0
        func flat(_ c: GeoCoordinate) -> (x: Double, y: Double) {
            let east = (c.longitude - origin.longitude + 540).truncatingRemainder(dividingBy: 360) - 180
            return (east * cos(latitude) * metres, (c.latitude - origin.latitude) * metres)
        }
        func round(_ p: (x: Double, y: Double)) -> GeoCoordinate {
            var longitude = origin.longitude + p.x / (cos(latitude) * metres)
            if longitude > 180 { longitude -= 360 } else if longitude < -180 { longitude += 360 }
            return GeoCoordinate(latitude: origin.latitude + p.y / metres, longitude: longitude)
        }
        var line = [flat(first.coordinate)]
        for leg in route.legs.prefix(stops.count - 1) {
            line += (1...paperPieces).map { flat(leg.point(along: Double($0) / Double(paperPieces))) }
        }
        let end = flat(first.coordinate)
        let length = hypot(end.x, end.y)
        guard length > 1, line.count > 1 else { return nil }
        let middle = (x: end.x / 2, y: end.y / 2)
        let centre = (x: line.map(\.x).reduce(0, +) / Double(line.count), y: line.map(\.y).reduce(0, +) / Double(line.count))
        // The side away from the route: where the straight way's middle lies from the route's middle.
        var normal = (x: -end.y / length, y: end.x / length)
        if normal.x * (middle.x - centre.x) + normal.y * (middle.y - centre.y) < 0 { normal = (-normal.x, -normal.y) }
        for bow in arcBows {
            for side in [1.0, -1.0] {
                let control = (x: middle.x + normal.x * bow * length * side, y: middle.y + normal.y * bow * length * side)
                let curve = (0...arcPieces).map { piece -> (x: Double, y: Double) in
                    // From the name's place (the plane's origin) by the control point to the first stop.
                    let u = Double(piece) / Double(arcPieces), b = 2 * u * (1 - u), c = u * u
                    return (b * control.x + c * end.x, b * control.y + c * end.y)
                }
                guard keepsOff(curve, line: line, clearance: arcClearance * length, end: end) else { continue }
                return FilmRideArc(points: evenly(curve, count: arcPoints).map(round), start: start, catching: rideCatch)
            }
        }
        return nil
    }

    /// Whether `curve` (from the name to the first stop, `end`) keeps `clearance` off `line` up to `arcClear` of its
    /// pieces and never crosses it, except where both meet at the first stop.
    static func keepsOff(_ curve: [(x: Double, y: Double)], line: [(x: Double, y: Double)], clearance: Double,
                         end: (x: Double, y: Double)) -> Bool {
        let near = Int(Double(curve.count - 1) * arcClear)
        for point in curve.prefix(near + 1) where distance(point, to: line) < clearance { return false }
        for index in curve.indices.dropLast() {
            for piece in line.indices.dropLast() {
                guard let cross = crossing(curve[index], curve[index + 1], line[piece], line[piece + 1]) else { continue }
                if hypot(cross.x - end.x, cross.y - end.y) > clearance { return false }
            }
        }
        return true
    }

    /// The least distance from `point` to the polyline `line`.
    static func distance(_ point: (x: Double, y: Double), to line: [(x: Double, y: Double)]) -> Double {
        var least = Double.infinity
        for index in line.indices.dropLast() {
            let a = line[index], b = line[index + 1]
            let dx = b.x - a.x, dy = b.y - a.y, span = dx * dx + dy * dy
            let k = span > 0 ? min(max(((point.x - a.x) * dx + (point.y - a.y) * dy) / span, 0), 1) : 0
            least = min(least, hypot(point.x - a.x - k * dx, point.y - a.y - k * dy))
        }
        return least
    }

    /// Where the pieces a–b and c–d cross, if they do.
    static func crossing(_ a: (x: Double, y: Double), _ b: (x: Double, y: Double), _ c: (x: Double, y: Double),
                         _ d: (x: Double, y: Double)) -> (x: Double, y: Double)? {
        let r = (x: b.x - a.x, y: b.y - a.y), s = (x: d.x - c.x, y: d.y - c.y)
        let across = r.x * s.y - r.y * s.x
        guard abs(across) > 1e-12 else { return nil }
        let u = ((c.x - a.x) * s.y - (c.y - a.y) * s.x) / across
        let v = ((c.x - a.x) * r.y - (c.y - a.y) * r.x) / across
        guard u >= 0, u <= 1, v >= 0, v <= 1 else { return nil }
        return (a.x + u * r.x, a.y + u * r.y)
    }

    /// `count` points along `curve`, evenly spaced by its length.
    static func evenly(_ curve: [(x: Double, y: Double)], count: Int) -> [(x: Double, y: Double)] {
        var lengths = [0.0]
        for index in curve.indices.dropFirst() {
            lengths.append(lengths[index - 1] + hypot(curve[index].x - curve[index - 1].x, curve[index].y - curve[index - 1].y))
        }
        let total = lengths.last ?? 0
        guard total > 0, count > 1 else { return curve }
        var points: [(x: Double, y: Double)] = []
        var index = 1
        for step in 0..<count {
            let goal = total * Double(step) / Double(count - 1)
            while index < curve.count - 1, lengths[index] < goal { index += 1 }
            let span = lengths[index] - lengths[index - 1]
            let k = span > 0 ? min(max((goal - lengths[index - 1]) / span, 0), 1) : 0
            points.append((curve[index - 1].x + (curve[index].x - curve[index - 1].x) * k,
                           curve[index - 1].y + (curve[index].y - curve[index - 1].y) * k))
        }
        return points
    }
}
