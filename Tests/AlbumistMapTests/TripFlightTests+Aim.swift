import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Where Apple's 3D camera aims (Mac proof, 2.12.2026, `FilmAimProofTests`): at the ground under the centre it is given,
/// at a height Apple smooths over the terrain. The fourth recording aimed at sea level under each stop, and every stop
/// arrived about 80 % down the screen instead of in its middle (acceptance list point 9); no test asked where Apple aims.
extension TripFlightTests {
    /// A stand-in for Apple's map: the ground is as high as the nearest stop (`flight`'s stops, home at `homeHeight`),
    /// and Apple aims `lift` metres above it near a stop (its smoothing; measured up to ±320 m in the Dolomites).
    struct AppleMap {
        let flight: TripFlight
        var homeHeight = 520.0
        var lift: [Double] = []

        /// The ground under `point`, as the map draws it.
        func ground(_ point: GeoCoordinate) -> Double {
            var best = (distance: Double.infinity, height: 0.0)
            for stop in flight.stops {
                let distance = GeoMath.distance(point, stop.coordinate)
                if distance < best.distance { best = (distance, stop.height) }
            }
            if let home = flight.home, GeoMath.distance(point, home) < best.distance { best.height = homeHeight }
            return best.height
        }

        /// How much Apple's smoothing changes per metre north of a stop (its height there is not flat).
        var slope = 0.0

        /// How far above the ground Apple aims at `point`: `lift` of the nearest stop within 5 km, plus `slope`.
        func aimLift(_ point: GeoCoordinate) -> Double {
            let near = flight.stops.indices.min { GeoMath.distance(point, flight.stops[$0].coordinate) < GeoMath.distance(point, flight.stops[$1].coordinate) }
            guard let near, near < lift.count, GeoMath.distance(point, flight.stops[near].coordinate) < 5_000 else { return 0 }
            return lift[near] + slope * (point.latitude - flight.stops[near].coordinate.latitude) * 111_320
        }

        /// The camera as Apple's map takes the camera it is given: the point it looks at lies where Apple aims under
        /// the centre.
        func camera(_ camera: FilmCamera) -> FilmCamera {
            var apple = camera
            apple.aim = ground(camera.center) + aimLift(camera.center)
            return apple
        }

        /// Where stop `index` shows on the screen through the camera given to the map, as Apple's map draws it.
        func spot(ofStop index: Int, camera: FilmCamera) -> (x: Double, y: Double)? {
            let stop = flight.stops[index]
            return flight.lens.project(stop.coordinate, height: stop.height, camera: self.camera(camera))
        }
    }

