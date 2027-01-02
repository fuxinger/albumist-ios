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

    @Test func theThreadLeadsThroughTheLastTripsToTheNewest() throws {
        let screen = Self.screens[0], newest = Self.places[0], places = Array(Self.places.dropLast(2)) + [newest]
        let globe = VoyageGlobe(showing: newest, width: screen.size.x, sky: screen.sky), spot = globe.sight(of: newest)
        let web = VoyageWeb(through: places), ways = web.thread.map { globe.way(of: $0).points }, last = Array(places.suffix(VoyageWeb.ways + 1))
        let end = try #require(ways.last?.last)
        #expect(ways.count == VoyageWeb.ways && hypot(end.x - spot.x, end.y - spot.y) < 0.01)
        // From each of the last places to the next one, tied to both, without a jump and without a corner.
        for (number, way) in ways.enumerated() {
            let (from, until) = (globe.sight(of: last[number]), globe.sight(of: last[number + 1])), first = way[0], foot = way[way.count - 1]
            #expect(hypot(first.x - from.x, first.y - from.y) < 0.01 && hypot(foot.x - until.x, foot.y - until.y) < 0.01, "way \(number)")
            #expect(zip(way, way.dropFirst()).allSatisfy { hypot($0.x - $1.x, $0.y - $1.y) < 14 })
            #expect(way.allSatisfy { hypot($0.x - globe.centre.x, $0.y - globe.centre.y) < globe.radius * 1.12 })
        }
        for thread in web.thread {
            let steps = zip(thread, thread.dropFirst()).map { VoyageGlobe.unit($1.place - $0.place) }
            #expect(zip(steps, steps.dropFirst()).allSatisfy { ($0 * $1).sum() > 0.9 }, "a quiet bow")
            // Never a loop: it stays by the shortest way, a fifth of it beside it at most.
            let (from, until) = (thread[0].place, thread[thread.count - 1].place), wide = VoyageGlobe.angle(from, until)
            let across = VoyageGlobe.unit(VoyageGlobe.cross(from, until))
            #expect(thread.allSatisfy { abs(($0.place * across).sum()) < 0.2 * wide + 1e-6 })
        }
    }

    /// Fuchs 31.12.2026: the thread must not look untidy. One region is one stop, and only the last trips hang on the thread.
    @Test func itStaysInOrderWithManyTrips() {
        let rome = GeoCoordinate(latitude: 41.9, longitude: 12.5), tivoli = GeoCoordinate(latitude: 41.96, longitude: 12.8)
        let kyoto = GeoCoordinate(latitude: 35, longitude: 135.8)
        #expect(VoyageWeb(through: [rome, tivoli, kyoto]).stops.count == 2)
        let many = VoyageWeb(through: (0..<200).map { GeoCoordinate(latitude: Double($0 * 37 % 110) - 50, longitude: Double($0 * 53 % 340) - 170) })
        #expect(many.thread.count == VoyageWeb.ways && many.stops.count > 100 && many.thread.reduce(0) { $0 + $1.count } < 2_000)
        // There and back lie side by side, not on each other.
        let ways = VoyageWeb(through: [rome, kyoto, tivoli]).thread, middle = ways[0][ways[0].count / 2].place
        #expect(ways.count == 2 && ways[1].allSatisfy { VoyageGlobe.angle($0.place, middle) > 0.08 })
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
                    #expect(aim.risen(from: from, 0, away: -16) == from.seen(east: -16) && aim.risen(from: from, 1, away: -16).sight(of: place).front > 0.3)
                    for share in [0.5, 0.6, 0.8] {
                        let sight = aim.risen(from: from, share, away: -16).sight(of: place)
                        #expect(sight.front > 0.2 && abs(sight.x - end.x) < 0.3 * screen.size.x, "\(place) at \(share): \(sight), \(end)")
                    }
                }
            }
        }
    }

    /// Turned, the silk keeps its fibres: each point of it is the same one, so it does not glitter.
    @Test func turnedItIsTheSameSilk() {
        let globe = VoyageGlobe(showing: Self.places[0], width: 402, sky: Self.screens[0].sky), thread = VoyageWeb(through: Self.places).thread[0]
        let one = globe.way(of: thread).points, other = globe.seen(east: 40).way(of: thread).points
        #expect(one.count == other.count && zip(one, other).allSatisfy { $0.turn == $1.turn })
        #expect(one.contains { $0.alpha == 0 } && one.contains { $0.alpha == 1 }, "part of it lies behind the earth")
        #expect(zip(one, one.dropFirst()).allSatisfy { $0.turn < $1.turn })
    }

    @Test func fewOrNoTripsAreNoFault() {
        let rome = GeoCoordinate(latitude: 41.9, longitude: 12.5)
        #expect(VoyageWeb(through: []).thread.isEmpty && VoyageWeb(through: [rome]).thread.isEmpty && VoyageWeb(through: [rome, rome]).thread.isEmpty)
        #expect(VoyageWeb(through: [rome]).stops.count == 1)
        #expect(VoyageWeb(through: [GeoCoordinate(latitude: .nan, longitude: 0), rome]).stops.count == 1)
        // Opposite each other: no way is the shortest, so none is drawn.
        #expect(VoyageWeb(through: [GeoCoordinate(latitude: 10, longitude: 10), GeoCoordinate(latitude: -10, longitude: -170)]).thread.isEmpty)
        #expect(VoyageGlobe(showing: nil, width: 402, sky: Self.screens[0].sky).middle.latitude > 0)
    }
}

