import Foundation
import AlbumistCore

extension TripFlight {
    static let trackGround = 0.5
    static let flightZoom = 2.2
    /// The last, longest zoom, up to the whole journey: as fast as the first one down (four doublings a second).
    static let longZoom = 2.75
    /// Faster than this over the ground (view heights a second) the film's last flight does not end, as there the camera stands.
    static let endPan = 0.05
    static let trackTries = 6
    static let multiViaCruiseLift = 1.30
    static let singleViaCruiseLift = 1.16
    static let bridgePaceBoost = 1.12
    /// How far to each side the camera's way is rounded (`rounded(_:)`), as a share of the leg.
    static let roundedReach = 0.09

    /// The camera's way through the places of a leg: the line keeps each place's corner, the camera flies round it. Riding on the
    /// line itself, the picture turned about from one frame to the next at such a place, by up to 16 points (22.12.2026, random
    /// trips: every third; the recorded trip has no place on its line). `points` lie evenly along the way; its ends stay.
    static func rounded(_ points: [GeoCoordinate]) -> [GeoCoordinate] {
        guard points.count > 4 else { return points }
        // Twice: once still leaves a corner in its speed.
        return smoothed(smoothed(points))
    }

    /// Each point the middle of those around it: more and more of them from each end on, up to `roundedReach`, without a step.
    private static func smoothed(_ points: [GeoCoordinate]) -> [GeoCoordinate] {
        let reach = roundedReach * Double(points.count)
        var north = [0.0], east = [0.0], longitude = points[0].longitude
        for point in points {
            // On past 180°, where the way crosses the date line.
            longitude += (point.longitude - longitude).remainder(dividingBy: 360)
            north.append(north[north.count - 1] + point.latitude)
            east.append(east[east.count - 1] + longitude)
        }
        func sum(_ sums: [Double], upTo end: Double) -> Double {
            let index = min(max(Int(end), 0), sums.count - 2)
            return sums[index] + (sums[index + 1] - sums[index]) * (end - Double(index))
        }
        return points.indices.map { index in
            let near = min(Double(min(index, points.count - 1 - index)) / (2 * reach), 1), side = reach * near * (2 - near)
            let low = Double(index) - side, high = Double(index + 1) + side
            return GeoCoordinate(latitude: (sum(north, upTo: high) - sum(north, upTo: low)) / (high - low),
                                 longitude: ((sum(east, upTo: high) - sum(east, upTo: low)) / (high - low)).remainder(dividingBy: 360))
        }
    }

    public static func canPass(_ stops: [GeoCoordinate], at p: Int) -> Bool {
        FilmPlanner.pass(at: p, stops: stops.map { Stop(coordinate: $0) }, landingWidth: landingDistance * FilmLens.extentPerDistance) != nil
    }
}

extension FilmPlanner {
    func routeLeg(from index: Int) -> FilmRoute.Leg? {
        let leg = index + (home == nil ? 0 : 1)
        return route.legs.indices.contains(leg) ? route.legs[leg] : nil
    }

    /// Stop `index` where the camera lands at it: at a landing that takes its time (`showcase`) right where its best photo was
    /// taken, up to 6 km beside the place the line runs to. Every flight there and away uses it: ending at the place itself, it
    /// jumped over in one frame close above the ground (second check of 91e068d, M5: 32 of 49 such landings, up to 5 km).
    func landed(_ index: Int) -> TripFlight.Stop {
        var stop = stops[index]
        if hasDetailed3D(index) || showcase(index) != nil { stop.coordinate = stop.focusCoordinate }
        return stop
    }

    /// Lets the flight from stop `index` to the next one run along the trip's way there: its road, or through the places on it.
    func follow(_ flight: inout FilmFlight, from index: Int, seconds: (FlightPath) -> Double,
                pace: (FlightPath, Double) -> FlightPace) {
        guard let track = routeLeg(from: index), !track.isStraight else { return }
        if track.road != nil { return ride(&flight, along: track, seconds: seconds, pace: pace) }
        let lift = combined ? (track.vias.count >= 2 ? Film.multiViaCruiseLift : Film.singleViaCruiseLift) : 1.0
        let cruise = flight.path.cruise.map { max($0, Film.cruiseHeight * lift * track.length * FilmLens.extentPerDistance) }
        flight.path = flight.path.over(way: track.length, cruise: cruise)
        flight.duration = seconds(flight.path)
        flight.pace = pace(flight.path, flight.duration)
        let way = edition == .journey ? Film.rounded(track.points) : track.points
        flight.arc = FilmRideArc(points: way, start: flight.start - 1, catching: 0.5)
            .leading(from: landed(index).coordinate, to: landed(index + 1).coordinate)
    }

