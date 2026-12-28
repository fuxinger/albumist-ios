import CoreGraphics
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// A photo as the start page's stage shows it (A204): the very picture the album has on its cover, so nothing changes where the one becomes
/// the other.
struct TravelStagePhoto: Equatable, @unchecked Sendable {
    let id: AssetID
    /// The stage's part of the photo, pixel for pixel as wide as the screen, in the screen's own colours (`TravelBookCut`).
    let picture: CGImage
    /// What the shade under the words is worked out from: the part above the stage's foot, in few large points.
    let look: TravelStageShade.Look
    /// The whole photo, and the part of it that `picture` shows, in shares of its width and height: for the camera's way once a day.
    let whole: UIImage
    let window: CGRect
    /// `picture`, and a little of the photo around it (`softer`), so small that it is soft when it is drawn as large: behind the words.
    var soft: CGImage?
    /// Its light on the head of the sheet over its foot, in dark mode (`PageLight`, E30-148).
    var shine: CGImage?

    static func == (a: Self, b: Self) -> Bool { a.id == b.id && a.picture === b.picture }

    /// How much larger `soft` is than the stage: its border stays outside while the photo answers a tilt.
    var softer: CGSize { CGSize(width: 1 + 2 * FilmSwing.air / window.width, height: 1 + 2 * FilmSwing.air / window.height) }
    /// The photo reaches past the stage at every side: so much sharper it is asked for.
    var closer: CGFloat { TravelStageLoader.closer }
}

/// The faces in the stage's photos, one photo after the other. The page asks anew at every text size, and each question holds its thread: on
/// Swift's shared ones three of them stopped all of Albumist for good (`OwnQueue`).
enum TravelStageFaces {
    private static let looking = OwnQueue(label: "app.albumist.stage.faces")

    /// None for a photo that does not stand upright: they would lie elsewhere. Nil when the caller went away before its turn.
    /// - Parameter unknown: What counts when Vision gives no answer.
    static func found(in photo: UIImage, unknown: [FilmNormalizedRect] = []) async -> [FilmNormalizedRect]? {
        await looking.run {
            guard photo.imageOrientation == .up, let points = photo.cgImage else { return [] }
            return FilmDepthExtractor.faces(in: points) ?? unknown
        }
    }
}

/// Finds and cuts the stage's photos: the trip's own cover candidates (`AppModel.proposalCoverIDs`), only from the iPhone and only sharp ones
/// (`CoverLoader`), the first one where no face lies under the words.
enum TravelStageLoader {
    /// For which stage the photos are cut.
    struct Size: Hashable, Sendable {
        /// The screen's width in pixels.
        var columns: Int
        /// The part of the photo above the stage's foot, and where the words begin in it, in shares of the photo's height.
        var foot: Double
        var words: Double

        /// What is asked of Photos: the cut's own size, and the border around it.
        var pixels: CGSize {
            let closer = TravelStageLoader.closer
            return CGSize(width: (cut.width * closer).rounded(.up), height: (cut.height * closer).rounded(.up))
        }
        /// A photo sharp enough for the cut stays the trip's, also where its border makes it a little softer.
        var cut: CGSize {
            let cut = TravelBookCover.Photo(columns: columns)
            return CGSize(width: cut.columns, height: cut.rows)
        }
    }

    /// The stage shows the photo without a narrow border, which comes into sight when the iPhone is tilted (A220).
    static let closer: CGFloat = 1 / (1 - 2 * FilmSwing.air)

    enum Answer {
        case photo(TravelStagePhoto)
        /// No sharp photo on the iPhone: the calm ground in the colours of the first small preview.
        case none([Color])
        /// Photos did not answer: nothing is known, asked again a little later.
        case silent
    }

    /// One candidate as the stage would show it.
    private enum Found {
        case photo(TravelStagePhoto, hidesFace: Bool)
        case blurry([Color])
        case silent
    }

    @MainActor
    private static func look(for id: AssetID, size: Size) async -> Found {
        let loaded = await CoverLoader.load(CoverLoader.Request(ids: [id], pixels: size.pixels, least: size.cut))
        switch loaded.shown {
        case .photo(let image, let focus):
            guard let made = await cut(image, id: id, focus: focus, size: size) else { return Task.isCancelled ? .silent : .blurry([]) }
            return .photo(made.photo, hidesFace: made.hidesFace)
        case .placeholder(let colors):
            return loaded.counted == nil ? .silent : .blurry(colors)
        }
    }

