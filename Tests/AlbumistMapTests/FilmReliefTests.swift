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
        for camera in views ?? flight.preloads[0].views where relief.wants(camera) {
            relief.read(Self.markers(relief, in: camera, flight.lens.apple), camera: camera, lens: flight.lens)
        }
        return relief
    }

    /// How far down the screen Apple's map has the markers in the view of `camera`.
    static func markers(_ relief: FilmRelief, in camera: FilmCamera, _ lens: FilmLens) -> [Int: (x: Double, y: Double)] {
        let aims = Self.aims(camera)
        var shown: [Int: (x: Double, y: Double)] = [:]
        for (index, point) in relief.points.enumerated() {
            guard let at = lens.project(point, height: camera.aim + Self.ground(point) - aims, camera: camera),
                  (0...lens.width).contains(at.x), (0...lens.height).contains(at.y) else { continue }
            // Markers stand on whole pixels.
            shown[index] = ((at.x * 3).rounded() / 3, (at.y * 3).rounded() / 3)
        }
        return shown
    }

    /// As `surveyed`, on a map that leaves a marker where it stood when the next view does not show it any more, and `late` of a
    /// hundred others too.
    static func surveyedLeavingSome(_ flight: TripFlight, shots: [FilmGroundShot], late: Int) -> (relief: FilmRelief, readings: [FilmReliefReading]) {
        let lens = flight.lens.apple
        var relief = FilmRelief(flight, shots: shots), stand: [Int: (x: Double, y: Double)] = [:], readings: [FilmReliefReading] = [], turn = 0
        for camera in flight.preloads[0].views {
            for (index, at) in markers(relief, in: camera, lens).sorted(by: { $0.key < $1.key }) {
                turn = (turn * 37 + index + 11) % 9_973
                if stand[index] == nil || turn % 100 >= late { stand[index] = at }
            }
            if relief.wants(camera) { readings.append(relief.read(stand, camera: camera, lens: flight.lens)) }
        }
        return (relief, readings)
    }

    /// Recording 51170660442: the light ran up to 300 points beside its road, single markers had been read 2.6 to 6 km high (Z424).
    @Test("Markers the map left where they stood in another view do not pull the light off the road", arguments: [5, 6, 7], [0, 8])
    func markersLeftBehind(seed: UInt64, late: Int) {
        let flight = RoadTrip.film(seed: seed), shots = flight.groundShots()
        let (relief, readings) = Self.surveyedLeavingSome(flight, shots: shots, late: late)
        #expect(readings.reduce(0) { $0 + $1.outside } > 100, "the test leaves markers behind")
        #expect(relief.known > 0.9, "what the map had not moved yet is not known, but nothing wrong is")
        let off = Self.off(flight, relief: relief, shots: shots)
        #expect(Self.value(0.5, of: off.read) < 0.3)
        #expect(Self.value(0.95, of: off.read) < (late == 0 ? 1.5 : 3))
        // One that is late by a small step still looks right: it may bend the light a little at one place.
        #expect(Self.value(1, of: off.read) < (late == 0 ? 4 : 9), "without the check up to 609 points")
    }

    /// As the app plays it (`FilmPlayer.readsMap`): in recording 51164790419 the markers were gone when the hidden map set off on its
    /// visits, once the screen ran smoothly.
    @Test("The hidden map's visits before the film's first frame tell the height of every road")
    func readsWhileItLoads() {
        let flight = RoadTrip.film(seed: 5)
        var playback = FilmPlayback(flight), relief = FilmRelief(flight, shots: flight.groundShots())
        var view: FilmCamera?, since = 0.0, now = 0.0, warm: Double?
        while playback.time <= 0, now < 40 {
            // The map has drawn a view after 0.3 s, and its markers stand still after 0.2 more.
            var drawn = now - since > 0.3
            if drawn, playback.isVisiting, let view, relief.wants(view) {
                if now - since > 0.5 {
                    relief.read(Self.markers(relief, in: view, flight.lens.apple), camera: view, lens: flight.lens)
                } else {
                    playback.keepView()
                    drawn = false
                }
            }
            _ = playback.frame(at: now, drawn: drawn)
            if playback.isWarm, warm == nil {
                warm = now
                #expect(relief.known == 0, "the visits begin only now")
            }
            if view != playback.appleCamera { (view, since) = (playback.appleCamera, now) }
            now += 1.0 / 60
        }
        #expect(relief.known == 1)
        #expect(now - (warm ?? 0) < 15, "\(now) s until the film sets off")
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

    @Test("Right on the road over hills and valleys, where the film for flat ground would draw it beside", arguments: [5, 6])
    func onTheRoad(seed: UInt64) {
        let flight = RoadTrip.film(seed: seed), shots = flight.groundShots(), relief = Self.surveyed(flight, shots: shots)
        #expect(relief.known == 1)
        let off = Self.off(flight, relief: relief, shots: shots)
        #expect(Self.value(0.95, of: off.flat) > 4, "the hills of the test are high enough to matter")
        #expect(Self.value(0.5, of: off.read) < 0.3)
        #expect(Self.value(0.95, of: off.read) < 1)
        #expect(Self.value(1, of: off.read) < 3)
    }

    static func value(_ share: Double, of values: [Double]) -> Double { values[Int(Double(values.count - 1) * share)] }

    /// Where Apple's map has `place` in the view of `camera`, over its own ground.
    static func apple(_ place: GeoCoordinate, _ camera: FilmCamera, _ lens: FilmLens) -> (x: Double, y: Double)? {
        lens.project(place, height: camera.aim + ground(place) - aims(camera), camera: camera)
    }

    @Test("On Apple's map too, between the markers it follows, and it ends where the stop's own marker stands")
    func onAppleMap() throws {
        let flight = RoadTrip.film(seed: 5), shots = flight.groundShots(), relief = Self.surveyed(flight, shots: shots), lens = flight.lens.apple
        let supports = flight.lightSupports()
        var plain: [Double] = [], known: [Double] = []
        for visit in flight.visits {
            for time in [visit.arrival - 0.4, visit.arrival, visit.arrival + 0.3] {
                let frame = flight.frame(at: time), camera = frame.camera
                guard camera.pitch > 10, let leg = frame.lineTips.lastIndex(where: { $0 > 0 }) else { continue }
                var place = FilmRoadPlace(leg, of: flight, relief: relief, hold: nil, camera: camera, shown: camera)
                #expect(place.needsMarkers)
                let markers = supports[leg].compactMap { share -> FilmRoadMarker? in
                    guard share <= frame.lineTips[leg], let at = Self.apple(flight.route.legs[leg].point(along: share), camera, lens),
                          (-200...1_000).contains(at.y), (-200...600).contains(at.x) else { return nil }
                    return FilmRoadMarker(along: share, x: at.x, y: at.y)
                }
                place.follow(markers)
                let scale = FilmRoute.Leg.scale(camera, lens: lens)
                for share in flight.route.legs[leg].roadShares(from: 0, to: frame.lineTips[leg], camera: camera, lens: lens) {
                    let there = flight.route.legs[leg].shown(along: share, scale: scale)
                    guard let real = Self.apple(there, camera, lens), (0...lens.height).contains(real.y), (0...lens.width).contains(real.x),
                          let drawn = place.point(share), let flat = lens.project(there, height: camera.aim, camera: camera) else { continue }
                    known.append(hypot(drawn.x - real.x, drawn.y - real.y))
                    plain.append(hypot(flat.x - real.x, flat.y - real.y))
                }
                if frame.lineTips[leg] >= 1, let end = place.point(1), let stop = Self.apple(flight.route.legs[leg].to, camera, lens) {
                    #expect(hypot(end.x - stop.x, end.y - stop.y) < 0.5, "the light ends at the dot")
                }
            }
        }
        try #require(known.count > 300)
        #expect(Self.value(0.95, of: plain.sorted()) > 15, "the hills of the test are high enough to matter")
        #expect(Self.value(0.95, of: known.sorted()) < 1)
        #expect(Self.value(1, of: known.sorted()) < 3)
    }

    @Test("As the pictures go into the map the line goes with them, without a step")
    func intoTheMap() throws {
        let flight = RoadTrip.film(seed: 5), shots = flight.groundShots(), relief = Self.surveyed(flight, shots: shots), lens = flight.lens.apple
        // Landing at the fourth stop, the last picture still over the map.
        let leg = 2, arrival = flight.visits[leg + 1].arrival
        var cover = FilmGroundCover(shots: shots, lens: flight.lens), sheets: [FilmGroundSheet] = [], camera = flight.camera(at: arrival)
        for time in stride(from: arrival - 6, to: arrival, by: 1.0 / 30) {
            let now = flight.camera(at: time)
            let layers = cover.layers(at: time, camera: now, drawn: false, ready: Set(shots.indices))
            guard !layers.isEmpty else { continue }
            camera = now
            sheets = layers.map { FilmGroundSheet(index: $0.index, shot: shots[$0.index], place: $0.place, opacity: $0.opacity) }
        }
        try #require(!sheets.isEmpty)
        var before: (x: Double, y: Double)?
        for step in 0...40 {
            let hold = FilmGroundHold(camera: camera, lens: flight.lens, share: 1 - Double(step) / 40, sheets: sheets)
            var place = FilmRoadPlace(leg, of: flight, relief: relief, hold: hold, camera: camera, shown: camera)
            // The map under the pictures has its ground a little beside theirs.
            place.follow([0.9, 1].compactMap { share in
                let at = Self.apple(flight.route.legs[leg].point(along: share), camera, lens)
                return at.map { FilmRoadMarker(along: share, x: $0.x + 9, y: $0.y - 6) }
            })
            let at = try #require(place.point(0.99))
            if let before { #expect(hypot(at.x - before.x, at.y - before.y) < 1) }
            before = at
        }
    }
}
