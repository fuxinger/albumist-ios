#if ALBUMIST_OWNER
import Observation
import SwiftUI
import AlbumistCore
import AlbumistMap

/// A trip's photo as the new start page shows it (A299): one part of it, cut to the pixel, over the whole screen, or in landscape format over its
/// upper part.
struct VoyagePhoto: Equatable, @unchecked Sendable {
    let id: AssetID
    let picture: CGImage
    /// Which part of the photo that is, in shares of it.
    let window: CGRect
    /// How much of the screen's height it takes (`VoyagePhotoPlan`).
    let height: Double
    /// What the shade under the words is worked out from.
    let look: TravelStageShade.Look
    /// Who and what stands in it: the thread lies beside or behind them.
    let stand: VoyageStand
    /// The same picture, small and soft: for the search behind the magnifier.
    let soft: CGImage?

    static func == (a: Self, b: Self) -> Bool { a.id == b.id && a.picture === b.picture }
}

/// What the thread has to know of a photo; the same one only if it is the very same.
final class VoyageStand: Sendable, Equatable {
    /// Faces and whole persons in shares of the page.
    let faces: [CGRect]
    let people: [CGRect]
    /// What stands in front in the photo, as sharp as the thread's edge needs it; nil: nothing, or it is not known.
    let full: VoyageFront.Full?
    /// The same over the whole page, small, for choosing a way.
    let front: VoyageFront?
    /// How much of the page's height the photo takes.
    let height: Double

    /// `melts`: from where on the photo is lost in the dark, in shares of its height; nil: as the start page has it.
    init(faces: [CGRect] = [], people: [CGRect] = [], full: VoyageFront.Full? = nil, height: Double = 1, shape: Double = 2.17, melts: Double? = nil) {
        let seen = full?.melting(from: melts ?? VoyagePhotoPlan.isSeen(to: height)), front = seen.flatMap { VoyageFront($0, height: height, shape: shape) }
        (self.faces, self.people, self.height, self.front) = (faces, people, height, front)
        self.full = front == nil ? nil : seen
    }

    static func == (a: VoyageStand, b: VoyageStand) -> Bool { a === b }
}

/// The photos of the trips near the one that is seen; the others are given back.
@MainActor @Observable
final class VoyagePhotos {
    enum Shown: Equatable {
        case photo(VoyagePhoto)
        /// None is sharp on this iPhone: the colours of a small preview, if there was one.
        case colours([Color])
    }

    struct Wanted: Hashable {
        var trip: AlbumistID
        /// The photos to try, best first; none where the trip's preview is hidden.
        var photos: [AssetID]
    }

    /// For which page the photos are cut.
    struct Size: Hashable {
        var width: Double
        var height: Double
        var scale: Double
        /// Where the words begin, in shares of the page's height.
        var words: Double
        /// Every photo fills it, one in landscape format too: on the first opening's stage, where all stand in the same place.
        var isStage = false
    }

    private(set) var shown: [AlbumistID: Shown] = [:]
    @ObservationIgnored private var made: [AlbumistID: Wanted] = [:]
    @ObservationIgnored private var size: Size?
    /// Photos; the tests give their own.
    @ObservationIgnored let source: any CoverSource
    /// Finds what stands in front; the tests give their own, for a simulator cannot tell.
    typealias Finder = @Sendable (CGImage) async -> VoyagePhotoFront.Found?
    @ObservationIgnored let finder: Finder

    init(from source: any CoverSource = ThumbnailCache.shared, front finder: @escaping Finder = { await VoyagePhotoFront.found(in: $0) }) {
        (self.source, self.finder) = (source, finder)
    }

    /// Finds the photos in this order, the one that is seen first. Asked again it only looks for what is not there yet.
    func load(_ wanted: [Wanted], size: Size) async {
        if self.size != size { (self.size, made) = (size, [:]) }
        let near = Set(wanted.map(\.trip))
        for trip in shown.keys where !near.contains(trip) { (shown[trip], made[trip]) = (nil, nil) }
        for one in wanted where made[one.trip] != one {
            guard !Task.isCancelled else { return }
            // Never a photo the person took out of the trip.
            if case .photo(let old)? = shown[one.trip], !one.photos.contains(old.id) { shown[one.trip] = nil }
            for wait in CoverLoader.retryDelays.map(Optional.some) + [nil] {
                let found = await VoyagePhotoLoader.first(of: one.photos, size: size, from: source, front: finder)
                guard !Task.isCancelled else { return }
                if let found {
                    shown[one.trip] = found
                    // Colours alone are asked for again: iCloud may bring the photo.
                    if case .photo = found { made[one.trip] = one }
                    break
                }
                guard let wait else { break }
                try? await Task.sleep(for: wait)
            }
        }
    }

