import ImageIO
import Photos
import UIKit
import AlbumistCore

/// The light a photo keeps beside its ordinary picture (a gain map, as the iPhone's camera writes it), read from the photo's
/// own file: the second way, for a photo Photos hands out without it (`BrightCopies`). The file is only read, from what is on
/// the iPhone, and one at a time: each is opened whole.
enum PhotoFileLight {
    enum Found: Sendable {
        /// The photo's picture with its light, at the pixels it is drawn at.
        case picture(UIImage)
        /// The file was read and keeps no light: an ordinary photo.
        case ordinary
        /// Photos did not hand the file out (in iCloud, no answer in time) or it cannot be read: nothing is known.
        case unread
    }

    private static let turns = TakeTurns(most: 1)

    static func look(at asset: ThumbnailRequest.Asset, _ wish: BrightCopies.Wish) async -> Found {
        await turns.run {
            guard let data = await file(of: asset), !Task.isCancelled else { return .unread }
            return look(in: data, at: wish.target, fills: !wish.fits)
        } ?? .unread
    }

    /// Decoded no larger than it is drawn: a photo of 48 megapixels never stands in memory for a card.
    static func look(in data: Data, at target: PixelSize, fills: Bool) -> Found {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return .unread }
        let index = CGImageSourceGetPrimaryImageIndex(source)
        guard let size = size(source, index) else { return .unread }
        let maps = [kCGImageAuxiliaryDataTypeISOGainMap, kCGImageAuxiliaryDataTypeHDRGainMap]
        guard maps.contains(where: { CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, index, $0) != nil }) else { return .ordinary }
        let options: [CFString: Any] = [
            kCGImageSourceDecodeRequest: kCGImageSourceDecodeToHDR,
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: PhotoLight.longSide(of: size, at: target, fills: fills)
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary).map { .picture(UIImage(cgImage: $0)) } ?? .unread
    }

    /// As the photo is seen, not as the camera was held.
    private static func size(_ source: CGImageSource, _ index: Int) -> PixelSize? {
        guard let facts = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let width = facts[kCGImagePropertyPixelWidth] as? Double, let height = facts[kCGImagePropertyPixelHeight] as? Double else { return nil }
        let isTurned = (facts[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        return isTurned ? PixelSize(width: height, height: width) : PixelSize(width: width, height: height)
    }

    private static func file(of asset: ThumbnailRequest.Asset) async -> Data? {
        let answer = PhotoKitAnswer.image(fallback: Data?.none)
        answer.limit(.seconds(15))
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard answer.begin(continuation) else { return }
                let options = PHImageRequestOptions()
                options.isNetworkAccessAllowed = false
                options.deliveryMode = .highQualityFormat
                answer.started(PHImageManager.default().requestImageDataAndOrientation(for: asset.value, options: options) { data, _, _, _ in
                    answer.finish(data)
                })
            }
        } onCancel: {
            answer.cancel()
        }
    }
}
