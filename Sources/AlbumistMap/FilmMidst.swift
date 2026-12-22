import Foundation
import AlbumistCore

/// Fable's beginning B „Mitten hinein“ while it shows (`FilmFrame.midst`, `FilmOpening.midst`).
public struct FilmMidstFrame: Hashable, Sendable {
    /// How much the bright paper shows: all of it until the map shows (the film's 0), gone `TripFlight.midstPaperFade`
    /// later.
    public var paper: Double
    /// How much the trip's name shows, and where it stands on the map's area (points from its top left corner, as
    /// `FilmLens` projects): over a point of the landscape beyond the first stop, so it glides with the landscape and
    /// the camera sinks under it (it leaves the picture at the top).
    public var name: Double
    public var nameX: Double
    public var nameY: Double
    /// Which of the three lines at the bottom shows (0 the days, 1 the places, 2 the photos), and how much.
    public var line: Int
    public var lineShows: Double
}

extension TripFlight {
    // MARK: Beginning B (`FilmOpening.midst`), in seconds of the film (its 0: the map shows), as Fable wrote it

    /// The map loads under the paper before the film's 0: the hidden map visits the first flight's views there, and the
    /// film waits for it at 0 (Fable: „Bedingung: Die Karte ist geladen“; `FilmTimeline.longestTitle`).
    static let midstPaperSeconds = 1.0
    /// „0,0 bis 0,6 s: Aus hellem Papier taucht die Gegend der ersten Station auf, tief und schräg; die Kamera gleitet
    /// schon.“
    static let midstPaperFade = 0.6
    /// The camera sets off under the paper, so it glides as the paper goes.
    static let midstGlideFrom = -0.5
    /// „0,6 bis 2,0 s: Der Name der Reise steht groß über dem Ort, an der Landschaft verankert.“
    static let midstNameFrom = 0.6
    static let midstNameFade = 0.5
    /// „2,0 bis 3,5 s: Unten wechseln drei Zeilen im Takt: „9 Tage“, „6 Orte“, „312 Fotos“.“ Each comes and goes in
    /// `midstLineFade`.
    static let midstLinesFrom = 2.0
    static let midstLineSeconds = 0.5
    static let midstLineFade = 0.12
    /// „3,5 bis 5,0 s: Die Kamera sinkt unter dem Namen hindurch zum Ort, Lichtring, das erste Foto blüht auf.“
    static let midstLanding = 5.0
    /// Low and tilted at the start: about as near as Apple's 3D map allows that tilt (`FilmLens.maximumPitch`: 60° up to
    /// 2,620 m), 1,490 m over the ground ...
    static let midstStartDistance = 2_600.0
    static let midstStartPitch = 55.0
    /// ... and down to the first stop nearer, lower and less tilted than a landing (`landingDistance`, `landingPitch`):
    /// 1,150 m over the ground, the camera's eye 1.2 km farther along.
    static let midstLandDistance = 1_500.0
    static let midstLandPitch = 40.0
    /// The name stands over this point of the landscape: beyond the first stop along the way the camera looks, so it
    /// stands above the place in the picture and leaves it at the top as the camera comes down.
    static let midstNameAhead = 500.0
    /// The name fades as it nears the top of the picture (shares of its height from the top): gone at `midstNameGone`,
    /// clear of the buttons.
    static let midstNameFadeFrom = 0.24
    static let midstNameGone = 0.12

    /// Where beginning B's name stands in the landscape (`midstNameAhead`); nil in every other film.
    var midstAnchor: GeoCoordinate? {
        guard opening == .midst, let first = stops.first else { return nil }
        return Self.ahead(of: first.coordinate, bearing: camera(at: 0).heading, meters: Self.midstNameAhead)
    }

    /// Beginning B at `t` (the film's time): nil once the name, the lines and the paper have gone, and in every other film.
    func midstFrame(at t: Double, camera: FilmCamera) -> FilmMidstFrame? {
        guard opening == .midst, let anchor = midstAnchor, t < Self.midstLanding else { return nil }
        let paper = 1 - Self.ramp(t, from: 0, seconds: Self.midstPaperFade)
        let height = stops.first?.height ?? 0
        var name = Self.ramp(t, from: Self.midstNameFrom, seconds: Self.midstNameFade)
        var x = lens.width / 2, y = lens.height * Self.midstNameGone
        if let spot = lens.project(anchor, height: height, camera: camera) {
            (x, y) = (spot.x, spot.y)
            let share = spot.y / lens.height
            name *= FlightPace.smoothstep((share - Self.midstNameGone) / (Self.midstNameFadeFrom - Self.midstNameGone))
        } else {
            name = 0
        }
        // Never cut off: gone by the landing wherever it stands.
        name *= 1 - Self.ramp(t, from: Self.midstLanding - Self.midstNameFade, seconds: Self.midstNameFade)
        let since = t - Self.midstLinesFrom
        let line = min(max(Int((since / Self.midstLineSeconds).rounded(.down)), 0), 2)
        let within = since - Double(line) * Self.midstLineSeconds
        let shows = since < 0 || since >= 3 * Self.midstLineSeconds ? 0
            : Self.ramp(within, from: 0, seconds: Self.midstLineFade)
                * (1 - Self.ramp(within, from: Self.midstLineSeconds - Self.midstLineFade, seconds: Self.midstLineFade))
        return FilmMidstFrame(paper: paper, name: name, nameX: x, nameY: y, line: line, lineShows: shows)
    }

    /// `meters` from `coordinate` toward `bearing` (degrees from north), on the Earth as a sphere: near enough for a few
    /// kilometres.
    static func ahead(of coordinate: GeoCoordinate, bearing: Double, meters: Double) -> GeoCoordinate {
        let radius = 6_371_000.0
        let angle = bearing * .pi / 180
        let latitude = coordinate.latitude + meters * cos(angle) / radius * 180 / .pi
        let longitude = coordinate.longitude + meters * sin(angle) / (radius * cos(coordinate.latitude * .pi / 180)) * 180 / .pi
        return GeoCoordinate(latitude: latitude, longitude: longitude)
    }
}

extension FilmPlanner {
    /// Beginning B's first flight (Fable: „tief und schräg; die Kamera gleitet schon“, then „sinkt … zum Ort“): looking
    /// at the first stop along the first leg, from low and tilted down to nearer, lower and less tilted, setting off
    /// under the paper and landing at `TripFlight.midstLanding`.
    mutating func midstFlight() -> FilmFlight {
        let first = landed(0)
        let path = FlightPath(from: first.coordinate, width: Film.midstStartDistance * FilmLens.extentPerDistance, to: first.coordinate,
                              width: Film.midstLandDistance * FilmLens.extentPerDistance, rho: Film.firstRho)
        let pitch = PitchPlan(low: Film.midstLandPitch, high: Film.midstStartPitch, lowDistance: Film.midstLandDistance,
                              highDistance: Film.midstStartDistance)
        let time = Film.midstLanding - Film.midstGlideFrom
        var flight = FilmFlight(role: .first, path: path, pace: Film.landingPace(path, seconds: time), start: Film.midstGlideFrom,
                                duration: time, fromHeight: first.height, toHeight: first.height, heading: onward(from: 0), pitch: pitch)
        turning(&flight, at: 0)
        return flight
    }
}
