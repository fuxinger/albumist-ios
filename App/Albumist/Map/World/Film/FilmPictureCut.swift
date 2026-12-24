import CoreGraphics
import CoreImage
import UIKit
import Vision
import AlbumistCore
import AlbumistMap

/// Serial, non-reentrant background pipeline for cutting, decoding, blurring, and extracting depth for film photos
/// (`concurrency = 1`): bounds transient Vision/CoreGraphics/CoreImage memory to one photo at a time.
actor FilmImagePipeline {
    static let shared = FilmImagePipeline()

    private var isBusy = false
    private var waiters = FilmWorkLine<CheckedContinuation<Void, Never>>()

    private func acquire(first: Bool = false) async {
        guard isBusy else {
            isBusy = true
            return
        }
        await withCheckedContinuation { continuation in
            waiters.wait(continuation, first: first)
        }
    }

    private func release() {
        if let next = waiters.next() { next.resume() } else { isBusy = false }
    }

    /// `first`: the photo a stop's card opens with; it goes before everything that only stands beside one (`FilmWorkLine`).
    func cut(
        _ image: UIImage,
        screen: CGSize,
        whole longest: CGFloat?,
        tone: Bool,
        assetID: AssetID? = nil,
        isPaired: Bool = false,
        wantsDepth: Bool = false,
        first: Bool = false
    ) async -> FilmPictureCut.Cut? {
        guard !Task.isCancelled else { return nil }
        await acquire(first: first)
        defer { release() }
        guard !Task.isCancelled else { return nil }
        return await FilmPictureCut.makeCancellable(
            image, screen: screen, whole: longest, tone: tone,
            assetID: assetID, isPaired: isPaired, wantsDepth: wantsDepth
        )
    }

    func whole(_ image: UIImage, longest: CGFloat) async -> UIImage? {
        guard !Task.isCancelled else { return nil }
        await acquire()
        defer { release() }
        guard !Task.isCancelled else { return nil }
        return FilmPictureCut.whole(image, longest: longest)
    }

    func cutout(_ image: UIImage, focus: CGPoint, for wanted: FilmShowcaseWanted) async -> FilmCutoutPictures? {
        guard !Task.isCancelled else { return nil }
        await acquire()
        defer { release() }
        return Task.isCancelled ? nil : FilmCutoutPictures.make(image, focus: focus, for: wanted)
    }

    func cityDaySoft(_ image: UIImage) async -> UIImage? {
        guard !Task.isCancelled else { return nil }
        await acquire()
        defer { release() }
        guard !Task.isCancelled else { return nil }
        return FilmPictureCut.soft(image)
    }

    func cityDayDepth(_ image: UIImage, assetID: AssetID? = nil) async -> FilmDepthMap? {
        guard !Task.isCancelled else { return nil }
        await acquire()
        defer { release() }
        guard !Task.isCancelled else { return nil }
        return await FilmPictureCut.cityDayDepth(image, assetID: assetID)
    }

    func framingFocus(_ image: UIImage, aspect: Double) async -> CGPoint {
        guard !Task.isCancelled else { return CGPoint(x: 0.5, y: 0.42) }
        await acquire()
        defer { release() }
        guard !Task.isCancelled, let cg = image.cgImage else {
            return CGPoint(x: 0.5, y: aspect < 1 ? 0.36 : 0.44)
        }
        let scene = FilmDepthExtractor.analyzeScene(cg)
        let framing = FilmPhotoFraming.plan(
            imageAspect: aspect,
            screenAspect: 0.75,
            focus: (x: Double(scene.focus.x), y: Double(scene.focus.y)),
            faces: scene.faces,
            salientBoxes: scene.salientBoxes,
            isPaired: true,
            edition: .journey
        )
        return CGPoint(
            x: framing.cropWindow.x + framing.focusX * framing.cropWindow.width,
            y: framing.cropWindow.y + framing.focusY * framing.cropWindow.height
        )
    }
}

enum FilmPictureCut {
    struct Cut: @unchecked Sendable {
        let large: UIImage
        let round: UIImage
        let soft: UIImage?
        var gallery: UIImage?
        var focus = CGPoint(x: 0.5, y: 0.5)
        var whole: UIImage?
        var window = CGRect(x: 0, y: 0, width: 1, height: 1)
        var hue: Double?
        var presentation: FilmPhotoPresentation = .fullBleed
        var depthLarge: FilmDepthMap?
        var depthWhole: FilmDepthMap?
    }

