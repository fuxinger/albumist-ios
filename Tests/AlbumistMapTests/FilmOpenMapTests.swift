import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Behind the photo fan the map stays in sight, so it must stay with the film (recording of 22.12.2026, run 50935063795: the
/// hidden map's visits to the next flight showed there, as grey ground and as the woods round San Gimignano behind Siena's
/// photos; no test had played the film with its map uncovered).
@Suite("Trip film: the map behind the photo fan")
struct FilmOpenMapTests {
    static let flight = TripFlight(stops: FilmSprintBMapTests.tuscanyTenStops, home: nil, lens: .phone, calm: false,
                                           bloom: .tightBeats, opening: .signature, ending: .lightRun, legLines: true, highlight: 3,
                                           lineupPhotos: true, ride: true, passing: [2, 4, 6, 8], combined: true,
                                           beginning: .photoAndRide, edition: .journey)

    private struct Shown {
        var time: Double
        var frame: FilmFrame
        var visiting: Bool
    }

    /// Plays the film at 60 frames a second against a map that needs `drawSeconds` for each new picture, each landing's
    /// photos as the fan if `fans`, as `FilmPlayer` does it: by the photo of the frame before.
    private static func play(fans: Bool, drawSeconds: Double) -> [Shown] {
        var playback = FilmPlayback(flight)
        var map = FilmPlaybackTests.SlowMap(seconds: drawSeconds)
        var shown: [Shown] = [], now = 0.0, fan: Int?
        while !playback.isFinished && now < 600 {
            let frame = playback.frame(at: now, drawn: map.drawn(at: now), openAt: fan)
            fan = frame.photo.flatMap { fans && flight.visits[$0.stop].pass == nil ? $0.stop : nil }
            map.show(frame.camera, at: now)
            shown.append(Shown(time: playback.time, frame: frame, visiting: playback.isVisiting))
            now += 1.0 / 60
        }
        return shown
    }

    @Test("The map never leaves the place for a hidden visit, and the film never stands still behind a fan", arguments: [0.05, 0.6, 5.0])
    func staysWithTheFilm(drawSeconds: Double) {
        let flight = Self.flight
        let shown = Self.play(fans: true, drawSeconds: drawSeconds)
        var frames = 0
        for one in shown {
            guard let visit = flight.visits.first(where: { $0.pass == nil && one.time > $0.open + 0.1 && one.time < $0.closed - 0.1 }) else { continue }
            frames += 1
            #expect(!one.visiting && one.frame.mapDim == 0 && one.frame.mapShows, "at \(one.time)")
            let off = GeoMath.distance(one.frame.camera.center, flight.camera(at: visit.arrival).center)
            if one.time < visit.shrink { #expect(off < 700, "\(off) m from the place at \(one.time)") }
        }
        #expect(frames > 60 * 10)
        // Time stands still only under the title, never while a fan is open.
        for (before, after) in zip(shown, shown.dropFirst()) where before.time == after.time {
            #expect(!flight.visits.contains { $0.pass == nil && before.time > $0.open + 0.1 && before.time < $0.closed - 0.1 }, "stands at \(before.time)")
        }
    }

    @Test("It moves on without a cut or a spin, and looks as the film does before the next place")
    func noCut() {
        let flight = Self.flight, landings = flight.visits.indices.filter { flight.visits[$0].pass == nil }
        let shown = Self.play(fans: true, drawSeconds: 0.05)
        var turn = 0.0, last = 0.0, tilt = 0.0, zoom = 0.0
        for (before, after) in zip(shown, shown.dropFirst()) where after.time > before.time && after.time < flight.endCardTime {
            guard let stop = landings.last(where: { flight.visits[$0].dark - 0.3 < before.time }),
                  before.time < flight.visits[stop].closed + 6 else { continue }
            let seconds = after.time - before.time, a = before.frame.camera, b = after.frame.camera
            let turned = abs(FilmCamera.turn(from: a.heading, to: b.heading)) / seconds
            if stop == landings.last { last = max(last, turned) } else { turn = max(turn, turned) }
            guard before.time < flight.visits[stop].shrink else { continue }
            tilt = max(tilt, abs(a.pitch - b.pitch) / seconds)
            zoom = max(zoom, abs(log(a.distance / b.distance)) / seconds)
        }
        #expect(turn < 32, "\(turn)° a second")
        // Before the climb to the last view the turn has the photos' time only.
        #expect(last < 80, "\(last)° a second")
        // The high point's camera, tilted on and gone down close while it stood there (`FilmDive`), goes back up to where the next flight
        // begins (`Visit.departs`), a quarter as fast as the flights go.
        #expect(tilt < 10 && zoom < 0.55, "\(tilt)° and \(zoom) e-folds a second")
        for one in shown where flight.visits.contains(where: { abs(one.time - $0.arrival) < 0.05 }) {
            #expect(abs(FilmCamera.turn(from: one.frame.camera.heading, to: flight.camera(at: one.time).heading)) < 0.5, "at \(one.time)")
        }
        #expect(shown.last?.frame.camera == flight.camera(at: flight.duration))
    }

    @Test("Under a full-screen photo everything stays as it was: the hidden map visits the next flight")
    func hiddenVisitsStay() {
        let shown = Self.play(fans: false, drawSeconds: 0.3)
        #expect(shown.contains { $0.visiting && $0.time > 1 })
        #expect(!shown.contains { $0.visiting && $0.frame.mapShows })
    }
}
