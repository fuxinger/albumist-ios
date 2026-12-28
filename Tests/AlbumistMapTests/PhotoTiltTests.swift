import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistCore
@testable import AlbumistMap

/// How a large photo answers a tilt (`PhotoTilt`, A220, E30-155): which way and how far, that it stands still while the iPhone does, and
/// when it does not answer at all.
@Suite("A photo that answers a tilt")
struct PhotoTiltTests {
    typealias Reading = PhotoTilt.Reading

    /// A hand that turns the iPhone, one picture after the other.
    struct Hand {
        var tilt = PhotoTilt()
        var time = 100.0
        var step = 1.0 / 60
        /// Degrees a second a trembling hand adds, ten times a second to and fro.
        var trembles = 0.0
        var flat = -0.6
        var shaken = 0.01
        private(set) var poses: [FilmSwing.Pose] = []

        init(rested: Bool = true) { if rested { hold(0.5) } }

        /// Turns by so many degrees in so many seconds, softly begun and ended.
        mutating func turn(right: Double = 0, up: Double = 0, in seconds: Double, answers: Bool = true) {
            let pictures = max(Int((seconds / step).rounded()), 1)
            for picture in 1...pictures {
                let share = Double.pi / 2 * sin(.pi * Double(picture) / Double(pictures)) / seconds
                go(right: right * share, up: up * share, answers: answers)
            }
        }

        mutating func hold(_ seconds: Double, answers: Bool = true) {
            for _ in 0..<Int((seconds / step).rounded()) { go(right: 0, up: 0, answers: answers) }
        }

        /// To and fro by so many degrees, `often` times a second.
        mutating func sway(_ degrees: Double, often: Double, for seconds: Double) {
            for picture in 0..<Int((seconds / step).rounded()) {
                let turn = 2 * Double.pi * often, now = Double(picture) * step
                go(right: degrees * turn * cos(turn * now), up: degrees / 3 * turn * cos(2 * turn * now + 0.7), answers: true)
            }
        }

        mutating func go(right: Double, up: Double, answers: Bool) {
            time += step
            let shake = trembles * sin(2 * .pi * 10 * time)
            tilt.step(Reading(time: time, turnsUp: up + shake, turnsRight: right - shake, flat: flat, shaken: shaken), seconds: step, answers: answers)
            poses.append(tilt.pose)
        }

        /// The largest way of the eye from one picture to the next.
        var jump: Double { zip(poses, poses.dropFirst()).map { max(abs($0.x - $1.x), abs($0.y - $1.y)) }.max() ?? 0 }
    }

    private static let most = PhotoTilt.most

    @Test("The right edge away shows it from the left, the lower edge nearer from below, by the agreed strength")
    func whichWay() {
        for (right, up) in [(17.0, 0.0), (-17, 0), (0, 17), (0, -17)] {
            var hand = Hand()
            hand.turn(right: right, up: up, in: 0.6)
            hand.hold(0.6)
            // The middle drifted a little meanwhile.
            let full = tanh(16 / 13.0) * Self.most, x = hand.tilt.pose.x, y = hand.tilt.pose.y
            #expect(abs(x + full * right / 17) < 0.08 * Self.most, "\(right) \(up): \(x)")
            #expect(abs(y + full * PhotoTilt.upright * up / 17) < 0.08 * Self.most, "\(right) \(up): \(y)")
            #expect(hand.tilt.isStill && hand.tilt.pose.z == 0)
        }
        // What the film calls the eye's place and this one mean the same: from the left what is near lies farther right.
        let photo = FilmSwing(width: 750, height: 1000, depth: (0..<750_000).map { Float($0 % 750) / 750 })
        #expect(photo.goes(1, at: PhotoTilt.eye(SIMD2(17, 0))) > 0 && photo.goes(0, at: PhotoTilt.eye(SIMD2(17, 0))) < 0)
    }

