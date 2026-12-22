import AlbumistMap
import CoreGraphics
import UIKit

/// A picture of the ground (`FilmSnapshotGround`) unpacked and ready to show, its edges soft (`FilmGroundPlace.rim`): so it
/// lies in the middle of a coarser one without a border.
enum FilmSoftPicture {
    /// `foot`: the share of its height at the foot that is never shown.
    @concurrent static func unpacked(_ data: Data, foot: Double) async -> CGImage? {
        guard let picture = UIImage(data: data)?.cgImage, let context = context(for: picture) else { return nil }
        let size = CGSize(width: picture.width, height: picture.height)
        context.interpolationQuality = .none
        context.draw(picture, in: CGRect(origin: .zero, size: size))
        soften(context, size: size, foot: size.height * CGFloat(foot))
        guard let soft = context.makeImage() else { return nil }
        return UIImage(cgImage: soft).preparingForDisplay()?.cgImage ?? soft
    }

    private static func context(for picture: CGImage) -> CGContext? {
        // Its own colours, so nothing shifts beside Apple's map.
        let own = picture.colorSpace.flatMap { $0.model == .rgb ? $0 : nil }
        guard let space = own ?? CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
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
