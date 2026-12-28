#if ALBUMIST_OWNER
import Foundation
import AlbumistCore
import AlbumistMap

/// The invented trip the own world is seen under: four public places on Bora Bora, nobody's real trip.
enum OwnWorldSample {
    struct Place: Sendable {
        var name: String
        var day: Int
        var stop: TripFlight.Stop
    }

    static let title = "Bora Bora"
    static let when = "Beispielreise · 4 Tage"
    static let facts = FilmFacts(days: 4, places: 4, photos: 96, kilometers: 8)

    static let places: [Place] = [
        Place(name: "Vaitape", day: 1, stop: stop(-16.506694, -151.751397, height: 4, isSight: false)),
        Place(name: "Otemanu", day: 2, stop: stop(-16.501614, -151.733274, height: 400, isSight: true)),
        Place(name: "Matira", day: 3, stop: stop(-16.535851, -151.740875, height: 2, isSight: true)),
        Place(name: "Lagune", day: 4, stop: stop(-16.536996, -151.735808, height: 2, isSight: true)),
    ]

    static var stops: [TripFlight.Stop] { places.map(\.stop) }

    /// What `FilmDirection` makes of it, as of a real trip.
    static var direction: FilmDirection {
        FilmDirection(places: places.map { .init(coordinate: $0.stop.coordinate, looks: [nil, nil, nil]) })
    }

    private static func stop(_ latitude: Double, _ longitude: Double, height: Double, isSight: Bool) -> TripFlight.Stop {
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: latitude, longitude: longitude), height: height, showsSight: isSight)
    }
}
#endif
