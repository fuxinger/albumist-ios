import Foundation
import Testing
@testable import AlbumistCore

/// Draft B (A151, behind the hidden switch „Entwurf (Test)“): a trip's colours from its photo's tint stay readable for every hue, light and dark,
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

    /// Version 3 (critique FABLE-13): a trip beside one of the same colour takes the colour of its next photo that differs;
    /// the cover's when none differs or nothing comes before.
    @Test func neighboursNeverShareAColour() {
        let blue = TripPalette.from(Self.tint(angle: 250))
        let next = TripPalette.from([Self.tint(angle: 252), Self.tint(angle: 60), Self.tint(angle: 140)], after: blue)
        #expect(!next.looksLike(blue))
        #expect(next == TripPalette.from(Self.tint(angle: 60)))
        let allBlue = TripPalette.from([Self.tint(angle: 248), Self.tint(angle: 255)], after: blue)
        #expect(allBlue == TripPalette.from(Self.tint(angle: 248)), "nothing differs: the cover's colour")
        #expect(TripPalette.from([Self.tint(angle: 250), Self.tint(angle: 60)], after: nil) == blue, "nothing before: the cover's")
        #expect(TripPalette.from([], after: blue) == TripPalette.neutral)
    }

    @Test func huesAndLikeness() {
        let red = TripPalette.from(Self.tint(angle: 20)), redder = TripPalette.from(Self.tint(angle: 5))
        #expect(red.looksLike(redder))
        #expect(!red.looksLike(TripPalette.from(Self.tint(angle: 200))))
        // Across 0°: 350 and 10 lie 20° apart.
        #expect(TripPalette.from(Self.tint(angle: 350)).looksLike(TripPalette.from(Self.tint(angle: 10))))
        #expect(TripPalette.neutral.hue == nil)
        #expect(TripPalette.neutral.looksLike(TripPalette.neutral))
        #expect(!TripPalette.neutral.looksLike(red))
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
