import Foundation
import AlbumistCore

/// One flight of the trip film (`TripFlight`) from one view to another: up, across and down along the smooth and
/// efficient path of van Wijk and Nuij ("Smooth and efficient zooming and panning", IEEE InfoVis 2003), the path that
/// Google Earth and Mapbox's `flyTo` take. The camera rises just enough that both ends are in view at its highest
/// point, then comes down: a long leg rises higher (Fuchs 2.12.2026: "Wahrscheinlich muss dann weiter raus gezoomt
/// werden"), but takes only a little longer, by the logarithm of its length.
///
/// The path lies on the azimuthal equidistant projection around the middle of the great circle between the ends:
/// that great circle is a straight line through the projection's centre, at its true length, so the camera flies
/// along the great circle (also across the date line) and `along` is its true share of the way.
///
/// `width` is the ground the camera sees from the top to the bottom of the screen (`FilmLens.extentPerDistance` times
/// its distance): the camera looks along the leg, so the leg runs up the screen.
///
/// A cruise (Fable 2.12.2026, idea 2 „Reiseflug: Strecke machen, dann näher“): with `cruise`, the camera rises along
/// the first half of the same curve only to that width, glides there along the way at the curve's speed at its top,
/// and comes down along the second half: low over the way instead of up to where both ends show.
public struct FlightPath: Sendable {
    public let from: GeoCoordinate
    public let to: GeoCoordinate
    public let fromWidth: Double
    public let toWidth: Double
    /// How far the path rises (van Wijk and Nuij's ρ; √2 is their middle way, Mapbox takes 1.42).
    public let rho: Double
    /// The great-circle distance between the ends, in metres; or the longer way the camera goes (`way`).
    public let length: Double
    /// The path's length in van Wijk and Nuij's measure (`S`): the time at an even pace.
    public let pathLength: Double
    /// The width asked for the glide (`cruise`), kept for the same flight over a longer way (`over(way:)`).
    let cruise: Double?
    /// Whether its way comes to rest before the zoom does: up over the whole trip, where the picture then only widens on. With both
    /// at once the ground still ran at its fastest there and stood within one frame (22.12.2026, random trips: over half the globe).
    var settles = false

    private let projection: AzimuthalEquidistantProjection
    /// The ends on the projection: a straight line through its centre.
    private let startX: Double
    private let startY: Double
    private let endX: Double
    private let endY: Double
    private let r0: Double
    /// False for a leg much shorter than the view: then the camera only zooms (and pans evenly).
    private let curved: Bool
    /// The cruise, if the path has one: its width, and where (in `pathLength`) the glide begins and ends.
    private let glide: Glide?

    private struct Glide: Sendable {
        var width: Double
        /// The curve's arguments at the ends (van Wijk and Nuij's `r`): how far down from the top each end lies.
        var rise: Double
        var fall: Double
        var begin: Double
        var end: Double
        /// The way covered rising and coming down, in metres.
        var risen: Double
        var fallen: Double
    }

