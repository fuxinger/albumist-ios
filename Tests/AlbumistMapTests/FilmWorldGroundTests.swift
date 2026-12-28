import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The light line and the markers on a ground the film draws itself in place of Apple's map (A244): where that ground shows, however steep
/// it is. The ground here is invented: a cone 900 m high with walls far steeper than a road, and waves of 120 m around it.
@Suite("Trip film: line and markers on a ground of its own")
struct FilmWorldGroundTests {
    static let top = RoadTrip.stops[2].focusCoordinate

    static func height(_ place: GeoCoordinate) -> Double {
        let away = GeoMath.distance(place, top)
        return max(900 - away * 1.1, 0) + 60 * (1 + sin(place.latitude * 900) * cos(place.longitude * 700))
    }

    static func ground(_ flight: TripFlight) throws -> FilmWorldGround {
        try #require(FilmWorldGround(flight, heights: FilmWorldGround.places(flight).map(height)))
    }

    /// How far off its ground the whole line lies at worst while the film plays, in points, where the screen shows it.
    static func farthest(_ flight: TripFlight, ground: FilmWorldGround?, field: Double? = nil) -> Double {
        var worst = 0.0
        for time in stride(from: 0, through: flight.duration, by: 0.5) {
            let frame = flight.frame(at: time)
            guard frame.mapShows else { continue }
            let lens = field.map { flight.lens.seeing($0) } ?? flight.lens.apple
            let hold = FilmGroundHold(camera: frame.camera, lens: lens, share: 1, ground: ground), scale = FilmRoute.Leg.scale(frame.camera, lens: lens)
            for (index, leg) in flight.route.legs.enumerated() where frame.lineTips[index] > 0 {
                for spot in hold.line(index, of: leg, from: 0, to: frame.lineTips[index]) {
                    let place = leg.shown(along: spot.share, scale: scale)
                    guard let at = spot.at, let right = lens.project(place, height: height(place), camera: frame.camera),
                          (0...lens.width).contains(right.x), (0...lens.height).contains(right.y) else { continue }
                    worst = max(worst, hypot(at.x - right.x, at.y - right.y))
                }
            }
        }
        return worst
    }

    @Test("The line lies on its ground to less than a point, along roads and straight", arguments: [true, false])
    func line(along roads: Bool) throws {
        let flight = roads ? RoadTrip.film(seed: 2) : RoadTrip.film(roads: [])
        let ground = try Self.ground(flight), off = Self.farthest(flight, ground: ground)
        #expect(off < 1, "\(off)")
        let wide = Self.farthest(flight, ground: ground, field: 52)
        #expect(wide < 1, "\(wide)")
    }

    @Test("Without the ground's own heights it would lie far beside: the test sees it")
    func flat() throws {
        let flight = RoadTrip.film(seed: 2), places = FilmWorldGround.places(flight)
        let flat = try #require(FilmWorldGround(flight, heights: places.map { _ in 60 }))
        #expect(Self.farthest(flight, ground: flat) > 20)
    }

    @Test("Stops, landings, home and the ends of the legs have the heights of their places")
    func places() throws {
        let flight = RoadTrip.film(seed: 2), ground = try Self.ground(flight)
        for index in flight.stops.indices {
            #expect(ground.height(stop: index) == Self.height(flight.stops[index].coordinate))
            #expect(ground.height(landing: index) == Self.height(flight.landing(at: index)))
        }
        for (index, leg) in flight.route.legs.enumerated() {
            #expect(ground.height(leg: index, along: 0) == Self.height(leg.point(along: 0)))
            #expect(ground.height(leg: index, along: 1) == Self.height(leg.point(along: 1)))
            #expect(ground.height(leg: index, along: 7) == Self.height(leg.point(along: 1)))
        }
        #expect(ground.height(stop: flight.stops.count) == nil && ground.height(landing: -1) == nil && ground.height(leg: 99, along: 0.5) == nil)
        #expect((ground.height(stop: nil) == nil) == (flight.home == nil))
    }

    @Test("Heights that are missing or no heights make no ground")
    func refused() {
        let flight = RoadTrip.film(seed: 2), right = FilmWorldGround.places(flight).map(Self.height)
        #expect(FilmWorldGround(flight, heights: Array(right.dropLast())) == nil)
        #expect(FilmWorldGround(flight, heights: right + [0]) == nil)
        #expect(FilmWorldGround(flight, heights: right.dropLast() + [.nan]) == nil)
        #expect(FilmWorldGround(flight, heights: right.dropLast() + [1e6]) == nil)
        #expect(FilmWorldGround(flight, heights: []) == nil)
    }

    @Test("A point once drawn stays one as the camera comes closer, and the ends are always there")
    func shares() throws {
        let flight = RoadTrip.film(seed: 2), ground = try Self.ground(flight), way = flight.route.legs[1].way
        var before: Set<Double> = []
        for spacing in [way, way / 7, way / 40, way / 300, 0.01] {
            let shares = ground.shares(leg: 1, of: way, from: 0, to: 1, spacing: spacing)
            #expect(shares.first == 0 && shares.last == 1 && shares == shares.sorted() && Set(shares).count == shares.count)
            #expect(before.isSubset(of: shares))
            before = Set(shares)
        }
        #expect(before.count <= FilmWorldGround.mostSamples + 1)
        #expect(ground.shares(leg: 1, of: way, from: 0.3, to: 0.31, spacing: way) == [0.3, 0.31])
        #expect(ground.shares(leg: 1, of: way, from: 0, to: 0, spacing: 1) == [0, 0])
    }

    @Test("Apple's lens stays Apple's: the wide view is asked for")
    func lens() {
        let lens = RoadTrip.film(seed: 2).lens
        #expect(lens.field == nil && lens.apple.field == nil)
        #expect(lens.seeing(30).focal == lens.apple.focal && lens.seeing(52).focal < lens.apple.focal)
        #expect(lens.seeing(52).apple.field == 52)
        #expect(lens.seeing(0).field == 1 && lens.seeing(500).field == 120)
    }

    /// The hidden map draws nothing at all here: with a ground of its own the film does not ask it.
    @Test("The film waits for its own ground, not for Apple's map, and only so long")
    func clock() {
        let flight = RoadTrip.film(seed: 2)
        func starts(_ readyAt: Double) -> (at: Double?, visits: Int) {
            var playback = FilmPlayback(flight), visits = 0
            for frame in 0..<(40 * 60) {
                let now = Double(frame) / 60
                _ = playback.frame(at: now, drawn: false, ownGround: now < readyAt ? .awaited : .shows)
                if playback.isVisiting { visits += 1 }
                if playback.time > 0 { return (now, visits) }
            }
            return (nil, visits)
        }
        let quick = starts(0), later = (quick.at ?? 0) + 2, slow = starts(later), never = starts(.infinity)
        #expect(quick.visits + slow.visits + never.visits == 0)
        #expect((1...11).contains(quick.at ?? 0) && (later...(later + 0.1)).contains(slow.at ?? 0), "\(quick) \(slow)")
        #expect((15...17).contains(never.at ?? 0), "\(never)")
    }

    @Test("While it shows, the camera is the film's own in every frame")
    func camera() {
        let flight = RoadTrip.film(seed: 2)
        var playback = FilmPlayback(flight), now = 0.0
        while !playback.isFinished, now < 200 {
            let frame = playback.frame(at: now, drawn: false, ownGround: .shows)
            #expect(playback.appleCamera == frame.camera && !playback.isVisiting)
            now += 1.0 / 60
        }
        #expect(playback.isFinished && now < flight.duration - flight.start + 5)
    }
}
