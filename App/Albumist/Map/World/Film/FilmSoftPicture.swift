import Accelerate
import AlbumistMap
import CoreGraphics
import UIKit

/// A picture of the ground (`FilmSnapshotGround`) unpacked and ready to show, its edges soft (`FilmGroundPlace.rim`): so it
/// lies in the middle of a coarser one without a border.
enum FilmSoftPicture {
    /// `foot`: the share of its height at the foot that is never shown; `tone`: how its colours shift (`FilmGroundTone`).
    @concurrent static func unpacked(_ data: Data, foot: Double, tone: SIMD3<Double>) async -> CGImage? {
        guard let picture = UIImage(data: data)?.cgImage, let context = context(for: picture) else { return nil }
        let size = CGSize(width: picture.width, height: picture.height)
        context.interpolationQuality = .none
        context.draw(picture, in: CGRect(origin: .zero, size: size))
        shift(context, tone: tone)
        soften(context, size: size, foot: size.height * CGFloat(foot))
        guard let soft = context.makeImage() else { return nil }
        return UIImage(cgImage: soft).preparingForDisplay()?.cgImage ?? soft
    }

    /// The picture in small, its colours averaged (`FilmGroundTone.Small`).
    static func small(_ picture: CGImage) -> FilmGroundTone.Small? {
        let width = 24, height = max(24 * picture.height / max(picture.width, 1), 1)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let bytes = context.data?.bindMemory(to: UInt8.self, capacity: width * height * 4) else { return nil }
        let colors = (0..<width * height).map { at -> SIMD3<Double> in
            SIMD3<Double>(Double(bytes[at * 4]), Double(bytes[at * 4 + 1]), Double(bytes[at * 4 + 2])) / 255
        }
        return FilmGroundTone.Small(width: width, height: height, colors: colors)
    }

    private static func shift(_ context: CGContext, tone: SIMD3<Double>) {
        guard tone != .zero, let data = context.data else { return }
        var from = vImage_Buffer(data: data, height: vImagePixelCount(context.height), width: vImagePixelCount(context.width), rowBytes: context.bytesPerRow)
        var to = from
        // In memory the bytes are blue, green, red and opacity (`context(for:)`), which stays.
        _ = vImageTableLookUp_ARGB8888(&from, &to, FilmGroundTone.table(tone.z), FilmGroundTone.table(tone.y), FilmGroundTone.table(tone.x), nil,
                                       vImage_Flags(kvImageNoFlags))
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
