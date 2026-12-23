import Foundation
import AlbumistCore

/// Where the album (`FilmOpening.album`, `FilmEnding.album`) and the film over Apple's map meet (A185).
extension TripFlight {
    /// The camera's distance from the first stop where the clouds open: far enough that the album's own land may still lie under them,
    /// near enough that Apple's map shows every street as they go.
    public static let albumDistance = 6_500.0
    /// The hidden map loads under the album before the film's 0, as under the bright paper (`midstPaperSeconds`); the film waits there for
    /// the clouds (`FilmTimeline`, `isHeld`).
    static let albumSeconds = 1.0
    /// Over a trip that no view shows whole (`overview`) the way down begins here.
    static let albumHigh = 60_000.0
    /// The light has run and the map stands still: a moment to look before it becomes the album's page ...
    static let farewellRest = 0.6
    /// ... whose picture lies over the map from the first moment; the map is not needed any more this long after it.
    static let farewellCovers = 0.1

    /// The camera under the album's thickest clouds: the album dives to the same view (`TravelBookSheet.landing`).
    public var albumCamera: FilmCamera { camera(at: 0) }

    static func over(_ stop: Stop) -> FilmCamera {
        camera(looking: stop.coordinate, height: 0, distance: albumHigh, pitch: 0, heading: 0)
    }

    /// How long after it set off a flight comes nearer than `albumDistance` for good.
    static func albumEntry(_ flight: FilmFlight) -> Double {
        let steps = 600
        for step in stride(from: steps, through: 0, by: -1) {
            let time = flight.duration * Double(step) / Double(steps)
            if flight.spot(at: flight.start + time).width / FilmLens.extentPerDistance > albumDistance { return time }
        }
        return 0
    }
}

extension TripFlight {
    /// The whole trip's line for the album's page: along the film's roads, a leg without one along the ground.
    public var albumLine: [GeoCoordinate] {
        route.legs.flatMap { leg in
            guard let road = leg.road else { return leg.points }
            return (0...48).map { road.point(Double($0) / 48) }
        }
    }
}
