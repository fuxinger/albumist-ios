import Foundation
@testable import AlbumistCore
@testable import AlbumistMap

/// The film the app makes today without any probe option (`TripFlight(stops:home:lens:calm:)`) for a few sample trips,
/// and its fingerprint: the same code in main and in the branch it is compared with (`FilmDefaultPathTests`).
enum FilmFingerprint {
    static let dolomites = GeoCoordinate(latitude: 46.6008, longitude: 11.7235)
    static let home = GeoCoordinate(latitude: 48.137, longitude: 11.575)

    /// `count` stops `km` apart, alternately to the east and the north-east (as `TripFlightTests.stops`).
    static func stops(_ km: Double, count: Int) -> [TripFlight.Stop] {
        var stops: [TripFlight.Stop] = []
        var here = dolomites
        for index in 0..<count {
            stops.append(TripFlight.Stop(coordinate: here, height: index == 0 ? 2_500 : 300))
            let bearing = (index % 2 == 0 ? 80.0 : 20.0) * .pi / 180
            here = AzimuthalEquidistantProjection(center: here).unproject(x: km * 1_000 * sin(bearing), y: km * 1_000 * cos(bearing))
        }
        return stops
    }

    /// Six public places in Tuscany (as `TripFlightCruiseTests.tuscany`).
    static let tuscany = [
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.0925, longitude: 11.7808), height: 605),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.0642, longitude: 11.6108), height: 410),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.0580, longitude: 11.4890), height: 564),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.3183, longitude: 11.3314), height: 322),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.4677, longitude: 11.0432), height: 324),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.7687, longitude: 11.2531), height: 50),
    ]

    /// A sample trip: its name, stops, home (or none) and whether the film is the calm version.
    struct Trip {
        var name: String
        var stops: [TripFlight.Stop]
        var home: GeoCoordinate?
        var calm = false
    }

    static let trips: [Trip] = [
        Trip(name: "2 km, 3 stops, home", stops: stops(2, count: 3), home: home),
        Trip(name: "30 km, 3 stops, home", stops: stops(30, count: 3), home: home),
        Trip(name: "300 km, 5 stops", stops: stops(300, count: 5), home: nil),
        Trip(name: "3000 km, 5 stops", stops: stops(3_000, count: 5), home: nil),
        Trip(name: "Tuscany, 6 stops", stops: tuscany, home: nil),
        Trip(name: "40 km, 14 stops, home", stops: stops(40, count: 14), home: home),
        Trip(name: "Tuscany, Reduce Motion", stops: tuscany, home: nil, calm: true),
    ]

    static func film(_ index: Int) -> TripFlight {
        let trip = trips[index]
        return TripFlight(stops: trip.stops, home: trip.home, calm: trip.calm)
    }

    /// The sample trip's film asked for every option of the new film (as `FilmDirection` sets them), in `edition`.
    static func everything(_ index: Int, edition: FilmEdition) -> TripFlight {
        let trip = trips[index]
        let last = trip.stops.count - 1
        let pair = PhotoPair(first: 1.5, second: 0.75)
        let passing = TripFlight.sidePlaces(photos: trip.stops.indices.map { 10 + 7 * ($0 % 3) }, keep: [1])
        return TripFlight(stops: trip.stops, home: trip.home, calm: trip.calm, bloom: .tightBeats, pairs: [1: pair], opening: .signature,
                          ending: .lightRun, titles: 600, legLines: true, highlight: min(1, last), lineupPhotos: true, wholeFirst: 0,
                          ride: true, passing: passing, postcardLengths: Dictionary(uniqueKeysWithValues: passing.map { ($0, 30) }),
                          combined: true, longerCaptions: true, beginning: .photoAndRide, edition: edition)
    }

    /// Its times (the start, the length, the closing titles and their buttons; each stop's landing, full photo and the
    /// photo going back), then at 13 moments evenly over it the camera (distance, centre, tilt, heading) and the line.
    static func print(_ flight: TripFlight) -> [(name: String, value: Double)] {
        var values: [(String, Double)] = [("start", flight.start), ("length", flight.duration), ("closing titles", flight.endCardTime),
                                          ("buttons", flight.endButtonsTime), ("stops", Double(flight.visits.count))]
        for (stop, visit) in flight.visits.enumerated() {
            values += [("stop \(stop) landing", visit.arrival), ("stop \(stop) photo full", visit.full), ("stop \(stop) photo back", visit.shrink)]
        }
        for step in 0...12 {
            let frame = flight.frame(at: flight.start + (flight.duration - flight.start) * Double(step) / 12)
            let camera = frame.camera, at = "moment \(step)/12"
            values += [("\(at) distance", camera.distance), ("\(at) latitude", camera.center.latitude),
                       ("\(at) longitude", camera.center.longitude), ("\(at) tilt", camera.pitch), ("\(at) heading", camera.heading),
                       ("\(at) line", frame.lineTips.reduce(0, +))]
        }
        return values
    }
}
