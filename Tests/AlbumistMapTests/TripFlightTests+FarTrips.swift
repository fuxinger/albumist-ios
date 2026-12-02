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
        FarTrip(name: "München–New York", from: GeoCoordinate(latitude: 48.137, longitude: 11.575),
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

    /// Up to this far apart the whole trip always fits above the closing titles (docs/KNOWN_LIMITATIONS.md): upright, from
    /// as far as Apple's map goes (`FilmLens.farthestDistance`), the band above the titles spans about 7,300 km from west
    /// to east (searched 2.12.2026 in steps of 250 km and 15°, away from the poles).
    static let alwaysFits = 7_000_000.0

    /// Everyday trips whose flights rise past where Apple's map turns flat: held upright, the screen shows only 0.24 times
    /// the camera's distance across, so a leg of 2,000 km from west to east rises above 8,000 km (the film's profile,
    /// 2.12.2026: Lissabon–Athen 15,500 km, New York–Los Angeles 20,800 km). Public cities only.
    static let wideTrips: [WideTrip] = [
        WideTrip(name: "New York–Los Angeles", stops: [newYork, losAngeles], home: nil),
        WideTrip(name: "New York–Chicago–Los Angeles", stops: [newYork, GeoCoordinate(latitude: 41.8781, longitude: -87.6298), losAngeles], home: nil),
        WideTrip(name: "Lissabon–Athen", stops: [GeoCoordinate(latitude: 38.7223, longitude: -9.1393), GeoCoordinate(latitude: 37.9838, longitude: 23.7275)],
                 home: nil),
        WideTrip(name: "Bangkok–Bali", stops: [bangkok, GeoCoordinate(latitude: -8.65, longitude: 115.2167)], home: nil),
        WideTrip(name: "Thailand from München", stops: [bangkok, GeoCoordinate(latitude: 18.7883, longitude: 98.9853),
                                                        GeoCoordinate(latitude: 7.8804, longitude: 98.3923)], home: home),
        WideTrip(name: "New York–Boston from München", stops: [newYork, GeoCoordinate(latitude: 42.3601, longitude: -71.0589)], home: home),
        WideTrip(name: "Sydney–Melbourne from München", stops: [GeoCoordinate(latitude: -33.8688, longitude: 151.2093),
                                                                GeoCoordinate(latitude: -37.8136, longitude: 144.9631)], home: home),
    ]
    /// Second check 2.12.2026, round 3 (Z91): many places in one region, then one far away last. The rise from it to
    /// the whole trip asked for up to 48,212 km and stood at the film's 36,000 km for up to 2.8 s; the trips here had
    /// two or three places, the last one near the trip's middle.
    static let farLastTrips: [WideTrip] = [
        WideTrip(name: "Europa, dann Sydney", stops: europe + [GeoCoordinate(latitude: -33.8688, longitude: 151.2093)], home: nil),
        WideTrip(name: "Europa, dann Auckland", stops: europe + [GeoCoordinate(latitude: -36.8485, longitude: 174.7633)], home: nil),
        WideTrip(name: "Europa, dann Honolulu", stops: europe + [GeoCoordinate(latitude: 21.3069, longitude: -157.8583)], home: nil),
    ]
    /// München, Paris, Rom, Wien, Berlin.
    static let europe = [GeoCoordinate(latitude: 48.137, longitude: 11.575), GeoCoordinate(latitude: 48.8566, longitude: 2.3522),
                         GeoCoordinate(latitude: 41.9028, longitude: 12.4964), GeoCoordinate(latitude: 48.2082, longitude: 16.3738),
                         GeoCoordinate(latitude: 52.52, longitude: 13.405)]

    struct WideTrip {
        let name: String
        let stops: [GeoCoordinate]
        let home: GeoCoordinate?
    }
    static let losAngeles = GeoCoordinate(latitude: 34.0522, longitude: -118.2437)
    static let newYork = GeoCoordinate(latitude: 40.7128, longitude: -74.0060)
    static let bangkok = GeoCoordinate(latitude: 13.7563, longitude: 100.5018)

    /// Mac proof 2.12.2026 (run 46886846399, a map of 390 × 844 points): far out Apple's 3D map drops any tilt (25° kept
    /// at 8,000 km, none at 16,000 km and farther) and goes no farther than 38,953 km, whatever the camera asks. The film
    /// asked for 10° up to 40,684 km (München–Sydney) and its last picture up to 60,000 km: the picture would have turned
    /// flat at once, and stood while the film went on climbing.
    @Test("Far out the film asks Apple's map for no tilt it drops and no distance it refuses, and turns flat smoothly")
    func farOutWithinApplesLimits() {
        #expect(FilmLens.tiltGoneAt <= 8_000_000 && FilmLens.farthestDistance <= 38_953_233 * 0.95)
        let trips = Self.farTrips.map { WideTrip(name: $0.name, stops: [$0.from, $0.to], home: nil) } + Self.wideTrips + Self.farLastTrips
        for trip in trips {
            let stops = trip.stops.map { TripFlight.Stop(coordinate: $0) }
            for flight in [TripFlight(stops: stops, home: trip.home), TripFlight(stops: stops, home: trip.home, calm: true)] {
                var previous: FilmCamera?
                var farthest = 0.0, tiltedFar = 0.0, fastestTilt = 0.0
                for t in stride(from: flight.start, through: flight.duration, by: 1.0 / 30) {
                    let frame = flight.frame(at: t), camera = frame.camera
                    farthest = max(farthest, camera.distance)
                    if camera.distance >= FilmLens.tiltGoneAt { tiltedFar = max(tiltedFar, camera.pitch) }
                    // Above 500 km only turning flat changes the tilt (`PitchPlan` ends by 120 km).
                    if Self.mapShows(frame), let before = previous, min(before.distance, camera.distance) > 500_000 {
                        fastestTilt = max(fastestTilt, abs(camera.pitch - before.pitch) * 30)
                    }
                    previous = Self.mapShows(frame) ? camera : nil
                }
                #expect(farthest < FilmLens.farthestDistance, "\(trip.name): \(Int(farthest / 1_000)) km away")
                #expect(tiltedFar == 0, "\(trip.name): tilted \(tiltedFar)° beyond \(Int(FilmLens.tiltGoneAt / 1_000)) km")
                // Landing, the film tilts the picture up to 25° a second (measured 2.12.2026); turning flat is no faster.
                #expect(fastestTilt <= 25, "\(trip.name): tilts \(fastestTilt)° a second")
            }
        }
    }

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
        // From the last picture to the end of the glide under the closing titles (round 3, Z90: München–Auckland showed
        // no end from a second after the last picture on; only its first moment was asked).
        let glide = stride(from: film.endCardTime + TripFlight.endCardLead, through: film.duration, by: 0.25)
        let cameras = glide.map { ("film at \($0) s", film.camera(at: $0)) } + [("calm", calm.camera(at: calm.start))]
        if GeoMath.distance(trip.from, trip.to) < Self.alwaysFits { #expect(finale.fits, "\(trip.name)") }
        if finale.fits {
            for (version, camera) in cameras {
                #expect(Self.inFinaleBand(points, camera: camera, lens: .phone), "\(trip.name), \(version): the trip is not above the titles")
            }
        } else {
            // Far round the globe no picture has the whole trip above the titles: the Earth with the trip's middle, both
            // ends on the screen where a picture from as far as Apple's map goes shows them; else turned towards the
            // last place until it shows, never neither end (Mac proof 2.12.2026: upright the Earth is then wider than the
            // screen, nearly opposite ends lie behind its rim; docs/KNOWN_LIMITATIONS.md).
            let middle = try #require(GeoMath.centroid(points))
            let widest = TripFlight.camera(looking: middle, height: 0, distance: TripFlight.farthestFinaleDistance, pitch: 0, heading: 0)
            let bothCan = points.allSatisfy { FilmLens.phone.shows($0, camera: widest, margin: TripFlight.globeMargin) }
            for (version, camera) in cameras {
                if bothCan {
                    #expect(GeoMath.distance(camera.center, middle) < 1_500_000, "\(trip.name), \(version): looks away from the trip")
                    #expect(points.allSatisfy { FilmLens.phone.shows($0, camera: camera, margin: 0.04) }, "\(trip.name), \(version): an end off the screen")
                } else {
                    #expect(points.contains { FilmLens.phone.shows($0, camera: camera, margin: 0.04) }, "\(trip.name), \(version): no end on the screen")
                }
            }
        }
    }
}
