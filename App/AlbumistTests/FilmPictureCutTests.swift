import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import Albumist

/// The soft wash of the film's photo (`FilmPictureCut.soft`): what shows around the photo while it grows over the map
/// and goes back, drawn by Core Image as on the iPhone.
///
/// The eighth recording, 2.12.2026: around a meadow photo going back to its stop, the lower third of the screen was
/// black. Core Image works in linear light, and a brightness of -0.1 took a tenth of white off every colour: all darker
/// than about a third of white went black (a model of it matched the recording to a few levels, and a quarter of that
/// wash was black). Test gap: no test drew the wash, and the recordings before had no dark photo.
@Suite("Film: the soft wash around the photo")
struct FilmPictureCutTests {
    /// A dark meadow, a grey sky and a night: each keeps its colour in the wash, a little darker, never black.
    @Test func theWashKeepsThePhotosColours() throws {
        let photos: [(name: String, colour: [Double])] = [
            ("dark meadow", [40, 55, 20]), ("grey sky", [180, 185, 190]), ("night", [12, 14, 30]),
        ]
        for photo in photos {
            let wash = try #require(FilmPictureCut.soft(Self.filled(photo.colour)), "\(photo.name): no wash")
            let shown = try #require(Self.middle(of: wash), "\(photo.name): not read back")
            let light = Self.light(shown) / Self.light(photo.colour)
            // A third of a stop darker (`FilmPictureCut.softening`): about 0.81 of the photo's light.
            #expect(light >= 0.7 && light <= 0.95, "\(photo.name): \(shown), \(light) of the photo's light")
            // The strongest colour stays the strongest: green in the meadow, blue in the sky and at night.
            #expect(Self.strongest(shown) == Self.strongest(photo.colour), "\(photo.name): \(shown)")
        }
    }

    /// A photo of one colour (sRGB, 0 ... 255 a channel) with the screen's shape, as `FilmPictureCut.make` cuts it.
    static func filled(_ colour: [Double]) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let size = CGSize(width: 402, height: 874)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(red: colour[0] / 255, green: colour[1] / 255, blue: colour[2] / 255, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }

    /// The colour in the middle of `image`, in sRGB (0 ... 255 a channel).
    static func middle(of image: UIImage) -> [Double]? {
        guard let cgImage = image.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let width = CGFloat(cgImage.width), height = CGFloat(cgImage.height)
        // The image's middle pixel on the context's only pixel.
        context.draw(cgImage, in: CGRect(x: -(width / 2).rounded(.down), y: -(height / 2).rounded(.down), width: width, height: height))
        guard let data = context.data else { return nil }
        let bytes = data.bindMemory(to: UInt8.self, capacity: 4)
        return (0..<3).map { Double(bytes[$0]) }
    }

    /// The light of an sRGB colour as the eye weighs it: its relative luminance, in linear light.
    static func light(_ colour: [Double]) -> Double {
        let linear = colour.map { value -> Double in
            let share = value / 255
            return share <= 0.040_45 ? share / 12.92 : pow((share + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }

    /// Which channel of a colour is the strongest (0 red, 1 green, 2 blue).
    static func strongest(_ colour: [Double]) -> Int {
        colour.indices.max { colour[$0] < colour[$1] } ?? 0
    }
}
