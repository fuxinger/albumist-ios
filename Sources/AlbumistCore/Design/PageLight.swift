import Foundation

/// The dark mode's light (draft „Licht aus den Fotos“, Fuchs 24.12.2026): a page's large photo shines onto the page, right
/// at the photo the brightest, calm and nearly black `reach` points further on. Only in dark mode, only from a large photo
/// (start page, a trip, a country), never with Increase Contrast, never from a hidden preview.
///
/// How it is made (`edge`): from the photo's 24 × 24 pixels that `PhotoTint` reads too.
/// - The colour comes from the half of the photo that lies at this edge, by `PhotoTint`'s twelve sectors; from the whole
///   photo when that half has none; without any the light is silver.
/// - Dark yellow and brown look dirty as light: they become copper, never olive (`hue(of:)`).
/// - Each part of the edge shines as strongly as the photo is light there, and never clearly lighter than the photo: a photo
///   of the night keeps a night around it.
/// - The falloff is a square: strong near the photo, gone without an edge.
/// - Half a step of noise, the same every time, keeps stripes away.
///
/// Not to be mixed up with `PhotoLight`, how much of its own light a photo itself may show.
/// The words on it: near the photo the primary label and `Theme.secondaryText`; `.noteText` and the accent only a line further
/// on (`wordsBegin`, `notesBegin`).
public struct PageLight: Hashable, Sendable {
    public enum Edge: Sendable { case top, bottom }

    /// RGBA bytes, `width` × `height`, row by row, opaque. The first row lies at the photo.
    public var rgba: [UInt8]
    public var width: Int
    public var height: Int

    /// The light's end: the pages' ground in dark mode.
    public static let ground = ThemeColors.groundDark
    /// How far the light reaches, in points.
    public static let reach = 300.0
    /// Words on the light begin this far from the photo, in points: closer a bright photo's rim is too light for them.
    /// The app's pages leave 16 (`Theme.Spacing.l`).
    public static let wordsBegin = 14.0
    /// `.noteText` and the accent hold only from here on: under a title.
    public static let notesBegin = 44.0
    /// What they keep there (WCAG AA for text).
    public static let textContrast = 4.5
    /// `Theme.secondaryText` in dark mode.
    public static let secondaryText = SRGB(red: 0.78, green: 0.78, blue: 0.81)

    /// The light beside `edge` of a photo given as RGBA bytes (`PhotoTint.from`), small, to be drawn as wide as the photo and
    /// `reach` high: nil when the bytes are not such an image.
    public static func edge(_ edge: Edge, rgba bytes: [UInt8], width: Int, height: Int,
                            columns: Int = 12, rows: Int = 60) -> PageLight? {
        guard width > 1, height > 1, bytes.count >= width * height * 4, columns > 1, rows > 1 else { return nil }
        let photo = Pixels(bytes: bytes, width: width, height: height)
        let shine = Shine(of: photo.leading(near: edge))
        let along = photo.lightness(along: edge)
        let base = OKLab(ground)
        var noise = Noise()
        var out: [UInt8] = []
        out.reserveCapacity(columns * rows * 4)
        for row in 0..<rows {
            let distance = Double(row) / Double(rows - 1)
            let falloff = (1 - distance) * (1 - distance)
            for column in 0..<columns {
                let across = Double(column) / Double(columns - 1)
                let light = shine.colour(photo: along.value(at: across), across: across)
                var mixed = OKLab(lightness: base.lightness + (light.lightness - base.lightness) * falloff,
                                  a: base.a + (light.a - base.a) * falloff, b: base.b + (light.b - base.b) * falloff)
                mixed.lightness += Shine.rim(photo: along.value(at: across), points: distance * reach)
                let color = mixed.srgb
                for channel in [color.red, color.green, color.blue] {
                    out.append(UInt8(min(255, max(0, (channel * 255 + noise.next()).rounded(.down)))))
                }
                out.append(255)
            }
        }
        return PageLight(rgba: out, width: columns, height: rows)
    }

    /// The colour of one pixel.
    public func color(column: Int, row: Int) -> SRGB {
        let at = (row * width + column) * 4
        return SRGB(red: Double(rgba[at]) / 255, green: Double(rgba[at + 1]) / 255, blue: Double(rgba[at + 2]) / 255)
    }
}

/// The light's colour: hue and chroma from the photo, lightness from the photo's edge.
struct Shine {
    /// Oklab, `hue` in degrees.
    var hue: Double
    var chroma: Double

