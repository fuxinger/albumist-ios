import Foundation
import AlbumistCore

/// The big trip (film review 4.12.2026, probe 5; Fuchs 4.12.2026, 20:13: „große Reise mit 30 Orten, Hauptorte mit
/// vollem Fotomoment, Nebenorte als Streiflicht, weitere Orte nur in der Routenlinie und in der Übersicht; keine feste
/// Grenze von 14; die Zahl der aufwendig inszenierten Szenen begrenzen; die Reise nicht verfälschen; nicht schneller
/// fliegen“): which places the film lands at, which it passes with a postcard and which only its line runs through, and
/// how the camera flies a leg through places.
extension TripFlight {
    /// The camera limits of every flight (`keepLimits`): the ground under it runs no faster than this (screen heights a
    /// second) ...
    static let trackGround = 0.5
    /// ... it zooms no faster than this (d ln(distance) a second; the films' tests: 2.2) ...
    static let flightZoom = 2.2
    /// ... and the flight takes longer at most this many times to keep them; its way's turn keeps `fastestTurn`.
    static let trackTries = 6

    /// Whether a film over `stops` can pass stop `p` with a postcard (`FilmPlanner.pass`): its legs short enough to
    /// cruise and long enough to stay up over it.
    public static func canPass(_ stops: [GeoCoordinate], at p: Int) -> Bool {
        FilmPlanner.pass(at: p, stops: stops.map { Stop(coordinate: $0) }, landingWidth: landingDistance * FilmLens.extentPerDistance) != nil
    }

}

extension FilmPlanner {
    /// The route's leg from stop `index` to the next (after the leg from home, when the film starts there).
    func routeLeg(from index: Int) -> FilmRoute.Leg? {
        let leg = index + (home == nil ? 0 : 1)
        return route.legs.indices.contains(leg) ? route.legs[leg] : nil
    }

    /// A flight along a leg through places (`FilmRoute.Leg.vias`): the camera rises, glides and comes down as over a
    /// straight way as long as the way through them (`FlightPath.over(way:)`), in the time such a way takes (`seconds`),
    /// and the point it looks at goes along that way (`FilmFlight.arc`), as far along it as the flight is along its own,
    /// so the line's growing end stays in the middle of the picture. A leg without places stays as it is.
    ///
    /// Planned over the great circle alone, the camera flew the way through the places (up to 15 times as long on the
    /// test trip) in the time of the short straight way: slowed down five times over, the ground still ran at up to 1.9
    /// screen heights a second, and the film took 175 s (`FilmBigTripTests`, 12.12.2026).
    func follow(_ flight: inout FilmFlight, track: FilmRoute.Leg?, seconds: (FlightPath) -> Double,
                pace: (FlightPath, Double) -> FlightPace) {
        guard let track, !track.vias.isEmpty else { return }
        // A cruise as high as over a straight leg that long (`TripFlight.cruisePath(from:to:width:way:)`), also past a
        // side place, whose flights the film plans from the places alone (`FilmPlanner.pass(at:stops:landingWidth:)`).
        let cruise = flight.path.cruise.map { max($0, Film.cruiseHeight * track.length * FilmLens.extentPerDistance) }
        flight.path = flight.path.over(way: track.length, cruise: cruise)
        flight.duration = seconds(flight.path)
        flight.pace = pace(flight.path, flight.duration)
        flight.arc = FilmRideArc(points: track.points, start: flight.start - 1, catching: 0.5)
    }

    /// The flight takes as much longer as it is too fast (`pace` anew), until it keeps the camera limits of every film:
    /// the ground no faster than `trackGround` (Fable, Schritt 7: „Tempo am Boden gedeckelt“), the zoom no faster than
    /// `flightZoom`, the way's own turn no faster than `fastestTurn`. A leg through places needs it, and a cruise in a
    /// film of more than six stops, whose faster pace (`TripFlight.cruisePace(stops:)`) ran the ground at up to 0.57
    /// screen heights a second and zoomed at up to 2.34 (`FilmBigTripTests`, `TripFlightCruiseTests`, 12.12.2026). Only
    /// cruises and flights along places (Build 58's arc over a long leg zooms up to 2.4 by design); every other flight
    /// keeps its time.
    func keepLimits(_ flight: inout FilmFlight, pace: (FlightPath, Double) -> FlightPace) {
        for _ in 0..<Film.trackTries {
            let over = max(flight.fastestGround(lens: lens) / Film.trackGround, flight.fastestZoom() / Film.flightZoom,
                           flight.fastestBaseTurn / Film.fastestTurn)
            guard over > 1 else { break }
            // The same flight, slower: it moves, zooms and turns about as much slower as it takes longer.
            flight.duration *= over * 1.002
            flight.pace = pace(flight.path, flight.duration)
        }
    }
}

