import Foundation
import AlbumistCore

/// The camera of "Reise abspielen" (Fuchs 30.11.2026, card "Ja, alles für 1.0", draft
/// "Reise abspielen: Fotos und Kamera"): it flies from the trip's overview to the first station
/// and zooms in, follows the line from station to station (zooming out on a long leg so the way
/// shows, and in again before the next station), and at the end zooms out until the whole route
/// is in view. Calm (Fuchs 26.11.2026): each move is one soft ease, never a jump.
///
/// Worked out ahead as moves (`Move`): from its start, for its duration, the camera goes to its
/// target. The app hands each move to the map as one animation and asks `camera(at:)` where the
/// camera is when the film pauses. With Reduce Motion the app keeps the overview and uses none.
public struct TripFilmCamera: Hashable, Sendable {
    /// What covers the lower part of the screen during a move: the map centres its target in
    /// the part above it.
    public enum Cover: Hashable, Sendable {
        /// A station's photo card.
        case photo
        /// Only the buttons (on the way).
        case buttons
        /// The end card.
        case endCard
    }

    public struct View: Hashable, Sendable {
        public var center: GeoCoordinate
        public var widthMeters: Double
        public var cover: Cover
    }

    public struct Move: Hashable, Sendable {
        public var start: Double
        public var duration: Double
        public var target: View
        public var end: Double { start + duration }
    }

    /// A station is seen this wide at least: the town and what is around it.
    public static let closestViewMeters = 60_000.0
    /// The view around a station is this many times the spread of its places.
    public static let stationMargin = 2.6
    /// A leg longer than the station view by this much zooms out on the way.
    public static let zoomOutFactor = 1.6
    /// Seconds of the zoom out at the end, over the end card.
    public static let finishSeconds = 1.8

    /// Where the film starts (the trip's overview, as the map shows the trip before it plays).
    public var overview: View
    public var moves: [Move]

    public init(film: TripFilm) {
        overview = View(center: film.center, widthMeters: film.viewWidthMeters, cover: .buttons)
        var moves: [Move] = []
        let views = film.stations.map { Self.view(of: $0, film: film) }
        for (i, times) in film.timeline.enumerated() where views.indices.contains(i) {
            if i == 0 {
                moves.append(Move(start: 0, duration: TripFilm.flyInSeconds, target: views[0]))
                continue
            }
            let leg = times.arrival - times.legStart
            let from = film.stations[i - 1].coordinate, to = film.stations[i].coordinate
            let distance = GeoMath.distance(from, to)
            let near = max(views[i - 1].widthMeters, views[i].widthMeters)
            if distance * Self.zoomOutFactor > near, leg > 0 {
                // Out to see both ends of the leg on the way, then in on the station.
                let middle = GeoCoordinate(latitude: (from.latitude + to.latitude) / 2, longitude: (from.longitude + to.longitude) / 2)
                let wide = View(center: middle, widthMeters: min(film.viewWidthMeters, distance * Self.zoomOutFactor).clamped(near), cover: .buttons)
                moves.append(Move(start: times.legStart, duration: leg / 2, target: wide))
                moves.append(Move(start: times.legStart + leg / 2, duration: leg / 2, target: views[i]))
            } else {
                moves.append(Move(start: times.legStart, duration: leg, target: views[i]))
            }
        }
        if !moves.isEmpty {
            moves.append(Move(start: film.duration, duration: Self.finishSeconds,
                              target: View(center: film.center, widthMeters: film.viewWidthMeters, cover: .endCard)))
        }
        self.moves = moves
    }

    /// The view on a station: its places with room around them, at least `closestViewMeters`.
    static func view(of station: TripFilmStation, film: TripFilm) -> View {
        View(center: station.coordinate, widthMeters: max(closestViewMeters, 2 * station.spreadMeters * stationMargin), cover: .photo)
    }

    /// The move running at `time`, if any (the last one that has started and not ended).
    public func move(at time: Double) -> Move? {
        moves.last { $0.start <= time && time < $0.end }
    }

    /// Where the camera is at `time`: on its way between the view before and the move's target,
    /// eased in and out as the map's animation does; between moves where the last one ended.
    public func camera(at time: Double) -> View {
        var current = overview
        for move in moves {
            if time >= move.end { current = move.target; continue }
            if time <= move.start { return current }
            let t = (time - move.start) / move.duration
            let eased = t * t * (3 - 2 * t)
            return View(center: GeoCoordinate(latitude: current.center.latitude + (move.target.center.latitude - current.center.latitude) * eased,
                                              longitude: current.center.longitude + (move.target.center.longitude - current.center.longitude) * eased),
                        widthMeters: current.widthMeters + (move.target.widthMeters - current.widthMeters) * eased,
                        cover: move.target.cover)
        }
        return current
    }
}

private extension Double {
    /// At least `lower`.
    func clamped(_ lower: Double) -> Double { Swift.max(self, lower) }
}
