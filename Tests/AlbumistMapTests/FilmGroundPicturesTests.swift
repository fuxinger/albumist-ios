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
                        FilmFingerprint.trips[0].stops, siena3D]
    /// The recorded trip: at Siena, its high point, the camera lands 320 m away, among the houses.
    static let siena3D = FilmFingerprint.trips[4].stops.enumerated().map { index, stop in
        TripFlight.Stop(coordinate: stop.coordinate, height: stop.height, leadCoordinate: stop.leadCoordinate, hasDetailed3D: index == 3)
    }
    static let small = FilmLens(width: 375, height: 667)

    /// What shows at a point of the screen: how much of each picture, how much of Apple's map, and how much larger than taken.
    struct Seen {
        var shows: [Int: Double] = [:]
        var map = 1.0
        var scale = 0.0
    }

    /// The pictures over one another at `points` (shares of the screen), each with its soft edges.
    static func seen(_ layers: [FilmGroundCover.Layer], of cover: FilmGroundCover, lens: FilmLens, at points: [(x: Double, y: Double)]) -> [Seen] {
        points.map { point in
            var seen = Seen(), left = 1.0
            for layer in layers.reversed() {
                let much = left * layer.opacity * layer.place.opacity(x: point.x * lens.width, y: point.y * lens.height, taken: cover.shots[layer.index].lens)
                seen.shows[layer.index] = much * cover.share
                seen.scale += much * max(layer.place.scale, 1)
                left -= much
            }
            seen.scale /= max(1 - left, 1e-9)
            seen.map = 1 - cover.share * (1 - left)
            return seen
        }
    }

    static let middle = [(x: 0.5, y: 0.5), (0.3, 0.35), (0.7, 0.35), (0.3, 0.65), (0.7, 0.65)]
    static let edge = [(x: 0.01, y: 0.01), (0.99, 0.01), (0.99, 0.99), (0.01, 0.99), (0.5, 0.01), (0.5, 0.99), (0.01, 0.5), (0.99, 0.5)]

    @Test("Every flight has pictures of its ground: the screen covered, the middle sharp all the way in and out, in a number the start can take",
          arguments: trips.indices, [FilmLens.phone, small])
    func coversEveryFlight(trip: Int, lens: FilmLens) throws {
        let flight = Self.film(Self.trips[trip], lens: lens), shots = flight.groundShots()
        #expect(shots.count >= 10 && shots.count <= 95, "\(shots.count) pictures")
        let screens = shots.reduce(0) { $0 + $1.lens.width * $1.lens.height } / (lens.width * lens.height)
        #expect(screens < 125, "\(screens) screens to take")
        #expect(zip(shots, shots.dropFirst()).allSatisfy { $0.from < $1.from }, "each takes over from the one before")
        #expect(shots.allSatisfy { $0.fadesFrom <= $0.from && $0.from < $0.until && $0.flies <= $0.until })
        var cover = FilmGroundCover(shots: shots, lens: lens)
        var flying = 0, bare: [Double] = [], middle: [Double] = [], edge: [Double] = [], since = 0.0
        for time in stride(from: 0.0, to: flight.duration, by: 1.0 / 30) {
            // Only the pictures unpacked then are at hand.
            let ready = FilmGroundCover.needed(shots, at: time)
            let layers = cover.layers(at: time, camera: flight.camera(at: time), drawn: false, ready: ready)
            guard let speed = flight.groundSpeed(at: time) else { since = time; continue }
            // The first picture fades in over the map.
            guard speed > 0.4, time - since > FilmGroundCover.fade + 0.05 else { continue }
            flying += 1
            let inside = Self.seen(layers, of: cover, lens: lens, at: Self.middle), around = Self.seen(layers, of: cover, lens: lens, at: Self.edge)
            if (inside + around).contains(where: { $0.map > 0.05 }) { bare.append(time) }
            middle.append(inside.map(\.scale).max() ?? 9)
            edge.append(around.map(\.scale).max() ?? 9)
        }
        #expect(bare.count * 100 <= flying * 2, "bare in \(bare.count) of \(flying) frames, first at \(bare.first ?? 0) s")
        middle.sort()
        // Fuchs 22.12.2026: „Manchmal ist es beim hinzoome oder rauszoomen verschwommen“, „Besonders das raus und rein zoomen“: then
        // up to 5.7 times larger than taken all over the screen; now a little in the middle, more only at the screen's edge.
        #expect(middle[middle.count / 2] < 1.6 && middle[middle.count * 9 / 10] < 1.8, "\(middle[middle.count / 2]), \(middle[middle.count * 9 / 10])")
        #expect(try #require(middle.last) < 2.4, "the middle \(middle.last ?? 0) times larger")
        #expect(try #require(edge.max()) < 3.2, "the edge \(edge.max() ?? 0) times larger")
    }

    @Test("A nearer picture stays in the middle of the next one while the camera climbs, and comes into it before while it sinks")
    func nested() throws {
        let flight = Self.film(Self.trips[0]), shots = flight.groundShots()
        var climbing = 0, sinking = 0
        for (one, next) in zip(shots, shots.dropFirst()) where next.from - one.from < 2 && next.fadesFrom < one.until {
            let ratio = next.coarseness / one.coarseness
            if next.under, ratio > 1.8 {
                climbing += 1
                #expect(one.until > next.from + 0.09, "gone at \(one.until) s, the next one alone from \(next.from) s")
            } else if ratio < 1 / 1.8 {
                sinking += 1
                #expect(!next.under && next.fadesFrom < next.from - 0.1, "comes at \(next.fadesFrom) s, alone from \(next.from) s")
            }
        }
        #expect(climbing >= 5 && sinking >= 5, "\(climbing) up, \(sinking) down")
    }

    @Test("Every place lies in the picture where Apple's map has it", arguments: trips.indices)
    func liesOnTheMapsGround(trip: Int) throws {
        let flight = Self.film(Self.trips[trip]), lens = flight.lens
        var farthest = 0.0, read = 0
        for shot in flight.groundShots() {
            for time in stride(from: shot.fadesFrom, to: shot.until, by: 0.07) {
                let camera = flight.camera(at: time)
                let place = try #require(FilmGroundPlace(shot: shot.camera, taken: shot.lens, camera: camera, lens: lens, beyond: .infinity), "\(time) s")
                for x in [0.1, 0.5, 0.9] {
                    for y in [0.05, 0.4, 0.95] {
                        // Only what shows of it.
                        guard place.opacity(x: lens.width * x, y: lens.height * y, taken: shot.lens) > 0.1 else { continue }
                        let ground = try #require(lens.ground(x: lens.width * x, y: lens.height * y, camera: camera))
                        let taken = try #require(shot.lens.project(ground, height: camera.aim, camera: shot.camera))
                        let shown = place(x: taken.x, y: taken.y)
                        farthest = max(farthest, hypot(shown.x - lens.width * x, shown.y - lens.height * y))
                        let back = try #require(place.picture(x: lens.width * x, y: lens.height * y))
                        #expect(hypot(back.x - taken.x, back.y - taken.y) < 4)
                        read += 1
                    }
                }
            }
        }
        // From 600 km up the earth's curve shows a little at a wide picture's edge.
        #expect(read > 500 && farthest < 3, "\(farthest) points beside its place on the map")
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

    @Test("A picture never comes or goes at once, whether Apple's map says it is drawn or not", arguments: trips.indices, [0, 3])
    func softly(trip: Int, flickers: Int) {
        let flight = Self.film(Self.trips[trip]), shots = flight.groundShots(), ready = Set(shots.indices)
        var cover = FilmGroundCover(shots: shots, lens: flight.lens), before: [Seen] = [], most = 0.0, at = 0.0, share = 0.0, cut = 0.0
        let points = Self.middle.prefix(3) + Self.edge.prefix(4)
        for frame in 0..<Int(flight.duration * 60) {
            let time = Double(frame) / 60, drawn = flickers > 0 && Int(time * Double(flickers)) % 2 == 0
            let layers = cover.layers(at: time, camera: flight.camera(at: time), drawn: drawn, ready: ready)
            (share, cut) = (cover.share, max(cut, abs(cover.share - share)))
            let now = Self.seen(layers, of: cover, lens: flight.lens, at: Array(points))
            for (one, other) in zip(before, now) {
                for index in Set(one.shows.keys).union(other.shows.keys) {
                    let step = abs(one.shows[index, default: 0] - other.shows[index, default: 0])
                    if step > most { (most, at) = (step, time) }
                }
            }
            before = now
        }
        // A soft edge that runs over the screen in the fastest zoom (five doublings a second) changes a point the most, never
        // all at once.
        #expect(most > 0 && most < 0.8, "a picture changes by \(most) from one frame to the next at \(at) s")
        // All of them together neither: at Siena they were cut off below 1,500 m (recording 50990025634, second 46.78).
        #expect(cut <= 1 / 60 / FilmGroundCover.fade + 0.001, "all of them by \(cut)")
    }

    @Test("A soft edge: all of the picture inside, nothing at its edge, and never a step between")
    func softEdge() {
        #expect(FilmGroundPlace.opacity(towardsEdge: 1) == 0 && FilmGroundPlace.opacity(towardsEdge: 1.2) == 0)
        #expect(FilmGroundPlace.opacity(towardsEdge: 1 - FilmGroundPlace.rim) == 1 && FilmGroundPlace.opacity(towardsEdge: 0) == 1)
        let shares = stride(from: 0.8, through: 1.0, by: 0.005).map(FilmGroundPlace.opacity(towardsEdge:))
        #expect(zip(shares, shares.dropFirst()).allSatisfy { $0 >= $1 && $0 - $1 < 0.08 })
    }

    @Test("After the flight the pictures go once Apple's map stands drawn, at the latest after a moment, and never come back at the stop")
    func leaves() throws {
        let flight = Self.film(Self.trips[0]), shots = flight.groundShots(), ready = Set(shots.indices)
        // The last picture of the first flight from place to place.
        let index = try #require(shots.indices.dropFirst(6).first { shots[$0 + 1].fadesFrom > shots[$0].flies + 3 })
        let lands = shots[index].flies
        for (drawn, latest) in [(true, FilmGroundCover.settles), (false, FilmGroundCover.longestStay)] {
            var cover = FilmGroundCover(shots: shots, lens: flight.lens), gone: Double?
            for time in stride(from: lands - 1, to: lands + 3, by: 1.0 / 60) {
                let shown = cover.layers(at: time, camera: flight.camera(at: time), drawn: drawn, ready: ready).isEmpty ? 0 : cover.share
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

    @Test("A picture that comes late comes softly, and until then another one that covers the screen stands in for it")
    func late() throws {
        let flight = Self.film(Self.trips[0]), shots = flight.groundShots(), lens = flight.lens
        // Sinking: the one before covers the screen all the while, only larger.
        let index = try #require(shots.indices.dropFirst(3).first {
            shots[$0].coarseness < shots[$0 - 1].coarseness / 1.5 && shots[$0].from > shots[$0].fadesFrom
        })
        let comes = shots[index].from + 0.1
        var cover = FilmGroundCover(shots: shots, lens: lens), before = 0.0, most = 0.0, last = 0.0
        for time in stride(from: shots[index].fadesFrom - 0.5, to: comes + 0.3, by: 1.0 / 60) {
            let ready = Set(shots.indices.prefix(index)).union(time >= comes ? [index] : [])
            let layers = cover.layers(at: time, camera: flight.camera(at: time), drawn: false, ready: ready)
            let seen = Self.seen(layers, of: cover, lens: lens, at: [(0.5, 0.5)])[0]
            if time > shots[index].fadesFrom { #expect(seen.map < 0.01, "the map shows through at \(time) s") }
            last = seen.shows[index, default: 0]
            most = max(most, abs(last - before))
            before = last
        }
        #expect(last > 0.99 && most < 0.2, "\(last), a step of \(most)")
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
        #expect(layers.map(\.index) == [index - 1] && cover.share > 0.5)
        #expect(Self.film(Self.trips[0], calm: true).groundShots().isEmpty)
        #expect(Self.film(Self.trips[0], edition: .today).groundShots().isEmpty)
    }

    @Test("Only a few pictures lie unpacked at a time", arguments: trips.indices)
    func unpacked(trip: Int) {
        let flight = Self.film(Self.trips[trip]), shots = flight.groundShots(), screen = flight.lens.width * flight.lens.height
        let most = stride(from: 0.0, to: flight.duration, by: 0.1).map { time in
            FilmGroundCover.needed(shots, at: time).reduce(0) { $0 + shots[$1].lens.width * shots[$1].lens.height } / screen
        }.max() ?? 0
        #expect(most > 0 && most <= 10, "\(most) screens of pictures unpacked at once")
    }
}

@Suite("Trip film: the pictures of the ground meet Apple's map")
struct FilmGroundMeetsMapTests {
    @Test("Where the pictures and Apple's map go into one another both show the ground from the same place, also landing in 3D",
          arguments: FilmGroundPicturesTests.trips.indices, [true, false])
    func meetsTheMap(trip: Int, drawn: Bool) {
        let flight = FilmGroundPicturesTests.film(FilmGroundPicturesTests.trips[trip]), shots = flight.groundShots(), ready = Set(shots.indices)
        var cover = FilmGroundCover(shots: shots, lens: flight.lens), smallest = 1.0, largest = 1.0, meetings = 0, met = false
        for frame in 0..<Int(flight.duration * 60) {
            let time = Double(frame) / 60, camera = flight.camera(at: time)
            let layers = cover.layers(at: time, camera: camera, drawn: drawn, ready: ready)
            // Half and half, a hill or a house that lies elsewhere in the picture shows twice.
            let meets = (0.2..<0.8).contains(cover.share) && camera.distance < TripFlight.groundStandsUp
            if meets, !met { meetings += 1 }
            met = meets
            guard meets, let middle = layers.last(where: { layer in
                layer.opacity * layer.place.opacity(x: flight.lens.width / 2, y: flight.lens.height / 2, taken: shots[layer.index].lens) > 0.5
            }) else { continue }
            smallest = min(smallest, middle.place.scale)
            largest = max(largest, middle.place.scale)
        }
        // As recorded until 22.12.2026: from 1.2 to 2.2 times nearer than the picture was taken.
        #expect(meetings >= 6 && smallest > 0.7 && largest < 1.5, "\(meetings) times, from \(smallest) to \(largest)")
    }
}
