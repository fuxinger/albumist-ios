#if ALBUMIST_OWNER
import SwiftUI
import AlbumistCore
import AlbumistMap

/// One photo, cut for its place on the screen (A299): only the part of it that is needed, in the graphics chip's memory, and all that was found in it.
/// Everything is worked out on this iPhone; what was found stays there until the next opening (`VoyageKeptStore`), the photo itself only while it is seen.
struct VoyageCut: @unchecked Sendable {
    /// Where a photo is seen: so large, in points, and so sharp.
    struct Place: Hashable, Sendable {
        var width: Double
        var height: Double
        var scale: Double
        /// So much more of it is kept at its left and its right, in points, as far as there is more.
        var spare = 0.0
        /// The first opening ends with it: then it stands on that stage first, and this part of it is needed too.
        var stage: VoyageStage?

        var shape: Double { width / height }
        var stageShape: Double? { stage.map { $0.width / $0.photo } }
    }

    let id: AssetID
    /// This very cut: by it the chip's pictures are told apart.
    let name: String
    let place: Place
    /// nil: this iPhone cannot draw it on the chip. Then there is the picture itself.
    let print: SilkPrint?
    let picture: CGImage?
    let seen: VoyageSeen
    let glance: VoyageGlance
    /// What is seen, small and soft: for the search behind the magnifier.
    let soft: CGImage?
    /// What is in it was known already.
    var isKnown = false

    var found: VoyageFound { seen.found }
    var window: SIMD4<Double> { seen.window }
    var onStage: SIMD4<Double>? { seen.onStage }

    /// Finds what stands in front in a photo.
    typealias Finder = @Sendable (CGImage) async -> VoyagePhotoFront.Found?

    /// What to cut: which photo, and where a cover's middle lies (`CoverLoader`).
    struct Order {
        var id: AssetID
        var image: UIImage
        var focus: UnitPoint
        var place: Place
        /// A page's photo, which is seen again: what is found in it is kept, and known the next time. Only what Apple's own cut found.
        var isKept = false
    }

    /// nil: the caller went away, or it cannot be drawn. `finder`: the tests give their own, for a simulator cannot tell; nil: Apple's.
    @concurrent
    static func made(_ order: Order, front finder: Finder?) async -> VoyageCut? {
        guard order.image.size.width > 0, order.image.size.height > 0 else { return nil }
        let isKept = order.isKept && finder == nil
        if isKept, let known = VoyageKeptStore.read(order.id, order.place), let picture = await picture(order, known.seen),
           let small = small(picture, known.seen), known.isOf(small.points) {
            var made = await done(order, known.seen, picture, small)
            made?.isKnown = true
            return made
        }
        guard let (seen, picture) = await looked(at: order, finder ?? { await VoyagePhotoFront.found(in: $0) }), let small = small(picture, seen),
              let made = await done(order, seen, picture, small) else { return nil }
        if isKept { VoyageKeptStore.keep(VoyageKept(seen, stage: order.place.stageShape, look: small.points), order.id, order.place) }
        return made
    }

    /// Who stands in it, which part of it is shown, and what is in front there.
    private static func looked(at order: Order, _ finder: Finder) async -> (seen: VoyageSeen, picture: CGImage)? {
        let image = order.image, place = order.place, aspect = image.size.width / image.size.height
        guard let all = await TravelStageFaces.found(in: image) else { return nil }
        let faces = all.map { TravelStageCrop.Face(x: $0.x, y: $0.y, width: $0.width, height: $0.height) }
        var usual = (x: Double(order.focus.x), y: Double(order.focus.y))
        // Of a photo in landscape format only a part is seen: the one with the people, else the one where there is most to see.
        if faces.isEmpty, place.shape < aspect * 0.85, let middle = await VoyagePhotoFront.middle(of: image, wide: place.shape / aspect) { usual.x = middle }
        func window(_ shape: Double) -> SIMD4<Double> {
            let crop = TravelStageCrop(aspect: aspect, shape: shape, usual: usual, faces: faces)
            return SIMD4(crop.left, crop.top, crop.width, crop.height)
        }
        let own = window(place.shape), stage = place.stageShape.map(window)
        let part = VoyageFound.picture(page: own, spare: place.spare / place.width, stage: stage)
        var seen = VoyageSeen(found: VoyageFound(picture: part, faces: all.map { SIMD4($0.x, $0.y, $0.width, $0.height) }), window: own, onStage: stage)
        guard !Task.isCancelled, let picture = await picture(order, seen) else { return nil }
        // Half as sharp as the screen is enough for the thread's edge, and is found sooner.
        let who = if let half = await self.picture(order, seen, sharp: 0.5) { await finder(half) } else { VoyagePhotoFront.Found?.none }
        guard !Task.isCancelled else { return nil }
        seen.found.people = (who?.people ?? []).map { box in
            SIMD4(part.x + box.minX * part.z, part.y + box.minY * part.w, box.width * part.z, box.height * part.w)
        }
        seen.found.front = who?.front
        return (seen, picture)
    }

