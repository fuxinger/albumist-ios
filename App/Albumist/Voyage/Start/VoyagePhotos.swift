#if ALBUMIST_OWNER
import Observation
import SwiftUI
import AlbumistCore

/// A trip's photo as the new start page shows it (A299): its cut, the dark it needs under the words, and the thread's own way through it.
struct VoyagePhoto: Equatable, Sendable {
    let cut: VoyageCut
    /// For which page, and between which neighbours the thread lies.
    let size: VoyagePhotos.Size
    let lies: VoyageLies
    let shown: VoyageRow.Photo
    let rest: VoyageRest

    var id: AssetID { cut.id }
    var name: String { cut.name }
    var print: SilkPrint? { cut.print }
    var soft: CGImage? { cut.soft }

    init(_ cut: VoyageCut, between lies: VoyageLies, on size: VoyagePhotos.Size) {
        (self.cut, self.size, self.lies) = (cut, size, lies)
        let window = cut.window, picture = cut.found.picture, points = cut.place.width / window.z
        var photo = VoyageRow.Photo(name: cut.name, part: cut.found.part(window), tone: cut.glance.tone,
                                    shade: VoyageShade(for: cut.glance, words: size.words, isStrong: size.isStrong))
        photo.spare = pointwiseMin(SIMD2(window.x - picture.x, picture.x + picture.z - window.x - window.z) * points, SIMD2(repeating: cut.place.spare))
        photo.spare = pointwiseMax(photo.spare, SIMD2(0, 0))
        shown = photo
        rest = VoyageRest(cut.view, from: lies.from, until: lies.until, trip: lies.trip, in: size.room)
    }

    /// The same, worked out beside the screen's own work.
    @concurrent
    static func laid(_ cut: VoyageCut, between lies: VoyageLies, on size: VoyagePhotos.Size) async -> VoyagePhoto { VoyagePhoto(cut, between: lies, on: size) }

    /// What speaks against it: no good way for the thread, or a face under the words.
    var cost: Double { rest.cost + (cut.hidesFace(under: size.words.top) ? 2 : 0) }

    static func == (a: Self, b: Self) -> Bool { a.name == b.name && a.lies == b.lies && a.size == b.size }
}

/// The photos of the trips near the one that is seen; the others are given back.
@MainActor @Observable
final class VoyagePhotos {
    enum Shown: Equatable {
        case photo(VoyagePhoto)
        /// None is sharp on this iPhone: the colours of a small preview, if there was one.
        case colours([Color])

        var isBare: Bool { if case .colours = self { true } else { false } }
    }

    struct Wanted: Hashable, Sendable {
        var trip: AlbumistID
        /// The photos to try, best first; none where the trip's preview is hidden.
        var photos: [AssetID]
        var lies: VoyageLies
        /// The first opening is due and ends with this trip.
        var stage: VoyageStage?
    }

    /// For which page the photos are cut, and where the words stand on it.
    struct Size: Hashable, Sendable {
        var room: VoyageRoom
        var scale: Double
        var words = VoyageShade.Words()
        /// Increase Contrast.
        var isStrong = false
    }

    private(set) var shown: [AlbumistID: Shown] = [:]
    /// Out of which photos each one was chosen.
    @ObservationIgnored private var chosen: [AlbumistID: [AssetID]] = [:]
    /// Photos, and Apple's cut; the tests give their own.
    @ObservationIgnored let source: any CoverSource
    @ObservationIgnored let finder: VoyageCut.Finder?

    init(from source: any CoverSource = ThumbnailCache.shared, front finder: VoyageCut.Finder? = nil) { (self.source, self.finder) = (source, finder) }

    /// Finds the photos in this order, the one that is seen first. Asked again it only looks for what is not there yet.
    func load(_ wanted: [Wanted], size: Size) async {
        let near = Set(wanted.map(\.trip))
        for trip in shown.keys where !near.contains(trip) { shown[trip] = nil }
        // Never a photo the person took out of its trip, not even until its turn comes.
        for one in wanted { if let old = self[one.trip], !one.photos.contains(old.id) { shown[one.trip] = nil } }
        for one in wanted {
            guard !Task.isCancelled else { return }
            if let old = self[one.trip], chosen[one.trip] == one.photos, old.cut.place.holds(Self.place(one, size)) {
                // Only the trips beside it are others now, or the words stand elsewhere.
                guard old.lies != one.lies || old.size != size else { continue }
                let now = await VoyagePhoto.laid(old.cut, between: one.lies, on: size)
                guard !Task.isCancelled else { return }
                shown[one.trip] = .photo(now)
                continue
            }
            await finds(one, size)
        }
    }