    @Test("While the iPhone is still the photo is, also in a trembling hand, wherever the hand left it", arguments: [0.0, 6.0])
    func stillIsStill(trembles: Double) {
        var hand = Hand()
        hand.trembles = trembles
        hand.turn(right: 12, up: -5, in: 0.5)
        hand.hold(0.7)
        let left = hand.tilt.pose, before = hand.poses.count
        #expect(abs(left.x) > 0.4 * Self.most)
        hand.hold(90)
        #expect(hand.tilt.isStill && hand.poses[before...].allSatisfy { $0 == left }, "it glided from \(left) to \(hand.tilt.pose)")
    }

    @Test("A slow turn and one of less than a degree do nothing")
    func littleIsNothing() {
        var hand = Hand()
        for _ in 0..<1_200 { hand.go(right: 1.4, up: 0, answers: true) }
        #expect(hand.poses.allSatisfy { $0 == .rest })
        hand.turn(right: 0.9, up: 0, in: 0.2)
        hand.hold(1)
        hand.turn(right: -0.9, up: 0, in: 0.2)
        #expect(hand.poses.allSatisfy { $0 == .rest })
    }

    @Test("Turned back the photo is where it was, and at the hand's pace nothing jumps")
    func thereAndBack() {
        var hand = Hand()
        hand.turn(right: 10, up: 4, in: 0.5)
        hand.hold(0.4)
        #expect(abs(hand.tilt.pose.x) > 0.5 * Self.most)
        hand.turn(right: -10, up: -4, in: 0.5)
        hand.hold(0.6)
        #expect(abs(hand.tilt.pose.x) < 0.06 * Self.most && abs(hand.tilt.pose.y) < 0.06 * Self.most, "\(hand.tilt.pose)")
        #expect(hand.jump < 0.06 * Self.most, "\(hand.jump / Self.most)")
    }

    @Test("However fast the hand is, the eye never goes past its place and never jumps")
    func neverPast() {
        var hand = Hand()
        // Forty degrees within two pictures: the iPhone was knocked.
        for _ in 0..<2 { hand.go(right: 1_200, up: 0, answers: true) }
        hand.hold(1)
        let ways = hand.poses.map { -$0.x }
        #expect(zip(ways, ways.dropFirst()).allSatisfy { $0 <= $1 + 1e-12 } && ways[ways.count - 1] <= Self.most, "it swung back")
        #expect(hand.jump < 0.15 * Self.most, "\(hand.jump / Self.most)")
        var random = SplitMix64(seed: 220)
        for _ in 0..<40 {
            var hand = Hand()
            for _ in 0..<12 {
                hand.turn(right: .random(in: -40...40, using: &random), up: .random(in: -40...40, using: &random), in: .random(in: 0.2...1.5, using: &random))
                if Bool.random(using: &random) { hand.hold(.random(in: 0...1, using: &random)) }
            }
            #expect(hand.poses.allSatisfy { abs($0.x) <= Self.most && abs($0.y) <= Self.most * PhotoTilt.upright }, "past its farthest place")
            #expect(hand.jump < 0.15 * Self.most, "\(hand.jump / Self.most)")
        }
    }

    @Test("On the couch the middle comes along: the photo answers at once when the hand turns back")
    func theMiddleComesAlong() {
        var hand = Hand()
        hand.turn(up: 70, in: 1.2)
        hand.hold(0.6)
        let lying = hand.tilt.pose.y
        #expect(abs(lying) <= Self.most * PhotoTilt.upright && hand.tilt.isStill)
        hand.turn(up: -8, in: 0.4)
        hand.hold(0.5)
        #expect(abs(hand.tilt.pose.y - lying) > 0.1 * Self.most, "it had to be turned all the way back: \(hand.tilt.pose.y) \(lying)")
        // Small turns about the new posture bring the middle there.
        for _ in 0..<12 {
            hand.turn(up: 6, in: 0.5)
            hand.turn(up: -6, in: 0.5)
            hand.hold(0.5)
        }
        #expect(abs(hand.tilt.pose.y) < abs(lying) / 2, "\(hand.tilt.pose.y) of \(lying)")
    }

