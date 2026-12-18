import CoreGraphics
import CoreImage
import UIKit
import Vision
import AlbumistMap

/// Serial, non-reentrant background pipeline for cutting, decoding, and blurring film photos (concurrency = 1):
/// bounds transient Vision/CoreGraphics/CoreImage memory to one photo at a time and aborts promptly on cancellation.
actor FilmImagePipeline {
    static let shared = FilmImagePipeline()

    private var isBusy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    private func acquire() async {
        guard isBusy else {
            isBusy = true
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    private func release() {
        if waiters.isEmpty {
            isBusy = false
        } else {
            let next = waiters.removeFirst()
            next.resume()
        }
    }

    func cut(_ image: UIImage, screen: CGSize, whole longest: CGFloat?, tone: Bool) async -> FilmPictureCut.Cut? {
        guard !Task.isCancelled else { return nil }
        await acquire()
        defer { release() }
        guard !Task.isCancelled else { return nil }
        return await FilmPictureCut.makeCancellable(image, screen: screen, whole: longest, tone: tone)
    }

    func whole(_ image: UIImage, longest: CGFloat) async -> UIImage? {
        guard !Task.isCancelled else { return nil }
        await acquire()
        defer { release() }
        guard !Task.isCancelled else { return nil }
        return FilmPictureCut.whole(image, longest: longest)
    }
}

/// Cuts a photo to the screen's shape around what the eye goes to first (Apple's attention-based saliency, on the
/// iPhone): a portrait screen shows only the middle third of a landscape photo, and the castle or the face must be in
/// it (the second film's Seceda photo was moved by hand for that, Fable's round 2).
enum FilmPictureCut {
    struct Cut: @unchecked Sendable {
        let large: UIImage
        let round: UIImage
        let soft: UIImage?
        /// Where the eye goes first in `large`, as a share of its width and height from the top left.
        var focus = CGPoint(x: 0.5, y: 0.5)
        /// The whole photo, when asked for (`make(_:screen:whole:)`), and where `large` lies in it, in shares of its width
        /// and height.
        var whole: UIImage?
        var window = CGRect(x: 0, y: 0, width: 1, height: 1)
        /// The photo's tone as it shows (`hue(_:)`), when asked for.
        var hue: Double?
    }

    /// Standard-range 32-bpp renderer format: prevents `.automatic` 64-bpp float bitmaps on Wide-Color/HDR photos while
    /// preserving full 8-bit Display-P3 colour.
    private nonisolated static func standardFormat(opaque: Bool = true) -> UIGraphicsImageRendererFormat {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = opaque
        format.preferredRange = .standard
        return format
    }

    nonisolated static func make(_ image: UIImage, screen: CGSize, whole longest: CGFloat? = nil, tone: Bool = false) async -> Cut {
        await build(image, screen: screen, whole: longest, tone: tone, checkCancellation: false)
            ?? Cut(large: image, round: image, soft: nil)
    }

    nonisolated static func makeCancellable(_ image: UIImage, screen: CGSize, whole longest: CGFloat? = nil,
                                            tone: Bool = false) async -> Cut? {
        await build(image, screen: screen, whole: longest, tone: tone, checkCancellation: true)
    }

    private nonisolated static func build(_ image: UIImage, screen: CGSize, whole longest: CGFloat?, tone: Bool,
                                          checkCancellation: Bool) async -> Cut? {
        let size = image.size
        guard size.width >= 1, size.height >= 1, screen.width >= 1, screen.height >= 1 else {
            return Cut(large: image, round: image, soft: nil)
        }
        if checkCancellation, Task.isCancelled { return nil }
        let focus = await attention(image) ?? CGPoint(x: 0.5, y: 0.45)
        if checkCancellation, Task.isCancelled { return nil }
        let crop = window(image: size, screen: screen, focus: focus)
        // At most the screen's pixels (an image smaller than the screen keeps its own).
        let factor = min(screen.width / crop.width, screen.height / crop.height, image.scale)
        let target = CGSize(width: max(1, (crop.width * factor).rounded()), height: max(1, (crop.height * factor).rounded()))
        let format = standardFormat()
        let large = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(x: -crop.minX * factor, y: -crop.minY * factor, width: size.width * factor, height: size.height * factor))
        }
        let side = Double(FilmPictures.roundSide) * 3
        let square = min(target.width, target.height)
        let roundFactor = side / square
        let round = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            large.draw(in: CGRect(x: -(target.width - square) / 2 * roundFactor, y: -(target.height - square) / 2 * roundFactor,
                                  width: target.width * roundFactor, height: target.height * roundFactor))
        }
        if checkCancellation, Task.isCancelled { return nil }
        let inCut = CGPoint(x: min(max((focus.x * size.width - crop.minX) / crop.width, 0), 1),
                            y: min(max((focus.y * size.height - crop.minY) / crop.height, 0), 1))
        let all = longest.map { whole(image, longest: $0) }
        if checkCancellation, Task.isCancelled { return nil }
        let cutRect = CGRect(x: crop.minX / size.width, y: crop.minY / size.height, width: crop.width / size.width,
                             height: crop.height / size.height)
        let softImage = soft(large)
        let readHue = tone ? hue(large) : nil
        if checkCancellation, Task.isCancelled { return nil }
        return Cut(large: large.preparingForDisplay() ?? large, round: round, soft: softImage, focus: inCut, whole: all, window: cutRect,
                   hue: readHue)
    }

    /// The photo's tone (`FilmTone.hue`), read from it drawn 24 pixels a side (its shape does not matter for a tone).
    nonisolated static func hue(_ image: UIImage) -> Double? {
        guard let cgImage = image.cgImage else { return nil }
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
                return false
            }
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return drawn ? FilmTone.hue(rgba: pixels) : nil
    }

    /// The whole photo, upright, its longest side at most `longest` pixels (a smaller one keeps its own size).
    nonisolated static func whole(_ image: UIImage, longest: CGFloat) -> UIImage {
        let size = image.size
        guard size.width >= 1, size.height >= 1 else { return image }
        let factor = min(longest / max(size.width * image.scale, size.height * image.scale), 1) * image.scale
        let target = CGSize(width: max(1, (size.width * factor).rounded()), height: max(1, (size.height * factor).rounded()))
        let format = standardFormat()
        let drawn = UIGraphicsImageRenderer(size: target, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: target)) }
        return drawn.preparingForDisplay() ?? drawn
    }

    /// The photo as a soft wash of its own colours, about a hundred pixels tall: shown over the whole screen it is
    /// blurred enough that no edge of it shows (the fifth recording, M3: the map went black around the growing photo,
    /// five times a film, "wie ein Blitz"). A little darker than the photo, by `softening` stops of light: every colour
    /// keeps its share.
    nonisolated static func soft(_ image: UIImage) -> UIImage? {
        guard let cgImage = image.cgImage, cgImage.width > 0, cgImage.height > 0 else { return nil }
        let scale = 112 / CGFloat(max(cgImage.width, cgImage.height))
        let small = CIImage(cgImage: cgImage).transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let extent = small.extent.integral
        let soft = small.clampedToExtent()
            .applyingGaussianBlur(sigma: 7)
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.1])
            .applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: softening])
            .cropped(to: extent)
        guard let output = softContext.value.createCGImage(soft, from: extent) else { return nil }
        return UIImage(cgImage: output)
    }

    private struct SharedContext: @unchecked Sendable {
        let value = CIContext(options: [.cacheIntermediates: false])
    }

    private nonisolated static let softContext = SharedContext()

    /// How many stops of light the wash is darker than its photo: a little under a fifth less light.
    static let softening = -0.3

    /// The part of an image of `size` (points of the image, as drawn) with the screen's shape, as large as it fits,
    /// its middle as near to `focus` (a share of the width and the height from the top left) as the edges allow.
    nonisolated static func window(image size: CGSize, screen: CGSize, focus: CGPoint) -> CGRect {
        let aspect = screen.width / screen.height
        var width = size.width, height = size.height
        if width / height > aspect { width = height * aspect } else { height = width / aspect }
        let x = min(max(focus.x * size.width - width / 2, 0), size.width - width)
        let y = min(max(focus.y * size.height - height / 2, 0), size.height - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// Where the eye goes first, as a share of the width and the height from the top left: the middle of Vision's
    /// most salient areas, weighted by how sure it is. Nil when Vision finds nothing.
    nonisolated static func attention(_ image: UIImage) async -> CGPoint? {
        // Vision looks at a small copy, drawn upright (the photo's orientation applied).
        let longest: CGFloat = 512
        let scale = min(longest / max(image.size.width, image.size.height), 1)
        let small = CGSize(width: max(1, (image.size.width * scale).rounded()), height: max(1, (image.size.height * scale).rounded()))
        let format = standardFormat()
        let upright = UIGraphicsImageRenderer(size: small, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: small)) }
        guard let cgImage = upright.cgImage,
              let observation = try? await GenerateAttentionBasedSaliencyImageRequest().perform(on: cgImage, orientation: .up)
        else { return nil }
        var x = 0.0, y = 0.0, weight = 0.0
        for object in observation.salientObjects {
            let box = object.boundingBox.cgRect
            let w = Double(max(object.confidence, 0.05)) * Double(box.width * box.height)
            x += Double(box.midX) * w
            // Vision counts from the bottom.
            y += Double(1 - box.midY) * w
            weight += w
        }
        guard weight > 0 else { return nil }
        return CGPoint(x: x / weight, y: y / weight)
    }
}
