import CoreLocation
import MapKit
import AlbumistCore
import AlbumistMap

/// The ways by car between the trip's places, as Apple's map has them, for the light and the camera of the film (`FilmRoad`; Fuchs
/// 22.12.2026: „Also die schnellste Auto Strecke von einen Punkt zum anderen?“). Apple learns the two places of each way, nothing
/// else, and none near home (`FilmRoadAsk`, docs/PRIVACY.md). Without the internet or an answer the line runs straight.
@MainActor
enum FilmRoads {
    #if DEBUG
    /// The app's tests ask Apple for nothing; the Mac proof's recording turns it on.
    static var isOn = false
    #else
    static let isOn = true
    #endif
    /// All ways are asked for at once. One that has not come by then runs straight. (A simulator just started took 15.6 s for its very
    /// first answer and 0.14 to 0.8 s for every other, run 51159582144; the Mac proof waits longer.)
    static var hardTimeout: Duration = .seconds(4)
    /// The last trip's, for „Nochmal“.
    private static var known: [FilmRoadAsk: [GeoCoordinate]] = [:]

    /// The road from each stop to the next, empty where there is none; `vias`: the places each leg passes, `home`: the trip's, rounded.
    static func between(_ stops: [TripFlight.Stop], vias: [[GeoCoordinate]], home: GeoCoordinate?) async -> [[GeoCoordinate]] {
        guard isOn else { return [] }
        let asks = FilmRoadAsk.all(stops, vias: vias, home: home)
        known = known.filter { asks.contains($0.key) }
        await withTaskGroup(of: (ask: FilmRoadAsk, way: [GeoCoordinate]).self) { group in
            for ask in asks where known[ask] == nil {
                group.addTask { (ask, await way(ask)) }
            }
            for await answer in group where !answer.way.isEmpty { known[answer.ask] = answer.way }
        }
        return FilmRoadAsk.roads(known, to: asks)
    }

    /// The fastest way Apple's map has now; empty without an answer in time.
    private static func way(_ ask: FilmRoadAsk) async -> [GeoCoordinate] {
        let request = MKDirections.Request()
        request.source = item(ask.from)
        request.destination = item(ask.to)
        request.transportType = .automobile
        let directions = MKDirections(request: request), answer = FilmFirstAnswer<[GeoCoordinate]>()
        return await withCheckedContinuation { continuation in
            answer.wait(continuation)
            directions.calculate { response, _ in
                let fastest = response?.routes.min { $0.expectedTravelTime < $1.expectedTravelTime }
                answer.give(fastest.map { points($0.polyline) } ?? [])
            }
            Task { @MainActor in
                try? await Task.sleep(for: hardTimeout)
                if answer.give([]) { directions.cancel() }
            }
        }
    }

    private static func item(_ place: GeoCoordinate) -> MKMapItem {
        MKMapItem(location: CLLocation(latitude: place.latitude, longitude: place.longitude), address: nil)
    }

    nonisolated private static func points(_ line: MKPolyline) -> [GeoCoordinate] {
        UnsafeBufferPointer(start: line.points(), count: line.pointCount).map {
            GeoCoordinate(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude)
        }
    }
}
