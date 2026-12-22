import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The film's flights over pictures of the ground, taken before (22.12.2026: Apple's map showed bare grey nine times, each time
/// in a flight).
@Suite("Trip film: pictures of the ground for the flights")
struct FilmGroundPicturesTests {
    static func film(_ stops: [TripFlight.Stop], lens: FilmLens = .phone, calm: Bool = false, edition: FilmEdition = .journey) -> TripFlight {
        TripFlight(stops: stops, home: nil, lens: lens, calm: calm, bloom: .tightBeats, opening: .signature, ending: .lightRun,
                   legLines: true, highlight: stops.count > 3 ? 3 : 1, lineupPhotos: true, ride: true, passing: stops.count > 9 ? [2, 4, 6, 8] : [],
                   combined: true, beginning: .photoAndRide, edition: edition)
    }

    static let trips = [FilmFingerprint.trips[4].stops, FilmSprintBMapTests.tuscanyTenStops, FilmFingerprint.trips[2].stops,
                        FilmFingerprint.trips[0].stops]
    static let small = FilmLens(width: 375, height: 667)

    @Test("Every flight has a picture of its ground that covers the screen, sharp enough, in a number the start can take",
          arguments: trips.indices, [FilmLens.phone, small])
    func coversEveryFlight(trip: Int, lens: FilmLens) throws {
        let flight = Self.film(Self.trips[trip], lens: lens), shots = flight.groundShots()
        #expect(shots.count >= 10 && shots.count <= 95, "\(shots.count) pictures")
        #expect(zip(shots, shots.dropFirst()).allSatisfy { $0.until <= $1.from + 1e-9 && $0.from < $1.from })
        var cover = FilmGroundCover(shots: shots, lens: lens)
        var flying = 0, bare: [Double] = [], scales: [Double] = [], since = 0.0
        for time in stride(from: 0.0, to: flight.duration, by: 1.0 / 60) {
            // Only the pictures unpacked then are at hand.
            let ready = FilmGroundCover.needed(shots, at: time)
            let layers = cover.layers(at: time, camera: flight.camera(at: time), drawn: false, ready: ready)
            guard let speed = flight.groundSpeed(at: time) else { since = time; continue }
            // The first picture fades in over the map.
            guard speed > 0.4, time - since > FilmGroundCover.fade + 0.05 else { continue }
            flying += 1
            // Seen: the upper picture, while it still fades in the one under it.
            let seen = layers.last(where: { $0.opacity >= 0.5 })
            if let first = layers.first, first.opacity > 0.999, let seen { scales.append(seen.place.scale) } else { bare.append(time) }
        }
        #expect(bare.count * 100 <= flying * 2, "bare in \(bare.count) of \(flying) frames, first at \(bare.first ?? 0) s")
        let sorted = scales.sorted()
        // Fuchs 22.12.2026: „Manchmal ist es beim hinzoome oder rauszoomen verschwommen“ (then up to 6 times larger, at a landing 8);
        // the most while the next one fades in over it.
        #expect(try #require(sorted.last) < 4.2, "a picture shown \(sorted.last ?? 0) times larger")
        #expect(sorted[sorted.count / 2] < 2, "half of them more than \(sorted[sorted.count / 2]) times larger")
    }

    @Test("Every place lies in the picture where Apple's map has it", arguments: trips.indices)
    func liesOnTheMapsGround(trip: Int) throws {
        let flight = Self.film(Self.trips[trip]), lens = flight.lens
        var farthest = 0.0, read = 0
        for shot in flight.groundShots() {
            for time in stride(from: shot.from, to: shot.until, by: 0.07) {
                let camera = flight.camera(at: time)
                let place = try #require(FilmGroundPlace(shot: shot.camera, taken: shot.lens, camera: camera, lens: lens), "\(time) s")
                for x in [0.1, 0.5, 0.9] {
                    for y in [0.05, 0.4, 0.95] {
                        let ground = try #require(lens.ground(x: lens.width * x, y: lens.height * y, camera: camera))
                        let taken = try #require(shot.lens.project(ground, height: camera.aim, camera: shot.camera))
                        let shown = place(x: taken.x, y: taken.y)
                        farthest = max(farthest, hypot(shown.x - lens.width * x, shown.y - lens.height * y))
                        read += 1
                    }
                }
            }
        }
        #expect(read > 500 && farthest < 2, "\(farthest) points beside its place on the map")
    }

