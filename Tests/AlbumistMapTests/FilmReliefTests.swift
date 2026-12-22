import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The light lies on the road also where the ground rises and falls (`FilmRelief`), over an invented country of hills whose heights
/// the test knows and the film does not: it reads them off markers, as in the app.
@Suite("Trip film: the light lies on the road over hills and valleys")
struct FilmReliefTests {
    /// Hills and valleys of a few kilometres with smaller ones on them, up to 260 m above the lowest ground.
    static func ground(_ place: GeoCoordinate) -> Double {
        let x = place.longitude * 81_000, y = place.latitude * 111_200
        return 180 + 95 * sin(x / 1_500 + 0.7) * cos(y / 1_900) + 45 * sin(x / 620 - y / 810) + 12 * sin(x / 210) * sin(y / 170)
    }

    /// What Apple's map aims at in a view: its ground smoothed over a kilometre (`FilmAim`), and off by as much as it was in Tuscany.
    static func aims(_ camera: FilmCamera) -> Double {
        let around = stride(from: -600.0, through: 600, by: 300).flatMap { east in
            stride(from: -600.0, through: 600, by: 300).map { north in
                ground(GeoCoordinate(latitude: camera.center.latitude + north / 111_200, longitude: camera.center.longitude + east / 81_000))
            }
        }
        return around.reduce(0, +) / Double(around.count) + 35 * sin(camera.distance)
    }

    /// The film's relief once the hidden map has stood in every view before the start.
    static func surveyed(_ flight: TripFlight, shots: [FilmGroundShot], views: [FilmCamera]? = nil) -> FilmRelief {
        var relief = FilmRelief(flight, shots: shots)
        let lens = flight.lens.apple
        for camera in views ?? flight.preloads[0].views where camera.pitch > 10 {
            let aims = Self.aims(camera)
            var above: [Int: Double] = [:]
            for (index, point) in relief.points.enumerated() {
                guard let at = lens.project(point, height: camera.aim + Self.ground(point) - aims, camera: camera),
                      (0...lens.width).contains(at.x), (0...lens.height).contains(at.y) else { continue }
                // Markers stand on whole pixels.
                above[index] = lens.height(of: point, shownAt: (at.y * 3).rounded() / 3, camera: camera)
            }
            relief.read(above, metres: FilmRoute.Leg.scale(camera, lens: lens))
        }
        return relief
    }

    /// How far from the road each picture shows the film draws the light, in points, at its tip and along the line behind it: on flat
    /// ground, and with what the film read.
    static func off(_ flight: TripFlight, relief: FilmRelief, shots: [FilmGroundShot]) -> (flat: [Double], read: [Double]) {
        let lens = flight.lens.apple
        var cover = FilmGroundCover(shots: shots, lens: flight.lens), flat: [Double] = [], read: [Double] = []
        for time in stride(from: 0.0, to: flight.duration, by: 0.1) {
            let frame = flight.frame(at: time), camera = frame.camera
            let layers = cover.layers(at: time, camera: camera, drawn: true, ready: Set(shots.indices))
            guard cover.share >= 1, let leg = frame.lineTips.indices.last(where: { frame.lineTips[$0] > 0 && frame.lineTips[$0] < 1 }) else { continue }
            let sheets = layers.map { FilmGroundSheet(index: $0.index, shot: shots[$0.index], place: $0.place, opacity: $0.opacity) }
            let way = flight.route.legs[leg], tip = frame.lineTips[leg], scale = FilmRoute.Leg.scale(camera, lens: lens)
            for back in [0.0, 60, 140] {
                let along = max(tip - back * scale / way.length, 0), place = way.point(along: along)
                func shown(_ above: (FilmGroundSheet) -> Double) -> (x: Double, y: Double)? { FilmGroundSheet.point(place, on: sheets, above: above) }
                guard let there = shown({ ground(place) - ground(shots[$0.index].camera.center) }), (0...lens.height).contains(there.y),
                      let plain = shown({ _ in 0 }), let known = shown({ relief.above(leg: leg, along: along, shot: $0.index) ?? 0 }) else { continue }
                flat.append(hypot(plain.x - there.x, plain.y - there.y))
                read.append(hypot(known.x - there.x, known.y - there.y))
            }
        }
        return (flat.sorted(), read.sorted())
    }

    @Test("Within two points of the road nearly always, where flat ground would put it 5 to 20 beside it")
    func onTheRoad() throws {
        let flight = RoadTrip.film(seed: 5)
        let shots = flight.groundShots(), off = Self.off(flight, relief: Self.surveyed(flight, shots: shots), shots: shots)
        func at(_ share: Double, _ values: [Double]) -> Double { values[Int(Double(values.count - 1) * share)] }
        print("flach Mitte \(at(0.5, off.flat)) 95 \(at(0.95, off.flat)) max \(at(1, off.flat)); gemessen Mitte \(at(0.5, off.read)) 95 \(at(0.95, off.read)) max \(at(1, off.read)) n \(off.read.count) Blicke \(flight.preloads[0].views.count)")
        #expect(at(0.95, off.read) < 2)
    }
}
