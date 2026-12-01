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

        /// The share of the screen's height it covers at the bottom (the photo card is at most
        /// `TripFilmCamera.largestPhotoShare` of it, above the buttons).
        public var share: Double {
            switch self {
            case .photo: 0.58
            case .buttons: 0.14
            case .endCard: 0.3
            }
        }
    }

    /// The photo card is at most this share of the screen's height, at any text size.
    public static let largestPhotoShare = 0.38

    public struct View: Hashable, Sendable {
        public var center: GeoCoordinate
        public var widthMeters: Double
        /// The share of the screen's height covered at the bottom: the map centres `center` in
        /// the part above. Changes smoothly during a move, as the camera does.
        public var coveredShare: Double

        public init(center: GeoCoordinate, widthMeters: Double, coveredShare: Double) {
            self.center = center
            self.widthMeters = widthMeters
            self.coveredShare = coveredShare
        }

        public init(center: GeoCoordinate, widthMeters: Double, cover: Cover) {
            self.init(center: center, widthMeters: widthMeters, coveredShare: cover.share)
        }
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
    /// A leg longer than `zoomOutFromViews` station views zooms out on the way, to this many
    /// times its length (second review 30.11.2026: a 40 km leg zoomed out by 4 km and stopped
    /// half way for nothing).
    public static let zoomOutFactor = 1.6
    public static let zoomOutFromViews = 2.0
    /// A leg shorter than this goes straight: out and in again would be hectic.
    public static let shortestZoomOutSeconds = 1.4
    /// Seconds of the zoom out at the end, over the end card.
    public static let finishSeconds = 1.8

    /// Where the film starts: the map as it shows the trip before it plays.
    public var start: View
    /// The whole trip, as the film ends.
    public var overview: View
    /// The whole trip as it stays with Reduce Motion: every station between the title bar and
    /// the photo card (second review, round 2: the northernmost station lay under the title).
    public var stillOverview: View
    /// The part of the screen's height the title bar covers at the top, at most (an estimate at
    /// the default text size; the photo card's share is `Cover.photo`).
    public static let titleShare = 0.17
    /// Height over width of the screen the views are worked out for (an iPhone held upright).
    public static let screenAspect = 2.0
    public var moves: [Move]

    /// `startCoveredShare`: the share of the screen the map's sheet covered when the film started.
    public init(film: TripFilm, startCoveredShare: Double = Cover.buttons.share) {
        start = View(center: film.center, widthMeters: film.viewWidthMeters, coveredShare: startCoveredShare)
        overview = View(center: film.center, widthMeters: film.viewWidthMeters, cover: .photo)
        stillOverview = Self.stillOverview(film)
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
            if distance > near * Self.zoomOutFromViews, leg >= Self.shortestZoomOutSeconds {
                // Out to see both ends of the leg on the way, then in on the station. The middle
                // on the sphere: across the date line it is in the Pacific, not at Greenwich.
                let middle = GeoMath.centroid([from, to]) ?? to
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

    /// Every station in the band between the title bar and the photo card: centred in it, wide
    /// enough that the stations' north–south spread fits its height.
    static func stillOverview(_ film: TripFilm) -> View {
        let band = 1 - Cover.photo.share - titleShare
        let latitudes = film.stations.map(\.coordinate.latitude)
        let northSouth = ((latitudes.max() ?? 0) - (latitudes.min() ?? 0)) * GeoMath.metersPerDegreeLatitude
        let width = max(film.viewWidthMeters, northSouth * 1.2 / band / screenAspect)
        let middle = latitudes.isEmpty ? film.center.latitude : ((latitudes.max() ?? 0) + (latitudes.min() ?? 0)) / 2
        // The map puts the centre in the middle of the part above the covered share: covering
        // `1 - 2 × (title + band / 2)` puts it in the middle of the band.
        return View(center: GeoCoordinate(latitude: middle, longitude: film.center.longitude), widthMeters: width,
                    coveredShare: 1 - 2 * (titleShare + band / 2))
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
    /// eased in and out as the map's animation does, the covered share too; between moves where
    /// the last one ended. Across the date line the shorter way.
    public func camera(at time: Double) -> View {
        var current = start
        for move in moves {
            if time >= move.end { current = move.target; continue }
            if time <= move.start { return current }
            let t = (time - move.start) / move.duration
            return Self.between(current, move.target, eased: t * t * (3 - 2 * t))
        }
        return current
    }

    static func between(_ a: View, _ b: View, eased: Double) -> View {
        var east = b.center.longitude - a.center.longitude
        if east > 180 { east -= 360 } else if east < -180 { east += 360 }
        var longitude = a.center.longitude + east * eased
        if longitude > 180 { longitude -= 360 } else if longitude < -180 { longitude += 360 }
        return View(center: GeoCoordinate(latitude: a.center.latitude + (b.center.latitude - a.center.latitude) * eased, longitude: longitude),
                    widthMeters: a.widthMeters + (b.widthMeters - a.widthMeters) * eased,
                    coveredShare: a.coveredShare + (b.coveredShare - a.coveredShare) * eased)
    }

    /// When the film is over: the clock stops after the camera's last move, not before it
    /// (second review 30.11.2026: stopped at the end card, the camera froze short of the route).
    public var end: Double { moves.last?.end ?? 0 }

    /// What the app does with the map at a tick of the film's clock (`WorldMapView.driveCamera`).
    public enum Step: Hashable, Sendable {
        /// Nothing new.
        case keep
        /// Hand this move to the map, as an animation of `seconds`.
        case animate(moveIndex: Int, to: View, seconds: Double)
        /// Stop the camera here at once (a pause).
        case hold(View)
        /// The film's camera is done.
        case finished
    }

    /// The step at `time`: `running` is the clock now, `wasRunning` at the tick before, `applied`
    /// the move handed to the map last (`nil` after a pause, so going on starts it again for the
    /// time it has left).
    public func step(at time: Double, running: Bool, wasRunning: Bool, applied: Int?) -> Step {
        guard running else { return wasRunning ? .hold(camera(at: time)) : .keep }
        if time >= end { return .finished }
        guard let index = moves.lastIndex(where: { $0.start <= time && time < $0.end }), index != applied else { return .keep }
        return .animate(moveIndex: index, to: moves[index].target, seconds: max(moves[index].end - time, 0.1))
    }
}

private extension Double {
    /// At least `lower`.
    func clamped(_ lower: Double) -> Double { Swift.max(self, lower) }
}
