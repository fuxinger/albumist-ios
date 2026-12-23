import Foundation
import Testing
import AlbumistCore
@testable import AlbumistMap

/// The globe goes over into Apple's map (E30-133, Fuchs 23.12.2026: „Mann muss viel weiter rein zoomen können“): the same place, as large
/// and turned the same way before and after, no jump at the border, and back again.
struct EarthLandingTests {
    typealias Point = EarthView.Point
    static let screens = EarthFrameTests.screens
    static let frame = screens[0]
    static let places = [EarthViewTests.rome, EarthViewTests.auckland, GeoCoordinate(latitude: 71, longitude: 25.8),
                         GeoCoordinate(latitude: 0, longitude: 179.9), GeoCoordinate(latitude: -54.8, longitude: -68.3)]

    static func motion(_ place: GeoCoordinate, radius: Double, heading: Double = 0, in frame: EarthFrame = frame, lands: Bool = true) -> EarthMotion {
        var motion = EarthMotion(frame: frame, aim: .init(middle: place, radius: radius, heading: heading))
        motion.lands = lands
        return motion
    }

    // MARK: One camera

    /// Seen from as near as Apple's map, a place still stands under the finger that means it, wherever the earth's middle stands.
    @Test(arguments: [0.0, 61, -40])
    func fromNearThePlaceUnderAFingerIsTheSame(_ over: Double) throws {
        let eye = EarthView.Eye(over: over, closeness: 1 / 1631)
        for (radius, heading) in [(700, 75), (1_100, 0), (20_000, 0), (20_000, 75), (1e7, -130.0)] {
            let view = EarthView(middle: EarthViewTests.kyoto, radius: radius, centre: .init(x: 201, y: 376), heading: heading, eye: eye)
            #expect(view.point(of: view.middle).point.distance(to: view.centre) < 1e-6 && view.point(of: view.middle).front > 0.99)
            for point in [Point(x: 201, y: 376), Point(x: 10, y: 90), Point(x: 390, y: 700), Point(x: 60, y: 860)] {
                let place = try #require(view.place(at: point), "\(radius) \(point)"), seen = view.point(of: place)
                #expect(seen.point.distance(to: point) < 1e-3 && seen.front > 0, "\(radius) \(point) \(seen)")
            }
        }
        // Beside the earth there is nothing, and what lies behind it is not in front.
        let small = EarthView(middle: EarthViewTests.rome, radius: 150, centre: .init(x: 201, y: 376), eye: eye)
        #expect(small.place(at: .init(x: 201, y: 40)) == nil && small.point(of: EarthViewTests.auckland).front < 0)
    }

    /// The film's lens is measured on Apple's map (`FilmLens.apple`): the globe shows every place of the screen where that lens shows it.
    @Test(arguments: screens)
    func theGlobeShowsWhatApplesMapShows(_ frame: EarthFrame) throws {
        // Where Apple's map shows the place it looks at: in the middle of its free part.
        let lens = FilmLens(width: frame.width, height: frame.height, below: frame.middleY - frame.height / 2).apple
        for place in Self.places {
            for radius in [frame.closest, frame.landed, frame.turns * 1.8, frame.street] {
                let aim = EarthFrame.Aim(middle: place, radius: radius, heading: radius > frame.turns ? 40 : 0)
                let view = frame.view(of: aim.middle, radius: aim.radius, heading: aim.heading), camera = frame.mapCamera(aim)
                for x in [0, 0.5, 1.0] {
                    for y in [0, 0.3, 0.7, 1.0] {
                        let point = Point(x: x * frame.width, y: y * frame.height), there = try #require(view.place(at: point))
                        let seen = try #require(lens.project(there, camera: camera), "\(place) \(radius) \(point)")
                        #expect(hypot(seen.x - point.x, seen.y - point.y) < 0.3, "\(place) \(radius) \(point) \(seen)")
                    }
                }
            }
        }
    }

