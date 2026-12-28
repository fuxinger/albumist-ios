import CoreGraphics
import Foundation
import AlbumistCore

/// What a page takes from its large photo: the calm ground of light mode (`PhotoTint`) and the light of dark mode
/// (`PageLight`), made together from the same 24 × 24 pixels, off the main thread. Images are immutable.
struct CoverColours: Equatable, @unchecked Sendable {
    /// Nil for a photo without a colour of its own: the page's plain ground.
    let tint: PhotoTint?
    /// What shines above and below the photo, small, the first row at the photo (`PageLightView`).
    let above: CGImage?
    let below: CGImage?

    static func == (a: Self, b: Self) -> Bool { a.tint == b.tint && a.above === b.above && a.below === b.below }

    /// The image drawn into 24 × 24 sRGB pixels and read (`PhotoTint.from`, `PageLight.edge`).
    static func read(_ image: CGImage) -> CoverColours? {
        let side = 24
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        return CoverColours(tint: PhotoTint.from(rgba: bytes, width: side, height: side),
                            above: PageLight.edge(.top, rgba: bytes, width: side, height: side)?.image,
                            below: PageLight.edge(.bottom, rgba: bytes, width: side, height: side)?.image)
    }
}

extension PageLight {
    /// Its pixels as an image, to be stretched over its place on the page.
    var image: CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let data = CGDataProvider(data: Data(rgba) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: data, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }
}
