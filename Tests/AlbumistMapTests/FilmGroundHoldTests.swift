import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// In a flight the place's dot, its round photo and the line lay where Apple's map had them, hidden under the pictures of the
/// ground, and swung against the ground that showed (Fuchs 22.12.2026: „Und der Ziel Punkt wackelt“). No test held the markers
/// against the pictures: only each of them against the map.
@Suite("Trip film: a place lies still on the ground the film shows")
struct FilmGroundHoldTests {
    /// A frame of recording 51056235669 on the way in to San Gimignano: the film's camera, and where the ground of the place
    /// and Apple's marker for it lay in the video (both followed frame by frame).
    private struct Recorded {
        var latitude, longitude, distance, heading: Double
        var ground: (x: Double, y: Double)
        var marker: (x: Double, y: Double)

        init(_ camera: [Double], ground: (Double, Double), marker: (Double, Double)) {
            (latitude, longitude, distance, heading) = (camera[0], camera[1], camera[2], camera[3])
            self.ground = ground
            self.marker = marker
        }
    }

    private static let recorded = [
        Recorded([43.44412, 11.08888, 22_884, 338.7], ground: (39.9, 243.5), marker: (36.4, 239.7)),
        Recorded([43.44923, 11.07899, 22_884, 339.8], ground: (68.7, 286.7), marker: (65.4, 276.7)),
        Recorded([43.45161, 11.07437, 22_884, 340.2], ground: (84.0, 308.4), marker: (80.1, 294.0)),
        Recorded([43.45600, 11.06587, 22_884, 341.2], ground: (111.7, 345.9), marker: (107.6, 332.3)),
        Recorded([43.45951, 11.05908, 22_884, 342.1], ground: (136.8, 377.6), marker: (134.4, 370.7)),
        Recorded([43.46348, 11.05138, 22_586, 343.3], ground: (166.9, 413.3), marker: (164.7, 410.4)),
        Recorded([43.46641, 11.04569, 21_422, 344.5], ground: (189.7, 438.6), marker: (188.6, 435.0)),
        Recorded([43.46749, 11.04361, 20_747, 345.5], ground: (199.0, 449.1), marker: (198.9, 448.7))
    ]
    private static let place = GeoCoordinate(latitude: 43.4677, longitude: 11.0432)

    @Test("On the ground of the recording to two points, where Apple's marker swung up to 15 beside it")
    func liesOnTheRecordedGround() throws {
        var farthest = 0.0, apart = 0.0
        for frame in Self.recorded {
            let camera = FilmCamera(center: GeoCoordinate(latitude: frame.latitude, longitude: frame.longitude), distance: frame.distance,
                                    pitch: 33, heading: frame.heading, aim: 324)
            let hold = FilmGroundHold(camera: camera, lens: AppleMap.pro, share: 1)
            let at = try #require(hold.point(Self.place, apple: frame.marker))
            farthest = max(farthest, hypot(at.x - frame.ground.x, at.y - frame.ground.y))
            apart = max(apart, hypot(frame.marker.x - frame.ground.x, frame.marker.y - frame.ground.y))
        }
        #expect(farthest < 2, "\(farthest) points beside the ground")
        #expect(apart > 14)
    }

    @Test("In every flight a place goes with each picture that shows, whatever the hidden map does", arguments: FilmGroundPicturesTests.trips.indices)
    func goesWithThePictures(trip: Int) {
        let flight = FilmGroundPicturesTests.film(trip: trip, lens: AppleMap.pro)
        let shots = flight.groundShots(), ready = Set(shots.indices), lens = flight.lens.apple
        var cover = FilmGroundCover(shots: shots, lens: flight.lens), farthest = 0.0, seen = 0
        for frame in 0..<Int(flight.duration * 30) {
            let time = Double(frame) / 30, camera = flight.camera(at: time)
            let layers = cover.layers(at: time, camera: camera, drawn: true, ready: ready)
            guard !layers.isEmpty else { continue }
            let hold = FilmGroundHold(camera: camera, lens: flight.lens, share: 1)
            for stop in flight.stops {
                guard let plan = lens.project(stop.coordinate, height: camera.aim, camera: camera),
                      (0...lens.width).contains(plan.x), (0...lens.height).contains(plan.y) else { continue }
                let swing = (x: plan.x + 8 * sin(time * 9), y: plan.y + 21 * sin(time * 7))
                guard let at = hold.point(stop.coordinate, apple: swing) else {
                    Issue.record("no place at \(time)")
                    continue
                }
                for layer in layers {
                    let shot = shots[layer.index]
                    guard let spot = shot.lens.project(stop.coordinate, height: camera.aim, camera: shot.camera) else { continue }
                    let shown = layer.place(x: spot.x, y: spot.y)
                    guard layer.place.opacity(x: shown.x, y: shown.y, taken: shot.lens) > 0.01 else { continue }
                    farthest = max(farthest, hypot(at.x - shown.x, at.y - shown.y))
                    seen += 1
                }
            }
        }
        #expect(seen > 100)
        // 1.2 in the longest flight: a picture lies by its four corners, the Earth between them is round.
        #expect(farthest < 1.5, "\(farthest) points beside the picture")
    }

    @Test("Between the pictures and the map it goes over with them: never beyond either, no jump, and with the map alone right on it")
    func goesOverSoftly() throws {
        let camera = FilmCamera(center: Self.place, distance: 2_000, pitch: 33, heading: 345, aim: 324)
        let held = try #require(FilmGroundHold(camera: camera, lens: AppleMap.pro, share: 1).point(Self.place, apple: nil))
        let apple = (x: held.x + 3, y: held.y - 14)
        var before = held, largest = 0.0
        for step in 0...15 {
            let hold = FilmGroundHold(camera: camera, lens: AppleMap.pro, share: 1 - Double(step) / 60 / FilmGroundCover.leaves)
            let at = try #require(hold.point(Self.place, apple: apple))
            #expect(at.x >= before.x - 1e-9 && at.x <= apple.x + 1e-9)
            #expect(at.y <= before.y + 1e-9 && at.y >= apple.y - 1e-9)
            largest = max(largest, hypot(at.x - before.x, at.y - before.y))
            before = at
        }
        #expect(before == apple)
        #expect(largest < 1.6, "\(largest) points in one frame")
        #expect(FilmGroundHold(camera: camera, lens: AppleMap.pro, share: 0).point(Self.place, apple: nil) == nil)
        // Behind the camera there is no place on the pictures: the map's while they come and go, else none.
        let behind = GeoCoordinate(latitude: -43, longitude: -169)
        #expect(FilmGroundHold(camera: camera, lens: AppleMap.pro, share: 1).point(behind, apple: apple) == nil)
        #expect(try #require(FilmGroundHold(camera: camera, lens: AppleMap.pro, share: 0.5).point(behind, apple: apple)) == apple)
    }
}
