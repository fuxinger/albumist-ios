import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The way by car between two places (`FilmRoad`), what the app asks for (`FilmRoadAsk`) and the leg along it (`FilmRoute`).
@Suite("Trip film: the light follows the road")
struct FilmRoadTests {
    static let from = GeoCoordinate(latitude: 43.09, longitude: 11.78), to = GeoCoordinate(latitude: 43.32, longitude: 11.33)

    static func road(seed: UInt64 = 3) throws -> FilmRoad {
        try #require(FilmRoad(InventedRoad.between(from, to, seed: seed), from: from, to: to))
    }

    @Test("It begins and ends right at the places, runs through each point of Apple's road, and its points lie evenly")
    func alongTheRoad() throws {
        let given = InventedRoad.between(Self.from, Self.to, seed: 3), road = try Self.road()
        #expect(GeoMath.distance(road.point(0), Self.from) < 0.5)
        #expect(GeoMath.distance(road.point(1), Self.to) < 0.5)
        let count = 4_000, points = (0...count).map { road.point(Double($0) / Double(count)) }
        let steps = zip(points, points.dropFirst()).map { GeoMath.distance($0, $1) }, even = road.length / Double(count)
        #expect(steps.allSatisfy { $0 < even * 1.01 }, "nowhere faster than the way is long")
        #expect(steps.reduce(0, +) > road.length * 0.98)
        for place in given.enumerated().filter({ $0.offset % 37 == 0 }).map(\.element) {
            #expect(GeoMath.distance(road.point(road.nearest(to: place)), place) < FilmRoad.spacing)
        }
    }

    @Test("Softened, each point is the middle of the road around it; at the ends it stays at the places")
    func softened() throws {
        let road = try Self.road()
        for soft in [200.0, 1_500, 9_000] {
            #expect(GeoMath.distance(road.point(0, soft: soft), Self.from) < 0.5)
            #expect(GeoMath.distance(road.point(1, soft: soft), Self.to) < 0.5)
            for share in [0.03, 0.2, 0.5, 0.77, 0.98] {
                // Weighed towards the middle; less far where an end is near, never past it.
                let near = min(min(share, 1 - share) * road.length / (2 * soft), 1), reach = soft * near * (2 - near), pieces = 2_000
                var latitude = 0.0, longitude = 0.0, weights = 0.0
                for piece in 0..<pieces {
                    let off = (Double(piece) + 0.5) / Double(pieces) * 2 - 1, weight = 1 - abs(off)
                    let place = road.point(share + off * reach / road.length)
                    latitude += place.latitude * weight
                    longitude += place.longitude * weight
                    weights += weight
                }
                let middle = GeoCoordinate(latitude: latitude / weights, longitude: longitude / weights)
                #expect(GeoMath.distance(road.point(share, soft: soft), middle) < 1.5, "soft \(soft) at \(share)")
            }
        }
    }

    @Test("A way that is none between the two places is left out: the line stays straight")
    func implausible() {
        let good = InventedRoad.between(Self.from, Self.to, seed: 3)
        #expect(FilmRoad(good, from: Self.from, to: Self.to) != nil)
        #expect(FilmRoad([], from: Self.from, to: Self.to) == nil)
        #expect(FilmRoad([Self.from], from: Self.from, to: Self.to) == nil)
        #expect(FilmRoad(Array(good.prefix(good.count / 2)), from: Self.from, to: Self.to) == nil, "ends on half the way")
        #expect(FilmRoad(Array(good.reversed()), from: Self.from, to: Self.to) == nil, "the other way round")
        let far = GeoCoordinate(latitude: 44.6, longitude: 11.5)
        #expect(FilmRoad([Self.from, far, Self.to], from: Self.from, to: Self.to) == nil, "nobody drives that far round")
        #expect(FilmRoad([Self.from, far, Self.to], from: Self.from, to: Self.to, past: [far]) != nil, "unless the trip went there")
        #expect(FilmRoad([Self.from, GeoCoordinate(latitude: .nan, longitude: 11), Self.to], from: Self.from, to: Self.to) == nil)
        let near = GeoCoordinate(latitude: 43.0925, longitude: 11.785)
        #expect(FilmRoad([Self.from, near], from: Self.from, to: near) == nil, "round the corner")
    }

