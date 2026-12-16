import Foundation
import Testing
@testable import AlbumistCore

/// Draft B (A151, probe branch only): a trip's colours from its photo's tint stay readable for every hue, light and dark,
/// and a photo without a colour of its own gives the app's neutral cards.
@Suite("Trip palette (draft B)")
struct TripPaletteTests {
    /// A tint of `angle` degrees in Oklab, as `PhotoTint.calm` makes them (pale, little chroma).
    static func tint(angle: Double, chroma: Double = 0.02) -> PhotoTint {
        let radians = angle * .pi / 180
        let light = OKLab(lightness: PhotoTint.lightLightness, a: cos(radians) * chroma, b: sin(radians) * chroma).srgb
        let dark = OKLab(lightness: PhotoTint.darkLightness, a: cos(radians) * chroma, b: sin(radians) * chroma).srgb
        return PhotoTint(light: light, dark: dark)
    }

    @Test func everyHueKeepsItsTextReadable() {
        for angle in stride(from: 0.0, to: 360.0, by: 5.0) {
            let palette = TripPalette.from(Self.tint(angle: angle))
            #expect(palette != TripPalette.neutral, "hue \(angle) fell back to neutral")
            #expect(palette.passes, "hue \(angle)")
            #expect(Contrast.ratio(palette.inkLight, palette.bandLight) >= TripPalette.minimumContrast, "ink light, hue \(angle)")
            #expect(Contrast.ratio(palette.inkDark, palette.bandDark) >= TripPalette.minimumContrast, "ink dark, hue \(angle)")
            #expect(Contrast.ratio(ThemeColors.noteTextLight, palette.bandLight) >= 4.5, "note text light, hue \(angle)")
            #expect(Contrast.ratio(ThemeColors.noteTextDark, palette.bandDark) >= 4.5, "note text dark, hue \(angle)")
            #expect(Contrast.ratio(SRGB(red: 1, green: 1, blue: 1), palette.deep) >= 7, "white on the film's ground, hue \(angle)")
            #expect(Contrast.ratio(palette.deepInk, palette.deep) >= TripPalette.minimumContrast, "deep ink, hue \(angle)")
        }
    }

    /// The band is the trip's colour, not grey: its hue is the tint's, with more colour than DS-11's page ground.
    @Test func theBandKeepsTheHue() {
        for angle in stride(from: 0.0, to: 360.0, by: 30.0) {
            let palette = TripPalette.from(Self.tint(angle: angle))
            let band = OKLab(palette.bandLight), ink = OKLab(palette.inkLight)
            let wanted = angle * .pi / 180
            for color in [band, ink] {
                var difference = abs(atan2(color.b, color.a) - wanted)
                difference = min(difference, 2 * .pi - difference)
                #expect(difference < 0.35, "hue \(angle) drifted by \(difference)")
            }
            #expect(band.chroma > OKLab(Self.tint(angle: angle).light).chroma)
        }
    }

    @Test func noColourGivesTheNeutralCards() {
        #expect(TripPalette.from(nil) == TripPalette.neutral)
        let grey = PhotoTint(light: SRGB(red: 0.968, green: 0.968, blue: 0.968), dark: SRGB(red: 0.1, green: 0.1, blue: 0.1))
        #expect(TripPalette.from(grey) == TripPalette.neutral)
        #expect(TripPalette.neutral.weakestContrast >= 4.5)
    }

    /// The real tints of `PhotoTint.from` (photos of one colour) give palettes that pass.
    @Test func tintsOfRealColoursPass() {
        for (name, color) in PhotoTintTests.colourful {
            let tint = PhotoTint.from(rgba: PhotoTintTests.image(color), width: 8, height: 8)
            let palette = TripPalette.from(tint)
            #expect(palette.passes, "\(name)")
            #expect(palette.weakestContrast >= 4.5, "\(name): \(palette.weakestContrast)")
        }
    }
}
