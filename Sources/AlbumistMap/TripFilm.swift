import Foundation
import AlbumistCore

/// "Reise abspielen" for laypeople (Fuchs, 26.11.2026, approved with the clickable draft
/// "Karte für alle"): the trip as a few stations seen from high enough to show the region or the
/// country, never a single town.
///
/// Rules (only for playing a trip; the map itself keeps every place as its own pin, with
/// `TripGeometry.placeRadiusMeters`):
/// - Places visited one after another that lie closer than the trip's station radius
///   (`stationRadius(of:)`) to the station so far (the middle of its places) are ONE station
///   with all their photos. A small trip has a smaller radius, so its places stay apart (Fuchs'
///   iPhone 30.11.2026: "Wirklich viel lässt sich dann aber nicht abspielen").
/// - The film plays for trips with at least `minimumFilmStations` different stations (stations
///   that lie at least the radius from every earlier one). One station: a photo story.
/// - The film itself is `TripFlight` ("Durch deine Augen", 2.12.2026): it flies from station to
///   station on Apple's 3D map. `timeline` and `frame(at:)` are the first film's plan, kept for the
///   sheet's numbers and the tests until the clean-up after 1.0.
public struct TripFilm: Hashable, Sendable {
    /// The largest station radius: places this far apart are always two stations.
    public static let stationRadiusMeters = 25_000.0
    /// The smallest station radius: places closer than this are one station on any trip (a town
    /// and its old town, Florenz and Fiesole).
    public static let smallestStationRadiusMeters = 8_000.0
    /// The radius is the trip's spread (its farthest place from the middle) divided by this.
    public static let spreadPerRadius = 4.0
    /// Stations named alike closer than this are one station, however small the radius.
    public static let sameNameMergeMeters = 40_000.0
    public static let minimumFilmStations = 2
    /// The narrowest view the film and a trip on the map show: a region, not a town.
    public static let minimumViewMeters = 180_000.0
    /// The view is this much wider than the stations' spread, so the outer stations have room.
    public static let viewMargin = 1.3

    /// A film has at most this many stations: a trip with more takes a larger radius
    /// (`stationRadius(of:)` times `radiusStep`, up to `largestStationRadiusMeters`), so each
    /// leg and photo keeps its time (second review 30.11.2026: 30 stations gave 0.6 s legs).
    public static let maximumStations = 14
    public static let radiusStep = 1.4
    public static let largestStationRadiusMeters = 250_000.0

    // Timing (seconds). The camera flies in, then for each station the line is drawn to it and
    // its photos show; a long trip is shortened alike towards `maximumSeconds`, but no leg below
    // `shortestScaledLegSeconds` and no photo below `shortestScaledHoldSeconds`: a calm camera
    // (Fuchs 26.11.2026) before a short film.
    public static let flyInSeconds = 1.8
    public static let shortestLegSeconds = 1.6
    public static let longestLegSeconds = 3.4
    /// Seconds of drawing per metre of leg, before clamping.
    public static let legSecondsPerMeter = 1.2 / 100_000
    public static let holdSeconds = 3.6
    public static let maximumSeconds = 60.0
    public static let shortestScaledLegSeconds = 1.5
    public static let shortestScaledHoldSeconds = 2.5

    /// What the trip's main button does.
    public enum Kind: Hashable, Sendable {
        /// At least two stations: "Reise abspielen".
        case film
        /// One station (or none): the photos as a story, no flight.
        case photoStory
    }

    public var stations: [TripFilmStation]
    /// The distance under which places are one station on this trip (`stationRadius(of:)`).
    public var stationRadiusMeters: Double
    public var kind: Kind
    /// Where the still camera looks and how wide its view is.
    public var center: GeoCoordinate
    public var viewWidthMeters: Double
    /// One per station, in order: when the line starts to that station (the first: when the
    /// camera has arrived), when the dot arrives, and when its photos are done.
    public var timeline: [StationTimes]
    public var duration: Double

    public struct StationTimes: Hashable, Sendable {
        public var legStart: Double
        public var arrival: Double
        public var end: Double
    }

    public init(geometry: TripGeometry) {
        var radius = Self.stationRadius(of: geometry)
        var stations = Self.stations(of: geometry, radius: radius)
        while stations.count > Self.maximumStations && radius < Self.largestStationRadiusMeters {
            radius = min(Self.largestStationRadiusMeters, radius * Self.radiusStep)
            stations = Self.stations(of: geometry, radius: radius)
        }
        stationRadiusMeters = radius
        self.stations = stations
        kind = Self.kind(of: stations, radius: radius)
        let coordinates = stations.map(\.coordinate)
        let center = GeoMath.centroid(coordinates) ?? geometry.destination
        self.center = center
        let spread = coordinates.reduce(0) { max($0, GeoMath.distance(center, $1)) }
        viewWidthMeters = max(Self.minimumViewMeters, 2 * spread * Self.viewMargin)
        (timeline, duration) = Self.timeline(of: stations)
    }