    @Test("The ground under a point of the screen projects back onto it", arguments: [0.0, 16, 33, 60], [900.0, 20_000, 700_000])
    func groundAndBack(pitch: Double, distance: Double) throws {
        let camera = FilmCamera(center: GeoCoordinate(latitude: 43.3183, longitude: 11.3314), distance: distance, pitch: pitch, heading: 305, aim: 320)
        for (x, y) in [(0.0, 0.0), (390, 0), (195, 405), (20, 800)] {
            let ground = try #require(FilmLens.phone.ground(x: x, y: y, camera: camera))
            let back = try #require(FilmLens.phone.project(ground, height: 320, camera: camera))
            #expect(hypot(back.x - x, back.y - y) < 0.01)
        }
        var sky = camera
        sky.pitch = 85
        #expect(FilmLens.phone.ground(x: 195, y: 0, camera: sky) == nil)
    }

    @Test("A picture taken a little larger and beside its middle lies right all the same")
    func adjusted() throws {
        let camera = FilmCamera(center: GeoCoordinate(latitude: 43.3183, longitude: 11.3314), distance: 9_000, pitch: 33, heading: 40)
        var shot = camera
        shot.distance = 14_000
        let lens = FilmLens.phone, place = try #require(FilmGroundPlace(shot: shot, taken: lens, camera: camera, lens: lens))
        let moved = place.adjusted(zoom: 1.02, beside: (3, -2), taken: lens)
        for (x, y) in [(100.0, 200.0), (195, 405), (300, 700)] {
            // Where the point of the picture lies in the one Apple took.
            let real = (x: 195 + (x - 195) * 1.02 + 3, y: 405 + (y - 405) * 1.02 - 2)
            let one = place(x: x, y: y), other = moved(x: real.x, y: real.y)
            #expect(hypot(one.x - other.x, one.y - other.y) < 1e-6)
        }
        #expect(abs(moved.scale - place.scale / 1.02) < 1e-9)
    }

    @Test("A picture never comes or goes at once, whether Apple's map says it is drawn or not", arguments: trips.indices, [0, 3, 7])
    func softly(trip: Int, flickers: Int) {
        let flight = Self.film(Self.trips[trip]), shots = flight.groundShots(), ready = Set(shots.indices)
        var cover = FilmGroundCover(shots: shots, lens: flight.lens), before: [Int: Double] = [:], most = 0.0, at = 0.0
        for frame in 0..<Int(flight.duration * 60) {
            let time = Double(frame) / 60, drawn = flickers > 0 && Int(time * Double(flickers)) % 2 == 0
            // How much of the screen each picture is, the upper ones over the lower ones.
            var shows: [Int: Double] = [:], left = 1.0
            for layer in cover.layers(at: time, camera: flight.camera(at: time), drawn: drawn, ready: ready).reversed() {
                shows[layer.index] = left * layer.opacity
                left *= 1 - layer.opacity
            }
            for index in Set(shows.keys).union(before.keys) {
                let step = abs(shows[index, default: 0] - before[index, default: 0])
                if step > most { (most, at) = (step, time) }
            }
            before = shows
        }
        #expect(most > 0 && most < 0.26, "a picture changes by \(most) from one frame to the next at \(at) s")
    }

