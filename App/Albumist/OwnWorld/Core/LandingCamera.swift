#if ALBUMIST_OWNER
import Foundation

/// How a photo was taken, from what its own file says (A272): the way the phone was held and its lens. The direction is not in it, the
/// compass is too often wrong for that; the landscape has to tell it (`LandingMountains`, `LandingWater`).
struct LandingCamera: Hashable, Sendable {
    /// Up in degrees.
    var pitch: Double
    /// How far the top of the world leans to the left in the picture, in degrees.
    var roll: Double
    /// The focal length in lengths of the photo's long side.
    var focal: Double

    init(pitch: Double, roll: Double, focal: Double) {
        (self.pitch, self.roll, self.focal) = (pitch, roll, focal)
    }

    /// - Parameters:
    ///   - gravity: the acceleration the phone wrote into the photo (Apple's maker note 8), in the phone's own axes: right, top, towards the
    ///     person. It says nothing when the phone was being thrown about, or was not the one that took it.
    ///   - lens: the focal length as on 35 mm film. The long side carries the full width of the sensor, also in a 16:9 photo.
    ///   - tall: the upright photo is higher than wide.
    init?(gravity: [Double]?, lens: Double?, tall: Bool) {
        guard let gravity, gravity.count == 3, gravity.allSatisfy(\.isFinite), let lens, lens.isFinite, (5...400).contains(lens) else { return nil }
        let size = (gravity[0] * gravity[0] + gravity[1] * gravity[1] + gravity[2] * gravity[2]).squareRoot()
        guard (0.8...1.25).contains(size) else { return nil }
        let axes = gravity.map { $0 / size }
        // The rear camera looks along the phone's back. Upright the photo's top is the phone's top or bottom, across it is one of its sides.
        let turn: Double = (tall ? axes[1] : axes[0]) < 0 ? 1 : -1
        let right = tall ? axes[0] * turn : -axes[1] * turn, top = tall ? axes[1] * turn : axes[0] * turn
        pitch = asin(max(-1, min(1, axes[2]))) * 180 / .pi
        // The programs the rules were learned with had this the wrong way round. Turned right (30.12.2026, 231 mountain and 261 water photos, limits
        // unchanged): sure of 88 instead of 78 mountain and 59 instead of 54 water photos, of 52 instead of 50 in 11 341 wrong places.
        roll = atan2(right, -top) * 180 / .pi
        focal = lens / 43.27 * hypot(4, 3) / 4
    }

    /// Held as a rule found it: that much the phone's own word was wrong.
    func mended(_ pitch: Double, _ roll: Double) -> LandingCamera {
        LandingCamera(pitch: self.pitch - pitch, roll: self.roll + roll, focal: focal)
    }

    /// Where a point of the picture lies: degrees to the right of the camera's direction, and degrees above the horizon.
    struct Look: Hashable, Sendable {
        var aside: Double
        var up: Double
    }

    /// `x` and `y` from the photo's middle, right and down, in lengths of its long side.
    func look(x: Double, y: Double) -> Look {
        let pitch = pitch * .pi / 180, roll = roll * .pi / 180
        let across = x / focal, above = -y / focal
        let right = across * cos(roll) + above * sin(roll), top = -across * sin(roll) + above * cos(roll)
        let ahead = cos(pitch) - top * sin(pitch), height = sin(pitch) + top * cos(pitch)
        return Look(aside: atan2(right, ahead) * 180 / .pi, up: atan2(height, hypot(right, ahead)) * 180 / .pi)
    }
}
#endif