    // MARK: Stations

    /// The trip's places for the new film (`FilmDirection`, E30-42): its stations at the trip's own radius, never merged
    /// to `maximumStations` (Fuchs 4.12.2026: „keine feste Grenze von 14“); the direction picks which land, which pass and
    /// which lie only on the line.
    public static func journeyStations(of geometry: TripGeometry) -> [TripFilmStation] {
        stations(of: geometry, radius: stationRadius(of: geometry))
    }

    /// A quarter of the trip's spread (its farthest place from the middle of all), between
    /// `smallestStationRadiusMeters` and `stationRadiusMeters`: a road trip through Norway keeps
    /// 25 km, a week at a beach with day trips to islands 30 km away gets 8 km.
    static func stationRadius(of geometry: TripGeometry) -> Double {
        let points = geometry.places.map(\.coordinate).filter(\.isPlausible)
        guard let middle = GeoMath.centroid(points) else { return stationRadiusMeters }
        let spread = points.reduce(0) { max($0, GeoMath.distance(middle, $1)) }
        return min(stationRadiusMeters, max(smallestStationRadiusMeters, spread / spreadPerRadius))
    }

    /// The trip's places in the order they were visited (`TripGeometry.route`; a place the route
    /// leaves out joins on its first day, after the route's visits of that day), grouped into
    /// stations.
    static func stations(of geometry: TripGeometry, radius: Double = stationRadiusMeters) -> [TripFilmStation] {
        struct Visit { var day: LocalDay, order: Int, place: Int }
        var visits: [Visit] = []
        for (order, point) in geometry.route.enumerated() where geometry.places.indices.contains(point.placeIndex) {
            visits.append(Visit(day: point.day, order: order, place: point.placeIndex))
        }
        let routed = Set(visits.map(\.place))
        for index in geometry.places.indices where !routed.contains(index) {
            let day = geometry.places[index].days.min() ?? geometry.lastDay
            visits.append(Visit(day: day, order: geometry.route.count + index, place: index))
        }
        visits.sort { ($0.day, $0.order) < ($1.day, $1.order) }
        var order: [Int] = []
        for visit in visits where order.last != visit.place { order.append(visit.place) }

        var groups: [[Int]] = []
        for index in order {
            let place = geometry.places[index]
            guard place.coordinate.isPlausible else { continue }
            if let last = groups.last,
               let middle = GeoMath.centroid(last.map { geometry.places[$0].coordinate }),
               GeoMath.distance(middle, place.coordinate) < radius {
                if !last.contains(index) { groups[groups.count - 1].append(index) }
            } else {
                groups.append([index])
            }
        }
        // Stations one after another named alike are one (second review 30.11.2026: a city trip
        // across Berlin's districts was "Berlin · Berlin · Berlin").
        var merged: [[Int]] = []
        for group in groups {
            // Only near each other (within 40 km, or two station radii on wide trips): a place without a town's
            // name goes by its region's ("Norrbotten"), and a road trip there keeps its stations (second review, round 2).
            if let last = merged.last, let name = Self.name(of: last, geometry), name == Self.name(of: group, geometry),
               let a = GeoMath.centroid(last.map { geometry.places[$0].coordinate }),
               let b = GeoMath.centroid(group.map { geometry.places[$0].coordinate }),
               GeoMath.distance(a, b) < Swift.max(2 * radius, Self.sameNameMergeMeters) {
                merged[merged.count - 1].append(contentsOf: group.filter { !last.contains($0) })
            } else {
                merged.append(group)
            }
        }
        return merged.map { indices in
            let places = indices.map { geometry.places[$0] }
            // Named after its place with the most photos (the first among equals).
            let main = indices.enumerated().max { a, b in
                let (pa, pb) = (geometry.places[a.element].photoCount, geometry.places[b.element].photoCount)
                return pa != pb ? pa < pb : a.offset > b.offset
            }!.element
            let middle = GeoMath.centroid(places.map(\.coordinate)) ?? places[0].coordinate
            return TripFilmStation(coordinate: middle,
                                   placeIndices: indices, mainPlaceIndex: main, photoCount: places.reduce(0) { $0 + $1.photoCount },
                                   firstDay: places.compactMap { $0.days.min() }.min(),
                                   spreadMeters: places.reduce(0) { max($0, GeoMath.distance(middle, $1.coordinate)) })
        }
    }