extension FilmLight {
    /// The markers along a leg through places (`FilmRoute.Leg.vias`): spaced along its way (`supports(length:samples:)`
    /// with the way's length, `samples` looked at along the way, `FilmWayLook`), and one at each place, so the light line
    /// on the map runs through every place as the route does, and the place's dot lies on it (`FilmRoute.Leg.viasReached`).
    /// Spaced by the straight line between the leg's ends, none at a place, the line missed the places of the test trip
    /// by up to 99 points on the screen, its markers up to 11 km apart (`FilmBigTripTests`, 12.12.2026).
    static func supports(through leg: FilmRoute.Leg, samples: [(look: Double, distance: Double)]) -> [Double] {
        let spaced = supports(length: leg.length, samples: samples)
        // A marker within a millimetre of a place's gives way to the place's.
        let near = 0.001 / max(leg.length, 1)
        let kept = spaced.filter { share in !leg.viaShares.contains { abs($0 - share) < near } }
        return (kept + leg.viaShares).sorted()
    }

    /// A place's dot (`FilmRoute.Leg.viasReached`) shows where the map draws it on a map `width` × `height` points: on the
    /// screen, or just beyond its edge (`dotReach` points) so it slides out whole; never where the map's answer is no
    /// number or a misreading far off the screen (`FilmLightTrace.runs`).
    public static func dotShows(_ point: FilmLightTrace.Point, width: Double, height: Double) -> Bool {
        point.x.isFinite && point.y.isFinite && point.x >= -dotReach && point.x <= width + dotReach && point.y >= -dotReach
            && point.y <= height + dotReach
    }

    public static let dotReach = 12.0
}

/// A leg through places (the big trip) as the camera looks at it (`TripFlight.lightSupports`): its points laid flat
/// around its start once (`AzimuthalEquidistantProjection`), so where the camera looks along the way is found every tenth
/// of a second of the film without turning each point again.
struct FilmWayLook {
    private let projection: AzimuthalEquidistantProjection
    private let points: [AzimuthalEquidistantProjection.Projected]

    init(_ leg: FilmRoute.Leg) {
        let projection = AzimuthalEquidistantProjection(center: leg.from)
        self.projection = projection
        points = leg.points.map { projection.project($0) }
    }

    /// Each stretch of the way that passes within `reach` metres of `center`: the share of the way (as
    /// `FilmRoute.Leg.point(along:)` takes it, its points evenly apart) where it passes nearest, and how near (metres).
    /// The way can pass the same view twice: nearest alone, the markers on the test trip's way from Volterra, 20 km from
    /// San Gimignano but 40 km before it along the way, stood a quarter of the screen apart as the camera came down to
    /// San Gimignano (`FilmBigTripTests`, 12.12.2026).
    func stretches(near center: GeoCoordinate, within reach: Double) -> [(share: Double, off: Double)] {
        guard points.count > 1 else { return [] }
        let here = projection.project(center)
        var found: [(share: Double, off: Double)] = []
        var nearest: (share: Double, off: Double)?
        for index in points.indices.dropLast() {
            let a = points[index], b = points[index + 1]
            let dx = b.x - a.x, dy = b.y - a.y, length2 = dx * dx + dy * dy
            let k = length2 > 0 ? min(max(((here.x - a.x) * dx + (here.y - a.y) * dy) / length2, 0), 1) : 0
            let off = hypot(a.x + dx * k - here.x, a.y + dy * k - here.y)
            if off <= reach {
                let share = (Double(index) + k) / Double(points.count - 1)
                if off < nearest?.off ?? .infinity { nearest = (share: share, off: off) }
            } else if let stretch = nearest {
                found.append(stretch)
                nearest = nil
            }
        }
        if let stretch = nearest { found.append(stretch) }
        return found
    }
}

/// One place of the big trip, in the trip's order, with what the iPhone knows of it on its own (on the device; test
/// numbers in the probe): its photos, the favourites among them, how good its best photo is (0 ... 1, as Apple's image
/// aesthetics score on the device rates it) and how varied its motifs are (0 ... 1: the share of different scenes).
public struct FilmPlace: Hashable, Sendable {
    public var coordinate: GeoCoordinate
    public var photos: Int
    public var favorites: Int
    public var quality: Double
    public var variety: Double

