import Foundation
import Testing
import AlbumistCore
import AlbumistMap
import AlbumistTestSupport
@testable import AlbumistVoyage

/// The earth under the photo, and the thread on it (A299).
@Suite("The earth under the photo")
struct VoyageGlobeTests {
    /// iPhone 18 Pro and iPhone SE.
    static let screens: [(size: SIMD2<Double>, sky: VoyageGlobe.Sky)] = [
        (SIMD2(402, 874), VoyageGlobe.Sky(top: 62, height: 874)), (SIMD2(375, 667), VoyageGlobe.Sky(top: 20, height: 667))
    ]
    static let places = [(41.9, 12.5), (64.1, -21.9), (-33.9, 151.2), (78.2, 15.6), (-54.8, -68.3), (0, 179.5), (35.0, 135.8), (19.4, -155.3)]
        .map { GeoCoordinate(latitude: $0.0, longitude: $0.1) }

    /// The app draws the earth with `EarthView`, the thread is laid with this: both put a place on the same spot.
    @Test(arguments: [0, 1]) func itStandsWhereTheAppDrawsIt(screen: Int) {
        let screen = Self.screens[screen]
        for shown in Self.places {
            let globe = VoyageGlobe(showing: shown, width: screen.size.x, sky: screen.sky)
            let view = EarthView(middle: globe.middle, radius: globe.radius, centre: EarthView.Point(x: globe.centre.x, y: globe.centre.y))
            for place in Self.places {
                let here = globe.sight(of: place), there = view.point(of: place), ball = globe.sight(on: VoyageGlobe.vector(place))
                #expect(abs(here.x - there.point.x) < 1e-6 && abs(here.y - there.point.y) < 1e-6 && abs(here.front - there.front) < 1e-9)
                #expect(here == ball)
            }
        }
    }

    @Test(arguments: [0, 1]) func theNewestTripIsInSightOverTheWords(screen: Int) {
        let screen = Self.screens[screen]
        for place in Self.places {
            let sight = VoyageGlobe(showing: place, width: screen.size.x, sky: screen.sky).sight(of: place)
            #expect(sight.front > 0.3 && sight.x > 40 && sight.x < screen.size.x - 40, "\(place)")
            #expect(sight.y > screen.sky.rim + 20 && sight.y < screen.sky.foot + 20, "\(place) at \(sight.y)")
        }
    }

    /// Fuchs, 2 January 2027: „das Durcheinander des Fadens auf der Welt“. It is one quiet piece: out of the distance, over the trip before, to this one.
    @Test func oneThreadComesFromTheTripBeforeToThisOne() throws {
        let screen = Self.screens[0]
        for number in 1..<Self.places.count {
            let web = VoyageWeb(through: Self.places, at: number), here = VoyageGlobe.vector(Self.places[number]), end = try #require(web.comes.last)
            #expect(web.here == here && VoyageGlobe.angle(end.place, here) < 1e-6 && end.alpha == 1, "trip \(number)")
            #expect(web.goes.isEmpty == (number == Self.places.count - 1), "trip \(number) goes on to \(web.goes.count) points")
            // Tied to the trip before it, and its other end is lost in the distance.
            let before = VoyageGlobe.vector(Self.places[number - 1]), older = web.isTurned ? web.goes : web.comes
            let near = older.map { VoyageGlobe.angle($0.place, before) }.min() ?? 9
            #expect(near < 1e-6 && (web.comes.first?.alpha ?? 1) < 0.01 && (web.goes.last?.alpha ?? 0) < 0.01, "trip \(number)")
            let thread = web.comes + web.goes.dropFirst(), steps = zip(thread, thread.dropFirst()).map { VoyageGlobe.unit($1.place - $0.place) }
            #expect(zip(steps, steps.dropFirst()).allSatisfy { ($0 * $1).sum() > 0.985 }, "trip \(number): a corner")
            // Less than half a turn in all: so it cannot cross itself.
            let turned = zip(steps, steps.dropFirst()).enumerated().reduce(0.0) { sum, pair in
                let up = thread[pair.offset + 1].place, sense = (VoyageGlobe.cross(pair.element.0, pair.element.1) * up).sum()
                return sum + asin(min(max(sense, -1), 1))
            }
            #expect(abs(turned) < 2.6, "trip \(number) turns by \(turned)")
            let way = VoyageGlobe(showing: Self.places[number], width: screen.size.x, sky: screen.sky).way(of: web.comes).points
            #expect(zip(way, way.dropFirst()).allSatisfy { hypot($0.x - $1.x, $0.y - $1.y) < 14 })
        }
    }

