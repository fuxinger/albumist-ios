import CoreImage
import Photos
import UIKit
import AlbumistCore

/// The light a photo keeps beside its ordinary picture (a gain map, as the iPhone's camera writes it), read from the photo's
/// own file: the second way, for a photo Photos hands out without it (`BrightCopies`). The file is only read, from what is on
/// the iPhone, and one at a time: each is opened whole. By Core Image, because Photos, UIKit and ImageIO all bring out no more
/// light than the screen they run on can show, and in the simulator that is none (Mac run 51473951516).
enum PhotoFileLight {
    enum Found: Sendable {
        /// The photo's picture with its light, at the pixels it is drawn at.
        case picture(UIImage)
        /// The file keeps no light, or is too large to be opened for it (`PhotoLight.mayOpenFile`).
        case ordinary
        /// Photos did not hand the file out (in iCloud, no answer in time) or it cannot be read: nothing is known.
        case unread
        /// The user left the app while it was drawn: iOS refuses the graphics chip's work in the background, and what is drawn then is
        /// undefined, mostly black (`FilmSmallerSizes`). It lay over the photo, and a cover's was kept (BEFUNDE Z661).
        case refused
    }

    private static let turns = TakeTurns(most: 1)

    static func look(at asset: ThumbnailRequest.Asset, _ wish: BrightCopies.Wish) async -> Found {
        guard PhotoLight.mayOpenFile(of: PixelSize(width: Double(asset.value.pixelWidth), height: Double(asset.value.pixelHeight))) else { return .ordinary }
        return await turns.run {
            guard let data = await file(of: asset), !Task.isCancelled else { return .unread }
            return look(in: data, at: wish.target, fills: !wish.fits)
        } ?? .unread
    }

    /// Drawn no larger than it shows, in ten bits a colour: as many bytes as the ordinary picture.
    static func look(in data: Data, at target: PixelSize, fills: Bool) -> Found {
        guard let photo = CIImage(data: data, options: [.expandToHDR: true, .applyOrientationProperty: true]) else { return .unread }
        // How many times white its brightest may be; an ordinary photo says 1.
        guard photo.contentHeadroom > 1 else { return .ordinary }
        let whole = PixelSize(width: photo.extent.width, height: photo.extent.height), size = PhotoLight.drawnSize(of: whole, at: target, fills: fills)
        guard size.width >= 1, let colors = CGColorSpace(name: CGColorSpace.itur_2100_PQ) else { return .unread }
        let small = photo.transformed(by: CGAffineTransform(scaleX: size.width / whole.width, y: size.height / whole.height), highQualityDownsample: true)
        let area = CGRect(origin: small.extent.origin, size: CGSize(width: size.width, height: size.height))
        let drawn = CIContext(options: [.workingFormat: CIFormat.RGBAh, .cacheIntermediates: false])
            .createCGImage(small, from: area, format: .RGB10, colorSpace: colors)
        guard PhotoLight.chipHasDrawn else { return .refused }
        return drawn.map { .picture(UIImage(cgImage: $0)) } ?? .unread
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
