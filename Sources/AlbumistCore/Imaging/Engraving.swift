import Foundation

/// A photo as engraved on a passport's page (draft 3, E30-109): lines that swell with its shadows and bend a little with
/// its forms, a second set of lines across the darkest parts, fading into the paper in a soft oval. It gives how much ink
/// lies on each pixel; the page colours it with the country's ink. Made on the iPhone from the user's own photo.
///
/// On the dark page the ink is light, so there the lines swell with the photo's light instead: otherwise the picture would
/// look like a negative (blind critique 22.12.2026, M12).
public enum Engraving {
    /// The distance of two lines and how far they bend, in pixels of a picture `designWidth` wide.
    static let spacing = 6.0
    static let bend = 3.4
    static let designWidth = 640.0

    /// - Parameters:
    ///   - gray: the photo's brightness, `width * height` bytes from the top left (0 is black).
    ///   - onDark: for the dark page.
    /// - Returns: the ink, 0 none to 255 full, in the same size; empty when `gray` does not have that size.
    public static func ink(gray: [UInt8], width: Int, height: Int, onDark: Bool) -> [UInt8] {
        guard width > 0, height > 0, gray.count == width * height else { return [] }
        let scale = Double(width) / designWidth
        let tone = tones(gray, width: width, height: height, scale: scale)
        let soft = blurred(tone, width: width, height: height, radius: 3 * scale)
        let lines = Lines(tone: tone, soft: soft, width: width, height: height, scale: scale, onDark: onDark)
        var ink = [UInt8](repeating: 0, count: gray.count)
        for y in 0..<height {
            for x in 0..<width {
                let paper = vignette(x: x, y: y, width: width, height: height)
                guard paper > 0 else { continue }
                let amount = max(lines.ink(x: x, y: y), hatching(tone[y * width + x], x: x, y: y, scale: scale, onDark: onDark))
                ink[y * width + x] = UInt8((amount * paper * 255).rounded())
            }
        }
        return ink
    }

    /// The photo's brightness with its forms kept (more local contrast) and stretched over the whole range.
    private static func tones(_ gray: [UInt8], width: Int, height: Int, scale: Double) -> [Float] {
        let plain = gray.map { Float($0) / 255 }
        let around = blurred(plain, width: width, height: height, radius: 18 * scale)
        let sharp = zip(plain, around).map { min(1, max(0, $1 + ($0 - $1) * 1.6)) }
        let low = sharp.min() ?? 0
        let range = (sharp.max() ?? 1) - low
        // One even tone (fog, a night sky) stays itself: stretched, its noise alone would be engraved.
        guard range > 0.04 else { return sharp }
        return sharp.map { pow(($0 - low) / range, 0.78) }
    }

    /// The lines across the picture: their middles and widths, worked out once for each column.
    private struct Lines {
        let width: Int
        let spacing: Double
        let count: Int
        private var middle: [Float]
        private var half: [Float]

        init(tone: [Float], soft: [Float], width: Int, height: Int, scale: Double, onDark: Bool) {
            self.width = width
            spacing = Engraving.spacing * scale
            count = Int(Double(height) / spacing) + 3
            middle = [Float](repeating: 0, count: count * width)
            half = middle
            for line in 0..<count {
                let rest = (Double(line) - 0.5) * spacing
                let row = min(height - 1, max(0, Int(rest.rounded())))
                for x in 0..<width {
                    let y = rest + Engraving.bend * scale * (Double(soft[row * width + x]) - 0.5) * 2
                    let shade = Double(tone[min(height - 1, max(0, Int(y.rounded()))) * width + x])
                    let ink = onDark ? pow(shade, 1.5) * 0.86 : pow(1 - shade, 1.3) * 0.95
                    middle[line * width + x] = Float(y)
                    half[line * width + x] = Float(min(spacing * 0.98, 0.1 * scale + ink * spacing) / 2)
                }
            }
        }

        /// How much of the pixel the nearest lines cover, their edges softened over one pixel.
        func ink(x: Int, y: Int) -> Double {
            let near = Int(Double(y) / spacing + 0.5)
            var most: Float = 0
            for line in max(0, near - 2)..<max(0, min(count, near + 3)) {
                let at = line * width + x
                most = max(most, half[at] - abs(Float(y) - middle[at]) + 0.5)
            }
            return Double(min(1, max(0, most)))
        }
    }

    /// The second lines, at 62 degrees, in the deepest shadows (on the dark page in the brightest light).
    private static func hatching(_ tone: Float, x: Int, y: Int, scale: Double, onDark: Bool) -> Double {
        let spacing = 5 * scale
        let depth = onDark ? (Double(tone) - 0.8) / 0.2 * 0.5 : (0.26 - Double(tone)) / 0.26 * 0.7
        guard depth > 0 else { return 0 }
        let across = Double(x) * 0.469_471_56 + Double(y) * 0.882_947_59
        let distance = abs(across - (across / spacing).rounded() * spacing)
        return min(1, max(0, depth * spacing / 2 - distance + 0.5)) * 0.95
    }

    /// 1 in the middle, 0 outside a soft oval.
    private static func vignette(x: Int, y: Int, width: Int, height: Int) -> Double {
        let across = (Double(x) - Double(width) / 2) / (Double(width) * 0.53)
        let down = (Double(y) - Double(height) / 2) / (Double(height) * 0.56)
        let edge = min(1, max(0, (1 - (across * across + down * down).squareRoot()) / 0.16))
        return edge * edge * (3 - 2 * edge)
    }

    /// Three box blurs one after the other, close to a Gaussian of `radius`; the picture's edge goes on outside it.
    static func blurred(_ pixels: [Float], width: Int, height: Int, radius: Double) -> [Float] {
        let reach = Int((radius).rounded())
        guard reach > 0, width > 0, height > 0 else { return pixels }
        var result = pixels
        for _ in 0..<3 {
            result = box(result, along: PixelRows(count: height, length: width, step: 1, apart: width), reach: reach)
            result = box(result, along: PixelRows(count: width, length: height, step: width, apart: 1), reach: reach)
        }
        return result
    }

    /// A picture's rows, or its columns: `length` pixels each, `step` from one to the next, the lines `apart`.
    private struct PixelRows {
        var count: Int
        var length: Int
        var step: Int
        var apart: Int
    }

    private static func box(_ pixels: [Float], along lines: PixelRows, reach: Int) -> [Float] {
        var result = pixels
        let (length, step) = (lines.length, lines.step)
        let span = Float(2 * reach + 1)
        for line in 0..<lines.count {
            let start = line * lines.apart
            func at(_ index: Int) -> Float { pixels[start + min(length - 1, max(0, index)) * step] }
            var sum: Float = 0
            for index in -reach...reach { sum += at(index) }
            for index in 0..<length {
                result[start + index * step] = sum / span
                sum += at(index + reach + 1) - at(index - reach)
            }
        }
        return result
    }
}
