import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Testing
@testable import AlbumistUITestLogic

/// Z453: a text the picture shows clearly is no contrast failure, a pale one stays one.
@Suite("Contrast measured in the picture")
struct PictureContrastTests {
    /// A strip of text: ground, strokes on every `each`-th pixel, and their soft edges half way between.
    static func strip(ground: [UInt8], ink: [UInt8], each: Int = 12, pixels: Int = 6_000) -> PictureContrast.Pixels {
        PictureContrast.Pixels(rgb: (0..<pixels).flatMap { index -> [UInt8] in
            if index % each == 0 { return ink }
            if index % each == 1 { return zip(ground, ink).map { UInt8((Int($0) + Int($1)) / 2) } }
            return ground
        })
    }

    static func ratio(_ ground: [UInt8], _ ink: [UInt8]) -> Double { PictureContrast.ratio(strip(ground: ground, ink: ink)) ?? 0 }

    @Test func blackOnWhiteIsTwentyOne() {
        #expect(abs(Self.ratio([255, 255, 255], [0, 0, 0]) - 21) < 0.01)
        #expect(abs(Self.ratio([0, 0, 0], [255, 255, 255]) - 21) < 0.01)
    }

    /// #767676 on white has 4.54 to 1, #777777 4.48: the two sides of the line.
    @Test func theLineIsWhereWCAGDrawsIt() {
        #expect(Self.ratio([255, 255, 255], [0x76, 0x76, 0x76]) >= PictureContrast.enough)
        #expect(Self.ratio([255, 255, 255], [0x77, 0x77, 0x77]) < PictureContrast.enough)
    }

    /// The globe's subtitle in the nightly run (system secondary text on paper) was really too pale.
    @Test func paleTextOnPaperStaysAFinding() {
        #expect(Self.ratio([0xF4, 0xEE, 0xE5], [0x8E, 0x8B, 0x88]) < 3.2)
    }

    @Test func aFewStrayPixelsDoNotMakeAPaleTextReadable() {
        var strip = Self.strip(ground: [255, 255, 255], ink: [0xA0, 0xA0, 0xA0])
        for index in 0..<100 { strip.rgb.replaceSubrange(index * 3..<index * 3 + 3, with: [0, 0, 0]) }
        #expect((PictureContrast.ratio(strip) ?? 0) < PictureContrast.enough, "100 of 6,000 pixels")
    }

    /// A text drawn in the colour of its ground, and a frame too small to hold one.
    @Test func nothingToReadIsNotReadable() {
        #expect((PictureContrast.ratio(Self.strip(ground: [9, 9, 9], ink: [9, 9, 9])) ?? 0) < 1.01)
        #expect(PictureContrast.ratio(PictureContrast.Pixels(rgb: [UInt8](repeating: 0, count: 100))) == nil)
        #expect(PictureContrast.ratio(PictureContrast.Pixels(rgb: [])) == nil)
    }

    /// The year button's frame (130 x 44) holds its round ends and the globe beside them: only its middle line counts.
    @Test func ofAButtonOnlyTheMiddleCounts() {
        #expect(PictureContrast.part(of: CGRect(x: 157, y: 471, width: 130, height: 44)) == CGRect(x: 169, y: 483, width: 106, height: 20))
        #expect(PictureContrast.part(of: CGRect(x: 317, y: 520, width: 15, height: 12)) == CGRect(x: 317, y: 520, width: 15, height: 12))
        #expect(PictureContrast.part(of: CGRect(x: 0, y: 0, width: 30, height: 100)) == CGRect(x: 0, y: 40, width: 30, height: 20))
    }
}
