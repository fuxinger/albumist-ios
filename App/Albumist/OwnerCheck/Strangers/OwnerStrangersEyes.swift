#if ALBUMIST_OWNER
import Foundation
import ImageIO
import AlbumistCore

/// Asks Vision on this iPhone about one of the strangers' pictures what the analysis asks about a photo (`VisionAnalyzer`), in memory and only
/// there (A243). It draws nothing on a screen and hands no picture on.
enum OwnerStrangersEyes {
    /// The sizes the analysis asks Photos for: the preview it looks at, and the one it reads text on.
    static let preview = Int(PreviewCache.size.width), readable = 2_400

    /// Whether Vision answers just now: asked about a picture drawn here, a sky over a field.
    static func sees() async -> Bool {
        guard let context = CGContext(data: nil, width: 320, height: 240, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
        for (color, height) in [(CGColor(red: 0.4, green: 0.7, blue: 1, alpha: 1), 240), (CGColor(red: 0.3, green: 0.6, blue: 0.2, alpha: 1), 90)] {
            context.setFillColor(color)
            context.fill(CGRect(x: 0, y: 0, width: 320, height: height))
        }
        guard let image = context.makeImage() else { return false }
        return (try? await VisionAnalyzer.content(of: LoadedImage(cgImage: image, orientation: .up), classify: true)) != nil
    }

    static func look(_ picture: Data, _ photo: OwnerStrangers.Photo) async throws -> OwnerStrangersAnswer {
        let begun = ContinuousClock.now
        guard let source = CGImageSourceCreateWithData(picture as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let small = image(source, preview) else { return .init(photo: photo, problem: .unreadable) }
        var answer = OwnerStrangersAnswer(photo: photo, width: small.cgImage.width, height: small.cgImage.height)
        let memory = OwnerMemoryWatch.shared
        let content = try await memory.measures("motif") { try await VisionAnalyzer.content(of: small, classify: true) }
        answer.labels = content.labels.map { .init(name: $0.identifier, confidence: $0.confidence, isPrecise: $0.isPrecise == true) }
        (answer.beauty, answer.isUtility) = (content.aestheticsScore, content.isUtility)
        // Every photo of the list is a camera's (`OwnerStrangersWork.assets`): no screenshot among them.
        if content.needsTextRecognition(for: AssetSnapshot(id: AssetID(photo.id))) {
            answer.text = try await memory.measures("text") { try await text(source, small) }
        }
        answer.milliseconds = Int(begun.duration(to: .now) / .milliseconds(1))
        return answer
    }

    private static func text(_ source: CGImageSource, _ small: LoadedImage) async throws -> OwnerStrangersAnswer.Text? {
        guard let large = image(source, readable) else { return nil }
        let read = try await VisionAnalyzer.text(on: large, source: .original)
        // A preview too small to say anything is not asked about, and not counted among his own photos' (`ImageLoadStats`).
        let isLarge = max(small.cgImage.width, small.cgImage.height) >= VisionAnalyzer.smallestReadablePreview
        let nothing = isLarge ? try await VisionAnalyzer.showsNoText(small) : nil
        return .init(words: read.text, codes: read.barcodePayloads, openCode: read.openCode, nothingOnPreview: nothing)
    }

    /// The picture, upright, its longer side at most `side`.
    private static func image(_ source: CGImageSource, _ side: Int) -> LoadedImage? {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: side, kCGImageSourceShouldCacheImmediately: true]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { LoadedImage(cgImage: $0, orientation: .up) }
    }
}
#endif
