import Foundation
import AlbumistCore

/// The camera's way over a road (`FilmRoad`): the light runs right on the road, the camera glides softly along it (Fuchs
/// 22.12.2026: „Kann sich die Leicht Linien nicht durch allen Straßen schlängeln?“; answered with a camera that keeps flying
/// calmly). Each point it looks at is the middle of the road around the light, over as many metres as the picture is wide times
/// `soft`: near the ground it keeps to the road, far up it goes only with its great bends.
struct FilmRoadRide: Sendable {
    let road: FilmRoad
    /// The road each point is the middle of, before and after it, in widths of the picture.
    var soft: Double
    /// The width of the picture as a share of its height.
    let shape: Double

    /// How soft the way may be, the softest first (`fitted(to:lens:)`).
    static let softest = [1.6, 1.3, 1.0, 0.8, 0.6, 0.45, 0.3]
    /// The light stays this near the middle of the picture, in shares of its width and height from there.
    static let across = 0.34, along = 0.24

    init(_ road: FilmRoad, lens: FilmLens) {
        self.road = road
        shape = lens.width / lens.height
        soft = Self.softest[0]
    }

    /// The point the camera looks at with the light `along` of the way, `width` metres of ground from the top of the picture to its
    /// bottom.
    func center(along: Double, width: Double) -> GeoCoordinate {
        road.point(along, soft: soft * shape * width)
    }

    /// The softest way over the road on which the light stays well in the picture all through `flight`.
    func fitted(to flight: FilmFlight, lens: FilmLens) -> FilmRoadRide {
        var ride = self
        for soft in Self.softest {
            ride.soft = soft
            var flown = flight
            flown.ride = ride
            if ride.keepsLight(in: flown, lens: lens) { break }
        }
        return ride
    }

    private func keepsLight(in flight: FilmFlight, lens: FilmLens) -> Bool {
        let steps = max(Int((flight.duration * 20).rounded(.up)), 1)
        return (0...steps).allSatisfy { step in
            let time = flight.start + flight.duration * Double(step) / Double(steps), camera = flight.camera(at: time)
            guard let light = lens.project(road.point(flight.spot(at: time).along), height: camera.aim, camera: camera),
                  let middle = lens.project(camera.center, height: camera.aim, camera: camera) else { return false }
            return abs(light.x - middle.x) <= Self.across * lens.width && abs(light.y - middle.y) <= Self.along * lens.height
        }
    }
}

extension FilmPlanner {
    /// Lets the flight from stop `index` run along `track`'s road: as high, as long and as fast as over a straight way of its length.
    func ride(_ flight: inout FilmFlight, along track: FilmRoute.Leg, seconds: (FlightPath) -> Double,
              pace: (FlightPath, Double) -> FlightPace) {
        guard let road = track.road else { return }
        let cruise = flight.path.cruise.map { max($0, Film.cruiseHeight * track.length * FilmLens.extentPerDistance) }
        flight.path = flight.path.over(way: track.length, cruise: cruise)
        flight.duration = seconds(flight.path)
        flight.pace = pace(flight.path, flight.duration)
        flight.ride = FilmRoadRide(road, lens: lens).fitted(to: flight, lens: lens)
    }
}