    @Test("Flat on a table it stands as it was taken; taken up it answers once the hand is at rest")
    func flatOnATable() {
        var hand = Hand()
        hand.turn(right: 12, in: 0.4)
        hand.flat = -0.999
        hand.hold(0.45)
        #expect(hand.tilt.pause == .flat && hand.tilt.pose == .rest && hand.tilt.isStill, "\(hand.tilt.pose)")
        hand.turn(right: 9, up: 3, in: 0.4)
        #expect(hand.tilt.pose == .rest)
        hand.flat = -0.7
        hand.turn(up: 45, in: 0.8)
        #expect(hand.tilt.pose == .rest, "the photo came up with the iPhone")
        hand.hold(0.8)
        #expect(hand.tilt.pause == nil && hand.tilt.pose == .rest)
        hand.turn(right: 12, in: 0.4)
        #expect(hand.tilt.pose.x < -0.3 * Self.most)
        // Over one's face, on one's back, it is no table.
        hand.flat = 0.99
        hand.hold(1)
        #expect(hand.tilt.pause == nil)
    }

    @Test("Walking or on a bus it fades out after three seconds and comes back after a second's rest")
    func swaying() throws {
        var hand = Hand()
        hand.shaken = 0.14
        hand.sway(4, often: 0.9, for: 2.6)
        #expect(hand.tilt.pause == nil)
        hand.sway(4, often: 0.9, for: 1.2)
        #expect(hand.tilt.pause == .swaying)
        let before = hand.poses.count
        hand.sway(4, often: 0.9, for: 30)
        #expect(hand.tilt.pause == .swaying && hand.poses[(before + 20)...].allSatisfy { $0 == .rest }, "it goes on swaying")
        hand.hold(0.9)
        #expect(hand.tilt.pause == .swaying)
        hand.hold(0.7)
        #expect(hand.tilt.pause == nil && hand.tilt.pose == .rest)
        hand.turn(right: 12, in: 0.4)
        #expect(hand.tilt.pose.x < -0.3 * Self.most)
        #expect(hand.jump < 0.15 * Self.most)
    }

    @Test("Who plays with it in a quiet hand has ten seconds, and any pause begins them anew")
    func playing() {
        var hand = Hand()
        hand.sway(9, often: 0.5, for: 9)
        #expect(hand.tilt.pause == nil)
        hand.sway(9, often: 0.5, for: 2)
        #expect(hand.tilt.pause == .swaying)
        hand = Hand()
        for _ in 0..<12 {
            hand.sway(9, often: 0.5, for: 4)
            hand.hold(0.5)
            #expect(hand.tilt.pause == nil)
        }
    }

    @Test("A touch, scrolling and the show let it come to rest within 0.42 s, and the posture then is the middle")
    func aTouchLetsItRest() {
        for angle in [4.0, 17, 60] {
            var hand = Hand()
            hand.turn(right: angle, up: -angle, in: 0.3)
            hand.hold(0.3)
            #expect(hand.tilt.pose != .rest)
            hand.hold(0.42, answers: false)
            #expect(hand.tilt.pose == .rest && hand.tilt.isStill, "\(angle): \(hand.tilt.pose)")
            hand.turn(right: 25, in: 0.5, answers: false)
            #expect(hand.tilt.pose == .rest)
            hand.hold(2)
            #expect(hand.tilt.pose == .rest && hand.tilt.pause == nil, "it moved by itself")
        }
    }

    @Test("Without readings, after a while without them, and with nonsense it stands still")
    func withoutReadings() {
        var hand = Hand(rested: false)
        for _ in 0..<60 { hand.tilt.step(nil, seconds: 1 / 60.0) }
        #expect(hand.tilt.pose == .rest && hand.tilt.pause == .fresh && hand.tilt.isStill)
        hand.hold(0.5)
        hand.turn(right: 12, in: 0.4)
        // The app was away: the hand is somewhere else now.
        hand.time += 40
        hand.turn(right: 30, in: 0.3)
        hand.hold(0.5)
        #expect(hand.tilt.pose == .rest)
        for bad in [Reading(time: .nan), Reading(time: hand.time + 1, turnsUp: .infinity), Reading(time: hand.time - 5, turnsRight: 300)] {
            hand.tilt.step(bad, seconds: 1 / 60.0)
            hand.tilt.step(nil, seconds: .nan)
        }
        #expect(hand.tilt.pose == .rest)
    }

