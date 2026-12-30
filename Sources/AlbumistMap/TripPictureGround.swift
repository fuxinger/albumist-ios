import Foundation

/// What lies under the words of a trip's picture: a dark tone out of the lower half of its photo, and how thick it lies over the photo, so
/// that the words are readable on a white photo too.
public struct TripPictureGround: Equatable, Sendable {
    public var red: Double, green: Double, blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// The film's night blue, without a photo or for one that cannot be read.
    public static let night = TripPictureGround(red: 16 / 255, green: 35 / 255, blue: 42 / 255)
    /// `FilmStyle.warm`, the small line's colour.
    static let warm = TripPictureGround(red: 1, green: 204 / 255, blue: 133 / 255)
    /// How light the ground is and how strong its colour at most, in hue, lightness and saturation.
    static let lightness = 0.095, saturation = 0.38

    /// The tone of a photo from pixels of its lower half (`rgba`, four bytes each): the strong colours count most, a grey sea of fog stays
    /// grey.
    public init(rgba: [UInt8]) {
        var sum = (red: 0.0, green: 0.0, blue: 0.0, weight: 0.0)
        for start in stride(from: 0, to: rgba.count - 3, by: 4) {
            let red = Double(rgba[start]) / 255, green = Double(rgba[start + 1]) / 255, blue = Double(rgba[start + 2]) / 255
            let weight = 0.05 + Self.hls(red, green, blue).saturation
            sum.red += red * weight
            sum.green += green * weight
            sum.blue += blue * weight
            sum.weight += weight
        }
        guard sum.weight > 0 else {
            self = .night
            return
        }
        let mean = Self.hls(sum.red / sum.weight, sum.green / sum.weight, sum.blue / sum.weight)
        self = Self.colour(hue: mean.hue, lightness: Self.lightness, saturation: min(mean.saturation, Self.saturation))
    }

    /// The veil's steps from its top (`location` in points) to where nothing of the photo is left. `title`: the height of the name's lines.
    public static func veil(title: Double) -> [(location: Double, opacity: Double)] {
        [(0, 0), (52, 0.36), (110, 0.886), (130, 0.90), (title + 144, 1)]
    }

    /// Where the veil begins over the block of numbers and route (`TripPictureLayout`).
    public static func veilStart(block: Double, title: Double) -> Double { block - title - 138 }

    /// The veil's opacity `down` points under its top.
    static func opacity(_ down: Double, title: Double) -> Double {
        let steps = veil(title: title)
        for (a, b) in zip(steps, steps.dropFirst()) where down <= b.location {
            return a.opacity + (b.opacity - a.opacity) * max(0, down - a.location) / (b.location - a.location)
        }
        return 1
    }

    /// How well the small line is read (WCAG contrast) where the veil has this opacity over a white photo, the worst there is.
    func contrastOverWhite(opacity: Double) -> Double {
        func over(_ part: Double) -> Double { part * opacity + 1 - opacity }
        return Self.contrast(Self.warm, TripPictureGround(red: over(red), green: over(green), blue: over(blue)))
    }

    static func contrast(_ a: TripPictureGround, _ b: TripPictureGround) -> Double {
        func light(_ colour: TripPictureGround) -> Double {
            func linear(_ part: Double) -> Double { part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(colour.red) + 0.7152 * linear(colour.green) + 0.0722 * linear(colour.blue)
        }
        let first = light(a), second = light(b)
        return (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }

    /// Hue, lightness and saturation, each 0 to 1.
    struct Tone: Equatable {
        var hue = 0.0, lightness = 0.0, saturation = 0.0
    }

    static func hls(_ red: Double, _ green: Double, _ blue: Double) -> Tone {
        let top = max(red, green, blue), bottom = min(red, green, blue), spread = top - bottom, light = (top + bottom) / 2
        guard spread > 1e-9 else { return Tone(lightness: light) }
        let saturation = light <= 0.5 ? spread / (top + bottom) : spread / (2 - top - bottom)
        let sixth = top == red ? (green - blue) / spread : top == green ? 2 + (blue - red) / spread : 4 + (red - green) / spread
        return Tone(hue: (sixth / 6 + 1).truncatingRemainder(dividingBy: 1), lightness: light, saturation: saturation)
    }

    static func colour(hue: Double, lightness: Double, saturation: Double) -> TripPictureGround {
        let high = lightness <= 0.5 ? lightness * (1 + saturation) : lightness + saturation - lightness * saturation, low = 2 * lightness - high
        func part(_ shift: Double) -> Double {
            let hue = (hue + shift + 1).truncatingRemainder(dividingBy: 1)
            if hue < 1.0 / 6 { return low + (high - low) * hue * 6 }
            if hue < 0.5 { return high }
            return hue < 2.0 / 3 ? low + (high - low) * (2.0 / 3 - hue) * 6 : low
        }
        return TripPictureGround(red: part(1.0 / 3), green: part(0), blue: part(-1.0 / 3))
    }
}
