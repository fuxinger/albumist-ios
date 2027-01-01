#if ALBUMIST_OWNER
import SwiftUI
import AlbumistCore
import AlbumistMap

/// One photo, cut for its place on the screen (A299): only the part of it that is needed, in the graphics chip's memory, and all that was found in it.
/// Everything is worked out on this iPhone, and nothing of it is kept.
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
    }

    let id: AssetID
    /// This very cut: by it the chip's pictures are told apart.
    let name: String
    let place: Place
    /// nil: this iPhone cannot draw it on the chip. Then there is the picture itself.
    let print: SilkPrint?
    let picture: CGImage?
    let found: VoyageFound
    /// What is seen of it on its place, and on the first opening's stage, in shares of the photo.
    let window: SIMD4<Double>
    let onStage: SIMD4<Double>?
    let glance: VoyageGlance
    /// What is seen, small and soft: for the search behind the magnifier.
    let soft: CGImage?

    /// Finds what stands in front in a photo; the tests give their own, for a simulator cannot tell.
    typealias Finder = @Sendable (CGImage) async -> VoyagePhotoFront.Found?

    /// nil: the caller went away, or it cannot be drawn. `focus`: where a cover's middle lies (`CoverLoader`).
    @concurrent
    static func made(_ image: UIImage, id: AssetID, focus: UnitPoint, for place: Place, front finder: Finder) async -> VoyageCut? {
        guard image.size.width > 0, image.size.height > 0, let seen = await TravelStageFaces.found(in: image) else { return nil }
        let aspect = image.size.width / image.size.height, shape = place.width / place.height
        let faces = seen.map { TravelStageCrop.Face(x: $0.x, y: $0.y, width: $0.width, height: $0.height) }
        var usual = (x: Double(focus.x), y: Double(focus.y))
        // Of a photo in landscape format only a part is seen: the one with the people, else the one where there is most to see.
        if faces.isEmpty, shape < aspect * 0.85, let middle = await VoyagePhotoFront.middle(of: image, wide: shape / aspect) { usual.x = middle }
        func window(_ shape: Double) -> SIMD4<Double> {
            let crop = TravelStageCrop(aspect: aspect, shape: shape, usual: usual, faces: faces)
            return SIMD4(crop.left, crop.top, crop.width, crop.height)
        }
        let own = window(shape), stage = place.stage.map { window($0.width / $0.photo) }
        let part = VoyageFound.picture(page: own, spare: place.spare / place.width, stage: stage), cut = CGRect(part)
        let columns = Int((place.width * place.scale * part.z / own.z).rounded()), rows = Int((place.height * place.scale * part.w / own.w).rounded())
        guard !Task.isCancelled, let picture = await TravelBookCut.made(image, columns: columns, rows: rows, window: cut) else { return nil }
        // Half as sharp as the screen is enough for the thread's edge, and is found sooner.
        let half = await TravelBookCut.made(image, columns: columns / 2, rows: rows / 2, window: cut)
        let who = if let half { await finder(half) } else { VoyagePhotoFront.Found?.none }
        guard !Task.isCancelled else { return nil }
        let people = (who?.people ?? []).map { box in
            SIMD4(part.x + box.minX * part.z, part.y + box.minY * part.w, box.width * part.z, box.height * part.w)
        }
        let found = VoyageFound(picture: part, faces: seen.map { SIMD4($0.x, $0.y, $0.width, $0.height) }, people: people, front: who?.front)
        guard let small = small(picture, found.part(own)), let glance = VoyageGlance(of: small.points) else { return nil }
        let print = await SilkMachine.shared.value.flatMap { SilkPrint(picture, front: who?.front, on: $0) }
        return VoyageCut(id: id, name: UUID().uuidString, place: place, print: print, picture: print == nil ? picture : nil, found: found, window: own,
                         onStage: stage, glance: glance, soft: small.image)
    }

    /// One part of the cut in very few points, as the screen shows them: red, green, blue, whatever, row after row (`VoyageGlance`).
    private static func small(_ picture: CGImage, _ part: SIMD4<Double>) -> (points: [UInt8], image: CGImage?)? {
        let columns = VoyageGlance.columns, rows = VoyageGlance.rows, wide = Double(columns) / part.z, high = Double(rows) / part.w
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
                                                                    melts: VoyageStage.melts))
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
