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

    /// Plays `flight` against a map that takes `seconds` per picture and aims as `apple` does, the app measuring each
    /// stop's marker under the cover (`FilmPlayback.measureAim`, as `FilmPlayer` does). With `seaLag`, the map keeps a
    /// stop's marker at sea level that long after it first drew a view looking at the stop (second check 2.12.2026, N2).
    /// Returns the playback at the end and, for each stop, the camera given to the map when the film landed there.
    static func playAimed(_ flight: TripFlight, apple: AppleMap, seconds: Double = 0.4,
                          seaLag: Double = 0) -> (playback: FilmPlayback, landings: [Int: FilmCamera]) {
        var playback = FilmPlayback(flight)
        var map = FilmPlaybackTests.SlowMap(seconds: seconds)
        map.show(flight.camera(at: flight.start), at: 0)
        var landings: [Int: FilmCamera] = [:]
        var firstDrawn: [Int: Double] = [:]
        var now = 0.0
        while !playback.isFinished && now < 900 {
            var drawn = map.drawn(at: now)
            if drawn, let stop = playback.stopToAim, let given = map.camera {
                let since = firstDrawn[stop] ?? now
                firstDrawn[stop] = since
                let height = now - since < seaLag ? 0 : flight.stops[stop].height
                if let spot = flight.lens.project(flight.stops[stop].coordinate, height: height, camera: apple.camera(given)),
                   playback.measureAim(stop: stop, below: spot.y - flight.lens.height / 2, height: flight.lens.height, at: now) {
                    drawn = false
                }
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

    /// The Mac proof's three places in the Dolomites at their heights (a summit, a lake, a cliff), `km` apart.
    static func proofPlaces(_ km: Double) -> [TripFlight.Stop] {
        let heights = [2_518.0, 1_494, 2_400]
        return stops(km).enumerated().map { TripFlight.Stop(coordinate: $0.element.coordinate, height: heights[$0.offset]) }
    }

    /// The Mac proof's three places: Apple's height on a summit right, 320 m too high in a lake basin and 320 m too low
    /// on a cliff; and once more with Apple's height changing by 0.3 m per metre north of each place.
    @Test("Under the cover the film measures where each stop is drawn: it then lands in the middle also where Apple's height is off",
          arguments: lengths)
    func fineTunedStopsLandInTheMiddle(km: Double) throws {
        for slope in [0.0, 0.3] {
            for flight in [TripFlight(stops: Self.proofPlaces(km), home: km <= 300 ? Self.home : nil),
                           TripFlight(stops: Self.proofPlaces(km), home: nil)] {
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
        let flight = TripFlight(stops: Self.proofPlaces(km), home: km <= 300 ? Self.home : nil)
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
        let lake = [TripFlight.Stop(coordinate: stop, height: 1_494)]
        var aim = FilmAim(stops: lake)
        let camera = FilmCamera(center: stop, distance: 3_800, pitch: 33, heading: 70, aim: 1_494)
        // Seen once: the map stays on the view a moment; seen moving: still waiting; standing 0.15 s: measured.
        #expect(aim.measured(stop: 0, below: 60, camera: camera, height: 844, at: 10) == .settling)
        #expect(aim.measured(stop: 0, below: 70, camera: camera, height: 844, at: 10.1) == .settling)
        #expect(aim.measured(stop: 0, below: 70.5, camera: camera, height: 844, at: 10.2) == .settling)
        #expect(aim.measured(stop: 0, below: 70.4, camera: camera, height: 844, at: 10.26) == .changed)
        #expect(aim.lifts[0] > 300 && aim.lifts[0] < 340, "70 points under the middle from 3.8 km at 33°: about 320 m")
        // A marker still at sea level lies far below the stop (about 1,800 m under the point Apple looks at here): the
        // map waits on it at most a second, and it is never taken.
        var fresh = FilmAim(stops: lake)
        var looks: [FilmAim.Look] = []
        for step in 0..<90 { looks.append(fresh.measured(stop: 0, below: 270, camera: camera, height: 844, at: 1 + Double(step) / 60)) }
        #expect(looks.prefix(59).allSatisfy { $0 == .settling } && looks.suffix(30).allSatisfy { $0 == .done })
        #expect(fresh.lifts[0] == 0 && fresh.measurements[0] == 0)
        // A marker that never stands still holds the map at most a second.
        var moving = FilmAim(stops: lake)
        looks = []
        for step in 0..<90 { looks.append(moving.measured(stop: 0, below: Double(step % 2) * 10, camera: camera, height: 844, at: Double(step) / 60)) }
        #expect(looks.prefix(59).allSatisfy { $0 == .settling } && looks.suffix(30).allSatisfy { $0 == .done })
        #expect(moving.lifts[0] == 0)
        // In the middle already: nothing changes, and the stop is not measured again.
        var centred = FilmAim(stops: lake)
        _ = centred.measured(stop: 0, below: 0.8, camera: camera, height: 844, at: 1)
        #expect(centred.measured(stop: 0, below: 0.8, camera: camera, height: 844, at: 1.2) == .done && centred.lifts[0] == 0)
        #expect(centred.stop(lookedAtBy: camera) == 0 && centred.measurements[0] == FilmAim.mostMeasurements)
    }

    /// The points under the middle at which a marker shows when Apple aims `reading` metres above it, the map given a
    /// camera with `lift` already (the inverse of `FilmAim.reading`).
    static func below(reading: Double, lift: Double = 0, camera: FilmCamera, height: Double = 844) -> Double {
        let pitch = camera.pitch * .pi / 180, residual = reading - lift
        let focal = height / 2 / tan(FilmLens.verticalFieldOfView / 2 * .pi / 180)
        return focal * residual * sin(pitch) / (camera.distance + residual * cos(pitch))
    }

    /// Shows `aim` stop 0's marker at `reading` for `seconds` from `start`, 60 times a second, until the aim changes;
    /// what each look gave.
    static func show(_ aim: inout FilmAim, reading: Double, camera: FilmCamera, from start: Double, seconds: Double) -> [FilmAim.Look] {
        let below = Self.below(reading: reading, lift: aim.lifts[0], camera: camera)
        var looks: [FilmAim.Look] = []
        for step in 0..<Int(seconds * 60) where looks.last != .changed {
            looks.append(aim.measured(stop: 0, below: below, camera: camera, height: 844, at: start + Double(step) / 60))
        }
        return looks
    }

    /// Second check 2.12.2026 (N2): a marker the map still keeps at sea level reads Apple's error plus the stop's height;
    /// for a stop at 300 to 900 m that is a reading like any other, and taken, the stop landed 70 to 250 pt off, worse
    /// than without the fine-tune. No test let a marker stay low.
    @Test("A reading that could come from a marker still at sea level is taken only where it cannot do worse, or once the marker rose")
    func readingsThatCouldBeAtSeaLevel() {
        let place = GeoCoordinate(latitude: 46.6930, longitude: 12.0856)
        let camera = FilmCamera(center: place, distance: 3_800, pitch: 33, heading: 70, aim: 500)
        let town = [TripFlight.Stop(coordinate: place, height: 500)]
        // 150 m: Apple's error on the ground, or a marker at sea level with Apple 350 m under the town. Taken, the
        // latter would put the town 500 m off instead of 350: left as it is.
        var alone = FilmAim(stops: town)
        let looks = Self.show(&alone, reading: 150, camera: camera, from: 1, seconds: 1.5)
        #expect(!looks.contains(.changed) && looks.last == .done && alone.lifts[0] == 0)
        // Seen first at sea level (650 m: only a low marker reads that much), then risen by the town's height: taken.
        var risen = FilmAim(stops: town)
        _ = Self.show(&risen, reading: 650, camera: camera, from: 1, seconds: 0.1)
        #expect(Self.show(&risen, reading: 150, camera: camera, from: 1.1, seconds: 0.5).contains(.changed))
        #expect(abs(risen.lifts[0] - 150) < 1)
        // Apple 150 m under the town: a marker at sea level would read at least 50 m, so this is none. Taken.
        var under = FilmAim(stops: town)
        #expect(Self.show(&under, reading: -150, camera: camera, from: 1, seconds: 0.5).contains(.changed))
        #expect(abs(under.lifts[0] + 150) < 1)
        // A later reading refines it, unless it lies nearer to a marker back at sea level.
        #expect(!Self.show(&under, reading: 340, camera: camera, from: 3, seconds: 1.2).contains(.changed) && abs(under.lifts[0] + 150) < 1)
        #expect(Self.show(&under, reading: -140, camera: camera, from: 5, seconds: 0.5).contains(.changed) && abs(under.lifts[0] + 140) < 1)
        // A village at 300 m read 100 m under: were the marker at sea level, taken it would leave the village 300 m off,
        // left 400 m. Taken.
        var village = FilmAim(stops: [TripFlight.Stop(coordinate: place, height: 300)])
        #expect(Self.show(&village, reading: -100, camera: camera, from: 1, seconds: 0.5).contains(.changed))
        // More than Apple is ever off (450 m): never taken, wherever the stop.
        var far = FilmAim(stops: town)
        #expect(!Self.show(&far, reading: 600, camera: camera, from: 1, seconds: 1.5).contains(.changed) && far.lifts[0] == 0)
    }

    /// Plays the film over places at `heights` with Apple aiming 150 m above the first two and 150 m under the third,
    /// the map keeping each marker at sea level for `seaLag`. For each stop: points under the middle at its landing,
    /// with the fine-tune and without.
    static func landings(heights: [Double], seaLag: Double, seconds: Double) throws -> [(with: Double, without: Double)] {
        let stops = Self.stops(30).enumerated().map { TripFlight.Stop(coordinate: $0.element.coordinate, height: heights[$0.offset]) }
        let flight = TripFlight(stops: stops, home: Self.home)
        let apple = AppleMap(flight: flight, lift: [150, 150, -150])
        let (playback, landings) = Self.playAimed(flight, apple: apple, seconds: seconds, seaLag: seaLag)
        #expect(playback.isFinished)
        return try flight.stops.indices.map { index in
            let given = try #require(landings[index])
            let with = try #require(apple.spot(ofStop: index, camera: given))
            let without = try #require(apple.spot(ofStop: index, camera: flight.frame(at: flight.visits[index].arrival).camera))
            return (with.y - flight.lens.height / 2, without.y - flight.lens.height / 2)
        }
    }

    @Test("A marker the map keeps at sea level a while: no stop lands farther off than without the fine-tune, in the middle once it rose in time",
          arguments: [0.0, 0.1, 0.3, 0.6, 2.0])
    func markerAtSeaLevelFirst(seaLag: Double) throws {
        for heights in [[1_000.0, 500, 300], [1_500.0, 700, 900]] {
            for seconds in [0.4, 1.2] {
                let landings = try Self.landings(heights: heights, seaLag: seaLag, seconds: seconds)
                for (index, landing) in landings.enumerated() {
                    let label = "heights \(heights), sea level \(seaLag) s, map \(seconds) s: stop \(index) at \(landing.with) pt, without \(landing.without)"
                    #expect(abs(landing.with) <= abs(landing.without) + 0.5, "\(label)")
                    // The town at 500 m with Apple 150 m above reads like a marker at sea level: in the middle once it
                    // was seen low first; low for longer than the map waits (1 s), a stop keeps its place.
                    let undecided = seaLag == 0 && heights[index] == 500
                    if seaLag < FilmAim.longestSettle && !undecided {
                        #expect(abs(landing.with) < 0.005 * FilmLens.phone.height, "\(label)")
                    }
                }
            }
        }
    }

    /// Second check 2.12.2026 (N3): while the map stayed on a view for the aim, the view's 2.5 s ran on; with a map
    /// taking 1.2 s a picture, drawn views counted as undrawn and came again, and fewer of the next flight's views were
    /// loaded (21 to 15 in the reviewer's probe).
    @Test("With a slow map the aim's time on a view does not count as the view's: none times out, and it loads nearly as many",
          arguments: [30.0, 300, 3_000])
    func aimHoldsWithASlowMap(km: Double) throws {
        let flight = TripFlight(stops: Self.proofPlaces(km), home: km <= 300 ? Self.home : nil)
        for seconds in [1.2, 1.6] {
            let plain = Self.playAimed(flight, apple: AppleMap(flight: flight, lift: [0, 0, 0]), seconds: seconds).playback
            let apple = AppleMap(flight: flight, lift: [0, 320, -320])
            let (tuned, landings) = Self.playAimed(flight, apple: apple, seconds: seconds)
            #expect(tuned.preloader.timedOut == 0 && plain.preloader.timedOut == 0, "\(km) km, map \(seconds) s")
            #expect(tuned.preloader.drawn + flight.stops.count >= plain.preloader.drawn,
                    "\(km) km, map \(seconds) s: \(tuned.preloader.drawn) views drawn, without the aim \(plain.preloader.drawn)")
            #expect(tuned.timeline.waits.count == plain.timeline.waits.count)
            for (index, given) in landings {
                let spot = try #require(apple.spot(ofStop: index, camera: given))
                #expect(abs(spot.y - flight.lens.height / 2) < 0.005 * flight.lens.height, "\(km) km, map \(seconds) s: stop \(index)")
            }
        }
    }

    /// Mac proof 2.12.2026, run 46894411639: each marker began 85 to 790 points above the middle while the map had not
    /// loaded the mountain's height yet, and the photo grew out of the top of the screen, once from above it (acceptance
    /// list, point 9). No test asked where a photo starts when the marker is not where the camera put the stop.
    @Test("A photo grows out of its marker near the middle, else out of the middle, and moves smoothly in between")
    func photoGrowsOutOfTheMiddle() {
        let (width, height) = (390.0, 844.0)
        func origin(_ dx: Double, _ dy: Double) -> (x: Double, y: Double) {
            FilmPhoto.growthOrigin(marker: (width / 2 + dx, height / 2 + dy), width: width, height: height)
        }
        // Near the middle: the marker as the map draws it.
        let near = origin(4, -20)
        #expect(abs(near.x - (width / 2 + 4)) < 1e-9 && abs(near.y - (height / 2 - 20)) < 1e-9)
        // Far above it, or above the screen: the middle.
        for dy in [-387.2, -791.0] {
            let far = origin(0, dy)
            #expect(abs(far.x - width / 2) < 1e-9 && abs(far.y - height / 2) < 1e-9)
        }
        // No marker, or one with no place: the middle.
        for marker in [nil, (x: Double.nan, y: 0.0)] as [(x: Double, y: Double)?] {
            let none = FilmPhoto.growthOrigin(marker: marker, width: width, height: height)
            #expect(none.x == width / 2 && none.y == height / 2)
        }
        // In between, part of the way; a marker moving by half a point never moves the photo's start by more than 2.
        let between = origin(0, -50)
        #expect(between.y < height / 2 && between.y > height / 2 - 50)
        var before = origin(0, 0)
        for step in 1...800 {
            let now = origin(0, -Double(step) / 2)
            #expect(hypot(now.x - before.x, now.y - before.y) <= 2)
            before = now
        }
    }
}
