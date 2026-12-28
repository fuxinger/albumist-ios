import CoreImage
import Metal
import QuartzCore
import UIKit
import AlbumistCore

/// A photo in its own light (HDR, E30-140) for the graphics chip: while a large photo answers a tilt (A220) the chip draws it, and it has
/// to be as bright as `BrightCopy` showed it a moment before. By Core Image, as `PhotoFileLight`: it maps nothing down to white.
struct PhotoLightTexture: @unchecked Sendable {
    let texture: any MTLTexture
    /// How many times white its brightest may be.
    let headroom: Double
    /// How bright it shows (`PhotoLight`): the very same as the copy it takes over from.
    let level: PhotoLight

    /// Numbers over 1 are brighter than white.
    nonisolated static let format = MTLPixelFormat.rgba16Float
    nonisolated static var colors: CFString { CGColorSpace.extendedDisplayP3 }
    /// A picture that does not say how bright it is meant: as bright as a photo in PQ is taken to be, 1,000 nits over a white of 203.
    private nonisolated static let usualHeadroom = 1_000 / 203.0

    /// Off the main thread. Nil: it cannot be drawn, and the photo then does not answer (it never loses its light by a tilt).
    @concurrent
    nonisolated static func made(of picture: UIImage, level: PhotoLight, on device: any MTLDevice) async -> PhotoLightTexture? {
        guard picture.imageOrientation == .up, picture.isHighDynamicRange, let bright = picture.cgImage, let space = CGColorSpace(name: colors),
              let linear = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3) else { return nil }
        let photo = CIImage(cgImage: bright), share = min(2_048 / Double(max(bright.width, bright.height)), 1)
        let width = max(Int((Double(bright.width) * share).rounded()), 2), height = max(Int((Double(bright.height) * share).rounded()), 2)
        let fits = CGAffineTransform(scaleX: Double(width) / Double(bright.width), y: Double(height) / Double(bright.height))
        let small = share < 1 ? photo.transformed(by: fits, highQualityDownsample: true) : photo
        // Four half-precise numbers a point, the upper row first.
        var points = [UInt16](repeating: 0, count: width * height * 4)
        points.withUnsafeMutableBytes { room in
            guard let base = room.baseAddress else { return }
            CIContext(options: [.workingFormat: CIFormat.RGBAh, .workingColorSpace: linear, .cacheIntermediates: false])
                .render(small, toBitmap: base, rowBytes: width * 8, bounds: CGRect(x: 0, y: 0, width: width, height: height), format: .RGBAh, colorSpace: space)
        }
        // The user left the app meanwhile: mostly black.
        guard PhotoLight.chipHasDrawn else { return nil }
        let form = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: true)
        form.usage = [.shaderRead]
        guard !Task.isCancelled, let empty = device.makeTexture(descriptor: form), let queue = FilmDepthMetalPipeline.shared?.commandQueue else { return nil }
        points.withUnsafeBytes { room in
            guard let base = room.baseAddress else { return }
            empty.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: base, bytesPerRow: width * 8)
        }
        guard let texture = queue.withSmallerSizes(empty) else { return nil }
        let says = Double(bright.contentHeadroom)
        return PhotoLightTexture(texture: texture, headroom: says > 1 ? says : usualHeadroom, level: level)
    }
}

extension PhotoLightTexture? {
    /// The layer shows light over white from now on, as bright as SwiftUI shows the photo at this level (`Image.allowedDynamicRange`), or
    /// (nil) ordinary pictures in `colors`.
    @MainActor
    func show(on layer: CAMetalLayer, colors: CFString) {
        layer.pixelFormat = self == nil ? .bgra8Unorm : PhotoLightTexture.format
        layer.colorspace = CGColorSpace(name: self == nil ? colors : PhotoLightTexture.colors)
        layer.preferredDynamicRange = self?.level.layerRange ?? .automatic
        layer.contentsHeadroom = self?.headroom ?? 0
        layer.toneMapMode = self == nil ? .automatic : .ifSupported
    }
}

extension PhotoLight {
    /// Whether the graphics chip worked for the app until now: asked right after Core Image drew with it. In the background it does not,
    /// and Core Image does not say so (`MTLCommandQueue.isAnswering`). Waits for the chip: off the main thread.
    nonisolated static var chipHasDrawn: Bool { FilmDepthMetalPipeline.shared?.commandQueue.isAnswering ?? true }

    var layerRange: CALayer.DynamicRange {
        switch self {
        case .standard: .standard
        case .softened: .constrainedHigh
        case .full: .high
        }
    }
}
