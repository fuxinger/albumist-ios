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
        var flying = 0, bare: [Double] = [], scales: [Double] = []
        for time in stride(from: 0.0, to: flight.duration, by: 1.0 / 60) {
            // Only the pictures unpacked then are at hand.
            let ready = FilmGroundCover.needed(shots, at: time)
            let layers = cover.layers(at: time, camera: flight.camera(at: time), drawn: false, ready: ready)
            guard let speed = flight.groundSpeed(at: time), speed > 0.4 else { continue }
            flying += 1
            // Seen: the upper picture, while it still fades in the one under it.
            let seen = layers.last(where: { $0.opacity >= 0.5 })
            if layers.first?.opacity == 1, let seen { scales.append(seen.place.scale) } else { bare.append(time) }
        }
        #expect(bare.count * 100 <= flying * 2, "bare in \(bare.count) of \(flying) frames, first at \(bare.first ?? 0) s")
        let sorted = scales.sorted()
        #expect(try #require(sorted.last) < 8, "a picture shown \(sorted.last ?? 0) times larger")
        #expect(sorted[sorted.count / 2] < 2.1, "half of them more than \(sorted[sorted.count / 2]) times larger")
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

    @Test("In a flight the pictures stay, drawn or not; after it they go once Apple's map stands drawn, and at once where none fits")
    func staysAndLeaves() throws {
        let flight = Self.film(Self.trips[0]), shots = flight.groundShots(), ready = Set(shots.indices)
        let last = try #require(shots.indices.first { $0 + 1 < shots.count && shots[$0 + 1].from - shots[$0].until > 3 && $0 > 6 })
        var cover = FilmGroundCover(shots: shots, lens: flight.lens)
        var shows: [Double: Double] = [:]
        for time in stride(from: shots[last].from - 2, to: shots[last].until + 1.2, by: 1.0 / 60) {
            // Apple's map flips between drawn and undrawn in the flight, and stands drawn after it.
            let drawn = time > shots[last].until || Int(time * 7) % 2 == 0
            let layers = cover.layers(at: time, camera: flight.camera(at: min(time, shots[last].until - 0.05)), drawn: drawn, ready: ready)
            shows[time] = layers.first?.opacity ?? 0
        }
        #expect(shows.filter { $0.key > shots[last].from - 1.5 && $0.key < shots[last].until }.values.allSatisfy { $0 == 1 })
        #expect(shows.filter { $0.key > shots[last].until + 0.7 }.values.allSatisfy { $0 == 0 })
        // Without any picture, or down at a stop, Apple's map shows alone.
        #expect(cover.layers(at: shots[last].from + 0.1, camera: flight.camera(at: shots[last].from + 0.1), drawn: false, ready: []).isEmpty)
        let landed = try #require(flight.visits.first)
        #expect(cover.layers(at: landed.arrival + 3, camera: flight.camera(at: landed.arrival + 3), drawn: false, ready: ready).isEmpty)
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
        #expect(most > 0 && most <= 8, "\(most) screens of pictures unpacked at once")
    }
}