    @Test("Over the date line it runs on without a jump")
    func dateLine() throws {
        let from = GeoCoordinate(latitude: -16.80, longitude: 179.90), to = GeoCoordinate(latitude: -16.85, longitude: -179.92)
        let way = InventedRoad.between(from, to, seed: 8), road = try #require(FilmRoad(way, from: from, to: to))
        for soft in [0.0, 2_000] {
            let line = (0...200).map { road.line(Double($0) / 200, soft: soft).longitude }
            #expect(zip(line, line.dropFirst()).allSatisfy { abs($0 - $1) < 0.01 })
            #expect(line[200] > 180)
        }
        let leg = FilmRoute([from, to], roads: [way]).legs[0]
        #expect(leg.road != nil)
        #expect((0...100).allSatisfy { (-180...180).contains(leg.point(along: Double($0) / 100).longitude) })
    }

    @Test("The leg's line lies on the road; its places come in the trip's order; the words tell the road's kilometres")
    func leg() throws {
        let way = InventedRoad.between(Self.from, Self.to, seed: 4), via = [way[way.count / 3], way[way.count * 2 / 3]]
        let straight = FilmRoute([Self.from, Self.to], vias: [via]).legs[0], leg = FilmRoute([Self.from, Self.to], vias: [via], roads: [way]).legs[0]
        let road = try #require(leg.road)
        #expect(!leg.isStraight)
        #expect(leg.way == road.length && leg.length == road.length)
        #expect(leg.way > straight.way, "a road is longer than the straight way")
        #expect(leg.viaShares.count == 2 && leg.viaShares[0] < leg.viaShares[1])
        for (place, share) in zip(via, leg.viaShares) { #expect(GeoMath.distance(leg.point(along: share), place) < FilmRoad.spacing) }
        for share in stride(from: 0.0, through: 1, by: 0.01) { #expect(GeoMath.distance(leg.point(along: share), road.point(share)) < 0.01) }
        #expect(leg.points.count <= FilmRoute.mostPoints && leg.drawnShares.last == 1)
        #expect(FilmRoute([Self.from, Self.to], vias: [via], roads: [[]]).legs[0] == straight)
    }

    @Test("Close by the line shows every bend, from high up only the great ones, and the points it is drawn at stay as the camera comes nearer")
    func drawn() throws {
        let leg = FilmRoute([Self.from, Self.to], roads: [InventedRoad.between(Self.from, Self.to, seed: 5)]).legs[0], lens = AppleMap.pro.apple
        func camera(_ distance: Double) -> FilmCamera { FilmCamera(center: leg.point(along: 0.4), distance: distance, pitch: 30, heading: 320) }
        for distance in [2_000.0, 9_000, 40_000, 120_000] {
            let camera = camera(distance), scale = FilmRoute.Leg.scale(camera, lens: lens)
            let shares = leg.roadShares(from: 0, to: 1, camera: camera, lens: lens)
            #expect(shares.count < 1_100, "\(shares.count) points at \(distance)")
            #expect(zip(shares, shares.dropFirst()).allSatisfy { $0 < $1 } && shares.first == 0 && shares.last == 1)
            for (a, b) in zip(shares, shares.dropFirst()) where (b - a) * leg.length > FilmRoute.Leg.drawnPoints * scale * 1.01 {
                // Where it leaves out some, nothing of them shows.
                for part in 1..<20 {
                    let place = leg.shown(along: a + (b - a) * Double(part) / 20, scale: scale)
                    guard let at = lens.project(place, camera: camera) else { continue }
                    #expect(!(0...lens.width).contains(at.x) || !(0...lens.height).contains(at.y))
                }
            }
        }
        let near = camera(7_000), nearer = Set(leg.roadShares(from: 0, to: 1, camera: near, lens: lens))
        let stay = leg.roadShares(from: 0, to: 1, camera: camera(12_000), lens: lens).filter { share in
            lens.project(leg.point(along: share), camera: near).map { (0...lens.width).contains($0.x) && (0...lens.height).contains($0.y) } ?? false
        }
        #expect(stay.count > 20 && nearer.isSuperset(of: stay))
    }

    @Test("Asks for each way the trip drove, through what it saw on the way, and never for a flight or round the corner")
    func asks() {
        func stop(_ latitude: Double, _ longitude: Double) -> TripFlight.Stop {
            TripFlight.Stop(coordinate: GeoCoordinate(latitude: latitude, longitude: longitude), height: 0)
        }
        let stops = [stop(43.0, 11.0), stop(43.4, 11.2), stop(43.402, 11.203), stop(60.2, 24.9), stop(60.6, 25.4)]
        let on = [(43.1, 11.1), (43.101, 11.1), (43.3, 11.1)].map { GeoCoordinate(latitude: $0.0, longitude: $0.1) }
        let asks = FilmRoadAsk.all(FilmLandings(stops), seen: [on], homes: [])
        #expect(asks.map(\.leg) == [0, 0, 0, 3])
        #expect(asks.prefix(3).map(\.to) == [on[0], on[2], stops[1].coordinate])
        #expect(asks[0].from == stops[0].coordinate)
        let many = (0..<40).map { stop(40 + Double($0) * 0.1, 10) }
        let passed = many.dropLast().map { [GeoCoordinate(latitude: $0.coordinate.latitude + 0.05, longitude: 10.01)] }
        #expect(FilmRoadAsk.all(FilmLandings(many), seen: passed, homes: []).count == FilmRoadAsk.most)
        #expect(FilmRoadAsk.all(FilmLandings([]), homes: []).isEmpty && FilmRoadAsk.all(FilmLandings([stops[0]]), homes: []).isEmpty)
    }

    /// Apple never learns where a home is (docs/PRIVACY.md; Fuchs' order for package 4, 23.12.2026): a drive that begins or ends at home
    /// or near it is not asked for, a drive that passes it is asked for without what it saw there. The same for the home of the trip's
    /// time and for today's (Z469: only the first was looked at), and nothing is asked where one of them is not known. A home is only
    /// known rounded (`MapHome`), so for homes all over the world, wherever they lie in their square.
    @Test("No question begins or ends at a home or near it, neither the one of the trip's time nor today's")
    func homesStayHome() {
        var random = SplitMix64(seed: 23), asked = 0, near = 0
        func number(_ from: Double, _ to: Double) -> Double { from + (to - from) * random.nextUnit() }
        for round in 0..<400 {
            let home = GeoCoordinate(latitude: number(-60, 68), longitude: number(-179, 179))
            let rounded = MapHome.rounded(home), plane = AzimuthalEquidistantProjection(center: home)
            func place(_ from: Double, _ to: Double) -> GeoCoordinate {
                let away = number(from, to), angle = number(0, 2 * .pi)
                return plane.unproject(x: away * cos(angle), y: away * sin(angle))
            }
            // Out and back: from home, over two places, home again; and past the front door on the way.
            let door = place(0, MapHome.maximumRoundingMeters), far = [place(60_000, 90_000), place(60_000, 90_000)]
            let stops = (round.isMultiple(of: 2) ? [door] + far + [home] : far + [place(60_000, 90_000)]).map { TripFlight.Stop(coordinate: $0, height: 0) }
            let landings = FilmLandings(stops), seen = stops.dropLast().map { _ in [place(20_000, 40_000), home, door, place(20_000, 40_000)] }
            // The other home, before the move or after it, far away: it alone keeps nothing back here.
            let other = MapHome.rounded(place(300_000, 900_000)), homes = round % 4 < 2 ? [rounded, other] : [other, rounded]
            #expect(FilmRoadAsk.all(landings, seen: seen, homes: [other]).contains { $0.from == home || $0.to == home || $0.from == door || $0.to == door })
            #expect(FilmRoadAsk.all(landings, seen: seen, homes: nil).isEmpty)
            let asks = FilmRoadAsk.all(landings, seen: seen, homes: homes)
            for ask in asks {
                for end in [ask.from, ask.to] { #expect(GeoMath.distance(end, home) > MapHome.maximumRoundingMeters, "round \(round)") }
            }
            asked += asks.count
            near += stops.count { GeoMath.distance($0.coordinate, home) <= MapHome.maximumRoundingMeters }
        }
        #expect(asked > 400 && near == 400, "\(asked) questions, \(near) stops at home")
    }

    @Test("Several ways become one, without the way to a photo beside the road and back; one missing, the leg runs straight")
    func joined() {
        func place(_ latitude: Double, _ longitude: Double) -> GeoCoordinate { GeoCoordinate(latitude: latitude, longitude: longitude) }
        let a = place(43.0, 11.0), b = place(43.1, 11.1), aside = place(43.1, 11.13), c = place(43.2, 11.2)
        #expect(FilmRoadAsk.joined([[a, b, aside], [aside, b, c]]) == [a, b, c])
        #expect(FilmRoadAsk.joined([[a, b], [b, c]]) == [a, b, c])
        #expect(FilmRoadAsk.joined([]).isEmpty)
        let asks = [FilmRoadAsk(leg: 0, from: a, to: aside), FilmRoadAsk(leg: 0, from: aside, to: c), FilmRoadAsk(leg: 2, from: c, to: a)]
        let whole = FilmRoadAsk.roads([asks[0]: [a, b, aside], asks[1]: [aside, b, c], asks[2]: [c, a]], to: asks)
        #expect(whole == [[a, b, c], [], [c, a]])
        #expect(FilmRoadAsk.roads([asks[0]: [a, b, aside], asks[2]: [c, a]], to: asks) == [[], [], [c, a]])
    }
}
