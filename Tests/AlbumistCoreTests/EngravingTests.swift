import Foundation
import Testing
@testable import AlbumistCore

/// The engraving on a passport's page (E30-109), on small pictures whose ink is known.
@Suite("A photo engraved for the passport")
struct EngravingTests {
    static let width = 320, height = 240

    /// A picture by its brightness at each point.
    static func picture(_ tone: (Int, Int) -> UInt8) -> [UInt8] {
        (0..<height).flatMap { y in (0..<width).map { x in tone(x, y) } }
    }

    /// The mean ink (0 to 1) in a part of the picture near its middle, where the paper does not fade it.
    static func ink(_ ink: [UInt8], _ xs: Range<Int>, _ ys: Range<Int> = 90..<150) -> Double {
        let part = ys.flatMap { y in xs.map { x in Double(ink[y * width + x]) / 255 } }
        return part.reduce(0, +) / Double(part.count)
    }

    /// Left dark, right bright, as a hill against the sky.
    static let halves = picture { x, _ in x < width / 2 ? 30 : 225 }

    @Test func shadowsTakeInkAndLightStaysPaper() {
        let ink = Engraving.ink(gray: Self.halves, width: Self.width, height: Self.height, onDark: false)
        #expect(ink.count == Self.width * Self.height)
        #expect(Self.ink(ink, 90..<140) > 0.75 && Self.ink(ink, 180..<230) < 0.25)
    }

    /// M12: on the dark page the ink is light, and what is bright in the photo is bright there.
    @Test func onTheDarkPageBrightStaysBright() {
        let ink = Engraving.ink(gray: Self.halves, width: Self.width, height: Self.height, onDark: true)
        #expect(Self.ink(ink, 180..<230) > 0.6 && Self.ink(ink, 90..<140) < 0.25)
    }

    /// Drawn in lines: in a middle grey both ink and paper stand close together.
    @Test func itIsDrawnInLines() {
        let ramp = Self.picture { x, _ in UInt8(x * 255 / (Self.width - 1)) }
        let ink = Engraving.ink(gray: ramp, width: Self.width, height: Self.height, onDark: false)
        let column = (90..<150).map { ink[$0 * Self.width + 150] }
        #expect((column.max() ?? 0) > 180 && (column.min() ?? 255) < 60, "\(column)")
        let changes = zip(column, column.dropFirst()).filter { ($0 > 120) != ($1 > 120) }.count
        #expect(changes >= 20, "a line every three pixels in this size")
    }

    /// The oval: no ink in the corners, whatever the photo has there.
    @Test func itFadesIntoThePaper() {
        let ink = Engraving.ink(gray: Self.picture { _, _ in 0 }, width: Self.width, height: Self.height, onDark: false)
        for corner in [0, Self.width - 1, (Self.height - 1) * Self.width, Self.height * Self.width - 1] { #expect(ink[corner] == 0) }
        #expect(Self.ink(ink, 130..<190) > 0.8)
    }

    /// Fog or a night sky: its faint noise is not blown up to a picture.
    @Test func anEvenPhotoStaysEven() {
        let fog = Self.picture { x, y in UInt8(180 + (x * 7 + y * 13) % 5) }
        let ink = Engraving.ink(gray: fog, width: Self.width, height: Self.height, onDark: false)
        #expect(abs(Self.ink(ink, 100..<150) - Self.ink(ink, 170..<220)) < 0.03)
    }

    @Test func sizesThatDoNotFitGiveNothing() {
        #expect(Engraving.ink(gray: [], width: 0, height: 0, onDark: false).isEmpty)
        #expect(Engraving.ink(gray: [1, 2, 3], width: 2, height: 2, onDark: false).isEmpty)
        #expect(Engraving.ink(gray: [40], width: 1, height: 1, onDark: false).count == 1)
        for (width, height) in [(3, 200), (200, 3), (17, 11)] {
            let gray = [UInt8](repeating: 90, count: width * height)
            #expect(Engraving.ink(gray: gray, width: width, height: height, onDark: true).count == width * height)
        }
    }

    /// Paper and rubber ink: tiles that repeat without a seam; a worn stamp has bare specks and stays readable.
    @Test func paperAndInkAreALittleUneven() {
        let side = 64
        for tile in [PaperNoise.grain(side: side), PaperNoise.ink(side: side, seed: 1), PaperNoise.ink(side: side, seed: 2)] {
            #expect(tile.count == side * side && Set(tile).count > 20)
            func step(_ a: Int, _ b: Int) -> Int { abs(Int(tile[a]) - Int(tile[b])) }
            let seam = (0..<side).map { step($0 * side, $0 * side + side - 1) }.reduce(0, +)
            let inside = (0..<side).map { step($0 * side + 30, $0 * side + 31) }.reduce(0, +)
            #expect(Double(seam) < Double(inside) * 2 + 200, "no seam")
        }
        let ink = PaperNoise.ink(side: side, seed: 1)
        let mean = Double(ink.reduce(0) { $0 + Int($1) }) / Double(ink.count) / 255
        #expect((0.8...0.97).contains(mean), "\(mean)")
        #expect(ink.contains { $0 < 130 } && PaperNoise.ink(side: side, seed: 2) != ink)
        #expect(PaperNoise.ink(side: side, seed: 1) == ink, "the same every time")
    }
}
