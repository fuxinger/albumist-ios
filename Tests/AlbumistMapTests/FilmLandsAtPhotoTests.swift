import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// In 3D the camera lands right where the stop's best photo was taken, up to 6 km beside the place the line runs to. Until
/// 22.12.2026 the flights ended at the place itself wherever the line runs through other places or for 310 km and more: 32 of
/// 49 such landings jumped over to the photo in one frame, 320 m above the ground (second check of 91e068d, M5).
@Suite("Trip film: in 3D the camera flies to where the photo was taken")
struct FilmLandsAtPhotoTests {
    struct Trip: Sendable, CustomTestStringConvertible {
        var name: String
        /// Kilometres between the stops.
        var legs: [Double]
        var close: Set<Int>
        /// The legs that run through a place on the way.
        var through: Set<Int> = []
        var passing: Set<Int> = []
        var longitude = 11.3
        var testDescription: String { name }
    }

    static let trips = [
        Trip(name: "straight", legs: [60, 60], close: [1]),
        Trip(name: "through a place on the way", legs: [60, 60], close: [1], through: [0]),
        Trip(name: "and on through another", legs: [60, 80, 60], close: [1, 2], through: [0, 1, 2]),
        Trip(name: "a long leg", legs: [60, 340, 60], close: [2]),
        Trip(name: "two long legs", legs: [340, 60, 420], close: [0, 1, 3]),
        Trip(name: "long and through places", legs: [60, 400, 60], close: [1, 2], through: [1]),
        Trip(name: "the first and the last stop", legs: [60, 60], close: [0, 2]),
        Trip(name: "past a side place", legs: [50, 40, 50, 60], close: [1, 3], passing: [2]),
        Trip(name: "past a side place, through others", legs: [50, 40, 50, 60], close: [1, 3], through: [1, 2], passing: [2]),
        Trip(name: "across the date line", legs: [60, 60], close: [1], through: [0, 1], longitude: 179.4),
    ]

    static func film(_ trip: Trip, lens: FilmLens = .phone) -> TripFlight {
        let degree = GeoMath.metersPerDegreeLatitude / 1000, latitude = 43.3
        func place(east: Double, north: Double) -> GeoCoordinate {
            GeoCoordinate(latitude: latitude + north / degree,
                          longitude: MapHome.normalizedLongitude(trip.longitude + east / degree / cos(latitude * .pi / 180)))
        }
        var east = [0.0]
        for leg in trip.legs { east.append(east[east.count - 1] + leg * 0.8) }
        // Every other stop lies farther north.
        let north = east.indices.map { $0 % 2 == 0 ? 0 : trip.legs[max($0 - 1, 0)] * 0.6 }
        let stops = east.indices.map { index in
            TripFlight.Stop(coordinate: place(east: east[index], north: north[index]), height: 200,
                            leadCoordinate: place(east: east[index] + 1.2, north: north[index] - 0.9), hasDetailed3D: trip.close.contains(index))
        }
        let vias = trip.legs.indices.map { leg in
            trip.through.contains(leg)
                ? [place(east: (east[leg] + east[leg + 1]) / 2 + 2, north: (north[leg] + north[leg + 1]) / 2 - trip.legs[leg] * 0.08)] : []
        }
        return TripFlight(stops: stops, home: nil, lens: lens, calm: false, bloom: .tightBeats, opening: .signature, ending: .lightRun,
                          legLines: true, highlight: 1, lineupPhotos: true, ride: true, passing: trip.passing, combined: true,
                          beginning: .photoAndRide, vias: vias, edition: .journey)
    }

    @Test("The flight ends right over the photo's place, and the next one sets off from there", arguments: trips)
    func endsThere(trip: Trip) throws {
        let flight = Self.film(trip)
        #expect(flight.passing == trip.passing)
        for stop in trip.close {
            let visit = flight.visits[stop], place = try #require(flight.stops[stop].leadCoordinate)
            // Its light too: the dot stands and the line ends there, not in the middle of the town.
            #expect(GeoMath.distance(place, flight.stops[stop].coordinate) < 1)
            if stop > 0 { #expect(GeoMath.distance(place, flight.route.legs[stop - 1].to) < 1) }
            for time in [visit.arrival - 1e-6, visit.arrival + 1e-6, visit.shrink + 1e-6] {
                let off = GeoMath.distance(flight.camera(at: time).center, place)
                #expect(off < 5, "stop \(stop): \(Int(off)) m from the photo at \(time - visit.arrival) s")
            }
        }
        // The light rides to where the photo grows out of.
        if trip.close.contains(0), let origin = flight.rideOrigin, let descent = flight.openingDescent {
            let place = flight.stops[0].landing
            for time in [descent.upperBound - 1e-6, descent.upperBound + 1e-6] {
                #expect(GeoMath.distance(flight.ridePlace(at: time, origin: origin, descent: descent).coordinate, place) < 5)
            }
        }
    }

    @Test("From frame to frame the camera never jumps while the map shows", arguments: trips, [FilmLens.phone, FilmGroundPicturesTests.small])
    func neverJumps(trip: Trip, lens: FilmLens) {
        let flight = Self.film(trip, lens: lens)
        var most = 0.0, at = 0.0, before = flight.camera(at: 0)
        for frame in 1...Int(flight.duration * 60) {
            let time = Double(frame) / 60, camera = flight.camera(at: time)
            defer { before = camera }
            // Under a photo or the veil the map does not show.
            guard flight.frame(at: time).mapShows, flight.frame(at: time - 1.0 / 60).mapShows else { continue }
            let step = GeoMath.distance(before.center, camera.center) / (camera.distance * FilmLens.extentPerDistance)
            if step > most { (most, at) = (step, time) }
        }
        // Half a picture's height a second is the fastest the ground runs (`trackGround`), a little more as it sets off.
        #expect(most < 0.03, "\(most) of the picture's height at \(at) s")
    }
}
