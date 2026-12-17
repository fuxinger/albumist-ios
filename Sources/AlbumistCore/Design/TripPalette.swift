import Foundation

/// Draft B of the design initiative (A151, 16.12.2026; on main only behind Fuchs' hidden switch „Entwurf (Test)“,
/// `DesignDraft`, E30-84, until he chose between draft A and B): the colours of one trip in the "Reisebuch", taken from
/// the calm colour of its cover (`PhotoTint`, DS-11). Where DS-11 lays the photo's colour as a pale ground behind a page,
/// the draft carries the same hue into the trip's card and words:
/// a quiet band under the photos (pale in light mode, deep in dark mode), the trip's name and its play button in a
/// stronger "ink" of that hue, and a deep ground for the film's first and last card.
///
/// Every colour is checked against what stands on it (`minimumContrast`, WCAG AA 4.5:1 with a margin): the ink on its band
/// and on the page, the app's small grey text (`ThemeColors.noteText…`) and its labels on the band, white on the film's
/// ground. A hue that cannot pass gives the neutral palette (the app's cards and labels). Increase Contrast never uses
/// the trip's colours (the views take the neutral ones then).
public struct TripPalette: Hashable, Sendable {
    /// The ground under the trip's name on its card.
    public var bandLight: SRGB
    public var bandDark: SRGB
    /// The trip's own colour for its name, its year's numerals and its play button.
    public var inkLight: SRGB
    public var inkDark: SRGB
    /// The film's ground at its first and last card (always dark), and the colour of the film's small words on it.
    public var deep: SRGB
    public var deepInk: SRGB

    public init(bandLight: SRGB, bandDark: SRGB, inkLight: SRGB, inkDark: SRGB, deep: SRGB, deepInk: SRGB) {
        self.bandLight = bandLight
        self.bandDark = bandDark
        self.inkLight = inkLight
        self.inkDark = inkDark
        self.deep = deep
        self.deepInk = deepInk
    }

    /// The band's lightness (Oklab): a little more colour than DS-11's page ground (0.968), still behind black text.
    public static let bandLightness = (light: 0.935, dark: 0.27)
    public static let bandChroma = 0.032
    /// The ink: strong enough to be the trip's colour, dark enough (light mode) or light enough (dark mode) to read.
    public static let inkChroma = 0.11
    public static let deepLightness = 0.2
    public static let deepChroma = 0.045
    /// What every text keeps on its ground.
    public static let minimumContrast = 4.8

    /// Without a colour of its own: the app's cards and labels.
    public static let neutral = TripPalette(bandLight: ThemeColors.cardLight, bandDark: ThemeColors.cardDark,
                                            inkLight: ThemeColors.labelLight, inkDark: ThemeColors.labelDark,
                                            deep: SRGB(red: 0.08, green: 0.08, blue: 0.085),
                                            deepInk: SRGB(red: 0.86, green: 0.86, blue: 0.88))

    /// The palette of the hue of `tint` (its light colour carries the hue DS-11 found); neutral without a tint, without a
    /// hue, or when no lightness passes the checks.
    public static func from(_ tint: PhotoTint?) -> TripPalette {
        guard let tint else { return neutral }
        let hue = OKLab(tint.light)
        guard hue.chroma > 0.002 else { return neutral }
        let bandLight = hue.with(lightness: bandLightness.light, chroma: bandChroma).srgb
        let bandDark = hue.with(lightness: bandLightness.dark, chroma: bandChroma).srgb
        let deep = hue.with(lightness: deepLightness, chroma: deepChroma).srgb
        // Light mode: from a middle lightness down until the ink reads on its band and on the page.
        let inkLight = first(hue, lightnesses: stride(from: 0.5, through: 0.2, by: -0.02), chroma: inkChroma) {
            Contrast.ratio($0, bandLight) >= minimumContrast && Contrast.ratio($0, ThemeColors.groundLight) >= minimumContrast
        }
        // Dark mode: from a light one up until it reads on the deep band and on black.
        let inkDark = first(hue, lightnesses: stride(from: 0.78, through: 0.96, by: 0.02), chroma: inkChroma * 0.8) {
            Contrast.ratio($0, bandDark) >= minimumContrast && Contrast.ratio($0, ThemeColors.groundDark) >= minimumContrast
        }
        let deepInk = first(hue, lightnesses: stride(from: 0.78, through: 0.96, by: 0.02), chroma: inkChroma * 0.8) {
            Contrast.ratio($0, deep) >= minimumContrast
        }
        guard let inkLight, let inkDark, let deepInk else { return neutral }
        let palette = TripPalette(bandLight: bandLight, bandDark: bandDark, inkLight: inkLight, inkDark: inkDark, deep: deep,
                                  deepInk: deepInk)
        return palette.passes ? palette : neutral
    }

