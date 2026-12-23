import CoreGraphics
import UIKit
import AlbumistMap

/// A photo taken apart for its depth at a landing that takes its time (`FilmCutout`), as pictures to show. Worked out on this
/// iPhone from the photo's points alone and only kept in memory while its stop is near.
struct FilmCutoutPictures: @unchecked Sendable {
    let stage: FilmDepthStage
    let aspect: Double
    let ground: UIImage
    let subject: UIImage
    let shadow: UIImage
    /// How long that took.
    let seconds: Double

    /// The subject's shadow on the sky behind it.
    private nonisolated static let shade = 0.4

    /// nil where the photo does not carry the effect (`FilmCutout.Quality.carries`): it stays as it is.
    nonisolated static func make(_ photo: UIImage, focus: CGPoint, for wanted: FilmShowcaseWanted) -> FilmCutoutPictures? {
        let clock = ContinuousClock(), start = clock.now
        guard let cutout = cutout(photo), let shadow = shadow(of: cutout),
              let ground = picture(cutout.ground, width: cutout.width, height: cutout.height),
              let subject = picture(cutout.subject, width: cutout.width, height: cutout.height) else { return nil }
        let stage = FilmDepthStage(cutout: cutout, focus: (Double(focus.x), Double(focus.y)), on: wanted.screen, words: wanted.words)
        return FilmCutoutPictures(stage: stage, aspect: Double(cutout.width) / Double(max(cutout.height, 1)), ground: ground, subject: subject,
                                  shadow: shadow, seconds: (clock.now - start) / .seconds(1))
    }

    nonisolated static func cutout(_ photo: UIImage) -> FilmCutout? {
        guard let small = pixels(photo, longest: CGFloat(FilmCutout.smallSide)), let points = pixels(photo, longest: .infinity),
              !Task.isCancelled else { return nil }
        return FilmCutout(photo: points, small: small)
    }

    nonisolated static func shadow(of cutout: FilmCutout) -> UIImage? {
        cutout.shadow(shade).flatMap { picture($0.bytes, width: $0.width, height: $0.height) }
    }

    /// The photo's points, at most `longest` along its longer side.
    nonisolated static func pixels(_ photo: UIImage, longest: CGFloat) -> FilmPixels? {
        guard let image = photo.cgImage, image.width > 0, image.height > 0 else { return nil }
        let share = min(longest / CGFloat(max(image.width, image.height)), 1)
        let width = max(Int((CGFloat(image.width) * share).rounded()), 1), height = max(Int((CGFloat(image.height) * share).rounded()), 1)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: colors, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? FilmPixels(width: width, height: height, bytes: bytes) : nil
    }

    private nonisolated static func picture(_ bytes: [UInt8], width: Int, height: Int) -> UIImage? {
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: colors,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil,
                                  shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        let picture = UIImage(cgImage: image)
        return picture.preparingForDisplay() ?? picture
    }

    nonisolated static var colors: CGColorSpace { CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB() }
}

extension FilmPictures {
    /// Takes the photo of a landing that takes its time apart, once it is there.
    func startCutout(_ stop: Int) {
        guard let wanted = showcases[stop], cutouts[stop] == nil, cutoutLoads[stop] == nil, let photo = whole[stop] else { return }
        let focus = fanAsset(0, for: stop).focus
        cutoutLoads[stop] = Task { [weak self] in
            let made = await FilmImagePipeline.shared.cutout(photo, focus: CGPoint(x: focus.x, y: focus.y), for: wanted)
            guard !Task.isCancelled, let self else { return }
            self.cutoutLoads[stop] = nil
            if let made, self.whole[stop] === photo { self.cutouts[stop] = made }
        }
    }

    func keepCutouts(_ wanted: Set<Int>) {
        for stop in cutouts.keys where !wanted.contains(stop) { cutouts[stop] = nil }
        for (stop, load) in cutoutLoads where !wanted.contains(stop) {
            load.cancel()
            cutoutLoads[stop] = nil
        }
    }
}