    @Test("After the flight the pictures go once Apple's map stands drawn, at the latest after a moment, and never come back at the stop")
    func leaves() throws {
        let flight = Self.film(Self.trips[0]), shots = flight.groundShots(), ready = Set(shots.indices)
        let index = try #require(shots.indices.dropFirst(6).first { shots[$0].flies < shots[$0].until - 0.05 })
        let lands = shots[index].flies
        for (drawn, latest) in [(true, FilmGroundCover.settles), (false, FilmGroundCover.longestStay)] {
            var cover = FilmGroundCover(shots: shots, lens: flight.lens), gone: Double?
            for time in stride(from: lands - 1, to: lands + 3, by: 1.0 / 60) {
                let shown = cover.layers(at: time, camera: flight.camera(at: time), drawn: drawn, ready: ready).first?.opacity ?? 0
                if time > lands - 0.7, time < lands { #expect(shown > 0.999, "\(shown) at \(time) s") }
                if shown == 0, time > lands, gone == nil { gone = time }
                if gone != nil { #expect(shown == 0, "back at \(time) s") }
            }
            #expect(abs(try #require(gone) - lands - latest - FilmGroundCover.leaves) < 0.06)
        }
        // Without any picture Apple's map shows alone.
        var cover = FilmGroundCover(shots: shots, lens: flight.lens)
        for time in [lands - 1, lands - 0.7, lands - 0.4] {
            #expect(cover.layers(at: time, camera: flight.camera(at: time), drawn: false, ready: []).isEmpty)
        }
    }

    @Test("A picture lies on the drawn ground also where Apple aimed above or below it", arguments: [-76.0, 60])
    func liesOnTheDrawnGround(lift: Double) throws {
        let flight = Self.film(Self.trips[0]), shots = flight.groundShots(), lens = flight.lens
        let index = try #require(shots.indices.dropFirst(6).first { shots[$0].flies < shots[$0].until - 0.05 }), time = shots[index].flies + 0.1
        let camera = flight.camera(at: time)
        var cover = FilmGroundCover(shots: shots, lens: lens), layers: [FilmGroundCover.Layer] = []
        for step in (0...20).reversed() {
            let then = time - Double(step) / 20
            layers = cover.layers(at: then, camera: flight.camera(at: then), lift: lift, drawn: false, ready: [index])
        }
        let place = try #require(layers.first?.place)
        // Taken: Apple's camera looks at a point `lift` metres above the ground.
        var taken = shots[index].camera
        taken.aim = lift
        for (x, y) in [(0.2, 0.2), (0.5, 0.5), (0.8, 0.7)] {
            let ground = try #require(lens.ground(x: lens.width * x, y: lens.height * y, camera: camera))
            let spot = try #require(shots[index].lens.project(ground, height: 0, camera: taken))
            let shown = place(x: spot.x, y: spot.y)
            #expect(hypot(shown.x - lens.width * x, shown.y - lens.height * y) < 3)
        }
    }

    @Test("A missing picture is stood in for by another that covers the screen; today's film and Reduce Motion have none")
    func missing() throws {
        let flight = Self.film(Self.trips[0]), shots = flight.groundShots()
        var cover = FilmGroundCover(shots: shots, lens: flight.lens)
        // Going down, the picture before covers the screen too, only larger.
        let index = try #require(shots.indices.first { index in
            guard index > 0, shots[index].from - shots[index - 1].until < 0.1 else { return false }
            let place = FilmGroundPlace(shot: shots[index - 1].camera, taken: shots[index - 1].lens, camera: flight.camera(at: shots[index].from + 0.1),
                                        lens: flight.lens)
            return place.map { $0.scale < FilmGroundCover.largestScale } ?? false
        })
        let time = shots[index].from + 0.1
        _ = cover.layers(at: time - 0.2, camera: flight.camera(at: time - 0.2), drawn: false, ready: [index - 1])
        let layers = cover.layers(at: time, camera: flight.camera(at: time), drawn: false, ready: [index - 1])
        #expect(layers.map(\.index) == [index - 1])
        #expect(Self.film(Self.trips[0], calm: true).groundShots().isEmpty)
        #expect(Self.film(Self.trips[0], edition: .today).groundShots().isEmpty)
    }

    @Test("Only a few pictures lie unpacked at a time", arguments: trips.indices)
    func unpacked(trip: Int) {
        let flight = Self.film(Self.trips[trip]), shots = flight.groundShots(), screen = flight.lens.width * flight.lens.height
        let most = stride(from: 0.0, to: flight.duration, by: 0.1).map { time in
            FilmGroundCover.needed(shots, at: time).reduce(0) { $0 + shots[$1].lens.width * shots[$1].lens.height } / screen
        }.max() ?? 0
        #expect(most > 0 && most <= 8.5, "\(most) screens of pictures unpacked at once")
    }
}
