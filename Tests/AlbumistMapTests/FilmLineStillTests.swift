import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The light line lies still on its ground all through a film, on a map that loads late and an iPhone that hitches (Fuchs 24.12.2026: „die
/// gelbe Linie ist manchmal gesprungen“), played with what the app does in each frame (`FilmLightSupports`, `FilmMap.line`).
@Suite("Trip film: the light line lies still")
struct FilmLineStillTests {
    /// What Apple's map aims at in a view: its ground, smoothed over a kilometre, and off by a little that changes slowly.
    static func aims(_ camera: FilmCamera) -> Double {
        let around = stride(from: -600.0, through: 600, by: 300).flatMap { east in
            stride(from: -600.0, through: 600, by: 300).map { north in
                FilmReliefTests.ground(GeoCoordinate(latitude: camera.center.latitude + north / 111_200, longitude: camera.center.longitude + east / 81_000))
            }
        }
        return around.reduce(0, +) / Double(around.count) + 35 * sin(log2(max(camera.distance, 1)))
    }

    /// Apple's map as the app reads it: where its markers on the line stand, over the invented country of `FilmReliefTests`.
    struct Markers {
        let flight: TripFlight
        let shares: [[Double]]
        let anchors: [Set<Int>]
        var lifts: [[FilmLight.Lift?]]
        var readAt: [[Double]]

        init(_ flight: TripFlight) {
            self.flight = flight
            shares = flight.lightSupports()
            anchors = shares.indices.map { FilmLight.anchorIndices(shares: flight.lightSupports()[$0], viaShares: flight.route.legs[$0].viaShares) }
            lifts = shares.map { $0.map { _ in nil } }
            readAt = shares.map { $0.map { _ in -.infinity } }
        }

        mutating func read(_ frame: FilmFrame, camera: FilmCamera, lens: FilmLens, now: Double) {
            let next = frame.lineTips.firstIndex { $0 < 1 } ?? frame.lineTips.count - 1, reach = FilmLight.readReach, aims = FilmLineStillTests.aims(camera)
            for leg in 0...next {
                let dense = (next - 1...next + 2).contains(leg)
                for index in shares[leg].indices where dense || anchors[leg].contains(index) {
                    let place = flight.route.legs[leg].point(along: shares[leg][index])
                    guard let flat = lens.project(place, height: camera.aim, camera: camera),
                          let stands = lens.project(place, height: camera.aim + FilmReliefTests.ground(place) - aims, camera: camera),
                          (-reach * lens.width...(1 + reach) * lens.width).contains(stands.x),
                          (-reach * lens.height...(1 + reach) * lens.height).contains(stands.y) else { continue }
                    let lift = FilmLight.Lift(x: stands.x - flat.x, y: stands.y - flat.y), elapsed = now - readAt[leg][index]
                    if let old = lifts[leg][index], elapsed < 0.25 {
                        let f = min(elapsed / FilmLight.liftSmoothing, 1)
                        lifts[leg][index] = FilmLight.Lift(x: old.x + (lift.x - old.x) * f, y: old.y + (lift.y - old.y) * f)
                    } else {
                        lifts[leg][index] = lift
                    }
                    readAt[leg][index] = now
                }
            }
        }

        func fresh(_ leg: Int, now: Double) -> [FilmLight.Lift?] { lifts[leg].indices.map { readAt[leg][$0] == now ? lifts[leg][$0] : nil } }
    }

    /// Plays the film; `drawn`: whether Apple's map stands drawn at a time.
    static func play(_ flight: TripFlight, relief: FilmRelief?, hitches: Bool) -> FilmLineMeasurement {
        let shots = flight.groundShots(), lens = flight.lens.apple
        var cover = FilmGroundCover(shots: shots, lens: flight.lens), markers = Markers(flight), watch = FilmLineWatch()
        var random = SplitMix64(seed: 5), time = 0.0
        while time < flight.duration {
            let frame = flight.frame(at: time), camera = frame.camera
            let layers = cover.layers(at: time, camera: camera, drawn: true, ready: Set(shots.indices))
            let sheets = relief == nil ? [] : layers.map { FilmGroundSheet(index: $0.index, shot: shots[$0.index], place: $0.place, opacity: $0.opacity) }
            let hold = cover.share > 0 ? FilmGroundHold(camera: camera, lens: flight.lens, share: cover.share, sheets: sheets) : nil
            markers.read(frame, camera: camera, lens: lens, now: time)
            var spots: [FilmLineWatch.Place: FilmLineWatch.Spot] = [:]
            if frame.mapShows, let last = frame.lineTips.lastIndex(where: { $0 > 0 }) {
                for leg in max(last - 1, 0)...last where frame.lineOpacities[leg] >= 0.999 {
                    let way = flight.route.legs[leg], across = FilmRoute.Leg.scale(camera, lens: lens) * lens.width
                    let lifts = FilmLight.lifted(markers.fresh(leg, now: time), shares: markers.shares[leg])
                    var road = relief.flatMap { way.road == nil ? nil : FilmRoadPlace(leg, of: flight, relief: $0, hold: hold, camera: camera, shown: camera) }
                    if road?.needsMarkers == true {
                        road?.follow(markers.fresh(leg, now: time).enumerated().compactMap { index, lift in
                            let place = way.point(along: markers.shares[leg][index])
                            guard let lift, let at = lens.project(place, height: camera.aim, camera: camera) else { return nil }
                            return FilmRoadMarker(along: markers.shares[leg][index], x: at.x + lift.x, y: at.y + lift.y)
                        })
                    }
                    for along in FilmLineWatch.places(upTo: frame.lineTips[leg], length: way.length, across: across) {
                        let place = way.point(along: along)
                        guard let flat = lens.project(place, height: camera.aim, camera: camera) else { continue }
                        var at: (x: Double, y: Double)?, apart: Double?
                        if let road {
                            at = road.point(along)
                            apart = road.apart(at: along)
                        } else {
                            let lift = FilmLight.lift(at: along, lifts: lifts, shares: markers.shares[leg]), apple = (x: flat.x + lift.x, y: flat.y + lift.y)
                            at = hold.map { $0.point(place, apple: apple) } ?? apple
                            apart = hold?.apart(hold?.onPictures(place), apple: apple)
                        }
                        guard let at, (0...lens.width).contains(at.x), (0...lens.height).contains(at.y) else { continue }
                        spots[.init(leg: leg, along: along)] = .init(x: at.x - flat.x, y: at.y - flat.y, apart: apart)
                    }
                }
            }
            let stop = flight.visits.firstIndex { time < $0.closed } ?? flight.visits.count
            let moment = FilmMoment(second: time, scene: cover.share > 0.5 ? .ground : .map, stop: stop + 1)
            watch.frame(at: time, moment: moment, pictures: cover.share, spots: spots)
            time += hitches && Double.random(in: 0...1, using: &random) < 0.06 ? Double.random(in: 0.04...0.16, using: &random) : 1.0 / 60
        }
        return watch.measured
    }

    /// Without a frame that comes late it lies within 1.1 points of where it was going (24.12.2026). With such frames, up to 0.16 s, the
    /// change between Apple's map and the pictures of the ground was over in one of them, and the line 11.7 points farther on
    /// (`FilmGroundCover.longestStep`).
    @Test("Along the roads", arguments: [false, true])
    func roads(hitches: Bool) {
        let flight = RoadTrip.film(seed: 5), line = Self.play(flight, relief: FilmReliefTests.surveyed(flight, shots: flight.groundShots()), hitches: hitches)
        #expect(line.frames > 2_500 && line.jumps == 0, "\(line.line)")
        #expect((line.farthest?.points ?? 0) < (hitches ? FilmLineMeasurement.seen : 1.5), "\(line.line)")
    }

    @Test("Straight from place to place, on an iPhone that hitches")
    func straight() {
        let line = Self.play(RoadTrip.film(roads: []), relief: nil, hitches: true)
        #expect(line.frames > 2_500 && line.jumps == 0, "\(line.line)")
    }
}