    /// The silk from New York to Japan hangs in the air over the rim of the earth. Seen along its line its way down behind it is lost in the haze, else it
    /// were a needle; seen from its side one sees it come down.
    @Test func aBowOverTheRimIsNoNeedle() throws {
        let trips = [(40.7, -74.0), (35.5, 138.8)].map { GeoCoordinate(latitude: $0.0, longitude: $0.1) }, sky = Self.screens[0].sky
        let globe = VoyageGlobe(showing: trips[1], width: 402, sky: sky), thread = VoyageWeb(through: trips, at: 1).comes
        func way(down globe: VoyageGlobe) -> Double {
            let points = globe.way(of: thread).points, top = points.indices.min { points[$0].y < points[$1].y } ?? 0
            return points[..<top].map(\.alpha).max() ?? 0
        }
        #expect(way(down: globe) > 0.4, "from its side: \(way(down: globe))")
        // Turned under it step by step it comes and goes softly.
        var last = way(down: globe), least = last
        for west in stride(from: 0.0, through: 14, by: 0.25) {
            let now = way(down: globe.seen(east: -west))
            #expect(abs(now - last) < 0.12, "\(west) degrees: from \(last) to \(now)")
            (last, least) = (now, min(least, now))
        }
        #expect(least < 0.05, "from its end: \(least)")
    }

    /// Fuchs 31.12.2026: the thread must not look untidy. One region is one small light, the last ones shine most; the thread stays one.
    @Test func itStaysInOrderWithManyTrips() {
        let rome = GeoCoordinate(latitude: 41.9, longitude: 12.5), tivoli = GeoCoordinate(latitude: 41.96, longitude: 12.8)
        let kyoto = GeoCoordinate(latitude: 35, longitude: 135.8)
        #expect(VoyageWeb(through: [rome, tivoli, kyoto]).stops.count == 2)
        // Two trips to one region one after the other: the thread comes from the region before.
        let home = VoyageWeb(through: [kyoto, tivoli, rome])
        #expect(home.comes.contains { VoyageGlobe.angle($0.place, VoyageGlobe.vector(kyoto)) < 1e-6 })
        let many = VoyageWeb(through: (0..<200).map { GeoCoordinate(latitude: Double($0 * 37 % 110) - 50, longitude: Double($0 * 53 % 340) - 170) })
        #expect(many.comes.count < 1_000 && many.goes.isEmpty && many.stops.count > 100)
        let lights = many.stops.map(\.light)
        #expect(lights.allSatisfy { $0 >= 0.3 && $0 <= 1 } && lights[0] > 0.7 && lights[0] > lights[20] && lights[60] < 0.4)
        // Seen from over the newest one only those on this side of the earth shine.
        let globe = VoyageGlobe(showing: rome, width: 402, sky: Self.screens[0].sky), seen = globe.lights(of: many)
        #expect(seen.count < many.stops.count && seen.allSatisfy { $0.sight.front > 0.05 })
    }

    /// Under the finger the ground goes along, however far it turns, also over the date line.
    @Test func itTurnsWithTheFinger() {
        let sky = Self.screens[0].sky
        for place in Self.places.prefix(3) {
            let globe = VoyageGlobe(showing: place, width: 402, sky: sky), before = globe.sight(of: place)
            let after = globe.seen(east: -globe.degrees(for: 60)).sight(of: place)
            #expect(after.x > before.x + 25 && after.x < before.x + 75, "\(place): \(after.x - before.x)")
            let far = globe.seen(east: 500 * globe.degrees(for: 37))
            #expect(abs(far.middle.longitude) <= 180 && far.middle.latitude == globe.middle.latitude && far.radius == globe.radius)
            let round = globe.seen(east: 360).sight(of: place)
            #expect(hypot(round.x - before.x, round.y - before.y) < 1e-6)
        }
        let globe = VoyageGlobe(showing: Self.places[0], width: 402, sky: sky), place = Self.places[1]
        #expect(abs(globe.seen(from: 86).sight(of: place).y - globe.sight(of: place).y + 86) < 1e-9)
    }

