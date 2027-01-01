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

    /// Goes on by `seconds`. `place`: which photo is seen, 3.5 is halfway between two; `speed`: photos a second.
    mutating func goesOn(by seconds: Double, place: Double, speed: Double, touch: SIMD2<Double>?) {
        let between = abs(place - place.rounded()), tight = sin(.pi * min(1, between * 1.6) / 2) * 0.62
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

    /// Through the fingers: the thread close to them comes over, so far up, in points.
    func gives(to spot: SIMD2<Double>) -> Double {
        guard hold > 1e-3 else { return 0 }
        let away = spot - finger
        return away.y * exp(-(away.x * away.x) / 9_800) * exp(-(away.y * away.y) / 48_000) * 0.5 * hold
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
