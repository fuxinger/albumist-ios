import Foundation
import AlbumistCore

/// The way by car between two places of the trip, for the light and the camera of the film (Fuchs 22.12.2026: „Kann sich die
/// Leicht Linien nicht durch allen Straßen schlängeln? Also die schnellste Auto Strecke von einen Punkt zum anderen?“). Apple's
/// map gives it as points on the road (the app, `FilmRoads`); here they lie evenly along the way, from the one place to the road,
/// along it and on to the other place.
///
/// The light runs right on the road. The camera and the line on the screen take the road softened: each point the middle of a
/// stretch of it around itself (`point(_:soft:)`), so far up the line keeps the great bends and loses the small ones, and the
/// camera glides where the road winds. Softened in the same way for every width, without a step as the width changes.
public struct FilmRoad: Hashable, Sendable {
    /// The whole way in metres.
    public let length: Double
    /// Metres from one point to the next.
    let step: Double
    private let origin: GeoCoordinate
    /// How far north and east of `origin` each point lies, in degrees; east runs on past 180°.
    private let north: FilmRoadTrack
    private let east: FilmRoadTrack

    /// The points lie this far apart, on a very long way as far as `mostPoints` need.
    static let spacing = 10.0
    static let mostPoints = 8_192
    /// Places nearer than this have no road in the film: the camera hardly leaves the one before it is at the other.
    static let shortest = 800.0
    /// The road may begin and end this far beside the places: a share of the straight way, at least and at most so many metres.
    static let besideShare = 0.08, besideLeast = 400.0, besideMost = 3_000.0
    /// It may be this much longer than the straight way. Round a bay or over a pass it is; more is another place, or a mistake.
    static let longestDetour = 2.6, longerAnyway = 1_000.0

    /// The road along `way`, points in the order they are driven; nil where it is no plausible way from `from` to `to`, past the places
    /// `vias`: the film then keeps the straight line.
    public init?(_ way: [GeoCoordinate], from: GeoCoordinate, to: GeoCoordinate, past vias: [GeoCoordinate] = []) {
        var road: [GeoCoordinate] = []
        for point in way {
            guard point.latitude.isFinite, point.longitude.isFinite, abs(point.latitude) <= 90, abs(point.longitude) <= 180 else { return nil }
            if let last = road.last, GeoMath.distance(last, point) < 0.5 { continue }
            road.append(point)
        }
        guard road.count >= 2 else { return nil }
        let straight = GeoMath.distance(from, to)
        let beside = min(max(Self.besideShare * straight, Self.besideLeast), Self.besideMost)
        guard straight >= Self.shortest, GeoMath.distance(from, road[0]) <= beside, GeoMath.distance(road[road.count - 1], to) <= beside
        else { return nil }
        let corners = [from] + road + [to]
        var reached = [0.0]
        for (a, b) in zip(corners, corners.dropFirst()) { reached.append(reached[reached.count - 1] + GeoMath.distance(a, b)) }
        length = reached[reached.count - 1]
        let past = zip([from] + vias, vias + [to]).reduce(0) { $0 + GeoMath.distance($1.0, $1.1) }
        guard length <= Self.longestDetour * past + Self.longerAnyway else { return nil }
        let steps = min(max(Int((length / Self.spacing).rounded(.up)), 2), Self.mostPoints - 1)
        step = length / Double(steps)
        origin = from
        var north: [Double] = [], east: [Double] = [], corner = 0, turned = 0.0
        // How far east of `from` each corner lies, on past 180° where the road crosses the date line.
        let easts = corners.indices.map { index -> Double in
            guard index > 0 else { return 0 }
            turned += (corners[index].longitude - corners[index - 1].longitude).remainder(dividingBy: 360)
            return turned
        }
        for index in 0...steps {
            let wanted = min(Double(index) * step, length)
            while corner + 2 < corners.count, reached[corner + 1] < wanted { corner += 1 }
            let span = reached[corner + 1] - reached[corner], share = span > 0 ? min(max((wanted - reached[corner]) / span, 0), 1) : 0
            let one = corners[corner], next = corners[corner + 1]
            north.append(one.latitude + (next.latitude - one.latitude) * share - from.latitude)
            east.append(easts[corner] + (easts[corner + 1] - easts[corner]) * share)
        }
        self.north = FilmRoadTrack(north)
        self.east = FilmRoadTrack(east)
    }