    public init(coordinate: GeoCoordinate, photos: Int, favorites: Int = 0, quality: Double = 0.5, variety: Double = 0.5) {
        self.coordinate = coordinate
        self.photos = max(photos, 0)
        self.favorites = max(favorites, 0)
        self.quality = min(max(quality, 0), 1)
        self.variety = min(max(variety, 0), 1)
    }

    /// How much the place weighs for the film: its photos (four times as many count twice as much), each favourite
    /// like a few photos more (at most ten), and a little less for weak photos (down to 60 %) or one motif only (down to
    /// 80 %). Never the photos alone (Fuchs 4.12.2026, decision 9: „Höhepunkt nicht nur nach Fotozahl“).
    public var weight: Double {
        (Double(photos).squareRoot() + 2 * Double(min(favorites, 10))) * (0.6 + 0.4 * quality) * (0.8 + 0.2 * variety)
    }
}

/// What the big trip's film does with each place (Fuchs 4.12.2026, 20:13): the main places land with a full photo moment
/// (at most `mostLandings`, the first and the last always, so the film begins and ends where the trip does), the side
/// places pass with a postcard (at most `mostSides`, never two in a row, never the first or the last), and every other
/// place lies only on the line, which runs through it (`FilmRoute.Leg.vias`): none left out, none moved. The high point
/// only where one main place clearly weighs most (`highPointLead`).
public struct FilmChoice: Hashable, Sendable {
    /// The film's stops, by their place in the trip ...
    public var stops: [Int]
    /// ... those it passes, by stop ...
    public var passing: Set<Int>
    /// ... for each leg (by the stop it leaves) the places it runs through, by their place in the trip ...
    public var vias: [[Int]]
    /// ... and the stop of the high point, if one place clearly stands out.
    public var highPoint: Int?

    /// At most this many places land with a full photo moment („die Zahl der aufwendig inszenierten Szenen begrenzen“) ...
    public static let mostLandings = 6
    /// ... at most this many pass with a postcard ...
    public static let mostSides = 4
    /// ... and the high point weighs this much more than the next main place at least (else none: „kein erzwungener
    /// Höhepunkt“).
    public static let highPointLead = 1.25

    /// The choice for `places` (in the trip's order). `canPass(stops, stop)`: whether the film can pass that stop of
    /// those stops (`FilmPlanner.pass`); a side place it cannot pass lies only on the line.
    public static func choose(_ places: [FilmPlace], mostLandings: Int = mostLandings, mostSides: Int = mostSides,
                              canPass: ([GeoCoordinate], Int) -> Bool = TripFlight.canPass) -> FilmChoice {
        let count = places.count
        guard count > 0 else { return FilmChoice(stops: [], passing: [], vias: [], highPoint: nil) }
        // Heaviest first; the earlier place first where two weigh the same.
        let byWeight = places.indices.sorted { (places[$0].weight, -$0) > (places[$1].weight, -$1) }
        var landings: Set<Int> = [0, count - 1]
        for place in byWeight where landings.count < min(mostLandings, count) { landings.insert(place) }
        var sides: Set<Int> = []
        for place in byWeight where sides.count < mostSides && !landings.contains(place) && place != 0 && place != count - 1 {
            let stops = landings.union(sides).union([place]).sorted()
            guard let at = stops.firstIndex(of: place) else { continue }
            // Never two side places in a row: a landing on both sides.
            guard landings.contains(stops[at - 1]), landings.contains(stops[at + 1]) else { continue }
            guard canPass(stops.map { places[$0].coordinate }, at) else { continue }
            sides.insert(place)
        }
        let stops = landings.union(sides).sorted()
        var vias: [[Int]] = Array(repeating: [], count: max(stops.count - 1, 0))
        for (leg, ends) in zip(stops, stops.dropFirst()).enumerated() {
            vias[leg] = Array((ends.0 + 1)..<ends.1)
        }
        let passing = Set(stops.indices.filter { sides.contains(stops[$0]) })
        let main = stops.indices.filter { landings.contains(stops[$0]) }.sorted {
            (places[stops[$0]].weight, -$0) > (places[stops[$1]].weight, -$1)
        }
        var high: Int?
        if let first = main.first, main.count >= 3 {
            let next = places[stops[main[1]]].weight
            if places[stops[first]].weight >= highPointLead * next { high = first }
        }
        return FilmChoice(stops: stops, passing: passing, vias: vias, highPoint: high)
    }
}