    /// The eye comes down on the way, so little at a time that nobody sees it.
    @Test(arguments: screens)
    func theEyeComesDownWithoutAJolt(_ frame: EarthFrame) throws {
        let place = EarthViewTests.rome, corner = Point(x: 0, y: frame.top)
        var last: Double?
        for step in 0...200 {
            let radius = frame.near * 0.98 * pow(frame.landed / frame.near / 0.98, Double(step) / 200)
            let there = try #require(frame.view(of: place, radius: radius).place(at: corner)), away = GeoMath.distance(place, there) * radius
            if let last { #expect(abs(away / last - 1) < 0.02, "\(radius)") }
            last = away
        }
        #expect(frame.eye(frame.near) == .far && abs(frame.eye(frame.closest).closeness * frame.eyeHeight - 1) < 1e-9)
    }

    // MARK: Down and up

    @Test(arguments: screens)
    func theSizesGoDownToAStreet(_ frame: EarthFrame) {
        let sizes = [frame.near, frame.closest, frame.landed, frame.places, frame.town, frame.street]
        #expect(zip(sizes, sizes.dropFirst()).allSatisfy { $0 < $1 } && frame.landed < frame.turns)
        #expect(frame.landing(frame.closest) == 0 && frame.landing(frame.landed) == 1 && frame.landing(frame.near) == 0 && frame.landing(frame.street) == 1)
        #expect(abs(frame.meters(frame.street) - 250) < 1e-6)
    }

    /// Two fingers go from the whole earth down to a street and back in one go: the place between them stays there, and nothing jumps.
    @Test(arguments: screens, places)
    func twoFingersGoDownToTheStreetAndBack(_ frame: EarthFrame, _ place: GeoCoordinate) throws {
        var motion = Self.motion(place, radius: frame.near, in: frame)
        let finger = Point(x: frame.width * 0.35, y: frame.middleY + 60), under = try #require(motion.view.place(at: finger))
        var grip = EarthGrip(motion, at: finger), landing = 0.0
        let far = log(frame.street / frame.near)
        for step in (0...240).map({ Double($0) / 120 }) {
            grip.move(scale: exp(far * (step <= 1 ? step : 2 - step)), rotation: 0, on: motion)
            motion.hold(grip, at: finger)
            #expect(motion.view.point(of: under).point.distance(to: finger) < 0.5, "\(step)")
            // 8 % nearer brings at most a third of the map.
            #expect(abs(motion.landing - landing) < 0.34, "\(step)")
            landing = motion.landing
            if step == 1 { #expect(abs(motion.aim.radius / frame.street - 1) < 1e-9 && motion.isClosest && landing == 1) }
        }
        #expect(landing == 0 && abs(motion.aim.radius / frame.near - 1) < 1e-9)
    }

    /// Without the map (switch off, offline) the earth stays as near as its picture is sharp, as before.
    @Test func withoutTheMapItEndsWhereItEnded() {
        var motion = Self.motion(EarthViewTests.rome, radius: Self.frame.near, lands: false), grip = EarthGrip(motion, at: .init(x: 201, y: 364))
        grip.move(scale: 100, rotation: Self.radians(50), on: motion)
        motion.hold(grip, at: .init(x: 201, y: 364))
        #expect(motion.aim.radius == Self.frame.closest && motion.landing == 0 && motion.isClosest && motion.aim.heading == -38)
        let goesOn = motion.comeBack(down: true)
        #expect(!goesOn)
    }

    static func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }

    /// The map is there while the fingers already hold the earth as near as it went: from here on it goes nearer, without a jump.
    @Test func theMapComesWhileTheFingersHoldTheEarth() {
        var motion = Self.motion(EarthViewTests.rome, radius: Self.frame.near, lands: false)
        let finger = Point(x: 160, y: 400)
        var grip = EarthGrip(motion, at: finger)
        grip.move(scale: 9, rotation: 0, on: motion)
        motion.hold(grip, at: finger)
        #expect(motion.aim.radius == Self.frame.closest)
        motion.lands = true
        grip.renew(motion, at: finger)
        grip.move(scale: 9, rotation: 0, on: motion)
        motion.hold(grip, at: finger)
        #expect(abs(motion.aim.radius / Self.frame.closest - 1) < 1e-9)
        grip.move(scale: 13.5, rotation: 0, on: motion)
        motion.hold(grip, at: finger)
        #expect(abs(motion.aim.radius / Self.frame.closest - 1.5) < 1e-9 && grip.isDown)
        grip.move(scale: 8.9, rotation: 0, on: motion)
        #expect(!grip.isDown)
    }

    /// Nothing rests between globe and map: it goes on the way the fingers went.
    @Test(arguments: screens)
    func nothingRestsInBetween(_ frame: EarthFrame) {
        for share in stride(from: 0.01, to: 1, by: 0.07) {
            let radius = frame.closest * pow(frame.landed / frame.closest, share)
            for down in [true, false] {
                var motion = Self.motion(EarthViewTests.rome, radius: radius, in: frame)
                let goesOn = motion.comeBack(down: down)
                #expect(goesOn)
                var last = motion.landing, steps = 0
                let goesDown = down && radius > frame.closest * 1.06 || radius > frame.landed * 0.96
                while motion.advance(by: 1.0 / 60), steps < 200 {
                    // One way only: never there and back.
                    #expect(goesDown ? motion.landing >= last : motion.landing <= last)
                    (last, steps) = (motion.landing, steps + 1)
                }
                #expect(motion.landing == (goesDown ? 1 : 0) && steps < 30 && GeoMath.distance(motion.aim.middle, EarthViewTests.rome) < 1)
                let rests = motion.comeBack(down: down)
                #expect(!rests)
            }
        }
    }

    // MARK: Which way is up

    /// Apple's map shows its own globe north up from far away: on the way down a turned earth is upright before the map comes, and near it
    /// can be turned again; a finger's steps never turn it with a jolt.
    @Test(arguments: screens)
    func northIsUpWhereTheTwoMeet(_ frame: EarthFrame) {
        for heading in [90, -170.0] {
            var motion = Self.motion(EarthViewTests.rome, radius: frame.near, heading: heading, in: frame)
            let finger = Point(x: 201, y: 364), far = log(frame.street / frame.near)
            var grip = EarthGrip(motion, at: finger), last = heading
            for step in (0...600).map({ Double($0) / 300 }) {
                grip.move(scale: exp(far * (step <= 1 ? step : 2 - step)), rotation: 0, on: motion)
                motion.hold(grip, at: finger)
                #expect(abs(EarthView.wrapped(motion.aim.heading - last)) < 25, "\(step)")
                #expect(motion.landing == 0 || motion.aim.heading == 0, "\(step)")
                #expect(frame.mapCamera(motion.aim).distance < FilmLens.headingLimit || motion.landing == 0 || motion.aim.heading == 0)
                last = motion.aim.heading
            }
            // Once upright it stays so.
            #expect(motion.aim.heading == 0)
        }
        // Near, the map turns with the fingers, and on the way back it is upright again before the earth comes.
        var motion = Self.motion(EarthViewTests.rome, radius: frame.town, in: frame), grip = EarthGrip(motion, at: .init(x: 201, y: 364))
        grip.move(scale: 1, rotation: Self.radians(-60), on: motion)
        motion.hold(grip, at: .init(x: 201, y: 364))
        #expect(motion.aim.heading == 48)
        // A second hold begins where the first one ended.
        motion.aim(radius: frame.turns * 1.3)
        let turned = motion.aim.heading
        grip = EarthGrip(motion, at: .init(x: 201, y: 364))
        motion.hold(grip, at: .init(x: 201, y: 364))
        #expect(abs(motion.aim.heading - turned) < 1e-6)
        grip.move(scale: 0.13, rotation: 0, on: motion)
        motion.hold(grip, at: .init(x: 201, y: 364))
        #expect(motion.aim.heading == 0 && motion.landing > 0 && motion.canLand)
    }

    /// The map gets ready under an earth somebody has just turned: it stays turned, does not turn on when it is made smaller, and is
    /// upright only when it is brought nearer. As near as the globe goes north has to be up first: the map is the next thing seen.
    @Test(arguments: screens)
    func aTurnedEarthStaysTurnedUntilItIsBroughtNearer(_ frame: EarthFrame) {
        for heading in [100, -40.0] {
            var motion = Self.motion(EarthViewTests.rome, radius: frame.near * 1.25, heading: heading, in: frame, lands: false)
            let finger = Point(x: 201, y: 364)
            #expect(motion.canLand)
            motion.lands = true
            let goesBack = motion.comeBack()
            #expect(!goesBack && motion.aim.heading == heading && motion.landing == 0)
            var grip = EarthGrip(motion, at: finger), last = abs(heading)
            for scale in stride(from: 1, to: 0.3, by: -0.02) {
                grip.move(scale: scale, rotation: 0, on: motion)
                motion.hold(grip, at: finger)
                #expect(abs(motion.aim.heading - heading) < 1e-9, "\(scale)")
            }
            for scale in stride(from: 1, to: 2.4, by: 0.01) {
                grip.move(scale: scale, rotation: 0, on: motion)
                motion.hold(grip, at: finger)
                #expect(abs(motion.aim.heading) <= last + 1e-9 && (motion.landing == 0 || motion.aim.heading == 0), "\(scale)")
                last = abs(motion.aim.heading)
            }
            #expect(motion.landing > 0)
            #expect(!Self.motion(EarthViewTests.rome, radius: frame.closest, heading: heading, in: frame, lands: false).canLand)
        }
    }

    // MARK: Flights

    /// A card, a photo or two taps on a turned earth or map: upright wherever the far map is seen, and no jolt on the way.
    @Test(arguments: screens, [EarthViewTests.rome, EarthViewTests.kyoto])
    func aFlightIsUprightWhereTheTwoMeet(_ frame: EarthFrame, _ to: GeoCoordinate) {
        for (radius, heading) in [(frame.near, 120), (frame.near * 1.3, -170), (frame.town, 170), (frame.street, -90.0)] {
            for target in [frame.near, frame.town] {
                var motion = Self.motion(EarthViewTests.rome, radius: radius, heading: heading, in: frame), last = motion.aim.heading
                motion.fly(to: .init(middle: to, radius: target))
                while motion.advance(by: 1.0 / 60) {
                    #expect(abs(EarthView.wrapped(motion.aim.heading - last)) < 30, "\(radius) \(target)")
                    #expect(frame.mapCamera(motion.aim).distance < FilmLens.headingLimit || motion.landing == 0 || motion.aim.heading == 0)
                    last = motion.aim.heading
                }
                #expect(motion.aim == .init(middle: to, radius: target))
            }
        }
    }

    /// From a street to another far away: up until both are in sight, across, and down; never closer than either, never farther than the
    /// whole earth, and as quick as one waits for it.
    @Test(arguments: [(EarthViewTests.rome, EarthViewTests.kyoto), (EarthViewTests.lima, EarthViewTests.auckland), (EarthViewTests.rome, EarthViewTests.rome),
                      (EarthViewTests.rome, GeoCoordinate(latitude: 41.95, longitude: 12.6))])
    func fromStreetToStreet(_ from: GeoCoordinate, _ to: GeoCoordinate) {
        let frame = Self.frame
        for target in [frame.near, frame.town, frame.whole] {
            var motion = Self.motion(from, radius: frame.town)
            motion.fly(to: .init(middle: to, radius: target))
            var smallest = Double.infinity, last = motion.aim, seconds = 0.0
            while motion.advance(by: 1.0 / 60), seconds < 5 {
                seconds += 1.0 / 60
                smallest = min(smallest, motion.aim.radius)
                #expect(motion.aim.radius >= frame.whole * 0.999 && motion.aim.radius <= max(frame.town, target) * 1.001)
                // What stood in the middle has not left the screen in one picture, so the eye can follow.
                #expect(GeoMath.distance(last.middle, motion.aim.middle) < frame.meters(motion.aim.radius) * 0.7, "\(seconds)")
                last = motion.aim
            }
            #expect(motion.aim == .init(middle: to, radius: target) && seconds <= 2.45)
            if GeoMath.distance(from, to) > 5_000_000 { #expect(smallest < frame.start) }
        }
    }
}

private extension EarthMotion {
    mutating func aim(radius: Double) {
        jump(to: .init(middle: aim.middle, radius: radius, heading: aim.heading * frame.turning(radius)))
    }
}
