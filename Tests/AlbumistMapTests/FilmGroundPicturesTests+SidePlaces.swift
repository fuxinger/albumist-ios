import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The camera climbs far up and comes down again: a picture from up there must be gone by then. Until 22.12.2026 it lay there
/// until the next landing, grown up to 373 times (second check of 91e068d).
extension FilmGroundPicturesTests {
    static let farAndNear = [
        [(54.57, 20.54), (53.75, 21.34), (54.02, 28.85), (54.44, 29.33), (55.12, 28.61), (54.31, 27.71), (55.11, 28.45), (56.22, 25.8), (58.2, 27.84),
         (58.18, 27.5)],
        [(40.15, 18.74), (40.56, 18.68), (40.81, 18.93), (40.5, 17.26), (42.91, 15.92), (43.68, 17.13), (45.61, 20.06), (45.78, 19.25), (45.87, 19.75),
         (44.27, 25.3)],
    ]

    @Test("No picture ever lies there far larger than taken, on trips with far flights and side places", arguments: farAndNear.indices)
    func neverHugelyGrown(trip: Int) {
        let flight = Self.film(Self.farAndNear[trip].map { TripFlight.Stop(coordinate: GeoCoordinate(latitude: $0.0, longitude: $0.1)) })
        #expect(flight.visits.contains { $0.pass != nil } && flight.duration > 100)
        var largest = 0.0
        for shot in flight.groundShots() {
            // One that comes under the others shows only at the screen's edge at first.
            for time in stride(from: shot.under ? shot.from + 0.1 : shot.fadesFrom, to: shot.until, by: 0.05) {
                let place = FilmGroundPlace(shot: shot.camera, taken: shot.lens, camera: flight.camera(at: time), lens: flight.lens, beyond: .infinity)
                largest = max(largest, place?.scale ?? 0)
            }
        }
        #expect(largest < TripFlight.groundLargestScale + 1, "\(largest) times larger than taken")
    }

    @Test("Where only one grown past `largestScale` is due, a fitting other one shows, or Apple's map, never the blur")
    func neverABlur() {
        let here = GeoCoordinate(latitude: 43.3183, longitude: 11.3314), lens = FilmLens.phone
        let far = FilmGroundShot(camera: FilmCamera(center: here, distance: 900_000, pitch: 0, heading: 0), lens: lens, from: 0, until: 10)
        let near = FilmGroundShot(camera: FilmCamera(center: here, distance: 9_000, pitch: 0, heading: 0), lens: lens, from: 20, until: 30)
        let camera = FilmCamera(center: here, distance: 6_000, pitch: 0, heading: 0)
        for (ready, shows) in [([0, 1], [1]), ([0], [])] as [(Set<Int>, [Int])] {
            var cover = FilmGroundCover(shots: [far, near], lens: lens), shown: [Int] = []
            for frame in 0..<30 { shown = cover.layers(at: 5 + Double(frame) / 60, camera: camera, drawn: false, ready: ready).map(\.index) }
            #expect(shown == shows)
        }
    }
}
