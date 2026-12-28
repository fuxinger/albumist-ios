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
    /// The photos found without light of their own, by id and last change.
    private var known = KnownPhotoLight()
    /// Whether a photo Photos hands out without light is looked at in its file (`PhotoFileLight`). A Mac and Fuchs' iPhone say
    /// which way brings an iPhone photo's light; if Photos alone does, this goes, and `PhotoFileLight` with it.
    nonisolated static let looksIntoFiles = true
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
    /// asked, so scrolling through a grid asks for nothing. `readsFile`: `PhotoLight.readsFile`.
    func picture(_ wish: Wish, over shown: PixelSize, kind: PhotoLightTally.Kind, rest: Duration, readsFile: Bool = false) async -> UIImage? {
        guard let source = await source(of: wish.id), !Task.isCancelled else { return nil }
        let readsFile = readsFile && Self.looksIntoFiles, way = known.way(to: source.version, readsFile: readsFile)
        guard way != .nowhere else { return nil }
        let key = "\(source.version)|\(Int(wish.pixels.width))x\(Int(wish.pixels.height))|\(wish.fits)" as NSString
        if let picture = kept.object(forKey: key) { return covers(picture, wish, shown) ? picture : nil }
        if rest > .zero {
            try? await Task.sleep(for: rest)
            guard !Task.isCancelled else { return nil }
        }
        let started = ContinuousClock.now
        // Nil: never its turn.
        guard let answer = await turns.run({ await Self.load(source, wish, way, readsFile) }), !Task.isCancelled else { return nil }
        let milliseconds = Int((ContinuousClock.now - started) / .milliseconds(1))
        guard let picture = remember(answer, source.version, kind, milliseconds) else { return nil }
        // The photo view's pictures, the lifted one and the journey's are as large as the screen: only the one on screen, never kept.
        if kind.isKept { kept.setObject(picture, forKey: key, cost: picture.bytesInMemory) }
        return covers(picture, wish, shown) ? picture : nil
    }

    /// Counts the answer for the report and keeps in mind which photos have no light; the bright picture, if there is one.
    private func remember(_ answer: Answer, _ version: String, _ kind: PhotoLightTally.Kind, _ milliseconds: Int) -> UIImage? {
        var found: UIImage?
        switch answer {
        case .bright(let picture, _): found = picture
        case .leftOut: known.found(nothingFor: version, sawFile: false)
        case .ordinary: known.found(nothingFor: version, sawFile: true)
        case .unsure: break
        case .refused: tally.refused(kind)
        }
        tally.loaded(kind, bright: found != nil, fromFile: answer.isFromFile, milliseconds: milliseconds, bytes: found?.bytesInMemory ?? 0)
        return found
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

    private enum Answer: Sendable {
        case bright(UIImage, fromFile: Bool = false)
        /// Photos handed the photo out without light; what its file says is not known.
        case leftOut
        /// Neither has any.
        case ordinary
        /// Nothing is known: Photos has only a small preview (the photo is in iCloud), or did not answer.
        case unsure
        /// Drawn while the user left the app (`PhotoFileLight.Found.refused`): asked for again the next time it shows.
        case refused

        var isFromFile: Bool { if case .bright(_, true) = self { true } else { false } }
    }

    /// Photos first, then the photo's file, where that may be looked at.
    nonisolated private static func load(_ source: Source, _ wish: Wish, _ way: KnownPhotoLight.Way, _ readsFile: Bool) async -> Answer {
        if let given = source.given { return given.isHighDynamicRange ? .bright(given) : .leftOut }
        guard let asset = source.asset else { return .unsure }
        if way == .photos {
            let answer = await handedOut(asset, wish)
            guard readsFile, case .leftOut = answer, !Task.isCancelled else { return answer }
        }
        switch await PhotoFileLight.look(at: asset, wish) {
        case .picture(let picture): return picture.isHighDynamicRange ? .bright(picture, fromFile: true) : .ordinary
        case .ordinary: return .ordinary
        case .unread: return .unsure
        case .refused: return .refused
        }
    }

    /// The picture in the photo's own light as Photos hands it out, decoded off the main thread.
    nonisolated private static func handedOut(_ asset: ThumbnailRequest.Asset, _ wish: Wish) async -> Answer {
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
                    answer.finish(image.map { $0.isHighDynamicRange ? .bright($0) : isPreview ? .unsure : .leftOut })
                })
            }
        } onCancel: {
            answer.cancel()
        }
        guard let loaded, !Task.isCancelled, case .bright(let picture, _) = loaded else { return loaded ?? .unsure }
        if PhotoLight.isTooLarge(PixelSize(of: picture), at: wish.target, fills: !wish.fits) { return .leftOut }
        return .bright(await picture.byPreparingForDisplay() ?? picture)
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
        known.forget()
        kept.removeAllObjects()
    }
}

extension PixelSize {
    init(of picture: UIImage) {
        self.init(width: Double(picture.size.width * picture.scale), height: Double(picture.size.height * picture.scale))
    }
}