    subscript(trip: AlbumistID) -> VoyagePhoto? {
        if case .photo(let photo)? = shown[trip] { photo } else { nil }
    }
}

/// Finds and cuts one photo: only from the iPhone, only sharp ones, the first one where no face lies under the words.
enum VoyagePhotoLoader {
    /// Old photos have fewer pixels than the screen: so much of it is sharp enough.
    static let least = 0.55

    /// nil: Photos did not answer, nothing is known.
    @MainActor
    static func first(of photos: [AssetID], size: VoyagePhotos.Size, from source: any CoverSource,
                      front finder: VoyagePhotos.Finder) async -> VoyagePhotos.Shown? {
        var colours: [Color] = [], second: VoyagePhoto?
        let full = CGSize(width: size.width * size.scale, height: size.height * size.scale)
        for id in photos {
            guard !Task.isCancelled else { return nil }
            let asked = CoverLoader.Request(ids: [id], pixels: full, least: CGSize(width: full.width * least, height: full.height * least * 0.6))
            let loaded = await CoverLoader.load(asked, from: source)
            switch loaded.shown {
            case .photo(let image, let focus):
                guard let made = await cut(image, id: id, focus: focus, size: size, front: finder) else { continue }
                if !made.hidesFace { return .photo(made.photo) }
                second = second ?? made.photo
            case .placeholder(let found):
                if loaded.counted == nil { return second.map { .photo($0) } }
                if colours.isEmpty { colours = found }
            }
        }
        if let second { return .photo(second) }
        return .colours(colours)
    }

    @concurrent
    nonisolated private static func cut(_ image: UIImage, id: AssetID, focus: UnitPoint, size: VoyagePhotos.Size,
                                        front finder: VoyagePhotos.Finder) async -> (photo: VoyagePhoto, hidesFace: Bool)? {
        guard image.size.width > 0, image.size.height > 0, let found = await TravelStageFaces.found(in: image) else { return nil }
        let aspect = image.size.width / image.size.height
        let height = size.isStage ? 1 : VoyagePhotoPlan.height(aspect: aspect, width: size.width, height: size.height)
        let faces = found.map { TravelStageCrop.Face(x: $0.x, y: $0.y, width: $0.width, height: $0.height) }
        let crop = TravelStageCrop(aspect: aspect, shape: size.width / (size.height * height), usual: (focus.x, focus.y), faces: faces)
        let window = CGRect(x: crop.left, y: crop.top, width: crop.width, height: crop.height)
        let columns = Int((size.width * size.scale).rounded()), rows = Int((size.height * height * size.scale).rounded())
        guard !Task.isCancelled, let picture = await TravelBookCut.made(image, columns: columns, rows: rows, window: window),
              let look = TravelStageLoader.look(of: picture, above: 1) else { return nil }
        let soft = await TravelBookCut.made(image, columns: 48, rows: max(1, Int(48 / size.width * size.height * height)), window: window)
        let onPage = found.map { face in
            CGRect(x: (face.x - crop.left) / crop.width, y: (face.y - crop.top) / crop.height * height,
                   width: face.width / crop.width, height: face.height / crop.height * height)
        }.filter { $0.maxX > 0 && $0.minX < 1 }
        // Half as sharp as the screen is enough for the thread's edge, and is found sooner.
        let half = await TravelBookCut.made(image, columns: columns / 2, rows: rows / 2, window: window)
        let who = if let half { await finder(half) } else { VoyagePhotoFront.Found?.none }
        guard !Task.isCancelled else { return nil }
        let people = (who?.people ?? []).map { CGRect(x: $0.minX, y: $0.minY * height, width: $0.width, height: $0.height * height) }
        let stand = VoyageStand(faces: onPage, people: people, full: who?.front, height: height, shape: size.height / size.width,
                                melts: size.isStage ? VoyageStage.melts : nil)
        return (VoyagePhoto(id: id, picture: picture, window: window, height: height, look: look, stand: stand, soft: soft),
                crop.hidesFace(faces, under: size.words / height))
    }
}
#endif
