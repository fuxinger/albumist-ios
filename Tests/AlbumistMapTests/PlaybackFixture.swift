import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Trips for the tests of the map and the trip film: a route through given points on given days, built as
/// `TripGeometry.build` would leave it (one place per point, the route in order, the photos of
/// each day counted), without photo facts.
enum PlaybackFixture {
    static let firstDay = LocalDay(year: 2023, month: 6, day: 10)

    static func at(_ latitude: Double, _ longitude: Double) -> GeoCoordinate { GeoCoordinate(latitude: latitude, longitude: longitude) }

    /// A trip from `firstDay` over `days` days (at least up to the last point's day) whose route
    /// visits `points` (a coordinate and the day offset from `firstDay`) in order; each point is
    /// its own place "Ort 1", "Ort 2", ... with 10 photos. `extraPhotos` adds photos on days
    /// (offset: count), say for a day with photos but no new place.
    static func geometry(_ points: [(GeoCoordinate, Int)], days: Int? = nil, extraPhotos: [Int: Int] = [:]) -> TripGeometry {
        var places: [TripPlace] = []
        var route: [RoutePoint] = []
        var photos: [Int: Int] = extraPhotos
        for (i, point) in points.enumerated() {
            let day = LocalDay(dayNumber: firstDay.dayNumber + point.1)
            places.append(TripPlace(coordinate: point.0, name: "Ort \(i + 1)", countryKey: "IS", photoCount: 10, days: [day],
                                    coverCandidates: [AssetID("photo-\(i)")]))
            let arrival = Date(timeIntervalSince1970: Double(day.dayNumber) * 86_400 + Double(9 + i % 10) * 3_600)
            route.append(RoutePoint(placeIndex: i, arrival: arrival, departure: arrival.addingTimeInterval(1_800), day: day))
            photos[point.1, default: 0] += 10
        }
        let legs = zip(points, points.dropFirst()).map { RouteLeg(meters: GeoMath.distance($0.0, $1.0), withoutPhotos: false) }
        let lastOffset = max((days ?? 1) - 1, points.map(\.1).max() ?? 0)
        let dayCounts = photos.keys.sorted().map { TripDay(day: LocalDay(dayNumber: firstDay.dayNumber + $0), photoCount: photos[$0] ?? 0, placeIndex: nil) }
        let start = Date(timeIntervalSince1970: Double(firstDay.dayNumber) * 86_400)
        return TripGeometry(id: AlbumistID("playback-test"), start: start, end: start.addingTimeInterval(Double(lastOffset + 1) * 86_400),
                            timeZoneIdentifier: "UTC", firstDay: firstDay, lastDay: LocalDay(dayNumber: firstDay.dayNumber + lastOffset),
                            photoCount: photos.values.reduce(0, +), dayCounts: dayCounts, dayPlaces: [], places: places, route: route, legs: legs,
                            destinationIndex: places.isEmpty ? nil : 0, destination: points.first?.0 ?? at(64, -19), countryPhotos: [:],
                            mainCountryKey: nil, airborneCount: 0)
    }
}
