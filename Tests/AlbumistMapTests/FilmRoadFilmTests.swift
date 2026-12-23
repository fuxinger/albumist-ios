import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The film along roads: as calm and as long as straight over the hills, the light on its road and always in the picture.
@Suite("Trip film: the camera glides where the road winds")
struct FilmRoadFilmTests {
    static let straight = RoadTrip.film(roads: [])

    /// How unevenly the ground moves over the screen, per 60th of a second, where the film flies (points).
    static func roughest(_ flight: TripFlight) -> Double {
        let lens = flight.lens.apple, rate = 60.0
        var before: [(x: Double, y: Double)] = [], roughest = 0.0
        for frame in 0..<Int(flight.duration * rate) {
            let time = Double(frame) / rate
            guard !FilmEvenCameraTests.hidden(time, in: flight) else { before = []; continue }
            let now = FilmEvenCameraTests.steps(from: flight.camera(at: time), to: flight.camera(at: time + 1 / rate), lens: lens)
            if now.count == before.count { roughest = max(roughest, zip(now, before).map { hypot($0.x - $1.x, $0.y - $1.y) }.max() ?? 0) }
            before = now
        }
        return roughest
    }

    @Test("As calm as without roads, and at most a second longer or shorter", arguments: [(1, 0.10), (2, 0.18), (3, 0.24)])
    func calm(seed: UInt64, winding: Double) {
        let flight = RoadTrip.film(seed: seed, winding: winding)
        #expect(flight.route.legs.allSatisfy { $0.road != nil })
        #expect(abs(flight.duration - Self.straight.duration) < 1)
        #expect(Self.roughest(flight) < Self.roughest(Self.straight) + 0.15)
    }

    @Test("The light's tip runs on its road without a jump, always in the picture", arguments: [4, 5])
    func light(seed: UInt64) {
        let flight = RoadTrip.film(seed: seed), lens = flight.lens.apple
        for shot in flight.shots {
            guard case .flight(let one) = shot.shot, let ride = one.ride else { continue }
            var before: (x: Double, y: Double)?
            for time in stride(from: one.start, through: one.end, by: 1.0 / 60) {
                let frame = flight.frame(at: time)
                guard let leg = frame.lineTips.indices.last(where: { frame.lineTips[$0] > 0 && frame.lineTips[$0] < 1 }) else { continue }
                let scale = FilmRoute.Leg.scale(frame.camera, lens: lens), tip = flight.route.legs[leg].shown(along: frame.lineTips[leg], scale: scale)
                guard let at = lens.project(tip, height: frame.camera.aim, camera: frame.camera) else { Issue.record("behind the camera at \(time)"); continue }
                #expect(abs(at.x / lens.width - 0.5) < 0.42 && abs(at.y / lens.height - 0.5) < 0.42, "\(at) at \(time), softened by \(ride.soft)")
                if let before { #expect(hypot(at.x - before.x, at.y - before.y) < 14, "at \(time)") }
                before = at
            }
        }
    }

    @Test("Line, dot and landing meet at the photo: where the film lands lower the stop itself moves there")
    func landing() {
        let flight = RoadTrip.film(seed: 2)
        for index in [3, 5] {
            let photo = RoadTrip.stops[index].focusCoordinate
            #expect(GeoMath.distance(flight.stops[index].coordinate, photo) < 0.5)
            #expect(GeoMath.distance(flight.route.legs[index - 1].point(along: 1), photo) < 0.5)
        }
        #expect(flight.stops[1].coordinate == RoadTrip.stops[1].coordinate)
        #expect(flight.roadEnd(atStop: 3)?.leg == 2 && flight.roadEnd(atStop: 3)?.along == 1)
        #expect(flight.roadEnd(atStop: 0)?.leg == 0 && flight.roadEnd(atStop: 0)?.along == 0)
        #expect(flight.roadEnd(atStop: nil) == nil && Self.straight.roadEnd(atStop: 3) == nil)
    }

    @Test("A leg without a road runs straight between two along theirs, and the words tell the kilometres of each")
    func mixed() {
        var roads = InventedRoad.all(RoadTrip.stops.map(\.focusCoordinate), seed: 6)
        roads[2] = []
        let flight = RoadTrip.film(roads: roads)
        #expect(flight.route.legs.map(\.isStraight) == [false, false, true, false, false])
        for index in 0..<5 {
            let road = flight.route.legs[index].road, plain = Self.straight.legMeters(from: index)
            #expect(flight.legMeters(from: index) == road?.length ?? plain)
            #expect((flight.legMeters(from: index) > plain) == (road != nil))
        }
        #expect(abs(flight.duration - Self.straight.duration) < 1)
    }

    @Test("The closing titles count the kilometres the words in the flights tell, without a road those they had")
    func closingTitles() {
        let facts = FilmFacts(days: 9, places: 6, photos: 312, kilometers: 122), flight = RoadTrip.film(seed: 6)
        let told = (0..<5).map { flight.legMeters(from: $0) / 1_000 }.reduce(0, +)
        #expect(told > 122)
        #expect(flight.counted(facts).kilometers == Int(told.rounded()))
        #expect(Self.straight.counted(facts) == facts)
        #expect(flight.counted(FilmFacts(days: 9, places: 6, photos: 312)).kilometers == nil, "a film that tells none tells none")
    }

    @Test("While the film loads the hidden map sees each road whole, after the landings")
    func survey() throws {
        let flight = RoadTrip.film(seed: 7), views = flight.preloads[0].views, lens = flight.lens.apple
        for leg in flight.route.legs {
            let view = try #require(leg.surveyView(lens: flight.lens))
            #expect(views.contains(view))
            #expect(view.pitch <= FilmLens.maximumPitch(at: view.distance))
            for share in stride(from: 0.0, through: 1, by: 0.02) {
                let at = try #require(lens.project(leg.point(along: share), camera: view))
                #expect((0...lens.width).contains(at.x) && (0...lens.height).contains(at.y), "\(share)")
            }
        }
        #expect(Self.straight.route.legs.allSatisfy { $0.surveyView(lens: flight.lens) == nil })
        #expect(FilmRelief(Self.straight, shots: Self.straight.groundShots()).points.isEmpty)
    }
}