    /// The name a group of places goes by: that of its place with the most photos (the first
    /// among equals); `nil` when that place has no name.
    static func name(of indices: [Int], _ geometry: TripGeometry) -> String? {
        let main = indices.enumerated().max { a, b in
            let (pa, pb) = (geometry.places[a.element].photoCount, geometry.places[b.element].photoCount)
            return pa != pb ? pa < pb : a.offset > b.offset
        }?.element
        return main.flatMap { geometry.places[$0].name }.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Stations that lie at least `radius` from every earlier station: a trip there and back
    /// counts its start once.
    static func differentStations(_ stations: [TripFilmStation], radius: Double = stationRadiusMeters) -> Int {
        var seen: [GeoCoordinate] = []
        for station in stations where !seen.contains(where: { GeoMath.distance($0, station.coordinate) < radius }) {
            seen.append(station.coordinate)
        }
        return seen.count
    }

    static func kind(of stations: [TripFilmStation], radius: Double = stationRadiusMeters) -> Kind {
        differentStations(stations, radius: radius) >= minimumFilmStations ? .film : .photoStory
    }

    // MARK: Time

    static func timeline(of stations: [TripFilmStation]) -> ([StationTimes], Double) {
        var wanted: [(leg: Double, hold: Double)] = []
        for (i, station) in stations.enumerated() {
            var leg = 0.0
            if i > 0 {
                let meters = GeoMath.distance(stations[i - 1].coordinate, station.coordinate)
                leg = min(longestLegSeconds, max(shortestLegSeconds, meters * legSecondsPerMeter))
            }
            wanted.append((leg, holdSeconds))
        }
        let total = flyInSeconds + wanted.reduce(0) { $0 + $1.leg + $1.hold }
        let scale = total > maximumSeconds ? (maximumSeconds - flyInSeconds) / (total - flyInSeconds) : 1
        var clock = flyInSeconds
        var times: [StationTimes] = []
        for part in wanted {
            let legStart = clock
            clock += part.leg > 0 ? max(part.leg * scale, min(part.leg, shortestScaledLegSeconds)) : 0
            let arrival = clock
            clock += max(part.hold * scale, min(part.hold, shortestScaledHoldSeconds))
            times.append(StationTimes(legStart: legStart, arrival: arrival, end: clock))
        }
        return (times, stations.isEmpty ? 0 : clock)
    }

    /// What shows at `time` (clamped to the film).
    public func frame(at time: Double) -> TripFilmFrame {
        let t = min(max(time, 0), duration)
        guard !timeline.isEmpty else { return TripFilmFrame(phase: .finished, reachedStations: 0) }
        if t < Self.flyInSeconds { return TripFilmFrame(phase: .flyingIn(progress: t / Self.flyInSeconds), reachedStations: 0) }
        for (i, times) in timeline.enumerated() {
            if t < times.arrival {
                let length = times.arrival - times.legStart
                return TripFilmFrame(phase: .travelling(toStation: i, progress: length > 0 ? (t - times.legStart) / length : 1), reachedStations: i)
            }
            if t < times.end {
                let length = times.end - times.arrival
                return TripFilmFrame(phase: .atStation(i, progress: length > 0 ? (t - times.arrival) / length : 1), reachedStations: i + 1)
            }
        }
        return TripFilmFrame(phase: .finished, reachedStations: timeline.count)
    }
}

/// One stop of the film: places close together, with all their photos.
public struct TripFilmStation: Hashable, Sendable {
    public var coordinate: GeoCoordinate
    /// Into `TripGeometry.places`, in visiting order.
    public var placeIndices: [Int]
    /// The place it is named after.
    public var mainPlaceIndex: Int
    public var photoCount: Int
    /// The first local day one of its places has photos on ("Tag 3 · 14. Oktober").
    public var firstDay: LocalDay?
    /// How far its farthest place lies from its middle (0 for one place).
    public var spreadMeters: Double = 0

    /// "Tag 3" of the trip: days since the trip's first day, from 1; `nil` without a day.
    public func dayNumber(in geometry: TripGeometry) -> Int? {
        firstDay.map { geometry.firstDay.days(to: $0) + 1 }.flatMap { $0 >= 1 ? $0 : nil }
    }
}

public struct TripFilmFrame: Hashable, Sendable {
    public enum Phase: Hashable, Sendable {
        case flyingIn(progress: Double)
        /// The line grows from the station before to this one.
        case travelling(toStation: Int, progress: Double)
        /// The dot is at the station; its photos show.
        case atStation(Int, progress: Double)
        /// The end card.
        case finished
    }

    public var phase: Phase
    /// Stations the dot has reached (their dots and lines are drawn in full).
    public var reachedStations: Int
}