    /// It turns from the newest trip to the one whose photo is pulled up, the short way round.
    @Test func itTurnsToAnotherTrip() {
        let sky = Self.screens[0].sky, from = VoyageGlobe(showing: Self.places[0], width: 402, sky: sky)
        for place in Self.places {
            let other = VoyageGlobe(showing: place, width: 402, sky: sky), there = from.turned(to: other, 1).sight(of: place), aim = other.sight(of: place)
            #expect(hypot(there.x - aim.x, there.y - aim.y) < 1e-6 && from.turned(to: other, 0) == from, "\(place)")
            let ways = (0...50).map { from.turned(to: other, Double($0) / 50).middle.longitude }
            #expect(zip(ways, ways.dropFirst()).allSatisfy { abs(remainder($0 - $1, 360)) <= 180.0 / 50 + 1e-6 })
        }
    }

    /// Pulled up half way the photo's place is there, wherever it stood before: the thread comes straight down to it (before, it left the screen at its
    /// side, for Japan was still behind the earth).
    @Test func halfPulledUpThePlaceIsInSight() {
        for screen in Self.screens {
            let globes = Self.places.map { VoyageGlobe(showing: $0, width: screen.size.x, sky: screen.sky) }
            for (place, aim) in zip(Self.places, globes) {
                let end = aim.sight(of: place)
                for from in globes {
                    let low = aim.risen(from: from, 0, away: -16), high = aim.risen(from: from, 1, away: -16), there = high.sight(of: place)
                    #expect(low == from.seen(east: -16).wider(VoyageGlobe.near(0)))
                    #expect(hypot(there.x - end.x, there.y - end.y) < 1e-6 && high.radius == aim.radius)
                    for share in [0.5, 0.6, 0.8] {
                        let sight = aim.risen(from: from, share, away: -16).sight(of: place)
                        #expect(sight.front > 0.2 && sight.x > 10 && sight.x < screen.size.x - 10, "\(place) at \(share): \(sight), \(end)")
                    }
                }
            }
        }
    }

    /// Turned, the silk keeps its fibres: each point of it is the same one, so it does not glitter.
    @Test func turnedItIsTheSameSilk() {
        let globe = VoyageGlobe(showing: Self.places[0], width: 402, sky: Self.screens[0].sky), thread = VoyageWeb(through: Self.places, at: 2).comes
        let one = globe.way(of: thread).points, other = globe.seen(east: 40).way(of: thread).points
        #expect(one.count == other.count && zip(one, other).allSatisfy { $0.turn == $1.turn })
        #expect(one.contains { $0.alpha == 0 } && one.contains { $0.alpha == 1 }, "part of it lies behind the earth")
        #expect(zip(one, one.dropFirst()).allSatisfy { $0.turn < $1.turn })
    }

