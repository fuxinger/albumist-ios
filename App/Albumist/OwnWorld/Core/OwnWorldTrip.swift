#if ALBUMIST_OWNER
import Foundation
import AlbumistCore
import AlbumistMap

/// A place of the own world's trip.
struct OwnWorldPlace: Codable, Hashable, Sendable {
    var name: String
    /// Latitude and longitude, in degrees.
    var at: [Double]
    /// Metres above the sea.
    var height: Double
    var isSight: Bool

    enum CodingKeys: String, CodingKey { case name, at = "ort", height = "hoehe", isSight = "sehenswert" }
}

/// The invented trip the own world is seen under: nobody's real one. A landscape brings its own (`reise` in `welt/paket.json`), with the ways
/// between its places as that landscape draws them, so the light runs on its roads (Fuchs 28.12.2026: „Der gelbe Strahl sollte eigentlich wieder
/// die Route nehmen“); one that brings none gets `sample`.
struct OwnWorldTrip: Codable, Hashable, Sendable {
    /// In the order of the trip, one a day.
    var places: [OwnWorldPlace]
    /// For each leg the points of its road; nil: Apple's map is asked, as for any trip.
    var ways: [[[Double]]]?
    /// For each leg the points its road passes, where it goes a long way round.
    var past: [[[Double]]]?

    enum CodingKeys: String, CodingKey { case places = "halte", ways = "strassen", past = "vorbei" }

    static let mostPlaces = 12, mostPoints = 50_000

    /// The film can play it: places and points are on the earth, and there is no road without a leg.
    var isRight: Bool {
        let lines = (ways ?? []) + (past ?? []), points = lines.flatMap(\.self) + places.map(\.at)
        return (2...Self.mostPlaces).contains(places.count) && points.count <= Self.mostPoints
            && (ways ?? []).count < places.count && (past ?? []).count < places.count
            && places.allSatisfy { !$0.name.isEmpty && $0.name.count <= 40 && abs($0.height) < 9_000 }
            && points.allSatisfy { $0.count == 2 && abs($0[0]) <= 85 && abs($0[1]) <= 180 }
    }

    // MARK: For the film

    var stops: [TripFlight.Stop] {
        places.map { TripFlight.Stop(coordinate: Self.coordinate($0.at), height: $0.height, showsSight: $0.isSight) }
    }

    var roads: [[GeoCoordinate]]? { ways.map { $0.map { $0.map(Self.coordinate) } } }

    var vias: [[GeoCoordinate]] { (past ?? []).map { $0.map(Self.coordinate) } }

    var when: String { "Beispielreise · \(places.count) Tage" }

    var facts: FilmFacts {
        let route = FilmRoute(stops.map(\.coordinate), vias: vias, places: vias.map { _ in [] }, roads: roads ?? [])
        let kilometers = Int((route.legs.reduce(0) { $0 + $1.length } / 1_000).rounded())
        return FilmFacts(days: places.count, places: places.count, photos: 24 * places.count, kilometers: kilometers)
    }

    /// What `FilmDirection` makes of it, as of a real trip.
    var direction: FilmDirection { FilmDirection(places: stops.map { .init(coordinate: $0.coordinate, looks: [nil, nil, nil]) }) }

    private static func coordinate(_ at: [Double]) -> GeoCoordinate { GeoCoordinate(latitude: at[0], longitude: at[1]) }

    /// Four public places on Bora Bora.
    static let sample = OwnWorldTrip(places: [
        OwnWorldPlace(name: "Vaitape", at: [-16.506694, -151.751397], height: 4, isSight: false),
        OwnWorldPlace(name: "Otemanu", at: [-16.501614, -151.733274], height: 400, isSight: true),
        OwnWorldPlace(name: "Matira", at: [-16.535851, -151.740875], height: 2, isSight: true),
        OwnWorldPlace(name: "Lagune", at: [-16.536996, -151.735808], height: 2, isSight: true),
    ])
}
#endif