    /// Below this a half of the photo, or the whole, has no colour that could shine.
    static let minimumStrength = 0.02

    init(of leading: PhotoTint.Leading?) {
        guard let leading else {
            (hue, chroma) = (255, 0.010) // silver
            return
        }
        let hue = Self.hue(of: leading.hue)
        let isWarm = hue > 25 && hue < 62
        let chroma = min(isWarm ? 0.104 : 0.092, max(isWarm ? 0.060 : 0.042, leading.strength * 1.12))
        self.hue = hue
        self.chroma = hue > 100 && hue < 175 ? chroma * 0.72 : chroma
    }

    /// The photo's hue → the light's: yellow and brown (50° to 100°) become copper, yellow green becomes green.
    private static let hues: [(photo: Double, light: Double)] = [
        (0, 8), (25, 27), (50, 38), (75, 47), (100, 56), (104, 138), (125, 146), (150, 153), (200, 205), (260, 258),
        (300, 300), (360, 368),
    ]

    static func hue(of photo: Double) -> Double {
        for (from, to) in zip(hues, hues.dropFirst()) where photo <= to.photo {
            let share = (photo - from.photo) / (to.photo - from.photo)
            return (from.light + (to.light - from.light) * share).truncatingRemainder(dividingBy: 360)
        }
        return photo
    }

    /// The light right at the photo, where its edge has the lightness `photo` (Oklab): a little warmer or cooler from side to
    /// side (`across` 0…1), as light is.
    func colour(photo: Double, across: Double) -> OKLab {
        let lightness = min(0.235 + 0.215 * photo, photo + 0.08)
        let strength = chroma * min(1, max(0.55, 0.55 + 0.85 * photo))
        let turn = 9 * (across * 2 - 1) * (hue > 180 ? 1 : -1)
        let angle = (hue + turn) / 180 * Double.pi
        return OKLab(lightness: lightness, a: strength * cos(angle), b: strength * sin(angle))
    }

    /// A bright photo ends in a soft rim of light, about ten points wide.
    static func rim(photo: Double, points: Double) -> Double {
        0.20 * max(0, photo - 0.55) * exp(-points / 9)
    }
}

/// The photo's small image, read for its light.
private struct Pixels {
    var bytes: [UInt8]
    var width: Int
    var height: Int

    /// The leading colour of the half at `edge`, else of the whole photo, else nil. Snow, stone and fog count as without a
    /// colour: hardly any pixel has one, it is weak and yellowish, and the photo is light.
    func leading(near edge: PageLight.Edge) -> PhotoTint.Leading? {
        let half = height / 2
        for rows in [edge == .top ? 0..<half : half..<height, 0..<height] {
            guard let found = PhotoTint.leading(rgba: bytes, width: width, rows: rows), found.strength >= Shine.minimumStrength else { continue }
            let isPale = found.coloured < 0.42 && found.strength < 0.05 && (60..<120).contains(found.hue) && found.lightness > 0.5
            if !isPale { return found }
        }
        return nil
    }

    /// How light the photo is along `edge` (its outer third), softly, left to right.
    func lightness(along edge: PageLight.Edge) -> Edge {
        let depth = max(1, height / 3)
        let rows = edge == .top ? 0..<depth : (height - depth)..<height
        let columns = (0..<width).map { column in
            rows.reduce(0.0) { sum, row in
                let at = (row * width + column) * 4
                let color = SRGB(red: Double(bytes[at]) / 255, green: Double(bytes[at + 1]) / 255, blue: Double(bytes[at + 2]) / 255)
                return sum + OKLab(color).lightness
            } / Double(rows.count)
        }
        let spread = max(1, width / 4)
        let soft = columns.indices.map { column in
            var sum = 0.0, weights = 0.0
            for step in -spread...spread {
                let weight = Double(spread + 1 - abs(step))
                sum += columns[min(columns.count - 1, max(0, column + step))] * weight
                weights += weight
            }
            return sum / weights
        }
        return Edge(columns: soft)
    }

    struct Edge {
        var columns: [Double]

        /// Between two columns, `across` 0…1.
        func value(at across: Double) -> Double {
            let place = across * Double(columns.count - 1), left = min(columns.count - 2, Int(place)), share = place - Double(left)
            return columns[left] + (columns[left + 1] - columns[left]) * share
        }
    }
}

/// The same 0…1 every time (SplitMix64).
private struct Noise {
    private var state: UInt64 = 7

    mutating func next() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        mixed ^= mixed >> 31
        return Double(mixed >> 11) / Double(UInt64(1) << 53)
    }
}