    @Test func fewOrNoTripsAreNoFault() {
        let rome = GeoCoordinate(latitude: 41.9, longitude: 12.5), none = VoyageWeb(through: [])
        #expect(none.comes.isEmpty && none.goes.isEmpty && none.here == nil && none.stops.isEmpty)
        // The first trip of all: the thread comes out of the distance.
        for places in [[rome], [rome, rome], [nil, rome, nil]] {
            let web = VoyageWeb(through: places)
            #expect(web.here == VoyageGlobe.vector(rome) && web.comes.count > 20 && web.goes.isEmpty && web.stops.count == 1)
            #expect((web.comes.first?.alpha ?? 1) < 0.01 && web.comes.last?.alpha == 1)
        }
        #expect(VoyageWeb(through: [GeoCoordinate(latitude: .nan, longitude: 0), rome]).stops.count == 1)
        // Nobody knows where this one was: it has no thread there, and no other place stands in for it.
        let unknown = VoyageWeb(through: [rome, nil], at: 1)
        #expect(unknown.here == nil && unknown.comes.isEmpty && unknown.stops.count == 1 && VoyageWeb(through: [rome], at: -1).here == nil)
        // Opposite each other no way is the shortest: it comes out of the distance instead. At a pole there is no west.
        let far = VoyageWeb(through: [GeoCoordinate(latitude: 10, longitude: 10), GeoCoordinate(latitude: -10, longitude: -170)])
        let pole = VoyageWeb(through: [GeoCoordinate(latitude: 90, longitude: 0)])
        #expect(far.comes.count > 20 && (pole.comes + far.comes).allSatisfy { point in
            abs((point.place * point.place).sum() - 1) < 1e-6 && point.along.isFinite
        })
        #expect(VoyageGlobe(showing: nil, width: 402, sky: Self.screens[0].sky).middle.latitude > 0)
    }

    /// Under the finger lies the place one thinks it does, and it can be laid there.
    @Test func aPlaceIsFoundWhereItLies() throws {
        let globe = VoyageGlobe(showing: Self.places[0], width: 402, sky: Self.screens[0].sky)
        for (x, y) in [(200.0, 300.0), (40, 420), (360, 380), (201, 160)] {
            let spot = SIMD2(x, y), place = try #require(globe.place(at: spot)), sight = globe.sight(on: place)
            #expect(hypot(sight.x - x, sight.y - y) < 1e-6 && sight.front > 0)
            let other = SIMD2(x * 0.9 + 20, y + 15), middle = try #require(globe.middle(with: place, at: other))
            let moved = VoyageGlobe(middle: middle, radius: globe.radius, centre: globe.centre).sight(on: place)
            #expect(hypot(moved.x - other.x, moved.y - other.y) < 1e-6, "\(spot) to \(other): \(moved)")
        }
        #expect(globe.place(at: SIMD2(200, 20)) == nil && globe.middle(with: SIMD3(0, 0, 1), at: SIMD2(200, 20)) == nil)
    }
}

/// The page with the photo and the one with the earth.
struct VoyageRiseTests {
    @Test func thePageRestsAtThePhotoOrAtTheEarth() {
        func rest(_ aim: Double, from: Double) -> Double { VoyageRise.rest(at: aim, from: from, height: 874) }
        #expect(rest(120, from: 0) == 0 && rest(200, from: 0) == 874 && rest(-40, from: 0) == 0)
        #expect(rest(1_400, from: 0) == 874, "a strong pull does not run past the earth")
        #expect(rest(700, from: 874) == 0 && rest(800, from: 874) == 874 && rest(1_100, from: 874) == 1_100)
        #expect(rest(300, from: 1_200) == 874 && rest(1_000, from: 1_200) == 1_000)
        #expect(VoyageRise.rest(at: 30, from: 0, height: 0) == 30)
        let rise = VoyageRise(height: 874, way: 874)
        #expect(rise.share == 1 && rise.onEarth(320) == 320 && VoyageRise(height: 874, way: 900).onEarth(320) == 294)
    }

    /// On the small iPhone its blue edge ran through the button under the photo (Mac pictures of 2 January 2027).
    @Test func underThePhotoTheEarthStandsBehindNoButton() {
        // SE, 13 mini, 17e, 18 Pro, 18 Pro Max, and the SE with everything shown larger: size, where the clock's row ends, the bar at the foot.
        for (size, clock, bar) in [(CGSize(width: 375, height: 667), 20.0, 0.0), (CGSize(width: 375, height: 812), 50, 34),
                                   (CGSize(width: 390, height: 844), 47, 34), (CGSize(width: 402, height: 874), 62, 34),
                                   (CGSize(width: 440, height: 956), 62, 34), (CGSize(width: 320, height: 568), 20, 0)] {
            let plan = VoyagePlan(VoyageScreen(size: size, top: clock + 54, foot: bar), letters: 90), sky = VoyageGlobe.Sky(top: clock, height: size.height)
            let rim = VoyageRise(height: size.height, rim: sky.rim).onEarth(sky.rim)
            #expect(abs(rim - (size.height - 22)) < 1e-9 && rim > plan.end + 12, "\(size): the earth at \(rim), the button down to \(plan.end)")
        }
    }
}

