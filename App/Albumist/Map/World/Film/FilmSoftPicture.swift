import AlbumistMap
import CoreGraphics
import UIKit

/// A picture of the ground (`FilmSnapshotGround`) unpacked and ready to show, the film's own layers over it (`FilmGroundLook`) and
/// its edges soft (`FilmGroundPlace.rim`): so it lies in the middle of a coarser one without a border.
enum FilmSoftPicture {
    /// The picture once for each of `looks`. `foot`: the share of its height at the foot that is never shown.
    @concurrent static func unpacked(_ data: Data, foot: Double, looks: [FilmGroundLook]) async -> [CGImage]? {
        guard let picture = UIImage(data: data)?.cgImage, let context = context(for: picture) else { return nil }
        let size = CGSize(width: picture.width, height: picture.height)
        var images: [CGImage] = []
        for look in looks {
            context.setBlendMode(.copy)
            context.interpolationQuality = .none
            context.draw(picture, in: CGRect(origin: .zero, size: size))
            lay(look, over: context, size: size)
            soften(context, size: size, foot: size.height * CGFloat(foot))
            guard let soft = context.makeImage() else { return nil }
            images.append(UIImage(cgImage: soft).preparingForDisplay()?.cgImage ?? soft)
        }
        return images
    }

    /// The picture as Apple took it (`FilmGroundPatches`), unpacked once.
    @concurrent static func unpacked(_ data: Data) async -> CGImage? {
        UIImage(data: data)?.preparingForDisplay()?.cgImage
    }

    /// The picture with one pixel for each of the film's points, in its own colours: red, green, blue and an unused byte each.
    static func points(_ picture: CGImage, width: Int, height: Int) -> [UInt8]? {
        guard let space = space(of: picture),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.data.map { [UInt8](UnsafeRawBufferPointer(start: $0, count: width * height * 4)) }
    }

    /// The picture this small, in its own colours: taken larger than the screen (`FilmSnapshotGround.larger`), it is sharper than one
    /// taken in this size, as Apple's map brings finer pictures for it.
    static func smaller(_ picture: CGImage, width: Int, height: Int) -> CGImage? {
        guard let space = space(of: picture),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    /// Two layers of the film's own, blended with Apple's picture under them, which itself stays as it is.
    private static func lay(_ look: FilmGroundLook, over context: CGContext, size: CGSize) {
        guard !look.isNone, let space = context.colorSpace else { return }
        let area = CGRect(origin: .zero, size: size)
        if let burn = look.burn, let layer = image(burn, space: space) {
            context.setBlendMode(.colorBurn)
            context.interpolationQuality = .low
            context.draw(layer, in: area)
        }
        let dodge = [look.dodge.x, look.dodge.y, look.dodge.z, 1].map { CGFloat($0) }
        if look.dodge != .zero, let color = CGColor(colorSpace: space, components: dodge) {
            context.setBlendMode(.colorDodge)
            context.setFillColor(color)
            context.fill(area)
        }
    }

    private static func image(_ layer: FilmGroundVeil.Layer, space: CGColorSpace) -> CGImage? {
        guard let bytes = CGDataProvider(data: Data(layer.values) as CFData) else { return nil }
        return CGImage(width: layer.columns, height: layer.rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: layer.columns * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: bytes, decode: nil, shouldInterpolate: true,
                       intent: .defaultIntent)
    }

    /// Its own colours, so nothing shifts beside Apple's map.
    private static func space(of picture: CGImage) -> CGColorSpace? {
        picture.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)
    }

    private static func context(for picture: CGImage) -> CGContext? {
        guard let space = space(of: picture) else { return nil }
        let layout = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        return CGContext(data: nil, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: layout)
    }

    /// Takes the picture away towards its four edges, side by side (what is there times how much of it shows).
    private static func soften(_ context: CGContext, size: CGSize, foot: CGFloat) {
        // From the edge (0) to where all of it shows (1).
        let shares: [Double] = (0...12).map { Double($0) / 12 }
        let colors: [CGColor] = shares.map { share in
            CGColor(gray: 0, alpha: CGFloat(FilmGroundPlace.opacity(towardsEdge: 1 - share * FilmGroundPlace.rim)))
        }
        let locations: [CGFloat] = shares.map { CGFloat($0) }
        guard let fades = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(), colors: colors as CFArray, locations: locations) else { return }
        func fade(_ strip: CGRect, from: CGPoint, to: CGPoint) {
            context.saveGState()
            context.clip(to: strip)
            context.drawLinearGradient(fades, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            context.restoreGState()
        }
        context.setBlendMode(.destinationIn)
        // The context begins at the picture's foot.
        let wide = size.width, tall = size.height, half = CGFloat(FilmGroundPlace.rim) / 2
        let beside = wide * half, above = (tall - foot) * half
        fade(CGRect(x: 0, y: 0, width: beside, height: tall), from: CGPoint(x: 0, y: 0), to: CGPoint(x: beside, y: 0))
        fade(CGRect(x: wide - beside, y: 0, width: beside, height: tall), from: CGPoint(x: wide, y: 0), to: CGPoint(x: wide - beside, y: 0))
        fade(CGRect(x: 0, y: 0, width: wide, height: foot + above), from: CGPoint(x: 0, y: foot), to: CGPoint(x: 0, y: foot + above))
        fade(CGRect(x: 0, y: tall - above, width: wide, height: above), from: CGPoint(x: 0, y: tall), to: CGPoint(x: 0, y: tall - above))
    }
}

#if DEBUG
extension FilmGroundLook {
    /// For the log of the Mac proof: how much is burnt on average (1 is nothing) and at most, and dodged at most (0 is nothing).
    var note: String {
        let burns = burn.map { layer in layer.values.indices.filter { $0 % 4 < 3 }.map { Double(layer.values[$0]) / 255 } } ?? [1]
        return String(format: "%.2f/%.2f/%.2f", burns.reduce(0, +) / Double(burns.count), burns.min() ?? 1, max(dodge.x, dodge.y, dodge.z))
    }
}
#endif
