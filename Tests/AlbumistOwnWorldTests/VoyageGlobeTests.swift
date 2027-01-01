import Foundation
import Testing
import AlbumistCore
import AlbumistMap
import AlbumistTestSupport
@testable import AlbumistVoyage

/// The earth under the photo, and the thread that runs down to it while the photo is pulled up (A299).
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
                let here = globe.sight(of: place), there = view.point(of: place)
                #expect(abs(here.x - there.point.x) < 1e-6 && abs(here.y - there.point.y) < 1e-6 && abs(here.front - there.front) < 1e-9)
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
        let web = VoyageWeb(through: places), way = globe.way(of: try #require(web.thread.first)), end = try #require(way.points.last)
        #expect(web.thread.count == 1 && hypot(end.x - spot.x, end.y - spot.y) < 0.01)
        // It goes through every one of the last places, without a jump and without a corner.
        for place in places.suffix(VoyageWeb.ways + 1) {
            let sight = globe.sight(of: place)
            #expect(way.points.contains { hypot($0.x - sight.x, $0.y - sight.y) < 0.01 }, "\(place)")
        }
        #expect(zip(way.points, way.points.dropFirst()).allSatisfy { hypot($0.x - $1.x, $0.y - $1.y) < 14 })
        #expect(way.points.allSatisfy { hypot($0.x - globe.centre.x, $0.y - globe.centre.y) < globe.radius * 1.12 })
        for thread in web.thread {
            let steps = zip(thread, thread.dropFirst()).map { VoyageGlobe.unit($1.place - $0.place) }
            #expect(zip(steps, steps.dropFirst()).allSatisfy { ($0 * $1).sum() > 0.35 })
        }
    }

    /// Fuchs 31.12.2026: the thread must not look untidy. One region is one stop, and only the last trips hang on the thread.
    @Test func itStaysInOrderWithManyTrips() {
        let rome = GeoCoordinate(latitude: 41.9, longitude: 12.5), tivoli = GeoCoordinate(latitude: 41.96, longitude: 12.8)
        let kyoto = GeoCoordinate(latitude: 35, longitude: 135.8)
        #expect(VoyageWeb(through: [rome, tivoli, kyoto]).stops.count == 2)
        let many = VoyageWeb(through: (0..<200).map { GeoCoordinate(latitude: Double($0 * 37 % 110) - 50, longitude: Double($0 * 53 % 340) - 170) })
        #expect(many.thread.count == 1 && many.stops.count > 100 && many.thread[0].count < 2_000)
        // There and back lie side by side, not on each other.
        let back = VoyageWeb(through: [rome, kyoto, tivoli]).thread[0], middle = back[back.count / 4].place
        #expect(back.suffix(back.count / 2).allSatisfy { VoyageGlobe.angle($0.place, middle) > 0.08 })
    }

    /// Under the finger the ground goes along, however far it turns, also over the date line.
    @Test func itTurnsWithTheFinger() {
        let sky = Self.screens[0].sky
        for place in Self.places.prefix(3) {
            let globe = VoyageGlobe(showing: place, width: 402, sky: sky), before = globe.sight(of: place), after = globe.turned(by: 60).sight(of: place)
            #expect(after.x > before.x + 25 && after.x < before.x + 75, "\(place): \(after.x - before.x)")
            var turning = globe
            for _ in 0..<500 { turning = turning.turned(by: -37) }
            #expect(abs(turning.middle.longitude) <= 180 && turning.middle.latitude == globe.middle.latitude)
        }
        let globe = VoyageGlobe(showing: Self.places[0], width: 402, sky: sky), place = Self.places[1]
        #expect(abs(globe.seen(from: 86).sight(of: place).y - globe.sight(of: place).y + 86) < 1e-9)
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

struct VoyageFallTests {
    private struct Scene {
        let room: VoyageRoom
        let rest: VoyageRest
        let spot: SIMD2<Double>
        let height: Double

        init(_ screen: Int, trip: UInt64, faces: [SIMD3<Double>] = []) {
            let one = VoyageGlobeTests.screens[screen], place = VoyageGlobeTests.places[Int(trip % 8)]
            room = VoyageThreadTests.rooms[screen]
            rest = VoyageThreadTests.rest(trip, free: true, faces: faces, in: room)
            let sight = VoyageGlobe(showing: place, width: one.size.x, sky: one.sky).sight(of: place)
            (spot, height) = (SIMD2(sight.x, sight.y), one.size.y)
        }

        func threads(_ share: Double) throws -> (free: SilkWay, fall: SilkWay?) {
            let rise = VoyageRise(height: height, way: height * share), page = VoyageThread.Page(number: 7, rest: rest)
            let free = try #require(VoyageThread.pieces(of: [page], at: 7, VoyageSway(), rise, in: room).first).way
            return (free, VoyageFall.way(from: free, number: 7, to: SIMD2(spot.x, rise.onEarth(spot.y)), rise, in: room))
        }
    }

    /// At rest nothing falls: the start page is as it was.
    @Test func atRestThereIsNone() throws {
        let scene = Scene(0, trip: 5), page = VoyageThread.Page(number: 7, rest: scene.rest)
        let threads = try scene.threads(0)
        #expect(threads.fall == nil)
        #expect(threads.free == VoyageThread.pieces(of: [page], at: 7, VoyageSway(), in: scene.room).first?.way)
    }

    /// One thread: the fall goes on where the free end is, and it arrives at the trip's place on the earth.
    @Test(arguments: [0, 1]) func itHangsOnTheFreeEndAndArrives(screen: Int) throws {
        for trip in UInt64(1)...24 {
            let scene = Scene(screen, trip: trip, faces: trip.isMultiple(of: 3) ? [SIMD3(150, 250, 60)] : [])
            for step in 1...50 {
                let share = Double(step) / 50, threads = try scene.threads(share)
                #expect(threads.fall != nil || share < 0.17)
                guard let fall = threads.fall else { continue }
                let end = try #require(threads.free.points.last), before = threads.free.points[threads.free.points.count - 3]
                let start = fall.points[0], next = fall.points[2]
                #expect(hypot(end.x - start.x, end.y - start.y) < 1e-6 && abs(end.alpha - start.alpha) < 0.2)
                #expect(share < 0.32 || abs(end.width - start.width) < 0.3, "trip \(trip) at \(share): \(end.width), then \(start.width)")
                let one = atan2(end.y - before.y, end.x - before.x), other = atan2(next.y - start.y, next.x - start.x)
                #expect(abs(remainder(one - other, 2 * .pi)) < 0.35, "a corner, trip \(trip) at \(share): \(one), \(other)")
                #expect(fall.points.count == VoyageFall.points)
            }
            let up = try #require(try scene.threads(1).fall?.points.last)
            #expect(hypot(up.x - scene.spot.x, up.y - scene.spot.y) < 1e-6 && up.alpha == 1 && up.width > 2.5)
        }
    }

    /// Pulled up evenly nothing jumps and nothing folds.
    @Test(arguments: [0, 1]) func itMovesSmoothly(screen: Int) throws {
        for trip in UInt64(1)...24 {
            let scene = Scene(screen, trip: trip)
            var last: (free: SilkWay, fall: SilkWay?)?
            for step in 0...200 {
                let share = Double(step) / 200, now = try scene.threads(share)
                if let last {
                    let far = zip(last.free.points, now.free.points).map { hypot($0.x - $1.x, $0.y - $1.y) }.max() ?? 0
                    #expect(far < scene.height * 0.035, "trip \(trip) at \(share): \(far)")
                    let grew = abs((last.fall?.points.filter { $0.alpha > 0.5 }.count ?? 0) - (now.fall?.points.filter { $0.alpha > 0.5 }.count ?? 0))
                    #expect(grew < 12, "trip \(trip) at \(share): \(grew) points at once")
                }
                last = now
                for way in [now.free, now.fall].compactMap({ $0 }) {
                    let turns = zip(zip(way.points, way.points.dropFirst()).map { atan2($1.y - $0.y, $1.x - $0.x) }, 0...).map(\.0)
                    let sharpest = zip(turns, turns.dropFirst()).map { abs(remainder($0 - $1, 2 * .pi)) }.max() ?? 0
                    #expect(sharpest < 0.5, "a fold, trip \(trip) at \(share): \(sharpest)")
                }
            }
        }
    }

    /// From an older photo it comes out of the dark.
    @Test func fromAnOlderPhotoItComesOutOfTheDark() throws {
        let scene = Scene(0, trip: 3), rise = VoyageRise(height: 874, way: 700)
        let way = try #require(VoyageFall.way(from: nil, number: 7, to: SIMD2(scene.spot.x, rise.onEarth(scene.spot.y)), rise, in: scene.room))
        #expect(way.points[0].alpha == 0 && way.points[VoyageFall.points / 2].alpha > 0.9)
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
        #expect(abs(lowest - 14 - VoyageLine.depth) < 2 && loose.allSatisfy { $0.y > 13 })
        // Under the prompt's end it is back at the line.
        #expect(loose.last.map { abs($0.y - 14) < 0.5 } == true)
    }
}