/// The line one searches on (A299): it hangs, tightens and swings out without a jump.
struct VoyageLineTests {
    @Test func itTightensAndSwingsOut() {
        var last = VoyageLine.tightening(0), most = 0.0, over = 0.0
        #expect(last == 1)
        for step in 1...300 {
            let now = VoyageLine.tightening(Double(step) / 240)
            most = max(most, abs(now - last))
            over = min(over, now)
            last = now
        }
        // Never faster than it is pulled, and it swings a few points over the line.
        #expect(most < 1.1 * .pi / 2 / VoyageLine.pull / 240 && last == 0, "\(most)")
        #expect(over * VoyageLine.depth < -2 && over * VoyageLine.depth > -8, "\(over)")
        #expect(abs(VoyageLine.tightening(VoyageLine.tightAfter - 0.001)) < 0.001)
    }

    @Test func itSinksAgain() {
        let row = (0...200).map { VoyageLine.loosening(Double($0) / 240) }
        #expect(row[0] == 0 && row[200] == 1 && zip(row, row.dropFirst()).allSatisfy { $0 <= $1 && $1 - $0 < 0.02 })
    }

    @Test(arguments: [402.0, 375, 440]) func itGoesFromEdgeToEdge(width: Double) {
        let line = VoyageLine(width: width, line: 14), tight = line.way(hanging: 0).points, loose = line.way(hanging: 1).points
        #expect(tight.count == loose.count && tight.allSatisfy { abs($0.y - 14) < 1e-9 })
        #expect((tight.first?.x ?? 0) < 0 && (tight.last?.x ?? 0) > width && zip(tight, tight.dropFirst()).allSatisfy { $0.x < $1.x })
        let lowest = loose.map(\.y).max() ?? 0
        let highest = loose.map(\.y).min() ?? 0, turned = zip(tight, loose).map { abs($0.turn - $1.turn) }.max() ?? 0
        #expect(abs(lowest - 14 - 0.93 * VoyageLine.depth) < 1, "it hangs down to \(lowest)")
        #expect(highest > 13, "its highest point is \(highest)")
        // Its fibres stay where they are on it, and it hangs to both edges.
        #expect(turned < 0.02, "its fibres turn by \(turned)")
        #expect([loose[0], loose[loose.count - 1]].allSatisfy { abs($0.y - 14) < 1 })
    }

    @Test func theLightRunsAlongIt() {
        let line = VoyageLine(width: 402, line: 14), still = line.light(nil), places = stride(from: 0, through: 1, by: 0.1).map { line.light($0).place.x }
        #expect(still.place.y == 14 && zip(places, places.dropFirst()).allSatisfy { $0 <= $1 } && places[10] > 360 && line.light(0.4).lamp > still.lamp)
    }

    /// A light runs along it when it is pulled tight, when something was found, and now and then while it hangs: it comes and goes without a jump.
    @Test func somethingFoundSendsALightAlongIt() {
        #expect(VoyageLine.glow(tight: nil).runs.isEmpty && VoyageLine.glow(tight: VoyageLine.tightAfter).runs.isEmpty)
        #expect(VoyageLine.glow(tight: 1).much > VoyageLine.glow(tight: nil).much)
        for long in [VoyageLine.finds, VoyageBreath.runs] {
            let runs = (0...400).map { step -> SilkGlow.Run? in
                let now = Double(step) / 400 * long * 1.01
                return (long == VoyageLine.finds ? VoyageLine.glow(tight: 1, found: now) : VoyageLine.glow(tight: nil, rests: now)).runs.first
            }
            let strengths = runs.map { $0?.strength ?? 0 }, places = runs.compactMap { $0?.at }
            #expect(strengths[0] == 0 && strengths[400] == 0 && (strengths.max() ?? 0) > 0.75)
            #expect(zip(strengths, strengths.dropFirst()).allSatisfy { abs($0 - $1) < 0.05 } && zip(places, places.dropFirst()).allSatisfy { $0 < $1 })
        }
    }
}

private extension VoyageGlobe {
    func sight(of place: GeoCoordinate) -> Sight { sight(on: Self.vector(place)) }
}