    /// The point `along` (0 ... 1) of the way; `soft`: the middle of the road up to so many metres before and after it, the nearer
    /// ones counting more. Towards its ends less and less far, so the road stays at its places, however soft.
    public func point(_ along: Double, soft: Double = 0) -> GeoCoordinate {
        let place = line(along, soft: soft)
        return GeoCoordinate(latitude: place.latitude, longitude: MapHome.normalizedLongitude(place.longitude))
    }

    /// The same with its longitude running on past 180°, as a line on the map does (`FilmRoute.Leg.line(along:)`).
    func line(_ along: Double, soft: Double = 0) -> GeoCoordinate {
        let last = Double(north.count - 1), at = min(max(along, 0), 1) * last
        let reach = max(soft, 0) / step, end = min(at, last - at)
        let near = reach > 0 ? min(end / (2 * reach), 1) : 0, side = reach * near * (2 - near)
        return GeoCoordinate(latitude: origin.latitude + north.value(at: at, side: side),
                             longitude: origin.longitude + east.value(at: at, side: side))
    }

    /// The share of the way where the road passes nearest to `place`, from `share` on: the light shows a dot there for a place the
    /// trip passed.
    func nearest(to place: GeoCoordinate, from share: Double = 0) -> Double {
        let last = north.count - 1, first = min(Int((share * Double(last)).rounded(.up)), last)
        func away(_ index: Int) -> Double { GeoMath.distance(point(Double(index) / Double(last)), place) }
        let coarse = max(last / 512, 1)
        let near = stride(from: first, through: last, by: coarse).min { away($0) < away($1) } ?? last
        let best = (max(near - coarse, first)...min(near + coarse, last)).min { away($0) < away($1) } ?? near
        return Double(best) / Double(last)
    }
}

/// One coordinate of a road along evenly spaced points, straight between them, with its sums, so the middle of any stretch is
/// found in the same few steps however long the stretch is.
private struct FilmRoadTrack: Hashable, Sendable {
    private let values: [Double]
    /// The area under the track up to each point, and the area under that.
    private let sums: [Double]
    private let doubles: [Double]

    var count: Int { values.count }

    init(_ values: [Double]) {
        self.values = values
        var sums = [0.0], doubles = [0.0]
        for (a, b) in zip(values, values.dropFirst()) {
            doubles.append(doubles[doubles.count - 1] + sums[sums.count - 1] + a / 2 + (b - a) / 6)
            sums.append(sums[sums.count - 1] + (a + b) / 2)
        }
        self.sums = sums
        self.doubles = doubles
    }

    /// The track at `x` (in points), the middle of `side` points before and after it, less the farther from `x`.
    func value(at x: Double, side: Double) -> Double {
        guard side > 1e-3 else { return value(x) }
        // From the sums of the whole track, a short stretch far along it would be the small difference of large numbers.
        let from = side > 4 ? nil : place(x - side).index
        func area(_ x: Double) -> Double { from.map { doubleSum(x, from: $0) } ?? doubleSum(x) }
        let middle = (area(x + side) - 2 * area(x) + area(x - side)) / (side * side)
        return middle + (from.map { values[$0] } ?? 0)
    }

    private func value(_ x: Double) -> Double {
        let (index, share) = place(x)
        return values[index] + (values[index + 1] - values[index]) * share
    }

    private func doubleSum(_ x: Double) -> Double {
        let (index, share) = place(x)
        return doubles[index] + share * (sums[index] + share * (values[index] / 2 + share * (values[index + 1] - values[index]) / 6))
    }

    /// The area under the area from point `first` on, of the track less its value there.
    private func doubleSum(_ x: Double, from first: Int) -> Double {
        let (last, share) = place(x), base = values[first]
        var area = 0.0, whole = 0.0
        func add(_ index: Int, _ part: Double) {
            let a = values[index] - base, slope = values[index + 1] - values[index]
            whole += part * (area + part * (a / 2 + part * slope / 6))
            area += part * (a + part * slope / 2)
        }
        for index in first..<max(last, first) { add(index, 1) }
        if last >= first { add(last, share) }
        return whole
    }

    private func place(_ x: Double) -> (index: Int, share: Double) {
        let at = min(max(x, 0), Double(values.count - 1)), index = min(Int(at), values.count - 2)
        return (index, at - Double(index))
    }
}