    /// The part of it that is needed, as sharp as the screen.
    private static func picture(_ order: Order, _ seen: VoyageSeen, sharp: Double = 1) async -> CGImage? {
        let part = seen.found.picture, own = seen.window, scale = order.place.scale
        let columns = Int((order.place.width * scale * part.z / own.z).rounded()), rows = Int((order.place.height * scale * part.w / own.w).rounded())
        let size = sharp < 1 ? (columns / 2, rows / 2) : (columns, rows)
        return await TravelBookCut.made(order.image, columns: size.0, rows: size.1, window: CGRect(part))
    }

    private static func done(_ order: Order, _ seen: VoyageSeen, _ picture: CGImage, _ small: (points: [UInt8], image: CGImage?)) async -> VoyageCut? {
        guard let glance = VoyageGlance(of: small.points) else { return nil }
        let print = await SilkMachine.shared.value.flatMap { SilkPrint(picture, front: seen.found.front, on: $0) }
        return VoyageCut(id: order.id, name: UUID().uuidString, place: order.place, print: print, picture: print == nil ? picture : nil, seen: seen,
                         glance: glance, soft: small.image)
    }

    /// One part of the cut in very few points, as the screen shows them: red, green, blue, whatever, row after row (`VoyageGlance`).
    private static func small(_ picture: CGImage, _ seen: VoyageSeen) -> (points: [UInt8], image: CGImage?)? {
        let part = seen.found.part(seen.window), columns = VoyageGlance.columns, rows = VoyageGlance.rows
        let wide = Double(columns) / part.z, high = Double(rows) / part.w
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let paper = CGContext(data: nil, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns * 4, space: space,
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        paper.interpolationQuality = .high
        // Its rows count from below.
        paper.draw(picture, in: CGRect(x: -part.x * wide, y: Double(rows) + (part.y - 1) * high, width: wide, height: high))
        guard let start = paper.data else { return nil }
        let points = Array(UnsafeRawBufferPointer(start: start, count: columns * rows * 4))
        return (points, paper.makeImage())
    }

    // MARK: What is known of it

    /// As it is seen on its place, for the thread's way through it.
    var view: VoyagePath.View { found.view(window, width: place.width, height: place.height, lines: (glance.horizon, glance.sky)) }

    /// As it stands on the first opening's stage. `words`: half the width of the words under it.
    func film(on stage: VoyageStage, words: Double) -> VoyageFilm.Photo {
        let part = onStage ?? window, lines = (VoyageFound.line(glance.horizon, of: window, in: part), VoyageFound.line(glance.sky, of: window, in: part))
        return VoyageFilm.Photo(tone: glance.tone, view: found.view(part, width: stage.width, height: stage.photo, lines: lines, words: words,
                                                                    melts: VoyageStage.melts), clock: VoyageShade.clock(for: glance))
    }

    /// A face lies under the words, which begin so far down.
    func hidesFace(under words: Double) -> Bool {
        found.faces.contains { face in
            let middle = SIMD2((face.x + face.z / 2 - window.x) / window.z, (face.y + face.w / 2 - window.y) / window.w)
            return middle.x > 0 && middle.x < 1 && middle.y > words && middle.y < 1
        }
    }
}

extension CGRect {
    /// Left, top, width, height.
    init(_ part: SIMD4<Double>) { self.init(x: part.x, y: part.y, width: part.z, height: part.w) }
}
#endif
