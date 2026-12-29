import Foundation

/// From light to the screen like a film: the photo's tones stay, what is brighter bends softly, orange turns yellow and yellow white.
struct SunWidgetTone: Sendable {
    static let shared = SunWidgetTone()
    /// Screen values for light from 0 to 4, denser in the dark.
    private let values: [Float]

    private init() {
        values = (0...4096).map { step in
            let root = Float(step) / 4096 * 2, light = root * root, knee: Float = 0.62
            return SunWidgetLight.screen(light < knee ? light : knee + (1 - knee) * (1 - exp(-(light - knee) / (1 - knee) * 0.92)))
        }
    }

    func shown(_ light: SIMD3<Float>, _ grain: Float) -> SIMD3<Float> {
        let color = SIMD3(value(light.x), value(light.y), value(light.z)), bright = SunWidgetLight.shade(color)
        let noise = grain * 0.004 * (0.45 + 1.1 * max(bright * (1.02 - bright), 0).squareRoot())
        return (color + SIMD3(repeating: noise)).clamped(lowerBound: SIMD3(repeating: 0), upperBound: SIMD3(repeating: 1))
    }

    private func value(_ light: Float) -> Float {
        let at = min(max(light, 0).squareRoot() * 2048, 4095.99), first = Int(at), part = at - Float(first)
        return values[first] * (1 - part) + values[first + 1] * part
    }
}

/// Even random numbers around 0 with a spread of 1, always the same ones.
enum SunWidgetNoise {
    static let grain: [Float] = values(128 * 128, seed: 9)
    /// The veils before the sun, 1.2 times as wide and high as the sun itself.
    static let veil = veils(seed: 40)

    static func veils(seed: UInt64) -> FilmPlane {
        let long = plane(96, 96, across: 17, down: 1.2, seed: seed).values, wide = plane(96, 96, across: 30, down: 2.7, seed: seed + 1).values
        return FilmPlane(width: 96, height: 96, values: long.indices.map { min(max(long[$0] * 0.6 + wide[$0] * 0.7 - 0.25, 0), 2.2) })
    }

    static func values(_ count: Int, seed: UInt64) -> [Float] {
        var state = seed &* 0x9E37_79B9_7F4A_7C15 &+ 0x1234_5678_9ABC_DEF1
        func next() -> Float {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return (Float(state >> 40) + 0.5) / Float(1 << 24)
        }
        return (0..<count).map { _ in (-2 * log(next())).squareRoot() * cos(2 * .pi * next()) }
    }

    static func line(_ count: Int, seed: UInt64) -> [Float] {
        let raw = values(count, seed: seed)
        return raw.indices.map { raw[max($0 - 1, 0)] * 0.25 + raw[$0] * 0.5 + raw[min($0 + 1, count - 1)] * 0.25 }
    }

    /// Random clouds, `across` and `down` points large.
    static func plane(_ width: Int, _ height: Int, across: Double, down: Double, seed: UInt64) -> FilmPlane {
        // Softened in one direction at a time: a plane squeezed so that both are alike.
        let narrow = max(Int((Double(width) * down / across).rounded(.up)), 4)
        var plane = FilmPlane(width: narrow, height: height, values: values(narrow * height, seed: seed)).softened(down).scaled(to: width, height)
        let middle = plane.values.reduce(0, +) / Float(plane.values.count)
        let spread = (plane.values.reduce(0) { $0 + ($1 - middle) * ($1 - middle) } / Float(plane.values.count)).squareRoot()
        for index in plane.values.indices { plane.values[index] = (plane.values[index] - middle) / max(spread, 0.0001) }
        return plane
    }
}

func simdMin(_ a: SIMD3<Float>, _ most: Float) -> SIMD3<Float> { a.replacing(with: most, where: a .> SIMD3(repeating: most)) }
func simdMax(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> { a.replacing(with: b, where: b .> a) }
