#if ALBUMIST_OWNER
import CoreGraphics
import Foundation
import ImageIO
import AlbumistMap

extension OwnWorldFiles {
    /// The album's double page as the landscape looks from exactly above, as fine as Apple's picture of it; nil: Apple's stays.
    @concurrent
    func page(_ above: OwnWorldAbove, on sheet: TravelBookSheet) async -> CGImage? {
        guard let data = bytes(of: above.file), let picture = Self.picture(data), let lie = above.lie(on: sheet),
              let page = OwnWorldAbove.page(picture, lie, wide: Int(2 * TravelBookSheet.width), tall: Int(2 * TravelBookSheet.height)) else { return nil }
        return Self.image(page)
    }

    /// The page's own picture for the closing album (`OwnWorldWord.picture`), unpacked here and not on the main thread as it is first drawn.
    @concurrent
    static func picture(told answer: String) async -> CGImage? {
        guard let comma = answer.firstIndex(of: ","), let data = Data(base64Encoded: String(answer[answer.index(after: comma)...])),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    private static func picture(_ data: Data) -> OwnWorldAbove.Picture? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue), let bytes = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let rgba = Array(UnsafeRawBufferPointer(start: bytes, count: image.width * image.height * 4))
        return OwnWorldAbove.Picture(width: image.width, height: image.height, rgba: rgba)
    }

    private static func image(_ page: OwnWorldAbove.Picture) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let provider = CGDataProvider(data: Data(page.rgba) as CFData) else { return nil }
        return CGImage(width: page.width, height: page.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: page.width * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }
}
#endif