    /// Every pair of text and ground the draft shows keeps 4.5:1 (Apple's and WCAG's line for text; `minimumContrast` less
    /// its margin of 0.3, which the colours are made for), the grey notes on the band in light mode too.
    public var passes: Bool {
        let white = SRGB(red: 1, green: 1, blue: 1)
        let pairs: [(SRGB, SRGB)] = [
            (inkLight, bandLight), (inkLight, ThemeColors.groundLight), (ThemeColors.labelLight, bandLight),
            (ThemeColors.noteTextLight, bandLight), (bandLight, inkLight),
            (inkDark, bandDark), (inkDark, ThemeColors.groundDark), (ThemeColors.labelDark, bandDark),
            (ThemeColors.noteTextDark, bandDark), (bandDark, inkDark),
            (white, deep), (deepInk, deep),
        ]
        return pairs.allSatisfy { Contrast.ratio($0.0, $0.1) >= Self.minimumContrast - 0.3 }
            && Contrast.ratio(ThemeColors.noteTextLight, bandLight) >= 4.5
    }

    /// The lowest contrast of the pairs `passes` checks, for the draft's measures.
    public var weakestContrast: Double {
        let white = SRGB(red: 1, green: 1, blue: 1)
        let pairs: [(SRGB, SRGB)] = [
            (inkLight, bandLight), (inkLight, ThemeColors.groundLight), (ThemeColors.labelLight, bandLight),
            (ThemeColors.noteTextLight, bandLight), (inkDark, bandDark), (inkDark, ThemeColors.groundDark),
            (ThemeColors.labelDark, bandDark), (ThemeColors.noteTextDark, bandDark), (white, deep), (deepInk, deep),
        ]
        return pairs.map { Contrast.ratio($0.0, $0.1) }.min() ?? 0
    }

    /// The hue of the trip's ink in degrees (Oklab, 0 to 360); nil without a colour of its own.
    public var hue: Double? {
        guard self != Self.neutral else { return nil }
        let lab = OKLab(inkLight)
        guard lab.chroma > 0.002 else { return nil }
        let degrees = atan2(lab.b, lab.a) * 180 / .pi
        return degrees < 0 ? degrees + 360 : degrees
    }

    /// Two trips beside each other in the book read as one colour when their hues lie closer than this (degrees).
    public static let distinctHue = 30.0

    /// Whether two palettes read as the same colour: hues closer than `distinctHue`, or both without a colour.
    public func looksLike(_ other: TripPalette) -> Bool {
        switch (hue, other.hue) {
        case (nil, nil):
            return true
        case let (one?, two?):
            let apart = abs(one - two).truncatingRemainder(dividingBy: 360)
            return min(apart, 360 - apart) < Self.distinctHue
        default:
            return false
        }
    }

    /// Version 3 of draft B (critique FABLE-13: two trips beside each other had the same blue): the palette of the first of
    /// a trip's photos (`tints`, the cover first) whose colour differs from the trip before it in the book (`previous`); the
    /// cover's when none differs or nothing comes before. The colour still comes from the trip's own photos.
    public static func from(_ tints: [PhotoTint?], after previous: TripPalette?) -> TripPalette {
        let palettes = tints.map { from($0) }
        guard let cover = palettes.first else { return neutral }
        guard let previous else { return cover }
        return palettes.first { !$0.looksLike(previous) } ?? cover
    }

    private static func first(_ hue: OKLab, lightnesses: StrideThrough<Double>, chroma: Double, passes: (SRGB) -> Bool) -> SRGB? {
        for lightness in lightnesses {
            let color = hue.with(lightness: lightness, chroma: chroma).srgb
            if passes(color) { return color }
        }
        return nil
    }
}
