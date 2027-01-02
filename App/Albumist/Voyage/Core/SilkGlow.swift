#if ALBUMIST_OWNER
import Foundation

/// The silk's own light (A299): „ganz leicht und mystisch leuchten“, „das Mystische, ruhige“ (Fuchs, 2 January 2027). It shines faintly from within and
/// lights whatever it lies on; and now and then a brighter light runs along it, as through a glass thread.
struct SilkGlow: Hashable, Sendable {
    /// How much of all that there is: 1 the usual, 0 none.
    var much = 1.0
    var runs: [Run] = []

    /// A light that runs along it. Far away, where the silk is fine, it needs longer for the same way: so the eye sees how far away that is.
    struct Run: Hashable, Sendable {
        /// Where it is: 0 at the way's first point, 1 at its last one.
        var at: Double
        var strength = 1.0
        /// It runs towards the last point; else towards the first one.
        var isForward = true
        /// How long its tail is: 1 the usual. Where the silk is short and thick it would light all of it at once.
        var long = 1.0

        /// The same light on a silk that is laid the other way round.
        var turned: Run { Run(at: 1 - at, strength: strength, isForward: !isForward, long: long) }

        /// How far it reaches before itself and behind itself, in thicknesses of the silk: a small head, a long tail.
        static let head = 6.0
        static let tail = 21.0
        /// How much brighter it is there than the silk beside it.
        static let bright = 2.6
    }

    /// The light of a point of the silk without any that runs.
    static func calm(_ light: Double) -> Double { 0.62 + 0.38 * min(max(light, 0), 1) }
}

extension SilkWay {
    /// How much light comes from each of its points: none from deep behind somebody, or it would shine through a face.
    func shining(_ glow: SilkGlow) -> [Double] {
        guard glow.much > 0, !points.isEmpty else { return points.map { _ in 0 } }
        func comes(_ point: SilkPoint) -> Double { glow.much * (1 - min(max(point.hidden, 0), 1) * point.deep) }
        guard !glow.runs.isEmpty else { return points.map { SilkGlow.calm($0.light) * comes($0) } }
        let gone = depths, whole = gone[gone.count - 1]
        return zip(points, gone).map { point, here in
            comes(point) * glow.runs.reduce(SilkGlow.calm(point.light)) { light, run in
                let off = (here - run.at * whole) * (run.isForward ? 1 : -1)
                let near = off > 0 ? exp(-pow(off / SilkGlow.Run.head, 2)) : exp(-pow(-off / (SilkGlow.Run.tail * run.long), 1.5))
                return light + SilkGlow.Run.bright * run.strength * near
            }
        }
    }

    /// How far along each point is, in thicknesses of the silk: what is fine is far away.
    var depths: [Double] {
        var gone = [0.0]
        gone.reserveCapacity(points.count)
        for (one, next) in zip(points, points.dropFirst()) {
            gone.append(gone[gone.count - 1] + hypot(next.x - one.x, next.y - one.y) / ((one.width + next.width) / 2 + 3))
        }
        return gone
    }
}

/// A small light of its own: the full stop as the silk touches it, or the tip that runs ahead into the dark.
struct SilkSpark: Hashable, Sendable {
    var place: SIMD2<Double>
    /// How far around it its light is still seen well, in points.
    var reach: Double
    /// 1: as bright as it ever gets.
    var strength: Double
}

/// One of the many small lamps the light of the silk is made of, for what lies around it: the chip adds them up (`SilkGlowShader`).
struct SilkLamp: Hashable, Sendable {
    /// Where it is, how far it lights what lies near, and how much light it has; in points.
    var near: SIMD4<Float>
    /// How much of it lies behind what stands in front, how far it shines into the haze, and how much light it has for that.
    var far: SIMD4<Float>

    /// So far apart they stand, in shares of how far each of them reaches: closer ones are not seen.
    static let apart = 0.75
    /// More than these are never asked of the chip.
    static let most = 480
}

extension SilkWay {
    /// Its light as lamps: each stands for a stretch of the silk, where the middle of that stretch's light is. What is beside the screen is left out.
    func lamps(_ glow: SilkGlow, solid: Double = 1, part: ClosedRange<Int>? = nil, on size: SIMD2<Double>) -> [SilkLamp] {
        let shining = shining(glow), first = max(part?.lowerBound ?? 0, 0), last = min(part?.upperBound ?? .max, points.count - 1)
        guard glow.much > 0, solid > 0, first < last else { return [] }
        var made: [SilkLamp] = [], much = 0.0, spot = SIMD2(0.0, 0), hidden = 0.0, wide = 0.0, long = 0.0
        for index in first..<last {
            let one = points[index], next = points[index + 1], way = hypot(next.x - one.x, next.y - one.y)
            let light = shining[index] * one.alpha * way * solid
            (much, spot, hidden) = (much + light, spot + SIMD2(one.x + next.x, one.y + next.y) / 2 * light, hidden + min(max(one.hidden, 0), 1) * light)
            (wide, long) = (wide + (one.width + 0.5 * one.blur) * light, long + way)
            let here = one.width + 0.5 * one.blur
            guard long >= Self.near(here) * SilkLamp.apart || index == last - 1 else { continue }
            defer { (much, spot, hidden, wide, long) = (0, SIMD2(0, 0), 0, 0, 0) }
            guard much > 0.004 * long else { continue }
            let (place, thick) = (spot / much, wide / much), far = min(max(3.2 * thick + 16, 18), 70), edge = 4 * far
            guard place.x > -edge, place.y > -edge, place.x < size.x + edge, place.y < size.y + edge else { continue }
            let behind = hidden / much
            made.append(SilkLamp(near: SIMD4(Float(place.x), Float(place.y), Float(Self.near(thick)), Float(much)),
                                 far: SIMD4(Float(behind), Float(far), Float(much * (1 - 0.5 * behind)), 0)))
        }
        return made
    }

    /// How far silk of this thickness lights what lies near it.
    private static func near(_ width: Double) -> Double { min(max(2.4 * width + 4, 6), 36) }
}

extension VoyagePicture {
    /// All the light in it, for the photos and the haze.
    func lamps(on size: SIMD2<Double>) -> [SilkLamp] {
        let silk = threads.flatMap { $0.way.lamps($0.glow, solid: $0.solid, part: $0.part, on: size) }
        let lights = sparks.filter { $0.strength > 0.002 }.map { spark in
            let near = 1.3 * spark.reach, much = 4.8 * near * spark.strength
            return SilkLamp(near: SIMD4(Float(spark.place.x), Float(spark.place.y), Float(near), Float(much)),
                            far: SIMD4(0, Float(3 * spark.reach), Float(0.8 * much), 0))
        }
        return Array((lights + silk).prefix(SilkLamp.most))
    }
}
#endif
