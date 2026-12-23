import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// How readable a text really is, measured in the picture of the screen (BEFUNDE Z453): Apple's contrast audit reports text on glass
/// and on the passport's paper as failed that a person reads without effort (nightly run 51261275913: „2018 bis heute“ 6.0, the
/// passport's „12“ 7.1, „First visit: September 2022“ 8.8 to 1, measured by hand). A finding whose text the picture shows
/// with at least 4.5 to 1 (WCAG AA for small text) is a warning; a pale text fails as before, with its measured value.
/// Plain Foundation, so Linux tests it (target `AlbumistUITestLogic`, tests in `PictureContrastTests`).
enum PictureContrast {
    /// WCAG 2.2, 1.4.3, for text of any size.
    static let enough = 4.5
    /// A line of small text is about this high; a taller frame has room around the line (a button) that is not its ground.
    static let lineHeight: CGFloat = 20

    /// Pixels of nearly one colour.
    private struct Bin {
        var count = 0, red = 0, green = 0, blue = 0

        mutating func add(_ red: Int, _ green: Int, _ blue: Int) {
            count += 1
            self.red += red
            self.green += green
            self.blue += blue
        }
    }

    /// Colours of a part of a picture, row by row, three bytes each.
    struct Pixels {
        var rgb: [UInt8]
        var count: Int { rgb.count / 3 }
    }

    /// The part of a text's frame to measure: a tall frame's middle, so what lies in the corners of a round button does not count.
    static func part(of frame: CGRect) -> CGRect {
        let room = max(0, (frame.height - lineHeight) / 2)
        return frame.width > 2 * room + 4 ? frame.insetBy(dx: room, dy: room) : frame.insetBy(dx: 0, dy: room)
    }

    /// The contrast between the ground (the colour most of the pixels have) and the writing: the value that at least one pixel in
    /// fifty reaches. The strokes of small text cover more than that, a stray dark pixel less. Nil: nothing to measure.
    static func ratio(_ pixels: Pixels) -> Double? {
        guard pixels.count >= 50 else { return nil }
        var bins: [Int: Bin] = [:]
        for index in stride(from: 0, to: pixels.count * 3, by: 3) {
            let red = Int(pixels.rgb[index]), green = Int(pixels.rgb[index + 1]), blue = Int(pixels.rgb[index + 2])
            // Sixteen steps of each colour: the grain of paper and the shades of glass fall together.
            let key = (red / 16) * 256 + (green / 16) * 16 + blue / 16
            bins[key, default: Bin()].add(red, green, blue)
        }
        guard let ground = bins.max(by: { ($0.value.count, $1.key) < ($1.value.count, $0.key) })?.value else { return nil }
        func light(_ red: Double, _ green: Double, _ blue: Double) -> Double {
            func linear(_ value: Double) -> Double {
                let part = value / 255
                return part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        }
        let count = Double(ground.count)
        let below = light(Double(ground.red) / count, Double(ground.green) / count, Double(ground.blue) / count)
        let ratios = stride(from: 0, to: pixels.count * 3, by: 3).map { index -> Double in
            let own = light(Double(pixels.rgb[index]), Double(pixels.rgb[index + 1]), Double(pixels.rgb[index + 2]))
            return (max(own, below) + 0.05) / (min(own, below) + 0.05)
        }.sorted(by: >)
        return ratios[(pixels.count - 1) / 50]
    }
}