    private nonisolated static func standardFormat(opaque: Bool = true) -> UIGraphicsImageRendererFormat {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = opaque
        format.preferredRange = .standard
        return format
    }

    nonisolated static func make(
        _ image: UIImage,
        screen: CGSize,
        whole longest: CGFloat? = nil,
        tone: Bool = false,
        assetID: AssetID? = nil,
        isPaired: Bool = false,
        wantsDepth: Bool = false
    ) async -> Cut {
        await build(image, screen: screen, whole: longest, tone: tone, assetID: assetID,
                    isPaired: isPaired, wantsDepth: wantsDepth, checkCancellation: false)
            ?? Cut(large: image, round: image, soft: nil)
    }

    nonisolated static func makeCancellable(
        _ image: UIImage,
        screen: CGSize,
        whole longest: CGFloat? = nil,
        tone: Bool = false,
        assetID: AssetID? = nil,
        isPaired: Bool = false,
        wantsDepth: Bool = false
    ) async -> Cut? {
        await build(image, screen: screen, whole: longest, tone: tone, assetID: assetID,
                    isPaired: isPaired, wantsDepth: wantsDepth, checkCancellation: true)
    }

    private nonisolated static func build(
        _ image: UIImage,
        screen: CGSize,
        whole longest: CGFloat?,
        tone: Bool,
        assetID: AssetID?,
        isPaired: Bool,
        wantsDepth: Bool,
        checkCancellation: Bool
    ) async -> Cut? {
        let size = image.size
        guard size.width >= 1, size.height >= 1, screen.width >= 1, screen.height >= 1 else {
            return Cut(large: image, round: image, soft: nil)
        }
        if checkCancellation, Task.isCancelled { return nil }
        let format = standardFormat()
        let uprightSmall = uprightPreview(of: image, format: format)

        let crop: CGRect
        let inCut: CGPoint
        let presentation: FilmPhotoPresentation
        var fullDepth: FilmDepthMap?

        if wantsDepth, let cgSmall = uprightSmall.cgImage {
            let scene = FilmDepthExtractor.analyzeScene(cgSmall)
            if checkCancellation, Task.isCancelled { return nil }
            let framing = FilmPhotoFraming.plan(
                imageAspect: Double(size.width / size.height),
                screenAspect: Double(screen.width / screen.height),
                focus: (x: Double(scene.focus.x), y: Double(scene.focus.y)),
                faces: scene.faces,
                salientBoxes: scene.salientBoxes,
                isPaired: isPaired,
                edition: .journey
            )
            crop = CGRect(x: CGFloat(framing.cropWindow.x) * size.width,
                          y: CGFloat(framing.cropWindow.y) * size.height,
                          width: max(CGFloat(framing.cropWindow.width) * size.width, 1),
                          height: max(CGFloat(framing.cropWindow.height) * size.height, 1))
            inCut = CGPoint(x: framing.focusX, y: framing.focusY)
            presentation = framing.presentation
            fullDepth = await FilmDepthExtractor.extract(uprightCG: cgSmall, assetID: assetID, scene: scene)
        } else {
            let focus = await attention(uprightSmall) ?? CGPoint(x: 0.5, y: 0.45)
            crop = window(image: size, screen: screen, focus: focus)
            inCut = CGPoint(x: min(max((focus.x * size.width - crop.minX) / crop.width, 0), 1),
                            y: min(max((focus.y * size.height - crop.minY) / crop.height, 0), 1))
            presentation = .fullBleed
        }
        if checkCancellation, Task.isCancelled { return nil }

        let maxLargeCap = 2_048.0 / max(crop.width, crop.height, 1)
        let factor = min(min(screen.width / crop.width, screen.height / crop.height), min(maxLargeCap, image.scale))
        let target = CGSize(width: max(1, (crop.width * factor).rounded()), height: max(1, (crop.height * factor).rounded()))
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
        let fullFocus = CGPoint(
            x: min(max((crop.minX + inCut.x * crop.width) / size.width, 0), 1),
            y: min(max((crop.minY + inCut.y * crop.height) / size.height, 0), 1)
        )
        let gallery = galleryPrint(from: image, focus: fullFocus, format: format)
        if checkCancellation, Task.isCancelled { return nil }

        let fallbackPrintCap = min(max(screen.width, screen.height) * FilmPictures.printPixelShare,
                                   FilmPictures.longestPrintPixels)
        let resolvedLongest = longest ?? (presentation == .editorialPrint ? fallbackPrintCap : nil)
        let all = resolvedLongest.map { whole(image, longest: $0) }
        if checkCancellation, Task.isCancelled { return nil }

        let cutRect = CGRect(x: crop.minX / size.width, y: crop.minY / size.height,
                             width: crop.width / size.width, height: crop.height / size.height)
        let softImage = soft(large)
        let readHue = tone ? hue(large) : nil
        let usesLargeMetal = wantsDepth && presentation == .fullBleed
        let usesWholeMetal = wantsDepth && presentation == .editorialPrint
        let preparedLarge = (usesLargeMetal || usesWholeMetal) ? large : (large.preparingForDisplay() ?? large)
        let croppedDepth = fullDepth?.cropped(to: cutRect, focus: inCut)
        let depthLarge = usesLargeMetal ? croppedDepth?.withPrebuiltTextures(for: large) : croppedDepth
        let depthWhole = (usesWholeMetal ? all : nil).flatMap { fullDepth?.withPrebuiltTextures(for: $0) }
        if checkCancellation, Task.isCancelled { return nil }

        return Cut(
            large: preparedLarge,
            round: round,
            soft: softImage,
            gallery: gallery,
            focus: inCut,
            whole: all,
            window: cutRect,
            hue: readHue,
            presentation: presentation,
            depthLarge: depthLarge,
            depthWhole: depthWhole
        )
    }

