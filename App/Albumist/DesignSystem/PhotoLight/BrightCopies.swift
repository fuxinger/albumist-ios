import Photos
import UIKit
import AlbumistCore

/// The photos' HDR pictures for `BrightCopy`: asked of Photos only from what is on the iPhone, two at a time and the newest
/// first (each is made from the whole photo), kept for a while within a firm limit, and gone with iOS's memory warning.
/// A photo without light of its own is asked for once per launch.
@MainActor
final class BrightCopies {
    static let shared = BrightCopies()

    /// A picture as it is asked for.
    struct Wish: Equatable, Sendable {
        var id: AssetID
        /// The pixels it is drawn at.
        var pixels: CGSize
        /// Fitted into them, as the photo view shows a photo; otherwise it fills them.
        var fits = false

        var target: PixelSize { PixelSize(width: Double(pixels.width), height: Double(pixels.height)) }
    }

    /// What the kept pictures may take together: about two screens of tiles or a dozen cards.
    static let mostBytes = 48 * 1024 * 1024
    private let kept = NSCache<NSString, UIImage>()
    /// Photos (with the day of their last change) that have no light of their own.
    private var ordinary: Set<String> = []
    private static let mostOrdinary = 20_000
    private let turns = TakeTurns(most: 2)
    private var tally = PhotoLightTally()
    /// For the tests: the pictures Photos would hand out.
    private var given: [AssetID: UIImage]?

    private init() {
        kept.totalCostLimit = Self.mostBytes
        MemoryPressure.shared.register("photos in their own light", owner: self) { $0.kept.removeAllObjects() }
    }

    /// The HDR picture that may lie over `shown`, the ordinary one on screen; nil when the photo has none, Photos has only a
    /// small preview of it, or the caller went away. `rest`: how long the photo has to stay on screen before Photos is
    /// asked, so scrolling through a grid asks for nothing.
    func picture(_ wish: Wish, over shown: PixelSize, kind: PhotoLightTally.Kind, rest: Duration) async -> UIImage? {
        guard let source = await source(of: wish.id), !Task.isCancelled, !ordinary.contains(source.version) else { return nil }
        let key = "\(source.version)|\(Int(wish.pixels.width))x\(Int(wish.pixels.height))|\(wish.fits)" as NSString
        if let picture = kept.object(forKey: key) { return covers(picture, wish, shown) ? picture : nil }
        if rest > .zero {
            try? await Task.sleep(for: rest)
            guard !Task.isCancelled else { return nil }
        }
        let started = ContinuousClock.now
        // Nothing twice over: never its turn, or nothing on the iPhone.
        let answer = await turns.run { await Self.load(source, wish) } ?? nil
        guard let answer, !Task.isCancelled else { return nil }
        let picture = answer.picture, isBright = picture.isHighDynamicRange
        tally.loaded(kind, bright: isBright, milliseconds: Int((ContinuousClock.now - started) / .milliseconds(1)), bytes: Self.bytes(of: picture))
        guard isBright else {
            // A preview says nothing about the photo itself, which may come from iCloud any time.
            if !answer.isPreview {
                if ordinary.count >= Self.mostOrdinary { ordinary = [] }
                ordinary.insert(source.version)
            }
            return nil
        }
        // The photo view's pictures and the lifted one are as large as the screen: only the one on screen, never kept.
        if kind != .photoView { kept.setObject(picture, forKey: key, cost: Self.bytes(of: picture)) }
        return covers(picture, wish, shown) ? picture : nil
    }

    private func covers(_ picture: UIImage, _ wish: Wish, _ shown: PixelSize) -> Bool {
        PhotoLight.mayCover(PixelSize(of: picture), ordinary: shown, at: wish.target, fills: !wish.fits)
    }

    // MARK: Photos

    /// Where a photo's picture comes from: Photos, or the tests.
    private struct Source: Sendable {
        /// The photo and its last change: a photo edited in Photos is another one.
        var version: String
        var asset: ThumbnailRequest.Asset?
        var given: UIImage?
    }

    /// Nil: Photos does not know it, or it is a video, whose still is an ordinary picture (its player shows its light).
    private func source(of id: AssetID) async -> Source? {
        if let given { return given[id].map { Source(version: id.rawValue, given: $0) } }
        guard let asset = await ThumbnailCache.shared.asset(for: id), asset.value.mediaType == .image else { return nil }
        let changed = asset.value.modificationDate?.timeIntervalSinceReferenceDate ?? 0
        return Source(version: "\(id.rawValue)|\(changed)", asset: asset)
    }

    /// What Photos handed out; `isPreview`: a small one, the photo itself is in iCloud.
    private struct Answer: Sendable {
        var picture: UIImage
        var isPreview = false
    }

    /// The picture in the photo's own light, decoded off the main thread; an ordinary photo comes as an ordinary picture.
    nonisolated private static func load(_ source: Source, _ wish: Wish) async -> Answer? {
        if let given = source.given { return Answer(picture: given) }
        guard let asset = source.asset else { return nil }
        let answer = PhotoKitAnswer.image(fallback: Answer?.none)
        answer.limit(.seconds(15))
        let loaded = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard answer.begin(continuation) else { return }
                let options = PHImageRequestOptions()
                options.isNetworkAccessAllowed = false
                options.deliveryMode = .highQualityFormat
                options.resizeMode = .fast
                options.preferHDR = true
                // Without it Photos maps the light down to white (its default is 1).
                options.targetHDRHeadroom = 0
                answer.started(PHImageManager.default().requestImage(for: asset.value, targetSize: wish.pixels,
                                                                     contentMode: wish.fits ? .aspectFit : .aspectFill, options: options) { image, info in
                    let isPreview = [PHImageResultIsInCloudKey, PHImageResultIsDegradedKey].contains { (info?[$0] as? Bool) == true }
                    answer.finish(image.map { Answer(picture: $0, isPreview: isPreview) })
                })
            }
        } onCancel: {
            answer.cancel()
        }
        guard var loaded, !Task.isCancelled else { return nil }
        guard loaded.picture.isHighDynamicRange else { return loaded }
        loaded.picture = await loaded.picture.byPreparingForDisplay() ?? loaded.picture
        return loaded
    }

    nonisolated private static func bytes(of picture: UIImage) -> Int {
        guard let image = picture.cgImage else { return Int(picture.size.width * picture.scale * picture.size.height * picture.scale) * 4 }
        return image.bytesPerRow * image.height
    }

    // MARK: The report and the tests

    func turned(to level: PhotoLight) { tally.turned(to: level) }

    /// The diagnostic report's lines (`AppModel.diagnosticReport`).
    func reportLines() -> [String] {
        tally.lines(headroom: PhotoLightNow.shared.screenHeadroom, now: PhotoLightNow.shared.light(at: .photoView, contrast: .standard))
    }

    /// For the tests: these pictures instead of Photos', until `forgetGiven`.
    func give(_ pictures: [AssetID: UIImage]) { given = pictures }

    func forgetGiven() {
        given = nil
        ordinary = []
        kept.removeAllObjects()
    }
}

extension PixelSize {
    init(of picture: UIImage) {
        self.init(width: Double(picture.size.width * picture.scale), height: Double(picture.size.height * picture.scale))
    }
}
