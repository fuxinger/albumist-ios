import Foundation
import Testing
import AlbumistCore
@testable import AlbumistMap

/// Two fingers on the globe (E30-133, Fuchs 23.12.2026): they turn it, make it larger and pull it along at once, and what lies between
/// them stays there.
struct EarthGripTests {
    typealias Point = EarthView.Point
    static let frame = EarthFrameTests.screens[0]
    static let places = [EarthViewTests.rome, EarthViewTests.auckland, EarthViewTests.lima, GeoCoordinate(latitude: 71, longitude: 25.8),
                         GeoCoordinate(latitude: 0, longitude: 179.9), GeoCoordinate(latitude: -77, longitude: 166)]

    static func motion(_ place: GeoCoordinate, radius: Double, heading: Double = 0, in frame: EarthFrame = frame) -> EarthMotion {
        EarthMotion(frame: frame, aim: .init(middle: place, radius: radius, heading: heading))
    }

    static func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }

    // MARK: The camera

    @Test func whatTheHeadingSaysIsUp() {
        // East up: what lies east is over the middle, what lies north on its left.
        let view = EarthView(middle: EarthViewTests.rome, radius: 300, heading: 90)
        let east = view.point(of: .init(latitude: 41.9, longitude: 20)).point, north = view.point(of: .init(latitude: 50, longitude: 12.5)).point
        #expect(east.y < -20 && abs(east.x) < 6 && north.x < -20 && abs(north.y) < 1e-6)
    }

    @Test(arguments: [0, 33, 90, -140, 180.0])
    func aTurnedEarthStillAgreesWithTheFinger(_ heading: Double) throws {
        let view = EarthView(middle: EarthViewTests.kyoto, radius: 420, centre: .init(x: 200, y: 380), heading: heading)
        for place in [GeoCoordinate(latitude: 20, longitude: 110), GeoCoordinate(latitude: 55, longitude: 160), GeoCoordinate(latitude: -8, longitude: -178)] {
            let back = try #require(view.place(at: view.point(of: place).point))
            #expect(GeoMath.distance(back, place) < 5)
        }
        // One finger pulls what is under it, whichever way is up, and leaves it up.
        let start = Point(x: 200, y: 380), under = try #require(view.place(at: start)), pulled = view.turned(byX: 24, y: -15)
        #expect(pulled.point(of: under).point.distance(to: .init(x: 224, y: 365)) < 2 && pulled.heading == heading)
    }

    @Test(arguments: EarthFrameTests.screens)
    func aTurnedEarthSinksDownTheScreen(_ frame: EarthFrame) {
        for heading in [0, 45, 180, -90.0] {
            for place in Self.places {
                let view = frame.view(of: place, radius: frame.start, heading: heading), seen = view.point(of: place)
                // The place looked at stays in the middle of what is free, also close to a pole, and the edge under the title.
                #expect(seen.point.distance(to: .init(x: frame.width / 2, y: frame.middleY)) < 0.5 && seen.front > 0, "\(place) \(heading)")
                #expect(abs(view.centre.y - view.radius - (frame.top + 22)) < 0.5)
                // And its direction is up there.
                let middle = GeoCoordinate(latitude: place.latitude + (place.latitude > 0 ? -1 : 1), longitude: place.longitude)
                let there = view.point(of: middle).point, turn = Self.radians(heading), north = place.latitude > 0 ? -1.0 : 1
                let way = Point(x: there.x - seen.point.x, y: there.y - seen.point.y), long = hypot(way.x, way.y)
                #expect(abs(way.x / long + north * sin(turn)) < 0.2 && way.y / long * north * cos(turn) <= 0.05, "\(place) \(heading) \(way)")
            }
        }
        // North up nothing changed.
        let straight = frame.view(of: EarthViewTests.rome, radius: frame.start)
        #expect(straight.heading == 0 && straight.middle.longitude == EarthViewTests.rome.longitude)
    }

    // MARK: Two fingers

    /// Zooming, turning and pulling at once, in many small steps as a finger's: the place between the fingers stays between them, over
    /// the date line and close to a pole too.
    @Test(arguments: EarthFrameTests.screens, places)
    func thePlaceBetweenTheFingersStaysThere(_ frame: EarthFrame, _ place: GeoCoordinate) throws {
        for side in [-1.0, 1] {
            var motion = Self.motion(.init(latitude: min(78, max(-78, place.latitude)), longitude: place.longitude), radius: frame.start * 1.02, in: frame)
            let start = Point(x: frame.width * 0.4, y: frame.middleY + 40), under = try #require(motion.view.place(at: start))
            var grip = EarthGrip(motion, at: start)
            for step in 1...60 {
                let t = Double(step) / 60, finger = Point(x: start.x + 70 * t * side, y: start.y - 50 * t)
                grip.move(scale: 1 + 0.9 * t, rotation: side * 1.4 * t, on: motion)
                let before = motion.view
                motion.hold(grip, at: finger)
                let seen = motion.view.point(of: under)
                // The earth never turns over a pole: there the place goes only as far as that lets it.
                let isAtTheEnd = abs(motion.aim.middle.latitude) == 80
                #expect(seen.front > 0 && (isAtTheEnd || seen.point.distance(to: finger) < 0.5), "step \(step)")
                #expect(!isAtTheEnd || abs(place.latitude) > 70, "step \(step)")
                // It never jumps on the way.
                #expect(motion.view.middle.isNear(before.middle, degrees: 6), "step \(step): \(before.middle) \(motion.view.middle)")
            }
            #expect(abs(motion.aim.radius - frame.start * 1.02 * 1.9) < 1e-6 && !motion.isMoving)
            #expect(abs(motion.aim.heading + side * (1.4 * 180 / .pi - EarthGrip.threshold)) < 1e-6)
        }
    }

    /// How far the picture turns between two aims, in degrees: with north up a camera going east turns by as much, close to a pole too.
    static func turn(_ a: EarthFrame.Aim, _ b: EarthFrame.Aim) -> Double {
        hypot(a.middle.latitude - b.middle.latitude, EarthView.wrapped(a.middle.longitude - b.middle.longitude))
    }

    /// Places close to the edge of the whole earth over Europe, and well inside.
    static let atTheRim: [(Double, Double)] = [(35.7, 139.7), (39.9, 116.4), (37.6, 127), (13.8, 100.5), (49.3, -123.1), (34, -118.2), (61.2, -149.9),
                                               (23.1, -82.4), (28.6, 77.2), (-33.9, 18.4), (64.1, -21.9), (78.2, 15.6), (-23, -43.2)]

    /// The whole earth, two fingers on Japan, apart: it slid over the North Pole and stayed there, or jumped by 85 to 158 degrees within one
    /// picture (BEFUNDE Z656). Now it turns there evenly, and the place ends up between the fingers; back again as evenly.
    @Test(arguments: EarthFrameTests.screens, [(36.0, 10.0), (47, 10), (20, 0), (-10, 60)])
    func aPlaceAtTheEdgeOfTheWholeEarthComesWithoutAJump(_ frame: EarthFrame, _ over: (Double, Double)) throws {
        let whole = Self.motion(.init(latitude: over.0, longitude: over.1), radius: frame.whole, in: frame)
        var tried = 0, between = 0
        for (latitude, longitude) in Self.atTheRim {
            let place = GeoCoordinate(latitude: latitude, longitude: longitude), seen = whole.view.point(of: place)
            guard seen.front > 0.03 else { continue }
            for way in [Point(x: 0, y: 0), Point(x: 60, y: 0), Point(x: -60, y: 0), Point(x: 0, y: 70), Point(x: 0, y: -40)] {
                for turning in [0.0, 50, -120] {
                    var motion = whole, grip = EarthGrip(motion, at: seen.point), scale = 1.0, pictures = 0
                    let held = try #require(grip.place), last = frame.start * 1.3 / frame.whole
                    func step(_ to: Double) {
                        let t = min(1, log(to) / log(last)), finger = Point(x: seen.point.x + way.x * t, y: seen.point.y + way.y * t), before = motion.aim
                        grip.move(scale: to, rotation: Self.radians(turning * t), on: motion)
                        motion.hold(grip, at: finger)
                        // Fingers that turn by 120 degrees in these forty pictures turn the earth faster close to a pole, never at once.
                        #expect(Self.turn(before, motion.aim) < 30, "\(place) \(way) \(turning): \(before) \(motion.aim)")
                        guard motion.aim.radius >= frame.start, abs(motion.aim.middle.latitude) < 79.9 else { return }
                        // Close to a pole a place cannot stand as far to the side as the fingers may be: its circle round the pole is smaller.
                        guard let under = motion.view.place(at: finger) else { return }
                        let side = cos(under.latitude * .pi / 180) * sin((under.longitude - motion.aim.middle.longitude) * .pi / 180)
                        guard abs(side) < cos(held.latitude * .pi / 180) - 0.01 else { return }
                        between += 1
                        let now = motion.view.point(of: held)
                        #expect(now.front > 0 && now.point.distance(to: finger) < 1, "\(place) \(way) \(turning) at \(motion.aim.radius)")
                    }
                    while scale < last { scale *= 1.018; pictures += 1; step(scale) }
                    // And together again: the earth is whole as before.
                    while scale > 1 { scale /= 1.018; step(max(1, scale)) }
                    #expect(Self.turn(whole.aim, motion.aim) < 1 && pictures > 20)
                    tried += 1
                }
            }
        }
        #expect(tried > 60 && between > tried * 10)
    }

    /// Fingers that go to and fro anywhere on the earth, taken hold of at any size: never a jump.
    @Test func theEarthNeverJumpsUnderTwoFingers() throws {
        var rng = SplitMix64(seed: 656), worst = 0.0, holds = 0
        for _ in 0..<400 {
            let frame = EarthFrameTests.screens.randomElement(using: &rng)!
            let middle = GeoCoordinate(latitude: .random(in: -70...75, using: &rng), longitude: .random(in: -180...180, using: &rng))
            var motion = Self.motion(middle, radius: frame.whole * .random(in: 0.95...3, using: &rng), in: frame)
            var finger = Point(x: .random(in: 20...frame.width - 20, using: &rng), y: .random(in: frame.top + 30...frame.bottom, using: &rng))
            guard motion.view.place(at: finger) != nil else { continue }
            var grip = EarthGrip(motion, at: finger), scale = 1.0
            holds += 1
            for _ in 0..<4 {
                let speed = Double.random(in: 0.98...1.02, using: &rng), way = Point(x: .random(in: -2...2, using: &rng), y: .random(in: -2...2, using: &rng))
                for _ in 0..<40 {
                    scale = min(4, max(0.5, scale * speed))
                    finger = Point(x: min(frame.width, max(0, finger.x + way.x)), y: min(frame.bottom, max(frame.top, finger.y + way.y)))
                    let before = motion.aim
                    grip.move(scale: scale, rotation: 0, on: motion)
                    motion.hold(grip, at: finger)
                    // Closer to a pole the ground under a finger is many degrees of longitude wide.
                    let wide = abs(before.middle.latitude) > 60 ? cos(Self.radians(before.middle.latitude)) : 1
                    worst = max(worst, Self.turn(before, motion.aim) * wide)
                }
            }
        }
        #expect(worst < 20 && holds > 200, "worst \(worst) in \(holds)")
    }

    /// Fingers that turn clockwise turn the earth clockwise: north goes to the right.
    @Test func theEarthTurnsWithTheFingers() {
        var motion = Self.motion(EarthViewTests.rome, radius: Self.frame.near), grip = EarthGrip(motion, at: .init(x: 201, y: 364))
        grip.move(scale: 1, rotation: Self.radians(40), on: motion)
        motion.hold(grip, at: .init(x: 201, y: 364))
        let rome = motion.view.point(of: EarthViewTests.rome).point, north = motion.view.point(of: .init(latitude: 46, longitude: 12.5)).point
        #expect(grip.turns && motion.aim.heading == -28 && north.x > rome.x + 10 && north.y < rome.y)
    }

    /// Two fingers that zoom always turn a little: the earth stays north up, and once it turns it does not jump.
    @Test func aSmallTurnWhileZoomingIsNone() {
        var motion = Self.motion(EarthViewTests.rome, radius: Self.frame.near), grip = EarthGrip(motion, at: .init(x: 150, y: 400)), last = 0.0
        for step in 0...40 {
            let turned = Double(step) * 0.5
            grip.move(scale: 1 + Double(step) / 100, rotation: Self.radians(turned), on: motion)
            motion.hold(grip, at: .init(x: 150, y: 400))
            #expect(turned <= EarthGrip.threshold ? motion.aim.heading == 0 && !grip.turns : grip.turns)
            #expect(abs(motion.aim.heading - last) <= 0.5 + 1e-9)
            last = motion.aim.heading
        }
        #expect(abs(last + 8) < 1e-9)
    }

    /// All the way round and on: no jump where a recognizer counts from half a turn to minus half a turn.
    @Test func theFingersMayTurnAllTheWayRound() {
        var motion = Self.motion(EarthViewTests.rome, radius: Self.frame.near), grip = EarthGrip(motion, at: .init(x: 201, y: 364)), last = 0.0
        for degrees in stride(from: 0.0, through: 400, by: 5) {
            grip.move(scale: 1, rotation: Self.radians(degrees > 180 ? degrees - 360 : degrees), on: motion)
            motion.hold(grip, at: .init(x: 201, y: 364))
            #expect(abs(EarthView.wrapped(motion.aim.heading - last)) <= 5 + 1e-6, "\(degrees)")
            last = motion.aim.heading
        }
        #expect(abs(EarthView.wrapped(last + 400 - EarthGrip.threshold)) < 1e-6)
        grip.move(scale: .nan, rotation: .infinity, on: motion)
        grip.move(scale: 0, rotation: Self.radians(40), on: motion)
        motion.hold(grip, at: .init(x: 201, y: 364))
        #expect(motion.aim.radius == Self.frame.near && motion.aim.middle.latitude.isFinite)
    }

    /// The whole earth grows round its middle; fingers beside it zoom, turn and pull it as well.
    @Test func theWholeEarthStaysABallInTheMiddle() {
        for finger in [Point(x: 120, y: 300), Point(x: 5, y: 120)] {
            var motion = Self.motion(EarthViewTests.rome, radius: Self.frame.near), grip = EarthGrip(motion, at: finger)
            grip.move(scale: 0.1, rotation: 0, on: motion)
            motion.hold(grip, at: finger)
            #expect(motion.aim.radius == Self.frame.smallest && motion.showsAll && motion.aim.middle.isNear(EarthViewTests.rome, degrees: 1e-6))
            motion = Self.motion(EarthViewTests.rome, radius: Self.frame.whole)
            grip = EarthGrip(motion, at: finger)
            grip.move(scale: 1, rotation: Self.radians(-60), on: motion)
            motion.hold(grip, at: .init(x: finger.x + 30, y: finger.y))
            #expect(motion.aim.heading == 48 && !motion.aim.middle.isNear(EarthViewTests.rome, degrees: 3))
        }
    }

    @Test func theSizesHaveTheirEnds() {
        var motion = Self.motion(EarthViewTests.rome, radius: Self.frame.near), grip = EarthGrip(motion, at: .init(x: 201, y: 364))
        grip.move(scale: 100, rotation: 0, on: motion)
        motion.hold(grip, at: .init(x: 201, y: 364))
        #expect(motion.aim.radius == Self.frame.closest && motion.isClosest)
        // What the fingers can no longer reach stays as near as it goes, and never a place without numbers.
        motion.hold(grip, at: .init(x: 5_000, y: -5_000))
        #expect(motion.aim.middle.latitude.isFinite && abs(motion.aim.middle.latitude) <= 80)
    }

    // MARK: Letting go

    @Test func theEarthComesBackToWholeAndToNorth() {
        var motion = Self.motion(EarthViewTests.rome, radius: Self.frame.smallest, heading: 5), calm = motion
        #expect(motion.comeBack() && motion.isMoving)
        #expect(EarthMotionTests.pictures(&motion) > 5 && motion.aim.radius == Self.frame.whole && motion.aim.heading == 0)
        // With Reduce Motion at once.
        #expect(calm.comeBack(calm: true) && !calm.isMoving && calm.aim == motion.aim)
        // Turned on purpose it stays turned.
        for heading in [9.0, -170, 180] {
            var turned = Self.motion(EarthViewTests.rome, radius: Self.frame.near, heading: heading)
            #expect(!turned.comeBack() && turned.aim.heading == heading)
        }
    }

    @Test func aPushLeavesWhatIsUp() {
        var motion = Self.motion(EarthViewTests.rome, radius: Self.frame.start, heading: 90)
        motion.coast(x: 0, y: 900)
        #expect(EarthMotionTests.pictures(&motion) < 200 && motion.aim.heading == 90)
        // East is up: pulled down, the earth shows what lies east.
        #expect(motion.aim.middle.longitude > EarthViewTests.rome.longitude + 20 && abs(motion.aim.middle.latitude - EarthViewTests.rome.latitude) < 1)
    }

    /// The cards, a trip, the whole earth and the story stand north up again, the short way round.
    @Test(arguments: [170, -170, 20.0])
    func whateverShowsATripStandsNorthUpAgain(_ heading: Double) {
        let there = Self.frame.trip(at: EarthViewTests.kyoto)
        var flight = Self.motion(EarthViewTests.rome, radius: Self.frame.near, heading: heading), follow = flight, last = abs(heading)
        flight.fly(to: there)
        while flight.advance(by: 1.0 / 60) {
            #expect(abs(flight.aim.heading) <= last + 1e-9)
            last = abs(flight.aim.heading)
        }
        #expect(flight.aim == there && there.heading == 0)
        follow.follow(there)
        #expect(EarthMotionTests.pictures(&follow) < 200 && follow.aim == there)
        // The same place, only turned: still a flight, not a jump.
        var north = Self.motion(EarthViewTests.rome, radius: Self.frame.near, heading: heading)
        north.fly(to: .init(middle: EarthViewTests.rome, radius: Self.frame.near))
        #expect(EarthMotionTests.pictures(&north) > 20 && north.aim.heading == 0)
    }
}

private extension GeoCoordinate {
    func isNear(_ other: GeoCoordinate, degrees: Double) -> Bool { GlobeVector(self).angle(to: GlobeVector(other)) * 180 / .pi < degrees }
}