    /// - Parameter cruise: the width the camera keeps on its glide over the middle of the way; `nil`, or one too high
    ///   to leave a glide (the arc reaches no higher), or too low to rise to from the ends: the plain arc.
    /// - Parameter way: the length of the way the camera goes, where it is longer than the great circle between the ends
    ///   (the big trip's leg through its places, `FilmFlight.arc`): the camera rises, glides and comes down as over a
    ///   straight way that long, so the ground runs under it as in any flight. `point(along:)` stays on the great circle.
    public init(from: GeoCoordinate, width fromWidth: Double, to: GeoCoordinate, width toWidth: Double, rho: Double,
                cruise: Double? = nil, way: Double? = nil) {
        self.from = from
        self.to = to
        self.fromWidth = max(fromWidth, 1)
        self.toWidth = max(toWidth, 1)
        self.rho = max(rho, 0.1)
        self.cruise = cruise
        let middle = GeoMath.centroid([from, to]) ?? from
        projection = AzimuthalEquidistantProjection(center: middle)
        let a = projection.project(from)
        let b = projection.project(to)
        startX = a.x
        startY = a.y
        endX = b.x
        endY = b.y
        let straight = ((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot()
        let u1 = way.map { max($0, straight) } ?? straight
        length = u1
        let w0 = self.fromWidth, w1 = self.toWidth, rho = self.rho
        if u1 < 1e-3 * min(w0, w1) {
            curved = false
            r0 = 0
            glide = nil
            pathLength = abs(log(w1 / w0)) / rho
        } else {
            curved = true
            let rho2 = rho * rho
            let b0 = (w1 * w1 - w0 * w0 + rho2 * rho2 * u1 * u1) / (2 * w0 * rho2 * u1)
            let b1 = (w1 * w1 - w0 * w0 - rho2 * rho2 * u1 * u1) / (2 * w1 * rho2 * u1)
            r0 = Self.r(b0)
            let glide = cruise.flatMap { Self.glide(width: $0, from: w0, to: w1, length: u1, rho: rho) }
            self.glide = glide
            pathLength = glide.map { $0.end + $0.fall / rho } ?? (Self.r(b1) - r0) / rho
        }
    }

    /// The cruise at `width` between ends `w0` and `w1` apart by `length`: each half of the arc from an end up to its top
    /// at `width` (where the curve runs level, `r` = 0), with the glide between at the top's speed (`width / ρ` metres
    /// per unit of `pathLength`). `nil` if an end lies as high or the halves alone would cover the way.
    private static func glide(width: Double, from w0: Double, to w1: Double, length: Double, rho: Double) -> Glide? {
        guard width > max(w0, w1) * 1.001 else { return nil }
        let rise = acosh(width / w0), fall = acosh(width / w1)
        let risen = width / (rho * rho) * tanh(rise), fallen = width / (rho * rho) * tanh(fall)
        let level = length - risen - fallen
        guard level > 0 else { return nil }
        let begin = rise / rho
        return Glide(width: width, rise: rise, fall: fall, begin: begin, end: begin + level * rho / width, risen: risen, fallen: fallen)
    }

    /// `log(-b + √(b² + 1))` without the cancellation of the direct form for large `b`.
    private static func r(_ b: Double) -> Double {
        b > 0 ? -log(b + (b * b + 1).squareRoot()) : log(-b + (b * b + 1).squareRoot())
    }

    /// Where the camera is at a share of the path.
    public struct Spot: Hashable, Sendable {
        /// The point it looks at.
        public var center: GeoCoordinate
        /// The ground it sees from the top to the bottom of the screen, in metres.
        public var width: Double
        /// Its share of the way from `from` to `to` (0 ... 1).
        public var along: Double
    }

    /// The camera at `share` (0 ... 1) of the path.
    public func at(_ share: Double) -> Spot {
        let k = min(max(share, 0), 1)
        let s = k * pathLength
        let along: Double
        let width: Double
        if let glide {
            let rho2 = rho * rho
            if s < glide.begin {
                let x = rho * s - glide.rise
                width = glide.width / cosh(x)
                along = glide.width / rho2 * (tanh(x) + tanh(glide.rise)) / length
            } else if s <= glide.end {
                width = glide.width
                along = (glide.risen + (s - glide.begin) * glide.width / rho) / length
            } else {
                let x = rho * (s - glide.end)
                width = glide.width / cosh(x)
                along = (length - glide.fallen + glide.width / rho2 * tanh(x)) / length
            }
            return Spot(center: point(along: min(max(along, 0), 1)), width: width, along: min(max(along, 0), 1))
        }
        // Its way comes to rest: a little ahead of the zoom, and softly to its end.
        let way = settles ? k + (1 - k) * k * k * k * k : k
        if curved {
            let w0 = fromWidth
            width = w0 * cosh(r0) / cosh(rho * s + r0)
            let u = w0 / (rho * rho) * (cosh(r0) * tanh(rho * way * pathLength + r0) - sinh(r0))
            along = min(max(u / length, 0), 1)
        } else {
            width = fromWidth * exp(log(toWidth / fromWidth) * k)
            along = way
        }
        return Spot(center: point(along: along), width: width, along: along)
    }

    /// How fast the view widens at `share`: d ln(width) / d share (negative while it comes down).
    public func zoomRate(at share: Double) -> Double {
        guard curved else { return log(toWidth / fromWidth) }
        let s = min(max(share, 0), 1) * pathLength
        if let glide {
            if s < glide.begin { return -pathLength * rho * tanh(rho * s - glide.rise) }
            if s <= glide.end { return 0 }
            return -pathLength * rho * tanh(rho * (s - glide.end))
        }
        return -pathLength * rho * tanh(rho * s + r0)
    }

    /// Whether the camera glides level over the middle of the way (`cruise`), and over which shares of the path.
    public var glideShares: ClosedRange<Double>? {
        guard let glide, pathLength > 0 else { return nil }
        return glide.begin / pathLength...glide.end / pathLength
    }

    /// The share of the path at its highest point, if that lies between the ends (not for a flight only down or up).
    public var apexShare: Double? {
        if let glide = glideShares { return (glide.lowerBound + glide.upperBound) / 2 }
        guard curved, pathLength > 0 else { return nil }
        let share = -r0 / rho / pathLength
        return share > 0.02 && share < 0.98 ? share : nil
    }

    /// The widest view on the way.
    public var highestWidth: Double {
        if let glide { return glide.width }
        guard let share = apexShare else { return max(fromWidth, toWidth) }
        return at(share).width
    }

    /// The same flight between `from` and `to`.
    func leading(from: GeoCoordinate, to: GeoCoordinate) -> FlightPath {
        guard from != self.from || to != self.to else { return self }
        return FlightPath(from: from, width: fromWidth, to: to, width: toWidth, rho: rho, cruise: cruise)
    }

    /// The same flight over a way `way` metres long (`init(from:width:to:width:rho:cruise:way:)`), gliding at `cruise`.
    func over(way: Double, cruise: Double?) -> FlightPath {
        FlightPath(from: from, width: fromWidth, to: to, width: toWidth, rho: rho, cruise: cruise, way: way)
    }

    /// The point `along` (0 ... 1) of the way on the great circle.
    public func point(along: Double) -> GeoCoordinate {
        if along <= 0 { return from }
        if along >= 1 { return to }
        return projection.unproject(x: startX + along * (endX - startX), y: startY + along * (endY - startY))
    }

    /// The compass direction of the way at `along`: where the camera looks to have the leg run up the screen.
    public func bearing(along: Double) -> Double {
        guard length > 1 else { return 0 }
        let step = min(1e-3, 50 / length)
        let a = point(along: min(max(along - step, 0), 1 - 2 * step))
        let b = point(along: min(max(along + step, 2 * step), 1))
        return FlightPath.bearing(from: a, to: b)
    }

    /// The initial compass direction of the great circle from `a` to `b`, in degrees 0 ..< 360.
    public static func bearing(from a: GeoCoordinate, to b: GeoCoordinate) -> Double {
        let lat1 = a.latitude * .pi / 180, lat2 = b.latitude * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        return FilmCamera.normalized(atan2(y, x) * 180 / .pi)
    }
}
