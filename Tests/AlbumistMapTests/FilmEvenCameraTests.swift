import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The camera zooms, turns and tilts evenly, without a jolt (Fuchs 22.12.2026: „Sieht immer noch nicht ganz flüssig und
/// hochwertig aus … Besonders das raus und rein zoomen und die Übergänge“). In the recorded film it tipped by 15° within 0.3 s,
/// landing in Siena and leaving it, just where the zoom ran fastest; no test looked at how the camera moves, and none played
/// the recorded film itself (passing two small places).
@Suite("Trip film: the camera moves evenly")
struct FilmEvenCameraTests {
    /// Where a photo covers the screen the camera goes over to the next flight at once (`TripFlight.Visit.dark`).
    static func hidden(_ time: Double, in flight: TripFlight) -> Bool {
        flight.visits.contains { $0.pass == nil && time > $0.dark - 0.05 && time < $0.dark + 0.05 }
    }

    /// How far the ground under five spots of the screen moves from one camera to the next, in points.
    static func steps(from camera: FilmCamera, to next: FilmCamera, lens: FilmLens) -> [(x: Double, y: Double)] {
        [(0.5, 0.5), (0.15, 0.17), (0.85, 0.17), (0.15, 0.82), (0.85, 0.82)].compactMap { spot in
            let x = spot.0 * lens.width, y = spot.1 * lens.height
            guard let ground = lens.ground(x: x, y: y, camera: camera, height: camera.aim),
                  let at = lens.project(ground, height: camera.aim, camera: next) else { return nil }
            return (at.x - x, at.y - y)
        }
    }

    @Test("Flying, the ground's pace on the screen never changes with a jolt, and the camera never tips", arguments: FilmGroundPicturesTests.trips.indices)
    func withoutJolts(trip: Int) {
        let flight = FilmGroundPicturesTests.film(trip: trip, lens: AppleMap.pro), lens = flight.lens.apple, rate = 60.0
        var jolt = (much: 0.0, at: 0.0), tilt = (much: 0.0, at: 0.0), before: [(x: Double, y: Double)] = []
        for frame in 0..<Int(flight.duration * rate) {
            let time = Double(frame) / rate, camera = flight.camera(at: time), next = flight.camera(at: time + 1 / rate)
            if Self.hidden(time, in: flight) { before = []; continue }
            let now = Self.steps(from: camera, to: next, lens: lens)
            if now.count == before.count {
                let change = zip(now, before).map { hypot($0.x - $1.x, $0.y - $1.y) }.max() ?? 0
                if change > jolt.much { jolt = (change, time) }
            }
            let tips = abs(next.pitch - camera.pitch) * rate
            if tips > tilt.much { tilt = (tips, time) }
            before = now
        }
        // The start of the first dive: 1.07. Before, in Siena: 1.82, and tilting by 85° a second; into a town at 1,450 m by 44°, into
        // a trip in one town by 49°. The dive from far up tilts by 32°, in 3D among the houses by 35°.
        #expect(jolt.much < 1.2, "\(jolt.much) points from one frame to the next at \(jolt.at) s")
        #expect(tilt.much < 37, "\(tilt.much)° a second at \(tilt.at) s")
    }
}
