import Foundation
import AlbumistCore

/// The map behind a stop's photos when they leave it in sight (the photo fan). Hidden under a full-screen photo the film
/// cuts to the next flight's first view at once (`shots` at `Visit.dark`) and visits that flight's views (`FilmPreload`);
/// behind the fan both showed, as other places and grey ground (recording of 22.12.2026, run 50935063795).
extension TripFlight {
    /// Whether `count` photos of `stop` lie over the map as the fan: at a landing, from two on, or one over a town Apple has in 3D. `softly`:
    /// also any other single one, over a ground the film ends softly on (`FilmSoftLanding`).
    public func fans(_ stop: Int, photos count: Int, softly: Bool = false) -> Bool {
        guard edition == .journey, wholeFirst != stop, visits.indices.contains(stop), visits[stop].pass == nil else { return false }
        return count >= 2 || count == 1 && (softly || stops.indices.contains(stop) && stops[stop].hasDetailed3D)
    }

    /// How fast the view turns from the place's direction to the next flight's, on average, in degrees a second: a large
    /// turn goes on into the flight instead of spinning the map behind the photos.
    static let openTurnRate = 15.0
    /// The turn is over this long before the next place.
    static let openTurnMargin = 1.5

    /// The camera at `time` after the landing at `stop` with the map in sight, from the moment a full-screen photo would
    /// hide it until it looks as the next flight does; nil outside that time, when it is the film's own.
    public func openCamera(after stop: Int, at time: Double) -> FilmCamera? {
        guard visits.indices.contains(stop), visits[stop].pass == nil else { return nil }
        let visit = visits[stop], leaves = visit.departs ?? visit.dark
        guard time >= visit.dark, visit.shrink > leaves, let stay = shots.last(where: { $0.start < visit.dark })?.shot else { return nil }
        guard time >= leaves else { return stay.camera(at: time) }
        let next = camera(at: visit.shrink)
        let whole = abs(FilmCamera.turn(from: next.heading, to: stay.camera(at: visit.shrink).heading))
        let seconds = max(min(whole / Self.openTurnRate, openTurnEnd(after: stop) - leaves), visit.shrink - leaves)
        guard time < leaves + seconds else { return nil }

        var view = camera(at: time)
        let here = stay.camera(at: min(time, visit.shrink))
        if time < visit.shrink {
            let share = FlightPace.smootherstep((time - leaves) / (visit.shrink - leaves))
            func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * share }
            let east = FilmCamera.turn(from: here.center.longitude, to: next.center.longitude)
            view = FilmCamera(center: GeoCoordinate(latitude: mix(here.center.latitude, next.center.latitude),
                                                    longitude: here.center.longitude + east * share),
                              distance: exp(mix(log(here.distance), log(next.distance))), pitch: mix(here.pitch, next.pitch),
                              heading: next.heading, aim: mix(here.aim, next.aim))
        }
        let left = 1 - FlightPace.smoothstep((time - leaves) / seconds)
        view.heading = FilmCamera.normalized(view.heading + FilmCamera.turn(from: next.heading, to: here.heading) * left)
        return view
    }

    /// Until when the turn may go on: into the next flight, but not into the climb to the trip's last view, which looks
    /// north, nor into a time jump.
    private func openTurnEnd(after stop: Int) -> Double {
        guard visits.indices.contains(stop + 1), !jumps.contains(where: { $0.from == stop }) else { return visits[stop].shrink }
        return min(visits[stop + 1].arrival, visits[stop + 1].open) - Self.openTurnMargin
    }
}