    /// The title photo: the first of `candidates` that is sharp and shows no face under the words; where each of them does, the first
    /// sharp one.
    @MainActor
    static func title(_ candidates: [AssetID], size: Size) async -> Answer {
        var colors: [Color] = [], second: (photo: TravelStagePhoto, index: Int)?
        for (index, id) in candidates.enumerated() {
            // The others are looked up together, one wait for Photos instead of one for each (as `CoverLoader.load`).
            if index == 1, candidates.count > 2 { await ThumbnailCache.shared.lookUp(Array(candidates.dropFirst())) }
            guard !Task.isCancelled else { return .silent }
            switch await look(for: id, size: size) {
            case .photo(let photo, let hidesFace):
                if !hidesFace { return chosen(photo, index, of: candidates, size: size) }
                second = second ?? (photo, index)
            case .blurry(let found): colors = colors.isEmpty ? found : colors
            case .silent: if second == nil { return .silent }
            }
        }
        if let second { return chosen(second.photo, second.index, of: candidates, size: size) }
        CoverStats.note(colors.isEmpty ? .nothing : .onlyBlurry, for: CoverLoader.Request(ids: candidates, pixels: size.pixels))
        return .none(colors)
    }

    /// The trip's pins and rows show the same photo (`CoverChoices`), and the diagnosis counts the stage as every cover.
    @MainActor
    private static func chosen(_ photo: TravelStagePhoto, _ index: Int, of candidates: [AssetID], size: Size) -> Answer {
        CoverLoader.choices.note(photo.id, of: candidates, width: size.pixels.width)
        CoverStats.note(index == 0 ? .sharp : .sharpLater, for: CoverLoader.Request(ids: candidates, pixels: size.pixels))
        return .photo(photo)
    }

    /// Up to `count` more photos of the trip for the seconds in which the stage moves, in their order.
    @MainActor
    static func others(_ candidates: [AssetID], size: Size, count: Int) async -> [TravelStagePhoto] {
        var found: [TravelStagePhoto] = []
        for id in candidates.prefix(count + 2) where found.count < count {
            guard !Task.isCancelled else { break }
            if case .photo(let photo, _) = await look(for: id, size: size) { found.append(photo) }
        }
        return found
    }

    /// Off the main thread: finds the faces, cuts the photo and makes its small pictures.
    @concurrent
    nonisolated private static func cut(_ image: UIImage, id: AssetID, focus: UnitPoint, size: Size) async -> (photo: TravelStagePhoto, hidesFace: Bool)? {
        guard image.size.width > 0, image.size.height > 0, image.cgImage != nil, let found = await TravelStageFaces.found(in: image) else { return nil }
        let faces = found.map { TravelStageCrop.Face(x: $0.x, y: $0.y, width: $0.width, height: $0.height) }
        let crop = TravelStageCrop(aspect: image.size.width / image.size.height, shape: TravelBookCover.shape, usual: (focus.x, focus.y), faces: faces,
                                  air: FilmSwing.air)
        let window = CGRect(x: crop.left, y: crop.top, width: crop.width, height: crop.height)
        guard !Task.isCancelled, let picture = await TravelBookCut.made(image, columns: size.columns, window: window),
              let look = look(of: picture, above: size.foot) else { return nil }
        let wide = window.insetBy(dx: -FilmSwing.air, dy: -FilmSwing.air), high = 320 / image.size.width * image.size.height * wide.height / wide.width
        let around = await TravelBookCut.made(image, columns: 320, rows: max(Int(high.rounded()), 1), window: wide)
        return (TravelStagePhoto(id: id, picture: picture, look: look, whole: image, window: window, soft: around.flatMap(soft), shine: look.shine?.image),
                crop.hidesFace(faces, under: size.words))
    }

    /// The part above the stage's foot in few large points (`TravelStageShade.Look`), each the mean of what lies there.
    nonisolated static func look(of picture: CGImage, above foot: Double) -> TravelStageShade.Look? {
        let columns = 24, rows = 30, high = CGFloat(rows) / CGFloat(min(max(foot, 0.1), 1))
        var bytes = [UInt8](repeating: 0, count: columns * rows * 4)
        // Halfway first: a step this large in one go would skip points instead of taking their mean.
        guard let half = drawn(picture, width: columns * 8, height: Int((high * 8).rounded())) else { return nil }
        let isDrawn = bytes.withUnsafeMutableBytes { room -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: room.baseAddress, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.interpolationQuality = .high
            // A context begins at its lower left corner: what lies below the foot falls out of it.
            context.draw(half, in: CGRect(x: 0, y: CGFloat(rows) - high, width: CGFloat(columns), height: high))
            return true
        }
        return isDrawn ? TravelStageShade.Look(columns: columns, rows: rows, bytes: bytes) : nil
    }

    /// Drawn as large as the stage it is as soft as the photo behind 5 points of blur.
    nonisolated private static func soft(_ picture: CGImage) -> CGImage? {
        drawn(picture, width: 64, height: 64 * picture.height / max(picture.width, 1))
    }

    nonisolated private static func drawn(_ picture: CGImage, width: Int, height: Int) -> CGImage? {
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.displayP3),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}
