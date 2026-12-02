import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Second check, round 1 (2.12.2026, S1): for a trip across the globe the last picture looked at the far side of the
/// Earth, 224,000 km away, with neither end of the trip in it, and so did the whole calm version; the tests asked only
/// for legs up to 3,000 km (`ending`, `calmVersion`). These are public cities, never a tester's places.
extension TripFlightTests {
    struct FarTrip {
        let name: String
        let from: GeoCoordinate
        let to: GeoCoordinate
    }

    static let farTrips: [FarTrip] = [
        FarTrip(name: "Lissabon–New York", from: GeoCoordinate(latitude: 38.7223, longitude: -9.1393),
                to: GeoCoordinate(latitude: 40.7128, longitude: -74.0060)),
        FarTrip(name: "München–Bangkok", from: GeoCoordinate(latitude: 48.137, longitude: 11.575),
                to: GeoCoordinate(latitude: 13.7563, longitude: 100.5018)),
        FarTrip(name: "Santiago–Auckland", from: GeoCoordinate(latitude: -33.4489, longitude: -70.6693),
                to: GeoCoordinate(latitude: -36.8485, longitude: 174.7633)),
        FarTrip(name: "München–Kapstadt", from: GeoCoordinate(latitude: 48.137, longitude: 11.575),
                to: GeoCoordinate(latitude: -33.9249, longitude: 18.4241)),
        FarTrip(name: "New York–Tokio", from: GeoCoordinate(latitude: 40.7128, longitude: -74.0060),
                to: GeoCoordinate(latitude: 35.6762, longitude: 139.6503)),
        FarTrip(name: "Lissabon–Tokio", from: GeoCoordinate(latitude: 38.7223, longitude: -9.1393),
                to: GeoCoordinate(latitude: 35.6762, longitude: 139.6503)),
        FarTrip(name: "München–Sydney", from: GeoCoordinate(latitude: 48.137, longitude: 11.575),
                to: GeoCoordinate(latitude: -33.8688, longitude: 151.2093)),
        FarTrip(name: "München–Auckland", from: GeoCoordinate(latitude: 48.137, longitude: 11.575),
                to: GeoCoordinate(latitude: -36.8485, longitude: 174.7633)),
        // Second check, round 2 (2.12.2026, N4): between 11,200 and 16,300 km no pair was asked, and from about
        // 11,500 km, north to south above all, the whole trip often does not fit above the titles.
        FarTrip(name: "München–Buenos Aires", from: GeoCoordinate(latitude: 48.137, longitude: 11.575),
                to: GeoCoordinate(latitude: -34.6037, longitude: -58.3816)),
        FarTrip(name: "Lissabon–Singapur", from: GeoCoordinate(latitude: 38.7223, longitude: -9.1393),
                to: GeoCoordinate(latitude: 1.3521, longitude: 103.8198)),
        FarTrip(name: "London–Bali", from: GeoCoordinate(latitude: 51.5074, longitude: -0.1278),
                to: GeoCoordinate(latitude: -8.65, longitude: 115.2167)),
        FarTrip(name: "München–Perth", from: GeoCoordinate(latitude: 48.137, longitude: 11.575),
                to: GeoCoordinate(latitude: -31.9505, longitude: 115.8605)),
    ]

    /// Up to this far apart the whole trip always fits above the closing titles (docs/KNOWN_LIMITATIONS.md).
    static let alwaysFits = 11_200_000.0

    /// Whether `points` lie in the band above the closing titles through `camera`, a hundredth of the screen to spare.
    static func inFinaleBand(_ points: [GeoCoordinate], camera: FilmCamera, lens: FilmLens) -> Bool {
        let band = TripFlight.finaleBand
        return points.allSatisfy { point in
            guard let spot = lens.project(point, camera: camera) else { return false }
            return spot.x >= (band.left - 0.01) * lens.width && spot.x <= (band.right + 0.01) * lens.width
                && spot.y >= (band.top - 0.01) * lens.height && spot.y <= (band.bottom + 0.01) * lens.height
        }
    }

    @Test("Across the globe the film ends on the whole trip above the closing titles, and the calm version shows it",
          arguments: farTrips.indices)
    func farTripsEndOnTheTrip(index: Int) throws {
        let trip = Self.farTrips[index]
        let stops = [TripFlight.Stop(coordinate: trip.from), TripFlight.Stop(coordinate: trip.to)]
        let points = stops.map(\.coordinate)
        let finale = TripFlight.finaleView(stops: stops, home: nil, lens: .phone)
        #expect(finale.distance <= TripFlight.farthestFinaleDistance, "\(trip.name): \(Int(finale.distance / 1_000)) km away")
        let film = TripFlight(stops: stops, home: nil)
        let calm = TripFlight(stops: stops, home: nil, calm: true)
        let cameras = [("film", film.camera(at: film.endCardTime + TripFlight.endCardLead)), ("calm", calm.camera(at: calm.start))]
        if GeoMath.distance(trip.from, trip.to) < Self.alwaysFits { #expect(finale.fits, "\(trip.name)") }
        if finale.fits {
            for (version, camera) in cameras {
                #expect(Self.inFinaleBand(points, camera: camera, lens: .phone), "\(trip.name), \(version): the trip is not above the titles")
            }
        } else {
            // Nearly half way round the globe no picture has the whole trip above the titles: the Earth with the trip's
            // middle, both ends on the screen where the globe shows them, never neither end (docs/KNOWN_LIMITATIONS.md).
            let middle = try #require(GeoMath.centroid(points))
            let bothShow = GeoMath.distance(trip.from, trip.to) < 17_000_000
            for (version, camera) in cameras {
                #expect(GeoMath.distance(camera.center, middle) < 1_500_000, "\(trip.name), \(version): looks away from the trip")
                #expect(points.contains { FilmLens.phone.project($0, camera: camera) != nil }, "\(trip.name), \(version): no end in view")
                #expect(!bothShow || points.allSatisfy { FilmLens.phone.shows($0, camera: camera, margin: 0.04) },
                        "\(trip.name), \(version): an end off the screen")
            }
        }
    }
}