/// The page is pulled up: the photo goes, the earth comes, and the thread runs down to the newest trip's place on it.
@Suite("Pulled up to the earth")
struct VoyageFallTests {
    /// The newest trip's page with its earth, as the start page has them.
    private struct Scene {
        let lies: VoyageScenes.Lies
        let spot: VoyageGlobe.Sight
        let row: VoyageRow

        init(_ lies: VoyageScenes.Lies, isCalm: Bool = false) {
            self.lies = lies
            let plan = lies.plan, place = VoyageGlobeTests.places[lies.number % 8]
            let sky = VoyageGlobe.Sky(top: plan.height < 740 ? 20 : 62, height: plan.height)
            spot = VoyageGlobe(showing: place, width: plan.room.width, sky: sky).sight(of: place)
            let page = VoyageRow.Page(number: lies.number, rest: lies.rest, photo: .init(name: "newest", shade: VoyageShade()))
            row = VoyageRow(pages: [page], room: plan.room, isCalm: isCalm)
        }

        func rise(_ share: Double) -> VoyageRise { VoyageRise(height: lies.plan.height, way: lies.plan.height * share, isCalm: row.isCalm) }
        func picture(_ share: Double) -> VoyagePicture { row.picture(at: Double(lies.number), VoyageSway(), rise(share), spot: spot) }
    }

    private static let newest = VoyageScenes.all.filter(\.rest.isFree)
    /// Under an older photo it is the same: its thread, which goes on to the next one, comes down.
    private static let pulled = newest + VoyageScenes.five.prefix(4)

    @Test("At rest it is the start page, and up there its end lies at the trip's place on the earth")
    func itArrivesAtThePlace() throws {
        for lies in Self.pulled {
            let scene = Scene(lies), name = "\(lies.kind), \(lies.plan.height)"
            #expect(scene.picture(0) == scene.row.picture(at: Double(lies.number)), "\(name): at rest it is another picture")
            let up = scene.picture(1), thread = try #require(up.threads.last), end = try #require(thread.way.points.last)
            #expect(up.threads.count == 1 && hypot(end.x - scene.spot.x, end.y - scene.spot.y) < 1 && end.alpha > 0.9, "\(name): \(end), \(scene.spot)")
            #expect(up.shots.allSatisfy { $0.place.y + $0.place.w < lies.plan.height * 0.3 }, "the photo has gone up")
            // It hangs: over its place it swings out to one side, by more than a finger's width, and comes in from above nearly upright.
            let hangs = thread.way.points.filter { $0.y > lies.plan.room.top && $0.y < scene.spot.y }, out = hangs.map { abs($0.x - scene.spot.x) }.max() ?? 0
            #expect(out > min(18, 0.1 * (scene.spot.y - lies.plan.room.top)) && out < 60, "\(name): \(out) points beside its place")
            // Above, in the clock's row, nothing of it hangs.
            #expect(thread.way.points.allSatisfy { $0.y > lies.plan.room.top - 68 || $0.alpha < 0.02 }, "\(name)")
        }
    }

    @Test("Pulled up evenly nothing jumps, and it never folds", arguments: [false, true])
    func itMovesSmoothly(isCalm: Bool) throws {
        for lies in Self.pulled {
            let scene = Scene(lies, isCalm: isCalm), name = "\(lies.kind), \(lies.plan.height)"
            var last: [SilkPoint] = [], rested = 0.0
            for step in 0...100 {
                let share = Double(step) / 100, way = try #require(scene.picture(share).threads.last).way.points
                if last.count == way.count {
                    let far = zip(last, way).filter { $0.0.alpha > 0.05 || $0.1.alpha > 0.05 }.map { hypot($0.x - $1.x, $0.y - $1.y) }.max() ?? 0
                    #expect(far < lies.plan.height * 0.035, "\(name) at \(share): \(far) pt")
                } else {
                    #expect(step == 0 || isCalm, "\(name) at \(share): another silk")
                }
                last = way
                let seen = way.filter { $0.alpha > 0.05 }, turns = zip(seen, seen.dropFirst()).map { atan2($1.y - $0.y, $1.x - $0.x) }
                let sharpest = zip(turns, turns.dropFirst()).map { abs(remainder($0 - $1, 2 * .pi)) }.max() ?? 0
                if step == 0 { rested = sharpest }
                #expect(sharpest < max(rested, 0.085) * 1.05, "\(name) at \(share) has a corner: \(sharpest), at rest \(rested)")
            }
        }
    }

    /// Reduce Motion: no thread moves in the photo; the one to the earth comes out of the dark.
    @Test func calmItComesOutOfTheDark() throws {
        let room = VoyageScenes.pro.room, spot = Scene(Self.newest[0]).spot, rise = VoyageRise(height: 874, way: 700)
        let thread = try #require(VoyageFall.thread(from: room, rise, spot)), way = thread.way.points, end = try #require(way.last)
        #expect(way[0].alpha == 0 && way[way.count / 2].alpha > 0.9 && hypot(end.x - spot.x, end.y - rise.onEarth(spot.y)) < 1)
        #expect(VoyageFall.thread(from: room, VoyageRise(height: 874), spot) == nil && VoyageFall.thread(from: room, nil, spot) == nil)
        #expect(VoyageFall.thread(from: room, rise, nil) == nil, "no trip has a place")
        // The earth was turned until the place lies behind it.
        #expect(try #require(VoyageFall.thread(from: room, rise, .init(x: 200, y: 300, front: -0.1))).solid == 0)
    }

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
}

private extension VoyageGlobe {
    func sight(of place: GeoCoordinate) -> Sight { sight(on: Self.vector(place)) }
}