    /// The new film rises from its last stop no faster than it falls onto its first one (`Film.longZoom`): until 22.12.2026 a
    /// third faster, 8.4 doublings in 2.6 s (Fuchs: „Das muss noch geiler werden. Besonders das raus und rein zoomen“). Falling
    /// from over a trip round the world neither: 14 doublings in 3.4 s, the globe ran by at 14 points a frame.
    func keepZoom(_ flight: inout FilmFlight, pace: (FlightPath, Double) -> FlightPace) {
        guard edition == .journey else { return }
        for _ in 0..<Film.trackTries {
            let over = flight.fastestZoom() / Film.longZoom
            guard over > 1 else { break }
            flight.duration *= over * 1.002
            flight.pace = pace(flight.path, flight.duration)
        }
    }

    func keepLimits(_ flight: inout FilmFlight, pace: (FlightPath, Double) -> FlightPace) {
        for _ in 0..<Film.trackTries {
            let over = max(flight.fastestGround(lens: lens) / Film.trackGround, flight.fastestZoom() / Film.flightZoom,
                           flight.fastestBaseTurn / Film.fastestTurn)
            guard over > 1 else { break }
            flight.duration *= over * 1.002
            flight.pace = pace(flight.path, flight.duration)
        }
    }
}

extension FilmLight {
    static func supports(through leg: FilmRoute.Leg, samples: [(look: Double, distance: Double)]) -> [Double] {
        let spaced = supports(length: leg.length, samples: samples)
        let near = 0.001 / max(leg.length, 1)
        let kept = spaced.filter { share in !leg.viaShares.contains { abs($0 - share) < near } }
        return (kept + leg.viaShares).sorted()
    }

    public static func dotShows(_ point: FilmLightTrace.Point, width: Double, height: Double) -> Bool {
        point.x.isFinite && point.y.isFinite && point.x >= -dotReach && point.x <= width + dotReach && point.y >= -dotReach
            && point.y <= height + dotReach
    }

    public static let dotReach = 12.0
}

struct FilmWayLook {
    private let projection: AzimuthalEquidistantProjection
    private let points: [AzimuthalEquidistantProjection.Projected]
    private let cumulative: [Double]
    private let totalLength: Double

    init(_ leg: FilmRoute.Leg) {
        let projection = AzimuthalEquidistantProjection(center: leg.from)
        self.projection = projection
        let projected = leg.points.map { projection.project($0) }
        points = projected
        var sums = [0.0]
        sums.reserveCapacity(projected.count)
        for i in projected.indices.dropLast() {
            sums.append(sums[i] + hypot(projected[i + 1].x - projected[i].x, projected[i + 1].y - projected[i].y))
        }
        cumulative = sums
        totalLength = sums.last ?? 0
    }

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
                let segLen = length2.squareRoot()
                let share = totalLength > 1e-6
                    ? (cumulative[index] + k * segLen) / totalLength
                    : (Double(index) + k) / Double(points.count - 1)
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

    public var weight: Double {
        (Double(photos).squareRoot() + 2 * Double(min(favorites, 10))) * (0.6 + 0.4 * quality) * (0.8 + 0.2 * variety)
    }
}

public struct FilmChoice: Hashable, Sendable {
    public var stops: [Int]
    public var passing: Set<Int>
    public var vias: [[Int]]
    public var highPoint: Int?

    public static let mostLandings = 6
    public static let mostSides = 4
    public static let highPointLead = 1.25

    public static func choose(_ places: [FilmPlace], mostLandings: Int = mostLandings, mostSides: Int = mostSides,
                              canPass: ([GeoCoordinate], Int) -> Bool = TripFlight.canPass) -> FilmChoice {
        let count = places.count
        guard count > 0 else { return FilmChoice(stops: [], passing: [], vias: [], highPoint: nil) }
        let byWeight = places.indices.sorted { (places[$0].weight, -$0) > (places[$1].weight, -$1) }
        var landings: Set<Int> = [0, count - 1]
        for place in byWeight where landings.count < min(mostLandings, count) { landings.insert(place) }
        var sides: Set<Int> = []
        for place in byWeight where sides.count < mostSides && !landings.contains(place) && place != 0 && place != count - 1 {
            let stops = landings.union(sides).union([place]).sorted()
            guard let at = stops.firstIndex(of: place) else { continue }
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
