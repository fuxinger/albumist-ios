import Observation
import UIKit
import AlbumistCore

/// The photos of „Deine Zeitreise“ (A195): from the covers' store (`ThumbnailCache.cover`), which loads nothing from iCloud and keeps a
/// photo only when it is sharp. Those of the year in front and its neighbours are held here; the others are given back, and come again
/// from the store.
@MainActor @Observable
final class JourneyPictures {
    private(set) var images: [AssetID: UIImage] = [:]
    /// The front photo of each year, small and soft, for the room behind.
    private(set) var rooms: [Int: UIImage] = [:]
    @ObservationIgnored var scale: CGFloat = 3
    @ObservationIgnored private var loading: [AssetID: Task<Void, Never>] = [:]
    @ObservationIgnored private var wanted: (journey: TimeJourney, index: Int)?
    /// Where they come from; the tests give their own.
    @ObservationIgnored private let source: @MainActor (AssetID, CGSize) async -> CoverFetch

    init(source: @escaping @MainActor (AssetID, CGSize) async -> CoverFetch = { await ThumbnailCache.shared.cover(for: $0, pixels: $1) }) {
        self.source = source
    }

    /// So many years before and after the one in front.
    private static let around = 2

    private static let screen = UIApplication.shared.connectedScenes.lazy.compactMap { ($0 as? UIWindowScene)?.screen }.first

    /// The largest front photo in pixels, upright and wide: what a photo must have to be chosen.
    static let frontPixels: (upright: CGSize, wide: CGSize) = {
        let bounds = screen?.bounds.size ?? CGSize(width: 402, height: 874), scale = screen?.scale ?? 3
        let layout = JourneyLayout(width: min(bounds.width, bounds.height), height: max(bounds.width, bounds.height), top: 0, bottom: 0)
        func pixels(_ isWide: Bool) -> CGSize {
            let frame = layout.frame(0, isWide: isWide)
            return CGSize(width: (frame.width * scale).rounded(), height: (frame.height * scale).rounded())
        }
        return (pixels(false), pixels(true))
    }()

    private static func pixels(_ number: Int, isWide: Bool) -> CGSize {
        let front = isWide ? frontPixels.wide : frontPixels.upright
        guard number > 0 else { return front }
        // Those passing by are drawn up to twice their frame when they are nearest.
        return CGSize(width: (frontPixels.upright.width * 0.8).rounded(), height: (frontPixels.upright.height * 0.8).rounded())
    }

    /// Whether the iPhone has the photo large enough for the front; it is kept for the flight then. One from „Ausgeblendet“ never is, also
    /// where the analysis includes them: the journey comes by itself, and somebody may look over the user's shoulder.
    static func isSharp(_ photo: AssetSnapshot, pixels: (upright: CGSize, wide: CGSize)) async -> Bool {
        let isWide = Double(photo.pixelWidth) > 1.02 * Double(photo.pixelHeight), size = isWide ? pixels.wide : pixels.upright
        guard await ThumbnailCache.shared.isInSight(photo.id),
              case .image(let image, _) = await ThumbnailCache.shared.cover(for: photo.id, pixels: size) else { return false }
        return ThumbnailRequest.isSharp(image, for: size)
    }

    func wants(_ journey: TimeJourney, at index: Int) {
        if let wanted, wanted.index == index, wanted.journey == journey { return }
        wanted = (journey, index)
        var keep = Set<AssetID>()
        // The year in front first, then the next ones, then the ones before.
        let near = [0, 1, 2, -1, -2].map { index + $0 }.filter { journey.stops.indices.contains($0) && abs($0 - index) <= Self.around }
        for stop in near {
            for (number, photo) in journey.stops[stop].photos.prefix(TimeJourney.photosPerStop).enumerated() {
                keep.insert(photo.id)
                load(photo, number: number, year: journey.stops[stop].year)
            }
        }
        for id in images.keys where !keep.contains(id) { images[id] = nil }
        for (id, task) in loading where !keep.contains(id) {
            task.cancel()
            loading[id] = nil
        }
    }

    func isLoading(_ photo: AssetID) -> Bool { loading[photo] != nil }

    private func load(_ photo: TimeJourney.Photo, number: Int, year: Int) {
        guard images[photo.id] == nil, loading[photo.id] == nil else { return }
        let pixels = Self.pixels(number, isWide: photo.isWide)
        loading[photo.id] = Task {
            // Photos may never answer: the flight does not wait for it then (`isLoading`).
            let found = await answer(within: .seconds(5)) { [source] in await source(photo.id, pixels) }
            guard !Task.isCancelled else { return }
            loading[photo.id] = nil
            // Deleted meanwhile, or Photos is busy: the year goes on without it.
            guard case .image(let image, _) = found else { return }
            images[photo.id] = image
            guard number == 0, rooms[year] == nil else { return }
            let room = await Self.room(of: image)
            if !Task.isCancelled { rooms[year] = room }
        }
    }

    func release() {
        for task in loading.values { task.cancel() }
        (loading, images, rooms, wanted) = ([:], [:], [:], nil)
    }

    /// So small that nothing of the photo is seen but its light; enlarged softly it costs nothing to draw.
    nonisolated private static func room(of image: UIImage) async -> UIImage {
        let size = CGSize(width: 9, height: 16), format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque, format.preferredRange) = (1, true, .standard)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            context.cgContext.interpolationQuality = .high
            let fill = max(size.width / max(1, image.size.width), size.height / max(1, image.size.height))
            let drawn = CGSize(width: image.size.width * fill, height: image.size.height * fill)
            image.draw(in: CGRect(x: (size.width - drawn.width) / 2, y: (size.height - drawn.height) / 2, width: drawn.width, height: drawn.height))
        }
    }
}
