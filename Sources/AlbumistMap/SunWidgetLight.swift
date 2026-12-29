import Foundation

/// How the light of the sun widget is at one time of day (A254, E30-203): what becomes of the photo's sky and land, and how the sun shines.
/// Worked out in light, not in screen values: 1 is white, a sun is brighter. The numbers come from the draft Fuchs saw on 29.12.2026.
public struct SunWidgetLight: Hashable, Sendable {
    /// The four looks of a day; what lies between two is a mix of both.
    public enum Look: String, Codable, Hashable, Sendable, CaseIterable {
        case dawn, day, dusk, night
    }

    /// The sun's colors above and below, its glow and the ink of the date, all as light.
    var above: SIMD3<Float>, below: SIMD3<Float>, glow: SIMD3<Float>
    /// How bright the sun is, how far it lights the sky, how thick the haze before the land is, how much clouds and warm air veil it.
    var power: Float, shine: Float, haze: Float, veil: Float
    /// How many points down from its edge the land lies in haze, how soft the sun's edge is (a point's share), how flat the sun is.
    var hazeDepth: Float, edge: Float, flat: Float
    /// How much cloud stands before the sun's lower half, and the glare of eye and lens.
    var bank: Float, glare: Float

    static func look(_ look: Look) -> SunWidgetLight {
        switch look {
        case .dawn:
            SunWidgetLight(above: color(0xFFF0C4), below: color(0xFFA268), glow: color(0xFFA766), power: 3.4, shine: 0.85, haze: 1.15, veil: 0.5,
                           hazeDepth: 20, edge: 0.62, flat: 0.965, bank: 0, glare: 1)
        case .day:
            SunWidgetLight(above: color(0xFFFDF6), below: color(0xFFFBF0), glow: color(0xFFF8EC), power: 2.2, shine: 0.5, haze: 0.45, veil: 0.15,
                           hazeDepth: 26, edge: 0.075, flat: 1, bank: 0.75, glare: 1)
        case .dusk:
            SunWidgetLight(above: color(0xFFEBB0), below: color(0xFF8A48), glow: color(0xFF9845), power: 3.4, shine: 0.85, haze: 0.8, veil: 0.7,
                           hazeDepth: 14, edge: 0.62, flat: 0.965, bank: 0, glare: 1)
        case .night:
            SunWidgetLight(above: color(0xFFF4DE), below: color(0xFFF4DE), glow: color(0xC4D0EC), power: 1.18, shine: 0.5, haze: 0.05, veil: 0,
                           hazeDepth: 14, edge: 0.62, flat: 1, bank: 0, glare: 0.75)
        }
    }

    func mixed(with other: SunWidgetLight, _ share: Float) -> SunWidgetLight {
        func mix(_ a: Float, _ b: Float) -> Float { a * (1 - share) + b * share }
        func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> { a * (1 - share) + b * share }
        return SunWidgetLight(above: mix(above, other.above), below: mix(below, other.below), glow: mix(glow, other.glow), power: mix(power, other.power),
                              shine: mix(shine, other.shine), haze: mix(haze, other.haze), veil: mix(veil, other.veil),
                              hazeDepth: mix(hazeDepth, other.hazeDepth), edge: mix(edge, other.edge), flat: mix(flat, other.flat),
                              bank: mix(bank, other.bank), glare: mix(glare, other.glare))
    }

    /// A color of the screen (0xRRGGBB) as light.
    static func color(_ hex: Int) -> SIMD3<Float> {
        SIMD3(linear(Float((hex >> 16) & 255) / 255), linear(Float((hex >> 8) & 255) / 255), linear(Float(hex & 255) / 255))
    }

    static func linear(_ value: Float) -> Float { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
    static func screen(_ light: Float) -> Float { light <= 0.0031308 ? light * 12.92 : 1.055 * pow(light, 1 / 2.4) - 0.055 }
    /// How bright a color of the screen is, as light.
    static func luminance(_ color: SIMD3<Float>) -> Float { shade(SIMD3(linear(color.x), linear(color.y), linear(color.z))) }
    static func shade(_ light: SIMD3<Float>) -> Float { light.x * 0.2126 + light.y * 0.7152 + light.z * 0.0722 }
}

/// What a photo's light says, and what each look makes of it.
struct SunWidgetGrade: Sendable {
    /// Middle light of the sky near the sun, of the land, and the land's brightest twentieth; how blue the sky is (0 grey, 1 deep blue).
    let sky: Float, land: Float, highlights: Float, blue: Float
    let sunX: Float, sunY: Float, radius: Float, height: Float

    /// The sky's light at dusk.
    static let duskSky: Float = 0.27
    /// The sky's light at noon: a white sky darker than a blue one, as otherwise the sun is lost in it.
    var daySky: Float { 0.34 + 0.18 * min(max(blue / 0.5, 0), 1) }

    /// One point of the sky (`before` false) or of the land in `look`. `near`: how bright the sky around it is; `x`, `y`: its place in points.
    func graded(_ light: SIMD3<Float>, look: SunWidgetLight.Look, near: Float, distance: Float, y: Float) -> (sky: SIMD3<Float>, land: SIMD3<Float>) {
        switch look {
        case .dawn, .dusk:
            let calm = light * calmed(near), bright = SunWidgetLight.shade(calm)
            let low = min(max(1 - (sunY - y) / (1.4 * height), 0), 1) * exp(-max(distance - radius, 0) / (4 * radius))
            let warm = min(max((blue + 0.10) / 0.75, 0), 1) * (0.25 + 0.75 * low)
            let gain = min(max(Self.duskSky / max(sky, 0.001), 0.25), 1.5)
            var up = (calm * (1 - warm) + SIMD3<Float>(1.75, 0.86, 0.40) * (bright * warm)) * gain * SIMD3(1.03, 0.98, 0.94)
            let dim = min(min(max(0.22 * Self.duskSky / max(land, 0.001), 0.12), 0.95), 0.17 / max(highlights, 0.17))
            var down = calm * dim * (1.25 - 0.35 * exp(-distance / (2.2 * radius)))
            down = (down * 0.62 + SIMD3(repeating: SunWidgetLight.shade(down) * 0.38)) * SIMD3(1.12, 0.94, 0.80)
            if look == .dawn {
                up = up * SIMD3(1.039, 1.049, 1.166)
                down = down * SIMD3(0.96, 0.99, 1.12)
            }
            return (up, down)
        case .day:
            return (light * min(max(daySky / max(sky, 0.001), 0.4), 1.25), light * min(max(0.34 / max(highlights, 0.001), 0.45), 1))
        case .night:
            let calm = light * calmed(near), height = min(max(y / max(sunY + radius, 1), 0), 1.3)
            let clouds = pow(min(max(SunWidgetLight.shade(calm) / max(sky, 0.001), 0.25), 2), 1.1)
            let up = (SIMD3<Float>(0.30, 0.52, 1) + SIMD3(0.16, 0.14, 0) * height) * (0.070 * (0.40 + 0.80 * height) * clouds)
            let dim = min(min(max(0.020 / max(land, 0.001), 0.008), 0.35), 0.085 / max(highlights, 0.085)), down = calm * dim
            return (up, (down * 0.30 + SIMD3(repeating: SunWidgetLight.shade(down) * 0.70)) * SIMD3(0.55, 0.80, 1.25))
        }
    }

    /// Blown out patches come down to the rest of the sky.
    private func calmed(_ near: Float) -> Float { pow(min(1, (1.25 * sky + 0.06) / max(near, 0.001)), 0.8) }
}
