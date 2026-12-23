import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Apple's map and the pictures its snapshotter takes, worked out anew from what the recordings show and without the film's own
/// lens: 30° from the area's top to its bottom, the camera's tilt that of the line through the area's middle, the point it looks
/// at `below` points under that, at the camera's distance. The ground is flat here: good to a point up to some hundred kilometres.
enum AppleMap {
    /// The screen of an iPhone 18 Pro, 62 points of it above the safe area and 34 below.
    static let pro = FilmLens(width: 402, height: 874, below: 14)

    /// Where `place`, `up` metres above the ground the camera looks at, shows on an area of `width` by `height` points.
    static func point(_ place: GeoCoordinate, up: Double = 0, camera: FilmCamera, width: Double, height: Double, below: Double = 0)
        -> (x: Double, y: Double)? {
        let flat = AzimuthalEquidistantProjection(center: camera.center).project(place)
        let heading = camera.heading * .pi / 180, tilt = camera.pitch * .pi / 180
        let ahead = flat.x * sin(heading) + flat.y * cos(heading), right = flat.x * cos(heading) - flat.y * sin(heading)
        let focal = height / 2 / tan(15 * .pi / 180), line = tilt - atan(below / focal)
        // From the eye: how far ahead of it and how far under it the place lies.
        let out = ahead + camera.distance * sin(line), down = camera.distance * cos(line) - up
        let depth = out * sin(tilt) + down * cos(tilt)
        guard depth > 0 else { return nil }
        return (width / 2 + focal * right / depth, height / 2 - focal * (out * cos(tilt) - down * sin(tilt)) / depth)
    }
}

/// Fuchs 22.12.2026: „Besonders das raus und rein zoomen und die Übergänge“. At each of the 13 goings-over of recording
/// 51023099073 everything showed twice for a tenth of a second: the pictures of the ground lay by the plan's lens, 14 points too
/// high and 4 % too large for Apple's map, and at Montepulciano 45 points off. Every test had measured them by that same lens.
@Suite("Trip film: Apple's lens, by which the pictures of the ground lie on its map")
struct FilmAppleLensTests {
    /// The film's six stops on Apple's map as the recording's film begins, read from its markers (`FILM_OPENING`).
    static let recorded = [(323.3, 514.7), (265.7, 528.0), (224.7, 531.0), (171.3, 410.7), (74.7, 341.7), (145.7, 203.3)]
    static let overview = FilmCamera(center: GeoCoordinate(latitude: 43.23136, longitude: 11.41882), distance: 392_889, pitch: 0, heading: 0)

    @Test("The stops lie where the recorded map shows them, to a point; by the plan's lens they are 14 to 27 off")
    func asRecorded() throws {
        let lens = AppleMap.pro
        for (stop, seen) in zip(FilmFingerprint.tuscany, Self.recorded) {
            let place = try #require(lens.apple.project(stop.coordinate, camera: Self.overview))
            #expect(hypot(place.x - seen.0, place.y - seen.1) < 1, "\(place) for \(seen)")
            let model = try #require(AppleMap.point(stop.coordinate, camera: Self.overview, width: lens.width, height: lens.height, below: lens.below))
            #expect(hypot(model.x - seen.0, model.y - seen.1) < 1.5, "\(model) for \(seen)")
            let planned = try #require(lens.project(stop.coordinate, camera: Self.overview))
            #expect((10...28).contains(hypot(planned.x - seen.0, planned.y - seen.1)), "\(planned) for \(seen)")
        }
    }

    @Test("Tilted too, the point the camera looks at shows in the middle of the safe area and the rest around it",
          arguments: [0.0, 16, 33, 48, 60], [330.0, 2_200, 21_000])
    func tilted(pitch: Double, distance: Double) throws {
        guard pitch <= FilmLens.maximumPitch(at: distance) else { return }
        let camera = FilmCamera(center: FilmFingerprint.tuscany[3].coordinate, distance: distance, pitch: pitch, heading: 305, aim: 322)
        for lens in [AppleMap.pro.apple, FilmGroundPicturesTests.small.apple] {
            let middle = try #require(lens.project(camera.center, height: 322, camera: camera))
            #expect(hypot(middle.x - lens.width / 2, middle.y - lens.height / 2 - lens.below) < 1e-6)
            for (x, y) in [(0.0, 0.0), (1, 0), (0.5, 0.25), (0.2, 0.7), (1, 1)] {
                let at = (x: x * lens.width, y: y * lens.height), ground = try #require(lens.ground(x: at.x, y: at.y, camera: camera))
                let back = try #require(lens.project(ground, height: 322, camera: camera))
                #expect(hypot(back.x - at.x, back.y - at.y) < 0.01)
                let model = try #require(AppleMap.point(ground, camera: camera, width: lens.width, height: lens.height, below: lens.below))
                #expect(hypot(model.x - at.x, model.y - at.y) < 1, "\(model) for \(at)")
            }
        }
    }

