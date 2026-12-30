#if ALBUMIST_OWNER
import AlbumistCore
import AlbumistMap
import AlbumistSunWidget
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// Makes one photo into the ten pictures of a day of the sun widget and puts them into the folder it shares with it (A254, E30-203). Only from
/// what lies on the iPhone, nothing from iCloud, and away from the main thread.
struct SunWidgetDrawing: Sendable {
    let folder: SunWidgetFolder
    let moon: SunWidgetMoonMap
    /// Pixels per point of this iPhone.
    let scale: Double

    /// Albumist's own landscapes for the small size, and for a library without a photo that suits (free pictures, `SOURCE.md`).
    static let landscapes = ["sun-cypresses", "sun-lake", "sun-road", "sun-falls"]

    init?(folder: SunWidgetFolder, scale: Double) {
        guard let map = Self.bundled("sun-moon"), let pixels = FilmCutoutPictures.pixels(map, longest: 1_024) else { return nil }
        (self.folder, self.scale, moon) = (folder, scale, SunWidgetMoonMap(pixels))
    }

    private static func bundled(_ name: String) -> UIImage? {
        Bundle.main.path(forResource: name, ofType: "webp").flatMap(UIImage.init(contentsOfFile:))
    }

    /// - Parameters:
    ///   - night: the evening whose moon it is.
    ///   - trip: the photo's trip; nil for a landscape.
    func make(_ source: SunWidgetSupply.Source, _ size: SunWidgetSize, night: Date, trip: SunWidgetPlan.Trip?) async -> SunWidgetSupply.Outcome {
        guard Self.mayGoOn else { return .stopped }
        // First whether it lies on the iPhone sharp enough: for one that is only in iCloud nothing is worked out (BEFUNDE Z784), and its small
        // blurred stand-in does not say whether the sun has room.
        let columns = (size.points.width * scale).rounded(), rows = (size.points.height * scale).rounded(), least = CGSize(width: columns, height: rows)
        guard let first = await picture(source, least), ThumbnailRequest.isSharp(first, for: least) else { return Self.mayGoOn ? .notHere : .stopped }
        let side = Double(SunWidgetScenery.smallSide)
        guard let small = FilmCutoutPictures.pixels(first, longest: side), let scenery = SunWidgetScenery(small: small, size: size) else { return .noRoom }
        let whole = CGSize(width: columns / scenery.spot.width, height: rows / scenery.spot.height)
        guard let photo = await picture(source, whole), ThumbnailRequest.isSharp(photo, for: whole) else { return Self.mayGoOn ? .notHere : .stopped }
        guard let part = Self.part(of: photo, at: scenery.spot, whole: whole, columns: Int(columns), rows: Int(rows)) else { return .notHere }
        var files: [SunWidgetFolder.File] = [], isWhole = true
        let pictures = scenery.pictures(part: part, moon: moon, night: night) { number, picture, ink in
            let layers = [("back", picture.back), ("sun", picture.sun), ("front", picture.front)] + (ink.map { [("ink", $0)] } ?? [])
            for (name, layer) in layers where layer.width > 0 && layer.height > 0 {
                guard let data = Self.encoded(layer, isOpaque: name == "back") else { isWhole = false; return false }
                files.append(.init(name, number, data))
            }
            return Self.mayGoOn
        }
        guard let pictures else { return isWhole ? .stopped : .notHere }
        let name = UUID().uuidString
        do { try folder.add(scene: name, files: files) } catch { return .stopped }
        return .made(.init(name: name, source: source.name, trip: trip, pictures: pictures))
    }

    /// Not while the iPhone is hot or saves power: there is time until tomorrow.
    static var mayGoOn: Bool {
        let info = ProcessInfo.processInfo
        return !Task.isCancelled && !info.isLowPowerModeEnabled && info.thermalState != .serious && info.thermalState != .critical
    }

    private func picture(_ source: SunWidgetSupply.Source, _ pixels: CGSize) async -> UIImage? {
        switch source {
        case .landscape(let name): return Self.bundled(name)
        case .photo(let candidate):
            guard await ThumbnailCache.shared.isInSight(candidate.photo) else { return nil }
            return await ThumbnailCache.shared.largeImage(for: candidate.photo, pixels: pixels)
        }
    }

    /// The part of the photo that shows, with the photo drawn `whole` large.
    private static func part(of photo: UIImage, at spot: SunWidgetSpot, whole: CGSize, columns: Int, rows: Int) -> FilmPixels? {
        guard let image = photo.cgImage, let colors = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var bytes = [UInt8](repeating: 0, count: columns * rows * 4)
        let isDrawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns * 4,
                                          space: colors, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .high
            // The context counts from below.
            context.draw(image, in: CGRect(x: -spot.x * whole.width, y: Double(rows) - whole.height + spot.y * whole.height,
                                           width: whole.width, height: whole.height))
            return true
        }
        return isDrawn ? FilmPixels(width: columns, height: rows, bytes: bytes) : nil
    }

    /// Small on the iPhone and with its transparency; where it cannot be written that way, as a JPEG or PNG.
    private static func encoded(_ layer: SunWidgetPicture.Layer, isOpaque: Bool) -> Data? {
        let alpha = isOpaque ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast
        guard let colors = CGColorSpace(name: CGColorSpace.sRGB), let bytes = CGDataProvider(data: Data(layer.bytes) as CFData),
              let image = CGImage(width: layer.width, height: layer.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: layer.width * 4, space: colors,
                                  bitmapInfo: CGBitmapInfo(rawValue: alpha.rawValue), provider: bytes, decode: nil, shouldInterpolate: true,
                                  intent: .defaultIntent) else { return nil }
        for type in [UTType.heic, isOpaque ? .jpeg : .png] {
            let data = NSMutableData()
            guard let file = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { continue }
            CGImageDestinationAddImage(file, image, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
            if CGImageDestinationFinalize(file) { return data as Data }
        }
        return nil
    }
}
#endif
