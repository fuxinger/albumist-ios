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
