import CoreLocation
import MapKit
import AlbumistCore
import AlbumistMap

/// The ways by car between the trip's places, as Apple's map has them, for the light and the camera of the film (`FilmRoad`; Fuchs
/// 22.12.2026: „Also die schnellste Auto Strecke von einen Punkt zum anderen?“). Apple learns the two places of each way, nothing
/// else, and none near a home (`FilmRoadAsk`, docs/PRIVACY.md). Without the internet or an answer the line runs straight.
@MainActor
enum FilmRoads {
    #if DEBUG
    /// The app's tests ask Apple for nothing; the Mac proof's recording turns it on.
    static var isOn = ProcessInfo.processInfo.environment["TOUR_LOOKS"] != nil // A219, only on the review's branch
    #else
    static let isOn = true
    #endif
    /// All ways are asked for at once. One that has not come by then runs straight. (A simulator just started took 15.6 s for its very
    /// first answer and 0.14 to 0.8 s for every other, run 51159582144; the Mac proof waits longer.)
    static var hardTimeout: Duration = .seconds(4)
    /// The last trip's, for „Nochmal“.
    private static var known: [FilmRoadAsk: [GeoCoordinate]] = [:]

    /// The road from each of the film's `landings` to the next, empty where there is none (and without a film, nil); `seen`: where photos
    /// were taken on the way of each leg, `homes`: those of the trip's time and today's, nil where one is not known (`FilmRoadAsk.all`).
    /// Closed meanwhile, the film asks for none.
    static func between(_ landings: FilmLandings?, seen: [[GeoCoordinate]], homes: [GeoCoordinate]?) async -> [[GeoCoordinate]] {
        guard isOn, !Task.isCancelled, let landings else { return [] }
        let asks = FilmRoadAsk.all(landings, seen: seen, homes: homes)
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
