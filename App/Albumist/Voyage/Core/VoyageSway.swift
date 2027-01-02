#if ALBUMIST_OWNER
import Foundation

/// How the thread answers the finger: it tightens between two photos, runs through the fingers, swings a little when it is let go and comes to rest.
struct VoyageSway: Hashable, Sendable {
    init() {}

    /// How tight it is: 0 as it lies in the photo, 1 straight.
    private(set) var pull = 0.0
    private var pullSpeed = 0.0
    /// How far it lags behind the photos, in points.
    private(set) var lag = 0.0
    private var lagSpeed = 0.0
    /// The finger on the screen, and how firmly it holds the thread.
    private(set) var finger = SIMD2<Double>(0, 0)
    private(set) var hold = 0.0
    private var holdSpeed = 0.0

    var rests: Bool {
        abs(pull) < 0.002 && abs(pullSpeed) < 0.02 && abs(lag) < 0.05 && abs(lagSpeed) < 0.5 && abs(hold) < 0.002 && abs(holdSpeed) < 0.02
    }

    /// Goes on by `seconds`. `place`: which photo is seen, 3.5 is halfway between two; `speed`: photos a second; `way`: so far to the right the photos
    /// went since then, in points.
    mutating func goesOn(by seconds: Double, place: Double, speed: Double, way: Double, touch: SIMD2<Double>?) {
        let between = abs(place - place.rounded()), tight = sin(.pi * min(1, between * 1.6) / 2) * 0.62
        // What it took hold of goes on with the photos, also when the finger has let go: nothing else of the thread slides through it.
        finger.x += way
        if let touch { finger = hold < 0.02 ? touch : finger + (touch - finger) * min(1, seconds * 22) }
        // In small steps of their own length: the same swing on every screen.
        var left = min(max(seconds, 0), 0.1)
        while left > 0 {
            let step = min(left, 1.0 / 240)
            left -= step
            Spring(stiff: 210, damped: 12.5).moves(&pull, &pullSpeed, to: tight, step)
            Spring(stiff: 120, damped: 11).moves(&lag, &lagSpeed, to: min(max(-speed * 7, -16), 16), step)
            Spring(stiff: 130, damped: 20).moves(&hold, &holdSpeed, to: touch == nil ? 0 : 1, step)
        }
    }

    mutating func rest() { self = VoyageSway() }

    /// The photo that is fetched hangs on it. Whoever takes the photos over then has it just as it is.
    mutating func isPulled(by arrival: VoyageArrival) { (pull, pullSpeed) = (arrival.pull, arrival.pullSpeed) }

    /// How tight it is between two photos, 0 to 1.
    var tight: Double { min(max(pull / 0.6, 0), 1) }

    /// How firmly the finger has it, 0 to 1. Only between two photos: whoever pulls the page up leaves the thread in the photo.
    var held: Double { min(max(hold, 0), 1) * VoyageGlobe.smooth(tight, 0.04, 0.72) }

    /// The finger takes the thread: the part beside it comes to the fingertip, all the way from close by and a good part of it from far, and what is held
    /// or pulled comes out of the photo towards the eye. What comes back: how well the finger has it, 0 to 1.
    func takes(_ points: inout [SilkPoint]) -> Double {
        let hold = held
        var high = 0.0, beside = 0.0
        if hold > 1e-3 {
            for point in points {
                let away = (point.x - finger.x) / 26, much = exp(-away * away)
                (high, beside) = (high + much * point.y, beside + much)
            }
        }
        let isThere = beside > 0.5, asked = isThere ? finger.y - high / beside : 0, way = Self.reach(asked) * hold, wide = 84 + 0.4 * abs(way)
        for index in points.indices {
            let away = points[index].x - finger.x, near = tight * (0.35 + 0.65 * hold * exp(-away * away / 16_900))
            points[index].y += way * exp(-away * away / (wide * wide))
            points[index].width += max(5 - points[index].width, 0) * near
            points[index].blur *= 1 - near
        }
        let left = (asked - Self.reach(asked)) / 40
        return isThere ? hold * exp(-left * left) : 0
    }

    /// So far it comes, in points.
    static func reach(_ asked: Double) -> Double {
        let far = abs(asked), near = 100.0
        return far <= near ? asked : (asked < 0 ? -1 : 1) * (near + 80 * (1 - exp((near - far) / 80)))
    }

    #if DEBUG
    /// Held at one moment, for the tests and the pictures.
    init(pull: Double, lag: Double = 0, finger: SIMD2<Double> = SIMD2(0, 0), hold: Double = 0) {
        (self.pull, self.lag, self.finger, self.hold) = (pull, lag, finger, hold)
    }
    #endif

    private struct Spring {
        var stiff: Double
        var damped: Double

        func moves(_ value: inout Double, _ speed: inout Double, to aim: Double, _ step: Double) {
            speed += ((aim - value) * stiff - speed * damped) * step
            value += speed * step
        }
    }
}
#endif