    @Test("At each landing the stop is in the middle of the picture, as Apple's map aims at the ground (fourth recording: 80 % down)",
          arguments: lengths)
    func stopsLandInTheMiddle(km: Double) throws {
        for flight in [Self.film(km), TripFlight(stops: Self.stops(km), home: nil)] {
            let map = AppleMap(flight: flight)
            for (index, visit) in flight.visits.enumerated() {
                let spot = try #require(map.spot(ofStop: index, camera: flight.frame(at: visit.arrival).camera))
                let lens = flight.lens
                #expect(abs(spot.x - lens.width / 2) < 0.01 * lens.width && abs(spot.y - lens.height / 2) < 0.01 * lens.height,
                        "\(km) km: stop \(index) lands at \(Int(spot.x)),\(Int(spot.y)) of \(Int(lens.width))x\(Int(lens.height))")
            }
        }
    }

    /// Plays `flight` against a map that takes 0.4 s per picture and aims as `apple` does, the app measuring each stop's
    /// marker under the cover (`FilmPlayback.measureAim`, as `FilmPlayer` does). Returns the playback at the end and, for
    /// each stop, the camera given to the map when the film landed there.
    static func playAimed(_ flight: TripFlight, apple: AppleMap) -> (playback: FilmPlayback, landings: [Int: FilmCamera]) {
        var playback = FilmPlayback(flight)
        var map = FilmPlaybackTests.SlowMap(seconds: 0.4)
        map.show(flight.camera(at: flight.start), at: 0)
        var landings: [Int: FilmCamera] = [:]
        var now = 0.0
        while !playback.isFinished && now < 600 {
            var drawn = map.drawn(at: now)
            if drawn, let stop = playback.stopToAim, let given = map.camera, let spot = apple.spot(ofStop: stop, camera: given),
               playback.measureAim(stop: stop, below: spot.y - flight.lens.height / 2, height: flight.lens.height, at: now) {
                drawn = false
            }
            let before = playback.time
            let frame = playback.frame(at: now, drawn: drawn)
            for (index, visit) in flight.visits.enumerated() where before < visit.arrival && playback.time >= visit.arrival {
                landings[index] = playback.aim.apple(flight.frame(at: visit.arrival).camera)
            }
            map.show(playback.aim.apple(frame.camera), at: now)
            now += 1.0 / 60
        }
        return (playback, landings)
    }

    /// The Mac proof's three places: Apple's height on a summit right, 320 m too high in a lake basin and 320 m too low
    /// on a cliff; and once more with Apple's height changing by 0.3 m per metre north of each place.
    @Test("Under the cover the film measures where each stop is drawn: it then lands in the middle also where Apple's height is off",
          arguments: lengths)
    func fineTunedStopsLandInTheMiddle(km: Double) throws {
        for slope in [0.0, 0.3] {
            for flight in [Self.film(km), TripFlight(stops: Self.stops(km), home: nil)] {
                let apple = AppleMap(flight: flight, lift: [0, 320, -320], slope: slope)
                let (playback, landings) = Self.playAimed(flight, apple: apple)
                #expect(playback.isFinished && landings.count == flight.visits.count)
                let lens = flight.lens
                for (index, given) in landings.sorted(by: { $0.key < $1.key }) {
                    let spot = try #require(apple.spot(ofStop: index, camera: given))
                    #expect(abs(spot.x - lens.width / 2) < 0.01 * lens.width && abs(spot.y - lens.height / 2) < 0.005 * lens.height,
                            "\(km) km, slope \(slope): stop \(index) lands at \(Int(spot.x)),\(Int(spot.y)), lifts \(playback.aim.lifts)")
                }
                #expect(playback.aim.measurements.allSatisfy { $0 >= 1 }, "\(km) km: a stop never measured")
            }
        }
    }

    @Test("Fine-tuned, the camera still never jumps, stays under Apple's tilt and changes nothing high up", arguments: lengths)
    func fineTunedCameraIsCalm(km: Double) throws {
        let flight = Self.film(km)
        let aim = Self.playAimed(flight, apple: AppleMap(flight: flight, lift: [0, 320, -320])).playback.aim
        var previous: FilmCamera?
        for (t, frame) in Self.frames(flight) {
            let camera = aim.apple(frame.camera)
            #expect(camera.pitch <= FilmLens.maximumPitch(at: camera.distance) - 1, "\(km) km: tilt over Apple's cap at \(t) s")
            guard Self.mapShows(frame) else { previous = nil; continue }
            if let before = previous {
                let view = camera.distance * FilmLens.extentPerDistance
                #expect(GeoMath.distance(before.center, camera.center) < 0.05 * view, "\(km) km: the picture jumps at \(t) s")
                #expect(abs(log(camera.distance / before.distance)) * 60 <= 2.45, "\(km) km: zooms at once at \(t) s")
            }
            previous = camera
        }
        // High up the film's own camera: at the top of each leg the fine-tune moves the picture by under 1 % (a leg of
        // 2 km stays low, its stops in view all the way).
        for leg in Self.legs(flight) where leg.camera(at: Self.topTime(leg)).distance > 20_000 {
            let top = leg.camera(at: Self.topTime(leg)), tuned = aim.apple(top)
            let view = top.distance * FilmLens.extentPerDistance
            #expect(GeoMath.distance(top.center, tuned.center) < 0.01 * view && abs(tuned.distance / top.distance - 1) < 0.01)
        }
    }

    @Test("A marker is measured only once it stands still, never while the map keeps it at sea level")
    func markerMustSettle() {
        let stop = GeoCoordinate(latitude: 46.6930, longitude: 12.0856)
        var aim = FilmAim(stops: [stop])
        let camera = FilmCamera(center: stop, distance: 3_800, pitch: 33, heading: 70, aim: 1_494)
        // Seen once: the map stays on the view a moment; seen moving: still waiting; standing 0.15 s: measured.
        #expect(aim.measured(stop: 0, below: 60, camera: camera, height: 844, at: 10) == .settling)
        #expect(aim.measured(stop: 0, below: 70, camera: camera, height: 844, at: 10.1) == .settling)
        #expect(aim.measured(stop: 0, below: 70.5, camera: camera, height: 844, at: 10.2) == .settling)
        #expect(aim.measured(stop: 0, below: 70.4, camera: camera, height: 844, at: 10.26) == .changed)
        #expect(aim.lifts[0] > 300 && aim.lifts[0] < 340, "70 points under the middle from 3.8 km at 33°: about 320 m")
        // A marker still at sea level lies far below the stop (or off the screen): no measurement.
        var fresh = FilmAim(stops: [stop])
        #expect(fresh.measured(stop: 0, below: 400, camera: camera, height: 844, at: 1) == .done)
        // A marker that never stands still holds the map at most a second.
        var moving = FilmAim(stops: [stop])
        var looks: [FilmAim.Look] = []
        for step in 0..<90 { looks.append(moving.measured(stop: 0, below: Double(step % 2) * 10, camera: camera, height: 844, at: Double(step) / 60)) }
        #expect(looks.prefix(59).allSatisfy { $0 == .settling } && looks.suffix(30).allSatisfy { $0 == .done })
        #expect(moving.lifts[0] == 0)
        // In the middle already: nothing changes, and the stop is not measured again.
        var centred = FilmAim(stops: [stop])
        _ = centred.measured(stop: 0, below: 0.8, camera: camera, height: 844, at: 1)
        #expect(centred.measured(stop: 0, below: 0.8, camera: camera, height: 844, at: 1.2) == .done && centred.lifts[0] == 0)
        #expect(centred.stop(lookedAtBy: camera) == 0 && centred.measurements[0] == FilmAim.mostMeasurements)
    }
}
