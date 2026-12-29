import Foundation

/// The moon as it stands in the sky that night: the real near side, lit as far as its phase says, its dark side faintly by the earth, as
/// otherwise it looks like an egg.
public enum SunWidgetMoon {
    /// Days from one full moon to the next.
    static let month = 29.530589
    /// How bright the side lit by the earth alone is: just enough that the moon stays round. At 0.085 it was so bright that a date half dark and
    /// half light looked like a mistake (Mac proof 52577904335).
    static let earthshine = 0.02
    /// Where the date changes from dark to light: there both can be read equally well.
    static let edge = 0.14

    /// Days since the last full moon (0 up to `month`), from the full moon of 24 December 2026, 01:28 UTC. The mean month: up to about
    /// 14 hours off, which nobody sees.
    static func age(on date: Date) -> Double {
        let days = (date.timeIntervalSince1970 - 1_798_075_680) / 86_400
        return days - (days / month).rounded(.down) * month
    }

    /// How bright the sun lights the place `u`, `v` of the disc (-1 to 1, up and right), 0 to about 1; `z`: how far it bulges towards us.
    private static func lit(_ x: Double, _ z: Double, turn: Double) -> Double {
        max(pow(min(max((-x * sin(turn) + z * cos(turn)) / 0.62, 0), 1), 0.8) * 0.96, earthshine)
    }

    private static func disc(_ points: Int, tilt: Double, _ each: (_ at: Int, _ x: Double, _ y: Double, _ z: Double) -> Void) {
        let c = cos(tilt * .pi / 180), s = sin(tilt * .pi / 180)
        for v in 0..<points {
            for u in 0..<points {
                let a = (Double(u) + 0.5) / Double(points) * 2 - 1, b = 1 - (Double(v) + 0.5) / Double(points) * 2, x = a * c - b * s, y = a * s + b * c
                each(v * points + u, x, y, max(1 - x * x - y * y, 0).squareRoot())
            }
        }
    }

    /// The face `points` wide and high, as light (0 dark to about 1). `map`: the whole moon as light, longitude across from -180 to 180
    /// degrees, latitude down from the north pole.
    static func face(map: FilmPlane, age: Double, points: Int, tilt: Double = -14) -> FilmPlane {
        let turn = age / month * 2 * .pi
        var tones = [Float](repeating: 0, count: points * points), light = tones, bright: [Float] = []
        disc(points, tilt: tilt) { at, x, y, z in
            let across = (atan2(x, z) / (2 * .pi) + 0.5) * Double(map.width), down = (0.5 - asin(min(max(y, -1), 1)) / .pi) * Double(map.height)
            tones[at] = map.value(Float(across) - 0.5, Float(down) - 0.5)
            light[at] = Float(lit(x, z, turn: turn))
            if z > 0.3 { bright.append(tones[at]) }
        }
        bright.sort()
        let white = max(bright.isEmpty ? 1 : bright[bright.count * 85 / 100], 0.001)
        for at in tones.indices { tones[at] = (0.90 + (min(tones[at] / white, 1.35) - 0.90) * 0.72) * light[at] }
        return FilmPlane(width: points, height: points, values: tones)
    }

    /// Where the date is written dark (1) and where light (0): dark on the lit side, light on the dark one, so that it can be read in every
    /// phase, also at the new moon.
    static func ink(age: Double, points: Int, tilt: Double = -14) -> FilmPlane {
        let turn = age / month * 2 * .pi, soft = 3 / Double(points)
        var dark = [Float](repeating: 0, count: points * points)
        disc(points, tilt: tilt) { at, x, _, z in dark[at] = Float(min(max((lit(x, z, turn: turn) - edge) / soft * 0.5 + 0.5, 0), 1)) }
        return FilmPlane(width: points, height: points, values: dark)
    }
}