    @Test("The same at 30, 60 and 120 pictures a second")
    func anyPace() {
        let ends = [30.0, 60, 120].map { rate -> FilmSwing.Pose in
            var hand = Hand(rested: false)
            hand.step = 1 / rate
            hand.hold(0.5)
            hand.turn(right: 11, up: 5, in: 0.6)
            hand.hold(0.1)
            return hand.tilt.pose
        }
        for end in ends { #expect(abs(end.x - ends[1].x) < 0.03 * Self.most && abs(end.y - ends[1].y) < 0.03 * Self.most, "\(ends)") }
    }

    /// An iPhone's own photos, upright and on their side, answer with the whole strength Fuchs has seen; only long narrow ones with less.
    @Test("The agreed strength is the same for an iPhone's photos")
    func theSameStrength() {
        for (width, height) in [(675, 900), (900, 675), (900, 506), (900, 900)] {
            let swing = FilmSwing(width: width, height: height, depth: (0..<width * height).map { Float($0 % 97) / 97 }), eye = PhotoTilt.eye(SIMD2(17, 9))
            #expect(swing.answers(eye) == eye, "\(width) × \(height)")
        }
        let narrow = FilmSwing(width: 400, height: 900, depth: [Float](repeating: 0, count: 360_000)), eye = PhotoTilt.eye(SIMD2(17, 0))
        #expect(abs(narrow.answers(eye).x) < 0.8 * abs(eye.x) && abs(narrow.answers(eye).x) > 0.5 * abs(eye.x))
    }

    @Test("Whichever way it is tilted the photo's border stays outside")
    func theBorderStaysOutside() {
        for aspect in [3.0 / 4, 9.0 / 16, 4.0 / 3, 16.0 / 9, 1, 2.6] {
            let wide = aspect >= 1, size = (width: wide ? 1_000 : Int(1_000 * aspect), height: wide ? Int(1_000 / aspect) : 1_000)
            let crop = TravelStageCrop(aspect: aspect, shape: 400 / 499.5, usual: (0.5, 0.2), faces: [], air: FilmSwing.air)
            for share in [0.0, 0.35, 1] {
                // The thing it keeps looking at is as near or as far as it can be.
                let swing = FilmSwing(width: size.width, height: size.height, depth: [Float](repeating: Float(share), count: size.width * size.height))
                let window = PhotoPair.Rect(x: crop.left, y: crop.top, width: crop.width, height: crop.height), stage = (width: 402.0, height: 502.0)
                let photo = swing.lies(on: stage, window: window, shot: TravelStageShow.Shot(photo: 0, side: 0, strength: 0))
                for (right, up) in [(90.0, 0.0), (-90, 0), (0, 90), (0, -90), (90, 90), (-90, 90), (90, -90), (-90, -90), (6, 3)] {
                    let lines = swing.lines(swing.answers(PhotoTilt.eye(SIMD2(right, up))), photo: photo, size: stage)
                    for (u, v) in [(0.0, 0.0), (1, 0), (0, 1), (1, 1), (0.5, 0), (0.5, 1), (0, 0.5), (1, 0.5)] {
                        for near in [0.0, 0.5, 1] {
                            let place = lines.place(u, v, near: near)
                            let isInside = min(place.x, place.y) > -0.004 && max(place.x, place.y) < 1.004
                            #expect(isInside, "\(aspect) \(share) \(right) \(up) \(u) \(v) \(near): \(place)")
                        }
                    }
                }
            }
        }
    }
}