    private func finds(_ one: Wanted, _ size: Size) async {
        for wait in CoverLoader.retryDelays.map(Optional.some) + [nil] {
            let found = await VoyagePhotoLoader.first(one, size: size, from: source, front: finder)
            guard !Task.isCancelled else { return }
            if let found {
                shown[one.trip] = found
                if case .photo(let photo) = found { Self.times(photo) }
                // Colours alone are asked for again: iCloud may bring the photo.
                chosen[one.trip] = one.photos
                return
            }
            guard let wait else { return }
            try? await Task.sleep(for: wait)
        }
    }

    subscript(trip: AlbumistID) -> VoyagePhoto? {
        if case .photo(let photo)? = shown[trip] { photo } else { nil }
    }

    /// For the diagnostic report: how long after the app's start the first photo was there, and whether it was known from the last time.
    static let paceKey = "voyage.firstPhoto"
    private static var isTimed = false

    private static func times(_ photo: VoyagePhoto) {
        guard !isTimed, let since = VoyageDusk.since else { return }
        isTimed = true
        UserDefaults.standard.set(String(format: "%.1f s, %@", since, photo.cut.isKnown ? "known" : "new"), forKey: paceKey)
    }

    fileprivate static func place(_ one: Wanted, _ size: Size) -> VoyageCut.Place {
        VoyageCut.Place(width: size.room.width, height: size.room.height, scale: size.scale, spare: 32, stage: one.stage)
    }
}

private extension VoyageCut.Place {
    /// What was cut for it does for the other one too.
    func holds(_ other: VoyageCut.Place) -> Bool {
        var same = self
        if other.stage == nil { same.stage = nil }
        return same == other
    }
}

/// Finds and cuts a trip's photo: only from the iPhone, only a sharp one, the first in which the thread has a good way and no face lies under the words.
enum VoyagePhotoLoader {
    /// Old photos have fewer pixels than the screen: so much of it is sharp enough.
    static let least = 0.55
    /// More than this speaks against a photo: then the trip's next one is looked at too, so many at most.
    static let dear = 1.2
    static let looks = 4

    enum Answer {
        case cut(VoyageCut)
        /// It is not sharp on this iPhone: the colours of its small preview, if there is one.
        case colours([Color])
        /// Photos did not answer, or the caller went away: nothing is known.
        case silent
    }

    /// nil: nothing is known.
    @MainActor
    static func first(_ wanted: VoyagePhotos.Wanted, size: VoyagePhotos.Size, from source: any CoverSource,
                      front finder: VoyageCut.Finder?) async -> VoyagePhotos.Shown? {
        var colours: [Color] = [], best: VoyagePhoto?, looked = 0
        for id in wanted.photos where looked < looks {
            guard !Task.isCancelled else { return nil }
            switch await cut(id, for: VoyagePhotos.place(wanted, size), from: source, front: finder, isKept: true) {
            case .cut(let cut):
                let photo = await VoyagePhoto.laid(cut, between: wanted.lies, on: size)
                guard photo.cost > dear else { return .photo(photo) }
                if photo.cost < best?.cost ?? .infinity { best = photo }
                looked += 1
            case .colours(let found): if colours.isEmpty { colours = found }
            case .silent: return best.map { .photo($0) }
            }
        }
        return best.map { .photo($0) } ?? .colours(colours)
    }

    /// `isKept`: a page's photo, which is seen again; what is found in it is known the next time.
    @MainActor
    static func cut(_ id: AssetID, for place: VoyageCut.Place, from source: any CoverSource, front finder: VoyageCut.Finder?,
                    isKept: Bool = false) async -> Answer {
        let full = CGSize(width: place.width * place.scale, height: place.height * place.scale)
        let asked = CoverLoader.Request(ids: [id], pixels: full, least: CGSize(width: full.width * least, height: full.height * least * 0.6))
        let loaded = await CoverLoader.load(asked, from: source)
        switch loaded.shown {
        case .photo(let image, let focus):
            let made = await VoyageCut.made(VoyageCut.Order(id: id, image: image, focus: focus, place: place, isKept: isKept), front: finder)
            return made.map { .cut($0) } ?? (Task.isCancelled ? .silent : .colours([]))
        case .placeholder(let found): return loaded.counted == nil ? .silent : .colours(found)
        }
    }
}
#endif