    nonisolated static func cityDayDepth(_ image: UIImage, assetID: AssetID? = nil) async -> FilmDepthMap? {
        let format = standardFormat()
        let upright = uprightPreview(of: image, format: format)
        guard let cg = upright.cgImage else { return nil }
        let scene = FilmDepthExtractor.analyzeScene(cg)
        let extracted = await FilmDepthExtractor.extract(uprightCG: cg, assetID: assetID, scene: scene)
        return extracted.withPrebuiltTextures(for: image)
    }

    private nonisolated static func uprightPreview(of image: UIImage, format: UIGraphicsImageRendererFormat) -> UIImage {
        let longest: CGFloat = 512
        let scale = min(longest / max(image.size.width, image.size.height, 1), 1)
        let small = CGSize(width: max(1, (image.size.width * scale).rounded()),
                           height: max(1, (image.size.height * scale).rounded()))
        return UIGraphicsImageRenderer(size: small, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: small))
        }
    }

    private nonisolated static func galleryPrint(from large: UIImage, focus: CGPoint,
                                                 format: UIGraphicsImageRendererFormat) -> UIImage {
        let target = CGSize(width: 200, height: 256)
        let src = large.size
        guard src.width >= 1, src.height >= 1 else { return large }
        let box = window(image: src, screen: target, focus: focus)
        let scale = target.width / max(box.width, 1)
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            large.draw(in: CGRect(x: -box.minX * scale, y: -box.minY * scale, width: src.width * scale, height: src.height * scale))
        }
    }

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

    nonisolated static func whole(_ image: UIImage, longest: CGFloat) -> UIImage {
        let size = image.size
        guard size.width >= 1, size.height >= 1 else { return image }
        let factor = min(longest / max(size.width * image.scale, size.height * image.scale), 1) * image.scale
        let target = CGSize(width: max(1, (size.width * factor).rounded()), height: max(1, (size.height * factor).rounded()))
        let format = standardFormat()
        let drawn = UIGraphicsImageRenderer(size: target, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: target)) }
        return drawn.preparingForDisplay() ?? drawn
    }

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
    static let softening = -0.3

    nonisolated static func window(image size: CGSize, screen: CGSize, focus: CGPoint) -> CGRect {
        let aspect = screen.width / screen.height
        var width = size.width, height = size.height
        if width / height > aspect { width = height * aspect } else { height = width / aspect }
        let x = min(max(focus.x * size.width - width / 2, 0), size.width - width)
        let y = min(max(focus.y * size.height - height / 2, 0), size.height - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    nonisolated static func attention(_ uprightPreview: UIImage) async -> CGPoint? {
        guard let cgImage = uprightPreview.cgImage,
              let observation = try? await GenerateAttentionBasedSaliencyImageRequest().perform(on: cgImage, orientation: .up)
        else { return nil }
        var x = 0.0, y = 0.0, weight = 0.0
        for object in observation.salientObjects {
            let box = object.boundingBox.cgRect
            let w = Double(max(object.confidence, 0.05)) * Double(box.width * box.height)
            x += Double(box.midX) * w
            y += Double(1 - box.midY) * w
            weight += w
        }
        guard weight > 0 else { return nil }
        return CGPoint(x: x / weight, y: y / weight)
    }
}