    /// The album that closes the film begins with a still of the film's last map: nothing may jump when it comes over the map.
    @Test("A still by its own camera shows exactly what the map on the screen shows",
          arguments: [0.0, 15.2, 34, 60], [900.0, 21_000, 741_299, 6_000_000])
    func still(pitch: Double, distance: Double) throws {
        guard pitch <= FilmLens.maximumPitch(at: distance) else { return }
        let south = GeoCoordinate(latitude: -33.9, longitude: 151.2), dateLine = GeoCoordinate(latitude: 69.6, longitude: 179.9)
        for center in [FilmFingerprint.tuscany[3].coordinate, south, dateLine] {
            for heading in [0.0, 95, 305] {
                let camera = FilmCamera(center: center, distance: distance, pitch: pitch, heading: heading, aim: 322)
                for lens in [AppleMap.pro, FilmGroundPicturesTests.small, FilmLens(width: 440, height: 956)] {
                    let still = try #require(lens.still(of: camera)), taken = FilmLens(width: lens.width, height: lens.height).apple
                    #expect(abs(still.pitch - pitch) < 1 && still.distance / distance > 0.98 && still.distance / distance < 1.02)
                    for (x, y) in [(0.0, 0.0), (1, 0), (0.5, 0.5), (0.2, 0.7), (1, 1)] {
                        guard let ground = lens.apple.ground(x: x * lens.width, y: y * lens.height, camera: camera) else { continue }
                        let at = try #require(taken.project(ground, height: 322, camera: still))
                        #expect(hypot(at.x - x * lens.width, at.y - y * lens.height) < 0.01, "\(at)")
                    }
                }
            }
        }
    }

    @Test("Where the pictures come over Apple's map or go, the ground lies at the same place in both, on every trip",
          arguments: FilmGroundPicturesTests.trips.indices, [AppleMap.pro, FilmGroundPicturesTests.small])
    func onTheMap(trip: Int, lens: FilmLens) {
        let flight = FilmGroundPicturesTests.film(trip: trip, lens: lens), shots = flight.groundShots()
        for drawn in [true, false] {
            var cover = FilmGroundCover(shots: shots, lens: lens), farthest = 0.0, at = 0.0, read = 0
            for frame in 0..<Int(flight.duration * 30) {
                let time = Double(frame) / 30, camera = flight.camera(at: time)
                let layers = cover.layers(at: time, camera: camera, drawn: drawn, ready: Set(shots.indices))
                guard (0.05..<0.95).contains(cover.share) else { continue }
                for (x, y) in [(0.1, 0.1), (0.9, 0.1), (0.5, 0.5), (0.1, 0.9), (0.9, 0.9)] {
                    guard let ground = lens.apple.ground(x: x * lens.width, y: y * lens.height, camera: camera),
                          let map = AppleMap.point(ground, camera: camera, width: lens.width, height: lens.height, below: lens.below) else { continue }
                    for layer in layers {
                        let shot = shots[layer.index]
                        guard layer.opacity * layer.place.opacity(x: map.x, y: map.y, taken: shot.lens) > 0.1,
                              let taken = AppleMap.point(ground, up: camera.aim - shot.camera.aim, camera: shot.camera,
                                                         width: shot.lens.width, height: shot.lens.height) else { continue }
                        let picture = layer.place(x: taken.x, y: taken.y), off = hypot(picture.x - map.x, picture.y - map.y)
                        read += 1
                        if off > farthest { (farthest, at) = (off, time) }
                    }
                }
            }
            #expect(read > 100 && farthest < 2, "\(farthest) points at \(at) s, \(read) read")
        }
    }
}
